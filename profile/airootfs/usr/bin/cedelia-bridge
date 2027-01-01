#!/usr/bin/env python3
"""Cedelia Bridge v0.2 — local loopback WebDAV daemon with AES-256-GCM.

Binds strictly to 127.0.0.1:4242 so encrypted zero-knowledge Cedelia Cloud
files can be mounted directly in Dolphin (ShivaOS 45.1) via:
    dav://127.0.0.1:4242/

All encryption/decryption happens locally in RAM using AES-256-GCM
(12-byte random nonce + ciphertext + 16-byte auth tag). Zero plaintext ever
reaches the Cedelia server.
"""
from __future__ import annotations

import base64
import hashlib
import json
import mimetypes
import os
import secrets
import shutil
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from xml.sax.saxutils import escape as xml_escape

HOST = os.environ.get("CEDELIA_BRIDGE_HOST", "127.0.0.1")
PORT = int(os.environ.get("CEDELIA_BRIDGE_PORT", "4242"))
CLOUD_BASE = os.environ.get("CEDELIA_CLOUD_URL", "https://cloud.cedelia.org").rstrip("/")
CONFIG_PATH = Path.home() / ".config" / "cedelia-bridge" / "config.json"
PORTAL_DAV_PATH = Path.home() / ".config" / "shivaos-cedelia-dav.json"
NONCE_LEN = 12
MAGIC = b"CEDGCM01"


def _load_json(path: Path) -> dict:
    if path.is_file():
        try:
            return json.loads(path.read_text(encoding="utf-8"))
        except Exception:
            return {}
    return {}


def _lookup_secret_service(account: str) -> str:
    """Read secret from KDE KWallet / Secret Service via secret-tool on Linux."""
    if not shutil.which("secret-tool"):
        return ""
    try:
        out = subprocess.check_output(
            ["secret-tool", "lookup", "service", "cedelia-bridge", "account", account],
            stderr=subprocess.DEVNULL,
            timeout=5,
        )
        return out.decode("utf-8").strip()
    except Exception:
        return ""


def load_config() -> dict:
    cfg = _load_json(CONFIG_PATH)
    portal_cfg = _load_json(PORTAL_DAV_PATH)
    if not cfg.get("access_token") and portal_cfg.get("access_token"):
        cfg["access_token"] = portal_cfg["access_token"]
    if not cfg.get("master_key_b64"):
        k = _lookup_secret_service("master-key")
        if k:
            cfg["master_key_b64"] = k
    if not cfg.get("access_token"):
        t = _lookup_secret_service("access-token")
        if t:
            cfg["access_token"] = t
    if os.environ.get("CEDELIA_ACCESS_TOKEN"):
        cfg["access_token"] = os.environ["CEDELIA_ACCESS_TOKEN"]
    if os.environ.get("CEDELIA_CLOUD_KEY_B64"):
        cfg["master_key_b64"] = os.environ["CEDELIA_CLOUD_KEY_B64"]
    return cfg


def _get_aesgcm(master_key_b64: str):
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM

    key = base64.b64decode(master_key_b64)
    if len(key) != 32:
        raise ValueError("master_key_b64 must decode to exactly 32 bytes (AES-256)")
    return AESGCM(key)


def encrypt_aes_gcm(plaintext: bytes, master_key_b64: str, aad: bytes = b"") -> bytes:
    """Encrypt bytes locally into MAGIC (8B) + nonce (12B) + ciphertext+tag."""
    aes = _get_aesgcm(master_key_b64)
    nonce = secrets.token_bytes(NONCE_LEN)
    ct = aes.encrypt(nonce, plaintext, aad or None)
    return MAGIC + nonce + ct


def decrypt_aes_gcm(blob: bytes, master_key_b64: str, aad: bytes = b"") -> bytes:
    """Decrypt MAGIC + nonce + ciphertext+tag (or raw nonce + ciphertext+tag)."""
    aes = _get_aesgcm(master_key_b64)
    if blob.startswith(MAGIC):
        blob = blob[len(MAGIC):]
    if len(blob) < NONCE_LEN + 16:
        raise ValueError("encrypted blob too short")
    nonce, ct = blob[:NONCE_LEN], blob[NONCE_LEN:]
    return aes.decrypt(nonce, ct, aad or None)


def cloud_request(path: str, method: str = "GET", data: bytes | None = None, content_type: str | None = None) -> tuple[int, bytes, dict]:
    cfg = load_config()
    token = cfg.get("access_token") or ""
    if not token:
        return 401, b'{"error":"missing_token"}', {"Content-Type": "application/json"}
    headers = {
        "Authorization": f"Bearer {token}",
        "Accept": "application/json, application/octet-stream",
        "User-Agent": "Cedelia-Bridge/0.2 (ShivaOS; AES-256-GCM)",
    }
    if content_type:
        headers["Content-Type"] = content_type
    req = urllib.request.Request(f"{CLOUD_BASE}{path}", data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return resp.status, resp.read(), dict(resp.headers)
    except urllib.error.HTTPError as e:
        return e.code, e.read() or b"", dict(e.headers or {})
    except Exception as e:
        return 502, json.dumps({"error": str(e)}).encode("utf-8"), {"Content-Type": "application/json"}


def list_cloud_state() -> tuple[int, list[dict], list[dict]]:
    code, raw, _ = cloud_request("/v1/suite/cloud/items")
    if code != 200:
        return code, [], []
    try:
        payload = json.loads(raw.decode("utf-8"))
        items = [it for it in (payload.get("items") or []) if not it.get("trashed")]
        folders = payload.get("folders") or []
        return 200, items, folders
    except Exception:
        return 502, [], []


def upload_encrypted_file(name: str, plaintext: bytes, master_key_b64: str) -> tuple[int, bytes]:
    enc = encrypt_aes_gcm(plaintext, master_key_b64)
    mime = mimetypes.guess_type(name)[0] or "application/octet-stream"
    init_body = json.dumps({
        "name": name,
        "mime_type": mime,
        "plain_size": len(plaintext),
        "total_enc_bytes": len(enc),
        "chunk_count": 1,
        "enc_mode": "aes-gcm-master",
        "sha256_enc": hashlib.sha256(enc).hexdigest(),
    }).encode("utf-8")
    code, raw, _ = cloud_request("/v1/suite/cloud/uploads/init", method="POST", data=init_body, content_type="application/json")
    if code != 200:
        return code, raw
    upload_id = json.loads(raw.decode("utf-8")).get("upload_id") or json.loads(raw.decode("utf-8")).get("id")
    if not upload_id:
        return 502, b"missing upload_id"
    cc, craw, _ = cloud_request(
        f"/v1/suite/cloud/uploads/{urllib.parse.quote(upload_id)}/chunk/0",
        method="PUT",
        data=enc,
        content_type="application/octet-stream",
    )
    if cc not in (200, 201, 204):
        return cc, craw
    fc, fraw, _ = cloud_request(
        f"/v1/suite/cloud/uploads/{urllib.parse.quote(upload_id)}/complete",
        method="POST",
        data=b"{}",
        content_type="application/json",
    )
    return fc, fraw


class CedeliaBridgeHandler(BaseHTTPRequestHandler):
    server_version = "CedeliaBridge/0.2"

    def log_message(self, fmt: str, *args) -> None:
        sys.stderr.write(f"[cedelia-bridge] {self.address_string()} {fmt % args}\n")

    def _send(self, code: int, body: bytes = b"", content_type: str = "text/plain; charset=utf-8", extra: dict | None = None) -> None:
        self.send_response(code)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("DAV", "1, 2")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        if body and self.command != "HEAD":
            self.wfile.write(body)

    def do_OPTIONS(self) -> None:
        self._send(204, b"", extra={"Allow": "OPTIONS, HEAD, GET, PUT, DELETE, PROPFIND, MKCOL"})

    def do_HEAD(self) -> None:
        self.do_GET()

    def do_PROPFIND(self) -> None:
        path = urllib.parse.unquote(self.path.split("?", 1)[0])
        if path == "/healthz":
            self._send(200, b"ok")
            return
        code, items, folders = list_cloud_state()
        if code == 401:
            self._send(401, b"Configure access_token and master_key_b64 in ~/.config/cedelia-bridge/config.json")
            return
        responses = [
            "<D:response><D:href>/</D:href><D:propstat><D:prop>"
            "<D:displayname>Cedelia Cloud</D:displayname>"
            "<D:resourcetype><D:collection/></D:resourcetype>"
            "</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>"
        ]
        if self.headers.get("Depth", "1") != "0":
            for fld in folders:
                name = str(fld.get("name") or fld.get("id") or "folder").strip("/")
                href = "/" + urllib.parse.quote(name) + "/"
                responses.append(
                    f"<D:response><D:href>{href}</D:href><D:propstat><D:prop>"
                    f"<D:displayname>{xml_escape(name)}</D:displayname>"
                    f"<D:resourcetype><D:collection/></D:resourcetype>"
                    f"</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>"
                )
            for it in items:
                name = str(it.get("name") or it.get("id") or "file").strip("/")
                href = "/" + urllib.parse.quote(name)
                size = int(it.get("plain_size") or it.get("size") or 0)
                etag = hashlib.sha256(f"{it.get('id','')}-{it.get('updated_at','')}".encode()).hexdigest()[:16]
                responses.append(
                    f"<D:response><D:href>{href}</D:href><D:propstat><D:prop>"
                    f"<D:displayname>{xml_escape(name)}</D:displayname>"
                    f"<D:resourcetype/>"
                    f"<D:getcontentlength>{size}</D:getcontentlength>"
                    f'<D:getetag>"{etag}"</D:getetag>'
                    f"</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>"
                )
        xml = '<?xml version="1.0" encoding="utf-8"?><D:multistatus xmlns:D="DAV:">' + "".join(responses) + "</D:multistatus>"
        self._send(207, xml.encode("utf-8"), "application/xml; charset=utf-8")

    def do_GET(self) -> None:
        path = urllib.parse.unquote(self.path.split("?", 1)[0])
        if path == "/healthz":
            cfg = load_config()
            self._send(200, json.dumps({
                "ok": True,
                "version": "0.2",
                "aes_gcm_configured": bool(cfg.get("master_key_b64")),
                "cloud": CLOUD_BASE,
            }).encode(), "application/json")
            return
        if path in ("", "/"):
            self._send(200, b"Cedelia Bridge v0.2 WebDAV + AES-256-GCM active (dav://127.0.0.1:4242/)\n")
            return
        target = path.lstrip("/")
        code, items, _ = list_cloud_state()
        if code != 200:
            self._send(code, b"Cloud unavailable")
            return
        match = next((it for it in items if str(it.get("name") or it.get("id") or "").strip("/") == target), None)
        if not match:
            self._send(404, b"Not found")
            return
        item_id = urllib.parse.quote(str(match.get("id")))
        dl_code, raw, hdrs = cloud_request(f"/v1/suite/cloud/{item_id}/download")
        if dl_code == 404:
            dl_code, raw, hdrs = cloud_request(f"/v1/suite/cloud/items/{item_id}/download")
        if dl_code != 200:
            self._send(dl_code, raw)
            return
        cfg = load_config()
        if cfg.get("master_key_b64") and raw.startswith(MAGIC):
            try:
                raw = decrypt_aes_gcm(raw, cfg["master_key_b64"])
            except Exception as e:
                self._send(500, f"AES-256-GCM decrypt failed: {e}".encode("utf-8"))
                return
        self._send(200, raw, match.get("mime_type") or hdrs.get("Content-Type", "application/octet-stream"))

    def do_PUT(self) -> None:
        cfg = load_config()
        if not cfg.get("master_key_b64"):
            self._send(400, b"master_key_b64 missing in ~/.config/cedelia-bridge/config.json")
            return
        name = Path(urllib.parse.unquote(self.path.split("?", 1)[0])).name
        length = int(self.headers.get("Content-Length") or "0")
        plaintext = self.rfile.read(length) if length > 0 else b""
        code, raw = upload_encrypted_file(name, plaintext, cfg["master_key_b64"])
        self._send(201 if code in (200, 201) else code, b"" if code in (200, 201) else raw)

    def do_MKCOL(self) -> None:
        name = Path(urllib.parse.unquote(self.path.split("?", 1)[0]).rstrip("/")).name
        body = json.dumps({"name": name}).encode("utf-8")
        code, raw, _ = cloud_request("/v1/suite/cloud/folders", method="POST", data=body, content_type="application/json")
        self._send(201 if code in (200, 201) else code, b"" if code in (200, 201) else raw)

    def do_DELETE(self) -> None:
        target = urllib.parse.unquote(self.path.split("?", 1)[0]).lstrip("/")
        code, items, folders = list_cloud_state()
        if code != 200:
            self._send(code, b"Cloud unavailable")
            return
        match = next((it for it in items if str(it.get("name") or it.get("id") or "").strip("/") == target), None)
        if match:
            item_id = urllib.parse.quote(str(match.get("id")))
            dc, raw, _ = cloud_request(f"/v1/suite/cloud/{item_id}", method="DELETE")
            self._send(204 if dc in (200, 204) else dc, b"" if dc in (200, 204) else raw)
            return
        fmatch = next((f for f in folders if str(f.get("name") or "").strip("/") == target.rstrip("/")), None)
        if fmatch:
            fid = urllib.parse.quote(str(fmatch.get("id")))
            dc, raw, _ = cloud_request(f"/v1/suite/cloud/folders/{fid}", method="DELETE")
            self._send(204 if dc in (200, 204) else dc, b"" if dc in (200, 204) else raw)
            return
        self._send(404, b"Not found")


def self_test() -> None:
    key_b64 = base64.b64encode(secrets.token_bytes(32)).decode("ascii")
    sample = b"Cedelia Cloud zero-knowledge AES-256-GCM test \xc3\xa9\xc3\xa0\xc3\xa7!"
    ct = encrypt_aes_gcm(sample, key_b64)
    assert ct.startswith(MAGIC) and sample not in ct
    pt = decrypt_aes_gcm(ct, key_b64)
    assert pt == sample
    print("CEDELIA_BRIDGE_V02_AES256GCM_SELFTEST_OK")


def main() -> None:
    if "--self-test" in sys.argv:
        self_test()
        return
    if HOST not in ("127.0.0.1", "::1", "localhost"):
        raise SystemExit("Refusing to bind Cedelia Bridge outside loopback interface.")
    CONFIG_PATH.parent.mkdir(parents=True, exist_ok=True)
    srv = ThreadingHTTPServer((HOST, PORT), CedeliaBridgeHandler)
    print(f"Cedelia Bridge v0.2 listening on http://{HOST}:{PORT}/ (cloud={CLOUD_BASE})", flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()

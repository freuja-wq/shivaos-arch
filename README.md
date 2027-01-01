# ShivaOS Arch (Prototype) — Pure Arch Linux + KDE Plasma 6 Wayland

Édition expérimentale **séparée** de **ShivaOS 45.2 (Fedora bootc)** — zéro modification sur le repo `shivaos-45`.

## Inclus
- **`profile/`** : profil `archiso` pur Arch Linux + **KDE Plasma 6 Wayland** + stack gaming (`steam`, `lutris`, `gamemode`, `mangohud`, `gamescope`, `mesa`, `vulkan-*`).
- **`profile/airootfs/usr/bin/shivaos-portal`** : **ShivaOS Portal v7 + Wizard 3 étapes** adapté pour Arch (`checkupdates`, `pacman -Syu`, `snapper list`, Battle.net `D3D Extras` corrigé via GitHub `lutris/d3d_extras v2.tar.xz`).
- **`profile/airootfs/etc/skel/.config/kxkbrc`** : les **9 dispositions clavier** pré-chargées pour bascule instantanée `busctl setLayout` dans Wayland.
- **`profile/airootfs/usr/bin/cedelia-bridge`** : **Cedelia Bridge v0.2** (`systemd --user`, KWallet / AES-256-GCM).
- **Branding 45.2** : logo `S` vectoriel, fond d’écran 4K, Plymouth, Discord SVG bleu.
- **`pkgbuilds/cedelia-browser-bin/PKGBUILD`** : repackage le RPM officiel **`cedelia-browser-1.0.1-1.fc45`** sur Arch avec `chrome-sandbox` en `4755 root:root` (sans `--no-sandbox`).
- **`installer/shivaos-install.sh`** : installateur OEM Btrfs (`@`, `@home`, `@snapshots`) + GRUB `ShivaOS Arch` + `shiva`/`shiva`.
- **`.github/workflows/build-arch-iso.yml`** : build CI automatisé via `mkarchiso` dans `archlinux:latest`.

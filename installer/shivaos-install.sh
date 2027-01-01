#!/usr/bin/env bash
# ShivaOS Arch — Simple OEM Installer (Btrfs + Snapper + KDE Plasma 6 + ShivaOS Wizard)
# Supports interactive mode OR non-interactive mode: shivaos-install --yes /dev/sdX
set -euo pipefail

AUTO_YES=0
DISK=""
if [[ "${1:-}" == "--yes" ]]; then
  AUTO_YES=1
  DISK="${2:-}"
fi

echo "=========================================="
echo "  SHIVAOS ARCH — Installateur OEM (KDE 6) "
echo "=========================================="
if [[ "$AUTO_YES" -eq 0 ]]; then
  lsblk -d -o NAME,SIZE,MODEL,TYPE | grep -E 'NAME|disk'
  read -rp "Disque cible (ex: /dev/sda ou /dev/nvme0n1) : " DISK
  test -b "$DISK" || { echo "Disque invalide : $DISK"; exit 1; }
  read -rp "Confirmer l'effacement COMPLET de $DISK ? (taper OUI) : " CONFIRM
  [[ "$CONFIRM" == "OUI" ]] || { echo "Annulé."; exit 0; }
else
  test -b "$DISK" || { echo "Disque invalide : $DISK"; exit 1; }
fi

if [[ "$DISK" == *"nvme"* || "$DISK" == *"mmcblk"* ]]; then
  P1="${DISK}p1"; P2="${DISK}p2"
else
  P1="${DISK}1";  P2="${DISK}2"
fi

echo "[1/5] Partitionnement GPT (EFI 512M + Btrfs)..."
parted -s "$DISK" mklabel gpt
parted -s "$DISK" mkpart EFI fat32 1MiB 513MiB
parted -s "$DISK" set 1 esp on
parted -s "$DISK" mkpart ROOT btrfs 513MiB 100%
mkfs.fat -F32 "$P1"
mkfs.btrfs -f -L SHIVAOS_ARCH "$P2"

echo "[2/5] Sous-volumes Btrfs (@, @home, @snapshots)..."
mount "$P2" /mnt
btrfs subvolume create /mnt/@
btrfs subvolume create /mnt/@home
btrfs subvolume create /mnt/@snapshots
umount /mnt
mount -o compress=zstd,subvol=@ "$P2" /mnt
mkdir -p /mnt/{home,.snapshots,boot/efi}
mount -o compress=zstd,subvol=@home "$P2" /mnt/home
mount -o compress=zstd,subvol=@snapshots "$P2" /mnt/.snapshots
mount "$P1" /mnt/boot/efi

echo "[3/5] Installation de la base Arch + KDE Plasma 6 + Gaming..."
pacstrap -K /mnt base linux linux-firmware btrfs-progs snapper snap-pac grub-btrfs qt6-tools grub efibootmgr \
  networkmanager sudo pipewire pipewire-pulse wireplumber \
  plasma-desktop plasma-nm plasma-pa kwin sddm konsole dolphin kate ark flatpak \
  python python-gobject python-cryptography gtk3 libsecret pacman-contrib \
  mesa vulkan-radeon vulkan-intel lib32-mesa lib32-vulkan-radeon lib32-vulkan-intel \
  steam lutris gamemode mangohud gamescope

genfstab -U /mnt >> /mnt/etc/fstab

echo "[4/5] Copie du branding ShivaOS, Portal, Bridge & 9 claviers..."
cp -a /usr/bin/shivaos-portal /mnt/usr/bin/shivaos-portal
cp -a /usr/bin/cedelia-bridge /mnt/usr/bin/cedelia-bridge
cp -a /usr/lib/systemd/user/cedelia-bridge.service /mnt/usr/lib/systemd/user/
cp -a /usr/share/pixmaps/shivaos-* /mnt/usr/share/pixmaps/
cp -a /usr/share/wallpapers/ShivaOS /mnt/usr/share/wallpapers/
cp -a /usr/share/icons/hicolor/scalable/apps/shivaos-discord.svg /mnt/usr/share/icons/hicolor/scalable/apps/
cp -a /etc/skel/.config/kxkbrc /mnt/etc/skel/.config/kxkbrc

echo "[5/5] Configuration OEM (shiva/shiva + autologin Wizard + GRUB)..."
arch-chroot /mnt bash -euo pipefail <<'CHROOT'
ln -sf /usr/share/zoneinfo/Europe/Paris /etc/localtime
hwclock --systohc
echo "shivaos-arch" > /etc/hostname
sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /etc/sudoers
useradd -m -G wheel -s /bin/bash shiva
echo "shiva:shiva" | chpasswd
passwd -l root
mkdir -p /etc/sddm.conf.d
cat > /etc/sddm.conf.d/shivaos-firstboot.conf <<'SDDM'
[Autologin]
User=shiva
Session=plasma
SDDM
systemctl enable NetworkManager sddm grub-btrfsd.service || systemctl enable NetworkManager sddm
grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=ShivaOS-Arch
sed -i 's/^GRUB_DISTRIBUTOR=.*/GRUB_DISTRIBUTOR="ShivaOS Arch"/' /etc/default/grub
grub-mkconfig -o /boot/grub/grub.cfg
CHROOT

echo "=========================================="
echo "  Terminé ! Tu peux redémarrer (reboot).  "
echo "  Login par défaut : shiva / shiva        "
echo "=========================================="

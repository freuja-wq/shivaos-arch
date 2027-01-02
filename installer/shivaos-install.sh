#!/usr/bin/env bash
# ShivaOS Arch — Simple OEM Installer (Btrfs + Snapper + KDE Plasma 6 + ShivaOS Wizard)
# Supports interactive mode OR non-interactive mode: shivaos-install --yes /dev/sdX
set -euo pipefail

AUTO_YES=0
DISK=""
GPU="amd"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes) AUTO_YES=1; DISK="${2:-}"; shift 2 ;;
    --gpu) GPU="${2:-amd}"; shift 2 ;;
    *) shift ;;
  esac
done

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

GPU_PKGS="mesa vulkan-radeon vulkan-intel lib32-mesa lib32-vulkan-radeon lib32-vulkan-intel"
if [[ "$GPU" == "nvidia" ]]; then
  echo "[GPU] Mode NVIDIA sélectionné (nvidia-open + Vulkan lib32)"
  GPU_PKGS="mesa nvidia-open nvidia-utils lib32-nvidia-utils nvidia-settings vulkan-icd-loader lib32-vulkan-icd-loader"
else
  echo "[GPU] Mode AMD / Intel sélectionné (Mesa + Vulkan lib32)"
fi

echo "[3/5] Installation de la base Arch + KDE Plasma 6 + Gaming + ShivaOS..."
pacstrap -C /etc/pacman.conf -K /mnt base linux linux-firmware btrfs-progs snapper snap-pac grub-btrfs qt6-tools grub efibootmgr os-prober ntfs-3g \
  networkmanager bluez bluez-utils bluedevil sudo pipewire pipewire-pulse wireplumber \
  plasma-desktop plasma-nm plasma-pa kwin sddm konsole dolphin kate ark discover spectacle flatpak noto-fonts noto-fonts-cjk noto-fonts-emoji \
  python python-gobject python-cryptography gtk3 libsecret pacman-contrib goverlay \
  $GPU_PKGS \
  steam lutris umu-launcher gamemode mangohud gamescope \
  shivaos-core cedelia-browser-bin

genfstab -U /mnt >> /mnt/etc/fstab

echo "[4/5] Configuration du dépôt [shivaos] & [multilib] pour les futures MAJ pacman -Syu..."
cp -f /etc/pacman.conf /mnt/etc/pacman.conf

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
systemctl enable NetworkManager sddm bluetooth grub-btrfsd.service || systemctl enable NetworkManager sddm
grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=ShivaOS-Arch
sed -i 's/^GRUB_DISTRIBUTOR=.*/GRUB_DISTRIBUTOR="ShivaOS Arch"/' /etc/default/grub
sed -i 's/^#\?GRUB_DISABLE_OS_PROBER=.*/GRUB_DISABLE_OS_PROBER=false/' /etc/default/grub
if ! grep -q '^GRUB_DISABLE_OS_PROBER=' /etc/default/grub; then echo 'GRUB_DISABLE_OS_PROBER=false' >> /etc/default/grub; fi
if ! grub-mkconfig -o /boot/grub/grub.cfg; then
  if [[ -s /boot/grub/grub.cfg.new ]]; then
    echo "[GRUB] grub-mkconfig a retourne une alerte (loop ISO probable) : promotion de grub.cfg.new -> grub.cfg"
    mv -f /boot/grub/grub.cfg.new /boot/grub/grub.cfg
  else
    echo "[GRUB] Nouvelle tentative sans os-prober pendant l'install live..."
    GRUB_DISABLE_OS_PROBER=true grub-mkconfig -o /boot/grub/grub.cfg
  fi
fi
if [[ -s /boot/grub/grub.cfg.new && ! -s /boot/grub/grub.cfg ]]; then
  mv -f /boot/grub/grub.cfg.new /boot/grub/grub.cfg
fi
test -s /boot/grub/grub.cfg || { echo "ERREUR: /boot/grub/grub.cfg manquant ou vide !"; exit 1; }
rm -f /boot/grub/grub.cfg.new /boot/grub/grub-btrfs.new
CHROOT

echo "[6/6] Synchronisation disque et démontage propre (/mnt)..."
sync
umount -R /mnt || true
sync

echo "=========================================="
echo "  Terminé ! Tu peux redémarrer (reboot).  "
echo "  Login par défaut : shiva / shiva        "
echo "=========================================="

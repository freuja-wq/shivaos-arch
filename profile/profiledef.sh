#!/usr/bin/env bash
# ShivaOS Arch (KDE Plasma 6 Wayland Gaming) — archiso profiledef.sh
iso_name="shivaos-arch"
iso_label="SHIVAOS_ARCH_$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y%m)"
iso_publisher="ShivaOS <https://shivaos.com>"
iso_application="ShivaOS Arch KDE Gaming Live/Install ISO"
iso_version="$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y.%m.%d)"
install_dir="arch"
buildmodes=('iso')
bootmodes=('bios.syslinux.mbr' 'bios.syslinux.eltorito'
           'uefi-x64.systemd-boot.esp' 'uefi-x64.systemd-boot.eltorito')
arch="x86_64"
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '15' '-b' '1M')
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/root"]="0:0:750"
  ["/usr/bin/shivaos-portal"]="0:0:755"
  ["/usr/bin/cedelia-bridge"]="0:0:755"
  ["/usr/bin/shivaos-install"]="0:0:755"
  ["/usr/bin/shivaos-install-gui"]="0:0:755"
)

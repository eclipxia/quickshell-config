#!/usr/bin/env bash
# Installs Dolphin with all its optional features on Fedora and sets it as the default file manager.
set -euo pipefail

PKGS=(
  dolphin dolphin-plugins baloo-widgets kf6-baloo kf6-baloo-file
  ffmpegthumbs kdegraphics-thumbnailers kdesdk-thumbnailers
  kf6-kimageformats qt6-qtimageformats
  ark konsole kompare
  kio-extras kio-admin kio-fuse kio-gdrive
  kdenetwork-filesharing samba-client kf6-purpose
)

echo "==> Installing packages (sudo password required)"
sudo dnf install -y "${PKGS[@]}"

echo "==> Setting Dolphin as default file manager"
xdg-mime default org.kde.dolphin.desktop inode/directory

echo "==> Enabling Baloo file indexing"
if command -v balooctl6 >/dev/null; then
  balooctl6 enable || true
elif command -v balooctl >/dev/null; then
  balooctl enable || true
fi

echo "==> Done. Launch Dolphin, then enable plugins under"
echo "    Settings > Configure Dolphin > Context Menu, and panels under View > Panels."

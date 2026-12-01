#!/bin/bash
# Install the pinned editor and just the Linux release template.
set -euo pipefail
# Debian may mount /tmp as a small tmpfs; the templates archive exceeds 1 GiB.
tmp=$(mktemp -d /var/tmp/hwe-godot.XXXXXXXX)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
base=https://github.com/godotengine/godot/releases/download/4.7.1-stable
templates=/home/hwe-deploy/.local/share/godot/export_templates/4.7.1.stable
curl -fLsS --retry 3 "$base/Godot_v4.7.1-stable_linux.x86_64.zip" -o editor.zip
curl -fLsS --retry 3 "$base/Godot_v4.7.1-stable_export_templates.tpz" -o templates.zip
echo '4ccdab7a48eeccbe8819a2fc1f6262f8d72065d98601bcb3743fcbd7ebd39f373758a788ee3293a05ec5b2c48538266c437404312e372225cd2df273945a2de9  editor.zip' | sha512sum -c -
echo 'afcc83d8d3d298038f19c58744a0d660fa75dd4baa33cb55d1011bb2565a2a8c2381728924564cb909e37c205a23f21b521b23bd057993afd43ae4da0b2f9d47  templates.zip' | sha512sum -c -
unzip -q editor.zip
install Godot_v4.7.1-stable_linux.x86_64 /usr/local/bin/godot
sudo -Hu hwe-deploy mkdir -p "$templates"
unzip -jq templates.zip templates/linux_release.x86_64
install -m 644 linux_release.x86_64 "$templates/"

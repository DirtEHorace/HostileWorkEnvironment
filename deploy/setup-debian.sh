#!/bin/bash
# Run as root from a copy of this directory on the target Debian server.
set -euo pipefail
cd "$(dirname "$0")"
apt-get update -q
apt-get install -y git curl unzip libfontconfig1 ca-certificates iproute2 sudo
for user in hwe hwe-deploy; do
  id "$user" >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin "$user"
done
install -d -o hwe-deploy -g hwe-deploy -m 700 /home/hwe-deploy
if [[ $(godot --version 2>/dev/null || true) != 4.7.1.stable.* || ! -f /home/hwe-deploy/.local/share/godot/export_templates/4.7.1.stable/linux_release.x86_64 ]]; then
  bash install-godot.sh
fi
install -d -o hwe-deploy -g hwe-deploy -m 755 /opt/hwe /opt/hwe/releases
install -m 755 hwe-update /usr/local/bin/
install -m 644 hwe.service hwe-update.service hwe-update.timer /etc/systemd/system/
rule=$(mktemp)
trap 'rm -f "$rule"' EXIT
echo 'hwe-deploy ALL=(root) NOPASSWD: /usr/bin/systemctl restart hwe.service' > "$rule"
visudo -cf "$rule"
install -m 440 "$rule" /etc/sudoers.d/hwe-deploy
systemctl daemon-reload
systemctl enable hwe.service
systemctl enable --now hwe-update.timer
if command -v ufw >/dev/null && ufw status | grep -q '^Status: active'; then ufw allow 7777/udp; fi

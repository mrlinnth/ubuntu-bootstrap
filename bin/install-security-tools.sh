#!/usr/bin/env bash
# Install rkhunter, debsums and ClamAV, then install the weekly scan.
# Usage: sudo ./install-security-tools.sh
set -euo pipefail

if [ "$EUID" -ne 0 ]; then
  echo "Run with sudo." >&2
  exit 1
fi

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y rkhunter debsums clamav

# Baseline of current system file properties. rkhunter warns when these change.
# Run this only on a system you trust (fully updated, no known compromise).
rkhunter --propupd

# The scan runs as root, so keep a root-owned copy outside the user's home.
install -o root -g root -m 700 "$SCRIPT_DIR/security-scan.sh" /usr/local/sbin/security-scan

# Every Saturday at 02:00 server time.
cat >/etc/cron.d/security-scan <<'EOF'
0 2 * * 6 root /usr/local/sbin/security-scan
EOF
chmod 644 /etc/cron.d/security-scan

echo
echo "Done. ClamAV downloads its virus database in the background."
echo "Check it with: systemctl status clamav-freshclam"
echo "Test a scan now with: sudo /usr/local/sbin/security-scan"

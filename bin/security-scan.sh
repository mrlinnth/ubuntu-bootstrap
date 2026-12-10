#!/usr/bin/env bash
# Weekly security scan for this server. Runs as root from /etc/cron.d/security-scan.
# Writes one report per run to $REPORT_DIR, readable by $OWNER.
set -uo pipefail

OWNER=claude
REPORT_DIR=/home/claude/reports
STATE_DIR=/var/lib/security-scan
CLAM_PATHS=(/home/claude/work /var/lib/docker/volumes)
KEEP_DAYS=90

report="$REPORT_DIR/security-$(date +%F).txt"
mkdir -p "$REPORT_DIR" "$STATE_DIR"
exec >"$report" 2>&1

section() { printf '\n===== %s =====\n' "$1"; }

echo "Security scan for $(hostname) at $(date -Is)"

section "rkhunter (warnings only)"
rkhunter --check --sk --rwo --nocolors || true

section "debsums: changed package files"
debsums -s || true

section "ClamAV: infected files"
paths=()
for p in "${CLAM_PATHS[@]}"; do [ -d "$p" ] && paths+=("$p"); done
if ! ls /var/lib/clamav/daily.c[vl]d >/dev/null 2>&1; then
  echo "ClamAV database missing, scan skipped. Check: systemctl status clamav-freshclam"
elif [ ${#paths[@]} -eq 0 ]; then
  echo "No scan paths exist, scan skipped."
else
  clamscan -r -i --exclude-dir='/(node_modules|\.git)$' "${paths[@]}" || true
fi

section "Users with UID 0"
awk -F: '$3 == 0 {print $1}' /etc/passwd

section "SSH authorized_keys"
for f in /root/.ssh/authorized_keys /home/*/.ssh/authorized_keys; do
  [ -f "$f" ] || continue
  echo "$f (modified $(date -r "$f" +%F))"
  ssh-keygen -lf "$f" 2>&1 | sed 's/^/  /'
done

section "SSH logins accepted in the last 7 days"
journalctl -u ssh --since "7 days ago" --no-pager 2>/dev/null | grep 'Accepted' | awk '{print $1, $2, $3, $9, $11}' | sort | uniq -c || true

section "User crontabs"
for u in $(cut -d: -f1 /etc/passwd); do
  crontab -l -u "$u" 2>/dev/null | grep -Ev '^\s*(#|$)' | sed "s/^/[$u] /"
done

section "System cron files changed in the last 7 days"
find /etc/cron* /var/spool/cron -type f -mtime -7 2>/dev/null

section "Systemd timers"
systemctl list-timers --all --no-pager

section "Files in /etc changed in the last 7 days"
find /etc -xdev -type f -mtime -7 2>/dev/null | sort

section "SUID files: changes since last run"
find / -xdev -perm -4000 -type f 2>/dev/null | sort >"$STATE_DIR/suid.new"
if [ -f "$STATE_DIR/suid.last" ]; then
  diff "$STATE_DIR/suid.last" "$STATE_DIR/suid.new" || true
else
  echo "First run: baseline saved ($(wc -l <"$STATE_DIR/suid.new") files)."
fi
mv "$STATE_DIR/suid.new" "$STATE_DIR/suid.last"

section "Listening ports"
ss -tulpn

section "Running Docker containers"
command -v docker >/dev/null && docker ps --format '{{.Names}}\t{{.Image}}\t{{.Status}}'

section "Top 15 processes by CPU"
ps aux --sort=-%cpu | head -16

echo
echo "Scan finished at $(date -Is)"

chown "$OWNER:$OWNER" "$report"
chmod 600 "$report"
find "$REPORT_DIR" -name 'security-*.txt' -mtime +"$KEEP_DAYS" -delete

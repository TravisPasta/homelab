#!/bin/bash
# Install the root half of the monitoring stack (homelab). Once:
#   sudo bash ~/monitoring-root-setup/install.sh
#
# 1. installs smartmontools, and switches its own smartd daemon off --
#    Prometheus does the alerting
# 2. installs tserver-smart and its timer (every 30 min), which write the
#    SMART readings to /var/lib/node-exporter-textfile/smart.prom for
#    node_exporter. Sleeping USB drives are not woken.
# 3. runs it once and shows the result
# 4. updates the backup's excludes.txt, so the monitoring history (Prometheus,
#    Loki) stays out of restic
#
# Copies everything to root-owned places, so editing this folder afterwards
# changes nothing that runs. Safe to run again.
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

[ "$(id -u)" -eq 0 ] || {
	echo "run with sudo"
	exit 1
}
src=$(cd "$(dirname "$0")" && pwd)

echo "== checking the drafts"
bash -n "$src/sbin/tserver-smart"
systemd-analyze verify "$src/systemd/tserver-smart.service" "$src/systemd/tserver-smart.timer" 2>&1 |
	grep -v 'tserver-smart' || true

echo "== installing smartmontools"
DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends smartmontools jq >/dev/null
smartctl --version | head -n1
# smartd would poll the same disks and mail root; Prometheus alerts instead.
systemctl disable --now smartmontools.service 2>/dev/null || systemctl disable --now smartd.service 2>/dev/null || true
echo "  smartd: $(systemctl is-enabled smartmontools.service 2>/dev/null || echo n/a)"

echo "== script and timer"
install -o root -g root -m 0755 "$src/sbin/tserver-smart" /usr/local/sbin/tserver-smart
install -o root -g root -m 0644 "$src/systemd/tserver-smart.service" /etc/systemd/system/tserver-smart.service
install -o root -g root -m 0644 "$src/systemd/tserver-smart.timer" /etc/systemd/system/tserver-smart.timer
install -d -o root -g root -m 0755 /var/lib/node-exporter-textfile
install -d -o root -g root -m 0700 /var/lib/tserver-smart
systemctl daemon-reload
systemctl enable --now tserver-smart.timer
systemctl list-timers tserver-smart.timer --no-pager | sed -n 2p

echo "== first run"
systemctl start tserver-smart.service
grep -E '^smart_(device_info|device_health_ok|temperature_celsius|device_active|device_readable)' \
	/var/lib/node-exporter-textfile/smart.prom || echo "  (no SMART lines -- see: tserver-smart --print)"

echo "== backup excludes"
if [ -d /etc/tserver-backup ]; then
	if cmp -s "$src/excludes.txt" /etc/tserver-backup/excludes.txt; then
		echo "  already current"
	else
		diff -u /etc/tserver-backup/excludes.txt "$src/excludes.txt" || true
		install -o root -g root -m 0644 "$src/excludes.txt" /etc/tserver-backup/excludes.txt
		echo "  installed; the next backup leaves the monitoring history out"
	fi
else
	echo "  /etc/tserver-backup does not exist (no backup installed); skipped"
fi

echo "== done"

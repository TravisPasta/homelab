#!/bin/bash
# Install the tserver backup (every second night).
#   sudo bash files/backup/install.sh   (from a copy of this folder on the server)
#
# Copies everything to root-owned places, so editing this folder afterwards
# changes nothing that runs. It does NOT start the first (long) backup;
# start that with `sudo systemctl start --no-block tserver-backup.service`.
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

[ "$(id -u)" -eq 0 ] || {
	echo "run with sudo"
	exit 1
}
src=$(cd "$(dirname "$0")" && pwd)
for m in /mnt/backup /mnt/media; do
	mountpoint -q "$m" || {
		echo "$m is not mounted"
		exit 1
	}
done

echo "== checking the drafts"
for f in "$src"/sbin/*; do
	bash -n "$f"
done
bash -n "$src/etc/backup.conf"

echo "== installing restic and sqlite3"
DEBIAN_FRONTEND=noninteractive apt-get install -y -q restic sqlite3 jq >/dev/null
restic version

echo "== config and password"
install -d -o root -g root -m 0700 /etc/tserver-backup
install -o root -g root -m 0644 "$src/etc/backup.conf" /etc/tserver-backup/backup.conf
install -o root -g root -m 0644 "$src/etc/excludes.txt" /etc/tserver-backup/excludes.txt
if [ ! -s /etc/tserver-backup/restic-password ]; then
	[ -s "$src/restic-password" ] || {
		echo "restic-password is missing from $src"
		exit 1
	}
	install -o root -g root -m 0600 "$src/restic-password" /etc/tserver-backup/restic-password
fi
# The password now lives in /etc and in the Ansible vault; not in a home dir.
[ -f "$src/restic-password" ] && shred -u "$src/restic-password"

echo "== scripts and directories"
for f in "$src"/sbin/*; do
	install -o root -g root -m 0755 "$f" "/usr/local/sbin/$(basename "$f")"
	echo "  /usr/local/sbin/$(basename "$f")"
done
install -d -o root -g root -m 0700 /var/backups/tserver /var/cache/restic
install -d -o root -g root -m 0755 /var/lib/tserver-backup
touch /var/log/tserver-backup.log
chown root:adm /var/log/tserver-backup.log
chmod 0640 /var/log/tserver-backup.log

source /etc/tserver-backup/backup.conf
export RESTIC_PASSWORD_FILE=$PASSWORD_FILE RESTIC_CACHE_DIR=$CACHE_DIR

echo "== self-test: restic on the NTFS backup drive"
selftest=$(dirname "$REPO")/.restic-selftest-$$
rm -rf "$selftest"
RESTIC_REPOSITORY=$selftest restic init --quiet
RESTIC_REPOSITORY=$selftest restic backup --quiet /etc/tserver-backup/backup.conf
RESTIC_REPOSITORY=$selftest restic restore --quiet latest --target "$selftest-restore"
cmp /etc/tserver-backup/backup.conf "$selftest-restore/etc/tserver-backup/backup.conf"
RESTIC_REPOSITORY=$selftest restic check --quiet --read-data
rm -rf "$selftest" "$selftest-restore"
echo "  init, backup, restore, compare and check all work on $(dirname "$REPO")"

echo "== repository"
if [ -f "$REPO/config" ]; then
	echo "  $REPO already exists, leaving it as it is"
else
	RESTIC_REPOSITORY=$REPO restic init
fi

echo "== timer"
install -o root -g root -m 0644 "$src/systemd/tserver-backup.service" /etc/systemd/system/
install -o root -g root -m 0644 "$src/systemd/tserver-backup.timer" /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now tserver-backup.timer
# No `| head` here: with pipefail, systemctl's broken pipe would abort the
# installer.
systemctl list-timers tserver-backup.timer --no-pager --no-legend || true

echo
echo "Installed. Nothing has been backed up yet: the first run (~625 GB, several"
echo "hours) is started separately and then runs every second night at 03:30."

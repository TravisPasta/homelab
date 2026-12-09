# Backup for tserver (every second night)

Installed by hand, as root: copy this folder to the server and run
`sudo bash install.sh` there (see "Reinstalling" below).

## What it does

Every second night at 03:30, `restic` saves the server's data to
`/mnt/backup/restic-tserver`. The repository is deduplicated (identical
data is stored once), compressed and encrypted.

1. **Refuses to run** if either external drive is missing or the backup drive
   has less than 20 GB free. A missing source drive would otherwise be saved
   as an empty folder, and three nights later the last good copy would be gone.
2. **Consistent database copies first**, into `/var/backups/tserver` (SSD,
   root-only):
   - SQLite via its online backup, each checked afterwards: Vaultwarden, Home
     Assistant (two databases), Jellyfin.
   - Postgres via `pg_dump`: Immich, HedgeDoc.
   - A failed copy keeps the previous night's good one and marks the run as
     failed.
3. **The backup itself** (see `etc/backup.conf` and `etc/excludes.txt`).
4. **Keeps 4 daily and 4 weekly versions**, deletes the rest, and checks
   the repository. At least once a week it also re-reads 2% of the stored
   data to catch disk rot.

## Space

| What | Size |
|---|---|
| Immich originals: 452 GB known to Immich + ~130 GB of files only on disk (the ~420 GB of `name.mp4` / `name+1.mp4` duplicates are stored once) | ~580 GB |
| Everything else: Jellyfin 1.8 GB, Home Assistant, Vaultwarden, HedgeDoc, CouchDB, Grafana, `/etc`, … | ~45 GB |
| **First backup** | **~625 GB** of the 775 GB free on backup drive |
| Each further run (every second night) | only what changed since, typically 0.5–2 GB |
| **All kept versions (about a month back)** | ~630–655 GB |

**Not included** (replaceable or regenerated): films and series (~545 GB),
container images (55 GB), Immich's transcoded videos and thumbnails, the AI
model cache, monitoring history, the Git checkouts Ansible rebuilds.

## What happens with old versions

A "version" is a complete point-in-time view, but because of deduplication it
only costs the data that changed. The backup runs every second night, and
after each run restic keeps:

- **4 daily versions**: the 4 newest runs, so about the last 8 days, every
  second day;
- **4 weekly versions**: the newest run of each of the last 4 weeks, so about
  a month back.

A run can count as both, so there are usually 6–8 versions. Anything older
is forgotten, and the prune that follows deletes the data only those old
versions still referenced. Both numbers are one line each in
`backup.conf` (`KEEP_DAILY`, `KEEP_WEEKLY`).

## Limits, honestly

- **Same building, same server.** This protects against a failed drive, an
  accidental deletion and a bad update. It does **not** protect against fire,
  theft, a power surge, or someone with root on the server. An offsite copy
  (e.g. a small storage box) would close that gap later.
- **The password** is in `/etc/tserver-backup/restic-password` and in
  homelab's vault (`vault_restic_password`). Without it the backup
  cannot be read.
- **Headroom is ~150 GB.** New photos eat into it. When the drive gets tight,
  delete old one-off snapshots on the backup drive (`preupgrade-*`), or move
  the repository to a bigger disk.

## Commands

| `sudo …` | |
|---|---|
| `tserver-backup-status` | Last run, versions kept, space, database copies, log |
| `tserver-backup-restore-test` | Restores the database copies, three random photos and Vaultwarden's key into a throwaway folder and verifies them |
| `systemctl start --no-block tserver-backup.service` | Run a backup now, in the background |

## Restoring, by hand

```bash
sudo -i
export RESTIC_REPOSITORY=/mnt/backup/restic-tserver RESTIC_PASSWORD_FILE=/etc/tserver-backup/restic-password
restic snapshots                                   # pick a version
restic restore latest --target /var/tmp/restore --include /home/homelab/vaultwarden-data
```

Stop the service, copy the restored files back, and for a database use the
consistent copy from `/var/backups/tserver` (SQLite) or load the `.sql.gz`
dump (Postgres) rather than the live file.

## Reinstalling from homelab

This folder is the source of truth. On a rebuilt server (or to apply a change), copy `files/backup/` to the
server and run `sudo bash install.sh` there. On a machine with no
`/etc/tserver-backup/restic-password` yet, first write the vault's
`vault_restic_password` into a file `restic-password` (mode 600) next to
`install.sh`: the installer moves it into place and shreds the copy. With a
fresh password, the existing repository could not be opened.

# Home Server Update Protocol — `tserver`

Copy per round, date it `YYYY-MM-DD`, tick as you go, keep it as the record.

Commands run from the repository root. Every version lives in
`group_vars/all/versions.yml`. Most of this is automated now (Renovate and the
weekly update run); the checklist is for the round by hand that reviews what
the automation did and takes the updates it holds back.

# Preliminary

- [ ] Last log committed; no unmerged PRs
- [ ] `git status && git pull` clean on `main`
- [ ] `.vaultkey` still backed up **off** this machine
- [ ] `ssh homelab@10.8.0.1 'uptime; df -hT | grep -v tmpfs'`
- [ ] `systemctl --user list-units --failed` is empty
- [ ] Last backup is recent and `result=ok`: `sudo tserver-backup-status`
      (runs every second night; a stateful update still gets its own
      pre-upgrade snapshot on top)

# Check Newest Versions

Renovate does this part every morning, and the weekly update run deploys what
it merged on Monday (05:15 UTC) and reports on Telegram — see
[`roles/update_run`](../roles/update_run/README.md). A round by hand is now
mostly reading that summary and the open PRs.

- [ ] Last Monday's Telegram summary read; nothing 🔴 or ⏸ (on hold) left open

- [ ] Self-merging updates (patch releases, plus minor ones of copyparty,
      Renovate itself, node_exporter, the podman exporter and Alloy) merged
      by themselves, together as "Update self-merging versions", and the
      weekly run deployed them. Never a major update, nor a minor one below
      1.0: those always wait for review
- [ ] `needs-review` PRs read and either merged or closed with a reason;
      a merge is deployed the next Monday, or now with
      `systemctl --user start tserver-update.service`
- [ ] Immich PRs never merge by themselves: read **every** release note
      between the running and the new version, then merge
- [ ] Home Assistant PRs for a new monthly release never merge by
      themselves: read the "Backward-incompatible changes" of every release
      in between for the integrations in use (ZHA, WiZ, Telegram bot, mobile
      app, Wake-on-LAN, rest_command, HACS), then merge. Afterwards update
      the HACS cards and check Settings -> Repairs
- [ ] Not watched by Renovate, still by hand: the database images

The list below is the reference for those by-hand checks and for reading a
PR's release notes; bump in `group_vars/all/versions.yml`.

- [ ] [self_website](https://github.com/TravisPasta/self_website/releases) → `self_website_version`
    - `v1.0` is up to date
    - `v1.0` is up to date
    - `v1.0` is up to date — one tag builds both images
- [ ] [jellyfin](https://github.com/jellyfin/jellyfin/releases) → `jellyfin_version`
    - `12.0` is up to date
    - Read the release **blog post**: minimum-version and migration-aborting prereqs live there, not in the notes
    - `4.0.20.3014-ls329`, deployed by the weekly run on 2026-10-26
    - `6.3.0.10514-ls315` is up to date — `6.4.x` are prereleases
    - `2.5.2.5491-ls158` is up to date — `2.6.x` are prereleases
- [ ] [copyparty](https://github.com/9001/copyparty/releases) → `copyparty_version`
    - `1.20.26` is up to date
    - Check [its advisories](https://github.com/9001/copyparty/security) too; it ships security fixes often

Media stack rules: nothing auto-updates, **one service per run**, back up first,
and check whatever the notes say was removed against the live config.

# Converge

- [ ] `ansible-playbook site.yml -l tserver --check --diff`
- [ ] `ansible-playbook site.yml -l tserver --diff`
- [ ] Run it again → **`changed=0`**. Anything changed twice in a row is a bug

Single service: `--tags <name>`. Groups: `--tags website` / `--tags media`.

# Websites

## self-website

- [ ] `--tags self-website` check, then apply
- [ ] <https://example.com> → 200 (`/play` 301→`/play/` is normal nginx)

## visit

- [ ] `--tags visit` check, then apply; the hosts have to sign in again
- [ ] <https://visit.example.com/healthz> and <https://host.visit.example.com/healthz> → 200

# Media Stack

## jellyfin

- [ ] Release **blog** read: minimum version, and prereqs that abort the migration
    - usernames must be unique case-insensitively, or the migration fails
    - third-party plugins do not survive a major
- [ ] `systemctl --user stop jellyfin.service`, then `podman volume export jellyfinConfig` into `/mnt/backup/preupgrade-jellyfin-<ver>/`
    - a live copy leaves the database locked and may be unrecoverable
- [ ] Bump, `--tags jellyfin` check, then apply
- [ ] `journalctl --user -u jellyfin.service -f | grep -iE 'migrat|error'` while it runs
- [ ] Restart once → zero `[ERR]` lines since that start
- [ ] <https://jelly.example.com> → 200, library lists content, a user can log in
    - item counts shift on migrations; do not expect them identical
- [ ] Full library scan if the release asks for it — Dashboard → Scheduled Tasks
- [ ] Keep the export. **Rollback needs it**, not a variable revert

# Files

## copyparty

- [ ] Control panel shows no advisory banner (it checks the pinned version itself)
- [ ] Bump, `--tags copyparty` check, then apply
    - nothing to back up: the index and thumbnails in `copyparty-hist` rebuild from the drives
- [ ] Over WireGuard, <http://10.8.0.1:3923> → login works, both drives list, `/media/immich` stays 403
- [ ] Still not public: no `files.`/copyparty vhost in the Caddyfile, and the log shows real client IPs (`10.8.0.x`, `192.168.1.x`), never `10.0.2.100`

# Host

- [ ] `sudo apt update && sudo apt list --upgradable`, apply if appropriate
      (needs the sudo password)
- [ ] `ls /var/run/reboot-required`
- [ ] If rebooted: only the 11 Ansible-managed containers self-start —
      `bash ~/restartFiles/All.sh` brings back the rest

# Passwords

## vaultwarden

- [ ] Patch releases deploy themselves on Monday (snapshot of
      `~/vaultwarden-data`, health check on `/alive` and `/api/version`,
      automatic rollback). A minor release is a `needs-review` PR: read its
      notes for database migrations, then merge
- [ ] <https://bitwarden.example.com/alive> → 200, a client syncs
- [ ] Admin page stays off — no `ADMIN_TOKEN` in `site.yml`
- [ ] Sign-ups stay closed: `curl -s https://bitwarden.example.com/api/config | jq .settings.disableUserRegistration` → `true`

# Notes

## hedgedoc

- [ ] Patch releases deploy themselves on Monday (snapshot of the
      `hedgedoc-db-data` volume with both containers stopped, health check on
      `/status` and the app's own version, automatic rollback). A minor
      release is a `needs-review` PR: read its notes for migrations, then merge
- [ ] <https://docs.example.com/status> → 200, an existing guest note
      (permission "Freely") opens and can be edited without signing in.
      Any note set to Freely stays editable by guests; Editable and Locked
      ones are read-only to them, Limited, Protected and Private do not open
- [ ] Still closed to strangers: the start page offers no "New guest note"
      and the sign-in dialog no "Register"
- [ ] Postgres stays on `16-alpine`; a move to 17 is a dump and restore by hand

## couchdb

Obsidian's sync server (Self-hosted LiveSync).

- [ ] Patch releases deploy themselves on Monday (snapshot of the
      `couchdb-data` volume, health check on `/_up`, the `notes` database
      opening and the version, automatic rollback). A minor release is a
      `needs-review` PR: read its notes for changes to the on-disk format or
      to the settings in `files/overrides/couchdb-livesync.ini.j2`, then merge
- [ ] <https://notes.example.com/_up> → 200, `https://notes.example.com/` → 401
- [ ] An edit on the phone shows up on the desktop within seconds (the app
      open on both)

# Photos

## immich

- [ ] Every Immich update is a `needs-review` PR — breaking changes ship even
      in minor releases. Read all release notes in between, including any
      required manual step, then merge. The weekly run deploys server and
      machine learning together (snapshot of the database directory with
      server, machine learning and database stopped; health check on
      `/api/server/ping` and `/api/server/version`; automatic rollback)
- [ ] <https://photos.example.com> → loads, the timeline shows recent photos,
      the phone app syncs
- [ ] Database and Valkey images stay pinned by digest; change them only when
      an Immich release note says so, by hand, with a `pg_dumpall` first

# Monitoring

## prometheus, alertmanager, grafana, loki, alloy, exporters

- [ ] Patch releases deploy themselves on Monday, last in the run (health
      check on each one's reported version; Grafana's database volume is
      snapshotted first). Minor releases of Prometheus, Alertmanager, Loki
      and Grafana are `needs-review` PRs; the exporters and Alloy merge minor
      ones by themselves. The podman exporter stays on 1.x (2.x needs Podman 6)
- [ ] [Grafana](http://10.8.0.1:3000) → dashboard **tserver**: no firing
      alerts, every site up, certificates > 14 days, SMART all OK, backup < 50 h
- [ ] Telegram had no alert you did not act on; nothing silenced and forgotten
      (`podman exec alertmanager amtool --alertmanager.url=http://127.0.0.1:9093 silence query`)
- [ ] `systemctl list-timers tserver-smart.timer` (root timer, installed by hand) still runs

# Housekeeping

- [ ] No unmanaged services left
    - Home Assistant is public: check its security advisories every round
- [ ] Old image tags pruned, but one previous tag per service kept for rollback
- [ ] Old snapshots in `/mnt/backup/` pruned, latest Jellyfin one kept
- [ ] All endpoints 200 — the **Sites** row of the Grafana dashboard checks
- [ ] Anything left undone recorded in [the risk register](DESIGN.md#known-risks)
- [ ] This log committed

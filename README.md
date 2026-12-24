# homelab

Ansible for my home server: one small office PC that runs about twenty
services (photos, passwords, notes, media, home automation and my websites).
One idempotent playbook builds the server from a blank disk and keeps it
maintained. Updates arrive and are deployed without me watching, and they
roll back by themselves when something breaks.

This is a cleaned-up public copy of my private infrastructure repository.
Domains, addresses, keys and secrets are placeholders (`example.com`,
`192.168.1.x`, `10.8.0.x`); the code is what runs.

## What it shows

- **Rootless everything.** Every service is a rootless Podman container,
  declared as a [Quadlet](https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html)
  unit by one role ([`rootless_container`](roles/rootless_container)). There
  is no Docker daemon and no root container, including Home Assistant with its
  Zigbee stick.
- **Pinned versions, updates with automatic rollback.** Every version is
  pinned in [`versions.yml`](group_vars/all/versions.yml). Renovate proposes
  bumps. Safe ones merge by themselves; risky ones wait for review. A weekly
  run on the server deploys them one service at a time:
  snapshot, deploy, health check against the app's own API, and an automatic
  rollback with a hold on that version if the check fails
  ([`update_run`](roles/update_run/README.md)).
- **Monitoring that tells me when something is wrong.** Prometheus,
  Alertmanager, Grafana, Loki and Alloy, plus node, Podman and blackbox
  exporters. A small script adds metrics that no exporter has, such as unit
  restarts, backup age, held updates and SMART values. Alerts go to Telegram,
  with a watchdog as the backstop if the alerting itself is down
  ([`monitoring`](roles/monitoring), [`alerts.yml.j2`](files/monitoring/alerts.yml.j2)).
- **Backups I have restored from.** restic every second night. Consistent
  SQLite and Postgres copies are taken first. The run refuses to start if a
  drive is missing, and 2% of the stored data is re-read every week. A restore
  test pulls real files back out ([`files/backup`](files/backup/README.md)).
- **Secrets stay in Ansible Vault.** The server's own checkout receives only
  the secrets its scheduled runs need.

## How it fits together

```
Internet ──► router ──► Caddy (TLS) ──► 127.0.0.1:<port> ──► rootless Podman units
LAN / WireGuard ──────► Grafana, copyparty (never public)    (Quadlet, systemd --user)

On the server:
  Prometheus   ◄── node / Podman / blackbox exporters, tserver-metrics, SMART
  Loki         ◄── Alloy ◄── the journal
  Alertmanager ──► Telegram ◄── weekly update run, watchdog
  restic       ──► backup drive, every second night

How a new version reaches the server:
  Renovate (daily) ──► PR ──► merges by itself (patch) or waits for review (major, migrations)
  main ──► weekly run: pull, dry run, snapshot, deploy, health check
       ──► healthy, or rolled back and held ──► summary on Telegram
```

## Services

| Service | Notes |
|---|---|
| Website | Built on the server from a pinned git tag of its repository ([`image_build`](roles/image_build)) |
| Visit waitlist | Family and friends say when they want to visit. One image, two containers: a public form behind a shared password, and a view of all entries with a login per host. Entries are confirmed from Telegram; too many wrong passwords lock an address or username until a host lifts it there |
| Immich | Photos; four units on one network, database and Valkey pinned by digest |
| Vaultwarden | Passwords; localhost only, behind Caddy; admin page and sign-ups off, the latter checked against the running server on every manual converge |
| HedgeDoc + Postgres | Notes; the app restarts with its database; no guest notes or registration, accounts are created on the server |
| CouchDB | Obsidian sync (end-to-end encrypted); set up by [`couchdb_livesync`](roles/couchdb_livesync) |
| Jellyfin | Media |
| Home Assistant | Rootless with host networking and only the Zigbee device passed in |
| copyparty | File server over the external drives; LAN and WireGuard only |
| Renovate | A daily job, not a service: a timer starts it and the container exits |
| Monitoring | Prometheus, Alertmanager, Grafana, Loki, Alloy, three exporters |
| Dynamic DNS | Every minute, IPv4 and IPv6 ([`ddns`](roles/ddns)) |

## Layout

```
site.yml                     the service catalogue, one role call per container
inventory/                   the host, its paths, ports and domains
group_vars/all/versions.yml  every pinned version (Renovate edits this file)
group_vars/all/vault.example.yml   the secrets it expects
roles/
  rootless_container/        Quadlet unit, config files, secrets, networks
  image_build/               build an image from a pinned git ref
  update_run/                weekly deploy with snapshot, health check, rollback
  monitoring/                dashboards, textfile metrics, timers
  ddns/  couchdb_livesync/
files/
  monitoring/                Prometheus, Alertmanager, Loki, Alloy, Grafana configs
  backup/                    restic backup (root timer, installed by hand)
  monitoring-root/           SMART readings (root timer, installed by hand)
docs/                        design decisions, risks, the update checklist
renovate.json                which updates merge by themselves and which wait
```

## Using it

```bash
ansible-galaxy collection install -r collections/requirements.yml
cp group_vars/all/vault.example.yml group_vars/all/vault.yml   # fill in, then:
ansible-vault encrypt group_vars/all/vault.yml                 # key in .vaultkey

ansible-playbook site.yml -l tserver --check     # dry run
ansible-playbook site.yml -l tserver             # converge everything
ansible-playbook site.yml -l tserver --tags immich
```

To release a new version by hand, change it in `versions.yml` and run
`site.yml`. Only that container is recreated. To roll back, set the old value
and run it again; the previous image is kept.

## Not in here (yet)

The OS layer is configured by hand: users, sshd, ufw, WireGuard and the
Caddyfile. The two root timers (backup and SMART) are installed by hand from
`files/`, and restores are done by hand. See [`docs/DESIGN.md`](docs/DESIGN.md)
for why, and for the other known gaps.

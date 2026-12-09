# Design decisions

The choices that shape this repository, and why. Most of them came from
migrating a server that had grown by hand (start scripts, root Docker, cron
jobs) into code without losing data.

| Decision | Choice | Why |
|---|---|---|
| Container runtime | Rootless Podman, one Quadlet unit per container, under one service user | A container escape lands in an unprivileged user, not root. Quadlet makes every container an ordinary systemd unit: dependencies, restart policy, logs in the journal. No daemon to keep alive. |
| Root containers | None | Each service that seemed to need root turned out to need one specific thing (host networking, a device, a capability inside its own namespace), and that one thing can be granted rootless. |
| Migration | Existing data reattached in place, ownership and user namespaces reproduced exactly | No volume export or import, so the migration itself could not lose data. Where an image needed a particular uid mapping, the inventory records it with the reason. |
| Playbook shape | One idempotent `site.yml`, run for every change | The run that maintains the server is the same run that rebuilds it, so the rebuild path is exercised every week and cannot quietly rot. |
| Paths | Every data path is an inventory variable | Another machine (or one without the external drives) can run the same playbook. |
| Versions | Everything pinned, nothing pulls `latest` | Several "stateless" images keep a database whose migrations are one-way. An unattended major upgrade could leave no way back. |
| Updates | Renovate proposes; a weekly run deploys with snapshot, health check and rollback | Pinning without automation means falling behind. The weekly run makes updates routine; holding a rolled-back version stops it from failing again every week. |
| Health checks | The app's own API must report the new version | "The unit is active" proves little. The check also scans the unit's log for migration failures. |
| Website images | Built on the server from a pinned git ref | No registry to run or pay for, and the deployed version is a tag you can read in `versions.yml`. |
| Monitoring | Prometheus, Alertmanager, Grafana, Loki, Alloy on the host network, bound to 127.0.0.1 | A rootless bridge network cannot reach the host's loopback, and node_exporter needs the host's view anyway. Only Grafana listens beyond localhost, and only the LAN and WireGuard can reach it. |
| Alerting | Telegram, with a separate watchdog | Alertmanager is the main path. The watchdog stays quiet while Alertmanager's heartbeat arrives and alerts on its own when it does not. |
| Backups | restic, root timer, every second night | Consistent database copies first (SQLite online backup, `pg_dump`), then the files. The run refuses to start without both drives, so an unmounted drive is never saved as an empty folder. |
| Secrets | Ansible Vault; the server receives only what its own runs need | Every other value is replaced by a placeholder. A service that would deploy with a placeholder fails its deploy instead of starting with it. |
| Exposure | Public services only behind Caddy on localhost ports; file access LAN and WireGuard only | The file server exposes whole drives, so it has no DNS record or vhost, ufw admits only the two private subnets, and it rejects other clients itself. |

## Known risks

What is not covered yet, on purpose or for lack of time.

- **No offsite backup.** The restic repository is in the same building. It
  covers a failed drive, a deletion and a bad update; it does not cover fire
  or theft. A second repository on remote storage would close this.
- **The OS layer is configured by hand.** Users, sshd, ufw, WireGuard and the
  Caddyfile. A from-zero rebuild needs these steps done by hand before
  `site.yml` runs.
- **Restores are by hand.** The procedure is in
  [`files/backup/README.md`](../files/backup/README.md), and the restore test
  proves the data comes back, but there is no `restore.yml`.
- **Probes are inside-out.** The blackbox probes leave through the router and
  come back in (hairpin NAT). They prove Caddy, the backend and the
  certificate, not that the sites are reachable from outside.
- **External drives are NTFS.** They are kept for compatibility with other
  machines. Databases stay on the internal disk for that reason.

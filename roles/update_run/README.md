# update_run — weekly safe-update run and daily watchdog

Renovate merges version bumps into `group_vars/all/versions.yml`; this role
makes the server deploy them by itself, safely, and report on Telegram
(`@On_air_tester_bot`, token and chat ID in the vault).

## Monday morning (UTC)

| Time | Unit | Runs as | What |
|---|---|---|---|
| 04:00 (daily) | `renovate.timer` | homelab | Opens PRs; merges the self-merging ones by itself, all in one PR |
| 05:15 | `tserver-update.timer` | homelab | Deploys what main has and the server does not, then sends the summary |
| hourly :07 | `tserver-watchdog.timer` | homelab | Backstop for the monitoring stack: silent while Alertmanager shows Prometheus's `Watchdog` heartbeat; otherwise "monitoring is down" plus its own checks (backup failed or older than 60 h, a drive missing or ≥ 90 % full, a failed unit) |

## What one deploy does

For each service in `update_run_services` whose version on main differs from
the `Image=` in its Quadlet file, in order:

1. `podman pull` the new image, then a dry run of the deploy (`--check`).
   Either fails → nothing touched, reported and retried next week; the
   services after it are still updated.
2. Stateful ones (Jellyfin, Vaultwarden, HedgeDoc, CouchDB, Immich, Home
   Assistant, Grafana): stop it (HedgeDoc and Immich with their database)
   and snapshot its data to
   `/mnt/backup/preupgrade/auto/<name>/` (newest 2 kept). Media covers,
   logs and Jellyfin's metadata images are left out.
3. `ansible-playbook site.yml --tags <name>`, locally on the server.
4. Health: the unit stays active, the app's own API reports the **new**
   version, no restart during 60 s, no fatal/migration errors in its log.
5. Failure → stop, move what the new version left into `.failed-<time>`,
   restore the snapshot, redeploy the old version, check it, and put the new
   version **on hold** (`~/.local/state/tserver-update/holds/<name>`). A newer
   version clears the hold; deleting the file retries the same one. If the
   service cannot even be stopped for the rollback, nothing is restored or
   redeployed (🆘, with the snapshot's path); a restore that fails is reported
   as 🆘 too, even when the old version comes back up.

A failed snapshot (step 2) starts the old version again unchanged, writes no
hold and is retried next week. Every failure from step 2 on holds back the
services after it until next week, and so does a pull that failed for lack of
disk space; a pull or dry run that failed for any other reason does not.

The monitoring components come last, so a failure there never holds up an
app. Prometheus, Alertmanager, Loki, Alloy and the exporters (`kind: metrics`)
are checked through the version in their `*_build_info` metric and get no
snapshot -- their data is history. Grafana (`kind: grafana`) reports its
version on `/api/health` and gets a snapshot of its database volume.

Merged means approved: a `needs-review` PR you merge is deployed the Monday
after, with the same safety net. To deploy at once:
`systemctl --user start tserver-update.service`.

Afterwards it compares the server with main (`--check` over the run's tags) and
sends the summary — silently when everything is green, with sound otherwise.
The summary turns yellow when Renovate's last run (from its journal) did not
end `done` or `automerged`, or none finished in three days: Renovate exits 0
even when an invalid `renovate.json` stops it.

## No vault on the server

The server's checkout (`~/.local/share/tserver-update/repo`, shallow, fetched
with the Renovate token) is sparse and leaves `group_vars/all/vault.yml` out.
The only vault values the server gets are in `update_run_ansible_secrets`
(`~/.config/tserver-update/ansible-secrets.yml`, 0600); they are already on the
server in the services' own env files anyway. Every other `vault_*` name that
site.yml uses gets the placeholder `__not_on_this_server__`
(`update_run_placeholder`, `group_vars/all/update_run.yml`; Ansible validates
all roles' arguments even under `--tags`). Every deploy is dry-run first
(`--check`), while the old version still runs: `rootless_container` refuses a
secret environment value or a config file it would deploy with the placeholder
in it, so a missing secret stops the update there, nothing stopped or changed;
it is reported every week until fixed, and the services after it are still
updated. Anything that slips past (a template outside `rootless_container`) is
caught by the check on deployed files after the deploy, which then cannot roll
back cleanly: the rollback deploys the same placeholder, so it ends in 🆘. **A new
service that needs a secret must add it to `update_run_ansible_secrets`, and
its first deploy from the desktop must include `--tags update-run`**, or the
server's copy of that list stays without it. The same goes for **changing**
one of these secrets: the server keeps its old copy until `--tags update-run`
is deployed, and its next update of that service would deploy the old value.

One deliberate exception: the Obsidian sync password
(`vault_couchdb_obsidian_password`) is in no env file, so it stays off the
server. Role `couchdb_livesync` skips the user step when it gets the
placeholder; only the desktop's deploys create the user or change its password.

Ansible itself is pinned to the desktop's versions in a venv
(`update_run_ansible_core_version`, `update_run_podman_collection_version`).

## By hand

```bash
tserver-update --dry-run              # what would be deployed, summary sent
tserver-update --dry-run --no-notify  # same, printed instead
tserver-update --only immich          # just one service
tserver-update --restore-test vaultwarden  # snapshot + restore on the running version
tserver-watchdog --test               # Telegram test message
tserver-watchdog --no-notify          # run the checks, print instead of sending
```

Logs: `~/.local/state/tserver-update/logs/` (eight weeks).

## Not covered

The website and the visit waitlist (built from git tags, not watched by Renovate), the database images, and apt (security updates
install themselves via unattended-upgrades; the rest is listed).

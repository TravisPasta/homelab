# Shared by tserver-update and tserver-watchdog. Managed by Ansible
# (role update_run); edit it in homelab, not here.
# shellcheck shell=bash
# Several variables set here are read only by the scripts that source this.
# shellcheck disable=SC2034

CONF_DIR=${TSU_CONF_DIR:-$HOME/.config/tserver-update}
# shellcheck source=/dev/null
source "$CONF_DIR/config.env"
# systemd hands these over through EnvironmentFile=; a shell run does not.
if [ -z "${TELEGRAM_TOKEN:-}" ]; then
	set -a
	# shellcheck source=/dev/null
	source "$CONF_DIR/secrets.env"
	set +a
fi
export LC_ALL=C.UTF-8
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
mkdir -p "$STATE_DIR/logs" "$STATE_DIR/holds"
LOG=$STATE_DIR/logs/$(basename "$0")-$(date -u +%F).log
NO_NOTIFY=${NO_NOTIFY:-0}

log() {
	local m
	m="[$(date -u +%FT%TZ)] $*"
	# stderr: functions whose stdout is captured log too.
	echo "$m" >&2
	echo "$m" >>"$LOG"
}

# HTML-escape stdin for Telegram's HTML mode.
esc() {
	sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

# notify quiet|loud TEXT -- TEXT is Telegram HTML. "quiet" arrives without a
# sound. Never fails the caller: a lost message is logged, nothing more.
notify() {
	local mode=$1 text=$2 silent=false out
	[ "$mode" = quiet ] && silent=true
	if [ "$NO_NOTIFY" = 1 ]; then
		log "notify ($mode) suppressed by --no-notify:"
		printf '%s\n' "$text" | tee -a "$LOG"
		return 0
	fi
	[ "${#text}" -gt 4000 ] && text="${text:0:3990}"$'\n…'
	out=$(tg_send "$text" HTML "$silent")
	if ! jq -e .ok <<<"$out" >/dev/null 2>&1; then
		# A cut-off tag or a stray character breaks HTML mode; plain text
		# always goes through.
		log "notify in HTML failed ($(jq -r .description <<<"$out" 2>/dev/null)); resending as plain text"
		out=$(tg_send "$(sed -e 's/<[^>]*>//g' -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&amp;/\&/g' <<<"$text")" "" "$silent")
	fi
	if jq -e .ok <<<"$out" >/dev/null 2>&1; then
		log "notified ($mode)"
	else
		log "notify FAILED: $(jq -r .description <<<"$out" 2>/dev/null || echo "no answer")"
	fi
	return 0
}

tg_send() {
	curl -sS -m 30 --retry 3 --retry-all-errors \
		"https://api.telegram.org/bot$TELEGRAM_TOKEN/sendMessage" \
		--data-urlencode "chat_id=$TELEGRAM_CHAT_ID" \
		--data-urlencode "text=$1" \
		${2:+--data-urlencode "parse_mode=$2"} \
		--data-urlencode "disable_notification=$3" \
		--data-urlencode "disable_web_page_preview=true" 2>/dev/null
}

# "busy" while a systemd unit runs; $1 is --user or --system.
unit_busy() {
	case "$(systemctl "$1" show -p ActiveState --value "$2" 2>/dev/null)" in
	active | activating | deactivating | reloading) return 0 ;;
	*) return 1 ;;
	esac
}

# Last backup: sets BACKUP_RESULT (ok/degraded/failed/missing), BACKUP_AGE_H
# and BACKUP_DETAIL.
read_backup_status() {
	local f=/var/lib/tserver-backup/last-run t
	BACKUP_RESULT=missing BACKUP_AGE_H=-1 BACKUP_DETAIL=""
	[ -r "$f" ] || return 0
	t=$(sed -n 's/^time=//p' "$f")
	BACKUP_RESULT=$(sed -n 's/^result=//p' "$f")
	BACKUP_DETAIL=$(sed -n 's/^detail=//p' "$f")
	[ -n "$t" ] && BACKUP_AGE_H=$((($(date +%s) - $(date -d "$t" +%s)) / 3600))
}

# Failed units, system and user, one per line.
failed_units() {
	systemctl --system list-units --failed --plain --no-legend 2>/dev/null | awk '{print $1}'
	systemctl --user list-units --failed --plain --no-legend 2>/dev/null | awk '{print $1 " (user)"}'
}

# "target percent" per disk, one per line, for the configured DISKS.
disk_usage() {
	local d
	for d in "${DISKS[@]}"; do
		if [ "$d" != / ] && ! mountpoint -q "$d"; then
			echo "$d unmounted"
		else
			echo "$d $(df --output=pcent "$d" | tail -n1 | tr -dc 0-9)"
		fi
	done
}

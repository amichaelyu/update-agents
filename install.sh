#!/bin/bash
# install.sh: install update-agents scripts and systemd user units on this
# machine. The mode follows ~/.config/update-agents/env: with KEEPER_PEERS set,
# the farm-keeper setup (several machines sharing an NFS home; run it on any one
# of them); without, a single machine running Rex and its updater.
#
# Safe to re-run. Files are replaced atomically and only when they changed, and
# services that are running are never restarted: a changed unit applies on the
# service's next restart, a changed script on its next run.
set -euo pipefail
cd "$(dirname "$0")"

CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}
ENV_FILE=${UPDATE_AGENTS_ENV:-$CONFIG/update-agents/env}
BIN=$HOME/.local/bin
UNITS=$CONFIG/systemd/user
die() { echo "install.sh: $*" >&2; exit 1; }

[[ -r $ENV_FILE ]] || die "create $ENV_FILE first (start from env.example)"
# shellcheck source=/dev/null
. "$ENV_FILE"
[[ ${REX_TAILNET_NAME:-} =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ ]] || die "set REX_TAILNET_NAME in $ENV_FILE"

if [[ -n ${KEEPER_PEERS:-} ]]; then
  mode=keeper
  for v in KEEPER_NODE_GLOB KEEPER_SSH_KEY; do
    [[ -n ${!v:-} ]] || die "set $v in $ENV_FILE (or unset KEEPER_PEERS for a single machine)"
  done
  key=$KEEPER_SSH_KEY; [[ $key == /* ]] || key=$HOME/$key
  [[ -r $key ]] || echo "warning: KEEPER_SSH_KEY $key isn't readable; fencing and healing will fail" >&2
  [[ -x $BIN/tailscaled ]] || echo "warning: no $BIN/tailscaled; see the README" >&2
  bins=(farm-keeper rex-update ts-update)
  units=(tailscaled.service rex.service rex-autoclose.service
         farm-keeper.service farm-keeper.timer farm-keeper-watchdog.service farm-keeper-watchdog.timer
         rex-update.service rex-update.timer ts-update.service ts-update.timer)
  timers=(farm-keeper.timer farm-keeper-watchdog.timer rex-update.timer ts-update.timer)
else
  mode=single
  bins=(rex-update)
  units=(rex.service rex-autoclose.service rex-update.service rex-update.timer)
  timers=(rex-update.timer)
fi
[[ -x $BIN/rex ]] || echo "warning: no $BIN/rex; see the README" >&2

mkdir -p "$BIN" "$UNITS" "$CONFIG/rex"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
changed=()
put() {  # put SRC DEST MODE: replace DEST atomically if its content differs
  cmp -s "$1" "$2" && return 0
  install -m "$3" "$1" "$2.new" && mv -f "$2.new" "$2"
  changed+=("$(basename "$2")")
}

for b in "${bins[@]}"; do put "bin/$b" "$BIN/$b" 755; done
for u in "${units[@]}"; do
  if [[ -f systemd/$u.in ]]; then
    sed "s/@REX_TAILNET_NAME@/$REX_TAILNET_NAME/g" "systemd/$u.in" >"$tmp/$u"
    put "$tmp/$u" "$UNITS/$u" 644
  else
    put "systemd/$u" "$UNITS/$u" 644
  fi
done
put rex/autoclose.lua "$CONFIG/rex/autoclose.lua" 644

systemctl --user daemon-reload
systemctl --user enable --now --quiet "${timers[@]}"
if [[ $mode == single ]]; then
  # No [Install] sections (farm-keeper starts them on clusters), so wire them up here.
  systemctl --user add-wants --quiet default.target rex.service rex-autoclose.service
  systemctl --user start rex.service rex-autoclose.service
fi
# Picking up a new autoclose script doesn't touch any terminal.
if [[ " ${changed[*]} " == *" autoclose.lua "* || " ${changed[*]} " == *" rex-autoclose.service "* ]]; then
  systemctl --user try-restart rex-autoclose.service
fi

echo "installed ($mode mode): ${changed[*]:-nothing changed}"
declare -A restart_cost=(
  [rex.service]="restarting it closes its terminals"
  [tailscaled.service]="restarting it drops ssh sessions over the tailnet"
)
for u in "${!restart_cost[@]}"; do
  if [[ " ${changed[*]} " == *" $u "* ]] && systemctl --user is-active --quiet "$u"; then
    echo "  $u changed while running; it applies on the next restart (${restart_cost[$u]})"
  fi
done
if [[ $(loginctl show-user "$USER" -p Linger --value 2>/dev/null) != yes ]]; then
  echo "note: linger is off, so the units stop when you log out (loginctl enable-linger)"
fi

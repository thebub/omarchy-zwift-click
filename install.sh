#!/usr/bin/env bash
# Install (or remove) the Zwift Click bridge: the daemon, its control CLI and
# the systemd user unit, copied out of this plugin folder.
#
#   ./install.sh              install + start at login
#   ./install.sh uninstall    stop, disable and remove the files
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
bin_dir="$HOME/.local/bin"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}"
unit_dir="$config_dir/systemd/user"
unit="zwift-click-bridge.service"
action="${1:-install}"

say() { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

if [[ $action == uninstall ]]; then
  systemctl --user disable --now "$unit" 2>/dev/null || true
  rm -f "$unit_dir/$unit" "$bin_dir/zwift-click-bridge" "$bin_dir/zwift-click-bridge-ctl"
  systemctl --user daemon-reload
  say "Removed $unit and the bridge scripts."
  say "Your settings are still in $config_dir/zwift-click-bridge/config.json."
  say "Remove the widget with: omarchy plugin remove io.github.thebub.zwift-click"
  exit 0
fi

[[ $action == install ]] || die "unknown action '$action' (use install or uninstall)"

command -v uv >/dev/null 2>&1 \
  || die "uv is required (the daemon is a uv script): https://docs.astral.sh/uv/"
command -v systemctl >/dev/null 2>&1 || die "systemctl not found"

install -Dm755 "$here/bin/zwift-click-bridge" "$bin_dir/zwift-click-bridge"
install -Dm755 "$here/bin/zwift-click-bridge-ctl" "$bin_dir/zwift-click-bridge-ctl"
install -Dm644 "$here/systemd/$unit" "$unit_dir/$unit"

[[ -e /dev/uinput ]] || die "/dev/uinput is missing; enable CONFIG_INPUT_UINPUT in the kernel"
[[ -w /dev/uinput ]] || warn "/dev/uinput is not writable by $USER yet — keys will fail until it is (see README)"

systemctl --user daemon-reload
systemctl --user enable --now "$unit"

sleep 2
"$bin_dir/zwift-click-bridge-ctl" status
say
say "Installed. Put the widget on the bar with:"
say "  omarchy plugin enable io.github.thebub.zwift-click"

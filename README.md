# Zwift Click for Omarchy

Use a **Zwift Click (v1)** handlebar shifter to change gears in **Pedal Mania** — with status, battery and settings in the Omarchy bar.

![The bar widget's popup: connected to the Click, battery, last shift, and toggles](preview.png)

*Sample data: battery 56%, the last press a minute earlier.*

## Why this exists

The Click does not speak HID. It talks Zwift's own BLE protocol (a protobuf-ish
button frame over a custom GATT service), so no game — and no remapper like
`keyd` or `xmodmap` — ever sees it as a keyboard. Something has to sit in the
middle, decode the frames, and turn them into the arrow keys Pedal Mania uses
for its virtual gears. That is what this does, and the widget is its front end.

## What you get

| Piece | What it does |
|-------|--------------|
| `bin/zwift-click-bridge` | Daemon: finds the Click (even asleep), does the `RideOn` handshake, decodes presses, injects `Up`/`Down` through a uinput virtual keyboard. |
| `bin/zwift-click-bridge-ctl` | CLI: status, start/stop/restart, settings, start-at-login. |
| `systemd/zwift-click-bridge.service` | User unit: starts at login, restarts on failure. |
| `BarWidget.qml` + `manifest.json` | The bar widget: icon, popup with service state, battery, last shift, and controls. |

Keys are only injected while the Pedal Mania window is focused, so the daemon
can safely stay running in the background.

## Requirements

- Omarchy on **Hyprland** (the focus guard asks `hyprctl`).
- BlueZ running, with the Click **paired and trusted** (see below).
- [`uv`](https://docs.astral.sh/uv/) — the daemon is a PEP 723 uv script, so the
  Python dependencies (`bleak`, `evdev`) install themselves on first run.
- Write access to `/dev/uinput`. On a desktop session logind's `uaccess` tag
  usually grants it (Omarchy ships rules for Steam Input and Logitech that tag
  `uinput`); check with `test -w /dev/uinput && echo yes`.
- Pedal Mania with **Settings → Trainer → Virtual Gears** enabled.

## Install

```sh
omarchy plugin add https://github.com/thebub/omarchy-zwift-click.git --enable

cd ~/.config/omarchy/plugins/io.github.thebub.zwift-click
./install.sh
```

`install.sh` copies the daemon and CLI to `~/.local/bin`, installs the systemd
user unit, then enables and starts it at login. It prints the resulting status.

Then pair the Click once (skip if BlueZ already knows it):

```sh
bluetoothctl
> scan on
# press a button on the Click so it advertises
> pair CB:88:1F:C0:6C:A8
> trust CB:88:1F:C0:6C:A8
> scan off
```

The Click is a single-host device: close Zwift (or Zwift Companion) anywhere
else while using this, or the two will fight over the connection.

## Use

In the bar:

- **Left click** the bicycle → status card.
- **Right click** → start/stop the bridge.
- **Middle click** → restart it.

In the card: connection state and battery, the last shift (including
"skipped · Pedal Mania not focused"), Start/Stop, Restart, and toggles for
swapping the buttons, the focus guard, and start-at-login.

From a terminal:

```sh
zwift-click-bridge-ctl status            # service, connection, battery, last press
zwift-click-bridge-ctl start|stop|restart|toggle
zwift-click-bridge-ctl set swap on       # + = easier gear, − = harder
zwift-click-bridge-ctl set any-window on # send keys whatever window is focused
zwift-click-bridge-ctl enable|disable    # start at login
zwift-click-bridge-ctl status --json     # what the widget reads
journalctl --user -u zwift-click-bridge -f
```

Default mapping matches a bike's shifters:

| Click | Pedal Mania |
|-------|-------------|
| **+** | `Up` — harder gear |
| **−** | `Down` — easier gear |

## Settings

Command-line flags win over the file. The file is what the widget edits:

```json
// ~/.config/zwift-click-bridge/config.json
{
  "swap": false,
  "any_window": false
}
```

- `swap` — flip the buttons (`+` easier, `−` harder).
- `any_window` — drop the focus guard and send keys to whatever is focused.

Changing either one restarts the service so it picks the new value up.

Live state is written to `~/.local/state/zwift-click-bridge/status.json` by the
daemon; the widget only ever reads it through `zwift-click-bridge-ctl`.

## How it works

The Click v1 (manufacturer-data side byte `0x09`, "BC1") exposes:

| Purpose | UUID suffix |
|---------|-------------|
| Service (older firmware) | `00000001-19ca-4651-86e5-fa29dcdd09d1` |
| Notify: button frames | `…0002` |
| Write: commands | `…0003` |
| Indicate: replies | `…0004` |

After connecting, the bridge writes `RideOn` and listens. Button frames start
with `0x37` and carry a protobuf `ClickKeyPadStatus` (field 1 = `+`, field 2 =
`−`, value `0` = pressed); `0x19` carries battery, `0xFE` means the Click is
going to sleep.

A sleeping Click advertises nothing, and the scanner therefore cannot see it.
The bridge first asks BlueZ's ObjectManager for units it already knows (paired,
maybe even connected) and drives those over their D-Bus object path; it only
falls back to scanning for presses that wake a unit. That is why "waiting for a
Click" is normal in the card until you touch a button.

## Troubleshooting

**The card says "Waiting for the Click".** The Click is asleep. Press either
button; it advertises, the bridge connects. If it never does, make sure it is
paired *and trusted*, and that no phone is holding it.

**It connects, but the gears do not change.** Virtual Gears is off in Pedal
Mania, or Pedal Mania is not the focused window (the card's "Last shift" line
says `skipped · Pedal Mania not focused`), or the game ignores synthetic keys
in that focus state. Turn on *Only in Pedal Mania*'s counterpart — `set
any-window on` — to rule the focus guard out.

**The service fails immediately.** `journalctl --user -u zwift-click-bridge -n
50`. Usually a missing `uv`, or `/dev/uinput` not writable
(`test -w /dev/uinput`).

**My controller is not detected.** This speaks the Click v1 protocol only.
Newer units (Click v2, Play, Hub) report a different manufacturer "side" byte
and are rejected on purpose rather than misbehaving; the log says so.

**Leftover processes from testing.** `pkill -f 'zwift-click-bridge$'` — the
systemd unit is the only one that should be running.

## Uninstall

```sh
./install.sh uninstall
omarchy plugin remove io.github.thebub.zwift-click
```

## License

MIT — see [LICENSE](LICENSE). Not affiliated with Zwift; the protocol details
here were derived by observing the Click's own traffic.

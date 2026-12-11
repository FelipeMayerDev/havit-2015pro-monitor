# Havit H2015 Pro Monitor

Battery, sound modes, volumes and microphone controls for the **Havit H2015 Pro**
wireless headset, right in the Omarchy bar. Everything is read from and written
to the headset itself, through its 2.4 GHz USB dongle.

![Card](screenshots/card.gif)

![Bar](screenshots/bar.png)

## What it shows

**In the bar**: a headset icon and the battery level. It turns into a bolt
while charging. A crossed-out mic appears while the microphone is muted. The
widget hides itself when the dongle is unplugged.

**Low battery** starts at 20%. The bar icon, the ring, the wave and the embers
turn red and pulse. The red takes its hue from the theme's alert colour: it is
light red at 20% and darkens towards a deep red as the battery runs out.

- **Left click** opens the card.
- **Right click** mutes or unmutes the headset microphone.

**In the card**, the left column shows the battery:
- A spinning high-bit pixel-art headset inside a battery ring.
- A liquid wave whose level is the battery. It rolls slowly in normal use,
  churns with rising bubbles while charging, and sloshes in a pulsing red
  when the battery is low.
- Blurred embers rising from the bottom edge in the same colour.

The right column has the headset's own settings, the same ones the vendor's
Windows app offers:
- **Sound mode**:
  - Off
  - 7.1 virtual surround
  - an EQ preset: Classical, Jazz, Rock, Folk, Pop
  - an effect: Outdoor, Living room, Theater, Game

  The headset runs one of these at a time.
- **Headset volume** and **mic volume**, set in the headset itself.
- **Microphone** mute. Muting uses the headset's own mute. Unmuting clears it
  and the PipeWire mute too.
- **Mic monitoring** (sidetone), to hear your own voice in the headset, with
  its own volume.

Everything follows the current Omarchy theme and the animation setting. The
text is in English and Brazilian Portuguese.

## Install

```sh
omarchy plugin add https://github.com/FelipeMayerDev/havit-2015pro-monitor.git --enable
```

### One-time setup: let your user read the dongle (needs sudo once)

The battery isn't sent over HID. It lives behind the dongle's USB serial port
(`/dev/ttyACM*`), which Arch gives only to `root` and the `uucp` group. Install
the bundled udev rule once, so whoever is logged in at the seat can open it:

```sh
sudo cp ~/.config/omarchy/plugins/io.github.felipemayerdev.havit-2015pro-monitor/udev/70-h2015.rules /etc/udev/rules.d/
sudo udevadm control --reload
```

Then **unplug and replug the dongle**. After that nothing needs sudo again. If
the card says *No access to the dongle port*, this step is missing.

Instead of the rule, you can add yourself to the group with
`sudo usermod -aG uucp $USER`, then log out and back in.

### Requirements

`python3`, `openssl` and `pactl` (PipeWire's Pulse layer). A stock Omarchy
install already has all three.

## Supported dongles

These are the IDs the vendor app talks to. Only `373b:11cb` (H2015 Pro) has
been tested.

| VID:PID | |
|---|---|
| `373b:11cb` | Havit H2015 Pro (tested) |
| `373b:11ca`, `373b:1203`, `373b:1204` | other Beibinghe dongles |
| `3206:0861`, `3206:0871`, `3206:0881` | other Beibinghe dongles |

## Keyboard / IPC

```sh
omarchy-shell havit-h2015 toggle      # open/close the card
omarchy-shell havit-h2015 toggleMic   # mute/unmute the headset mic
```

For example, in `~/.config/hypr/bindings.conf`:

```
bind = SUPER ALT, M, exec, omarchy-shell havit-h2015 toggleMic
```

## Command line

The widget is a front end for `bin/h2015`, which you can also use on its own:

```sh
H=~/.config/omarchy/plugins/io.github.felipemayerdev.havit-2015pro-monitor/bin/h2015

$H                       # {"percent": 30, "charging": false}
$H --state               # battery, speaker, mic and sound mode as JSON
$H --set mode=surround   # off | surround | eq:0-4 | effect:0-3
$H --set mic.mute=1 monitor=0 speaker.vol=70
```

| Setting | Values |
|---|---|
| `mode` | `off`, `surround`, `eq:0`–`eq:4` (Classical, Jazz, Rock, Folk, Pop), `effect:0`–`effect:3` (Outdoor, Living room, Theater, Game) |
| `mic.mute`, `monitor` | `0` or `1` |
| `mic.vol`, `monitor.vol`, `speaker.vol` | `0`–`100` |

`--set` prints the state after the change. On any failure it prints
`{"error": "..."}` and exits with 1.

## How it works

The protocol was documented from the vendor's Windows app (`BBHearphone`) for
interoperability.

The dongle exposes a USB CDC serial port and speaks in 64-byte frames:
`[len][mainCmd=0][subCmd][params…]`. Before it answers, the app runs a short
handshake:

1. **ExchangeInfo**: the app sends a random 32-byte token, encrypted with
   AES-256-CBC using a key fixed in the app.
2. **AuthResult**: the app confirms the authentication.
3. **BatteryInfo**: the dongle replies with one byte. Bits 0–6 are the
   percentage and bit 7 is set while charging.

After the handshake, each `mainCmd` is a group with a "get all" (`sub 0`,
params `01 00`) and a "set all" (`sub 0x20`):

| mainCmd | Group | State bytes |
|---|---|---|
| 1 | Speaker | mute, volume, left, right |
| 2 | Microphone | mute, volume, monitoring on, monitoring volume |
| 3 | EQ | active, preset (0–4, 5 = custom), 10 custom bands. Presets are set with `sub 0x21` |
| 4 | Effect | active, effect (0–3) |
| 5 | Surround | active, 7.1 on, reserved |

EQ, effect and surround are mutually exclusive. Setting one makes it the active
one. "Off" is surround active with 7.1 disabled. The headset acknowledges every
set with a single `00`.

`bin/h2015` only sends commands the vendor app itself sends, with the same
formats. Writing unknown commands to these dongles can change their settings or
firmware, so it never does.

The mic mute uses PipeWire (`pactl set-source-mute`). It follows mutes made
from anywhere else live, through `pactl subscribe`.

## Remove

```sh
omarchy plugin remove io.github.felipemayerdev.havit-2015pro-monitor
sudo rm /etc/udev/rules.d/70-h2015.rules && sudo udevadm control --reload
```

## Provenance and legal notes

This is an independent project. It is not affiliated with, endorsed by or
supported by HAVIT or Beibinghe Technology. "HAVIT" and "H2015 Pro" are
trademarks of their owners and are used here only to say which hardware this
works with.

### The handshake key

`bin/h2015` contains the AES passphrase the dongle expects
(`PASSWORD`). It was taken from the vendor's freely distributed Windows app
(`BBHearphone`), where it is stored in plain text and is the same for every
user. It is not a per-device or per-user secret. The dongle simply won't
answer battery queries without it.

It is included only for interoperability: so the headset you own can report
its battery on Linux, where no official software exists. The script uses it for
the same handshake the vendor app performs, and for nothing else.

### The sprite

The pixel-art headset in `assets/` (`headset-pixel.png` and its dark depth
layer `headset-pixel-side.png`) is a derivative work, made from a HAVIT product
photo of the H2015 Pro. To make it, `tools/make-sprite.py`:

1. Cuts the headset out of the studio backdrop.
2. Neutralises the colour cast.
3. Downsamples it to 98×136 px with a reduced ~40-colour palette.
4. Fills holes and cleans the edges.
5. Adds a tinted outline and a rim light.
6. Scales it up with nearest-neighbour.

The source photo itself is not included in this repository.

If you are the rights holder and want the sprite changed or removed, please
open an issue and it will be replaced.

To regenerate the sprite from a photo of your own:

```sh
python3 tools/make-sprite.py photo.png assets 96
```

The crop box and colour thresholds at the top of the script are tuned for the
original photo, so adjust them for yours.

## License

MIT

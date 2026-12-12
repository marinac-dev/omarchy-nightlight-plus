# Night Light+

A night light for the [Omarchy](https://omarchy.org/) bar with adjustable warmth and
brightness, a schedule by time or by sunset, gradual fades, and pause until morning.

It drives the hyprsunset that Omarchy already ships. Nothing to compile, nothing replaced.

## Install

```bash
omarchy plugin add https://github.com/marinac-dev/omarchy-nightlight-plus.git --section right
```

## Use

- **Click** the moon icon to turn night light on or off.
- **Right-click** for settings:
  - **Warmth**, from a light 5800K tint to a strong 2500K. The screen follows the slider as you drag.
  - **Brightness**, down to 40%, for late nights. It applies only while night light is on.
  - **Schedule**: *Off* (you turn it on and off), *Times* (for example 21:00 to 07:00, in 15-minute steps),
    or *Sunset* (from sunset to sunrise where you are, calculated offline).
  - **Fade**: ease in at the start and out at the end, over 15, 30, or 60 minutes.
  - **Pause until morning** skips tonight; the schedule picks up again the next evening.
    **Back to schedule** undoes a pause or a manual change.
- **Scroll** over the icon for warmer or milder.

With a schedule, clicking the icon lasts until the schedule next changes: turning it off at
night pauses it until morning, and turning it on during the day keeps it on into the evening.
Turning it on or off from Omarchy's own menu is respected the same way.

The icon is bright while night light is on and dimmed while it's off. Hover it to see until when.

### Sunset needs a location

The sunset schedule uses the location you set for Omarchy's weather, when that location has
coordinates:

```bash
omarchy weather location --set Krefeld 51.336,6.554
```

Or give the plugin its own:

```bash
~/.config/omarchy/plugins/marinac.nightlight/nightlight location 51.336,6.554 Krefeld
```

### From a terminal or a keybinding

```bash
nl=~/.config/omarchy/plugins/marinac.nightlight/nightlight
$nl toggle | on | off
$nl pause | resume
$nl set 4200                      # warmth in kelvin, 2500-5800 (turns it on)
$nl dim 70                        # night brightness in percent, 40-100
$nl schedule times 21:00 07:00    # or: schedule sun, schedule off
$nl fade 30                       # minutes, 0-120
$nl location 51.336,6.554 Krefeld # or: location clear
$nl status                        # current state and settings as JSON
```

To bind it to a key, add a line like this to `~/.config/hypr/bindings.lua` (pick a free key):

```lua
o.bind("SUPER + ALT + N", "Night light", "~/.config/omarchy/plugins/marinac.nightlight/nightlight toggle")
```

### Hide the built-in night light icon

Omarchy's indicators also show a night light icon while it's on. To show only this widget:

```bash
omarchy bar set omarchy.indicators items '["PasswordlessSudo","PasswordlessLogin","ScreenRecording","RemoteSession","Reminder","Dnd","StayAwake"]' --json
```

## Dependencies

Nothing to install on Omarchy 4.5 or newer: it uses `hyprsunset`, `hyprctl`, and `jq`, which
Omarchy includes. It starts hyprsunset when it isn't running. It makes no network requests.

Brightness uses hyprsunset's gamma, which dims the picture rather than the backlight.

## Remove

```bash
omarchy plugin remove marinac.nightlight
rm -rf ~/.local/state/marinac.nightlight
omarchy toggle nightlight   # only if night light was left on
```

If you hid the built-in icon, show it again with
`omarchy bar set omarchy.indicators items '[]' --json`.

## How it works

- `NightlightService.qml` runs inside the Omarchy shell. It reads the settings, works out what
  the screen should be (schedule, fade, overrides), and sends changes to hyprsunset through the
  `nightlight` script. It checks once a minute, every 10 seconds during a fade, and right at each
  scheduled change.
- `BarWidget.qml` is the icon and the settings card.
- `Model.js` holds the schedule and sunrise/sunset math, with tests: `node tests/model.test.js`.
- Settings are in `~/.local/state/marinac.nightlight/settings.json`.

## Credits

Ideas borrowed from other Omarchy plugins: the time or sunset schedule and transition time from
[Set your Nightlight](https://github.com/Darksam08/Set-your-nightlight), the fade anchored to
sunset from [Sunset Night Light](https://github.com/matt-shearing/omarchy-nightlight-auto), and the
warmth slider from [Hyprsunset Night Light](https://github.com/marioxabel/omarchy-hyprsunset).
No code was copied. Sunrise and sunset use the public-domain *Almanac for Computers* algorithm.

## License

MIT

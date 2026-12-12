# Night Light+

An [Omarchy](https://omarchy.org/) bar widget for night light with an adjustable strength.

Omarchy's built-in night light always turns on at 4000K. This widget lets you pick
how warm it gets, from a light 5800K tint to a strong 2500K, and remembers your choice.

## Install

```bash
omarchy plugin add https://github.com/marinac-dev/omarchy-nightlight-plus.git --section right
```

## Use

- **Click** the icon to turn night light on or off at your saved strength.
- **Right-click** for a card with an on/off switch and a strength slider. Further right is
  warmer. The screen follows the slider as you drag, and the strength is saved when you let go.
- **Scroll** over the icon to change the strength 100K at a time.

The icon is bright while night light is on and dimmed while it's off.

### From a terminal or a keybinding

The `nightlight` script in the plugin folder does the same things:

```bash
~/.config/omarchy/plugins/marinac.nightlight/nightlight toggle     # on at the saved strength, or off
~/.config/omarchy/plugins/marinac.nightlight/nightlight on | off
~/.config/omarchy/plugins/marinac.nightlight/nightlight set 4200   # save a strength (2500-5800) and turn on
~/.config/omarchy/plugins/marinac.nightlight/nightlight status
```

For example, to toggle it with Super+Alt+N, add this to `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + ALT + N", "Night light", "~/.config/omarchy/plugins/marinac.nightlight/nightlight toggle")
```

### Hide the built-in night light icon

Omarchy's indicators also show a night light icon while it's on. To show only this widget:

```bash
omarchy bar set omarchy.indicators items '["PasswordlessSudo","PasswordlessLogin","ScreenRecording","RemoteSession","Reminder","Dnd","StayAwake"]' --json
```

## Notes

- Omarchy's own night light toggle in the menu still turns on at 4000K. The widget
  picks up that change the next time you hover it.
- The saved strength lives in `~/.local/state/marinac.nightlight/`.
- It uses hyprsunset, which Omarchy ships, and starts it if it isn't running.

## License

MIT

# Sommelier

![Sommelier: a quiet menu bar, run by you or your agent. Hidden items pour from the three dots in the menu bar into a wine glass made of text.](site/og.png)

Sommelier is a small menu bar manager for macOS 26. It hides the menu bar items you don't need, keeps the rest in order, and finds any of them by name.

```console
$ som set docker hidden
$ som list
hidden       Docker Desktop            com.electron.dockerdesktop
hidden       Tailscale                 io.tailscale.ipn.macsys
visible      Wi‑Fi                     apple.wifi
visible      Control Center            apple.controlcenter  (pinned)
visible      Clock                     apple.clock  (pinned)
```

- **Expand with a click.** Click the three dots to show what's hidden, and click again to put it away. On a notched display, where there's no room, hidden items open in a small panel under the menu bar.
- **Find items by typing.** Press Return to open an item's menu, even while it's hidden.
- **Show an item only when it matters.** For example, show your calendar only while an event is coming up, or Docker only while a monitor is plugged in.
- **Made for agents.** Everything is in one JSON file and one command, `som`, so any agent that can use a shell can rearrange your menu bar.
- **Private.** Sommelier makes no network requests.

## Install

> [!IMPORTANT]
> You need macOS 26. Quit Bartender or any other menu bar manager first, because two managers will fight over the same items.

Run this in Terminal. It puts the app in Applications and links the `som` command into `~/.local/bin`. Run it again to update.

```sh
curl -fsSL https://sommelier.slop.cryo.wtf/install | bash
```

Or have your agent do it: copy the prompt from [sommelier.slop.cryo.wtf](https://sommelier.slop.cryo.wtf/#install).

Or [download Sommelier.dmg](https://github.com/CryogenicPlanet/sommelier/releases/latest/download/Sommelier.dmg) and drag the app into Applications. Apple hasn't notarized it, so macOS blocks the first launch. To allow it, open System Settings, then Privacy & Security, and choose Open Anyway.

macOS asks for two permissions the first time:

- **Accessibility** is required, to read and move items.
- **Screen Recording** is optional. The panel uses it to show each item's own menu bar icon, and shows a grey app icon without it.

To open Sommelier when you log in, run `som login on`.

macOS ties these permissions to one exact build, so it asks for them again after an update.

<details>
<summary>Building from source</summary>

You need Xcode 26.

```sh
git clone https://github.com/CryogenicPlanet/sommelier
cd sommelier
./dev install
```

This builds the app in the cloned folder and runs it from there, so keep the folder. The build uses your Apple Development certificate if you have one, which keeps the permissions across rebuilds.

</details>

## Hide your first items

Nothing is hidden when you first install Sommelier. Pick the items you don't need:

```sh
som list
som set docker hidden
som set tailscale hidden
som apply
```

`som set` saves where an item belongs. `som apply` moves the items there, and borrows your mouse for a moment to do it, so run it when you're not using the mouse. You can name an item by its ID, or by any part of its ID or name that matches one item. Now click the dots to see both items, and click again to hide them.

If you'd rather hide everything except a few items, list those in the [config](#configure-it) and set `newItems` to `hidden`.

Every item is in one of three sections:

- **`visible`** items are always in the menu bar.
- **`hidden`** items are one click away.
- **`alwaysHidden`** items stay hidden when you expand. You can still find them by searching.

## Use it with the mouse

| Do this | To |
|---|---|
| Click the dots | Expand or collapse the menu bar, or open the panel on a notched display |
| Option-click the dots | Open the panel on any display. Start typing to search. |
| Right-click the dots | Expand everything (`alwaysHidden` items too), edit the config, or turn on Open at Login |
| Click or scroll on an empty part of the menu bar | Reveal hidden items for 5 seconds, or open the panel on a notched display |
| Command-drag an item | Rearrange it. Sommelier saves the new order to your config. |
| Right-click an item in the panel | Move it to another section |

macOS keeps one item order for all displays, so expanding on one display expands on all of them.

## Use it from the command line or an agent

```sh
som click tailscale          # open an item's menu, hidden or not
som set docker alwaysHidden  # save where an item belongs
som apply                    # move items there, borrowing the mouse for a moment
som show --for 0             # expand, and stay expanded until `som hide`
som search doc               # open the panel with text already typed
som watch                    # events as JSON lines
```

Run `som` for the full list of commands, and add `--json` to any of them for the raw reply. Errors start with a code that an agent can match on:

```console
$ som click zzz
not_found: no menu bar item matches "zzz"
```

To hand your menu bar to an agent, point it at [`AGENTS.md`](AGENTS.md). It covers the error codes, the local socket behind `som`, and how to change the code.

## Configure it

The config is `~/.config/sommelier/config.json`, and changes apply when you save. If the file has a mistake, `som status` tells you what it is, and the last good config stays in force.

```json
{
  "newItems": "hidden",
  "visible": ["com.bjango.istatmenus-setapp.status", "apple.wifi"],
  "alwaysHidden": ["com.raycast.macos"],
  "rules": [
    { "when": { "textIn": "com.cron.electron" }, "visible": ["com.cron.electron"] }
  ]
}
```

This keeps iStat Menus and Wi-Fi in the menu bar, hides everything else, and shows Notion Calendar only while an event is coming up. Get IDs from `som list`.

### Rules

A rule applies while everything in its `when` holds. Later rules win.

- `host`: this Mac's local host name, so your machines can share one file and still differ. `scutil --get LocalHostName` prints it.
- `external`: `true` while a display other than the built-in one is attached.
- `textIn`: the ID of an item that's showing text beside its icon.

### All fields

| Field | Default | Meaning |
|---|---|---|
| `visible`, `hidden`, `alwaysHidden` | `[]` | Item IDs, left to right. `*` matches anything, and an exact ID beats a pattern. |
| `newItems` | `"visible"` | Section for items that no list mentions. |
| `rules` | `[]` | Changes that apply while a condition holds. |
| `enforceOrder` | `true` | Keep listed items in list order. |
| `fitNotch` | `true` | Hide the leftmost visible items that don't fit beside the notch. Listed items go last. |
| `showAllOnLargeDisplays` | `false` | Keep `hidden` items on show while a display with room for them is active. |
| `style` | `"auto"` | What the dots open: `inline` expands the menu bar, `panel` opens the panel, and `auto` uses the panel on notched displays. |
| `rehideAfter` | `5` | Seconds before revealed items hide again. `0` keeps them. Expanding with the dots always keeps them. |
| `clickToReveal`, `scrollToReveal`, `hoverToReveal` | `true`, `true`, `false` | Gestures on the empty menu bar. |
| `hotkey` | none | Opens the panel, for example `"cmd+shift+b"`. Use `cmd`, `shift`, `opt`, or `ctrl` with a letter, a digit, `space`, `tab`, or a backtick. |

## Good to know

- **Sommelier needs macOS 26.** It has been tested on macOS 26.7, on one MacBook with an external display. macOS 27 changes how the menu bar works, and Sommelier doesn't support it yet.
- **Sommelier never moves your mouse unless you ask.** macOS has no API for reordering items, so moving one takes a simulated Command-drag. That happens only when you run `som apply` or move an item from the panel. Otherwise, Sommelier shows and hides items without touching the pointer.
- **The clock and Control Center can't move.** macOS pins them, and `som list` marks them `pinned`.

## Develop

```sh
swift test    # config, rules, and planning
./dev run     # build, then run in this terminal
```

[`AGENTS.md`](AGENTS.md) explains how the code is laid out and what macOS does behind the scenes.

## License

[MIT](LICENSE)

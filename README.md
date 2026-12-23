<p align="center"><img src="Assets/icon.png" width="128" alt=""></p>
<h1 align="center">Sommelier</h1>
<p align="center">A small menu bar manager for macOS 26 that you or your coding agent can run.</p>

![A crowded menu bar before Sommelier, and the same bar with three icons and a dots button after](Assets/menu-bar.png)

Sommelier hides the menu bar items you don't need, keeps the rest in order, and finds any of them by name.

- **Click the dots to expand, and click again to collapse.** On a notched display, where there's no room, hidden items open in a slim strip under the menu bar.
- **Type to find an item.** Press Return to open its menu, even while it's hidden.
- **Set different rules for each Mac.** Show an item only on one machine, only with an external display attached, or only when it has something to say, such as an upcoming calendar event.
- **Script all of it.** There's one JSON config file, a `som` command, and a local socket. Any agent that can run a shell command can rearrange your menu bar.
- **Stays on your Mac.** Sommelier makes no network requests, and has no dependencies beyond macOS.

## Install

You need macOS 26 and Xcode 26. Quit Bartender or any other menu bar manager first, because two managers will fight over the same items.

```sh
git clone https://github.com/CryogenicPlanet/sommelier
cd sommelier
./dev install
som login on    # optional: open at login
```

This builds `Sommelier.app` in the cloned folder, links `som` into `~/.local/bin`, and starts the app. Keep the folder, since that's where the app runs from.

macOS asks for two permissions the first time:

- **Accessibility** is required, to read and move items.
- **Screen Recording** is optional. Sommelier uses it to copy each item's menu bar icon for the strip, and shows a grey app icon without it.

> [!NOTE]
> The build uses your Apple Development signing identity if you have one, which Xcode creates when you sign in with an Apple ID. Without it, the app still builds, but macOS asks for the permissions again after each rebuild.

## Use it

| Do this | To |
|---|---|
| Click the dots | Expand or collapse the menu bar, or open the strip on a notched display |
| Option-click the dots | Open the strip on any display. Start typing to search. |
| Right-click the dots | Expand everything, edit the config, or turn on Open at Login |
| Click or scroll on an empty part of the menu bar | Reveal hidden items for a few seconds, or open the strip on a notched display |
| Command-drag an item | Rearrange it. Sommelier saves the new order to your config. |
| Right-click an item in the strip | Move it to another section |

Every item is in one of three sections:

- **`visible`** items are always in the menu bar.
- **`hidden`** items are one click away.
- **`alwaysHidden`** items stay out of the way when you expand. Find them by searching, or with Expand Everything in the right-click menu.

macOS keeps one item order for all displays, so revealing items on one display reveals them on all of them.

## Use it from the command line or an agent

```sh
som list                     # every item, its ID, and its section
som click tailscale          # open an item's menu, hidden or not
som set docker alwaysHidden  # move an item and save it
som show --for 0             # expand until `som hide`
som search doc               # open the strip with text already typed
som watch                    # events as JSON lines
```

Name an item by its ID, or by any part of its ID or name that matches one item. Run `som` for the full list of commands, and add `--json` to any of them for the raw reply.

To hand your menu bar to an agent, point it at [`AGENTS.md`](AGENTS.md). It covers error codes, the socket, and how to change the code.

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

- `host`: this Mac's local host name, so your machines can share one file and still differ.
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
| `style` | `"auto"` | What the dots open: `inline`, `panel` (the strip), or `auto`, which uses the strip on notched displays. |
| `rehideAfter` | `5` | Seconds before revealed items hide again. `0` keeps them. Expanding with the dots always keeps them. |
| `clickToReveal`, `scrollToReveal`, `hoverToReveal` | `true`, `true`, `false` | Gestures on the empty menu bar. |
| `hotkey` | none | Opens the strip, for example `"cmd+shift+b"`. |

## Good to know

- **macOS 26 only.** Sommelier has been tested on macOS 26.7 on one MacBook with an external display. It relies on how the menu bar works in this release, and macOS 27 will need changes.
- **It moves items with a simulated Command-drag**, because macOS has no other way to do it. Sommelier waits until your mouse is still, so an item can take a moment to land.
- **Some items can't move.** macOS pins the clock and Control Center, and `som list` marks them `pinned`.

## Develop

```sh
swift test    # config, rules, and planning
./dev run     # build, then run in this terminal
```

[`AGENTS.md`](AGENTS.md) explains how the code is laid out and what macOS does behind the scenes.

## License

[MIT](LICENSE)

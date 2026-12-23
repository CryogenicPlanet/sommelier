# Sommelier

Menu bar manager for macOS 26. Read `README.md` for what it does.

## To change someone's menu bar

You don't need this code. Use `som`, or edit `~/.config/sommelier/config.json` and run `som reload`, which fails with the reason if the file is wrong.

- `som list --json` gives IDs. `section` is where an item is, `wanted` is where the config puts it.
- `som plan` previews moves. `som apply` makes them and retries anything marked `stuck`.
- `som apply` drags with the real mouse pointer. Save every change with `som set` first, tell the person, then run it once. `som set` never touches the mouse: when an item can't get there without a drag, it saves and fails with `needs_mouse`.
- Errors carry a stable `code`: `not_found`, `ambiguous`, `pinned`, `stuck`, `rule_wins`, `needs_mouse`, `bad_config`, `bad_request`, `no_permission`.
- Without `som`, write one JSON object per line to `~/Library/Application Support/Sommelier/som.sock`, for example `{"cmd":"set","item":"apple.wifi","section":"visible"}`. `Wire.swift` defines every field.

## To change the code

- `SommelierCore` is pure and tested: config, rules, planning, wire format. Put decisions there. `Sommelier` talks to macOS. `som` only parses arguments and prints.
- `MenuBar.swift` reads items, `Mover.swift` drags them, `StatusItems.swift` hides them, and `Controller.swift` owns all state. macOS 27 changes how reading and dragging work, and those first three files are what would need replacing.
- A new command needs a case in `Request.Command`, a branch in `Controller.handle`, and one in `som`. The compiler points out the last two. A new config field goes in `Config`, its `init(from:)` and the README table.
- Errors are `Failure` values with a code. Decode strictly, so a typo is an error and never ignored.
- `swift test` checks the core. Format with `xcrun swift-format format -i -r Sources Tests Package.swift`.
- `SOMMELIER_DIR=/some/folder ./dev run` uses a separate config and socket, and borrows the terminal's Accessibility grant. Quit the installed copy and any other menu bar manager first. Point `som` at the same folder.

## What macOS does, learned by testing on 26.7

- Control Center owns every status item window. Accessibility knows whose item it is, the window server knows its ID, and `Scanner` joins them by position. Both are only right when the bar has stopped moving.
- Items reorder only by Command-drag. The press must name the dragged window and the release must name the window to land left of, both through the session event tap. Posting to a process does nothing.
- Pressing an item through Accessibility works even when it is off screen.
- An item that is off screen has no pixels. `Glyphs.swift` captures each one while it shows and keeps it in `~/Library/Caches/Sommelier/glyphs`.
- There is one item order and one divider width for all displays.
- A drag borrows the real pointer, so nothing may drag unless a person asked for that move. Only `arrange(drag: true)` can, and automatic work never passes it. Drags also wait until the mouse has been still for a second.
- The dividers don't need drags. `StatusItems.place` makes one again at a new position.
- Items behind the notch aren't drawn. Their frames go stale and a drag can't name them, so `drawnWindows` uses another display's copy when there is one.

## Before you test

Don't test moves on a Mac that someone is using. `./dev run`, `som apply` and moving an item from the panel all disturb it. The unit tests are safe anywhere.

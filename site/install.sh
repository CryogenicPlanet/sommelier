#!/bin/bash
# Installs the latest Sommelier: curl -fsSL https://sommelier.slop.cryo.wtf/install | bash
# It downloads the app from GitHub releases, checks its SHA-256, puts it in /Applications, and links
# the `som` command into ~/.local/bin. It needs no sudo. Set SOMMELIER_APP_DIR to install elsewhere.
# To install without starting the app: curl -fsSL … | bash -s -- --no-open
set -euo pipefail

# Wrapped in a function so that a download cut short runs nothing.
main() {
  local base="${SOMMELIER_RELEASE:-https://github.com/CryogenicPlanet/sommelier/releases/latest/download}"
  local dir="${SOMMELIER_APP_DIR:-/Applications}" bin="${SOMMELIER_BIN_DIR:-$HOME/.local/bin}"
  local open=yes running expected actual manager
  [ "${1:-}" = --no-open ] && open=no
  fail() { printf '%s\n' "$*" >&2; exit 1; }

  [ "$(uname -s)" = Darwin ] || fail "Sommelier works only on macOS."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -eq 26 ] ||
    fail "Sommelier needs macOS 26, and this Mac has $(sw_vers -productVersion)."
  [ -w "$dir" ] || fail "You can't write to $dir. Set SOMMELIER_APP_DIR to a folder you own, such as ~/Applications."
  local app="$dir/Sommelier.app"

  # A copy running from somewhere else, such as a build from source, would fight this one.
  running="$(ps -axo comm= | grep '/Sommelier.app/Contents/MacOS/Sommelier$' | grep -vxF "$app/Contents/MacOS/Sommelier" | head -1 || true)"
  if [ "$open" = yes ] && [ -n "$running" ]; then
    fail "Another copy of Sommelier is running from ${running%/Contents/*}. Quit it, then try again."
  fi

  work="$(mktemp -d)"
  trap 'hdiutil detach -quiet "$work/image" 2>/dev/null || true; rm -rf "$work"' EXIT

  echo "Downloading Sommelier…"
  curl -fsSL -o "$work/Sommelier.dmg" "$base/Sommelier.dmg" || fail "The download failed, so nothing was installed."
  curl -fsSL -o "$work/sha256" "$base/Sommelier.dmg.sha256" || fail "The download failed, so nothing was installed."
  expected="$(awk '{print $1}' "$work/sha256")"
  actual="$(shasum -a 256 "$work/Sommelier.dmg" | awk '{print $1}')"
  [ -n "$expected" ] && [ "$expected" = "$actual" ] || fail "The download doesn't match its checksum, so nothing was installed."

  mkdir "$work/image"
  hdiutil attach -quiet -nobrowse -readonly -mountpoint "$work/image" "$work/Sommelier.dmg"
  ditto "$work/image/Sommelier.app" "$work/Sommelier.app"
  codesign --verify --strict "$work/Sommelier.app" || fail "The app is damaged, so nothing was installed."

  if pgrep -f "^$app/Contents/MacOS/Sommelier" >/dev/null; then
    "$app/Contents/MacOS/som" quit >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -f "^$app/Contents/MacOS/Sommelier" >/dev/null || break; sleep 0.3; done
  fi
  rm -rf "$app"
  mv "$work/Sommelier.app" "$app"
  mkdir -p "$bin"
  ln -sfn "$app/Contents/MacOS/som" "$bin/som"
  echo "Installed Sommelier in $dir, and the som command in $bin."

  case ":$PATH:" in
    *":$bin:"*) ;;
    *) echo "$bin isn't on your PATH. Add this line to ~/.zshrc, then open a new terminal:"
       echo "  export PATH=\"$bin:\$PATH\"" ;;
  esac
  for manager in "Bartender" "Ice" "Hidden Bar"; do
    if pgrep -x "$manager" >/dev/null; then
      echo "Quit $manager before you use Sommelier. Two menu bar managers will fight over the same items."
    fi
  done
  [ "$open" = yes ] || return 0
  open "$app"
  echo "Allow Sommelier under Accessibility when macOS asks. Then run: som list"
}

main "$@"

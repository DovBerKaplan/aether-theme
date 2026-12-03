#!/usr/bin/env bash
# Install the Aether Lock screen that kscreenlocker shows when the session locks or wakes (needs sudo).
#   sudo install/install-lockscreen.sh          install
#   sudo install/install-lockscreen.sh --revert put Plasma's own lock screen back
# Plasma 6 has no look-and-feel hook for the lock screen: the greeter loads LockScreen.qml from the
# shell package, so that one file is replaced (dpkg-diverted, so a Plasma update does not undo it);
# the rest lives in an aether/ folder beside it, which nothing else touches.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${LOCKSCREEN_DEST:-/usr/share/plasma/shells/org.kde.plasma.desktop/contents/lockscreen}"
SRC="$ROOT/login/lockscreen"
LOGIN="$ROOT/login/aether-lock"
RIB="$ROOT/plasmoids/org.aether.ribbons/contents"
FILE="$DEST/LockScreen.qml"
divertable() { [[ -z "${LOCKSCREEN_DEST:-}" ]] && command -v dpkg-divert >/dev/null; }

[[ -n "${LOCKSCREEN_DEST:-}" || $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }

if [[ "${1:-}" == "--revert" ]]; then
  rm -rf "$DEST/aether"
  if divertable && dpkg-divert --list "$FILE" | grep -q .; then
    rm -f "$FILE"; dpkg-divert --remove --rename "$FILE"
  elif [[ -f "$FILE.distrib" ]]; then
    mv -f "$FILE.distrib" "$FILE"
  fi
  echo "Plasma's own lock screen restored."
  exit 0
fi

command -v qsb6 >/dev/null || { echo "missing qsb6 (qt6-shader-baker)" >&2; exit 1; }
[[ -f "$FILE" ]] || { echo "no $FILE - is this Plasma 6?" >&2; exit 1; }

# Keep the original: diverted under dpkg, a plain .distrib copy elsewhere.
if divertable; then
  dpkg-divert --list "$FILE" | grep -q . || dpkg-divert --local --rename --add "$FILE" >/dev/null
elif [[ ! -f "$FILE.distrib" ]]; then
  cp "$FILE" "$FILE.distrib"
fi

rm -rf "$DEST/aether"
mkdir -p "$DEST/aether/components"
# The accent file lives in the user's home: bake its path in, and seed it (aether-accent-sync keeps it current).
OWNER="${SUDO_USER:-$USER}"; OHOME="$(getent passwd "$OWNER" | cut -d: -f6)"
sed "s|@HOME@|$OHOME|" "$SRC/AetherLockUi.qml" > "$DEST/aether/AetherLockUi.qml"
ACC="$OHOME/.local/share/aether/lock-accent.qml"
if [[ ! -f "$ACC" ]]; then
  rgb="$(sudo -u "$OWNER" kreadconfig6 --file kdeglobals --group Colors:Selection --key BackgroundNormal 2>/dev/null || true)"
  IFS=, read -r r g b <<< "${rgb:-0,242,254}"
  distro="$(. /etc/os-release; echo "${ID:-} ${ID_LIKE:-}")"
  sudo -u "$OWNER" mkdir -p "$(dirname "$ACC")"
  printf 'import QtQuick\nItem { property string accent: "#%02x%02x%02x"; property string distro: "%s" }\n' "$r" "$g" "$b" "$distro" | sudo -u "$OWNER" tee "$ACC" >/dev/null
fi
cp "$LOGIN/components/GlassButton.qml" "$LOGIN/components/Icon.qml" "$DEST/aether/components/"
cp -r "$LOGIN/icons" "$DEST/aether/icons"
# The desktop's own wallpaper, drawn live: the ribbons shader and the mark.
cp "$RIB/ui/Mark.qml" "$RIB/ui/logos.js" "$DEST/aether/"
qsb6 --glsl "300 es,100 es,120,150" --hlsl 50 --msl 12 -o "$DEST/aether/ribbons.frag.qsb" "$RIB/shaders/ribbons.frag"
install -m 644 "$SRC/LockScreen.qml" "$FILE"
chmod -R a+rX "$DEST/aether"
echo "Installed the Aether lock screen in $DEST (active from the next lock)."

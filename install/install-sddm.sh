#!/usr/bin/env bash
# Install the Aether Lock login screen (needs sudo).
#   sudo install/install-sddm.sh          install + make it the active SDDM theme
#   sudo install/install-sddm.sh --revert switch back to the previous theme
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST=/usr/share/sddm/themes/aether-lock
# System Settings writes the active theme here, and it is read after other conf.d files.
CONF=/etc/sddm.conf.d/kde_settings.conf
# Own drop-in: System Settings rewrites kde_settings.conf, so keep this override apart.
INPUT=/etc/sddm.conf.d/aether-lock-input.conf
PREV=/etc/sddm.conf.d/.aether-lock-previous-theme

[[ $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }
command -v kwriteconfig6 >/dev/null || { echo "missing kwriteconfig6" >&2; exit 1; }

current="$(kreadconfig6 --file "$CONF" --group Theme --key Current 2>/dev/null || true)"

if [[ "${1:-}" == "--revert" ]]; then
  prev="$(cat "$PREV" 2>/dev/null || echo breeze)"
  kwriteconfig6 --file "$CONF" --group Theme --key Current "$prev"
  rm -f "$INPUT"
  echo "Reverted SDDM theme to: $prev"
  exit 0
fi

rm -rf "$DEST"
# Backgrounds are generated, not stored in git.
if [[ ! -f "$ROOT/login/aether-lock/backgrounds/aether-night.png" ]]; then
  python3 "$ROOT/theme/generators/gen_wallpaper.py" >/dev/null
  python3 "$ROOT/theme/generators/gen_lock_wallpaper.py" >/dev/null
fi
cp -r "$ROOT/login/aether-lock" "$DEST"
chmod -R a+rX "$DEST"
[[ "$current" != "aether-lock" && -n "$current" ]] && echo "$current" > "$PREV"
kwriteconfig6 --file "$CONF" --group Theme --key Current aether-lock
# The greeter runs as the sddm user, so the pointer must live system-wide: the bright Bibata Ice
# (ful1e5, GPL-3.0 - see NOTICE), the same one the user session wears.
CURSOR_DIR=/usr/share/icons/Bibata-Modern-Ice
if [[ ! -d "$CURSOR_DIR" ]]; then
  tar -xJf "$ROOT/install/cursors/Bibata-Modern-Ice.tar.xz" -C /usr/share/icons/
fi
kwriteconfig6 --file "$CONF" --group Theme --key CursorTheme Bibata-Modern-Ice
kwriteconfig6 --file "$CONF" --group Theme --key Font "Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
# Empty InputMethod beats the greeter's default qtvirtualkeyboard.
printf '[General]\nInputMethod=\n' > "$INPUT"
echo "Virtual keyboard disabled on the SDDM greeter ($INPUT)."
echo "Installed $DEST (previous theme: ${current:-none}). Active from the next login screen."

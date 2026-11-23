#!/usr/bin/env bash
# Build and install Aether Spectacle, the fork of KDE's Spectacle that wears the island's glass: the
# capture overlay's toolbars blur the frozen screen under them, and the viewer is one sheet of glass
# over KWin's blur like the Kvantum apps. It shadows the stock Spectacle by its own desktop id
# (org.kde.spectacle.desktop) and its D-Bus activation, so the shortcuts (PrtSc, Win+Shift+S...) and KWin's screenshot grant
# - given to the executable the desktop file names - land on the fork.
#   install-spectacle.sh                     build ~/aether-spectacle (branch aether)
#   install-spectacle.sh /path/to/source     build another checkout
#   install-spectacle.sh --uninstall         back to the stock Spectacle
# No sudo; the build needs Spectacle's -dev packages (see docs/INSTALL.md).
set -euo pipefail
D="$HOME/.local/share"
OPT="$HOME/.local/opt/aether-spectacle"
DESKTOP="$D/applications/org.kde.spectacle.desktop"
SERVICES="$D/dbus-1/services"
# KWin starts Spectacle through the bus name org.kde.spectacle, which hands over to this systemd
# unit: a drop-in points the unit at the fork as well.
UNIT=app-org.kde.spectacle.service
UNITDIR="$HOME/.config/systemd/user"
DROPIN="$UNITDIR/$UNIT.d/aether-spectacle.conf"
PRUNE=aether-screenshot-prune
PRUNE_DAYS=90

stop_running() { systemctl --user stop "$UNIT" 2>/dev/null || true; pkill -x spectacle 2>/dev/null || true; }
reload() {
  systemctl --user daemon-reload
  dbus-send --session --dest=org.freedesktop.DBus --type=method_call / org.freedesktop.DBus.ReloadConfig 2>/dev/null || true
  command -v update-desktop-database >/dev/null && update-desktop-database -q "$D/applications" || true
  kbuildsycoca6 >/dev/null 2>&1 || true
}

if [[ ${1:-} == --uninstall ]]; then
  stop_running
  systemctl --user disable --now "$PRUNE.timer" 2>/dev/null || true
  rm -f "$UNITDIR/$PRUNE.service" "$UNITDIR/$PRUNE.timer" "$HOME/.local/bin/aether-screenshot-prune"
  rm -rf "$OPT"; rm -f "$DESKTOP" "$SERVICES/org.kde.Spectacle.service" "$SERVICES/org.kde.spectacle.service" "$DROPIN"
  rmdir "$(dirname "$DROPIN")" 2>/dev/null || true
  reload
  echo "Aether Spectacle removed: the stock Spectacle is back."
  exit 0
fi

SRC="${1:-$HOME/aether-spectacle}"
[[ -f $SRC/src/Gui/FloatingBackground.qml ]] || { echo "not a Spectacle source tree: $SRC" >&2; exit 1; }
grep -q backdrop "$SRC/src/Gui/FloatingBackground.qml" || echo "warning: $SRC looks like the stock Spectacle, not the aether branch" >&2

echo "== build"
cmake -S "$SRC" -B "$SRC/build" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$OPT" -DBUILD_TESTING=OFF >/dev/null
cmake --build "$SRC/build" -j"$(nproc)"
stop_running # a running instance keeps the old binary (Spectacle stays resident after a capture)
cmake --install "$SRC/build" >/dev/null
BIN="$OPT/bin/spectacle"
[[ -x $BIN ]] || { echo "no binary at $BIN" >&2; exit 1; }
echo "  $BIN"

echo "== desktop entry and D-Bus activation"
mkdir -p "$(dirname "$DESKTOP")" "$SERVICES" "$(dirname "$DROPIN")"
src_desktop="$OPT/share/applications/org.kde.spectacle.desktop"
[[ -f $src_desktop ]] || src_desktop=/usr/share/applications/org.kde.spectacle.desktop
# Every Exec on the fork's binary; KWin's blur added to the Wayland interfaces it may use.
sed -E -e "s|^Exec=[^ ]*spectacle|Exec=$BIN|" \
       -e '/^X-KDE-Wayland-Interfaces=/{/org_kde_kwin_blur/!s/$/,org_kde_kwin_blur/}' \
       "$src_desktop" > "$DESKTOP"
# Both of the stock bus names, through the stock unit - which the drop-in turns to the fork.
for name in org.kde.Spectacle org.kde.spectacle; do
  printf '[D-BUS Service]\nName=%s\nExec=%s --dbus\nSystemdService=%s\n' "$name" "$BIN" "$UNIT" > "$SERVICES/$name.service"
done
printf '[Service]\nExecStart=\nExecStart=%s --dbus\n' "$BIN" > "$DROPIN"
# Screenshots expire: a daily pass (system/aether-screenshot-prune) deletes the images older than
# $PRUNE_DAYS days. A phone's files are only touched once its id is in ~/.config/aether-screenshot-prune.conf.
mkdir -p "$HOME/.local/bin"
install -m 755 "$(dirname "$0")/../system/aether-screenshot-prune" "$HOME/.local/bin/aether-screenshot-prune"
printf '[Unit]\nDescription=Delete screenshots older than %s days\n\n[Service]\nType=oneshot\nExecStart=%%h/.local/bin/aether-screenshot-prune %s\n' \
  "$PRUNE_DAYS" "$PRUNE_DAYS" > "$UNITDIR/$PRUNE.service"
printf '[Unit]\nDescription=Daily screenshot expiry\n\n[Timer]\nOnCalendar=daily\nPersistent=true\n\n[Install]\nWantedBy=timers.target\n' > "$UNITDIR/$PRUNE.timer"
reload
systemctl --user enable --now "$PRUNE.timer" >/dev/null 2>&1
echo "Aether Spectacle is installed: PrtSc or Win+Shift+S. Screenshots expire after $PRUNE_DAYS days."

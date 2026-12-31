#!/bin/sh
# tools/build/linux/appimage/appimage-distro-check.sh
#
# Runs inside one distribution container for appimage-distro-sweep.sh, in
# plain sh because Alpine has no bash. It reads the C library the image really
# has, independently of the AppImage's own preflight, decides what the AppImage
# must do there, and checks it:
#   - musl, or glibc older than the ceiling: --help is refused with the
#     preflight's exit status and a sentence on stderr;
#   - glibc at or above the ceiling: --help exits 0, and on an apt or pacman image
#     the argument-free desktop launch, as an unprivileged user under Xvfb,
#     maps its status window, docks its icon in an XEmbed tray (stalonetray,
#     or trayer where the image has no stalonetray) and quits from the tray
#     menu with no process left behind.
# The container has no keyboard, so the desktop launch is the no-keyboard
# state the AppImage catalogue also sees.
#
# Usage (from appimage-distro-sweep.sh only):
#   sh appimage-distro-check.sh <AppImage> <glibc ceiling> <refusal exit status> <status window title> <icon class>

set -eu

APPIMAGE="$1"
CEILING="$2"
REFUSAL_EXIT="$3"
# The status window's title: the application's display name, which the caller
# reads from the repository (this script runs alone inside each image).
STATUS_TITLE="$4"
# The tray icon's X class: the indicator id, which is the application slug.
ICON_CLASS="$5"
LOG_DIR="$(mktemp -d)"

fail() {
	echo "[ERR] $*" >&2
	exit 1
}

# The XEmbed tray this image's apt can install. stalonetray was removed from
# Debian 12 (it is back in Debian 13), so bookworm has no candidate for it and
# an unconditional install failed there every time; trayer implements the same
# freedesktop system-tray protocol and bookworm carries it. Needs an updated
# apt cache; prints nothing when neither tray has a candidate.
xembed_tray_package() {
	for candidate in stalonetray trayer; do
		if apt-cache policy "$candidate" 2> /dev/null | grep -q 'Candidate: [^(]'; then
			echo "$candidate"
			return 0
		fi
	done
	return 1
}

# ----------------------------------------------------------------------
# 1. What the image's C library is
# ----------------------------------------------------------------------
if [ -e /lib/ld-musl-x86_64.so.1 ]; then
	expected=refuse
	libc=musl
else
	libc="$(ldd --version 2>&1 | head -n 1 | sed -n 's/.* \([0-9][0-9]*\.[0-9][0-9]*\)[^ ]*$/\1/p')"
	[ -n "$libc" ] || fail "ENVIRONMENT: neither musl nor a glibc ldd version in this image."
	if [ "$(printf '%s\n%s\n' "$libc" "$CEILING" | sort -t . -k 1,1n -k 2,2n | head -n 1)" = "$CEILING" ]; then
		expected=run
	else
		expected=refuse
	fi
	libc="glibc $libc"
fi
echo "C library: $libc; the AppImage must $expected (ceiling glibc $CEILING)."

# ----------------------------------------------------------------------
# 2. A command-line launch, with no other package installed
# ----------------------------------------------------------------------
cp "$APPIMAGE" /tmp/ErgoptiPlus.AppImage
chmod 755 /tmp/ErgoptiPlus.AppImage
status=0
# A private TMPDIR: the runtime extracts under it, and the desktop launch below
# runs as another user, who could not write over root's extraction.
env USER=root LANG=C TMPDIR="$(mktemp -d)" /tmp/ErgoptiPlus.AppImage --appimage-extract-and-run --help \
	> "$LOG_DIR/help.out" 2> "$LOG_DIR/help.err" || status=$?
if [ "$expected" = refuse ]; then
	[ "$status" = "$REFUSAL_EXIT" ] || {
		cat "$LOG_DIR/help.err" >&2
		fail "--help exited $status, not the refusal status $REFUSAL_EXIT."
	}
	case "$libc" in
		musl) grep -q 'musl' "$LOG_DIR/help.err" || fail "The refusal does not name musl." ;;
		*) grep -q "glibc ${libc#glibc }" "$LOG_DIR/help.err" || fail "The refusal does not name $libc." ;;
	esac
	echo "[OK] Refused with status $status: $(sed -n 2p "$LOG_DIR/help.err")"
	exit 0
fi
[ "$status" = 0 ] || {
	tail -n 20 "$LOG_DIR/help.err" >&2
	fail "--help exited $status on $libc."
}
echo "[OK] --help exits 0 on $libc."

# ----------------------------------------------------------------------
# 3. A desktop launch, where the image's package manager can install an X
#    server and GTK 3
# ----------------------------------------------------------------------
# The windows' binding is the image's own lgi, built for LuaJIT, beside the
# host's typelibs ({tools.build}/linux/network-runtime/stage-linux-network-runtime.py stage_lgi). The
# field report this answers: Arch Linux, whose generic lua-lgi is a Lua 5.4
# build, never opened a window from the AppImage.
(cd "$LOG_DIR" && /tmp/ErgoptiPlus.AppImage --appimage-extract > "$LOG_DIR/extract.log" 2>&1) \
	|| fail "ENVIRONMENT: the AppImage did not extract."
lgi_probe() {
	bash -c 'source "$1/usr/lib/ergopti/network-runtime-env.sh" "$1/usr" "$1/usr/lib/ergopti" && exec "$1/usr/bin/luajit" -e "$2"' \
		lgi-probe "$LOG_DIR/squashfs-root" "$1"
}
if command -v pacman > /dev/null 2>&1; then
	pacman -Sy --noconfirm --needed gtk3 webkit2gtk-4.1 xorg-server-xvfb > "$LOG_DIR/pacman.log" 2>&1 || {
		tail -n 5 "$LOG_DIR/pacman.log" >&2
		fail "ENVIRONMENT: GTK 3 and WebKitGTK 4.1 did not install."
	}
	if pacman -Q lua51-lgi > /dev/null 2>&1; then fail "ENVIRONMENT: the image must not provide lua51-lgi."; fi
	# lgi's GTK override initialises GTK, as the daemon's tray launch has: a display.
	Xvfb :91 -screen 0 1024x768x24 > /dev/null 2>&1 &
	xvfb=$!
	sleep 2
	DISPLAY=:91 lgi_probe 'local missing = require("core.ui.engine.gui_stack").windows_missing()
		if missing then io.stderr:write(missing, "\n") os.exit(1) end' 2> "$LOG_DIR/lgi.err" || {
		cat "$LOG_DIR/lgi.err" >&2
		kill "$xvfb" 2> /dev/null || true
		fail "The windows cannot load beside the host's GTK 3 and WebKitGTK 4.1."
	}
	kill "$xvfb" 2> /dev/null || true
	echo "[OK] The bundled lgi loads WebKitGTK 4.1 from the host's typelibs, without lua51-lgi."
fi

# Arch carries the newest GLib and GTK of the matrix, and in the 2026-11-25
# field report (Arch, KDE Plasma 6) luajit crashed there in the Ubuntu 22.04
# libdconfsettings.so the image bundled. Its dconf and
# glib-networking modules are installed so the daemon loads them, and no
# libayatana, so the image's fallback tray library runs on Arch's GTK.
if command -v apt-get > /dev/null 2>&1; then
	export DEBIAN_FRONTEND=noninteractive
	apt-get update -q > "$LOG_DIR/packages.log" 2>&1 || fail "ENVIRONMENT: apt-get update failed."
	tray="$(xembed_tray_package)" || fail "ENVIRONMENT: apt has neither stalonetray nor trayer."
	set -- xvfb libgtk-3-0 x11-utils "$tray" xdotool dbus procps
	install_desktop() { apt-get install -y -q --no-install-recommends "$@"; }
elif command -v pacman > /dev/null 2>&1; then
	tray=stalonetray
	set -- xorg-server-xvfb gtk3 xorg-xwininfo stalonetray xdotool dbus procps-ng dconf glib-networking \
		gsettings-desktop-schemas
	install_desktop() { pacman -Syu --noconfirm --needed "$@"; }
else
	echo "[OK] Neither apt-get nor pacman in this image: the desktop launch is checked on apt and pacman images only."
	exit 0
fi
echo "XEmbed tray: $tray."
install_desktop "$@" >> "$LOG_DIR/packages.log" 2>&1 || {
	tail -n 5 "$LOG_DIR/packages.log" >&2
	fail "ENVIRONMENT: the desktop packages did not install."
}
lgi_probe 'local lgi = require("lgi"); assert(lgi.GObject.Object and lgi.GLib.MAJOR_VERSION == 2)' 2> "$LOG_DIR/lgi.err" || {
	cat "$LOG_DIR/lgi.err" >&2
	fail "The bundled lgi does not load beside the host's GLib."
}
echo "[OK] The bundled lgi loads beside the host's GLib."
useradd --create-home tester
cp /tmp/ErgoptiPlus.AppImage /home/tester/ErgoptiPlus.AppImage
chown tester: /home/tester/ErgoptiPlus.AppImage

# -displayfd picks a free display: containers sharing the host network also
# share the abstract X socket namespace.
Xvfb -displayfd 3 -screen 0 1280x800x24 3> "$LOG_DIR/display" > /dev/null 2>&1 &
for _ in $(seq 1 40); do [ -s "$LOG_DIR/display" ] && break; sleep 0.25; done
[ -s "$LOG_DIR/display" ] || fail "ENVIRONMENT: Xvfb never started."
DISPLAY=":$(cat "$LOG_DIR/display")"
export DISPLAY
# Each tray names its own top-level window: stalonetray after itself, trayer
# "panel". The docked icon is found by its own WM class, not by size: trayer
# adds a 1-pixel-wide spacer beside each icon, which a "not 1x1" test took for
# the icon and right-clicked.
case "$tray" in
	stalonetray)
		stalonetray --geometry 1x1+0+0 --icon-size 48 --window-type dock > /dev/null 2>&1 &
		tray_name=stalonetray
		;;
	trayer)
		trayer --edge top --align left --widthtype pixel --width 200 --heighttype pixel --height 48 \
			--SetDockType true > /dev/null 2>&1 &
		tray_name=panel
		;;
esac
tray_window=""
for _ in $(seq 1 40); do
	tray_window="$(xwininfo -name "$tray_name" 2> /dev/null | awk '/Window id:/ { print $4 }' || true)"
	[ -n "$tray_window" ] && break
	sleep 0.25
done
[ -n "$tray_window" ] || fail "ENVIRONMENT: $tray never started."

su tester -s /bin/sh -c "cd && export DISPLAY=$DISPLAY USER=tester XDG_RUNTIME_DIR=\$(mktemp -d) &&
	exec dbus-run-session -- ./ErgoptiPlus.AppImage --appimage-extract-and-run" > "$LOG_DIR/app.log" 2>&1 &
app=$!
stop() {
	kill "$app" 2> /dev/null || true
	pkill -KILL -u tester 2> /dev/null || true
	tail -n 25 "$LOG_DIR/app.log" >&2
	fail "$*"
}

status_window=""
for _ in $(seq 1 40); do
	sleep 1
	kill -0 "$app" 2> /dev/null || stop "The AppImage exited before its status window appeared."
	status_window="$(xwininfo -root -tree 2> /dev/null |
		awk -v title="\"$STATUS_TITLE\": (" 'index($0, title) { print $1; exit }')"
	[ -n "$status_window" ] && break
done
[ -n "$status_window" ] || stop "No status window within 40 s."
xwininfo -id "$status_window" | grep -q 'Map State: IsViewable' || stop "The status window is not mapped."
echo "[OK] The status window is on screen."

icon=""
for _ in $(seq 1 20); do
	icon="$(xwininfo -tree -id "$tray_window" | grep -E '^ +0x' | grep -F "(\"$ICON_CLASS\" " | tail -n 1 || true)"
	[ -n "$icon" ] && break
	sleep 0.5
done
[ -n "$icon" ] || stop "No icon docked in $tray."
echo "[OK] The icon docks in an XEmbed tray."

# Quit is the last row of the tray menu: Up from no selection reaches it.
read -r x y w h << GEOMETRY
$(xwininfo -id "$(echo "$icon" | awk '{ print $1 }')" | awk '/Absolute upper-left X/ { x = $NF }
	/Absolute upper-left Y/ { y = $NF } /Width/ { w = $NF } /Height/ { h = $NF } END { print x, y, w, h }')
GEOMETRY
xdotool mousemove $((x + w / 2)) $((y + h / 2)) click 3
sleep 2
xdotool key Up
sleep 0.5
xdotool key Return
for _ in $(seq 1 30); do
	kill -0 "$app" 2> /dev/null || break
	sleep 0.5
done
kill -0 "$app" 2> /dev/null && stop "The AppImage still runs 15 s after Quit."
grep -q 'Degraded tray released by Quit' "$LOG_DIR/app.log" || stop "The AppImage exited without the Quit release."
if pgrep -u tester luajit > /dev/null; then stop "A luajit process outlived Quit."; fi
echo "[OK] Quit from the tray menu leaves no process behind."

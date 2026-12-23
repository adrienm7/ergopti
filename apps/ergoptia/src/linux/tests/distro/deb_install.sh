#!/usr/bin/env bash
# tests/distro/deb_install.sh
#
# Installs the .deb the way its user would, inside a container of one
# distribution (run_deb_in_docker.sh): apt resolves its dependencies there, its
# installation script runs, its command starts, the certificates its HTTPS
# requests check against are there and its shared data tree opens.
# Names come from the package itself, so the check follows a rename.

set -euo pipefail

DEB="${1:?usage: deb_install.sh <package.deb>}"
TESTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
export DEBIAN_FRONTEND=noninteractive

fail() {
	echo "FAIL: $*" >&2
	exit 1
}

command -v apt-get >/dev/null 2>&1 || fail "this image has no apt-get"
command -v dpkg-deb >/dev/null 2>&1 || fail "this image has no dpkg-deb"
command -v dpkg-query >/dev/null 2>&1 || fail "this image has no dpkg-query"
apt-get update -qq
# No Recommends, as in the lot that installs it on Ubuntu: they are optional at runtime.
apt-get install -y -qq --no-install-recommends "$DEB" >/tmp/install.log 2>&1 || {
	tail -n 20 /tmp/install.log
	fail "apt refused the package"
}
NAME="$(dpkg-deb -f "$DEB" Package)"
[ "$(dpkg-query -W -f '${Status}' "$NAME")" = 'install ok installed' ] || fail "$NAME is not installed"

COMMAND="/usr/bin/$NAME"
# Containers have no login session to name the account.
USER="$(id -un)" LOGNAME="$(id -un)" "$COMMAND" --help >/dev/null || fail "$COMMAND does not start"

# The wrapper's own environment, without its last line, which starts the daemon.
case "$(tail -n 1 "$COMMAND")" in
'exec bash '*) ;;
*) fail "$COMMAND no longer ends with its launcher" ;;
esac
eval "$(sed '$d' "$COMMAND")"
[ -n "${LUA_PATH:-}" ] && [ -n "${ERGOPTI_RUNTIME_PREFIX:-}" ] || fail "$COMMAND names no private runtime"
# The wrapper names the first store it finds; without one every download fails.
[ -s "${CURL_CA_BUNDLE:-}" ] || fail "$COMMAND finds no certificate store: its dependencies miss one"
"$ERGOPTI_RUNTIME_PREFIX/bin/luajit" "$TESTS/hardware/installed_layout_check.lua" \
	"$(dirname "$ERGOPTI_RUNTIME_PREFIX")/_shared"
echo "ok: $NAME $(dpkg-query -W -f '${Version}' "$NAME")"

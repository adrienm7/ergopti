#!/usr/bin/env bash
# tests/distro/run_deb_in_docker.sh
#
# Runs tests/distro/deb_install.sh in a fresh container of every distribution
# the download page says the .deb is tested on besides Ubuntu, all at once. The
# same line serves CI and a developer's machine:
#
#   run_deb_in_docker.sh <package.deb>
#
# ERGOPTI_E2E_DOCKER_ARGS adds docker-run arguments (a proxy, a CA bundle).

set -euo pipefail

# The images of the distributions themselves; test-site-downloads.cjs reads them.
IMAGES=(debian:12 debian:13 linuxmintd/mint22-amd64)

DEB="$(realpath "${1:?usage: run_deb_in_docker.sh <package.deb>}")"
command -v docker >/dev/null 2>&1 || { echo "ENVIRONMENT: docker is required" >&2; exit 2; }
TESTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
LOGS="$(mktemp -d)"
trap 'rm -rf "$LOGS"' EXIT

runs=()
for i in "${!IMAGES[@]}"; do
	# shellcheck disable=SC2086
	docker run --rm --network host -v "$TESTS:/tests:ro" -v "$DEB:/package.deb:ro" \
		${ERGOPTI_E2E_DOCKER_ARGS:-} "${IMAGES[$i]}" \
		bash /tests/distro/deb_install.sh /package.deb >"$LOGS/$i" 2>&1 &
	runs+=("$!")
done

status=0
for i in "${!IMAGES[@]}"; do
	if wait "${runs[$i]}"; then verdict=PASS; else verdict=FAIL status=1; fi
	echo "== ${IMAGES[$i]}: $verdict"
	tail -n 25 "$LOGS/$i"
done
exit "$status"

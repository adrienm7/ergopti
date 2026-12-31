#!/usr/bin/env bash
# apps/ergoptia/src/linux/tests/distro/run_in_docker.sh
#
# Runs tests/distro/e2e_install.sh in a fresh container of the given image,
# with the repository mounted read-only. The same entry point serves CI and a
# developer's machine, so a red matrix entry reproduces locally with one line:
#
#   <this file> fedora:latest
#
# ERGOPTI_E2E_DOCKER_ARGS adds docker-run arguments (a proxy, a CA bundle).

set -euo pipefail

IMAGE="${1:?usage: run_in_docker.sh <image>}"
command -v docker >/dev/null 2>&1 || { echo "ENVIRONMENT: docker is required" >&2; exit 2; }
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
while [ ! -f "${REPO_ROOT}/manifest/paths.json" ]; do
	[ -n "${REPO_ROOT}" ] || { echo "no manifest/paths.json above ${BASH_SOURCE[0]}" >&2; exit 2; }
	REPO_ROOT="${REPO_ROOT%/*}"
done

# shellcheck source=/dev/null
. "${REPO_ROOT}/manifest/_generated/paths.env"

# shellcheck disable=SC2086
exec docker run --rm --network host \
	-v "${REPO_ROOT}:/src:ro" \
	${ERGOPTI_E2E_DOCKER_ARGS:-} \
	"${IMAGE}" sh -c 'command -v bash >/dev/null 2>&1 || apk add --no-cache bash >/dev/null
		exec bash "/src/$1/tests/distro/e2e_install.sh"' e2e-install "${P_ERGOPTIA_LINUX}"

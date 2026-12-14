#!/usr/bin/env bash
# tools/ci/fast-prerelease-plan.sh
#
# Validates the inputs of prerelease-fast.yml and resolves its plan: the exact
# commit, the tag, the version, the OS lanes. It prints name=value lines for
# the plan step's GITHUB_OUTPUT and fails, publishing nothing, on any input it
# cannot admit. The caller checked out the repository with every branch and
# tag (fetch-depth: 0), from the directory it runs in.
#
# Inputs, from the environment:
#   FAST_REF    branch, tag or full commit SHA to build; resolved once, so
#               every job builds and tags one commit even when dev moves
#   FAST_OS     windows, linux or windows+linux
#   FAST_NOTES  one line added to the release notes, at most 500 characters
#   FAST_OFFER  'true' or 'false': whether the dev-channel updaters offer it
#   GITHUB_REF  the ref the workflow was dispatched from
#
# Numbering (dev-release-series.sh, beside this script, owns the dev counter):
#   - FAST_OFFER=false gives vX.Y.Z-dev.N.fast.M, N the newest dev counter of
#     the current core (0 before its first dev tag) and M the next free
#     number after it. No update channel owns that form (channels.json: a dev
#     tag is dev.N and nothing more), so no updater offers it, the dev counter
#     does not move, and ci.yml never reads it as published: its next dev
#     prerelease still takes vX.Y.Z-dev.N+1, which semver orders after it.
#   - FAST_OFFER=true takes the next dev tag itself, vX.Y.Z-dev.N+1, which the
#     dev-channel updaters offer like any dev prerelease. It needs every OS the
#     fast path builds, so no Windows or Linux updater meets a dev release
#     without its asset.
#
# macOS has no fast path: its package consumes the source-qualified managed
# Ollama builds and the native qualification receipts the macOS E2E stage
# produces (ci-macos.yml, e2e-ollama-build), so an untested macOS package
# cannot be built without that stage. Its prereleases come from ci.yml only.
set -euo pipefail

# Sibling tools are reached from this script's folder, never by a literal path.
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

fail() {
    echo "::error::$1" >&2
    exit 1
}

# ---- Inputs ----
case "${FAST_OS:-}" in
    windows) lane_windows=true; lane_linux=false; platforms=windows ;;
    linux) lane_windows=false; lane_linux=true; platforms=linux ;;
    windows+linux) lane_windows=true; lane_linux=true; platforms=windows,linux ;;
    macos | all | *macos*) fail "os '${FAST_OS}': macOS has no fast prerelease. Its package needs the managed Ollama builds and native qualification receipts of the macOS E2E stage; publish it through ci.yml." ;;
    *) fail "os '${FAST_OS:-}' is not windows, linux or windows+linux." ;;
esac

case "${FAST_OFFER:-}" in
    true | false) ;;
    *) fail "offer_to_dev_updater '${FAST_OFFER:-}' is not true or false." ;;
esac
if [ "$FAST_OFFER" = true ] && [ "$platforms" != windows,linux ]; then
    fail "offer_to_dev_updater needs os=windows+linux: a dev updater of the other OS would meet a dev release without its asset."
fi

notes="${FAST_NOTES:-}"
if [ "${#notes}" -gt 500 ]; then
    fail "notes are ${#notes} characters long; at most 500 are admitted."
fi
if [[ "$notes" == *$'\n'* || "$notes" == *$'\r'* ]]; then
    fail "notes must be one line."
fi
if [[ "$notes" == *'<!--'* || "$notes" == *'-->'* ]]; then
    fail "notes must not contain an HTML comment marker: the in-app Versions page splits the body on them."
fi

ref="${FAST_REF:-}"
if [ -z "$ref" ]; then
    fail "ref is empty."
fi
if [[ ! "$ref" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ ]]; then
    fail "ref '$ref' is not a branch, tag or commit name."
fi
# main is the stable release: a fast prerelease never builds or runs from it.
case "$ref" in
    main | refs/heads/main | origin/main | refs/remotes/origin/main | heads/main)
        fail "ref '$ref' names main; a fast prerelease builds dev code only." ;;
esac
if [ "${GITHUB_REF:-}" = refs/heads/main ]; then
    fail "the workflow was dispatched from main; dispatch it from dev."
fi

# ---- The commit ----
if [ "$(git rev-parse --is-shallow-repository)" != false ]; then
    fail "the checkout is shallow: the plan needs every branch and tag."
fi
if [[ "$ref" =~ ^[0-9a-f]{40}$ ]]; then
    candidate="$ref"
elif git rev-parse --verify --quiet "refs/remotes/origin/${ref#refs/heads/}^{commit}" > /dev/null; then
    candidate="refs/remotes/origin/${ref#refs/heads/}"
elif git rev-parse --verify --quiet "refs/tags/${ref#refs/tags/}^{commit}" > /dev/null; then
    candidate="refs/tags/${ref#refs/tags/}"
else
    fail "ref '$ref' is neither a branch of origin, a tag nor a full commit SHA."
fi
sha=$(git rev-parse --verify --quiet "${candidate}^{commit}") ||
    fail "ref '$ref' names no commit of this repository."
# Only dev code is published: the commit must be on origin/dev.
if ! git merge-base --is-ancestor "$sha" refs/remotes/origin/dev; then
    fail "commit $sha is not on origin/dev; a fast prerelease publishes dev code only."
fi
# The build and publish jobs run the shared actions of that commit's tree.
actions=$(node -p "require(require('node:path').resolve(process.argv[1])).rel('github', 'actions')" "$here/../lib/repo-paths.cjs")
needed=("$actions/publish-release/action.yml")
if [ "$lane_windows" = true ]; then needed+=("$actions/build-windows/action.yml"); fi
if [ "$lane_linux" = true ]; then needed+=("$actions/build-linux/action.yml"); fi
for action in "${needed[@]}"; do
    if ! git cat-file -e "${sha}:${action}" 2> /dev/null; then
        fail "commit $sha predates $action; a fast prerelease builds a commit that holds the shared build and publish actions."
    fi
done

# ---- The tag ----
# shellcheck source=dev-release-series.sh
. "$here/dev-release-series.sh"
dev_release_series
dev_tag="$tag"
channel=$(node "$here/../build/release-channel.cjs" "$dev_tag")
if [ "$channel" != dev ]; then
    fail "the next dev tag $dev_tag resolves to channel '$channel', expected dev."
fi
if [ "$FAST_OFFER" = true ]; then
    tag="$dev_tag"
else
    base="${dev_tag%-dev.*}-dev.$((next_n - 1)).fast."
    last_m=0
    while IFS= read -r listed; do
        number="${listed#"$base"}"
        if [[ "$number" =~ ^[1-9][0-9]*$ ]] && [ "$number" -gt "$last_m" ]; then
            last_m="$number"
        fi
    done < <(git tag --list "${base}*")
    tag="${base}$((last_m + 1))"
fi
# Captured, never piped: a failing ls-remote must fail the plan, not read as
# "tag free".
taken=$(git ls-remote --tags origin "refs/tags/$tag")
if [ -n "$taken" ]; then
    fail "tag $tag already exists on origin; dispatch again once the tag listing is current."
fi

echo "sha=$sha"
echo "tag=$tag"
echo "version=${tag#v}"
echo "title=Ergopti ${tag}"
echo "channel=$channel"
echo "prerelease=true"
echo "platforms=$platforms"
echo "lane_windows=$lane_windows"
echo "lane_linux=$lane_linux"
echo "offer=$FAST_OFFER"
# A Linux package admits only a version an update channel owns
# (linux-package-version.cjs of the build tools), so an unoffered fast build keeps
# the source version there, as every unpublished CI package does.
if [ "$FAST_OFFER" = true ]; then
    echo "linux_version=${tag#v}"
else
    echo "linux_version="
fi
echo "Resolved: $ref -> $sha, tag $tag, os $platforms, offered to the dev updaters: $FAST_OFFER" >&2

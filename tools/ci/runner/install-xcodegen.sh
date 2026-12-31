#!/usr/bin/env bash
# tools/ci/runner/install-xcodegen.sh
#
# Puts XcodeGen, at the version and the digest the iOS keyboard names, in the PATH
# of the next steps of a workflow. For a Mac, after the packages of npm. A script and
# not an action: the action that builds the iOS packages runs it, and one action does
# not run another here (the checks of the workflows read one level).

set -euo pipefail

tool="$(node -p "require('#paths').rel('ergoptia.ios')")/tools/toolchain.json"
curl --fail --silent --show-error --location --retry 3 --output "$RUNNER_TEMP/xcodegen.zip" "$(jq -r .xcodegen.url "$tool")"
echo "$(jq -r .xcodegen.sha256 "$tool")  $RUNNER_TEMP/xcodegen.zip" | shasum -a 256 --check
unzip -q "$RUNNER_TEMP/xcodegen.zip" -d "$RUNNER_TEMP"
echo "$RUNNER_TEMP/xcodegen/bin" >> "$GITHUB_PATH"

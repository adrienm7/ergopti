# tools/ci/release/dev-release-series.sh
#
# The one numbering rule of the dev prereleases, sourced by ci.yml's
# "Compute tag and version" and by fast-prerelease-plan.sh beside it, so the
# full CI and the fast prerelease can never number one tag two ways.
#
# dev_release_series [version] reads the tags of the current repository (the
# caller fetched every tag first) and sets the shell variables below. Without a
# version it continues the series; with one, MAJOR.MINOR.PATCH, the next tag is
# a prerelease of that version, and a version the series cannot take returns 1
# with the reason in series_error.
#
#   last_stable  the newest vX.Y.Z tag, empty when none exists
#   series_core  the X.Y.Z the next dev tag is a prerelease of
#   series_error why the asked version was refused, empty otherwise
#   series_glob  the glob of every dev tag (v*-dev.*)
#   series_re    the exact form of a dev tag, vX.Y.Z-dev.N
#   last_dev     the newest dev tag by core then counter, empty when none
#   next_n       the counter of the next dev tag
#   tag          the next dev tag, vX.Y.Z-dev.N
#
# A tag that only matches the glob, such as a fast prerelease's
# vX.Y.Z-dev.N.fast.M, is outside series_re: it never moves the counter, never
# counts as the newest dev tag, and never marks a commit as published.
#
# Sourced, never executed: it defines a function and runs nothing.

# Whether version $1 (X.Y.Z) orders strictly after version $2.
dev_core_after() {
    local a_maj a_min a_pat b_maj b_min b_pat
    IFS='.' read -r a_maj a_min a_pat <<< "$1"
    IFS='.' read -r b_maj b_min b_pat <<< "$2"
    ((a_maj > b_maj || (a_maj == b_maj && (a_min > b_min || (a_min == b_min && a_pat > b_pat)))))
}

dev_release_series() {
    # dev branch: vX.Y.Z-dev.N, a prerelease of X.Y.Z, so a dev build
    # names the release it leads to and semver orders it after the last
    # stable tag. X.Y.Z is the patch after that tag, until a request
    # names a higher version: the series then stays on the highest core
    # it reached, because a lower one would be older to the updaters,
    # until a stable release reaches it. N counts the prereleases of its own core: a new
    # stable tag moves the core and restarts it at 1, and the tags of
    # the old core stay unique under their own name.
    # The v0.0.0-dev.N tags published before 2026-11-08 are one
    # counter with the first tags of the new cores: that counter
    # continues across the bridge, and v0.0.0-dev.169, the last of
    # them, is the bridge that teaches installed builds the new core
    # (the maintainer decisions of the project memory).
    local requested="${1:-}" maj min pat
    series_error=""
    last_stable=$(git tag --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname \
        | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | head -1 || true)
    IFS='.' read -r maj min pat <<< "${last_stable:-v0.0.0}"
    maj="${maj#v}"
    series_glob='v*-dev.*'
    series_re='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)-dev\.[1-9][0-9]*$'
    # Filtered like the stable series: a tag such as v1.0.10-dev.4-hotfix
    # matches the glob, and its number is not an integer.
    local series modern counted last_core last_n bridge_n
    series=$(git tag --list "$series_glob" | grep -E "$series_re" || true)
    # The newest tag of the whole series, by core then counter: the
    # counters of two cores overlap, so the highest counter alone is
    # no longer the newest tag.
    last_dev=$(printf '%s\n' "$series" | awk -F'[v.]|-dev[.]' \
        'NF > 1 { print $2, $3, $4, $5, $0 }' \
        | sort -n -k1,1 -k2,2 -k3,3 -k4,4 | tail -n 1 | cut -d' ' -f5- || true)
    series_core="${maj}.${min}.$((pat + 1))"
    last_core="${last_dev#v}"
    last_core="${last_core%-dev.*}"
    if [ -n "$last_core" ] && dev_core_after "$last_core" "$series_core"; then
        series_core="$last_core"
    fi
    if [ -n "$requested" ]; then
        if [[ ! "$requested" =~ ^(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})$ ]]; then
            series_error="is neither 'yes' nor MAJOR.MINOR.PATCH (digits only, no v prefix, no leading zeros)"
            return 1
        fi
        if ! dev_core_after "$requested" "${maj}.${min}.${pat}"; then
            series_error="is not greater than the last stable tag ${last_stable:-v0.0.0}"
            return 1
        fi
        if [ -n "$last_core" ] && dev_core_after "$last_core" "$requested"; then
            series_error="is lower than the newest dev prerelease $last_dev, which the updaters would keep offering"
            return 1
        fi
        series_core="$requested"
    fi
    # Before the first tag of a modern core exists, the legacy
    # v0.0.0 tags are the counter to continue; afterwards only the
    # tags of the chosen core are.
    modern=$(printf '%s\n' "$series" | grep -vE '^v0\.0\.0-dev\.' || true)
    if [ -n "$modern" ]; then
        counted=$(printf '%s\n' "$series" | awk -v prefix="v${series_core}-dev." 'index($0, prefix) == 1')
    else
        counted="$series"
    fi
    if [ -z "$counted" ]; then
        last_n=0
    else
        last_n=$(printf '%s\n' "$counted" | awk -F'-dev[.]' '{ print $2 }' | sort -n | tail -n 1)
    fi
    next_n=$((last_n + 1))
    # Installed builds before the bridge match only v0.0.0-dev.N, so
    # counters up to it keep that core: a bridge run that fails is
    # published by the next request under the same legacy name, never
    # skipped by a release those builds cannot see. Once a modern
    # core has a tag, a restarted counter never reads as legacy.
    bridge_n=169
    if [ "$next_n" -le "$bridge_n" ] && [ -z "$modern" ]; then
        series_core="0.0.0"
    fi
    tag="v${series_core}-dev.${next_n}"
}

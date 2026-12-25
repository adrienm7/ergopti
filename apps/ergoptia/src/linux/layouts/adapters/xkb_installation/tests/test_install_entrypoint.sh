#!/usr/bin/env bash

# ==============================================================================
# Exercises the real shell entry point (install.sh) in isolated filesystems.
#
# Every scenario runs the actual script against temporary XKB roots through the
# ERGOPTI_XKB_* overrides, with stand-ins for the tools the script drives
# (sudo, fzf, gsettings, xkbcli, xkbcomp). The stand-ins are stateful where the
# script reads back what it wrote, because a fake that always answers the same
# thing hides exactly the silent failure of issue #84. The real compilers are
# covered by test_xkb_toolchain.py and by the distribution matrix.
# ==============================================================================

# -E propagates the ERR trap into the scenario functions: most assertions here
# are bare `grep -q` over a log file, so without the trap errexit aborts the
# whole suite with an exit code and not a single line of output — a CI failure
# nobody can read.
set -Eeuo pipefail

# The scenarios compare installed files byte for byte.
command -v cmp >/dev/null 2>&1 || { echo "cmp (diffutils) is required" >&2; exit 1; }

TEST_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
INSTALLER_DIR=$(dirname "$TEST_DIR")
# The checkout root holds the generated paths manifest, which names the
# layout's version folders and this installer's folder.
PATHS_ENV_REL=$(sed -n 's/^PATHS_ENV_REL="\(.*\)"$/\1/p' "$INSTALLER_DIR/install.sh")
[ -n "$PATHS_ENV_REL" ] || { echo "install.sh names no PATHS_ENV_REL" >&2; exit 1; }
# The repository install.sh clones, which the test redirects to a local one.
REPO_URL=$(sed -n 's/^REPO_URL="\(.*\)"$/\1/p' "$INSTALLER_DIR/install.sh")
[ -n "$REPO_URL" ] || { echo "install.sh names no REPO_URL" >&2; exit 1; }
REPO_ROOT="$INSTALLER_DIR"
while [ "$REPO_ROOT" != "/" ] && [ ! -f "$REPO_ROOT/$PATHS_ENV_REL" ]; do
    REPO_ROOT=$(dirname "$REPO_ROOT")
done
# shellcheck source=/dev/null
. "$REPO_ROOT/$PATHS_ENV_REL"
LINUX_DIR="$REPO_ROOT/${P_ERGOPTI_LINUX:?}"
TMP_ROOT=$(mktemp -d -t ergopti-install-entrypoint.XXXXXX)

# Lays out a packaged copy at $1: the installer folder beside the version
# folders, as install/xkb_helpers.sh ships it below xkb_system/.
stage_sibling_tree() {
    mkdir -p "$1"
    cp -R "$LINUX_DIR"/v* "$1/"
    cp -R "$INSTALLER_DIR" "$1/xkb_installation"
}

# Seeds a repository at $1 with the paths manifest and the installer at the
# folder it names, the two files a downloaded install.sh fetches first.
stage_source_repo() {
    mkdir -p "$1/$(dirname "$PATHS_ENV_REL")" "$1/$(dirname "$P_ERGOPTI_LINUX_XKB_INSTALLATION")"
    cp "$REPO_ROOT/$PATHS_ENV_REL" "$1/$PATHS_ENV_REL"
    cp -R "$INSTALLER_DIR" "$1/$P_ERGOPTI_LINUX_XKB_INSTALLATION"
}

cleanup() {
    rm -rf -- "$TMP_ROOT"
}
trap cleanup EXIT
trap 'printf "install entrypoint tests: FAILED at %s:%s -> %s\n" \
    "${BASH_SOURCE[0]##*/}" "$LINENO" "$BASH_COMMAND" >&2' ERR

FAKE_BIN="$TMP_ROOT/bin"
ISOLATED_EXTERNAL_BIN="$TMP_ROOT/external-bin"
mkdir -p "$FAKE_BIN" "$ISOLATED_EXTERNAL_BIN" "$TMP_ROOT/home"
export ISOLATED_EXTERNAL_BIN
cat > "$FAKE_BIN/fzf" <<'EOF'
#!/bin/sh
printf 'called\n' >> "$FZF_MARKER"
exit 97
EOF
# SUDO_PLANT_LOCKED_DIR reproduces what a real privileged run leaves behind:
# root-owned files inside the user's temporary checkout that the user cannot
# delete afterwards (bytecode caches, in the field).
cat > "$FAKE_BIN/sudo" <<'EOF'
#!/bin/sh
command_path=$(command -v "$1") || exit 127
shift
if [ "${SUDO_PLANT_LOCKED_DIR:-}" = 1 ]; then
    for directory in "${TMPDIR:-/tmp}"/ergopti-install.*; do
        [ -d "$directory" ] || continue
        mkdir -p "$directory/locked"
        : > "$directory/locked/keep"
        chmod 555 "$directory/locked"
    done
fi
ERGOPTI_TEST_ELEVATED=1 PATH="$ISOLATED_EXTERNAL_BIN" exec "$command_path" "$@"
EOF
# Stateful on purpose: the installer reads the value back after writing it, so
# a fake that always returns the empty list would hide a write that never
# sticks — the exact silent failure of issue #84.
cat > "$FAKE_BIN/gsettings" <<'EOF'
#!/bin/sh
if [ "${ERGOPTI_TEST_ELEVATED:-}" = 1 ]; then
    printf 'elevated\n' >> "$GSETTINGS_ELEVATED_MARKER"
    printf 'desktop activation ran with elevated privileges\n' >&2
    exit 98
fi
printf '%s\n' "$*" >> "$GSETTINGS_LOG"
case "$1" in
    get)
        if [ -s "$GSETTINGS_STATE" ]; then
            cat "$GSETTINGS_STATE"
        else
            printf '@a(ss) []\n'
        fi
        ;;
    set)
        shift 3
        printf '%s\n' "$1" > "$GSETTINGS_STATE"
        ;;
esac
EOF
# Stand-ins for the compilers: they dump the keymap named by FAKE_KEYMAP, so a
# scenario can hand the entry point a working layout or the dead one of
# issue #84 and observe how the script reacts. They use shell builtins only:
# under the fake sudo the PATH holds nothing but this directory.
cat > "$FAKE_BIN/xkbcli" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "${XKBCLI_LOG:-/dev/null}"
case "$1" in
    --version) printf '1.13.1\n' ;;
    compile-keymap) while IFS= read -r line; do printf '%s\n' "$line"; done < "$FAKE_KEYMAP" ;;
    list) printf -- "- layout: 'ergopti'\n" ;;
    *) exit 1 ;;
esac
EOF
cat > "$FAKE_BIN/xkbcomp" <<'EOF'
#!/bin/sh
case "$1" in
    -version) printf 'xkbcomp 1.4.7\n' >&2 ;;
    *) while IFS= read -r line; do printf '%s\n' "$line"; done < "$FAKE_KEYMAP" ;;
esac
EOF
chmod +x "$FAKE_BIN/fzf" "$FAKE_BIN/sudo" "$FAKE_BIN/gsettings" "$FAKE_BIN/xkbcli" "$FAKE_BIN/xkbcomp"
# Reachable from the privileged PATH too, so an activation attempted as root is
# observed and fails the test instead of quietly finding no gsettings at all.
cp "$FAKE_BIN/gsettings" "$ISOLATED_EXTERNAL_BIN/gsettings"
cp "$FAKE_BIN/xkbcli" "$FAKE_BIN/xkbcomp" "$ISOLATED_EXTERNAL_BIN/"

GOOD_KEYMAP="$TMP_ROOT/good.xkb"
DEAD_KEYMAP="$TMP_ROOT/dead.xkb"
cat > "$GOOD_KEYMAP" <<'EOF'
xkb_keymap {
xkb_types "complete" {
	type "ERGOPTI_SEVEN_LEVEL" {
		modifiers= Shift+Lock+Control+Mod4+Alt+LevelThree;
		map[Shift]= 3;
		map[Control]= 5;
		preserve[Control]= Control;
	};
};
xkb_symbols "pc+ergopti+inet(evdev)" {
	key <AD01>               {
		type= "ERGOPTI_SEVEN_LEVEL",
		symbols[1]= [ egrave, Egrave, Egrave, egrave, z, grave, doublelowquotemark ]
	};
};
};
EOF
cat > "$DEAD_KEYMAP" <<'EOF'
xkb_keymap {
xkb_types "complete" { };
xkb_symbols "pc+ergopti+inet(evdev)" {
	key <AD01>               {
		type= "ONE_LEVEL",
		symbols[1]= [ egrave ]
	};
};
};
EOF
export FAKE_KEYMAP="$GOOD_KEYMAP"

run_debian_detector() {
    local detector_bin="$TMP_ROOT/detector-bin"
    mkdir -p "$detector_bin"
    # The detector stops at the first probe that answers, so any probe binary
    # the host happens to ship decides the method instead of the scenario: a
    # runner with libxkbcommon-tools answers `xkbcli --version` with its own
    # 1.6, and the whole Debian scenario silently becomes a legacy one. Stub
    # the entire probe surface, read from the detector itself so that a probe
    # added there later cannot re-open the leak without a stub.
    local probes probe
    probes=$(LC_ALL=C grep -oE 'probe_version [a-z0-9-]+' \
        "$INSTALLER_DIR/detect_installation_method.sh" | sed 's/^probe_version //' | sort -u)
    # A renamed helper would produce an empty list and silently restore the
    # leak this stubbing exists to close.
    if ! grep -qx 'xkbcli' <<< "$probes"; then
        printf 'no probe list read from the detector: %s\n' "$probes" >&2
        return 1
    fi
    while read -r probe; do
        printf '#!/bin/sh\nexit 1\n' > "$detector_bin/$probe"
    done <<< "$probes"
    # Debian and Ubuntu name the data package xkb-data: the detector asks for
    # that name, so the stand-in must answer that name and not the upstream
    # one. Answering the wrong name left the version to be deduced from
    # /usr/share/xkeyboard-config-2, that is, from the host again.
    cat > "$detector_bin/dpkg-query" <<'EOF'
#!/bin/sh
case "$*" in
    *libxkbcommon0) printf '1.13.1-1\n' ;;
    *xkb-data) printf '2.45.0-1\n' ;;
    *) exit 1 ;;
esac
EOF
    chmod +x "$detector_bin"/*
    local output
    output=$(XDG_SESSION_TYPE=wayland PATH="$detector_bin:/usr/bin:/bin" \
        bash "$INSTALLER_DIR/detect_installation_method.sh")
    grep -qx 'METHOD=clean' <<< "$output"
    # Same versions under Xorg: the X server compiles with xkbcomp from the
    # legacy tree and never sees extension directories.
    output=$(XDG_SESSION_TYPE=x11 PATH="$detector_bin:/usr/bin:/bin" \
        bash "$INSTALLER_DIR/detect_installation_method.sh" || true)
    grep -qx 'METHOD=legacy' <<< "$output"
    grep -q 'X11' <<< "$output"
    # No session information at all (SSH, console) must not pick a method
    # that only Wayland can see.
    output=$(env -u XDG_SESSION_TYPE -u WAYLAND_DISPLAY -u DISPLAY PATH="$detector_bin:/usr/bin:/bin" \
        bash "$INSTALLER_DIR/detect_installation_method.sh" || true)
    grep -qx 'METHOD=legacy' <<< "$output"
}

write_legacy_fixture() {
    local system="$1"
    mkdir -p "$system/symbols" "$system/types" "$system/rules"
    cat > "$system/symbols/fr" <<'EOF'
partial default alphanumeric_keys
xkb_symbols "basic" {
    include "latin"
    name[Group1]="French";
};
EOF
    cat > "$system/types/extra" <<'EOF'
default partial xkb_types "default" {
    virtual_modifiers LevelThree;

    type "FOUR_LEVEL_X" {
        modifiers = Shift + LevelThree;
        map[Shift] = Level2;
    };
};
EOF
    cat > "$system/rules/evdev.lst" <<'EOF'
! model
  pc105           Generic 105-key PC

! layout
  fr              French

! variant
  oss             fr: French (alt.)

! option
EOF
    cat > "$system/rules/evdev.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<xkbConfigRegistry version="1.1">
  <layoutList>
    <layout>
      <configItem><name>fr</name><description>French</description></configItem>
      <variantList>
        <variant><configItem><name>oss</name><description>French (alt.)</description></configItem></variant>
      </variantList>
    </layout>
  </layoutList>
</xkbConfigRegistry>
EOF
}

# sandbox_env <sandbox> <extra env assignments...>: the environment every
# scenario hands to the entry point.
sandbox_env() {
    local sandbox="$1"
    shift
    env \
        HOME="$TMP_ROOT/home" \
        FZF_MARKER="$sandbox/fzf-called" \
        GSETTINGS_LOG="$sandbox/gsettings.log" \
        GSETTINGS_STATE="$sandbox/gsettings.state" \
        GSETTINGS_ELEVATED_MARKER="$sandbox/gsettings-elevated" \
        XKBCLI_LOG="$sandbox/xkbcli.log" \
        ERGOPTI_INSTALL_LOG="$sandbox/install.log" \
        PATH="$FAKE_BIN:$PATH" \
        ERGOPTI_XKB_EXTENSIONS_ROOT="$sandbox/extensions" \
        ERGOPTI_XKB_SYSTEM_ROOT="$sandbox/system" \
        ERGOPTI_XKB_CACHE_DIR="$sandbox/cache" \
        ERGOPTI_XKB_USER_HOME="$sandbox/home" \
        "$@"
}

# The interpreter the harness was given, as an absolute path. e2e_distro.sh
# exports PYTHON for hosts whose `python3` is below the installer's floor
# (openSUSE Leap 15.6 ships 3.6 under that name), so no scenario may take
# `python3` from PATH itself: the installer would refuse it.
harness_python() {
    local python
    if ! python=$(command -v "${PYTHON:-python3}"); then
        printf 'no interpreter %s on PATH\n' "${PYTHON:-python3}" >&2
        return 1
    fi
    if ! "$python" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)'; then
        printf 'the harness interpreter %s is below the installer floor\n' "$python" >&2
        return 1
    fi
    printf '%s\n' "$python"
}

run_non_interactive_legacy_install() {
    local sandbox="$TMP_ROOT/legacy-install"
    local local_linux="$sandbox/local tree/linux"
    local output="$sandbox/output.log"
    mkdir -p "$sandbox/extensions" "$sandbox/home"
    write_legacy_fixture "$sandbox/system"
    cp "$sandbox/system/types/extra" "$sandbox/pristine-extra"
    printf "[('xkb', 'us')]\n" > "$sandbox/gsettings.state"
    mkdir -p "$(dirname "$local_linux")"
    stage_sibling_tree "$local_linux"
    if ! sandbox_env "$sandbox" \
        XDG_CURRENT_DESKTOP="GNOME" \
        XDG_SESSION_TYPE="x11" \
        bash "$local_linux/xkb_installation/install.sh" \
            --installation-method legacy \
            --version v2_2_1 \
            --variant ergopti \
            --yes > "$output" 2>&1; then
        cat "$output" >&2
        return 1
    fi
    test ! -e "$sandbox/fzf-called"
    # The type block sits inside the xkb_types section: it precedes the final
    # closing brace and the section count is unchanged.
    local extra="$sandbox/system/types/extra"
    grep -q 'type "ERGOPTI_SEVEN_LEVEL"' "$extra"
    test "$(grep -c 'xkb_types' "$extra")" -eq 1
    test "$(grep -n 'type "ERGOPTI_SEVEN_LEVEL"' "$extra" | cut -d: -f1)" -lt "$(grep -n '^};' "$extra" | tail -1 | cut -d: -f1)"
    cmp -s "$sandbox/pristine-extra" "$extra.1"
    grep -q 'xkb_symbols "Ergopti_v2_2_1"' "$sandbox/system/symbols/fr"
    grep -q '<name>Ergopti_v2_2_1</name>' "$sandbox/system/rules/evdev.xml"
    # Desktop activation uses the fr+variant spelling, first in the list, and
    # never runs with elevated privileges.
    grep -qx "\[('xkb', 'fr+Ergopti_v2_2_1'), ('xkb', 'us')\]" "$sandbox/gsettings.state"
    test ! -e "$sandbox/gsettings-elevated"
    grep -q 'valeur confirmée' "$output"
    # Both compilers were asked to prove the patched tree, with the variant.
    grep -q 'Keymap vérifiée par libxkbcommon' "$output"
    grep -q 'Keymap vérifiée par xkbcomp' "$output"
    grep -q -- '--variant Ergopti_v2_2_1' "$sandbox/xkbcli.log"
    grep -q 'Installation terminée' "$output"
    grep -q 'Disposition  : fr+Ergopti_v2_2_1' "$output"
    # The complete run is also in the log file named at the start.
    grep -q "Journal de cette exécution : $sandbox/install.log" "$output"
    grep -q 'Installation terminée' "$sandbox/install.log"

    if ! sandbox_env "$sandbox" \
        bash "$local_linux/xkb_installation/install.sh" \
            --installation-method legacy --uninstall --yes > "$sandbox/uninstall.log" 2>&1; then
        cat "$sandbox/uninstall.log" >&2
        return 1
    fi
    cmp -s "$sandbox/pristine-extra" "$extra"
    ! grep -q 'Ergopti_v2_2_1' "$sandbox/system/symbols/fr"
    grep -qx "\[('xkb', 'us')\]" "$sandbox/gsettings.state"
    test ! -e "$sandbox/gsettings-elevated"
}

run_non_interactive_install() {
    local sandbox="$TMP_ROOT/non-interactive"
    local local_linux="$sandbox/local tree/linux"
    local output="$sandbox/output.log"
    mkdir -p "$sandbox/system/symbols" "$sandbox/system/rules" "$sandbox/extensions"
    # Seed an existing layout so the ordering rule is observable: starting from
    # an empty list, appending and prepending produce the same value.
    printf "[('xkb', 'us')]\n" > "$sandbox/gsettings.state"
    mkdir -p "$(dirname "$local_linux")"
    stage_sibling_tree "$local_linux"
    : > "$sandbox/system/rules/evdev"
    if ! sandbox_env "$sandbox" \
        XDG_CURRENT_DESKTOP="GNOME" \
        XDG_SESSION_TYPE="wayland" \
        bash "$local_linux/xkb_installation/install.sh" \
            --installation-method clean \
            --version v2_2_1 \
            --variant ergopti \
            --yes > "$output" 2>&1; then
        cat "$output" >&2
        return 1
    fi
    test ! -e "$sandbox/fzf-called"
    test -f "$sandbox/extensions/ergopti/symbols/ergopti"
    grep -q '^get org.gnome.desktop.input-sources sources$' "$sandbox/gsettings.log"
    grep -q '^set org.gnome.desktop.input-sources sources' "$sandbox/gsettings.log"
    # The layout must end up first: GNOME types with the first source listed.
    grep -qx "\[('xkb', 'ergopti'), ('xkb', 'us')\]" "$sandbox/gsettings.state"
    # The privileged half must never touch the session: dconf and D-Bus belong
    # to the user, so a root write silently changes nothing (issue #84).
    test ! -e "$sandbox/gsettings-elevated"
    # The value is read back after the write, so a no-op write cannot pass.
    test "$(grep -c '^get org.gnome.desktop.input-sources sources$' "$sandbox/gsettings.log")" -ge 2
    grep -q 'valeur confirmée' "$output"
    # The staged package and the installed one were both compiled, alone and
    # next to another layout, before the script claimed success.
    grep -q -- '--layout ergopti,us' "$sandbox/xkbcli.log"
    grep -q -- '--layout us,ergopti' "$sandbox/xkbcli.log"
    grep -q 'Keymap vérifiée par libxkbcommon' "$output"
    grep -q 'Disposition activée' "$output"
    grep -q 'Installation terminée' "$output"
}

# The app runs the installer through pkexec, which strips the session from
# the environment: the files are installed with --skip-activation (as root),
# the layout activated with --activate-only (as the user), both --offline so
# nothing is downloaded or installed as root
# (linux/layouts/engine/registry/system_install.lua).
run_offline_split_install() {
    local sandbox="$TMP_ROOT/offline-split"
    local local_linux="$sandbox/local tree/linux"
    local python
    python=$(harness_python)
    mkdir -p "$sandbox/system/symbols" "$sandbox/system/rules" "$sandbox/extensions"
    printf "[('xkb', 'us')]\n" > "$sandbox/gsettings.state"
    mkdir -p "$(dirname "$local_linux")"
    stage_sibling_tree "$local_linux"
    : > "$sandbox/system/rules/evdev"
    local phase
    for phase in --skip-activation --activate-only; do
        if ! sandbox_env "$sandbox" \
            env -u ERGOPTI_INSTALL_LOG PKEXEC_UID=65534 \
            XDG_CURRENT_DESKTOP="GNOME" \
            XDG_SESSION_TYPE="wayland" \
            bash "$local_linux/xkb_installation/install.sh" \
                --installation-method clean --version v2_2_1 --variant ergopti \
                --yes --offline --python "$python" "$phase" > "$sandbox/output$phase.log" 2>&1; then
            cat "$sandbox/output$phase.log" >&2
            return 1
        fi
        # No log at a fixed name in the shared /tmp for a pkexec run.
        ! grep -q 'Journal de cette exécution' "$sandbox/output$phase.log"
        if [ "$phase" = --skip-activation ]; then
            test -f "$sandbox/extensions/ergopti/symbols/ergopti"
            # The session was not touched: the user activates in the next phase.
            test ! -e "$sandbox/gsettings.log"
            grep -q 'activation non demandée' "$sandbox/output$phase.log"
        fi
    done
    test ! -e "$sandbox/fzf-called"
    test ! -e "$sandbox/gsettings-elevated"
    grep -qx "\[('xkb', 'ergopti'), ('xkb', 'us')\]" "$sandbox/gsettings.state"
    grep -q 'Installation terminée' "$sandbox/output--activate-only.log"
    ! grep -q "Exécution de l'installeur" "$sandbox/output--activate-only.log"

    # Without local layout files an offline run refuses, never downloads.
    local bare="$sandbox/bare/linux"
    mkdir -p "$bare"
    cp -R "$INSTALLER_DIR" "$bare/xkb_installation"
    if sandbox_env "$sandbox" bash "$bare/xkb_installation/install.sh" \
            --version v2_2_1 --variant ergopti --yes --offline > "$sandbox/bare.log" 2>&1; then
        printf 'an offline run without local files unexpectedly succeeded\n' >&2
        return 1
    fi
    grep -q -- '--offline : aucun fichier de disposition local' "$sandbox/bare.log"
    # The phases exclude each other, and the interpreter is an absolute path.
    if sandbox_env "$sandbox" bash "$local_linux/xkb_installation/install.sh" \
            --skip-activation --activate-only > "$sandbox/both.log" 2>&1; then
        return 1
    fi
    grep -q -- '--skip-activation est incompatible avec --activate-only' "$sandbox/both.log"
    if sandbox_env "$sandbox" bash "$local_linux/xkb_installation/install.sh" \
            --python python3 > "$sandbox/relative.log" 2>&1; then
        return 1
    fi
    grep -q -- "--python requiert le chemin absolu" "$sandbox/relative.log"
}

# find lists a directory in on-disk order, which differs between file systems:
# Debian 13 listed Ergopti_v2_2_1_plus.xkb first and the standard variant
# installed Ergopti+. A stand-in lists the version folder in reverse order, so
# every variant and form must still pick its own file.
run_variant_file_ignores_listing_order() {
    local reverse_bin="$TMP_ROOT/reverse-find-bin"
    local real_find
    real_find=$(command -v find)
    mkdir -p "$reverse_bin"
    cat > "$reverse_bin/find" <<EOF
#!/bin/sh
"$real_find" "\$@" | LC_ALL=C sort -r
EOF
    chmod +x "$reverse_bin/find"
    local case_spec variant form expected sandbox local_linux output
    for case_spec in \
        "ergopti iso Ergopti_v2_2_1.xkb" \
        "ergopti ansi Ergopti_v2_2_1_ansi.xkb" \
        "ergopti_plus iso Ergopti_v2_2_1_plus.xkb" \
        "ergopti_plus ansi Ergopti_v2_2_1_plus_ansi.xkb"; do
        read -r variant form expected <<< "$case_spec"
        sandbox="$TMP_ROOT/listing-order-$variant-$form"
        local_linux="$sandbox/local tree/linux"
        output="$sandbox/output.log"
        mkdir -p "$sandbox/system/symbols" "$sandbox/system/rules" "$sandbox/extensions" \
            "$(dirname "$local_linux")"
        stage_sibling_tree "$local_linux"
        : > "$sandbox/system/rules/evdev"
        local form_flag=()
        [ "$form" = ansi ] && form_flag=(--ansi)
        if ! sandbox_env "$sandbox" \
            PATH="$reverse_bin:$FAKE_BIN:$PATH" \
            XDG_CURRENT_DESKTOP="GNOME" \
            XDG_SESSION_TYPE="wayland" \
            bash "$local_linux/xkb_installation/install.sh" \
                --installation-method clean \
                --version v2_2_1 \
                --variant "$variant" \
                "${form_flag[@]}" \
                --yes > "$output" 2>&1; then
            cat "$output" >&2
            return 1
        fi
        grep -qF "Fichier : $expected" "$output"
    done
}

run_cleanup_failure_is_not_fatal() {
    # A successful installation used to end with exit code 1 when the
    # temporary checkout could not be removed: the privileged run had left
    # root-owned bytecode in it, `rm -rf` failed inside the EXIT trap and
    # `set -e` turned that into the script's status, after the success banner.
    local sandbox="$TMP_ROOT/cleanup-failure"
    local local_linux="$sandbox/local tree/linux"
    local output="$sandbox/output.log"
    mkdir -p "$sandbox/system/symbols" "$sandbox/system/rules" "$sandbox/extensions" "$sandbox/home" "$sandbox/tmp"
    mkdir -p "$(dirname "$local_linux")"
    stage_sibling_tree "$local_linux"
    # The checkout being copied may carry caches from earlier local runs.
    rm -rf "$local_linux/xkb_installation/__pycache__"
    local status=0
    sandbox_env "$sandbox" \
        TMPDIR="$sandbox/tmp" \
        SUDO_PLANT_LOCKED_DIR=1 \
        XDG_CURRENT_DESKTOP="GNOME" \
        XDG_SESSION_TYPE="wayland" \
        bash "$local_linux/xkb_installation/install.sh" \
            --installation-method clean \
            --version v2_2_1 \
            --variant ergopti \
            --yes > "$output" 2>&1 || status=$?
    chmod -R u+w "$sandbox/tmp"
    if [ "$status" -ne 0 ]; then
        printf 'a failed temporary cleanup changed the exit code to %s\n' "$status" >&2
        cat "$output" >&2
        return 1
    fi
    grep -q 'Installation terminée' "$output"
    ! grep -q "L'installeur s'est arrêté" "$output"
    # The privileged interpreter must not write bytecode into the user's
    # checkout in the first place.
    test ! -e "$local_linux/xkb_installation/__pycache__"
}

run_dead_layout_is_refused() {
    # The exact keymap of issue #84 (probe key on ONE_LEVEL) must stop the
    # script before anything is committed, with a non-zero code and the hint.
    local sandbox="$TMP_ROOT/dead-layout"
    local local_linux="$sandbox/local tree/linux"
    local output="$sandbox/output.log"
    mkdir -p "$sandbox/system/symbols" "$sandbox/system/rules" "$sandbox/extensions" "$sandbox/home"
    mkdir -p "$(dirname "$local_linux")"
    stage_sibling_tree "$local_linux"
    local status=0
    sandbox_env "$sandbox" \
        FAKE_KEYMAP="$DEAD_KEYMAP" \
        XDG_CURRENT_DESKTOP="GNOME" \
        XDG_SESSION_TYPE="wayland" \
        bash "$local_linux/xkb_installation/install.sh" \
            --installation-method clean \
            --version v2_2_1 \
            --variant ergopti \
            --yes > "$output" 2>&1 || status=$?
    if [ "$status" -ne 4 ]; then
        printf 'a dead layout returned %s instead of 4\n' "$status" >&2
        cat "$output" >&2
        return 1
    fi
    test ! -e "$sandbox/extensions/ergopti"
    grep -q 'ONE_LEVEL' "$output"
    grep -q 'Commande :' "$output"
    grep -q -- '--diagnose' "$output"
    ! grep -q 'Installation terminée' "$output"
    ! grep -q '^set ' "$sandbox/gsettings.log" 2>/dev/null
}

run_diagnose_mode() {
    local sandbox="$TMP_ROOT/diagnose"
    local local_linux="$sandbox/local tree/linux"
    local output="$sandbox/output.log"
    mkdir -p "$sandbox/system/rules" "$sandbox/extensions/ergopti/symbols" "$sandbox/home"
    printf 'installed\n' > "$sandbox/extensions/ergopti/symbols/ergopti"
    mkdir -p "$(dirname "$local_linux")"
    stage_sibling_tree "$local_linux"
    # No terminal on stdout and no --yes: the diagnostic must still run, it is
    # what a user pipes into a file for a bug report.
    if ! sandbox_env "$sandbox" \
        XDG_CURRENT_DESKTOP="Hyprland" \
        XDG_SESSION_TYPE="wayland" \
        bash "$local_linux/xkb_installation/install.sh" --diagnose > "$output" 2>&1; then
        cat "$output" >&2
        return 1
    fi
    grep -q '=== Système ===' "$output"
    grep -q 'Bureau reconnu' "$output"
    grep -q 'compositor' "$output"
    grep -q 'Fin du diagnostic' "$output"
    grep -q 'Rapport également enregistré' "$output"
    grep -q 'Fin du diagnostic' "$sandbox/install.log"
    test ! -e "$sandbox/gsettings-elevated"
    ! grep -q 'Installation terminée' "$output"
}

# A checkout keeps the installer and the version folders apart; the script
# finds the version folders through the checkout's paths manifest.
run_checkout_layout_diagnose() {
    local sandbox="$TMP_ROOT/checkout"
    local output="$sandbox/output.log"
    mkdir -p "$sandbox/system/rules" "$sandbox/extensions/ergopti/symbols" "$sandbox/home"
    printf 'installed\n' > "$sandbox/extensions/ergopti/symbols/ergopti"
    if ! sandbox_env "$sandbox" \
        XDG_CURRENT_DESKTOP="Hyprland" \
        XDG_SESSION_TYPE="wayland" \
        bash "$INSTALLER_DIR/install.sh" --diagnose > "$output" 2>&1; then
        cat "$output" >&2
        return 1
    fi
    grep -q 'Mode local détecté' "$output"
    grep -qF "$LINUX_DIR" "$output"
    grep -q 'Fin du diagnostic' "$output"
}

run_python_floor_guard() {
    local sandbox="$TMP_ROOT/python-floor"
    local old_bin="$sandbox/old-python"
    local output="$sandbox/output.log"
    mkdir -p "$old_bin" "$sandbox/system/rules" "$sandbox/extensions" "$sandbox/home"
    cat > "$old_bin/python3" <<'EOF'
#!/bin/sh
case "$*" in
    *sys.exit*) exit 1 ;;
    *) printf '3.6.9\n' ;;
esac
EOF
    chmod +x "$old_bin/python3"
    local status=0
    sandbox_env "$sandbox" PATH="$old_bin:$FAKE_BIN:$PATH" PYTHON=python3 \
        bash "$INSTALLER_DIR/install.sh" --diagnose > "$output" 2>&1 || status=$?
    if [ "$status" -eq 0 ]; then
        printf 'an interpreter below the floor was accepted\n' >&2
        cat "$output" >&2
        return 1
    fi
    grep -q 'Python 3.6.9' "$output"
    grep -q 'requiert Python >= 3.8' "$output"
    grep -q 'PYTHON=python3.11' "$output"
    # The override names another interpreter and the same run then succeeds.
    local above_floor
    above_floor=$(harness_python)
    if ! sandbox_env "$sandbox" PATH="$old_bin:$FAKE_BIN:$PATH" PYTHON="$above_floor" \
        bash "$INSTALLER_DIR/install.sh" --diagnose > "$sandbox/override.log" 2>&1; then
        cat "$sandbox/override.log" >&2
        return 1
    fi
    grep -q 'Fin du diagnostic' "$sandbox/override.log"
}

run_unsupported_host_guard() {
    local sandbox="$TMP_ROOT/nixos"
    local output="$sandbox/output.log"
    mkdir -p "$sandbox/system/rules" "$sandbox/extensions" "$sandbox/home"
    printf 'ID=nixos\nPRETTY_NAME="NixOS 25.11"\n' > "$sandbox/os-release"
    local status=0
    sandbox_env "$sandbox" ERGOPTI_OS_RELEASE_FILE="$sandbox/os-release" \
        bash "$INSTALLER_DIR/install.sh" --yes --version v2_2_1 --variant ergopti \
        --installation-method clean > "$output" 2>&1 || status=$?
    if [ "$status" -eq 0 ]; then
        printf 'NixOS was not refused\n' >&2
        cat "$output" >&2
        return 1
    fi
    grep -q 'NixOS' "$output"
    grep -q 'extraLayouts' "$output"
    test ! -e "$sandbox/extensions/ergopti"
}

run_help() {
    local output="$TMP_ROOT/help.log"
    bash "$INSTALLER_DIR/install.sh" --help > "$output" 2>&1
    grep -q -- '--diagnose' "$output"
    grep -q 'PYTHON=' "$output"
}

run_uninstall_without_artifacts_fails() {
    local sandbox="$TMP_ROOT/no-install"
    local output="$sandbox/output.log"
    mkdir -p "$sandbox/extensions" "$sandbox/system/rules"
    printf 'stock rules\n' > "$sandbox/system/rules/evdev.lst"
    printf 'foreign backup\n' > "$sandbox/system/rules/evdev.lst.1"
    if env \
        ERGOPTI_XKB_EXTENSIONS_ROOT="$sandbox/extensions" \
        ERGOPTI_XKB_SYSTEM_ROOT="$sandbox/system" \
        ERGOPTI_XKB_USER_HOME="$sandbox/home" \
        ERGOPTI_INSTALL_LOG="$sandbox/install.log" \
        bash "$INSTALLER_DIR/install.sh" --uninstall --yes > "$output" 2>&1; then
        printf 'uninstall without owned artifacts unexpectedly succeeded\n' >&2
        return 1
    fi
    grep -q -- '--uninstall requiert --installation-method clean|legacy' "$output"
    grep -q 'Artefacts Clean  : aucun' "$output"
    ! grep -q 'command not found' "$output"
}

# `git fetch` must reach the fixture repository and nothing else.
# GIT_CONFIG_COUNT looks like the way to inject the rewrite, but git only
# honours it from 2.31: on Ubuntu 20.04's 2.25 it is ignored, the rewrite
# never applies and the scenario quietly fetches the real repository over the
# network -- which is how a sparse checkout of a path that lives on another
# branch came to fail here. A ~/.gitconfig is read by every supported git, and
# GIT_ALLOW_PROTOCOL turns a rewrite that did not apply into an immediate
# error instead of a silent round trip to github.com.
make_local_origin_home() {
    local home="$1" source_repo="$2"
    mkdir -p "$home"
    {
        printf '[url "file://%s"]\n' "$source_repo"
        printf '\tinsteadOf = %s\n' "$REPO_URL"
    } > "$home/.gitconfig"
}

# Reproduces git 2.25 (Ubuntu 20.04, still supported): a filtered fetch into a
# repository that is not already partial is refused there, while every newer git
# declares the extension on its own. Without this stand-in the whole class is
# invisible to a developer machine and only the distribution matrix sees it.
run_downloaded_install_on_git_without_implicit_partial_clone() {
    local sandbox="$TMP_ROOT/old-git"
    local source_repo="$sandbox/source-repo"
    local downloaded="$sandbox/install.sh"
    local old_git_bin="$sandbox/old-git-bin"
    local output="$sandbox/output.log"
    mkdir -p "$old_git_bin" "$sandbox/extensions/ergopti/symbols" "$sandbox/system/rules"
    stage_source_repo "$source_repo"
    git -C "$source_repo" init -q
    git -C "$source_repo" config user.email tests@example.invalid
    git -C "$source_repo" config user.name tests
    git -C "$source_repo" add .
    git -C "$source_repo" commit -qm fixture
    git -C "$source_repo" branch -M main
    cp "$INSTALLER_DIR/install.sh" "$downloaded"
    printf 'installed\n' > "$sandbox/extensions/ergopti/symbols/ergopti"
    : > "$sandbox/system/rules/evdev"

    REAL_GIT=$(command -v git)
    export REAL_GIT
    cat > "$old_git_bin/git" <<'EOF'
#!/bin/sh
# git 2.25 checks the extension before it looks at anything else, so the
# refusal depends only on the repository configuration, never on the remote.
case " $* " in
    *" fetch "*" --filter="*)
        if ! "$REAL_GIT" config --get extensions.partialClone > /dev/null; then
            printf 'fatal: --filter can only be used when extensions.partialClone is set\n' >&2
            exit 128
        fi
        ;;
esac
exec "$REAL_GIT" "$@"
EOF
    chmod +x "$old_git_bin/git"

    local git_home="$sandbox/git-home"
    make_local_origin_home "$git_home" "$source_repo"
    if ! env \
        HOME="$git_home" \
        PATH="$old_git_bin:$FAKE_BIN:$PATH" \
        BRANCH=main \
        GIT_ALLOW_PROTOCOL=file \
        ERGOPTI_XKB_EXTENSIONS_ROOT="$sandbox/extensions" \
        ERGOPTI_XKB_SYSTEM_ROOT="$sandbox/system" \
        ERGOPTI_XKB_CACHE_DIR="$sandbox/cache" \
        ERGOPTI_XKB_USER_HOME="$sandbox/home" \
        ERGOPTI_INSTALL_LOG="$sandbox/install.log" \
        bash "$downloaded" --uninstall --yes > "$output" 2>&1; then
        cat "$output" >&2
        return 1
    fi
    ! grep -q 'extensions.partialClone' "$output"
    test ! -e "$sandbox/extensions/ergopti"
}

run_downloaded_uninstall() {
    local sandbox="$TMP_ROOT/downloaded"
    local source_repo="$sandbox/source-repo"
    local downloaded="$sandbox/install.sh"
    stage_source_repo "$source_repo"
    git -C "$source_repo" init -q
    git -C "$source_repo" config user.email tests@example.invalid
    git -C "$source_repo" config user.name tests
    git -C "$source_repo" add .
    git -C "$source_repo" commit -qm fixture
    git -C "$source_repo" branch -M main
    cp "$INSTALLER_DIR/install.sh" "$downloaded"

    mkdir -p "$sandbox/extensions/ergopti/symbols" "$sandbox/system/rules"
    printf 'installed\n' > "$sandbox/extensions/ergopti/symbols/ergopti"
    : > "$sandbox/system/rules/evdev"

    local git_home="$sandbox/git-home"
    make_local_origin_home "$git_home" "$source_repo"
    if ! env \
        HOME="$git_home" \
        FZF_MARKER="$sandbox/fzf-called" \
        PATH="$FAKE_BIN:$PATH" \
        BRANCH=main \
        GIT_ALLOW_PROTOCOL=file \
        ERGOPTI_XKB_EXTENSIONS_ROOT="$sandbox/extensions" \
        ERGOPTI_XKB_SYSTEM_ROOT="$sandbox/system" \
        ERGOPTI_XKB_CACHE_DIR="$sandbox/cache" \
        ERGOPTI_XKB_USER_HOME="$sandbox/home" \
        ERGOPTI_INSTALL_LOG="$sandbox/install.log" \
        bash "$downloaded" --uninstall --yes \
            > "$sandbox/output.log" 2>&1; then
        cat "$sandbox/output.log" >&2
        return 1
    fi
    test ! -e "$sandbox/extensions/ergopti"
    grep -q "Artefacts Clean  : $sandbox/extensions/ergopti" "$sandbox/output.log"

    local dispatch_bin="$sandbox/dispatch-bin"
    local sudo_log="$sandbox/sudo.log"
    mkdir -p "$dispatch_bin"
    cat > "$dispatch_bin/sudo" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$SUDO_LOG"
exit 0
EOF
    chmod +x "$dispatch_bin/sudo"

    local legacy_root="$sandbox/legacy"
    mkdir -p "$legacy_root/system/rules" "$legacy_root/extensions"
    printf 'ergopti\n' > "$legacy_root/system/rules/evdev.lst"
    printf 'stock rules\n' > "$legacy_root/system/rules/evdev.lst.1"
    env \
        HOME="$git_home" \
        PATH="$dispatch_bin:$FAKE_BIN:$PATH" \
        SUDO_LOG="$sudo_log" \
        BRANCH=main \
        GIT_ALLOW_PROTOCOL=file \
        ERGOPTI_XKB_EXTENSIONS_ROOT="$legacy_root/extensions" \
        ERGOPTI_XKB_SYSTEM_ROOT="$legacy_root/system" \
        ERGOPTI_XKB_CACHE_DIR="$legacy_root/cache" \
        ERGOPTI_XKB_USER_HOME="$legacy_root/home" \
        ERGOPTI_INSTALL_LOG="$legacy_root/install.log" \
        bash "$downloaded" --uninstall --yes > "$legacy_root/output.log" 2>&1
    grep -q 'xkb_files_installer_legacy.py --uninstall' "$sudo_log"

    local clean_v1_root="$sandbox/clean-v1"
    : > "$sudo_log"
    mkdir -p "$clean_v1_root/system/rules" "$clean_v1_root/extensions"
    printf '  ergopti = +ergopti\n' > "$clean_v1_root/system/rules/evdev"
    env \
        HOME="$git_home" \
        PATH="$dispatch_bin:$FAKE_BIN:$PATH" \
        SUDO_LOG="$sudo_log" \
        BRANCH=main \
        GIT_ALLOW_PROTOCOL=file \
        ERGOPTI_XKB_EXTENSIONS_ROOT="$clean_v1_root/extensions" \
        ERGOPTI_XKB_SYSTEM_ROOT="$clean_v1_root/system" \
        ERGOPTI_XKB_CACHE_DIR="$clean_v1_root/cache" \
        ERGOPTI_XKB_USER_HOME="$clean_v1_root/home" \
        ERGOPTI_INSTALL_LOG="$clean_v1_root/install.log" \
        bash "$downloaded" --uninstall --yes > "$clean_v1_root/output.log" 2>&1
    grep -q 'xkb_files_installer_clean.py --uninstall' "$sudo_log"

    local ambiguous_root="$sandbox/ambiguous"
    : > "$sudo_log"
    mkdir -p \
        "$ambiguous_root/extensions/ergopti/symbols" \
        "$ambiguous_root/system/rules"
    printf 'installed\n' > "$ambiguous_root/extensions/ergopti/symbols/ergopti"
    printf 'ergopti\n' > "$ambiguous_root/system/rules/evdev.lst"
    printf 'stock rules\n' > "$ambiguous_root/system/rules/evdev.lst.1"
    if env \
        HOME="$git_home" \
        PATH="$dispatch_bin:$FAKE_BIN:$PATH" \
        SUDO_LOG="$sudo_log" \
        BRANCH=main \
        GIT_ALLOW_PROTOCOL=file \
        ERGOPTI_XKB_EXTENSIONS_ROOT="$ambiguous_root/extensions" \
        ERGOPTI_XKB_SYSTEM_ROOT="$ambiguous_root/system" \
        ERGOPTI_XKB_CACHE_DIR="$ambiguous_root/cache" \
        ERGOPTI_XKB_USER_HOME="$ambiguous_root/home" \
        ERGOPTI_INSTALL_LOG="$ambiguous_root/install.log" \
        bash "$downloaded" --uninstall --yes > "$ambiguous_root/output.log" 2>&1; then
        printf 'ambiguous uninstall unexpectedly succeeded\n' >&2
        return 1
    fi
    grep -q -- '--uninstall requiert --installation-method clean|legacy' \
        "$ambiguous_root/output.log"
    grep -q 'les deux méthodes' "$ambiguous_root/output.log"
    test ! -s "$sudo_log"

    if env \
        HOME="$git_home" \
        PATH="$FAKE_BIN:$PATH" \
        BRANCH=main \
        GIT_ALLOW_PROTOCOL=file \
        ERGOPTI_XKB_EXTENSIONS_ROOT="$sandbox/extensions" \
        ERGOPTI_XKB_SYSTEM_ROOT="$sandbox/system" \
        ERGOPTI_XKB_CACHE_DIR="$sandbox/cache" \
        ERGOPTI_XKB_USER_HOME="$sandbox/home" \
        ERGOPTI_INSTALL_LOG="$sandbox/install.log" \
        bash "$downloaded" --uninstall --yes \
            > "$sandbox/noop-output.log" 2>&1; then
        printf 'empty uninstall unexpectedly reported success\n' >&2
        return 1
    fi
    grep -q -- '--uninstall requiert --installation-method clean|legacy' \
        "$sandbox/noop-output.log"
    ! grep -q 'Désinstallation terminée' "$sandbox/noop-output.log"
}

# A `python3` below the floor first on PATH, as on openSUSE Leap 15.6: the
# harness must use the PYTHON it was given, and refuse when it has none.
run_harness_python_ignores_old_path_python() {
    local old_bin="$TMP_ROOT/harness-old-python"
    mkdir -p "$old_bin"
    printf '#!/bin/sh\nexit 1\n' > "$old_bin/python3"
    chmod +x "$old_bin/python3"
    local given
    given=$(harness_python)
    test "$(PATH="$old_bin:$PATH" PYTHON="$given" harness_python)" = "$given"
    if (PATH="$old_bin:$PATH"; unset PYTHON; harness_python) > /dev/null 2>&1; then
        printf 'a python3 below the floor was taken from PATH\n' >&2
        return 1
    fi
    # Every scenario goes through harness_python, never PATH's python3.
    ! grep -n 'command -v python[3]' "${BASH_SOURCE[0]}"
}

run_help
run_harness_python_ignores_old_path_python
run_debian_detector
run_non_interactive_install
run_non_interactive_legacy_install
run_offline_split_install
run_variant_file_ignores_listing_order
run_cleanup_failure_is_not_fatal
run_dead_layout_is_refused
run_diagnose_mode
run_checkout_layout_diagnose
run_python_floor_guard
run_unsupported_host_guard
run_uninstall_without_artifacts_fails
run_downloaded_install_on_git_without_implicit_partial_clone
run_downloaded_uninstall
printf 'install entrypoint tests: OK\n'

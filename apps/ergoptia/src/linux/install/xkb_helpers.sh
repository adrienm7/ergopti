#!/usr/bin/env bash
# apps/ergoptia/src/linux/install/xkb_helpers.sh

# Ships the layout manager's XKB helpers with the installed driver: the
# conversion data (keysym table, symbols template, key types) and the user XKB
# installer with the two modules it imports. The daemon looks for them below
# the driver root (layouts/engine/registry/registry.lua converter_data_path and
# installer_path). The release tarball and every package already carry them
# below linux/ ({tools.build}/linux/build-linux-driver.sh stages them with this file);
# a source checkout keeps them in three folders the paths manifest names
# (ergopti.linux, ergopti.linux.xkb_generation, ergopti.linux.xkb_installation,
# read from the checkout's generated paths.env), outside the copied driver tree,
# so a checkout install used to fail every layout installation with "the XKB
# conversion data is not shipped with this driver".
# The system XKB installer ({ergopti.linux.xkb_installation}/install.sh)
# ships too, below xkb_system/ beside the layout version folders it installs
# from, the layout the installer expects: the layout manager runs it through pkexec for
# « Install for all users » (layouts/engine/registry/system_install.lua), and it
# must install offline from these files, never download what root runs.

# The folders below a driver root, the files the daemon reads in each, and the
# checkout root, relative to the folder holding the drivers, whose generated
# paths.env names the folders they come from.
XKB_HELPERS_DATA_FOLDER="xkb_generation/data"
XKB_HELPERS_INSTALLER_FOLDER="xkb_installation"
XKB_HELPERS_DATA_FILES=(key_sym.json xkb_symbols.txt xkb_types.txt)
XKB_HELPERS_INSTALLER_FILES=(user_layout_installer.py layout_package.py desktop_activation.py)
XKB_HELPERS_CHECKOUT_ROOT="../../.."
XKB_HELPERS_PATHS_ENV="tools/lib/_generated/paths.env"
XKB_SYSTEM_FOLDER="xkb_system"
XKB_SYSTEM_INSTALLER_FILES=(install.sh detect_installation_method.sh xkb_files_installer_clean.py
	xkb_files_installer_legacy.py layout_package.py desktop_activation.py)

# The sentences this script prints, in the user's language (install/messages.sh).
source "$(dirname -- "${BASH_SOURCE[0]}")/messages.sh"

# Prints a checkout's three source folders, one per line: the layout's Linux
# version folders, the XKB generator and the XKB installer. Fails when the
# checkout has no generated paths.env.
# @param $1 Checkout root.
xkb_helpers_checkout_folders() {
	local root="$1"
	[ -f "${root}/${XKB_HELPERS_PATHS_ENV}" ] || return 1
	(
		# shellcheck source=/dev/null
		. "${root}/${XKB_HELPERS_PATHS_ENV}" \
			&& printf '%s\n' "${root}/${P_ERGOPTI_LINUX:?}" "${root}/${P_ERGOPTI_LINUX_XKB_GENERATION:?}" \
				"${root}/${P_ERGOPTI_LINUX_XKB_INSTALLATION:?}"
	)
}

# Prints the checkout root the installer copies the helpers from, or nothing
# when the driver source already carries them. Fails when neither layout has
# them: an installation without them can install no keyboard layout.
# @param $1 Driver source directory (the tarball's linux/ or the checkout's driver).
# @param $2 Folder holding the driver and common/ sources.
xkb_helpers_source() {
	local driver_source="$1"
	local drivers_root="$2"
	local root="${drivers_root}/${XKB_HELPERS_CHECKOUT_ROOT}"
	local folders=()

	if xkb_helpers_complete "${driver_source}"; then
		return 0
	fi
	if mapfile -t folders < <(xkb_helpers_checkout_folders "${root}") && [ "${#folders[@]}" -eq 3 ] \
		&& [ -f "${folders[1]}/data/key_sym.json" ] \
		&& [ -f "${folders[2]}/user_layout_installer.py" ]; then
		(cd -- "${root}" && pwd -P)
		return 0
	fi
	ergopti_msg xkb_helpers.not_found "${driver_source}" "${root}" >&2
	return 1
}

# Succeeds when a driver root holds every helper file the daemon reads.
# @param $1 Driver root.
xkb_helpers_complete() {
	local root="$1" name
	for name in "${XKB_HELPERS_DATA_FILES[@]}"; do
		[ -f "${root}/${XKB_HELPERS_DATA_FOLDER}/${name}" ] || return 1
	done
	for name in "${XKB_HELPERS_INSTALLER_FILES[@]}"; do
		[ -f "${root}/${XKB_HELPERS_INSTALLER_FOLDER}/${name}" ] || return 1
	done
	for name in "${XKB_SYSTEM_INSTALLER_FILES[@]}"; do
		[ -f "${root}/${XKB_SYSTEM_FOLDER}/${XKB_HELPERS_INSTALLER_FOLDER}/${name}" ] || return 1
	done
	return 0
}

# Copies the helpers from a checkout below a driver root, exactly the files
# the daemon reads or runs: the Python converter, the regeneration script, the
# diagnostic and the tests stay behind, and so does the ++ variant, which the
# system installer no longer offers.
# @param $1 Checkout root (its paths.env names the three source folders).
# @param $2 Destination driver root.
stage_xkb_helpers() {
	local destination="$2"
	local name version file system_root="${2}/${XKB_SYSTEM_FOLDER}"
	local folders=() layouts generation installation

	mapfile -t folders < <(xkb_helpers_checkout_folders "$1") && [ "${#folders[@]}" -eq 3 ] || return 1
	layouts="${folders[0]}" generation="${folders[1]}" installation="${folders[2]}"
	install -d "${destination}/${XKB_HELPERS_DATA_FOLDER}" "${destination}/${XKB_HELPERS_INSTALLER_FOLDER}" || return 1
	for name in "${XKB_HELPERS_DATA_FILES[@]}"; do
		install -m 644 "${generation}/data/${name}" "${destination}/${XKB_HELPERS_DATA_FOLDER}/${name}" || return 1
	done
	for name in "${XKB_HELPERS_INSTALLER_FILES[@]}"; do
		install -m 644 "${installation}/${name}" "${destination}/${XKB_HELPERS_INSTALLER_FOLDER}/${name}" || return 1
	done
	install -d "${system_root}/${XKB_HELPERS_INSTALLER_FOLDER}" || return 1
	for name in "${XKB_SYSTEM_INSTALLER_FILES[@]}"; do
		install -m 644 "${installation}/${name}" "${system_root}/${XKB_HELPERS_INSTALLER_FOLDER}/${name}" || return 1
	done
	for version in "${layouts}"/v*/; do
		[ -f "${version}xkb_types.txt" ] || return 1
		version="$(basename -- "${version}")"
		install -d "${system_root}/${version}" || return 1
		for file in "${layouts}/${version}"/*.xkb "${layouts}/${version}"/*.XCompose "${layouts}/${version}/xkb_types.txt"; do
			case "$(basename -- "${file}")" in *_plus_plus*) continue ;; esac
			install -m 644 "${file}" "${system_root}/${version}/" || return 1
		done
	done
}

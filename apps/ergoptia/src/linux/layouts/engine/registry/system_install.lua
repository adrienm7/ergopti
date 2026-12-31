--- layouts/engine/registry/system_install.lua

--- ==============================================================================
--- MODULE: Layout Install For All Users (Linux)
--- DESCRIPTION:
--- The layout manager's « Install for all users » on Linux: runs the system
--- XKB installer ({ergopti.linux}/xkb_installation/install.sh, shipped
--- below the driver in xkb_system/ by install/xkb_helpers.sh) through pkexec,
--- the desktop's administrator password prompt (maintainer decision,
--- 2026-12-20). The registry owns the operation slot and the result
--- (layouts/engine/registry/registry.lua M.install_system); this module owns
--- what is run and how each outcome is named.
---
--- FEATURES & RATIONALE:
--- 1. Only the Ergopti layouts install.sh knows are offered (M.LAYOUTS); the
---    variant and form come from that fixed map and the script from a fixed
---    path inside the driver, passed as an argument vector: no shell string is
---    built from anything the page sent.
--- 2. install.sh runs with --offline: from the version folders shipped next to
---    it, never downloading code or installing a package, since it runs as
---    root and the app must work offline.
--- 3. pkexec strips the session environment (display, desktop, session type),
---    so the session-dependent halves run as the user: the installation
---    method is detected first, then install.sh installs the files as root
---    with that method (--skip-activation) and activates the layout as the
---    user (--activate-only), exactly the split install.sh keeps between its
---    privileged writes and the desktop activation.
--- 4. A Flatpak cannot reach the host's pkexec and root cannot read an
---    AppImage's FUSE mount: there the action is grayed with its reason
---    (M.capability), never offered to fail.
--- 5. pkexec absent, an authentication dismissed or refused (pkexec exits 126
---    or 127) and a failed script each have their failure code: no fallback.
--- ==============================================================================

local M = {}

local RepoPaths = require("core.text._generated.repo_paths")
local Timings = require("core.timing.engine.timings")




-- ================================
-- ================================
-- ======= 1/ Constants ===========
-- ================================
-- ================================

-- The registry layouts the system installer installs, with its variant and
-- whether the ANSI form is asked (install.sh --variant, --ansi). The ++ variant
-- is not installable (install.sh); any other layout has no system files.
M.LAYOUTS = {
	ergopti = { variant = "ergopti", ansi = false },
	ergopti_ansi = { variant = "ergopti", ansi = true },
	ergopti_plus = { variant = "ergopti_plus", ansi = false },
	ergopti_plus_ansi = { variant = "ergopti_plus", ansi = true },
}

-- The layout version folder install.sh installs from ({ergopti.linux}/<it>;
-- identifiers.json linux_desktop.xkb_system_version, which
-- tests/unit/layouts/engine/registry/test_system_install.lua pins to the
-- newest folder there).
M.VERSION = require("core.text._generated.identifiers").linux_desktop.xkb_system_version

--- Where a source checkout keeps the system installer, relative to the driver
--- root: back over the driver folder's own depth to the repository root, then
--- into the installer's folder, both named by the paths manifest.
--- @return string
local function checkout_candidate()
	local driver, installer = RepoPaths.ids["ergoptia.linux"], RepoPaths.ids["ergopti.linux.xkb_installation"]
	assert(type(driver) == "string" and type(installer) == "string",
		"the paths manifest names no Linux driver or XKB installer folder")
	local _, depth = driver:gsub("[^/]+", "")
	return string.rep("..", depth, "/") .. "/" .. installer .. "/install.sh"
end

-- The system installer, relative to the driver root: where the package ships
-- it (install/xkb_helpers.sh), then where it lives in a source checkout.
M.SCRIPT_CANDIDATES = {
	"xkb_system/xkb_installation/install.sh",
	checkout_candidate(),
}

-- The program pkexec runs: install.sh is shipped without its executable bit.
M.SHELL = "/bin/bash"

-- The installation kinds whose files root cannot run (updater/engine/installer.lua).
local SANDBOXED_KINDS = { flatpak = true, appimage = true }

-- pkexec's own exits: 126 when the authentication dialog was dismissed, 127
-- when the authorization could not be obtained (refused, no polkit agent).
local PKEXEC_DISMISSED, PKEXEC_REFUSED = 126, 127

-- [adapters] linux_system_install_timeout_ms and [limits]
-- system_install_output_bytes bound the installer child.
M.INSTALL_TIMEOUT_MS = Timings.ms("adapters", "linux_system_install_timeout_ms")
M.INSTALL_OUTPUT_BYTES = Timings.count("limits", "system_install_output_bytes")

-- The last characters of a child's output a failure detail carries.
local DETAIL_TAIL = 600




-- =====================================
-- =====================================
-- ======= 2/ Declaration ==============
-- =====================================
-- =====================================

--- The registry ids M.LAYOUTS lists, sorted.
--- @return table
function M.ids()
	return require("core.text.engine.table_util").sorted_keys(M.LAYOUTS)
end

--- The « Install for all users » capability the layout manager declares
--- (common/layouts/engine/manager_bridge.lua capability_covers).
--- @param install_kind string|nil The installation kind (updater/engine/installer.lua resolve).
--- @return table { scope, ids?, reason }
function M.capability(install_kind)
	-- The reason the page shows for a grayed « Install for all users », as the
	-- macOS and Windows decisions name theirs.
	if SANDBOXED_KINDS[install_kind] then
		return { scope = "none", reason = "layout_manager.reason_system_install_linux_sandbox" }
	end
	return { scope = "listed", ids = M.ids(), reason = "layout_manager.reason_system_install_linux" }
end

--- The system installer shipped with this driver.
--- @param driver_root string Driver root, without a trailing slash.
--- @param exists function exists(path) -> boolean
--- @return string|nil path
function M.script_path(driver_root, exists)
	for _, relative in ipairs(M.SCRIPT_CANDIDATES) do
		local candidate = driver_root .. "/" .. relative
		if exists(candidate) then return candidate end
	end
	return nil
end

--- The argument vector of one install.sh phase, after the shell.
--- @param script string Absolute path of install.sh.
--- @param spec table An M.LAYOUTS entry.
--- @param method string clean or legacy.
--- @param interpreter string Absolute path of the Python install.sh runs.
--- @param phase string "--skip-activation" (as root) or "--activate-only" (as the user).
--- @return table
function M.script_args(script, spec, method, interpreter, phase)
	local args = { script, "--yes", "--offline", "--installation-method", method, "--version", M.VERSION,
		"--variant", spec.variant }
	if spec.ansi then args[#args + 1] = "--ansi" end
	args[#args + 1] = "--python"
	args[#args + 1] = interpreter
	args[#args + 1] = phase
	return args
end

--- The installation method detect_installation_method.sh printed, or nil.
--- @param stdout string|nil
--- @return string|nil clean or legacy.
function M.parse_method(stdout)
	for line in tostring(stdout or ""):gmatch("[^\n]+") do
		local method = line:match("^METHOD=(%a+)%s*$")
		if method == "clean" or method == "legacy" then return method end
	end
	return nil
end




-- ================================
-- ================================
-- ======= 3/ Run =================
-- ================================
-- ================================

--- The end of a child's output, for a failure detail.
--- @param result table A process result.
--- @return string
local function output_tail(result)
	local text = tostring(result.stderr or "")
	if not text:match("%S") then text = tostring(result.stdout or "") end
	if #text > DETAIL_TAIL then text = text:sub(-DETAIL_TAIL) end
	return (text:gsub("%s+$", ""))
end

--- Whether a child ran and exited 0.
--- @param result table
--- @return boolean
local function succeeded(result)
	return type(result) == "table" and result.exit_code == 0 and result.error == nil and not result.not_found
end

--- Installs one Ergopti layout for all users.
--- deps: { system_installer, python(callback), run(program, args, options, callback) }.
--- codes: the failure codes { python, pkexec_missing, auth_cancelled, system_install }.
--- done(true, { method, version }) or done(false, code, detail) runs once.
--- @param deps table Resolved collaborators.
--- @param spec table An M.LAYOUTS entry.
--- @param codes table
--- @param done function
function M.run(deps, spec, codes, done)
	local script = deps.system_installer
	local detect = script:gsub("[^/]+$", "detect_installation_method.sh")
	deps.python(function(available, interpreter, reason)
		if not available then
			done(false, codes.python, tostring(interpreter) .. ": " .. tostring(reason))
			return
		end
		-- The session decides the method (Xorg reads only the legacy tree): asked
		-- here, as the user, since pkexec hides the session from install.sh.
		-- A legacy verdict exits 1, so the printed method is what counts.
		deps.run(M.SHELL, { detect }, { timeout_ms = M.INSTALL_TIMEOUT_MS }, function(probe)
			local method = M.parse_method(probe.stdout)
			if not method then
				done(false, codes.system_install, "the installation method could not be detected: " .. output_tail(probe))
				return
			end
			local options = { timeout_ms = M.INSTALL_TIMEOUT_MS, max_output_bytes = M.INSTALL_OUTPUT_BYTES }
			local privileged = { M.SHELL }
			for _, arg in ipairs(M.script_args(script, spec, method, interpreter, "--skip-activation")) do
				privileged[#privileged + 1] = arg
			end
			deps.run("pkexec", privileged, options, function(installed)
				if installed.not_found then
					done(false, codes.pkexec_missing, "pkexec is not installed")
					return
				end
				if installed.exit_code == PKEXEC_DISMISSED or installed.exit_code == PKEXEC_REFUSED then
					done(false, codes.auth_cancelled, "pkexec exited with code " .. tostring(installed.exit_code)
						.. ": the administrator authorization was dismissed or refused")
					return
				end
				if not succeeded(installed) then
					done(false, codes.system_install, tostring(installed.error) .. ": " .. output_tail(installed))
					return
				end
				deps.run(M.SHELL, M.script_args(script, spec, method, interpreter, "--activate-only"), options,
					function(activated)
						if not succeeded(activated) then
							done(false, codes.system_install, "installed for all users, not activated in this session: "
								.. tostring(activated.error) .. ": " .. output_tail(activated))
							return
						end
						done(true, { method = method, version = M.VERSION })
					end)
			end)
		end)
	end)
end

return M

--- onboarding/adapters/privacy_settings_probe.lua

--- ==============================================================================
--- MODULE: Privacy Settings Probe
--- DESCRIPTION:
--- Reads, requests and opens each macOS privacy grant the permissions
--- assistant guides (onboarding/engine/permissions.lua), and
--- restarts the app when a grant macOS applies at launch has arrived.
---
--- FEATURES & RATIONALE:
--- 1. Fresh reads through the launcher: Input Monitoring has no Hammerspoon
---    query that cannot prompt, and the runtime's own Screen Recording answer
---    is cached for its whole life. The launcher role --privacy-access reads
---    both from a new process on every poll (PrivacyAccessWorker.swift), the
---    way the field check reads Input Monitoring (ledger L32).
--- 2. Accessibility from the runtime itself: its trust is what arms the event
---    taps, and the boot wait already proved that it updates live.
--- 3. The owned runtime's driver: its approval is read from the system
---    extension listing with the same verdict as the approval watch
---    (keyboard/adapters/runtime/vhid.lua), so the two never disagree.
--- 4. Closed answers: granted, missing, or failed for a read that did not
---    answer (no launcher, a refused or expired child), with its cause logged.
---    Input Monitoring's « not decided yet » reads missing: the app is simply
---    not allowed yet, which Allow fixes.
--- 5. A restart that comes back: the relaunch waits in a detached shell for
---    the launcher to exit, then opens the app again, and the runtime leaves
---    through the controlled user exit, which runs the whole teardown.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "onboarding.adapters.privacy_settings_probe"

-- The launcher's service name of each grant it reads.
local LAUNCHER_SERVICE = {
	input_monitoring = "listen_event",
	screen_recording = "screen_capture",
}

local function timings() return require("core.timing.engine.timings") end





-- ============================
-- ============================
-- ======= 1/ Utilities =======
-- ============================
-- ============================

local function exec(...) return require("diagnostics.adapters.field_check_ports").exec(...) end
local function ke_paths() return require("keyboard.adapters.karabiner.ke_paths") end

--- Maps a launcher answer onto the assistant's statuses.
--- @param code any Exit code.
--- @param output any Standard output.
--- @return string status granted, missing or failed.
function M.launcher_status(code, output)
	local answer = code == 0 and tostring(output):match("^(%a+)%s*$") or nil
	if answer == "granted" then return "granted" end
	-- IOHIDCheckAccess answers unknown until the user decided: not allowed yet.
	if answer == "denied" or answer == "unknown" then return "missing" end
	return "failed"
end

--- Maps a system extension listing onto the driver's status.
--- @param listing string|nil `systemextensionsctl list` output.
--- @param version string|nil Pinned driver extension version.
--- @return string status granted, missing or failed.
function M.driver_status(listing, version)
	if type(listing) ~= "string" or type(version) ~= "string" then return "failed" end
	local Vhid = require("keyboard.adapters.runtime.vhid")
	local verdict = Vhid.assess(Vhid.parse(listing), version)
	if verdict.ok then return "granted" end
	if verdict.reason == Vhid.REASON_NOT_ACTIVE then return "missing" end
	return "failed"
end

--- The owned remap runtime's core service bundle, the entry Input Monitoring lists.
--- @return string path
function M.remap_core_app_path()
	local executable = ke_paths().OWNED.CORE_SERVICE
	return (assert(executable:match("^(.*%.app)/Contents/MacOS/[^/]+$"), "remap core path is not inside an app bundle"))
end

--- Whether the owned remap runtime is selected and installed.
--- @return boolean
local function owned_runtime_installed()
	local paths = ke_paths()
	if paths.selected_runtime() ~= paths.RUNTIME_OWNED then return false end
	return require("core.fs.adapters.file_system").exists(paths.OWNED.CORE_SERVICE) == true
end

--- Runs one launcher privacy role.
--- @param verb string status or request.
--- @param service string Launcher service name.
--- @param timeout number Seconds before the child is retired.
--- @param callback function fn(status).
--- @return boolean started
local function launcher_role(verb, service, timeout, callback)
	local launcher, err, environment = require("keyboard.adapters.karabiner.lease_helper").resolve()
	if not launcher then
		Logger.error(LOG, "The launcher cannot %s %s: %s.", verb, service, tostring(err))
		callback("failed")
		return false
	end
	exec(launcher, { "--privacy-access", verb, service }, timeout, function(code, output, errors)
		local status = M.launcher_status(code, output)
		if status == "failed" then
			Logger.error(LOG, "The launcher's %s of %s failed: exit %s, output %q, error %q.", verb, service,
				tostring(code), tostring(output), tostring(errors))
		end
		callback(status)
	end, environment)
	return true
end





-- ==================================
-- ==================================
-- ======= 2/ Assistant ports =======
-- ==================================
-- ==================================

--- Whether a grant concerns this Mac now.
--- @param id string Permission id.
--- @return boolean
function M.applicable(id)
	if id == "driver_extension" or id == "remap_input_monitoring" then return owned_runtime_installed() end
	return id == "accessibility" or LAUNCHER_SERVICE[id] ~= nil
end

--- Reads one grant without prompting.
--- @param id string Permission id.
--- @param callback function fn(status) with granted, missing or failed.
function M.read(id, callback)
	if id == "accessibility" then
		local trusted = require("onboarding.adapters.accessibility_permission").is_trusted()
		callback(trusted == true and "granted" or trusted == false and "missing" or "failed")
	elseif LAUNCHER_SERVICE[id] then
		launcher_role("status", LAUNCHER_SERVICE[id], timings().sec("adapters", "privacy_access_read_timeout_ms"), callback)
	elseif id == "driver_extension" then
		exec("/usr/bin/systemextensionsctl", { "list" }, timings().sec("adapters", "privacy_access_read_timeout_ms"), function(code, output)
			local version = require("diagnostics.adapters.runtime_owner_ports").virtual_hid_extension_version()
			callback(M.driver_status(code == 0 and output or nil, version))
		end)
	else
		error("privacy_settings_probe.read: unreadable permission " .. tostring(id), 2)
	end
end

--- Asks macOS for its own prompt of one grant, which adds the app to its list.
--- @param id string Permission id.
--- @param on_done function fn(ok, detail) once macOS answered the request.
--- @return boolean started True when the request was made or started.
function M.request(id, on_done)
	if id == "accessibility" then
		local ok, detail = require("onboarding.adapters.accessibility_permission").request_prompt()
		on_done(ok == true, detail)
		return true
	end
	local service = LAUNCHER_SERVICE[id]
	if not service then error("privacy_settings_probe.request: macOS has no prompt for " .. tostring(id), 2) end
	return launcher_role("request", service, timings().sec("adapters", "privacy_access_request_timeout_ms"), function(status)
		Logger.info(LOG, "macOS's %s request answered %s.", id, status)
		on_done(status ~= "failed", status)
	end)
end

--- Opens the System Settings pane of one grant.
--- @param pane string Pane id of the catalogue.
--- @return boolean started
function M.open_pane(pane)
	local url = pane == "driver_extensions" and ke_paths().EXTENSIONS_SETTINGS_URL
		or require("onboarding.adapters.privacy_settings").url(pane)
	return require("core.process.adapters.shell_runner").open(url) == true
end

--- The app bundle the user drags into a grant's list.
--- @param drag string "app" or "remap_core".
--- @return string|nil path
--- @return string|nil detail
function M.drag_target(drag)
	if drag == "remap_core" then return M.remap_core_app_path() end
	if drag == "app" then return require("onboarding.adapters.accessibility_permission").grant_app_path() end
	error("privacy_settings_probe.drag_target: unknown drag target " .. tostring(drag), 2)
end

--- The shell that reopens the app once the launcher has exited.
--- @param app_path string App bundle to open.
--- @param launcher_pid string|nil Launcher process id.
--- @return table argv
function M.relaunch_argv(app_path, launcher_pid)
	-- The shell looks every fifth of a second, so the wait is that many looks.
	local steps = math.ceil(timings().sec("adapters", "permissions_relaunch_wait_ms") * 5)
	local wait = launcher_pid and string.format(
		"i=0; while kill -0 %s 2>/dev/null && [ $i -lt %d ]; do /bin/sleep 0.2; i=$((i+1)); done; ",
		launcher_pid, steps) or "/bin/sleep 3; "
	-- The inner shell is backgrounded with its outputs closed, so it outlives
	-- this short-lived child and the runtime that started it.
	local inner = wait .. 'exec /usr/bin/open "$0"'
	return { "-c", "(/bin/sh -c '" .. inner .. "' \"$0\" </dev/null >/dev/null 2>&1 &)", app_path }
end

--- Restarts the app through the controlled user exit.
--- @return boolean accepted
function M.relaunch()
	local app_path, path_err = require("onboarding.adapters.accessibility_permission").grant_app_path()
	if app_path == nil then
		Logger.error(LOG, "The app cannot be reopened: %s.", tostring(path_err))
		return false
	end
	local pid = require("updater.engine.release_installer").launcher_pid()
	Logger.start(LOG, "Restarting %s for the permissions macOS applies at launch…", app_path)
	local handle = require("core.process.adapters.shell_runner").spawn("/bin/sh", M.relaunch_argv(app_path, pid),
		function(code)
			if code ~= 0 then Logger.error(LOG, "The reopen shell exited with %s.", tostring(code)) end
		end)
	if handle.start() ~= true then
		Logger.error(LOG, "The reopen shell could not start; the app keeps running.")
		return false
	end
	local accepted = require("core.lifecycle.engine.shutdown.termination_coordinator").request_user_exit("permissions_relaunch")
	if accepted ~= true then
		Logger.error(LOG, "The exit for the restart was refused; the app keeps running.")
		return false
	end
	Logger.success(LOG, "The app is restarting.")
	return true
end

return M

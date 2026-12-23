--- onboarding/ui/menu_start_at_login.lua

--- ==============================================================================
--- MODULE: Login Startup Menu
--- DESCRIPTION:
--- Queries the operating system's startup entry and changes it only in response
--- to an explicit menu click. The current daemon is never stopped by this setting.
--- ==============================================================================

local M = {}
local ShellRunner = require("core.process.adapters.shell_runner")
local Paths = require("core.fs.engine.paths")
local Logger = require("core.logger.engine.shim")
local Timings = require("core.timing.engine.timings")

local LOG = "onboarding.ui.menu_start_at_login"

--- The helper's environment for an AppImage: the .AppImage file its entry
--- starts and the AppDir it was mounted at, as the updater's installation
--- resolution names them. Every other origin passes nothing.
--- @return string prefix Shell assignments ending in a space, or "".
local function appimage_environment()
	local context = require("updater.engine.installer").resolve(
		Paths.driver_root() .. "/updater/engine/manager.lua")
	if type(context) ~= "table" or context.kind ~= "appimage" then return "" end
	if type(context.appimage) ~= "string" then
		Logger.warn(LOG, "This AppImage names no file a login entry could start: %s.",
			tostring(context.launcher_refusal))
		return ""
	end
	return "ERGOPTI_APPIMAGE_FILE=" .. ShellRunner.quote(context.appimage)
		.. " ERGOPTI_APPIMAGE_DIR=" .. ShellRunner.quote(context.appdir) .. " "
end

--- @param action string
--- @return string command
local function helper_command(action)
	return appimage_environment() .. "/bin/bash "
		.. ShellRunner.quote(Paths.driver_root() .. "/install/start_at_login.sh") .. " " .. action
end

--- Calls the installed startup helper, retaining external failure as a failure.
--- @param action string
--- @param run function|nil
--- @return boolean, string
local function invoke(action, run)
	return (run or ShellRunner.exec_checked)(helper_command(action))
end

local last_read_failure = nil

-- The background reads of the menu (watch()): the listener of a changed
-- answer, the last answer, the read under way and the generation that a
-- click's own read advances, so that an older background answer is dropped.
local on_change, known_state, reading, generation = nil, nil, false, 0

--- Classifies the helper's answer: enabled, disabled, other or stale, or nil
--- after a logged failure. Each menu rebuild reads it, so one failure, or one
--- stale entry, is logged once until the answer changes.
--- @param ok boolean
--- @param output any
--- @param err any
--- @return string|nil
local function classify(ok, output, err)
	local state = ok and type(output) == "string" and output:match("^(%a+)%s*$") or nil
	if state == "stale" then
		-- The entry names a launcher that no longer exists (a moved or deleted
		-- checkout): nothing starts at login. Enabling rewrites it (SAD-1).
		if last_read_failure ~= state then
			last_read_failure = state
			Logger.warn(LOG, "The login startup entry names a launcher that no longer exists: "
				.. "nothing starts at login until startup is enabled again.")
		end
		return state
	end
	if state == "enabled" or state == "disabled" or state == "other" then
		last_read_failure = nil
		return state
	end
	local detail = ok and "unexpected answer" or tostring(err or "query failed")
	if last_read_failure ~= detail then
		last_read_failure = detail
		Logger.warn(LOG, "Startup state could not be read: %s.", detail)
	end
	return nil
end

--- Reads the helper's answer now, for a click that acts on it.
--- @param run function|nil
--- @return string|nil
local function read_state(run)
	generation = generation + 1
	known_state = classify(invoke("status", run))
	return known_state
end

--- Reads the helper's answer without holding the loop that reads the keyboard:
--- bash and systemctl took 48 of the 217 ms of a menu build.
local function read_in_background()
	if reading then return end
	local asked = generation
	local function settle(ok, output, err)
		reading = false
		-- A click read or changed the entry meanwhile.
		if asked ~= generation then return end
		local state = classify(ok, output, err)
		if state == known_state then return end
		known_state = state
		on_change()
	end
	reading = true
	local handle, refusal = ShellRunner.run_async("/bin/sh", { "-c", helper_command("status") },
		{ timeout_ms = Timings.ms("adapters", "start_at_login_status_timeout_ms") },
		function(result) settle(result.ok == true, result.stdout, result.error) end)
	if not handle and reading then settle(false, nil, refusal) end
end

--- Makes snapshot() answer from memory. The first read starts here; every later
--- snapshot starts one more, so an entry changed outside the menu shows at the
--- next build, as before.
--- @param listener function Called when a background read finds another answer.
function M.watch(listener)
	assert(type(listener) == "function" and on_change == nil, "the login startup state has one menu listener")
	on_change = listener
	read_in_background()
end

--- The effective startup state of one helper answer.
--- @param state string|nil
--- @return boolean|nil
local function enabled_of(state)
	if state == "enabled" then return true end
	if state == "disabled" or state == "stale" then return false end
	return nil
end

--- Whether one helper answer proves this installation's startup command.
--- @param state string|nil
--- @return boolean|nil
local function command_available_of(state)
	if state == "other" then return false end
	if state == "enabled" or state == "disabled" or state == "stale" then return true end
	return nil
end

--- Returns the effective startup state, or nil if the query failed.
--- @param run function|nil
--- @return boolean|nil
function M.enabled(run)
	return enabled_of(read_state(run))
end

--- Returns false only when the native entry proves a different startup command.
--- Unknown query failures remain unknown, never a claim of another installation.
--- @param run function|nil
--- @return boolean|nil
function M.command_available(run)
	return command_available_of(read_state(run))
end

--- Both answers from ONE helper run. A tray build asks both, and each read
--- starts bash and systemctl: two per build were a large part of a field
--- menu.rebuild over its budget on every boot. Once watched, the build takes the
--- last answer and the helper runs in the background.
--- @param run function|nil
--- @return table { enabled = boolean|nil, command_available = boolean|nil }
function M.snapshot(run)
	local state
	if run == nil and on_change then
		state = known_state
		read_in_background()
	else
		state = read_state(run)
	end
	return { enabled = enabled_of(state), command_available = command_available_of(state) }
end

--- Tells the confirmed new state. Neither a systemd unit nor an XDG autostart
--- entry makes the desktop say anything, so without this both directions of
--- the click looked dead (field report 2026-12-19, seen first on macOS's
--- disable). A failing notice never turns a committed change into a failure.
--- @param enabled boolean
local function announce(enabled)
	local told, err = pcall(function()
		require("menu.ui.builder.feature_notice").start_at_login(
			require("core.i18n.engine.i18n").get, enabled)
	end)
	if not told then Logger.error(LOG, "Startup notice failed: %s.", tostring(err)) end
end

--- Toggles startup only after a successful query and confirms the final state.
--- @param run function|nil
--- @param notice function|nil Replaces the confirmed-state notice (tests only).
--- @return boolean
function M.toggle(run, notice)
	local enabled = M.enabled(run)
	if enabled == nil then
		Logger.error(LOG, "Startup setting not changed: its state is unknown.")
		return false
	end
	local action = enabled and "disable" or "enable"
	local changed, _, err = invoke(action, run)
	if not changed then
		Logger.error(LOG, "Startup %s failed: %s.", action, tostring(err or "helper failed"))
		return false
	end
	if M.enabled(run) ~= not enabled then
		Logger.error(LOG, "Startup %s was not confirmed by the next read.", action)
		return false
	end
	Logger.info(LOG, "Startup %sd.", action)
	local tell = notice or announce
	tell(not enabled)
	return true
end

return M

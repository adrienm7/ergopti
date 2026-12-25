--- tests/support/shortcuts/action_handlers_declared_fixture.lua

--- ==============================================================================
--- MODULE: Shared fixture for test_action_handlers_declared
--- DESCRIPTION:
--- Prelude shared by the test_action_handlers_declared_* test files: their modules, stubs and
--- helpers. Each part loads it fresh, so no state leaks from one file to the
--- next.
--- ==============================================================================

local helpers = require("tests.helpers")
local NoNativePrograms = require("tests.support.core.no_native_programs")

-- =========================================
-- =========================================
-- ======= 1/ Recording the shell ==========
-- =========================================
-- =========================================

--- Runs `body` with os.execute recording instead of running, and restores it.
---
--- The manager shells out through one local `_run`, so intercepting os.execute
--- catches every command whatever branch produced it — a stub on the module's
--- own helper would only see the branches that call the helper.
--- @param body function Receives the recorded command table.
local function with_recorded_shell(body)
	local commands = {}
	local real = os.execute
	local Process = require("core.process.adapters.owned_process")
	local start = Process.start
	Process.start = function(executable, args, options, callback)
		if executable ~= "xdotool" then return start(executable, args, options, callback) end
		commands[#commands + 1] = "xdotool " .. table.concat(args, " ")
		return { started = true, result = { ok = true },
			is_settled = function() return true end, cancel = function() return true end }
	end
	os.execute = function(cmd)
		commands[#commands + 1] = tostring(cmd)
		return true
	end
	local ok, err = pcall(body, commands)
	os.execute = real
	Process.start = start
	if not ok then error(err, 0) end
end

--- Runs a callback with a fresh real page owner whose native SDK is unavailable.
--- Restores the exact previous page owner even when acquisition or the callback raises.
--- @param body function Receives the actual webview manager.
local function with_unavailable_webview(body)
	local name = "core.ui.ui.webview_manager"
	local previous_webview = package.loaded[name]
	local ok, err = pcall(function()
		local Webview = helpers.load_module_with_dependency(name, "lgi", false)
		body(Webview)
	end)
	package.loaded[name] = previous_webview
	if not ok then error(err, 0) end
end

--- Every recorded command joined, for a substring hunt across all of them.
local function joined(commands)
	return table.concat(commands, "\n")
end

--- Runs every action in `ids` through the real dispatcher, with the shell, the
--- uinput emitter and the webview recorded, and returns the ids that reached
--- the "Unknown action" branch.
--- @param Gestures table The gestures manager.
--- @param ids table Action ids.
--- @param configure function|nil Installs daemon handlers after native doubles.
--- @return table unknown, table pressed Chords sent, by action id.
local function run_every_action(Gestures, ids, configure)
	local Logger = require("core.logger.engine.shim")
	local saved = {
		debug = Logger.debug, warn = Logger.warn,
		emitter = package.loaded["gestures.engine.combo_emitter"],
		manager = package.loaded["gestures.engine.manager"],
		shortcuts = package.loaded["shortcuts.engine.manager"],
		webview = package.loaded["core.ui.ui.webview_manager"], popen = io.popen,
	}
	-- Loaded again under the recording emitter below, since it keeps its own.
	package.loaded["shortcuts.engine.manager"] = nil
	local unknown, pressed, current = {}, {}, nil
	local function spy(fmt)
		if type(fmt) == "string" and fmt:find("Unknown action", 1, true) then unknown[#unknown + 1] = current end
	end
	Logger.debug = function(_, fmt) spy(fmt) end
	Logger.warn = function(_, fmt) spy(fmt) end
	package.loaded["gestures.engine.combo_emitter"] = {
		press = function(combo) pressed[current] = combo; return true end,
	}
	package.loaded["core.ui.ui.webview_manager"] = { show = function() return true end }
	io.popen = function()
		return { read = function() return "selection" end, close = function() return true end }
	end
	local ok, err = pcall(with_recorded_shell, function()
		Gestures = helpers.load_module("gestures.engine.manager")
		if configure then configure(Gestures) end
		NoNativePrograms.run(function()
			for _, id in ipairs(ids) do
				current = id
				Gestures.execute_action(id, "test__slot")
			end
		end)
	end)
	Logger.debug, Logger.warn = saved.debug, saved.warn
	package.loaded["gestures.engine.combo_emitter"] = saved.emitter
	package.loaded["gestures.engine.manager"] = saved.manager
	package.loaded["shortcuts.engine.manager"] = saved.shortcuts
	package.loaded["core.ui.ui.webview_manager"] = saved.webview
	io.popen = saved.popen
	if not ok then error(err, 0) end
	return unknown, pressed
end

return {
	helpers = helpers,
	with_recorded_shell = with_recorded_shell,
	with_unavailable_webview = with_unavailable_webview,
	joined = joined,
	run_every_action = run_every_action,
}

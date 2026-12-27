--- tests/unit/gestures/engine/actions/dispatch/test_script_actions.lua

--- ==============================================================================
--- MODULE: Script management actions
--- DESCRIPTION:
--- Pause, reload, save then reload, quit and the console. A save reloads only
--- once its keystroke left; a quit leaves the gesture stack first, asks once, and
--- a refused quit is told to the user and to the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.gestures.dispatch_fixture")
local it, eq = Dispatch.it, helpers.assert_eq

local function throws() error("owner exploded") end

--- A value that can be called without being a function.
local function callable(on_call)
	return setmetatable({}, { __call = on_call })
end

helpers.describe("pausing and reloading the script", function()
	it("toggles the pause through script control", function(world)
		local toggled = 0
		package.loaded["shortcuts.engine.script_control"] = { toggle = function() toggled = toggled + 1 end }
		eq(world.actions.execute_single("script_pause_toggle", "tap_3"), true)
		eq(toggled, 1)
	end)

	it("survives a script control that raises, is absent or offers no toggle", function(world)
		local toggled = 0
		package.preload["shortcuts.engine.script_control"] = throws
		for _, control in ipairs({
			{ toggle = throws }, {}, { toggle = callable(function() toggled = toggled + 1 end) }, false,
		}) do
			package.loaded["shortcuts.engine.script_control"] = control or nil
			eq(world.actions.execute_single("script_pause_toggle", "tap_3"), true)
		end
		package.preload["shortcuts.engine.script_control"] = nil
		eq(toggled, 0, "only a function toggles the pause")
		eq(world.logged("error"), 0)
	end)

	it("reloads the driver, and contains a reload that raises", function(world)
		eq(world.actions.execute_single("script_reload", "tap_3"), true)
		eq(world.calls.reload, 1)
		world.calls.hs.reload = throws
		eq(world.actions.execute_single("script_reload", "tap_3"), true)
	end)
end)

helpers.describe("saving then reloading", function()
	it("reloads a moment after the save keystroke, under the parent that asked", function(world)
		eq(world.actions.execute_single("script_save_reload", "keyboard__primary_1"), true)
		eq(world.answer(), true)
		eq(world.calls.keys, { { mods = { "cmd" }, key = "s" } })
		local timer = world.calls.after[1]
		eq({ timer.delay, timer.label, timer.parent }, { 0.3, "script save reload", "shortcut_bindings" })
		eq(world.calls.reload, 0)
		world.calls.hs.reload = function() world.calls.reload = world.calls.reload + 1; throws() end
		eq(world.calls.fire(timer.token), true, "a reload that raises stays in its timer")
		eq(world.calls.reload, 1)
		eq(world.logged("error"), 0)
	end)

	it("does nothing when a pause arrives just before it", function(world)
		local queries = 0
		package.loaded["gestures.engine.actions_aux_owner"].is_paused = function()
			queries = queries + 1
			return queries > 2
		end
		world.actions.execute_single("script_save_reload", "tap_3")
		eq(world.answer(), false)
		eq(#world.calls.after, 0)
		eq(#world.calls.keys, 0)
	end)

	for _, case in ipairs({
		{ "raises", throws }, { "refuses", function() return false, {} end },
		{ "gives no timer", function() return true, nil end },
	}) do
		it("saves nothing when the reload timer " .. case[1], function(world)
			package.loaded["gestures.engine.actions_aux_owner"].prepare_after = case[2]
			world.actions.execute_single("script_save_reload", "tap_3")
			eq(world.answer(), false)
			eq(#world.calls.keys, 0)
			eq(world.logged("error", "timer acquisition failed", case[1] == "raises" and "owner exploded" or ""), 1)
			eq(world.logged("error"), 1)
		end)
	end

	for _, case in ipairs({
		{ "the save keystroke is refused", { key_post_mode = "false" }, "save dispatch failed" },
		{ "the save keystroke raises", { key_post_mode = "throw" }, "save dispatch failed" },
		{ "a pause follows the save keystroke", { pause_on_key = true }, "save dispatch failed" },
		{ "the timer cannot start", { commit_mode = "false" }, "timer commit failed" },
		{ "starting the timer raises", { commit_mode = "throw" }, "timer commit failed" },
	}) do
		it("does not reload when " .. case[1], function(world)
			world.actions.execute_single("script_save_reload", "tap_3")
			eq(world.answer(), false)
			eq(world.calls.rollback, 1)
			eq(world.logged("error", case[3]), 1)
			eq(world.calls.fire(world.calls.after[1].token), false)
			eq(world.calls.reload, 0)
		end, case[2])
	end

	for _, options in ipairs({
		{ key_post_mode = "false", rollback_mode = "false" },
		{ commit_mode = "false", rollback_mode = "false" },
	}) do
		it("names the reload whose timer cannot be taken back after "
			.. (options.commit_mode and "its start" or "the save"), function(world)
			world.actions.execute_single("script_save_reload", "tap_3")
			eq(world.logged("error", "Script save/reload timer rollback remains pending"), 1)
		end, options)
	end
end)

--- Prepares a quit whose coordinator and notifier are recorded.
local function quit_world(world, request)
	local record = { requests = 0, notices = {}, closed = 0 }
	package.loaded["core.lifecycle.engine.shutdown.termination_coordinator"].request_user_exit = function(reason)
		record.requests = record.requests + 1
		record.reason = reason
		return request()
	end
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(text, body, level)
			record.notices[#record.notices + 1] = { text = text, body = body, level = level }
			return true
		end,
	}
	world.calls.hs.closeConsole = function() record.closed = record.closed + 1; throws() end
	world.calls.hs.timer.doAfter = function(delay, callback)
		record.delay, record.fire = delay, callback
		return {}
	end
	return record
end

helpers.describe("quitting the script", function()
	it("closes the console, then asks once after the gesture has returned", function(world)
		local record = quit_world(world, function() return true end)
		eq(world.actions.execute_single("script_quit", "tap_3"), true)
		eq({ record.closed, record.delay, record.requests }, { 1, 0, 0 })
		record.fire()
		record.fire()
		eq({ record.requests, record.reason, #record.notices }, { 1, "script_quit", 0 })
		eq(world.logged("error"), 0)
	end)

	for _, case in ipairs({
		{ "refused", function() return false end, "false" },
		{ "left unanswered", function() end, "nil" },
		{ "raised", throws, "owner exploded" },
	}) do
		it("tells the user that a quit was " .. case[1], function(world)
			local record = quit_world(world, case[2])
			world.actions.execute_single("script_quit", "tap_3")
			record.fire()
			eq(record.notices, { { text = "notify.quit_refused", level = "error" } })
			eq(world.logged("error", "controlled exit was rejected", case[3]), 1)
			eq(world.logged("error"), 1)
			eq(world.logged("warn", "Quit was refused"), 1)
		end)
	end
end)

helpers.describe("a quit that cannot be told or scheduled", function()
	it("warns when the notice of a refused quit is not shown", function(world)
		local record = quit_world(world, function() return false end)
		package.loaded["core.ui.engine.notifications"].notify = function() return false end
		world.actions.execute_single("script_quit", "tap_3")
		record.fire()
		eq(world.logged("warn", "Quit refusal notification was not shown"), 1)
	end)

	it("logs what the shared notice reports through each of its ports", function(world)
		local record = quit_world(world, function() return false end)
		package.loaded["menu.engine.feature_notice"] = { quit_refused = function(ports)
			ports.info("told %s", "calmly")
			ports.warn("told %s", "loudly")
		end }
		world.actions.execute_single("script_quit", "tap_3")
		record.fire()
		eq({ world.logged("info", "told calmly"), world.logged("warn", "told loudly") }, { 1, 1 })
	end)

	it("logs a refusal it could not tell", function(world)
		local record = quit_world(world, function() return false end)
		package.loaded["core.ui.engine.notifications"].notify = nil
		package.loaded["core.i18n.engine.i18n"].get = throws
		world.actions.execute_single("script_quit", "tap_3")
		record.fire()
		eq(world.logged("error", "refused Quit notice failed", "owner exploded"), 1)
	end)

	for _, case in ipairs({
		{ "raises", throws, "owner exploded" }, { "gives nothing", function() end, "nil" },
		{ "answers false", function() return false end, "false" },
		{ "fires at once and gives nothing", function(_, callback) callback() end, "nil" },
	}) do
		it("still asks, once, when the timer " .. case[1], function(world)
			local record = quit_world(world, function() return true end)
			world.calls.hs.timer.doAfter = case[2]
			eq(world.actions.execute_single("script_quit", "tap_3"), true)
			eq(record.requests, 1)
			eq(world.logged("error", "could not schedule controlled exit", case[3]), 1)
		end)
	end
end)

helpers.describe("opening the console", function()
	it("opens the console window and answers for it", function(world)
		local opened = 0
		package.loaded["diagnostics.ui.console_window"] = { open = function() opened = opened + 1; return "shown" end }
		eq(world.actions.execute_single("open_console", "tap_3"), true)
		eq(opened, 1)
		eq(world.answer(), "shown")
	end)
end)

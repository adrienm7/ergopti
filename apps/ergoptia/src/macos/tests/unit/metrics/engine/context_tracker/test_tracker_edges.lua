--- tests/unit/metrics/engine/context_tracker/test_tracker_edges.lua

--- What the tracker records and reports around focus changes, resume and the
--- teardown of an Accessibility observer that refuses.
local helpers = require("tests.helpers")
local Fixture = require("tests.support.metrics.context_tracker_fixture")

--- Runs a scenario whose log lines are recorded in `world.lines`.
local function with_log(scenario)
	Fixture.with_tracker(function(world, tracker)
		local logger = package.loaded["core.logger.engine.logger"]
		world.lines = {}
		for _, level in ipairs({ "debug", "info", "warn", "error" }) do
			logger[level] = function(_, message, ...)
				world.lines[#world.lines + 1] = level .. ": " .. string.format(message, ...)
			end
		end
		function world.logged(fragment)
			return table.concat(world.lines, "\n"):find(fragment, 1, true) ~= nil
		end
		scenario(world, tracker)
	end)
end

--- A focused window carrying one title.
local function window(title)
	return { title = function() return title end, isFullScreen = function() return false end,
		application = function() end }
end

helpers.describe("context tracker observer teardown", function()
	helpers.it("watches focus changes of the whole application", function()
		with_log(function(world)
			helpers.assert_eq(world.attach(Fixture.text_field("a")), true)
			helpers.assert_eq(world.observer.watched[world.app_element], "AXFocusedUIElementChanged")
		end)
	end)

	helpers.it("ignores notifications from an observer whose stop was refused", function()
		with_log(function(world, tracker)
			local field = Fixture.text_field("a")
			world.attach(field)
			world.observer.stop = function() return false end
			helpers.assert_eq(tracker.update_ax_observer(42), false)
			helpers.assert_true(world.logged("Previous accessibility observer stop failed"),
				table.concat(world.lines, "\n"))
			world.notify(Fixture.password_field(), "AXFocusedUIElementChanged")
			helpers.assert_eq(world.state.is_secure_field, false)
		end)
	end)

	helpers.it("reports no pending cleanup when a refused setup stops cleanly", function()
		with_log(function(world)
			world.observer.addWatcher = function() return false end
			helpers.assert_eq(world.attach(Fixture.text_field("a")), false)
			helpers.assert_true(world.observer.stopped)
			helpers.assert_eq(world.logged("cleanup remains pending"), false)
		end)
	end)

	helpers.it("logs when a password field suppresses logging", function()
		with_log(function(world)
			world.attach(Fixture.password_field())
			helpers.assert_true(world.logged("Secure text field detected"), table.concat(world.lines, "\n"))
		end)
	end)
end)

helpers.describe("context tracker foreground changes", function()
	helpers.it("ends the typing burst and settles modifiers on an application switch", function()
		with_log(function(world)
			local breaks = 0
			package.loaded["metrics.engine.wpm.activity"] = {
				record_break = function() breaks = breaks + 1 end }
			world.activate("Editor", 42)
			world.state.wpm_activity = {}
			local settled = world.settled
			world.activate("Terminal", 43)
			helpers.assert_eq(breaks, 1)
			helpers.assert_true(world.settled > settled)
		end)
	end)

	helpers.it("records the window title when resynchronized while running", function()
		with_log(function(world, tracker)
			world.front, world.window = world.app("Editor"), window("Draft")
			helpers.assert_eq(tracker.resync_context(), true)
			helpers.assert_eq(world.state.active_win_title, "Draft")
			helpers.assert_true(world.logged("Context re-synchronised on resume"))
		end)
	end)

	helpers.it("keeps the window title when a running resync finds no application", function()
		with_log(function(world, tracker)
			world.state.active_win_title = "Draft"
			helpers.assert_eq(tracker.resync_context(), false)
			helpers.assert_eq(world.state.active_win_title, "Draft")
		end)
	end)

	helpers.it("skips and reports the details of a window read that timed out", function()
		with_log(function(world, tracker)
			world.window, world.slow = window("Slow window"), true
			tracker.update_private_status()
			helpers.assert_eq(world.state.active_win_title == "Slow window", false)
			helpers.assert_true(world.logged("waited out the Accessibility timeout"),
				table.concat(world.lines, "\n"))
		end)
	end)

	helpers.it("warns when initialized twice with the same ports", function()
		with_log(function(world, tracker)
			local paused, settle = function() return false end, function() return true end
			package.loaded["metrics.engine.context_tracker"] = nil
			local fresh = require("metrics.engine.context_tracker")
			helpers.assert_eq(fresh.init(world.state, world.manager, paused, settle), true)
			helpers.assert_eq(fresh.init(world.state, world.manager, paused, settle), true)
			helpers.assert_true(world.logged("called more than once"), table.concat(world.lines, "\n"))
		end)
	end)

	helpers.it("says why a call made before initialization was ignored", function()
		with_log(function(world)
			package.loaded["metrics.engine.context_tracker"] = nil
			local fresh = require("metrics.engine.context_tracker")
			helpers.assert_eq(fresh.update_ax_observer(42), false)
			helpers.assert_true(world.logged("dependencies not initialized"), table.concat(world.lines, "\n"))
		end)
	end)
end)

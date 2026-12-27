--- tests/unit/shortcuts/engine/mouse_and_pixel/test_pixel_release_races.lua

--- ==============================================================================
--- MODULE: Pixel Capture Release Races
--- DESCRIPTION:
--- A capture replaced or ended inside a native call starts nothing further, and a
--- lifecycle boundary reports only what it saw.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.pixel_capture_fixture")

--- Runs one action the first time a log line of this level contains the fragment.
local function once_logged(level, fragment, action)
	local logger = package.loaded["core.logger.engine.logger"]
	local record = logger[level]
	local done = false
	logger[level] = function(tag, format, ...)
		record(tag, format, ...)
		if not done and string.format(format, ...):find(fragment, 1, true) then
			done = true
			action()
		end
	end
end

helpers.describe("pixel capture overtaken within one call", function()
	helpers.it("starts nothing for a read replaced while its interpreter is found", function()
		F.with_pixel(function(fx)
			local nested
			fx.on_resolve = function()
				fx.on_resolve = nil
				nested = fx.subject.interactive_screenshot()
			end
			helpers.assert_eq(fx.subject.copy_pixel_color(), false)
			helpers.assert_eq(nested, true)
			helpers.assert_eq({ #fx.created, #fx.tasks }, { 1, 1 })
			helpers.assert_eq(fx.tasks[1].label, "Interactive screenshot")
		end)
	end)

	helpers.it("releases a result already received when a pause lands in the running probe", function()
		F.with_pixel(function(fx)
			local second
			fx.on_native = function(task)
				task.on_start = function()
					task.deliver(0, "", "")
					fx.subject.pause_pixel_actions()
				end
				task.probe = function()
					task.probe = nil
					second = fx.subject.pause_pixel_actions()
					return false
				end
				return task
			end
			helpers.assert_eq(fx.subject.copy_pixel_color(), false)
			helpers.assert_eq(second, true)
			helpers.assert_eq(fx.subject.has_pending_pixel_action(), false)
			helpers.assert_eq(fx.removed, fx.created)
		end)
	end)

	helpers.it("does not announce a second cancellation after a refused resume", function()
		F.with_pixel(function(fx)
			fx.subject.copy_pixel_color()
			fx.tasks[1].terminate_result = false
			helpers.assert_eq(fx.subject.resume_pixel_actions(), false)
			helpers.assert_eq(fx.subject.pause_pixel_actions(), false)
			helpers.assert_eq(fx.count("warn", "Pixel color read cancel"), 0)
		end)
	end)

	for _, case in ipairs({
		{ name = "a refused termination", level = "error", log = "after termination refusal",
			change = function(task) task.terminate_result = false end },
		{ name = "a missing terminate", level = "error", log = "native method unavailable",
			change = function(task) task.terminate = false end },
		{ name = "a pending termination", level = "debug", log = "termination accepted",
			change = function() end },
	}) do
		helpers.it("does not report the pause settled after " .. case.name, function()
			F.with_pixel(function(fx)
				fx.subject.copy_pixel_color()
				local task = fx.tasks[1]
				case.change(task)
				once_logged(case.level, case.log, function() task.deliver(-15, "", "") end)
				helpers.assert_eq(fx.subject.pause_pixel_actions(), false)
				helpers.assert_eq(fx.subject.has_pending_pixel_action(), false)
				helpers.assert_eq(fx.subject.pause_pixel_actions(), true)
			end)
		end)
	end
end)

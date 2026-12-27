--- tests/unit/shortcuts/engine/mouse_and_pixel/test_w5_pixel_untrusted_answers.lua

--- ==============================================================================
--- MODULE: Pixel Capture Untrusted Native Answers
--- DESCRIPTION:
--- An unreadable running state keeps the task owned, a transient cleanup refusal
--- is retried, and a finished or superseded result is not kept alive.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.pixel_capture_fixture")
local once_logged = require("tests.support.shortcuts.log_reentry_fixture").once_logged

--- Delivers one result and returns a probe telling whether its output survives.
local function deliver_watched(task)
	local weak = setmetatable({ {} }, { __mode = "v" })
	task.deliver(0, weak[1], "")
	return function()
		collectgarbage()
		collectgarbage()
		return weak[1] ~= nil
	end
end

helpers.describe("pixel capture unreadable running state", function()
	for _, case in ipairs({
		{ name = "a running probe that is not a function", setup = function(task)
			task.isRunning = setmetatable({}, { __call = function() return false end })
		end },
		{ name = "a running probe raising false", setup = function(task)
			task.probe = function() error(false) end
		end },
	}) do
		helpers.it("keeps a refused task owned behind " .. case.name, function()
			F.with_pixel(function(fx)
				fx.on_native = function(task)
					task.start_result = false
					case.setup(task)
					return task
				end
				helpers.assert_eq(fx.subject.interactive_screenshot(), false)
				helpers.assert_eq(fx.tasks[1].terminations, 1)
				helpers.assert_eq(fx.subject.has_pending_pixel_action(), true)
			end)
		end)
	end
end)

helpers.describe("pixel capture cleanup", function()
	helpers.it("retries a removal refused once while a paused start is rolled back", function()
		F.with_pixel(function(fx)
			local refusals = 1
			fx.on_remove = function()
				refusals = refusals - 1
				return refusals < 0
			end
			fx.on_native = function(task)
				task.on_start = function() fx.subject.pause_pixel_actions() end
				task.probe = function() return false end
				return task
			end
			helpers.assert_eq(fx.subject.interactive_screenshot(), false)
			helpers.assert_eq(fx.subject.has_pending_pixel_action(), false)
		end)
	end)

	helpers.it("removes the capture file under whatever name the file port gave it", function()
		F.with_pixel(function(fx)
			fx.on_create = function() return "mutated" end
			helpers.assert_eq(fx.subject.interactive_screenshot(), true)
			fx.tasks[1].deliver(0, "", "")
			helpers.assert_eq(fx.removed, { "mutated" })
		end)
	end)

	helpers.it("announces no cancellation for an extractor that was never built", function()
		F.with_pixel(function(fx)
			helpers.assert_eq(fx.subject.copy_pixel_color(), true)
			fx.on_native = function() return nil end
			once_logged("error", "task construction failed", fx.subject.pause_pixel_actions)
			fx.tasks[1].deliver(0, "", "")
			helpers.assert_eq(fx.subject.is_pixel_actions_paused(), true)
			helpers.assert_eq(fx.count("warn", "cancelled by"), 0)
		end)
	end)
end)

helpers.describe("pixel capture drops the output it has finished with", function()
	helpers.it("after delivering it", function()
		F.with_pixel(function(fx)
			fx.subject.interactive_screenshot()
			helpers.assert_eq(deliver_watched(fx.tasks[1])(), false)
		end)
	end)

	for _, case in ipairs({
		{ name = "after a start superseded by a pause", running = false,
			during = function(fx) fx.subject.pause_pixel_actions() end },
		{ name = "after a refused start", running = false, start_result = false },
		{ name = "while a superseded task still has to end", running = true,
			during = function(fx) fx.subject.pause_pixel_actions() end },
	}) do
		helpers.it(case.name, function()
			F.with_pixel(function(fx)
				local survives
				fx.on_native = function(task)
					task.start_result = case.start_result ~= false
					task.probe = function() return case.running end
					task.on_start = function()
						survives = deliver_watched(task)
						if case.during then case.during(fx) end
					end
					return task
				end
				helpers.assert_eq(fx.subject.interactive_screenshot(), false)
				helpers.assert_eq(survives(), false)
			end)
		end)
	end
end)

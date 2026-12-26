--- tests/unit/shortcuts/engine/mouse_and_pixel/test_spotlight_watcher.lua

--- ==============================================================================
--- MODULE: Mouse Spotlight Watcher and Reentrancy
--- DESCRIPTION:
--- The move watcher is optional: without one the overlay ends on its timeout. A
--- pause landing inside a native call leaves no overlay and no live watcher.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.mouse_display_fixture")

--- Shows a spotlight and lets the grace timer arm the watcher.
local function arm(fx)
	helpers.assert_eq(fx.subject.spotlight_mouse(), true)
	fx.timers[1].callback()
end

--- Pauses once from inside a native boundary and records the nested verdict.
local function pauser(fx, seen)
	return function() seen.pause = fx.subject.pause_mouse_actions() end
end

helpers.describe("spotlight move watcher", function()
	for _, case in ipairs({
		{ name = "cannot be built", answer = function() error("tap refused") end },
		{ name = "is nil", answer = function() return nil end },
		{ name = "is false", answer = function() return false end },
	}) do
		helpers.it("leaves the overlay to its timeout when it " .. case.name, function()
			F.with_mouse(function(fx)
				fx.on_tap = case.answer
				arm(fx)
				helpers.assert_true(fx.logged("warn", "could not create move watcher"))
				helpers.assert_eq(fx.canvases[1].shown, true)
				fx.timers[2].callback()
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "has no start", log = "mouse eventtap has no start method",
			setup = function(tap) tap.start = false end },
		{ name = "has no state probe", log = "move watcher start refused",
			detail = "mouse eventtap has no state probe",
			setup = function(tap) tap.isEnabled = false end },
		{ name = "answers nil to start", log = "move watcher start refused",
			setup = function(tap)
				tap.start_result = nil
				tap.isEnabled = function() return tap.stops == 0 end
			end },
		{ name = "answers false to start", log = "move watcher start refused",
			setup = function(tap)
				tap.start_result = false
				tap.isEnabled = function() return tap.stops == 0 end
			end },
		{ name = "stays disabled", log = "move watcher start refused",
			setup = function(tap) tap.isEnabled = function() return false end end },
	}) do
		helpers.it("dismisses the overlay when the watcher " .. case.name, function()
			F.with_mouse(function(fx)
				fx.on_tap = function(tap)
					case.setup(tap)
					return tap
				end
				arm(fx)
				helpers.assert_true(fx.logged("error", case.log, case.detail or case.log), case.log)
				helpers.assert_eq(fx.canvases[1].shown, false)
			end)
		end)
	end

	helpers.it("names the start rollback that could not release the overlay", function()
		F.with_mouse(function(fx)
			fx.on_tap = function(tap)
				tap.isEnabled = function() return false end
				fx.canvases[1].delete_result = false
				return tap
			end
			arm(fx)
			helpers.assert_true(fx.logged("error", "spotlight eventtap start rollback",
				"retained spotlight canvas"))
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), true)
		end)
	end)
end)

helpers.describe("spotlight move watcher, part 2", function()
	for _, case in ipairs({
		{ name = "a stop answering false", log = "retained the exact spotlight eventtap",
			detail = "eventtap — false.",
			setup = function(tap) tap.stop_result, tap.enabled = false, false end },
		{ name = "a stop answering nil", log = "retained the exact spotlight eventtap",
			setup = function(tap) tap.stop_result, tap.enabled = nil, false end },
		{ name = "a raising stop", log = "tap stop exploded",
			setup = function(tap) tap.stop_result = "throw" end },
		{ name = "a watcher still enabled", log = "retained the exact spotlight eventtap",
			setup = function(tap) tap.stays_enabled = true end },
		{ name = "a watcher without stop", log = "mouse eventtap has no stop method",
			setup = function(tap) tap.stop = false end },
		{ name = "a watcher that lost its probe", log = "mouse eventtap has no state probe",
			setup = function(tap) tap.isEnabled = false end },
	}) do
		helpers.it("keeps " .. case.name .. " owned", function()
			F.with_mouse(function(fx)
				arm(fx)
				case.setup(fx.taps[1])
				helpers.assert_eq(fx.subject.pause_mouse_actions(), false)
				helpers.assert_true(fx.logged("error", case.log, case.detail or case.log), case.log)
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), true)
				helpers.assert_eq(fx.canvases[1].shown, false)
			end)
		end)
	end
end)

helpers.describe("pause landing inside a spotlight native call", function()
	helpers.it("draws nothing when it lands while the cursor is read", function()
		F.with_mouse(function(fx)
			local seen = {}
			fx.cursor = setmetatable({}, { __index = function()
				pauser(fx, seen)()
				return 40
			end })
			helpers.assert_eq(fx.subject.spotlight_mouse(), false)
			helpers.assert_eq(#fx.canvases, 0)
			helpers.assert_true(not fx.logged("debug", "spotlight shown"))
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
			local dismissals = 0
			for _, line in ipairs(fx.logs) do
				if line:find("spotlight dismissed", 1, true) then dismissals = dismissals + 1 end
			end
			helpers.assert_eq(dismissals, 1, "the pause already dismissed it")
		end)
	end)

	helpers.it("draws no overlay on a lone screen paused while its canvas is built", function()
		F.with_mouse(function(fx)
			fx.screens = { fx.screens[1] }
			fx.on_canvas = function() fx.subject.pause_mouse_actions() end
			helpers.assert_eq(fx.subject.spotlight_mouse(), false)
			helpers.assert_true(not fx.logged("debug", "spotlight shown"))
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
		end)
	end)

	for _, stage in ipairs({ "construction", "element", "level", "show" }) do
		helpers.it("releases a canvas paused during its " .. stage, function()
			F.with_mouse(function(fx)
				local seen = {}
				fx.on_canvas = function(canvas)
					local pause = pauser(fx, seen)
					if stage == "construction" then
						pause()
					elseif stage == "element" then
						setmetatable(canvas, { __newindex = function(self, key, value)
							rawset(self, key, value)
							if key == 1 then pause() end
						end })
					else
						canvas["on_" .. stage] = pause
					end
				end
				helpers.assert_eq(fx.subject.spotlight_mouse(), false)
				helpers.assert_eq(seen.pause, false, "a canvas in flight is not settled")
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
				local canvas = fx.canvases[1]
				helpers.assert_eq(canvas.shown, false)
				helpers.assert_eq(#fx.canvases, 1, "no further screen is drawn")
				helpers.assert_true(not fx.logged("debug", "spotlight shown"))
				if stage == "construction" then
					helpers.assert_eq(canvas[1], nil)
					helpers.assert_true(not fx.logged("error", "failed to show"))
				else
					helpers.assert_true(stage == "show" or canvas.show_result == true)
					helpers.assert_true(fx.logged("error", "failed to show circle canvas"))
				end
				if stage == "element" then helpers.assert_eq(canvas.level_given, nil) end
			end)
		end)
	end
end)

helpers.describe("pause landing inside a spotlight native call, part 2", function()
	for _, case in ipairs({
		{ name = "a watcher that fails to build", fail = true },
		{ name = "a built watcher", fail = false },
	}) do
		helpers.it("settles a pause during the construction of " .. case.name, function()
			F.with_mouse(function(fx)
				local seen = {}
				fx.on_tap = function(tap)
					pauser(fx, seen)()
					if case.fail then return nil end
					return tap
				end
				arm(fx)
				helpers.assert_eq(seen.pause, false)
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
				helpers.assert_eq(fx.taps[1].starts, 0, "a revoked watcher never starts")
				helpers.assert_eq(fx.canvases[1].shown, false)
			end)
		end)

		helpers.it("names the rollback that retained a canvas after " .. case.name, function()
			F.with_mouse(function(fx)
				fx.on_tap = function(tap)
					fx.canvases[1].delete_result = false
					pauser(fx, {})()
					for index = #fx.logs, 1, -1 do fx.logs[index] = nil end
					if case.fail then return nil end
					return tap
				end
				arm(fx)
				helpers.assert_true(fx.logged("error",
					case.fail and "spotlight eventtap construction rollback"
						or "spotlight eventtap pre-start rollback",
					"retained spotlight canvas"))
			end)
		end)
	end

	helpers.it("arms no timer when it lands while the screens are listed", function()
		F.with_mouse(function(fx)
			local listed = { fx.screens[1] }
			local screens = setmetatable({}, { __index = function(_, index)
				if index == 1 then fx.subject.pause_mouse_actions() end
				return listed[index]
			end })
			fx.screens = screens
			helpers.assert_eq(fx.subject.spotlight_mouse(), false)
			helpers.assert_eq(#fx.timers, 0)
			helpers.assert_eq(fx.spoken, {})
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
		end)
	end)

	helpers.it("refuses a second overlay asked while the first canvas is being built", function()
		F.with_mouse(function(fx)
			local nested
			fx.on_canvas = function()
				fx.on_canvas = nil
				nested = fx.subject.spotlight_mouse()
			end
			helpers.assert_eq(fx.subject.spotlight_mouse(), false, "the replaced request is revoked")
			helpers.assert_eq(nested, false, "a canvas in flight cannot be replaced")
			helpers.assert_true(fx.logged("error", "spotlight replacement left exact spotlight cleanup debt"))
			helpers.assert_eq(#fx.canvases, 1)
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
		end)
	end)
end)

helpers.describe("pause landing inside a spotlight native call, part 3", function()
	helpers.it("deletes each canvas once when a pause lands inside a delete", function()
		F.with_mouse(function(fx)
			helpers.assert_eq(fx.subject.spotlight_mouse(), true)
			local reentered = false
			for _, canvas in ipairs(fx.canvases) do
				local native = canvas.delete
				canvas.delete = function(self)
					if not reentered then
						reentered = true
						fx.subject.pause_mouse_actions()
					end
					return native(self)
				end
			end
			fx.timers[2].callback()
			helpers.assert_eq(fx.canvases[1].deleted + fx.canvases[2].deleted, 3)
			helpers.assert_true(not fx.logged("error", "cleanup debt"))
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
		end)
	end)

	helpers.it("cannot settle while the watcher is starting, then releases it", function()
		F.with_mouse(function(fx)
			local seen = {}
			fx.on_tap = function(tap)
				tap.on_start = pauser(fx, seen)
				return tap
			end
			arm(fx)
			helpers.assert_eq(seen.pause, false)
			helpers.assert_eq(fx.taps[1].enabled, false)
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
		end)
	end)
end)

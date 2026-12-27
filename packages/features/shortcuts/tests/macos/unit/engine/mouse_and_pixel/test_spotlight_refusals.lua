--- tests/unit/shortcuts/engine/mouse_and_pixel/test_spotlight_refusals.lua

--- ==============================================================================
--- MODULE: Mouse Spotlight Native Refusals
--- DESCRIPTION:
--- A canvas, timer or watcher the system refuses leaves no half overlay behind,
--- and one it refuses to release stays owned until it is really gone.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.mouse_display_fixture")

--- Applies a change to the canvas built at one position.
local function canvas_at(position, change)
	return function(fx)
		fx.on_canvas = function(canvas, index)
			if index == position then return change(canvas, fx) end
		end
	end
end

--- Asserts that nothing of a refused overlay survives.
local function assert_clean(fx)
	helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
	for _, canvas in ipairs(fx.canvases) do helpers.assert_eq(canvas.shown, false) end
	helpers.assert_eq(fx.spoken, {})
end

helpers.describe("spotlight construction refusals", function()
	for _, case in ipairs({
		{ name = "an unreadable cursor", log = "failed to read mouse position",
			setup = function(fx) fx.cursor = "throw" end },
		{ name = "a missing cursor", log = "failed to read mouse position",
			setup = function(fx) fx.cursor = false end },
		{ name = "a cursor without x", log = "failed to read mouse position",
			setup = function(fx) fx.cursor = { y = 1 } end },
		{ name = "a cursor without y", log = "failed to read mouse position",
			setup = function(fx) fx.cursor = { x = 1 } end },
		{ name = "a raising canvas constructor", log = "failed to create circle canvas",
			setup = canvas_at(1, function() return "throw" end) },
		{ name = "no canvas", log = "failed to create circle canvas",
			setup = canvas_at(1, function() return "nil" end) },
		{ name = "a false canvas", log = "failed to create circle canvas",
			setup = canvas_at(1, function() return false end) },
		{ name = "a raising screen list", log = "failed to enumerate screens",
			setup = function(fx) fx.screens = "throw" end },
		{ name = "a non-table screen list", log = "failed to enumerate screens",
			setup = function(fx) fx.screens = false end },
		{ name = "a raising cross frame", log = "could not read a cross screen frame",
			setup = function(fx) fx.screens[2].frame = function() error("unplugged") end end },
		{ name = "a missing cross frame", log = "could not read a cross screen frame",
			setup = function(fx) fx.screens[2].frame = function() return nil end end },
		{ name = "a canvas without visibility probe", log = "show circle canvas",
			detail = "canvas has no visibility probe",
			setup = canvas_at(1, function(canvas) canvas.isShowing = false end) },
		{ name = "a canvas that answers a truthy visibility", log = "failed to show circle canvas",
			setup = canvas_at(1, function(canvas)
				canvas.isShowing = function(self) return self.deleted == 0 and "yes" end
			end) },
		{ name = "a canvas that stays hidden", log = "failed to show cross canvas",
			setup = canvas_at(2, function(canvas) canvas.showing = false end) },
	}) do
		helpers.it("draws nothing lasting with " .. case.name, function()
			F.with_mouse(function(fx)
				case.setup(fx)
				local accepted = fx.subject.spotlight_mouse()
				helpers.assert_eq(accepted, false)
				helpers.assert_true(fx.logged("error", case.log, case.detail or case.log), case.log)
				if fx.canvases[1] and not fx.canvases[1].isShowing then
					helpers.assert_eq(fx.subject.has_pending_mouse_action(), true)
				else
					assert_clean(fx)
				end
			end)
		end)
	end

	for _, refusal in ipairs({ "nil", "false" }) do
		for _, stage in ipairs({ "level", "show" }) do
			helpers.it("stops at a " .. stage .. " answering " .. refusal, function()
				F.with_mouse(function(fx)
					local shows = 0
					canvas_at(1, function(canvas)
						if refusal == "false" then canvas[stage .. "_result"] = false
						else canvas[stage .. "_result"] = nil end
						canvas.on_show = function() shows = shows + 1 end
						-- A system that already shows the canvas must not hide the refusal.
						canvas.showing = nil
						canvas.isShowing = function(self) return self.deleted == 0 end
					end)(fx)
					helpers.assert_eq(fx.subject.spotlight_mouse(), false)
					helpers.assert_eq(shows, stage == "level" and 0 or 1)
					helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
				end)
			end)
		end
	end
end)

helpers.describe("spotlight rollback keeps what it could not release", function()
	for _, case in ipairs({
		{ boundary = "spotlight circle rollback",
			setup = function(_, canvas) canvas.showing = false end },
		{ boundary = "spotlight screen inventory rollback",
			setup = function(fx) fx.screens = "throw" end },
		{ boundary = "spotlight screen identity rollback",
			setup = function(fx) fx.screens[2].id = function() error("no id") end end },
		{ boundary = "spotlight cross rollback",
			setup = function(fx) fx.screens[2].frame = function() error("unplugged") end end },
		{ boundary = "spotlight arm rollback", timer = 1 },
		{ boundary = "spotlight timeout rollback", timer = 2 },
	}) do
		helpers.it("names the " .. case.boundary .. " and refuses successors", function()
			F.with_mouse(function(fx)
				canvas_at(1, function(canvas)
					canvas.delete_result = false
					if case.setup then case.setup(fx, canvas) end
				end)(fx)
				fx.on_timer = function(handle, index)
					if index == case.timer then handle.committed = false end
				end
				helpers.assert_eq(fx.subject.spotlight_mouse(), false)
				-- The circle case reports the canvas as hidden, which a refused delete keeps owned.
				helpers.assert_true(fx.logged("error", case.boundary, "retained spotlight canvas 'circle'"))
				helpers.assert_true(fx.logged("error", case.boundary, "left exact spotlight cleanup debt"))
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), true)
				helpers.assert_eq(fx.subject.lock_screen(), false)
				fx.canvases[1].delete_result, fx.canvases[1].showing = nil, nil
				helpers.assert_eq(fx.subject.resume_mouse_actions(), true)
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
				helpers.assert_eq(fx.subject.lock_screen(), true)
			end)
		end)
	end

	for _, case in ipairs({
		{ boundary = "spotlight replacement", end_with = function(fx)
			helpers.assert_eq(fx.subject.spotlight_mouse(), false)
			helpers.assert_eq(#fx.canvases, 2, "no second overlay over the retained one")
		end },
		{ boundary = "spotlight timeout", end_with = function(fx) fx.timers[2].callback() end },
	}) do
		helpers.it("retains a canvas at the " .. case.boundary, function()
			F.with_mouse(function(fx)
				fx.subject.spotlight_mouse()
				fx.canvases[1].delete_result = false
				case.end_with(fx)
				helpers.assert_true(fx.logged("error", case.boundary, "retained spotlight canvas 'circle'"))
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), true)
				helpers.assert_eq(fx.subject.lock_screen(), false, "retained debt closes admission")
			end)
		end)
	end
end)

helpers.describe("spotlight rollback keeps what it could not release, part 2", function()
	for _, case in ipairs({
		{ name = "a refused delete of a hidden canvas", log = "retained spotlight canvas",
			setup = function(canvas) canvas.delete_result, canvas.showing = false, false end },
		{ name = "a raising delete", log = "delete exploded",
			setup = function(canvas) canvas.delete_result = "throw" end },
		{ name = "a canvas still showing after delete", log = "retained spotlight canvas",
			setup = function(canvas) canvas.stays_visible = true end },
		{ name = "a canvas without delete", log = "canvas has no delete method",
			setup = function(canvas) canvas.delete = false end },
		{ name = "a canvas that lost its probe", log = "canvas has no visibility probe",
			setup = function(canvas) canvas.isShowing = false end },
	}) do
		helpers.it("keeps " .. case.name .. " owned", function()
			F.with_mouse(function(fx)
				fx.subject.spotlight_mouse()
				case.setup(fx.canvases[2])
				helpers.assert_eq(fx.subject.pause_mouse_actions(), false)
				helpers.assert_true(fx.logged("error", case.log), case.log)
				helpers.assert_eq(fx.canvases[1].shown, false, "the sibling is still released")
			end)
		end)
	end
end)

helpers.describe("spotlight timers", function()
	for _, case in ipairs({
		{ name = "raises", setup = function(handle) handle.after_result = "throw" end,
			answered = "timer acquisition exploded" },
		{ name = "returns no handle", setup = function(handle) handle.no_handle = true end },
		{ name = "is not committed", setup = function(handle) handle.committed = false end, cancels = 1,
			answered = "refused — false." },
		{ name = "answers a truthy commit", setup = function(handle) handle.committed = 1 end, cancels = 1,
			answered = "— 1." },
	}) do
		for index, label in ipairs({ "Spotlight arm", "Spotlight timeout" }) do
			helpers.it("rolls back when the " .. label .. " timer " .. case.name, function()
				F.with_mouse(function(fx)
					fx.on_timer = function(handle, position)
						if position == index then case.setup(handle) end
					end
					helpers.assert_eq(fx.subject.spotlight_mouse(), false)
					helpers.assert_true(fx.logged("error", label .. " timer acquisition refused", case.answered))
					helpers.assert_eq(fx.timers[index].cancels, case.cancels or 0)
					assert_clean(fx)
				end)
			end)
		end
	end

	helpers.it("retries the cancel of a refused timer before giving it up", function()
		F.with_mouse(function(fx)
			fx.on_timer = function(handle)
				handle.committed = false
				handle.cancel_result = false
				setmetatable(handle, { __newindex = rawset, __index = function() end })
			end
			local cancels = 0
			package.loaded["core.events.timer_scheduler"].cancel = function()
				cancels = cancels + 1
				return cancels > 1
			end
			helpers.assert_eq(fx.subject.spotlight_mouse(), false)
			helpers.assert_eq(cancels, 2)
			assert_clean(fx)
		end)
	end)

	helpers.it("never runs a refused timer that fires while it is canceled", function()
		F.with_mouse(function(fx)
			fx.on_timer = function(handle) handle.committed = false end
			package.loaded["core.events.timer_scheduler"].cancel = function(handle)
				handle.callback()
				return true
			end
			helpers.assert_eq(fx.subject.spotlight_mouse(), false)
			helpers.assert_eq(#fx.taps, 0)
			assert_clean(fx)
		end)
	end)

	helpers.it("leaves a newer overlay alone when an old timer settles late", function()
		F.with_mouse(function(fx)
			fx.subject.spotlight_mouse()
			local old = fx.timers[1]
			old.cancel_result = false
			helpers.assert_eq(fx.subject.pause_mouse_actions(), false)
			old.cancel_result = true
			helpers.assert_eq(fx.subject.resume_mouse_actions(), true)
			helpers.assert_eq(fx.subject.spotlight_mouse(), true)
			old.settle()
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), true,
				"the newer overlay keeps its owner")
			helpers.assert_eq(fx.subject.pause_mouse_actions(), true)
		end)
	end)
end)

helpers.describe("spotlight timers, part 2", function()
	helpers.it("cannot settle a pause taken while a timer is being created", function()
		F.with_mouse(function(fx)
			local nested
			fx.on_timer = function() nested = fx.subject.pause_mouse_actions() end
			helpers.assert_eq(fx.subject.spotlight_mouse(), false)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(fx.subject.pause_mouse_actions(), true)
		end)
	end)

	for _, mode in ipairs({ "false", "throw" }) do
		helpers.it("keeps a timer whose cancel answers " .. mode .. " until it settles", function()
			F.with_mouse(function(fx)
				fx.subject.spotlight_mouse()
				local handle = fx.timers[1]
				if mode == "false" then handle.cancel_result = false
				else handle.cancel_result = "throw" end
				helpers.assert_eq(fx.subject.pause_mouse_actions(), false)
				helpers.assert_true(fx.logged("error", "Spotlight arm timer cleanup retained",
					mode == "false" and "— false." or "timer cancel exploded"))
				helpers.assert_eq(fx.subject.pause_mouse_actions(), false)
				helpers.assert_eq(handle.observers, 1, "one settlement observer per handle")
				handle.settle()
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
				helpers.assert_eq(fx.subject.resume_mouse_actions(), true)
			end)
		end)

		helpers.it("asks again for an observer that answered " .. mode, function()
			F.with_mouse(function(fx)
				fx.subject.spotlight_mouse()
				local handle = fx.timers[1]
				handle.cancel_result = false
				if mode == "false" then handle.observe_result = false
				else handle.observe_result = "throw" end
				helpers.assert_eq(fx.subject.pause_mouse_actions(), false)
				helpers.assert_true(fx.logged("error", "timer settlement observer refused",
					mode == "false" and "— false." or "timer observer exploded"))
				handle.observe_result = true
				helpers.assert_eq(fx.subject.pause_mouse_actions(), false)
				helpers.assert_eq(handle.observers, 2)
				handle.settle()
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
			end)
		end)
	end
end)

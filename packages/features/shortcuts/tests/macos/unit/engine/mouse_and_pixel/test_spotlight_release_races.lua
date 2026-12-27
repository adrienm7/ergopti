--- tests/unit/shortcuts/engine/mouse_and_pixel/test_spotlight_release_races.lua

--- ==============================================================================
--- MODULE: Mouse Spotlight Release Races
--- DESCRIPTION:
--- A release that refuses is reported even when the resource is freed during the
--- same call, a late timer runs nothing and a recovery abandons a teleport.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.mouse_display_fixture")

--- Shows a spotlight with its move watcher armed.
local function arm(fx)
	helpers.assert_eq(fx.subject.spotlight_mouse(), true)
	fx.timers[1].callback()
end

--- Counts the log lines that contain a fragment.
local function count(fx, fragment)
	local total = 0
	for _, line in ipairs(fx.logs) do
		if line:find(fragment, 1, true) then total = total + 1 end
	end
	return total
end

--- Makes one native release pause again from inside, then answer a refusal.
local function refuse_after_nested_pause(fx, object, method)
	local native = object[method]
	object[method] = function(self)
		object[method] = native
		fx.subject.pause_mouse_actions()
		return false
	end
end

helpers.describe("spotlight refusals overtaken within one call", function()
	for _, case in ipairs({
		{ name = "a canvas delete", pick = function(fx) return fx.canvases[1], "delete" end },
		{ name = "a watcher stop", pick = function(fx) return fx.taps[1], "stop" end },
	}) do
		helpers.it("reports the refusal of " .. case.name, function()
			F.with_mouse(function(fx)
				arm(fx)
				refuse_after_nested_pause(fx, case.pick(fx))
				helpers.assert_eq(fx.subject.pause_mouse_actions(), false)
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
				helpers.assert_eq(fx.subject.pause_mouse_actions(), true)
			end)
		end)
	end

	for index, label in ipairs({ "arm", "timeout" }) do
		helpers.it("reports a refused " .. label .. " timer cancel that settles at once", function()
			F.with_mouse(function(fx)
				helpers.assert_eq(fx.subject.spotlight_mouse(), true)
				fx.timers[index].cancel_result = false
				package.loaded["core.events.timer_scheduler"].onSettled = function(_, callback)
					callback()
					return true
				end
				helpers.assert_eq(fx.subject.pause_mouse_actions(), false)
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
				helpers.assert_eq(fx.subject.pause_mouse_actions(), true)
			end)
		end)
	end

	helpers.it("is settled when a nested pause already removed the overlay", function()
		F.with_mouse(function(fx)
			helpers.assert_eq(fx.subject.toggle_display_mirror(), true)
			helpers.assert_eq(fx.subject.spotlight_mouse(), true)
			local process = fx.processes[1]
			process.on_terminate = function()
				process.on_terminate = nil
				fx.subject.pause_mouse_actions()
				process.settled = true
				process.settle()
			end
			helpers.assert_eq(fx.subject.pause_mouse_actions(), true)
		end)
	end)
end)

helpers.describe("spotlight late timer and abandoned teleport", function()
	helpers.it("runs nothing for a timer fired while its sibling is canceled", function()
		F.with_mouse(function(fx)
			helpers.assert_eq(fx.subject.spotlight_mouse(), true)
			local scheduler = package.loaded["core.events.timer_scheduler"]
			local cancel = scheduler.cancel
			scheduler.cancel = function(handle)
				if handle == fx.timers[1] then fx.timers[2].callback() end
				return cancel(handle)
			end
			helpers.assert_eq(fx.subject.pause_mouse_actions(), true)
			helpers.assert_eq(count(fx, "spotlight dismissed"), 1)
		end)
	end)

	helpers.it("abandons a teleport crossed by the recovery of a retained overlay", function()
		F.with_mouse(function(fx)
			local frame = fx.screens[2].frame
			local recovered
			fx.screens[2].frame = function()
				fx.screens[2].frame = frame
				fx.on_canvas = function(canvas) canvas.showing, canvas.delete_result = false, false end
				fx.subject.spotlight_mouse()
				fx.on_canvas = nil
				fx.canvases[1].delete_result, fx.canvases[1].showing = nil, nil
				recovered = fx.subject.resume_mouse_actions()
				return frame()
			end
			helpers.assert_eq(fx.subject.teleport_mouse(), false)
			helpers.assert_eq(recovered, true)
			helpers.assert_eq(fx.moves, {})
		end)
	end)
end)

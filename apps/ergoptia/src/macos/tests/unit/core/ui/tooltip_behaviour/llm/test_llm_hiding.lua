--- tests/unit/core/ui/tooltip_behaviour/llm/test_llm_hiding.lua

--- ==============================================================================
--- MODULE: Prediction Tooltip Hiding
--- DESCRIPTION:
--- Proves who may hide the prediction tooltip, what a hide clears, what it answers
--- while the pixels remain, and that every failed drawing cancels and hides.
---
--- WHY:
--- A hide reported too early lets a key act on a tooltip still on screen; one made
--- for a request that lost the surface hides its successor.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_interaction_world")
local Scenarios = require("tests.support.core.ui.tooltip_prediction_scenarios")

local reported = Scenarios.reported
local assert_released = Scenarios.assert_released
local TAPS = 3
local with_shown = Scenarios.with_shown
local with_owner = Scenarios.with_callbacks
local show = Scenarios.show
local THREE = Scenarios.THREE

helpers.describe("prediction tooltip lifecycle: hiding", function()
	helpers.it("clears what it showed once the canvas is hidden", function()
		with_shown(function(owner, world)
			owner.set_enter_validates(true)
			owner.navigate(1)
			local state = world.drawn_state
			helpers.assert_eq(owner.hide(), true)
			helpers.assert_eq({ state.raw_predictions, state.current_index, state.info_bar, state.fixed_width, state.bg_color,
				state.enter_validates, state.navigation_started, state.session_id },
				{ {}, 1, nil, nil, nil, false, false, nil })
			helpers.assert_eq({ owner.is_visible(), owner.get_current_index() }, { false, 1 })
			assert_released(world)
		end)
	end)

	helpers.it("clears the texts and the identity of its request too", function()
		with_owner(function(owner, world)
			owner.show_predictions(THREE, 2, true, "Model", nil, nil, nil, { red = 1 }, "loading", 3, "id")
			local state = world.drawn_state
			owner.hide()
			for _, field in ipairs({ "info_bar", "fixed_width", "bg_color", "loading_text", "session_id" }) do
				helpers.assert_nil(state[field], field)
			end
		end)
	end)

	helpers.it("stays visible, with its predictions, while the canvas is not proven hidden", function()
		for _, answer in ipairs({ false, 1 }) do
			with_shown(function(owner, world)
				world.answers.hide = answer
				helpers.assert_eq(owner.hide(), false)
				helpers.assert_eq({ owner.is_visible(), #world.drawn_state.raw_predictions }, { true, 3 })
				world.answers.hide = nil
				helpers.assert_eq(owner.hide(), true)
			end)
		end
	end)

	helpers.it("writes who asked, how many were shown, and nothing at all on the silent path", function()
		with_shown(function(owner, world)
			local here = debug.getinfo(1, "Sl")
			owner.hide()
			local records = world.logged("debug")
			helpers.assert_eq({ #records, records[1][1] }, { 1, 3 })
			helpers.assert_eq(records[1][2], here.short_src .. ":" .. here.currentline + 1)
		end)
		with_shown(function(owner, world)
			helpers.assert_eq(owner.hide_silent(), true)
			helpers.assert_eq({ #world.logs, owner.is_visible() }, { 0, false })
		end)
	end)

	helpers.it("reports a teardown that raises, except on the silent path", function()
		for _, silent in ipairs({ false, true }) do
			local function hide(owner) if silent then return owner.hide_silent() end; return owner.hide() end
			with_shown(function(owner, world)
				world.hooks.hide = function() error("no canvas") end
				helpers.assert_eq(hide(owner), false)
				helpers.assert_eq(#world.logged("error"), silent and 0 or 1)
				helpers.assert_eq(owner.is_visible(), true)
			end)
			with_shown(function(owner, world)
				-- A tap object that raises on any access defeats the stop loop itself.
				setmetatable(world.taps[1], { __index = function() error("dead tap") end })
				world.taps[1].stop = nil
				helpers.assert_eq(hide(owner), false)
				helpers.assert_eq(#world.logged("error"), silent and 0 or 1)
				helpers.assert_eq(owner.is_visible(), false, "the pixels are hidden all the same")
			end)
		end
	end)
end)

helpers.describe("prediction tooltip lifecycle: hiding (2)", function()
	helpers.it("hide_session hides only for the request that owns the surface", function()
		local function always() return true end
		with_owner(function(owner, world)
			show(owner, "mine")
			world.take()
			for _, refused in ipairs({ { nil, always }, { "mine", nil }, { "mine", "guard" }, { "other", always },
				{ "mine", function() return false end }, { "mine", function() return 1 end }, { "mine", function() error("gone") end } }) do
				helpers.assert_eq(owner.hide_session(refused[1], refused[2]), false)
			end
			helpers.assert_eq({ #world.take(), owner.is_visible(), #world.listening() }, { 0, true, TAPS })
			world.logs = {}
			helpers.assert_eq(owner.hide_session("mine", always), true)
			helpers.assert_eq(#world.logged("debug"), 1, "a session's hide is written like any other")
			helpers.assert_eq({ world.take(), owner.is_visible() }, { { "hide" }, false })
			show(owner)
			helpers.assert_eq(owner.hide_session("other", always), true, "a surface without a session belongs to the request")
		end)
	end)

	helpers.it("hide_session stops as soon as the request loses the surface", function()
		with_owner(function(owner, world)
			show(owner, "mine")
			world.take()
			local live = true
			local stop = world.taps[1].stop
			world.taps[1].stop = function(self) live = false; return stop(self) end
			helpers.assert_eq(owner.hide_session("mine", function() return live end), false)
			helpers.assert_eq(world.take(), {})
			live = true
			World.once(world, "hide", function() live = false end)
			helpers.assert_eq(owner.hide_session("mine", function() return live end), false)
			helpers.assert_eq({ world.take(), owner.is_visible(), world.drawn_state.session_id }, { { "hide" }, true, "mine" })
		end)
	end)

	helpers.it("needs no cancel callback, and hides even when that callback fails", function()
		with_shown(function(owner, world)
			owner.set_cancel_callback(nil)
			world.contexts[1].fn()
			helpers.assert_eq({ world.take(), owner.is_visible() }, { { "hide" }, false })
		end)
		for _, callback in ipairs({ function() error("engine", 0) end, function() return nil end, function() return 1 end }) do
			with_shown(function(owner, world)
				owner.set_cancel_callback(callback)
				world.contexts[1].fn()
				local errors = world.logged("error")
				helpers.assert_eq({ #errors, errors[1][1], owner.is_visible() }, { 1, "Prediction cancel", false })
			end)
		end
	end)
end)

helpers.describe("prediction tooltip lifecycle: a failed drawing", function()
	local failures = {
		{ name = "is refused", reasons = { "prediction render did not commit", "navigation render did not commit" },
			prepare = function(world) world.answers.render = false end },
		{ name = "answers no boolean", reasons = { "prediction render did not commit", "navigation render did not commit" },
			prepare = function(world) world.answers.render = 1 end },
		{ name = "never says it is shown", reasons = { "render did not arm watchers", "render did not arm watchers" },
			prepare = function(world) world.skip_callback = true end },
		{ name = "raises", reasons = { "prediction render failure", "navigation render failure" }, errors = 1,
			prepare = function(world) world.hooks.render = function() error("no canvas") end end },
		{ name = "crashes its watchers", reasons = { "watcher activation crash", "watcher activation crash" }, errors = 1,
			prepare = function(world)
				for _, tap in ipairs(world.taps) do tap.enabled = false end
				hs.eventtap.event = nil
			end },
	}

	for _, case in ipairs(failures) do
		helpers.it("cancels and hides when it " .. case.name, function()
			for index, draw in ipairs({ show, function(owner) return owner.navigate(1) end }) do
				with_shown(function(owner, world)
					case.prepare(world)
					helpers.assert_eq(draw(owner), false)
					helpers.assert_eq(world.take(), { "render", "cancel", "hide" })
					helpers.assert_eq(reported(world, case.reasons[index]), true)
					helpers.assert_eq(#world.logged("error"), case.errors or 0)
					helpers.assert_eq(owner.is_visible(), false)
					assert_released(world)
				end)
			end
		end)
	end

	helpers.it("only hides when it raises after the epoch", function()
		for _, draw in ipairs({ show, function(owner) return owner.navigate(1) end }) do
			with_shown(function(owner, world)
				local open = true
				owner.set_runtime_guard(function() return open end)
				world.hooks.render = function() open = false; error("no canvas") end
				helpers.assert_eq(draw(owner), false)
				helpers.assert_eq(world.take(), { "render", "hide" })
			end)
		end
	end)

	helpers.it("leaves everything to the successor when its request was lost meanwhile", function()
		for _, failure in ipairs({ "none", "refused", "raised" }) do
			with_owner(function(owner, world)
				local live = true
				world.hooks.render = function()
					live = false
					if failure == "raised" then error("no canvas") end
					return failure == "none"
				end
				helpers.assert_eq(show(owner, "id", function() return live end), false)
				helpers.assert_eq(world.take()[2] ~= "cancel", true)
				helpers.assert_eq(#world.take(), 0)
			end)
		end
	end)
end)

return true

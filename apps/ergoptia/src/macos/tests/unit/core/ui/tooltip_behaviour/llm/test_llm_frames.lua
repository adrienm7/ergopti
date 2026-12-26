--- tests/unit/core/ui/tooltip_behaviour/llm/test_llm_frames.lua

--- ==============================================================================
--- MODULE: Prediction Tooltip Frames
--- DESCRIPTION:
--- Proves what the next frame of a streaming request keeps from the previous one,
--- what a new request starts from, and that a lost request draws nothing.
---
--- WHY:
--- A frame arrives between two keys of the user. One that resets the row undoes a
--- key already pressed; one that keeps it for another request accepts a wrong text.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_interaction_world")
local Scenarios = require("tests.support.core.ui.tooltip_prediction_scenarios")

local with_owner = Scenarios.with_owner
local accepted = Scenarios.accepted
local show = Scenarios.paint

local THREE = { { nw = "a" }, { nw = "b" }, { nw = "c" } }

helpers.describe("prediction tooltip blocks: one request's frames", function()
	helpers.it("a new request starts from its own row, untouched by the user", function()
		with_owner(function(owner, world)
			show(owner, THREE, { index = 2, session = "one", tint = { red = 1 }, loading = "wait", indent = 3 })
			local state = world.drawn_state
			helpers.assert_eq({ state.current_index, state.session_id, state.bg_color, state.loading_text, state.indent,
				state.reserved_count, state.shortcut_mod, state.nav_mods }, { 2, "one", { red = 1 }, "wait", 3, 3, "alt", {} })
			owner.set_enter_validates(true)
			owner.navigate(1)
			for _, session in ipairs({ "two", false }) do
				show(owner, THREE, { session = session or nil })
				helpers.assert_eq({ state.current_index, state.navigation_started, state.enter_validates }, { 1, false, false })
				owner.set_enter_validates(true)
				owner.navigate(1)
			end
			show(owner, THREE, { tint = "red" })
			helpers.assert_nil(state.bg_color)
			world.config.settings.colorization_enabled = false
			show(owner, THREE, { tint = { red = 1 } })
			helpers.assert_nil(state.bg_color)
		end)
	end)

	helpers.it("the next frame of a request keeps the user's row and settings, within what it has", function()
		with_owner(function(owner, world)
			show(owner, THREE, { session = "one" })
			owner.set_enter_validates(true)
			owner.navigate(-1)
			local state = world.drawn_state
			show(owner, THREE, { session = "one", index = 1 })
			helpers.assert_eq({ state.current_index, state.navigation_started, state.enter_validates }, { 3, true, true })
			show(owner, { { nw = "a" }, { nw = "b" } }, { session = "one", index = 1 })
			helpers.assert_eq(state.current_index, 2)
			show(owner, {}, { session = "one", index = 2, reserved = 3 })
			helpers.assert_eq(state.current_index, 1)
			state.current_index = 0
			show(owner, THREE, { session = "one", index = 2 })
			helpers.assert_eq(state.current_index, 1)
		end)
	end)

	helpers.it("a request shown again after a hide starts afresh", function()
		with_owner(function(owner, world)
			show(owner, THREE, { session = "one" })
			owner.navigate(1)
			owner.hide()
			show(owner, THREE, { session = "one", index = 3 })
			helpers.assert_eq({ world.drawn_state.current_index, world.drawn_state.navigation_started }, { 3, false })
		end)
	end)

	helpers.it("keeps a key taken before the next frame of the same request only", function()
		for _, case in ipairs({ { "one", { 1 } }, { "two", {} } }) do
			with_owner(function(owner, world)
				local accepted = {}
				owner.set_accept_callback(function(index) accepted[#accepted + 1] = index; return true end)
				show(owner, THREE, { session = "one" })
				world.taps[3].fn(World.key(World.KEYS.TAB))
				show(owner, THREE, { session = case[1] })
				world.drain()
				helpers.assert_eq(accepted, case[2])
			end)
		end
	end)
end)

helpers.describe("prediction tooltip blocks: one request's frames (2)", function()
	helpers.it("voids a taken key, and says so, when the frame had to rebuild its watchers", function()
		with_owner(function(owner, world)
			show(owner, THREE, { session = "one" })
			world.taps[3].fn(World.key(World.KEYS.TAB))
			world.taps[1].enabled = false
			helpers.assert_eq(show(owner, THREE, { session = "one" }), true)
			world.drain()
			helpers.assert_eq({ owner.is_visible(), #world.logged("error") }, { true, 1 })
		end)
	end)

	helpers.it("draws nothing for a request that is lost before its drawing", function()
		for lost_at = 1, 4 do
			with_owner(function(owner, world)
				local asked = 0
				local shown = show(owner, THREE, { session = "one", guard = function()
					asked = asked + 1
					return asked < lost_at
				end })
				helpers.assert_eq({ shown, asked }, { false, lost_at })
				helpers.assert_eq(world.take(), {})
				helpers.assert_eq({ owner.is_visible(), world.measured or 0 }, { false, lost_at == 4 and 4 or 0 })
			end)
		end
		for _, guard in ipairs({ function() return 1 end, function() error("gone") end }) do
			with_owner(function(owner, world)
				helpers.assert_eq({ show(owner, THREE, { guard = guard }), #world.take() }, { false, 0 })
			end)
		end
	end)

	helpers.it("answers false for a request lost at the very end, over pixels its successor owns", function()
		with_owner(function(owner, world)
			local asked = 0
			helpers.assert_eq(show(owner, THREE, { session = "one", guard = function() asked = asked + 1; return asked < 6 end }), false)
			helpers.assert_eq(asked, 6)
			helpers.assert_eq(world.take(), { "render" })
		end)
	end)
end)

return true

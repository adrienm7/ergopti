--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_half_stopped.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcuts After A Stop That Raised
--- DESCRIPTION:
--- A native owner can raise in the middle of a stop. The layer then still holds
--- its chords but delivers nothing: it says it is not started, arms no hotkey,
--- consults no proof for a press, and a new start makes it deliver again.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

local AI = "llm_generate_prediction"
local STORE = { secondary_a = AI, physical_ctrl_KeyJ = "copy" }

local function gates()
	return { paused = function() return false end, inhibited = function() return false end }
end

--- Starts the layer, then makes its stop raise in the ★ owner.
local function half_stopped(scenario)
	local store = {}
	for slot, action in pairs(STORE) do store[slot] = action end
	desk.run({ store = store }, function(subject, ctx)
		subject.configure_star_slot(gates())
		helpers.assert_eq(subject.start(), true)
		local star = package.loaded["shortcuts.engine.star_slot"]
		local stop = star.stop
		star.stop = function() error("native star stop raised") end
		helpers.assert_eq(pcall(subject.stop), false)
		star.stop = stop
		ctx.consulted = {}
		scenario(subject, ctx)
	end)
end

local function consulted(ctx, port)
	for _, name in ipairs(ctx.consulted) do
		if name == port then return true end
	end
	return false
end

helpers.describe("keyboard shortcuts: a stop that raised half-way", function()
	helpers.it("is not reported started, and a new start delivers again", function()
		half_stopped(function(subject)
			helpers.assert_eq(subject.is_started(), false)
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(subject.is_started(), true)
		end)
	end)

	helpers.it("arms no retained AI hotkey", function()
		half_stopped(function(subject, ctx)
			helpers.assert_eq(subject.refresh_ai_arming(), true)
			helpers.assert_eq(consulted(ctx, "set_enabled"), false)
		end)
	end)

	helpers.it("gives the ★ owner no current parent", function()
		half_stopped(function(subject, ctx)
			subject.configure_star_slot(gates())
			helpers.assert_eq(ctx.star.is_current(), false)
		end)
	end)

	helpers.it("consults no parameter proof for a physical press", function()
		half_stopped(function(_, ctx)
			helpers.assert_eq(ctx.physical.admitted(), false)
			helpers.assert_eq(consulted(ctx, "parameters"), false)
		end)
	end)
end)

--- tests/unit/hotstrings/ui/menu/parameters/test_delimiter_save_refusals.lua

--- ==============================================================================
--- MODULE: Delimiter Changes The File Refused
--- DESCRIPTION:
--- A delimiter change whose save is refused stores nothing, so the engine and
--- the menu state go back to what they were.
---
--- The save rollback re-applies only the delimiter keys the file already held,
--- so a first change of a delimiter would otherwise stay live until restart.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local KEYS = "menu.hotstrings."

local function expanders(ctx)
	local Management = require("hotstrings.ui.menu.management")
	return Rows.get(Management.build_management(ctx).menu, KEYS .. "word_expanders").menu
end

--- Every built-in delimiter's tick and consumption, as the engine holds them.
local function live(keymap)
	local out = {}
	for _, def in ipairs(keymap.get_terminator_defs()) do
		if def.key and not def.custom then
			out[def.key] = { keymap.is_terminator_enabled(def.key), keymap.is_terminator_consume(def.key) }
		end
	end
	return out
end

--- Runs `click` with a save that refuses and judges that nothing moved.
local function refused(click, states, consume)
	Desk.run(function(desk, ctx)
		ctx.state.terminator_states, ctx.state.terminator_consume = states(), consume()
		local before = live(desk.keymap)
		desk.save_answer = false
		helpers.assert_eq(click(ctx), false)
		helpers.assert_eq(live(desk.keymap), before, "the engine is as before")
		helpers.assert_eq(ctx.state.terminator_states, states())
		helpers.assert_eq(ctx.state.terminator_consume, consume())
		helpers.assert_eq({ desk.saves, desk.redraws, #desk.features }, { 1, 0, 0 })
	end)
end

local function none() return {} end
local function absent() return nil end

helpers.describe("a delimiter change the file refuses (delimiter-save-refused)", function()
	helpers.it("leaves a delimiter as it was after a click", function()
		refused(function(ctx) return Rows.click(Rows.get(expanders(ctx), "terminators.label_space")) end, none, none)
		refused(function(ctx) return Rows.click(Rows.get(expanders(ctx), "terminators.label_space")) end,
			function() return { space = true } end, none)
	end)

	helpers.it("leaves the consumption of a delimiter as it was", function()
		local function click(ctx)
			local rows = Rows.get(expanders(ctx), KEYS .. "consumed_delimiters").menu
			return Rows.click(Rows.get(rows, "terminators.label_comma"))
		end
		refused(click, none, none)
		refused(click, none, absent)
	end)

	helpers.it("leaves every delimiter as it was after a bulk command", function()
		for _, caption in ipairs({ KEYS .. "check_all", KEYS .. "uncheck_all", "common.restore_recommended" }) do
			refused(function(ctx) return Rows.click(Rows.get(expanders(ctx), caption)) end, none, none)
		end
	end)
end)

--- tests/unit/hotstrings/ui/menu/parameters/test_delimiters.lua

--- ==============================================================================
--- MODULE: Word Delimiter Rows
--- DESCRIPTION:
--- The delimiter submenu of the hotstring parameters: which delimiters are
--- ticked, what a click, a bulk command and the consumption rows leave in the
--- engine, in the saved choices and on screen.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local KEYS = "menu.hotstrings."
local SUFFIX = KEYS .. "consumed_suffix"

local function expanders(ctx)
	local Management = require("hotstrings.ui.menu.management")
	return Rows.get(Management.build_management(ctx).menu, KEYS .. "word_expanders").menu
end

local function delimiter(ctx, key) return Rows.get(expanders(ctx), "terminators.label_" .. key) end

local function consumption(ctx, key)
	return Rows.get(Rows.get(expanders(ctx), KEYS .. "consumed_delimiters").menu, "terminators.label_" .. key)
end

local function command(ctx, caption) return Rows.click(Rows.get(expanders(ctx), caption)) end

helpers.describe("the delimiter list", function()
	helpers.it("ticks what the engine has on and marks what an expansion swallows", function()
		Desk.run(function(_, ctx)
			helpers.assert_eq(delimiter(ctx, "space").checked, true)
			helpers.assert_eq(delimiter(ctx, "nbsp").checked, nil)
			helpers.assert_eq(delimiter(ctx, "star").title, "terminators.label_star " .. SUFFIX)
			helpers.assert_eq(delimiter(ctx, "space").title, "terminators.label_space")
			helpers.assert_eq(consumption(ctx, "star").checked, true)
			helpers.assert_eq(consumption(ctx, "space").checked, nil)
			helpers.assert_eq(consumption(ctx, "star").title, "terminators.label_star",
				"the consumption list repeats no suffix")
		end)
	end)

	helpers.it("switches one delimiter off and on again, saving each choice", function()
		Desk.run(function(desk, ctx)
			desk.formats["notify.word_expander_prefix"] = "Delimiter %s"
			helpers.assert_eq(Rows.click(delimiter(ctx, "space")), true)
			helpers.assert_eq(desk.keymap.is_terminator_enabled("space"), false)
			helpers.assert_eq(ctx.state.terminator_states.space, false)
			helpers.assert_eq(desk.features[1], { "Delimiter terminators.label_space", false })
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
			Rows.click(delimiter(ctx, "space"))
			helpers.assert_eq(desk.keymap.is_terminator_enabled("space"), true)
			helpers.assert_eq(ctx.state.terminator_states.space, true)
		end)
	end)

	helpers.it("announces nothing when the engine or the save refuses", function()
		Desk.run(function(desk, ctx)
			desk.keymap.refuse.set_terminator_enabled = true
			helpers.assert_eq(Rows.click(delimiter(ctx, "space")), false)
			helpers.assert_eq(ctx.state.terminator_states.space, nil)
			helpers.assert_eq({ desk.saves, desk.redraws, #desk.features }, { 0, 0, 0 })
			desk.keymap.refuse.set_terminator_enabled = nil
			desk.save_answer = false
			helpers.assert_eq(Rows.click(delimiter(ctx, "space")), false)
			helpers.assert_eq({ desk.redraws, #desk.features }, { 0, 0 })
		end)
	end)

	helpers.it("shows no delimiter ticked before the engine can say", function()
		Desk.run(function(desk, ctx)
			desk.keymap.is_terminator_enabled = nil
			helpers.assert_eq(delimiter(ctx, "space").checked, nil)
		end)
	end)
end)

helpers.describe("the delimiter bulk commands", function()
	local function all(desk, wanted)
		for _, def in ipairs(desk.keymap.get_terminator_defs()) do
			if def.key and not def.custom and desk.keymap.is_terminator_enabled(def.key) ~= wanted then return def.key end
		end
		return nil
	end

	helpers.it("switches every built-in delimiter on, then off", function()
		Desk.run(function(desk, ctx)
			helpers.assert_eq(command(ctx, KEYS .. "check_all"), true)
			helpers.assert_eq(all(desk, true), nil)
			helpers.assert_eq(ctx.state.terminator_states.slash, true)
			helpers.assert_eq(command(ctx, KEYS .. "uncheck_all"), true)
			helpers.assert_eq(all(desk, false), nil)
			helpers.assert_eq(ctx.state.terminator_states.space, false)
			helpers.assert_eq({ desk.saves, desk.redraws }, { 2, 2 })
		end)
	end)

	helpers.it("restores the shipped ticks and consumption", function()
		Desk.run(function(desk, ctx)
			desk.keymap.set_terminators_enabled({ space = false, slash = true })
			desk.keymap.set_terminators_consume({ star = false, comma = true })
			ctx.state.terminator_consume = { star = false, comma = true }
			helpers.assert_eq(command(ctx, "common.restore_recommended"), true)
			helpers.assert_eq(desk.keymap.is_terminator_enabled("space"), true)
			helpers.assert_eq(desk.keymap.is_terminator_enabled("slash"), false)
			helpers.assert_eq(desk.keymap.is_terminator_consume("star"), true)
			helpers.assert_eq(desk.keymap.is_terminator_consume("comma"), false)
			helpers.assert_eq(ctx.state.terminator_consume, {}, "no stored choice remains")
		end)
	end)

	helpers.it("starts a consumption table when the file held none", function()
		Desk.run(function(_, ctx)
			ctx.state.terminator_consume = nil
			helpers.assert_eq(command(ctx, "common.restore_recommended"), true)
			helpers.assert_eq(ctx.state.terminator_consume, {})
		end)
	end)
end)

helpers.describe("a bulk command that fails", function()
	helpers.it("keeps the consumption choices when the ticks are refused or fail", function()
		for _, failure in ipairs({ "refuse", "throw" }) do
			Desk.run(function(desk, ctx)
				desk.keymap.set_terminators_consume({ comma = true })
				ctx.state.terminator_consume = { comma = true }
				desk.keymap[failure].set_terminators_enabled = true
				helpers.assert_eq(command(ctx, "common.restore_recommended"), false)
				helpers.assert_eq(desk.keymap.is_terminator_consume("comma"), true, "put back")
				helpers.assert_eq(ctx.state.terminator_consume, { comma = true })
				helpers.assert_eq({ desk.saves, desk.redraws }, { 0, 0 })
			end)
		end
	end)

	helpers.it("does not touch the ticks when the consumption cannot be written", function()
		for _, missing in ipairs({ "set_terminators_consume", "is_terminator_consume" }) do
			Desk.run(function(desk, ctx)
				desk.keymap.set_terminators_enabled({ slash = true })
				desk.keymap[missing] = nil
				command(ctx, "common.restore_recommended")
				helpers.assert_eq(desk.keymap.is_terminator_enabled("slash"), true)
				helpers.assert_eq(desk.saves, 0)
			end)
		end
		Desk.run(function(desk, ctx)
			desk.keymap.refuse.set_terminators_consume = true
			helpers.assert_eq(command(ctx, "common.restore_recommended"), false)
			helpers.assert_eq(desk.saves, 0)
		end)
	end)

	helpers.it("redraws nothing when the save or the engine refuses", function()
		Desk.run(function(desk, ctx)
			desk.save_answer = false
			helpers.assert_eq(command(ctx, KEYS .. "check_all"), false)
			helpers.assert_eq(desk.redraws, 0)
			desk.save_answer = true
			desk.keymap.set_terminators_enabled = nil
			helpers.assert_eq(command(ctx, KEYS .. "check_all"), false)
			helpers.assert_eq(desk.redraws, 0)
		end)
	end)
end)

helpers.describe("the consumption rows", function()
	helpers.it("stores only a choice that differs from the shipped one", function()
		Desk.run(function(desk, ctx)
			desk.formats["notify.word_expander_prefix"] = "Delimiter %s"
			ctx.state.terminator_consume = nil
			helpers.assert_eq(Rows.click(consumption(ctx, "comma")), true)
			helpers.assert_eq(desk.keymap.is_terminator_consume("comma"), true)
			helpers.assert_eq(ctx.state.terminator_consume, { comma = true })
			helpers.assert_eq(desk.features[1], { "Delimiter terminators.label_comma " .. SUFFIX, true })
			helpers.assert_eq(Rows.click(consumption(ctx, "comma")), true)
			helpers.assert_eq(ctx.state.terminator_consume, {})
			helpers.assert_eq(Rows.click(consumption(ctx, "star")), true)
			helpers.assert_eq(ctx.state.terminator_consume, { star = false })
			helpers.assert_eq({ desk.saves, desk.redraws }, { 3, 3 })
		end)
	end)

	helpers.it("changes nothing when the engine or the save refuses", function()
		Desk.run(function(desk, ctx)
			desk.keymap.refuse.set_terminators_consume = true
			helpers.assert_eq(Rows.click(consumption(ctx, "comma")), false)
			helpers.assert_eq({ desk.saves, desk.redraws }, { 0, 0 })
			desk.keymap.refuse.set_terminators_consume = nil
			desk.save_answer = false
			helpers.assert_eq(Rows.click(consumption(ctx, "comma")), false)
			helpers.assert_eq({ desk.redraws, #desk.features }, { 0, 0 })
		end)
	end)

	helpers.it("has nothing to tick before the engine can say", function()
		Desk.run(function(desk, ctx)
			desk.keymap.is_terminator_consume = nil
			helpers.assert_eq(consumption(ctx, "star").checked, nil)
			helpers.assert_eq(delimiter(ctx, "star").title, "terminators.label_star " .. SUFFIX,
				"the list falls back on the catalogue")
		end)
	end)
end)

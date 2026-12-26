--- tests/unit/hotstrings/ui/menu/parameters/test_custom_delimiters.lua

--- ==============================================================================
--- MODULE: Custom Word Delimiter Rows
--- DESCRIPTION:
--- Adding and removing a delimiter of one's own: the questions asked, what a
--- refused answer does, and the row, engine and saved state that result.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local KEYS = "menu.hotstrings."
local DIALOG = "dialog.hotstrings."

local function expanders(ctx)
	local Management = require("hotstrings.ui.menu.management")
	return Rows.get(Management.build_management(ctx).menu, KEYS .. "word_expanders").menu
end

local function add(ctx) return Rows.click(Rows.get(expanders(ctx), KEYS .. "add_delimiter")) end

local function typed(desk, ...)
	for _, text in ipairs({ ... }) do desk.answers[#desk.answers + 1] = { text } end
end

local function custom_row(ctx, char) return Rows.find(expanders(ctx), char .. ": ") end

helpers.describe("adding a delimiter", function()
	helpers.it("asks for the character and its consumption, then keeps both", function()
		Desk.run(function(desk, ctx)
			typed(desk, "¤")
			desk.choices = { DIALOG .. "consume_yes" }
			helpers.assert_eq(add(ctx), true)
			helpers.assert_eq(desk.prompts[1].title, DIALOG .. "new_title")
			helpers.assert_eq(desk.prompts[1].message, DIALOG .. "new_prompt")
			helpers.assert_eq(desk.prompts[1].default, "")
			helpers.assert_eq(desk.alerts[1].title, DIALOG .. "consume_title")
			helpers.assert_eq(desk.alerts[1].buttons,
				{ DIALOG .. "consume_no", DIALOG .. "consume_yes", "button.cancel" })
			local stored = ctx.state.custom_terminators[1]
			helpers.assert_eq({ stored.key, stored.char, stored.consume }, { "custom_1", "¤", true })
			helpers.assert_eq(ctx.state.terminator_states.custom_1, true)
			helpers.assert_eq(desk.keymap.is_terminator_consume("custom_1"), true)
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
			local row = custom_row(ctx, "¤")
			helpers.assert_eq(row.checked, true)
			helpers.assert_eq(row.title, "¤: " .. KEYS .. "custom_label (" .. KEYS .. "consumed)")
			helpers.assert_eq(stored.label, "¤: hotstrings.custom_terminator_consumed")
		end)
	end)

	helpers.it("numbers each new delimiter after the ones already there", function()
		Desk.run(function(desk, ctx)
			ctx.state.custom_terminators, ctx.state.terminator_states = nil, nil
			typed(desk, "¤")
			add(ctx)
			typed(desk, "¦")
			add(ctx)
			helpers.assert_eq(ctx.state.custom_terminators[1].consume, false)
			helpers.assert_eq(ctx.state.custom_terminators[2].key, "custom_2")
			helpers.assert_eq(ctx.state.terminator_states.custom_2, true)
			local row = custom_row(ctx, "¦")
			helpers.assert_eq(row.title, "¦: " .. KEYS .. "custom_label")
			helpers.assert_eq(ctx.state.custom_terminators[2].label, "¦: hotstrings.custom_terminator")
		end)
	end)

	helpers.it("asks again after a character it cannot take, saying why", function()
		Desk.run(function(desk, ctx)
			desk.formats["editor.hotstrings.err_id_exists"] = "%s is taken"
			typed(desk, "ab", ",", "¤")
			helpers.assert_eq(add(ctx), true)
			helpers.assert_eq(desk.alerts[1].title, DIALOG .. "invalid_title")
			helpers.assert_eq(desk.alerts[1].message, DIALOG .. "invalid_body")
			helpers.assert_eq(desk.alerts[1].buttons[1], "button.retry")
			helpers.assert_eq(desk.alerts[2].message, ", is taken")
			helpers.assert_eq(ctx.state.custom_terminators[1].char, "¤")
		end)
	end)

	helpers.it("adds nothing when a question is canceled", function()
		Desk.run(function(desk, ctx)
			desk.answers = { { cancel = true } }
			helpers.assert_eq(add(ctx), false)
			typed(desk, "¤")
			desk.choices = { "button.cancel" }
			helpers.assert_eq(add(ctx), false)
			helpers.assert_eq(ctx.state.custom_terminators, {})
			helpers.assert_eq({ desk.saves, desk.redraws, desk.keymap.count("add_custom_terminator") }, { 0, 0, 0 })
		end)
	end)
end)

helpers.describe("a delimiter that cannot be added", function()
	helpers.it("adds nothing when the prompt itself fails", function()
		Desk.run(function(desk, ctx)
			package.loaded["core.ui.engine.dialog_util"].text_prompt = function() error("no window", 0) end
			helpers.assert_eq(add(ctx), false)
			helpers.assert_eq(#desk.alerts, 0)
		end)
	end)

	helpers.it("records nothing when the engine refuses, and redraws nothing when the save does", function()
		Desk.run(function(desk, ctx)
			desk.keymap.refuse.add_custom_terminator = true
			typed(desk, "¤")
			helpers.assert_eq(add(ctx), false)
			helpers.assert_eq(ctx.state.custom_terminators, {})
			desk.keymap.refuse.add_custom_terminator = nil
			desk.save_answer = false
			typed(desk, "¤")
			helpers.assert_eq(add(ctx), false)
			helpers.assert_eq(desk.redraws, 0)
		end)
	end)

	helpers.it("adds nothing without an engine that takes delimiters", function()
		Desk.run(function(desk, ctx)
			desk.keymap.add_custom_terminator = nil
			typed(desk, "¤")
			helpers.assert_eq(add(ctx), false)
			helpers.assert_eq(desk.saves, 0)
		end)
	end)
end)

helpers.describe("removing a delimiter", function()
	local function with_two(body)
		Desk.run(function(desk, ctx)
			typed(desk, "¤")
			add(ctx)
			typed(desk, "¦")
			add(ctx)
			desk.saves, desk.redraws, desk.alerts = 0, 0, {}
			body(desk, ctx, function(char) return Rows.click(custom_row(ctx, char).menu[1]) end)
		end)
	end

	helpers.it("asks first, then drops that one only", function()
		with_two(function(desk, ctx, delete)
			helpers.assert_eq(delete("¤"), true)
			helpers.assert_eq(desk.alerts[1].title, DIALOG .. "delete_title")
			helpers.assert_eq(desk.alerts[1].message, DIALOG .. "delete_body")
			helpers.assert_eq(desk.alerts[1].buttons, { "button.delete", "button.cancel" })
			helpers.assert_eq(#ctx.state.custom_terminators, 1)
			helpers.assert_eq(ctx.state.custom_terminators[1].char, "¦")
			helpers.assert_eq(ctx.state.terminator_states.custom_1, nil)
			helpers.assert_eq(ctx.state.terminator_states.custom_2, true)
			helpers.assert_eq(custom_row(ctx, "¤"), nil)
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
		end)
	end)

	helpers.it("keeps it when the user cancels", function()
		with_two(function(desk, ctx, delete)
			desk.choices = { "button.cancel" }
			delete("¤")
			helpers.assert_eq(#ctx.state.custom_terminators, 2)
			helpers.assert_eq({ desk.saves, desk.redraws }, { 0, 0 })
		end)
	end)

	helpers.it("keeps it when the engine refuses, and redraws nothing when the save does", function()
		with_two(function(desk, ctx, delete)
			desk.keymap.refuse.remove_custom_terminator = true
			helpers.assert_eq(delete("¤"), false)
			helpers.assert_eq(#ctx.state.custom_terminators, 2)
			desk.keymap.refuse.remove_custom_terminator = nil
			desk.save_answer = false
			helpers.assert_eq(delete("¤"), false)
			helpers.assert_eq(desk.redraws, 0)
		end)
	end)

	helpers.it("lists no delimiter from a damaged saved entry", function()
		Desk.run(function(_, ctx)
			local before = #expanders(ctx)
			ctx.state.custom_terminators = { "¤", { key = "custom_1" }, { key = "custom_2", char = "" } }
			helpers.assert_eq(#expanders(ctx), before)
		end)
	end)
end)

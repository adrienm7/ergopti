--- tests/unit/hotstrings/ui/menu/parameters/test_magic_key.lua

--- ==============================================================================
--- MODULE: Magic Key Row
--- DESCRIPTION:
--- The magic key row of the hotstring parameters: the character it shows, what
--- its prompt proposes, which answers are refused and how the new key reaches
--- every owner or none.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local KEYS = "menu.hotstrings."
local CAPTION = "Magic key: "

-- The personal-information owner holds its own copy of the key.
local function dynamic_owner()
	local owner = { received = {}, answer = true }
	owner.set_trigger_char = function(value)
		owner.received[#owner.received + 1] = value
		return owner.answer
	end
	return owner
end

local function with_row(body)
	Desk.run(function(desk, ctx)
		desk.formats[KEYS .. "magic_key_prefix"] = CAPTION
		ctx.personal_info = dynamic_owner()
		local editor = { received = {} }
		editor.set_trigger_char = function(value) editor.received[#editor.received + 1] = value end
		ctx.hotstring_editor = editor
		local function row()
			local Management = require("hotstrings.ui.menu.management")
			return Rows.find(Management.build_management(ctx).menu, CAPTION)
		end
		body(desk, ctx, row)
	end)
end

local function type_key(desk, row, text)
	desk.answers[#desk.answers + 1] = text and { text } or { cancel = true }
	return Rows.click(row())
end

helpers.describe("the magic key row", function()
	helpers.it("shows the key in use and proposes it in the prompt", function()
		with_row(function(desk, _, row)
			desk.formats[KEYS .. "magic_key_prompt"] = "Shipped: {1}"
			helpers.assert_eq(row().title, CAPTION .. "★")
			type_key(desk, row, nil)
			local prompt = desk.prompts[1]
			helpers.assert_eq(prompt.title, KEYS .. "magic_key_title")
			helpers.assert_eq(prompt.default, "★")
			helpers.assert_eq(prompt.cancel, "common.cancel")
			helpers.assert_eq(desk.keymap.count("set_trigger_char"), 0)
		end)
	end)

	helpers.it("shows the layout's own key when none is stored", function()
		with_row(function(desk, ctx, row)
			ctx.state.trigger_char = nil
			local shipped = require("hotstrings.engine.magic_key_display")
			helpers.assert_eq(row().title, CAPTION .. shipped.display(shipped.layout_default()))
		end)
	end)

	helpers.it("applies a new key to the engine, the dynamic hotstrings and the editor", function()
		with_row(function(desk, ctx, row)
			helpers.assert_eq(type_key(desk, row, "%"), true)
			helpers.assert_eq(desk.keymap.values.trigger, "%")
			helpers.assert_eq(ctx.personal_info.received, { "%" })
			helpers.assert_eq(ctx.hotstring_editor.received, { "%" })
			helpers.assert_eq(ctx.state.trigger_char, "%")
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
		end)
	end)

	helpers.it("applies the key when no editor is open", function()
		with_row(function(desk, ctx, row)
			ctx.hotstring_editor = nil
			helpers.assert_eq(type_key(desk, row, "%"), true)
		end)
	end)

	helpers.it("does nothing for the key already in use", function()
		with_row(function(desk, _, row)
			type_key(desk, row, "★")
			helpers.assert_eq(desk.keymap.count("set_trigger_char"), 0)
			helpers.assert_eq({ desk.saves, desk.redraws }, { 0, 0 })
		end)
	end)
end)

helpers.describe("a magic key that is not applied", function()
	helpers.it("refuses an answer that is not one character, saying so", function()
		with_row(function(desk, ctx, row)
			helpers.assert_eq(type_key(desk, row, "ab"), false)
			helpers.assert_eq(desk.alerts[1].title, "dialog.hotstrings.invalid_title")
			helpers.assert_eq(desk.alerts[1].message, "dialog.hotstrings.invalid_body")
			helpers.assert_eq(ctx.state.trigger_char, "★")
			helpers.assert_eq(desk.keymap.count("set_trigger_char"), 0)
		end)
	end)

	helpers.it("keeps the old key everywhere when an owner refuses it", function()
		with_row(function(desk, ctx, row)
			ctx.personal_info.answer = false
			helpers.assert_eq(type_key(desk, row, "%"), false)
			helpers.assert_eq(desk.keymap.values.trigger, "★", "the engine is put back")
			helpers.assert_eq(ctx.state.trigger_char, "★")
			helpers.assert_eq({ desk.saves, desk.redraws }, { 0, 0 })
		end)
		with_row(function(desk, ctx, row)
			desk.keymap.refuse.set_trigger_char = true
			helpers.assert_eq(type_key(desk, row, "%"), false)
			helpers.assert_eq(ctx.personal_info.received, {})
		end)
		with_row(function(desk, ctx, row)
			ctx.personal_info = nil
			helpers.assert_eq(type_key(desk, row, "%"), false)
			helpers.assert_eq(desk.keymap.count("set_trigger_char"), 0, "nothing is applied by halves")
		end)
	end)

	helpers.it("does not redraw when the key could not be saved", function()
		with_row(function(desk, _, row)
			desk.save_answer = false
			helpers.assert_eq(type_key(desk, row, "%"), false)
			helpers.assert_eq(desk.redraws, 0)
		end)
	end)

	helpers.it("cannot be changed while the app is paused", function()
		with_row(function(_, ctx, row)
			ctx.paused = true
			helpers.assert_eq(row().title, CAPTION .. "★")
			helpers.assert_eq(Rows.action(row()), nil)
			helpers.assert_eq(row().disabled, true)
		end)
	end)
end)

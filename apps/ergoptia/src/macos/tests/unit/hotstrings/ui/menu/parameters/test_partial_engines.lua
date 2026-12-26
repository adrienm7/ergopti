--- tests/unit/hotstrings/ui/menu/parameters/test_partial_engines.lua

--- ==============================================================================
--- MODULE: Parameters Over A Partial Engine Or Menu
--- DESCRIPTION:
--- What the parameter rows do when the engine lacks a method, a saved table is
--- missing or a declared menu frame cannot be drawn: nothing is half applied.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local KEYS = "menu.hotstrings."

local function built(ctx)
	return require("hotstrings.ui.menu.management").build_management(ctx)
end

local function expanders(ctx) return Rows.get(built(ctx).menu, KEYS .. "word_expanders").menu end

local function consumption(ctx, key)
	return Rows.get(Rows.get(expanders(ctx), KEYS .. "consumed_delimiters").menu, "terminators.label_" .. key)
end

local function add(desk, ctx, char)
	desk.answers[#desk.answers + 1] = { char }
	return Rows.click(Rows.get(expanders(ctx), KEYS .. "add_delimiter"))
end

local function delete(ctx, char) return Rows.click(Rows.get(expanders(ctx), char .. ": ").menu[1]) end

helpers.describe("delimiters over a partial engine", function()
	helpers.it("saves no switch the engine cannot make", function()
		Desk.run(function(desk, ctx)
			desk.keymap.set_terminator_enabled = nil
			helpers.assert_eq(Rows.click(Rows.get(expanders(ctx), "terminators.label_space")), false)
			desk.keymap.set_terminators_consume = nil
			helpers.assert_eq(Rows.click(consumption(ctx, "comma")), false)
			helpers.assert_eq({ desk.saves, desk.redraws }, { 0, 0 })
		end)
	end)

	helpers.it("switches a delimiter on when the engine cannot say its state", function()
		Desk.run(function(desk, ctx)
			desk.keymap.is_terminator_enabled = nil
			helpers.assert_eq(Rows.click(Rows.get(expanders(ctx), "terminators.label_space")), true)
			helpers.assert_eq(ctx.state.terminator_states.space, true)
		end)
	end)

	helpers.it("keeps the other consumption choices beside a new one", function()
		Desk.run(function(_, ctx)
			ctx.state.terminator_consume = { period = true }
			Rows.click(consumption(ctx, "comma"))
			helpers.assert_eq(ctx.state.terminator_consume, { period = true, comma = true })
		end)
	end)

	helpers.it("keeps the other saved ticks when adding one", function()
		Desk.run(function(desk, ctx)
			ctx.state.terminator_states = { space = false }
			add(desk, ctx, "¤")
			helpers.assert_eq(ctx.state.terminator_states, { space = false, custom_1 = true })
		end)
	end)

	helpers.it("removes the delimiter clicked, not its neighbor", function()
		Desk.run(function(desk, ctx)
			add(desk, ctx, "¤")
			add(desk, ctx, "¦")
			delete(ctx, "¦")
			helpers.assert_eq(#ctx.state.custom_terminators, 1)
			helpers.assert_eq(ctx.state.custom_terminators[1].char, "¤")
		end)
	end)

	helpers.it("removes one even when no saved table is left", function()
		Desk.run(function(desk, ctx)
			add(desk, ctx, "¤")
			local row = Rows.get(expanders(ctx), "¤: ").menu[1]
			ctx.state.custom_terminators, ctx.state.terminator_states = nil, nil
			helpers.assert_eq(Rows.click(row), true)
		end)
	end)

	helpers.it("lists each delimiter once, the added one unchecked once switched off", function()
		Desk.run(function(desk, ctx)
			add(desk, ctx, "¤")
			local seen = 0
			for _, row in ipairs(expanders(ctx)) do
				if row.title == "terminators.label_space" then seen = seen + 1 end
			end
			helpers.assert_eq(seen, 1)
			desk.keymap.set_terminator_enabled("custom_1", false)
			helpers.assert_eq(Rows.get(expanders(ctx), "¤: ").checked, nil)
			desk.keymap.is_terminator_enabled = nil
			helpers.assert_eq(Rows.get(expanders(ctx), "¤: ").checked, nil)
		end)
	end)

	helpers.it("labels the prompt's own buttons", function()
		Desk.run(function(desk, ctx)
			add(desk, ctx, "¤")
			helpers.assert_eq({ desk.prompts[1].ok, desk.prompts[1].cancel }, { "button.ok", "button.cancel" })
		end)
	end)
end)

helpers.describe("delays over a partial store", function()
	local function delays(ctx) return Rows.get(built(ctx).menu, KEYS .. "delays_colors").menu end

	helpers.it("grays a category the store cannot resolve at all", function()
		Desk.run(function(desk, ctx)
			desk.store.resolve = function() return nil end
			helpers.assert_eq(Rows.get(delays(ctx), KEYS .. "delay_magic_key").disabled, true)
		end)
	end)

	helpers.it("asks for a category delay with its own question and saves only the delay", function()
		Desk.run(function(desk, ctx)
			local field
			desk.store.set_override = function(_, _, name) field = name return false end
			desk.answers = { { "250" } }
			helpers.assert_eq(Rows.click(Rows.get(delays(ctx), KEYS .. "delay_magic_key")), false)
			helpers.assert_eq(field, "delay")
			helpers.assert_eq(desk.prompts[1].message, KEYS .. "delay_prompt")
			helpers.assert_eq(desk.prompts[1].ok, "button.ok")
		end)
	end)

	helpers.it("does nothing when the settings window cannot be opened", function()
		for _, window in ipairs({ {}, false }) do
			Desk.run(function(desk, ctx)
				package.loaded["hotstrings.ui.hotstrings_config_window"] = window
				Rows.click(Rows.get(delays(ctx), KEYS .. "config_item"))
				package.loaded["hotstrings.ui.hotstrings_config_window"] = nil
				helpers.assert_eq({ desk.saves, desk.redraws }, { 0, 0 })
			end)
		end
	end)
end)

helpers.describe("the magic key prompt over odd answers", function()
	helpers.it("applies nothing typed into a canceled or failed prompt", function()
		Desk.run(function(desk, ctx)
			desk.formats[KEYS .. "magic_key_prefix"] = "Magic key: "
			ctx.personal_info = { set_trigger_char = function() return true end }
			local dialog = package.loaded["core.ui.engine.dialog_util"]
			dialog.text_prompt = function(_, _, _, _, cancel) return cancel, "%" end
			Rows.click(Rows.get(built(ctx).menu, "Magic key: "))
			dialog.text_prompt = function() error("no window", 0) end
			Rows.click(Rows.get(built(ctx).menu, "Magic key: "))
			helpers.assert_eq(desk.keymap.count("set_trigger_char"), 0)
			helpers.assert_eq(#desk.alerts, 0)
		end)
	end)

	helpers.it("names the shipped key in its question and offers to retry", function()
		Desk.run(function(desk, ctx)
			desk.formats[KEYS .. "magic_key_prefix"] = "Magic key: "
			local I18n = require("core.i18n.engine.i18n")
			local format = I18n.format
			I18n.format = function(key, value) return key .. " " .. tostring(value) end
			local Magic = require("hotstrings.engine.magic_key_display")
			desk.answers = { { "ab" } }
			Rows.click(Rows.get(built(ctx).menu, "Magic key: "))
			I18n.format = format
			helpers.assert_eq(desk.prompts[1].message, KEYS .. "magic_key_prompt " .. Magic.display(Magic.layout_default()))
			helpers.assert_eq(desk.prompts[1].ok, "button.ok")
			helpers.assert_eq(desk.alerts[1].buttons[1], "button.retry")
		end)
	end)
end)

helpers.describe("choices the engine knows better than the saved state", function()
	helpers.it("shows the engine's value", function()
		Desk.run(function(_, ctx)
			ctx.state.cascade_max_arrows, ctx.state.reminder_mode = 9, "off"
			local menu = built(ctx).menu
			helpers.assert_eq(Rows.get(Rows.get(menu, KEYS .. "cascade_max_arrows").menu, "2 ").checked, true)
			local mode = Rows.get(Rows.get(menu, KEYS .. "reminder_mode").menu, KEYS .. "reminder_mode.strict")
			helpers.assert_eq(mode.checked, true)
		end)
	end)
end)

helpers.describe("a declared menu frame that cannot be drawn", function()
	local FRAMES = { "hotstrings_parameter_boundary", "hotstrings_preview_frame", "hotstrings_preview_parent",
		"hotstrings_word_expander_frame", "hotstrings_word_expander_parent", "hotstrings_delays_frame",
		"hotstrings_delays_parent" }

	helpers.it("withholds the whole parameter menu instead of drawing half of it", function()
		for _, frame in ipairs(FRAMES) do
			Desk.run(function(_, ctx)
				local Manifest = require("menu.engine.manifest_menu")
				local template_rows = Manifest.template_rows
				Manifest.template_rows = function(name, ...)
					if name == frame then return nil end
					return template_rows(name, ...)
				end
				local menu = built(ctx)
				Manifest.template_rows = template_rows
				helpers.assert_eq(menu, nil, frame)
			end)
		end
	end)

	helpers.it("withholds it when the delimiter rows cannot be converted", function()
		Desk.run(function(_, ctx)
			local Manifest = require("menu.engine.manifest_menu")
			local rows = Manifest.native_child_rows
			Manifest.native_child_rows = function() return nil end
			local menu = built(ctx)
			Manifest.native_child_rows = rows
			helpers.assert_eq(menu, nil)
		end)
	end)
end)

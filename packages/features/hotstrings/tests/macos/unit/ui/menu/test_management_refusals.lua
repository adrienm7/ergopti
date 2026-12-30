--- hotstrings/tests/macos/unit/ui/menu/test_management_refusals.lua

--- ==============================================================================
--- MODULE: Hotstring Parameters — Refused Changes
--- DESCRIPTION:
--- A delimiter, magic key or setting change the engine or the save refuses: what
--- is put back, what the user is asked and what the log records.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.menu_world.management")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local KEYS = "menu.hotstrings."
local REFUSED = "did not commit (false)"

local function expander(w, caption) return Rows.get(w.submenu("word_expanders"), caption) end

local function consumption(w, key)
	return Rows.get(Rows.children(expander(w, KEYS .. "consumed_delimiters")), "terminators.label_" .. key)
end

local function has(text, part) helpers.assert_true(text:find(part, 1, true) ~= nil, part .. " in: " .. text) end

local function without(w, method, caption, click)
	w.km[method] = nil
	Rows.click(click and click(w) or expander(w, caption))
end

local function dynamic() return { set_trigger_char = function() return true end } end
local function magic(w, typed)
	w.desk.answers = { { typed } }
	return Rows.click(Rows.get(w.build(), KEYS .. "magic_key_prefix"))
end

helpers.describe("hotstring parameters: a refused delimiter save", function()
	helpers.it("puts the engine and the stored consumption back without a complaint", function()
		World.run(function(w)
			w.ctx.state.terminator_consume = { space = true }
			w.desk.save_answer = false
			helpers.assert_eq(Rows.click(consumption(w, "space")), false)
			helpers.assert_eq(w.ctx.state.terminator_consume, { space = true })
			helpers.assert_eq(w.text("error"):find("could not be put back", 1, true), nil)
		end)
	end)

	helpers.it("puts back a consumption choice when no expander state was stored", function()
		World.run(function(w)
			w.ctx.state.terminator_states = nil
			w.desk.save_answer = false
			helpers.assert_eq(Rows.click(consumption(w, "space")), false)
			helpers.assert_eq(w.ctx.state.terminator_consume, nil)
		end)
	end)

	helpers.it("logs each half it could not put back", function()
		World.run(function(w)
			w.desk.save_answer = false
			local row = consumption(w, "space")
			local set = w.km.set_terminators_consume
			local calls = 0
			w.km.set_terminators_consume = function(choices)
				calls = calls + 1
				if calls > 1 then return false end
				return set(choices)
			end
			Rows.click(row)
			has(w.text("error"), "Delimiter consumption could not be put back")
		end)
		World.run(function(w)
			w.desk.save_answer = false
			local row = expander(w, "terminators.label_space")
			w.km.refuse.set_terminators_enabled = true
			Rows.click(row)
			has(w.text("error"), "Word expanders could not be put back")
		end)
	end)

	helpers.it("keeps the other stored consumption choices on a reset", function()
		World.run(function(w)
			w.ctx.state.terminator_consume = { custom_9 = true }
			Rows.click(expander(w, "common.restore_recommended"))
			helpers.assert_eq(w.ctx.state.terminator_consume, { custom_9 = true })
		end)
	end)
end)

helpers.describe("hotstring parameters: a refused delimiter change", function()
	helpers.it("names the bulk change that did not commit", function()
		for caption, reason in pairs({ [KEYS .. "check_all"] = "bulk word-expander toggle",
			["common.restore_recommended"] = "reset word expanders" }) do
			World.run(function(w)
				w.km.refuse.set_terminators_enabled = true
				Rows.click(expander(w, caption))
				has(w.text("error"), reason)
				has(w.text("error"), REFUSED)
			end)
		end
	end)

	helpers.it("refuses cleanly an engine missing a writer", function()
		for _, case in ipairs({ { "set_terminators_enabled", KEYS .. "check_all" },
			{ "set_terminators_consume", "common.restore_recommended" },
			{ "is_terminator_consume", "common.restore_recommended" } }) do
			World.run(function(w)
				without(w, case[1], case[2])
				has(w.text("error"), REFUSED)
			end)
		end
		World.run(function(w)
			local row = expander(w, KEYS .. "check_all")
			w.ctx.keymap = nil
			Rows.click(row)
			has(w.text("error"), REFUSED)
		end)
	end)

	helpers.it("keeps the engine's own failure in the log when a reset raises", function()
		World.run(function(w)
			w.km.throw.set_terminators_enabled = true
			Rows.click(expander(w, "common.restore_recommended"))
			has(w.text("error"), "did not commit (set_terminators_enabled failed\nstack traceback")
		end)
		World.run(function(w)
			w.km.refuse.set_terminators_enabled = true
			Rows.click(expander(w, "common.restore_recommended"))
			has(w.text("error"), REFUSED)
		end)
	end)

	helpers.it("logs a reset the engine answered with nothing as that answer, not as a raise", function()
		World.run(function(w)
			w.km.set_terminators_enabled = function() return nil end
			Rows.click(expander(w, "common.restore_recommended"))
			has(w.text("error"), "did not commit (nil).")
			helpers.assert_eq(w.text("error"):find("stack traceback", 1, true), nil)
		end)
	end)
end)

helpers.describe("hotstring parameters: refused custom delimiters", function()
	helpers.it("refuses cleanly to add or delete without an engine method", function()
		World.run(function(w)
			w.ctx.state.custom_terminators = { { key = "custom_1", char = "§" } }
			w.km.remove_custom_terminator = nil
			w.desk.choices = { "button.delete" }
			Rows.click(Rows.children(expander(w, "§"))[1])
			has(w.text("error"), REFUSED)
		end)
		World.run(function(w)
			local row = expander(w, KEYS .. "add_delimiter")
			w.km.add_custom_terminator = nil
			w.desk.answers = { { "§" } }
			Rows.click(row)
			has(w.text("error"), REFUSED)
			helpers.assert_eq(w.desk.alerts[#w.desk.alerts].message, "dialog.hotstrings.consume_body")
		end)
	end)

	helpers.it("adds nothing and asks nothing more when the prompt is canceled", function()
		World.run(function(w)
			w.desk.answers = { { cancel = true } }
			local row = expander(w, KEYS .. "add_delimiter")
			package.loaded["core.ui.engine.dialog_util"].text_prompt = function() return "button.cancel", "§" end
			helpers.assert_eq(Rows.click(row), false)
			helpers.assert_eq({ #w.desk.alerts, w.km.count("add_custom_terminator") }, { 0, 0 })
		end)
	end)
end)

helpers.describe("hotstring parameters: refused settings", function()
	helpers.it("changes no magic key unless both owners can take it", function()
		for label, breaks in pairs({
			engine = function(w) w.km.set_trigger_char = nil end,
			owner = function(w) w.ctx.personal_info = nil end,
			writer = function(w) w.ctx.personal_info.set_trigger_char = nil end,
		}) do
			World.run(function(w)
				w.ctx.personal_info = dynamic()
				breaks(w)
				helpers.assert_eq(magic(w, "%"), false, label)
				has(w.text("error"), REFUSED)
				helpers.assert_eq(w.ctx.state.trigger_char, "★", label)
			end)
		end
	end)

	helpers.it("logs the magic key it applied and the rollback it made", function()
		World.run(function(w)
			w.ctx.personal_info = dynamic()
			magic(w, "%")
			has(w.text("info"), "Magic key set to '%'")
		end)
		World.run(function(w)
			w.ctx.personal_info = { set_trigger_char = function() return false end }
			magic(w, "%")
			has(w.text("error"), "keymap rollback committed")
		end)
	end)

	helpers.it("records a refused switch, choice and typed value", function()
		World.run(function(w)
			w.km.refuse.set_repeat_feature_enabled = true
			Rows.click(Rows.get(w.build(), KEYS .. "repeat_key_toggle"))
			has(w.text("error"), "repeat toggle was refused")
			w.km.refuse.set_click_resets_word = true
			Rows.click(Rows.get(w.build(), KEYS .. "click_resets_word"))
			has(w.text("error"), "Word-reset setting 'click_resets_word' was refused")
		end)
		for _, case in ipairs({ { "idle_reset", "idle_reset_custom", "Invalid idle reset 'nope'" },
			{ "backspace_restore_window", "backspace_restore_window_custom", "Invalid Backspace restore window 'nope'" } }) do
			World.run(function(w)
				w.desk.answers = { { "nope" } }
				Rows.click(Rows.get(Rows.children(Rows.get(w.build(), KEYS .. case[1])), KEYS .. case[2]))
				has(w.text("warn"), case[3])
			end)
		end
	end)

	helpers.it("records a refused delay and a removed delay with nothing to inherit", function()
		World.run(function(w)
			w.desk.answers = { { "nope" } }
			Rows.click(Rows.get(w.submenu("delays_colors"), KEYS .. "tooltip_default"))
			has(w.text("warn"), "Typed delay 'nope'")
			helpers.assert_eq(w.desk.prompts[1] and #w.desk.prompts, 1)
		end)
		World.run(function(w)
			local row = Rows.get(w.submenu("delays_colors"), KEYS .. "delay_magic_key")
			w.desk.store.resolve = function() return {} end
			w.desk.answers = { { "" } }
			Rows.click(row)
			has(w.text("error"), "has no inherited value")
		end)
	end)
end)

helpers.describe("hotstring parameters: refused delays", function()
	helpers.it("applies a typed delay only to an engine still there", function()
		for _, name in ipairs({ "tooltip_ai_acceptance", "delay_magic_key" }) do
			World.run(function(w)
				local row = Rows.get(w.submenu("delays_colors"), KEYS .. name)
				w.ctx.keymap = nil
				w.desk.answers = { { "200" } }
				Rows.click(row)
				helpers.assert_eq(w.desk.redraws, 1, name)
			end)
		end
	end)

	helpers.it("labels the confirmation of the delay prompts", function()
		World.run(function(w)
			local labels = {}
			local row = Rows.get(w.submenu("delays_colors"), KEYS .. "tooltip_default")
			package.loaded["core.ui.engine.dialog_util"].text_prompt = function(_, _, _, ok, cancel)
				labels = { ok, cancel }
				return cancel, ""
			end
			Rows.click(row)
			helpers.assert_eq(labels, { "button.ok", "common.cancel" })
		end)
	end)
end)

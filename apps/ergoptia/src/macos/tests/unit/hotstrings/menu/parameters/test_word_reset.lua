--- tests/unit/hotstrings/menu/parameters/test_word_reset.lua

--- ==============================================================================
--- MODULE: Word Reset And Repeat Rows
--- DESCRIPTION:
--- The checkboxes, choices and free entries of the hotstring parameters that
--- write the typing engine: what each shows, what a click leaves in the engine
--- and in the saved state, and what a refused or unreadable answer does.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local KEYS = "menu.hotstrings."

local TOGGLES = {
	{ caption = "repeat_key_toggle", value = "repeat_key", setter = "set_repeat_feature_enabled",
		state = "repeat_key_enabled", getter = "is_repeat_feature_enabled" },
	{ caption = "magic_key_space_enabled", value = "magic_key_space", setter = "set_magic_key_space_enabled",
		state = "magic_key_space_enabled", getter = "is_magic_key_space_enabled" },
	{ caption = "quick_rates_daily", value = "quick_rates_daily", setter = "set_quick_rates_daily",
		state = "quick_rates_daily", getter = "is_quick_rates_daily" },
	{ caption = "backspace_restore_enabled", value = "restore", setter = "set_backspace_restore_enabled",
		state = "backspace_restore_enabled", getter = "is_backspace_restore_enabled" },
	{ caption = "click_resets_word", value = "click", setter = "set_click_resets_word",
		state = "click_resets_word", getter = "is_click_resets_word_enabled" },
	{ caption = "arrow_resets_word", value = "arrow", setter = "set_arrow_resets_word",
		state = "arrow_resets_word", getter = "is_arrow_resets_word_enabled" },
	{ caption = "shortcut_resets_word", value = "shortcut", setter = "set_shortcut_resets_word",
		state = "shortcut_resets_word", getter = "is_shortcut_resets_word_enabled" },
	{ caption = "tap_hold_resets_word", value = "tap_hold", setter = "set_tap_hold_resets_word",
		state = "tap_hold_resets_word", getter = "is_tap_hold_resets_word_enabled" },
}

local function menu(ctx)
	local Management = require("hotstrings.ui.menu.management")
	return Management.build_management(ctx).menu
end

local function row(ctx, caption) return Rows.get(menu(ctx), KEYS .. caption) end

local function choice(ctx, parent, text) return Rows.get(row(ctx, parent).menu, text) end

helpers.describe("the word reset checkboxes", function()
	helpers.it("tick what the engine does and switch it on each click", function()
		for _, case in ipairs(TOGGLES) do
			Desk.run(function(desk, ctx)
				helpers.assert_eq(row(ctx, case.caption).checked == true, false, case.caption)
				helpers.assert_eq(Rows.click(row(ctx, case.caption)), true, case.caption)
				helpers.assert_eq(desk.keymap.values[case.value], true, case.caption)
				helpers.assert_eq(ctx.state[case.state], true, case.caption)
				helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 }, case.caption)
				helpers.assert_eq(row(ctx, case.caption).checked, true, case.caption)
				Rows.click(row(ctx, case.caption))
				helpers.assert_eq(desk.keymap.values[case.value], false, case.caption)
				helpers.assert_eq(ctx.state[case.state], false, case.caption)
			end)
		end
	end)

	helpers.it("save nothing when the engine refuses or fails", function()
		for _, case in ipairs(TOGGLES) do
			for _, failure in ipairs({ "refuse", "throw" }) do
				Desk.run(function(desk, ctx)
					desk.keymap[failure][case.setter] = true
					helpers.assert_eq(Rows.click(row(ctx, case.caption)), false, case.caption)
					helpers.assert_eq(ctx.state[case.state], nil, case.caption)
					helpers.assert_eq({ desk.saves, desk.redraws }, { 0, 0 }, case.caption)
				end)
			end
		end
	end)

	helpers.it("redraw nothing when the choice could not be saved", function()
		for _, case in ipairs(TOGGLES) do
			Desk.run(function(desk, ctx)
				desk.save_answer = false
				helpers.assert_eq(Rows.click(row(ctx, case.caption)), false, case.caption)
				helpers.assert_eq(desk.redraws, 0, case.caption)
			end)
		end
	end)

	helpers.it("do nothing for an engine that lacks the setting", function()
		for _, case in ipairs(TOGGLES) do
			Desk.run(function(desk, ctx)
				desk.keymap[case.setter], desk.keymap[case.getter] = nil, nil
				helpers.assert_eq(row(ctx, case.caption).checked == true, false, case.caption)
				helpers.assert_eq(Rows.click(row(ctx, case.caption)), false, case.caption)
				helpers.assert_eq(desk.saves, 0, case.caption)
			end)
		end
	end)
end)

helpers.describe("the word reset choices", function()
	local CHOICES = {
		{ parent = "idle_reset", pick = "10 ", value = "idle_reset", state = "idle_reset_seconds", expected = 10 },
		{ parent = "cascade_max_arrows", pick = "7 ", value = "cascade", state = "cascade_max_arrows", expected = 7 },
		{ parent = "reminder_mode", pick = KEYS .. "reminder_mode.off", value = "reminder",
			state = "reminder_mode", expected = "off" },
		{ parent = "typed_sums", pick = KEYS .. "typed_sums.offer", value = "typed_sums",
			state = "typed_sums", expected = "offer" },
		{ parent = "quick_units", pick = KEYS .. "typed_sums.offer", value = "quick_units",
			state = "quick_units", expected = "offer" },
		{ parent = "quick_currencies", pick = KEYS .. "typed_sums.offer", value = "quick_currencies",
			state = "quick_currencies", expected = "offer" },
		{ parent = "quick_times", pick = KEYS .. "typed_sums.offer", value = "quick_times",
			state = "quick_times", expected = "offer" },
		{ parent = "quick_dates", pick = KEYS .. "typed_sums.offer", value = "quick_dates",
			state = "quick_dates", expected = "offer" },
		{ parent = "quick_numbers", pick = KEYS .. "typed_sums.offer", value = "quick_numbers",
			state = "quick_numbers", expected = "offer" },
		{ parent = "backspace_restore_window", pick = "500 ", value = "restore_window",
			state = "backspace_restore_window_ms", expected = 500 },
	}

	helpers.it("apply and save the picked one", function()
		for _, case in ipairs(CHOICES) do
			Desk.run(function(desk, ctx)
				desk.keymap.values.restore = true
				Rows.click(choice(ctx, case.parent, case.pick))
				helpers.assert_eq(desk.keymap.values[case.value], case.expected, case.parent)
				helpers.assert_eq(ctx.state[case.state], case.expected, case.parent)
				helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 }, case.parent)
				helpers.assert_eq(choice(ctx, case.parent, case.pick).checked, true, case.parent)
			end)
		end
	end)

	helpers.it("show the engine's value, or the saved one when the engine cannot say", function()
		Desk.run(function(desk, ctx)
			desk.keymap.get_idle_reset_seconds, desk.keymap.get_cascade_max_arrows = nil, nil
			desk.keymap.get_reminder_mode, desk.keymap.get_backspace_restore_window_ms = nil, nil
			desk.keymap.get_typed_sums, ctx.state.typed_sums = nil, "write"
			ctx.state.idle_reset_seconds, ctx.state.cascade_max_arrows = 3, 4
			ctx.state.reminder_mode, ctx.state.backspace_restore_window_ms = "off", 250
			helpers.assert_eq(choice(ctx, "idle_reset", "3 ").checked, true)
			helpers.assert_eq(choice(ctx, "cascade_max_arrows", "4 ").checked, true)
			helpers.assert_eq(choice(ctx, "reminder_mode", KEYS .. "reminder_mode.off").checked, true)
			helpers.assert_eq(choice(ctx, "typed_sums", KEYS .. "typed_sums.write").checked, true)
			helpers.assert_eq(choice(ctx, "backspace_restore_window", "250 ").checked, true)
		end)
	end)
end)

helpers.describe("the free entries", function()
	local ENTRIES = {
		{ parent = "idle_reset", custom = "idle_reset_custom", value = "idle_reset", setter = "set_idle_reset_seconds",
			state = "idle_reset_seconds", shown = "5", typed = "1,5", expected = 1.5 },
		{ parent = "backspace_restore_window", custom = "backspace_restore_window_custom", value = "restore_window",
			setter = "set_backspace_restore_window_ms", state = "backspace_restore_window_ms", shown = "2000",
			typed = "800", expected = 800 },
	}

	local function type_entry(desk, ctx, case, text)
		desk.keymap.values.restore = true
		desk.answers[#desk.answers + 1] = text and { text } or { cancel = true }
		return Rows.click(choice(ctx, case.parent, KEYS .. case.custom))
	end

	helpers.it("propose the value in force and apply the typed one", function()
		for _, case in ipairs(ENTRIES) do
			Desk.run(function(desk, ctx)
				helpers.assert_eq(type_entry(desk, ctx, case, case.typed), true)
				local prompt = desk.prompts[1]
				helpers.assert_eq(prompt.title, KEYS .. case.parent .. "_title")
				helpers.assert_eq(prompt.message, KEYS .. case.parent .. "_prompt")
				helpers.assert_eq(prompt.default, case.shown)
				helpers.assert_eq(prompt.cancel, "button.cancel")
				helpers.assert_eq(desk.keymap.values[case.value], case.expected)
				helpers.assert_eq(ctx.state[case.state], case.expected)
			end)
		end
	end)

	helpers.it("propose nothing when the value is unknown", function()
		for _, case in ipairs(ENTRIES) do
			Desk.run(function(desk, ctx)
				desk.keymap.values[case.value] = "?"
				type_entry(desk, ctx, case, nil)
				helpers.assert_eq(desk.prompts[1].default, "")
			end)
		end
	end)

	helpers.it("change nothing when canceled", function()
		for _, case in ipairs(ENTRIES) do
			Desk.run(function(desk, ctx)
				helpers.assert_eq(type_entry(desk, ctx, case, nil), false)
				helpers.assert_eq(desk.keymap.count(case.setter), 0)
				helpers.assert_eq(#desk.alerts, 0)
			end)
		end
	end)

	helpers.it("explain a refused value and keep the old one", function()
		for _, case in ipairs(ENTRIES) do
			Desk.run(function(desk, ctx)
				helpers.assert_eq(type_entry(desk, ctx, case, "soon"), false)
				helpers.assert_eq(desk.alerts[1].title, "dialog.value_check.title")
				helpers.assert_true(desk.alerts[1].message ~= nil and desk.alerts[1].message ~= "")
				helpers.assert_eq(desk.alerts[1].buttons[1], "button.ok")
				helpers.assert_eq(desk.keymap.count(case.setter), 0)
			end)
		end
	end)

	helpers.it("give a blank answer the shipped value back", function()
		local Manifest = require("menu.engine.manifest_reader")
		for _, case in ipairs(ENTRIES) do
			Desk.run(function(desk, ctx)
				helpers.assert_eq(type_entry(desk, ctx, case, ""), true)
				helpers.assert_eq(desk.keymap.values[case.value], Manifest.default_for("hotstrings." .. case.state))
			end)
		end
	end)
end)

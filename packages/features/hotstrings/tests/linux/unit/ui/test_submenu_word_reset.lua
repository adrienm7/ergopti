--- tests/unit/hotstrings/ui/test_submenu_word_reset.lua

--- ==============================================================================
--- MODULE: Hotstrings Submenu New-Word Test (Linux driver)
--- DESCRIPTION:
--- The rows saying when the engine forgets the current word, the Backspace undo
--- and its window, and the reminder: each value shown, each choice saved, and
--- each typed value accepted or refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.submenu_world")
local Owners = require("tests.support.hotstrings.submenu_owners")

local find, at = World.find, World.at

local IDLE, WINDOW = "menu.hotstrings.idle_reset:", "menu.hotstrings.backspace_restore_window:"
local ARROWS, REMINDER = "menu.hotstrings.cascade_max_arrows:", "menu.hotstrings.reminder_mode:"
local SUMS = "menu.hotstrings.typed_sums:"
local UNITS = "menu.hotstrings.quick_units:"
local CURRENCIES = "menu.hotstrings.quick_currencies:"
local TIMES = "menu.hotstrings.quick_times:"
local DATES = "menu.hotstrings.quick_dates:"
local NUMBERS = "menu.hotstrings.quick_numbers:"

--- The parameters submenu.
local function params(world) return at(world.rows(), "menu.hotstrings.params").menu end

--- The ticked entries of one choice submenu.
local function ticked(world, title)
	local found = {}
	for _, row in ipairs(at(params(world), title).menu) do
		if row.checked then found[#found + 1] = row.title end
	end
	return found
end

--- Each checkbox: its row, the state it reads and what a click calls.
local BOXES = {
	{ "menu.hotstrings.click_resets_word", "click_resets_word", "toggle_click_resets_word" },
	{ "menu.hotstrings.arrow_resets_word", "arrow_resets_word", "toggle_arrow_resets_word" },
	{ "menu.hotstrings.shortcut_resets_word", "shortcut_resets_word", "toggle_shortcut_resets_word" },
	{ "menu.hotstrings.tap_hold_resets_word", "tap_hold_resets_word", "toggle_tap_hold_resets_word" },
	{ "menu.hotstrings.magic_key_space_enabled", "magic_key_space_enabled", "toggle_magic_key_space_enabled" },
	{ "menu.hotstrings.quick_rates_daily", "quick_rates_daily", "toggle_quick_rates_daily" },
	{ "menu.hotstrings.backspace_restore_enabled", "backspace_restore_enabled", "toggle_backspace_restore_enabled" },
}

--- Each typed value: its choice row, prompt captions, initial text and writer.
local TYPED = {
	idle = { IDLE, "menu.hotstrings.idle_reset_custom", "menu.hotstrings.idle_reset_title",
		"menu.hotstrings.idle_reset_prompt", "set_idle_seconds", "hotstrings.idle_reset_seconds", "2.5", "7", 7,
		"Invalid idle delay '-1' — ignored (" },
	window = { WINDOW, "menu.hotstrings.backspace_restore_window_custom",
		"menu.hotstrings.backspace_restore_window_title", "menu.hotstrings.backspace_restore_window_prompt",
		"set_backspace_restore_window_ms", "hotstrings.backspace_restore_window_ms", "500", "750", 750,
		"Invalid Backspace undo window '-1' — ignored (" },
}

--- Clicks a free entry and answers its prompt.
local function typed(world, case, text)
	at(params(world), case[1], case[2]).fn()
	return world.prompts[#world.prompts].answer(text)
end

helpers.describe("new-word rows (linux)", function()
	helpers.it("keeps the context's header captions in the parameters", function()
		World.run(function(world)
			world.ctx.section_label = function(key) return "counted " .. key end
		end, function(world)
			helpers.assert_true(find(params(world), "counted menu.hotstrings.header_new_word") ~= nil,
				World.text(params(world)))
		end)
	end)

	helpers.it("ticks each checkbox from its setting and saves a click", function()
		for _, on in ipairs({ true, false }) do
			World.run(function(world)
				for _, case in ipairs(BOXES) do world.word[case[2]] = on end
			end, function(world)
				for _, case in ipairs(BOXES) do
					local row = at(params(world), case[1])
					helpers.assert_eq(row.checked, on, case[2])
					row.fn()
					helpers.assert_eq(#Owners.calls(world, case[3]), 1, case[3])
				end
				helpers.assert_eq(world.changes, #BOXES)
			end)
		end
	end)

	helpers.it("ticks the current value of each choice", function()
		World.run(nil, function(world)
			helpers.assert_eq(ticked(world, IDLE), { "2 menu.hotstrings.idle_reset_unit" })
			helpers.assert_eq(ticked(world, WINDOW), { "500 hs_config.unit_ms" })
			helpers.assert_eq(ticked(world, ARROWS), { "3 menu.hotstrings.cascade_max_arrows_unit" })
			helpers.assert_eq(ticked(world, REMINDER), { "menu.hotstrings.reminder_mode.strict" })
			helpers.assert_eq(ticked(world, SUMS), { "menu.hotstrings.typed_sums.write" })
			helpers.assert_eq(ticked(world, UNITS), { "menu.hotstrings.typed_sums.off" })
			helpers.assert_eq(ticked(world, CURRENCIES), { "menu.hotstrings.typed_sums.offer" })
			helpers.assert_eq(ticked(world, TIMES), { "menu.hotstrings.typed_sums.offer" })
			helpers.assert_eq(ticked(world, DATES), { "menu.hotstrings.typed_sums.offer" })
			helpers.assert_eq(ticked(world, NUMBERS), { "menu.hotstrings.typed_sums.offer" })
		end)
	end)

	helpers.it("saves a picked preset of each choice", function()
		local cases = {
			{ IDLE, "5 menu.hotstrings.idle_reset_unit", "set_idle_seconds", 5 },
			{ WINDOW, "1000 hs_config.unit_ms", "set_backspace_restore_window_ms", 1000 },
			{ ARROWS, "6 menu.hotstrings.cascade_max_arrows_unit", "set_cascade_max_arrows", 6 },
			{ REMINDER, "menu.hotstrings.reminder_mode.off", "set_reminder_mode", "off" },
			{ SUMS, "menu.hotstrings.typed_sums.offer", "set_answer_mode", "typed_sums", "offer" },
			{ UNITS, "menu.hotstrings.typed_sums.write", "set_answer_mode", "quick_units", "write" },
			{ CURRENCIES, "menu.hotstrings.typed_sums.off", "set_answer_mode", "quick_currencies", "off" },
			{ TIMES, "menu.hotstrings.typed_sums.off", "set_answer_mode", "quick_times", "off" },
			{ DATES, "menu.hotstrings.typed_sums.off", "set_answer_mode", "quick_dates", "off" },
			{ NUMBERS, "menu.hotstrings.typed_sums.off", "set_answer_mode", "quick_numbers", "off" },
		}
		for _, case in ipairs(cases) do
			World.run(nil, function(world)
				helpers.assert_eq(at(params(world), case[1], case[2]).fn(), true)
				helpers.assert_eq(Owners.calls(world, case[3]), { { case[4], case[5] } })
				helpers.assert_eq(world.changes, 1)
			end)
			World.run(function(world) world.answers[case[3]] = false end, function(world)
				helpers.assert_eq(at(params(world), case[1], case[2]).fn(), false)
				helpers.assert_eq(world.changes, 0)
			end)
			World.run(function(world) world.ctx.on_menu_changed = nil end, function(world)
				helpers.assert_eq(at(params(world), case[1], case[2]).fn(), true)
			end)
		end
	end)
end)

helpers.describe("typed new-word values (linux)", function()
	for name, case in pairs(TYPED) do
		helpers.it("prompts for a free " .. name .. " value with the current one", function()
			for opens, opened in pairs({ [true] = true, [false] = false, yes = false }) do
				World.run(function(world)
					world.opens = opens
					world.word.idle_seconds, world.word.backspace_restore_window_ms = 2.5, 500
				end, function(world)
					helpers.assert_eq(at(params(world), case[1], case[2]).fn(), opened)
					local prompt = world.prompts[1]
					helpers.assert_eq({ prompt.title, prompt.text, prompt.initial }, { case[3], case[4], case[7] })
				end)
			end
		end)

		helpers.it("saves a typed " .. name .. " value and resets a blank one", function()
			World.run(nil, function(world)
				helpers.assert_eq(typed(world, case, case[8]), true)
				helpers.assert_eq(typed(world, case, ""), true)
				local default = require("menu.engine.manifest_reader").default_for(case[6])
				helpers.assert_eq(Owners.calls(world, case[5]), { { case[9] }, { default } })
				helpers.assert_eq(world.errors, {})
				helpers.assert_eq(world.changes, 2)
			end)
		end)

		helpers.it("saves nothing for a canceled or refused " .. name .. " value", function()
			World.run(nil, function(world)
				helpers.assert_eq(typed(world, case, nil), false)
				helpers.assert_eq(world.errors, {})
				helpers.assert_eq(typed(world, case, "-1"), false)
				helpers.assert_eq(Owners.calls(world, case[5]), {})
				helpers.assert_eq(#world.errors, 1)
				helpers.assert_eq(world.errors[1][2], "dialog.value_check.title")
				helpers.assert_contains(world.errors[1][1], "dialog.value_check")
				helpers.assert_contains(World.logged(world, "warn")[1], case[10])
			end)
		end)
	end

	helpers.it("keeps the submenu's own commands and state readers for declared rows", function()
		World.run(function(world)
			world.manifest = function(root)
				table.insert(root.hotstrings_params_group, { type = "check", id = "scope_clear", i18n = "context.row",
					checked_when = { "hotstrings_enabled" } })
			end
		end, function(world)
			local row = at(params(world), "context.row")
			helpers.assert_eq(row.checked, true)
			row.fn()
			helpers.assert_eq(Owners.calls(world, "scope_apply")[1][1], "clear")
		end)
	end)
end)

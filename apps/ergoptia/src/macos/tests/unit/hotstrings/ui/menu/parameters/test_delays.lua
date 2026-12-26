--- tests/unit/hotstrings/ui/menu/parameters/test_delays.lua

--- ==============================================================================
--- MODULE: Hotstring Delay Rows
--- DESCRIPTION:
--- The delay submenu of the hotstring parameters: what each row reads, what its
--- prompt proposes and what a typed answer changes in the engine, in the two
--- files and on screen.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local DEFAULT_MARK = "menu.settings.default_indicator"
local KEYS = "menu.hotstrings."

-- The row of each delay, the engine key it writes and what it ships with.
local ENGINE_ROWS = {
	{ caption = KEYS .. "tooltip_ai_acceptance", key = "llm_prediction", ms = 600 },
	{ caption = KEYS .. "tooltip_autocompletion", key = "dynamichotstrings", ms = 1500 },
}
local CATEGORY_ROWS = {
	{ caption = KEYS .. "delay_magic_key", key = "STAR_TRIGGER", category = "magickey" },
	{ caption = KEYS .. "delay_autocorrection", key = "autocorrection", category = "autocorrection" },
}

local function delays(ctx)
	local Management = require("hotstrings.ui.menu.management")
	return Rows.get(Management.build_management(ctx).menu, KEYS .. "delays_colors").menu
end

local function answer(desk, row, text)
	desk.answers[#desk.answers + 1] = text == nil and { cancel = true } or { text }
	return Rows.click(row)
end

helpers.describe("delay rows read the delay in force", function()
	helpers.it("shows every delay in milliseconds and marks the untouched ones", function()
		Desk.run(function(_, ctx)
			local rows = delays(ctx)
			helpers.assert_eq(Rows.get(rows, KEYS .. "tooltip_default").title,
				KEYS .. "tooltip_default: 900 ms" .. DEFAULT_MARK)
			for _, case in ipairs(ENGINE_ROWS) do
				helpers.assert_eq(Rows.get(rows, case.caption).title, case.caption .. ": " .. case.ms .. " ms" .. DEFAULT_MARK)
			end
			for _, case in ipairs(CATEGORY_ROWS) do
				helpers.assert_eq(Rows.get(rows, case.caption).title, case.caption .. ": 750 ms" .. DEFAULT_MARK)
			end
		end)
	end)

	helpers.it("drops the default mark once the user chose a delay, and names a zero delay", function()
		Desk.run(function(desk, ctx)
			ctx.state.expansion_delay = 0
			ctx.state.delays.llm_prediction = 0.2345
			desk.store.overrides.magickey = 0.3
			desk.store.overrides.autocorrection = 0
			local rows = delays(ctx)
			helpers.assert_eq(Rows.get(rows, KEYS .. "tooltip_default").title,
				KEYS .. "tooltip_default: " .. KEYS .. "infinite")
			helpers.assert_eq(Rows.get(rows, KEYS .. "tooltip_ai_acceptance").title,
				KEYS .. "tooltip_ai_acceptance: 235 ms")
			helpers.assert_eq(Rows.get(rows, KEYS .. "delay_magic_key").title, KEYS .. "delay_magic_key: 300 ms")
			helpers.assert_eq(Rows.get(rows, KEYS .. "delay_autocorrection").title,
				KEYS .. "delay_autocorrection: " .. KEYS .. "infinite")
		end)
	end)

	helpers.it("falls back to the shipped delay when the file holds text", function()
		Desk.run(function(_, ctx)
			ctx.state.expansion_delay = "soon"
			ctx.state.delays.dynamichotstrings = "later"
			local rows = delays(ctx)
			helpers.assert_eq(Rows.get(rows, KEYS .. "tooltip_default").title,
				KEYS .. "tooltip_default: 900 ms" .. DEFAULT_MARK)
			helpers.assert_eq(Rows.get(rows, KEYS .. "tooltip_autocompletion").title,
				KEYS .. "tooltip_autocompletion: 1500 ms" .. DEFAULT_MARK)
		end)
	end)

	helpers.it("grays a row whose delay is unknown instead of inventing one", function()
		Desk.run(function(desk, ctx)
			desk.keymap.DELAYS_DEFAULT = {}
			desk.store.resolve = function() return {} end
			local rows = delays(ctx)
			for _, caption in ipairs({ "tooltip_ai_acceptance", "delay_magic_key", "delay_autocorrection" }) do
				local row = Rows.get(rows, KEYS .. caption)
				helpers.assert_eq(row.title, KEYS .. caption .. ": " .. KEYS .. "missing_value")
				helpers.assert_eq(row.disabled, true, caption)
				helpers.assert_eq(Rows.action(row), nil, caption)
			end
		end)
	end)

	helpers.it("offers only the rows whose shipped delays the engine knows", function()
		Desk.run(function(desk, ctx)
			desk.keymap.DELAYS_DEFAULT = nil
			local rows = delays(ctx)
			helpers.assert_true(Rows.find(rows, KEYS .. "tooltip_default") ~= nil)
			helpers.assert_eq(Rows.find(rows, KEYS .. "tooltip_ai_acceptance"), nil)
			helpers.assert_eq(Rows.find(rows, KEYS .. "delay_magic_key"), nil)
		end)
		Desk.run(function(desk, ctx)
			desk.keymap.DEFAULT_STATE = nil
			helpers.assert_eq(Rows.find(delays(ctx), KEYS .. "tooltip_default"), nil, "no base delay is known")
		end)
		Desk.run(function(desk, ctx)
			desk.keymap.BASE_DELAY_SEC_DEFAULT = 0.4
			helpers.assert_eq(Rows.get(delays(ctx), KEYS .. "tooltip_default").title,
				KEYS .. "tooltip_default: 400 ms" .. DEFAULT_MARK)
		end)
	end)
end)

helpers.describe("typing a delay of the engine", function()
	helpers.it("proposes the current value and applies the typed one at once", function()
		for _, case in ipairs(ENGINE_ROWS) do
			Desk.run(function(desk, ctx)
				answer(desk, Rows.get(delays(ctx), case.caption), "250")
				local prompt = desk.prompts[1]
				helpers.assert_eq(prompt.title, case.caption, "the prompt is titled by the delay")
				helpers.assert_eq(prompt.message, KEYS .. "delay_prompt")
				helpers.assert_eq(prompt.default, tostring(case.ms))
				helpers.assert_eq(prompt.cancel, "common.cancel")
				helpers.assert_eq(ctx.state.delays[case.key], 0.25)
				helpers.assert_eq(desk.keymap.delays[case.key], 0.25)
				helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
			end)
		end
	end)

	helpers.it("gives a blank answer the shipped delay back", function()
		Desk.run(function(desk, ctx)
			ctx.state.delays.llm_prediction = 3
			answer(desk, Rows.get(delays(ctx), KEYS .. "tooltip_ai_acceptance"), "")
			helpers.assert_eq(desk.keymap.delays.llm_prediction, 0.6)
		end)
	end)

	helpers.it("changes nothing when the prompt is canceled", function()
		Desk.run(function(desk, ctx)
			answer(desk, Rows.get(delays(ctx), KEYS .. "tooltip_ai_acceptance"), nil)
			helpers.assert_eq(ctx.state.delays.llm_prediction, nil)
			helpers.assert_eq({ desk.saves, desk.redraws, desk.keymap.count("set_delay") }, { 0, 0, 0 })
		end)
	end)

	helpers.it("says why an unreadable delay is refused and keeps the old one", function()
		Desk.run(function(desk, ctx)
			answer(desk, Rows.get(delays(ctx), KEYS .. "tooltip_ai_acceptance"), "soon")
			helpers.assert_eq(desk.notices[1][1], "dialog.value_check.title")
			helpers.assert_eq(desk.notices[1][3], "error")
			helpers.assert_true(desk.notices[1][2] ~= nil and desk.notices[1][2] ~= "")
			helpers.assert_eq(ctx.state.delays.llm_prediction, nil)
			helpers.assert_eq({ desk.saves, desk.redraws }, { 0, 0 })
		end)
	end)

	helpers.it("does not redraw when the delay could not be saved", function()
		Desk.run(function(desk, ctx)
			desk.save_answer = false
			helpers.assert_eq(answer(desk, Rows.get(delays(ctx), KEYS .. "tooltip_ai_acceptance"), "250"), false)
			helpers.assert_eq(desk.redraws, 0)
		end)
	end)

	helpers.it("hands the base delay to its own owner, which saves it", function()
		Desk.run(function(desk, ctx)
			local committed, accepted = {}, true
			ctx.commit_base_delay = function(seconds) committed[#committed + 1] = seconds return accepted end
			helpers.assert_eq(answer(desk, Rows.get(delays(ctx), KEYS .. "tooltip_default"), "400"), true)
			helpers.assert_eq(committed, { 0.4 })
			helpers.assert_eq(desk.prompts[1].default, "900")
			helpers.assert_eq({ desk.saves, desk.redraws }, { 0, 1 })
			accepted = false
			helpers.assert_eq(answer(desk, Rows.get(delays(ctx), KEYS .. "tooltip_default"), "500"), false)
			helpers.assert_eq(desk.redraws, 1, "a refused base delay redraws nothing")
			ctx.commit_base_delay = nil
			helpers.assert_eq(answer(desk, Rows.get(delays(ctx), KEYS .. "tooltip_default"), "600"), false)
			helpers.assert_eq(desk.redraws, 1, "without an owner nothing changes")
		end)
	end)
end)

helpers.describe("typing the delay of a hotstring category", function()
	helpers.it("stores it as the category's own delay and applies it", function()
		for _, case in ipairs(CATEGORY_ROWS) do
			Desk.run(function(desk, ctx)
				answer(desk, Rows.get(delays(ctx), case.caption), "250")
				helpers.assert_eq(desk.prompts[1].title, case.caption)
				helpers.assert_eq(desk.prompts[1].default, "750")
				helpers.assert_eq(desk.prompts[1].cancel, "common.cancel")
				helpers.assert_eq(desk.store.overrides, { [case.category] = 0.25 })
				helpers.assert_eq(desk.keymap.delays, { [case.key] = 0.25 })
				helpers.assert_eq(desk.redraws, 1)
			end)
		end
	end)

	helpers.it("changes nothing when canceled or unreadable", function()
		for _, typed in ipairs({ { nil }, { "soon" } }) do
			Desk.run(function(desk, ctx)
				answer(desk, Rows.get(delays(ctx), KEYS .. "delay_magic_key"), typed[1])
				helpers.assert_eq(desk.store.overrides, {})
				helpers.assert_eq({ desk.redraws, desk.keymap.count("set_delay") }, { 0, 0 })
				helpers.assert_eq(#desk.notices, typed[1] and 1 or 0)
			end)
		end
	end)

	helpers.it("removes the category's own delay on a blank answer", function()
		Desk.run(function(desk, ctx)
			desk.store.overrides.magickey = 0.3
			answer(desk, Rows.get(delays(ctx), KEYS .. "delay_magic_key"), "")
			helpers.assert_eq(desk.store.overrides, {})
			helpers.assert_eq(desk.keymap.delays.STAR_TRIGGER, 0.75)
		end)
	end)

	helpers.it("applies nothing when nothing is inherited after the removal", function()
		for _, inherited in ipairs({ {}, false }) do
			Desk.run(function(desk, ctx)
				local rows = delays(ctx)
				desk.store.resolve = function() return inherited or nil end
				helpers.assert_eq(answer(desk, Rows.get(rows, KEYS .. "delay_magic_key"), ""), false)
				helpers.assert_eq({ desk.redraws, desk.keymap.count("set_delay") }, { 0, 0 })
			end)
		end
	end)
end)

helpers.describe("the delay settings window", function()
	local function open_window(desk, ctx)
		local window = { opened = 0 }
		window.open = function() window.opened = window.opened + 1 end
		package.loaded["hotstrings.ui.hotstrings_config_window"] = window
		Rows.click(Rows.get(delays(ctx), KEYS .. "config_item"))
		return window
	end

	helpers.it("opens it and redraws the menu when a delay changes there", function()
		Desk.run(function(desk, ctx)
			local window = open_window(desk, ctx)
			helpers.assert_eq(window.opened, 1)
			window._on_config_changed()
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
			desk.save_answer = false
			helpers.assert_eq(window._on_config_changed(), false)
			helpers.assert_eq(desk.redraws, 1)
			package.loaded["hotstrings.ui.hotstrings_config_window"] = nil
		end)
	end)
end)

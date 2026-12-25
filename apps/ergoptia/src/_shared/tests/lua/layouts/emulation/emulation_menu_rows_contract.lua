--- _shared/tests/lua/layouts/emulation/emulation_menu_rows_contract.lua

--- ==============================================================================
--- MODULE: Layout Emulation Menu Rows Contract
--- DESCRIPTION:
--- The rows of layouts/engine/emulation/menu.lua: the layouts offered and their
--- order, the single ticked one, what the picker greys and why, and the game
--- keys submenu of the application in front.
--- ==============================================================================

local Menu = require("layouts.engine.emulation.menu")

local M = {}

local function t(key) return key end

-- The second built-in choice, named by production (it carries the product name).
local PLUS = Menu.BUILTIN[3]
local BUILT_INS = "ergopti " .. PLUS.value

--- Options over a catalogue of registry and installed layouts.
local function options(over)
	local env = { chosen = {}, saved_chosen = {}, opened = {} }
	local opts = {
		t = t, fold = { ["é"] = "e" }, settings = { recents = {} },
		snapshot = {
			index = { layouts = {
				{ id = "cold", name = "Colemak" }, { id = "bepo", name = "bépo" }, { id = "azer", name = "Azer" },
				{ id = "ergopti", name = "built in" }, { id = PLUS.value, name = "built in" }, "junk", { id = 4 },
				{ id = "far", distribution = "download" }, { id = "got", name = "Got", distribution = "download" },
			} },
			installed = { got = { name = "Got" }, mine = { name = "Mine" }, bare = {}, ergopti = { name = "x" },
				[PLUS.value] = { name = "y" } },
		},
		saved = {
			composer_id = "composed",
			list = function() return env.saved_list or {} end,
			choose = function(file) env.saved_chosen[#env.saved_chosen + 1] = file; return "saved committed" end,
		},
		choose = function(value) env.chosen[#env.chosen + 1] = value; return "committed" end,
		open_picker = function(request) env.opened[#env.opened + 1] = request; return "opened" end,
		others_rows = function(open) env.open = open; return { { label = "others" } } end,
	}
	for key, value in pairs(over or {}) do opts[key] = value end
	return opts, env
end

local function field(list, name)
	local out = {}
	for _, row in ipairs(list) do out[#out + 1] = tostring(row[name]) end
	return table.concat(out, " ")
end

local function picker_cases(helpers)
	helpers.it("offers the built-ins then every other layout in accent-folded order", function()
		local result = Menu.picker_choices((options()))
		helpers.assert_eq(field(result, "id"), BUILT_INS .. " azer bare bepo cold far got mine")
		helpers.assert_eq(field(result, "label"), "onboarding.layout.emulated_ergopti "
			.. PLUS.label_key .. " Azer bare bépo Colemak far Got Mine")
		for _, row in ipairs(result) do
			helpers.assert_eq(row.current, false, row.id)
			helpers.assert_eq(row.disabled, row.id == "far" and true or nil, row.id)
			helpers.assert_eq(row.reason, row.id == "far" and "emulation_picker.reason.download_first" or nil)
		end
	end)

	helpers.it("ticks the one layout the selection names", function()
		for _, case in ipairs({ { "ergopti", "ergopti" }, { PLUS.value, PLUS.value }, { "cold", "cold" } }) do
			local result = Menu.picker_choices((options({ settings = { id = case[1] } })))
			local current = {}
			for _, row in ipairs(result) do if row.current then current[#current + 1] = row.id end end
			helpers.assert_eq(table.concat(current, " "), case[2])
		end
		local result = Menu.picker_choices((options({ settings = { id = "gone" } })))
		helpers.assert_eq(result[#result].id, "gone")
		helpers.assert_eq(result[#result].label, "gone")
		helpers.assert_eq(result[#result].current, true)
	end)

	helpers.it("works from no catalogue at all", function()
		local opts = options()
		opts.snapshot = nil
		helpers.assert_eq(field(Menu.picker_choices(opts), "id"), BUILT_INS)
		opts.snapshot = { index = "x", installed = "y" }
		helpers.assert_eq(field(Menu.picker_choices(opts), "id"), BUILT_INS)
	end)
end

local SAVED = {
	{ file = "z.toml", name = "Zed", emulable = true },
	{ file = "b.toml", name = "bravo", emulable = false, reason = "not_compiled", composed = true },
	{ file = "r.toml", name = "Refused", emulable = false, reason = "refused" },
	{ file = "u.toml", name = "Unread", emulable = false, reason = "unreadable" },
	{ file = "a.toml", name = "Alpha", emulable = true, composed = true },
}

local function saved_cases(helpers)
	helpers.it("names the second built-in as the settings do", function()
		local variants = require("layouts.engine.emulation.settings").VARIANT_LAYOUTS
		helpers.assert_eq(variants[PLUS.value], PLUS.value)
		helpers.assert_eq(PLUS.label_key, "onboarding.layout.emulated_" .. PLUS.value)
	end)

	helpers.it("orders saved sources of one name by their file", function()
		local opts, env = options({ snapshot = {} })
		env.saved_list = { { file = "b", name = "Same", emulable = true }, { file = "a", name = "Same", emulable = true },
			{ file = "c", name = "Same", emulable = true } }
		helpers.assert_eq(field(Menu.picker_choices(opts), "id"), BUILT_INS .. " saved:a saved:b saved:c")
	end)

	helpers.it("lists saved sources after the built-ins, greyed with their reason", function()
		local opts, env = options({ snapshot = {} })
		env.saved_list = SAVED
		local result = Menu.picker_choices(opts)
		helpers.assert_eq(field(result, "id"),
			BUILT_INS .. " saved:a.toml saved:b.toml saved:r.toml saved:u.toml saved:z.toml")
		helpers.assert_eq(field({ result[3], result[4], result[7] }, "reason"),
			"nil emulation_picker.reason.not_compiled nil")
		helpers.assert_eq(result[5].reason, "emulation_picker.reason.refused")
		helpers.assert_eq(result[6].reason, "emulation_picker.reason.unreadable")
		for index, disabled in pairs({ [4] = true, [5] = true, [6] = true }) do
			helpers.assert_eq(result[index].disabled, disabled)
			helpers.assert_eq(result[index].current, false)
		end
		helpers.assert_nil(result[3].disabled)
		helpers.assert_eq(result[3].current, false, "the composed slot is not the layout in force")
		env.saved_list = { { file = "x", name = "x", emulable = false, reason = "other" } }
		local listed, reason = pcall(Menu.picker_choices, opts)
		helpers.assert_eq(listed, false)
		helpers.assert_contains(tostring(reason), "unknown reason: other")
	end)

	helpers.it("ticks the saved source in force instead of the composed slot", function()
		for _, case in ipairs({
			{ snapshot = { index = { layouts = { { id = "composed", name = "Composed" } } } }, composed = true,
				ticked = "saved:a.toml", listed = BUILT_INS .. " saved:a.toml composed" },
			{ snapshot = {}, composed = true, ticked = "saved:a.toml", listed = BUILT_INS .. " saved:a.toml" },
			{ snapshot = {}, composed = false, ticked = "composed", listed = BUILT_INS .. " saved:a.toml composed" },
		}) do
			local opts, env = options({ snapshot = case.snapshot, settings = { id = "composed" } })
			env.saved_list = { { file = "a.toml", name = "Alpha", emulable = true, composed = case.composed } }
			local result = Menu.picker_choices(opts)
			helpers.assert_eq(field(result, "id"), case.listed)
			for _, row in ipairs(result) do helpers.assert_eq(row.current, row.id == case.ticked, row.id) end
		end
	end)

	helpers.it("needs the whole saved sources port", function()
		for _, missing in ipairs({ "list", "choose", "composer_id" }) do
			local opts = options()
			opts.saved[missing] = nil
			local built, reason = pcall(Menu.picker_choices, opts)
			helpers.assert_eq(built, false, missing)
			helpers.assert_contains(tostring(reason), "needs its saved layout sources port")
			helpers.assert_eq(pcall(Menu.choice_rows, opts), false, missing)
		end
		local opts = options()
		opts.saved = "port"
		helpers.assert_eq(pcall(Menu.picker_choices, opts), false)
	end)
end

local function row_cases(helpers)
	helpers.it("shows none and the recent offered layouts as one radio group", function()
		local opts, env = options({ settings = { id = "cold", recents = { "far", "bepo" } } })
		local rows = Menu.choice_rows(opts)
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq(rows[1].label, "menu.layout.emulated_layout: Colemak")
		local items = rows[1].items
		helpers.assert_eq(field(items, "label"), "onboarding.layout.emulated_none Colemak bépo others")
		helpers.assert_eq(field({ items[1], items[2], items[3] }, "checked"), "false true false")
		helpers.assert_eq(items[2].radio, true)
		items[1].action()
		items[3].action()
		helpers.assert_eq(table.concat(env.chosen, " "), "none bepo")
	end)

	helpers.it("keeps a download-only layout in force and marks a failed emulation", function()
		local opts = options({ settings = { id = "far" }, status = { error = "why" } })
		local rows = Menu.choice_rows(opts)
		helpers.assert_eq(rows[1].label, "menu.layout.emulated_layout: far — menu.layout.emulation_failed")
		helpers.assert_eq(rows[1].items[2].label, "far")
		opts.status = { active = true }
		helpers.assert_eq(Menu.choice_rows(opts)[1].label, "menu.layout.emulated_layout: far")
	end)

	helpers.it("opens the picker whose choice writes the saved source or the layout", function()
		local opts, env = options()
		Menu.choice_rows(opts)
		helpers.assert_eq(env.open(), "opened")
		local request = env.opened[1]
		helpers.assert_eq(#request.choices(), #Menu.picker_choices(opts))
		helpers.assert_eq(request.choose("saved:a.toml"), "saved committed")
		helpers.assert_eq(request.choose("cold"), "committed")
		helpers.assert_eq(env.saved_chosen[1], "a.toml")
		helpers.assert_eq(env.chosen[1], "cold")
	end)

	helpers.it("needs its actions and the menu template", function()
		for _, missing in ipairs({ "choose", "open_picker", "others_rows" }) do
			local opts = options()
			opts[missing] = nil
			local ok, failure = pcall(Menu.choice_rows, opts)
			helpers.assert_eq(ok, false, missing)
			helpers.assert_true(tostring(failure):find("choose and open_picker", 1, true) ~= nil)
		end
		local opts = options()
		opts.others_rows = function() return nil end
		local ok, failure = pcall(Menu.choice_rows, opts)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(failure):find("layout_emulation_others_commands", 1, true) ~= nil)
	end)

	helpers.it("draws a switch that writes the opposite of what it shows", function()
		for _, case in ipairs({ { true, true }, { false, false }, { "yes", false } }) do
			local written = {}
			local row = Menu.switch_row({ t = t, label_key = "k", checked = case[1],
				toggle = function(value) written[#written + 1] = value end })
			helpers.assert_eq(row.label, "k")
			helpers.assert_eq(row.checked, case[2])
			row.action()
			helpers.assert_eq(written[1], not case[2])
		end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("layout emulation menu: layouts offered (shared contract)", function()
		picker_cases(helpers)
		saved_cases(helpers)
	end)
	helpers.describe("layout emulation menu: rows (shared contract)", function()
		row_cases(helpers)
	end)
	require("tests.lua.layouts.emulation.game_keys_menu_rows_contract").register(helpers)
end

return M

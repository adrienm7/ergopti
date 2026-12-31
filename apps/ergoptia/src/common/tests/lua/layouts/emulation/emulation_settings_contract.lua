--- common/tests/lua/layouts/emulation/emulation_settings_contract.lua

--- ==============================================================================
--- MODULE: Layout Emulation Settings Contract
--- DESCRIPTION:
--- Pins what layouts/engine/emulation/settings.lua reads from a parsed
--- config.toml (each leaf, its default when absent or outdated), which layout
--- the stored selection names, what a menu choice writes, and which copy of a
--- layout is emulated.
--- ==============================================================================

local Settings = require("layouts.engine.emulation.settings")
local KEY = require("settings._generated.keys").KEY

local M = {}

-- The second built-in variant, named by production (it carries the product name).
local PLUS
for variant, layout in pairs(Settings.VARIANT_LAYOUTS) do
	if layout and variant ~= "ergopti" then PLUS = variant end
end

local DEFAULTS = {
	[KEY.LAYOUT_EMULATED_LAYOUT] = "", [KEY.LAYOUT_EMULATED_LAYOUT_RECENTS] = {},
	[KEY.LAYOUT_ERGOPTI_VARIANT] = "none", [KEY.LAYOUT_ERGOPTI_BASE] = true, [KEY.LAYOUT_ERGOPTI_ALT_GR] = true,
	[KEY.LAYOUT_EMULATE_NUMBER_ROW] = true, [KEY.LAYOUT_EMULATE_TOP_ROW] = true,
	[KEY.LAYOUT_EMULATE_HOME_ROW] = true, [KEY.LAYOUT_EMULATE_BOTTOM_ROW] = true,
	[KEY.LAYOUT_DIRECT_ACCESS_DIGITS] = "native", [KEY.LAYOUT_NUMBER_ROW_REORDER_EDGES] = false,
	[KEY.LAYOUT_SHORTCUT_LAYOUT] = "own",
}

local function default_for(path) return DEFAULTS[path] end

--- Resolves a [layout] section, returning the settings and the outdated reports.
local function resolve(section)
	local reports = {}
	local settings = Settings.resolve({ layout = section }, default_for, function(segments, detail)
		reports[#reports + 1] = { table.concat(segments, "."), detail }
	end)
	return settings, reports
end

local function read_cases(helpers)
	helpers.it("reads an empty configuration as the manifest defaults, selecting nothing", function()
		for _, config in ipairs({ {}, { layout = {} }, { layout = "junk" } }) do
			local settings = Settings.resolve(config, default_for)
			helpers.assert_nil(settings.id)
			helpers.assert_eq(settings.base, true)
			helpers.assert_eq(settings.alt_gr, true)
			helpers.assert_eq(settings.number_row, "native")
			helpers.assert_eq(settings.edges, false)
			helpers.assert_eq(settings.shortcut_layout, "own")
			helpers.assert_eq(#settings.recents, 0)
			for _, row in ipairs({ "number_row", "top_row", "home_row", "bottom_row" }) do
				helpers.assert_eq(settings.layout["emulate_" .. row], true, row)
			end
		end
	end)

	helpers.it("takes each stored leaf, a stored false included", function()
		local recents = { "bepo" }
		local settings, reports = resolve({
			emulated_layout = "bepo", emulated_layout_recents = recents, ergopti_base = false,
			ergopti_alt_gr = false, emulate_number_row = false, emulate_top_row = false,
			emulate_home_row = false, emulate_bottom_row = false, direct_access_digits = "digits",
			number_row_reorder_edges = true, shortcut_layout = "qwerty",
		})
		helpers.assert_eq(#reports, 0)
		helpers.assert_eq(settings.id, "bepo")
		helpers.assert_true(settings.recents == recents)
		helpers.assert_eq(settings.base, false)
		helpers.assert_eq(settings.alt_gr, false)
		helpers.assert_eq(settings.number_row, "digits")
		helpers.assert_eq(settings.edges, true)
		helpers.assert_eq(settings.shortcut_layout, "qwerty")
		for _, row in ipairs({ "number_row", "top_row", "home_row", "bottom_row" }) do
			helpers.assert_eq(settings.layout["emulate_" .. row], false, row)
		end
	end)

	helpers.it("reports a leaf in another shape and reads its default", function()
		local cases = {
			{ "emulated_layout", "Bepo" }, { "emulated_layout", "1a" }, { "emulated_layout", 4 },
			{ "emulated_layout_recents", "bepo" }, { "ergopti_variant", "other" }, { "ergopti_base", "yes" },
			{ "ergopti_alt_gr", 1 }, { "emulate_number_row", "no" }, { "emulate_top_row", 0 },
			{ "emulate_home_row", "x" }, { "emulate_bottom_row", {} }, { "direct_access_digits", "letters" },
			{ "number_row_reorder_edges", "on" }, { "shortcut_layout", "dvorak" },
		}
		for _, case in ipairs(cases) do
			local settings, reports = resolve({ [case[1]] = case[2] })
			helpers.assert_eq(#reports, 1, case[1])
			helpers.assert_eq(reports[1][1], "layout." .. case[1])
			helpers.assert_true(type(reports[1][2]) == "string" and reports[1][2] ~= "")
			helpers.assert_eq(settings.base, true)
			helpers.assert_nil(settings.id)
			helpers.assert_eq(settings.number_row, "native")
			helpers.assert_eq(settings.shortcut_layout, "own")
		end
		-- Without a sink the outdated leaf still reads as its default.
		helpers.assert_eq(Settings.resolve({ layout = { ergopti_base = "yes" } }, default_for).base, true)
	end)

	helpers.it("admits an enum value written in another case", function()
		local settings, reports = resolve({ ergopti_variant = PLUS:upper() })
		helpers.assert_eq(#reports, 0)
		helpers.assert_eq(settings.id, PLUS)
	end)

end

local function selection_cases(helpers)
	helpers.it("names the layout of the selection alone", function()
		for _, case in ipairs({
			{ {}, nil },
			{ { ergopti_variant = "ergopti" }, "ergopti" },
			{ { ergopti_variant = PLUS }, PLUS },
			{ { ergopti_variant = "none" }, nil },
			{ { ergopti_variant = "ergopti", emulated_layout = "a_2" }, "a_2" },
			{ { ergopti_variant = "ergopti", emulated_layout = "" }, "ergopti" },
		}) do
			helpers.assert_eq((resolve(case[1])).id, case[2])
		end
	end)

	helpers.it("refuses to resolve without a configuration, defaults or a valid default", function()
		for _, case in ipairs({ { nil, default_for, "parsed configuration" }, { {}, nil, "manifest defaults" } }) do
			local refused, reason = pcall(Settings.resolve, case[1], case[2])
			helpers.assert_eq(refused, false)
			helpers.assert_true(tostring(reason):find(case[3], 1, true) ~= nil, tostring(reason))
		end
		local ok, failure = pcall(Settings.resolve, {}, function(path)
			if path == KEY.LAYOUT_ERGOPTI_BASE then return "yes" end
			return DEFAULTS[path]
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(failure), "The manifest default of " .. KEY.LAYOUT_ERGOPTI_BASE
			.. " is invalid: the value is not a boolean")
	end)

	helpers.it("is active with a selected layout and at least one layer", function()
		for _, case in ipairs({
			{ { id = "a", base = true, alt_gr = true }, true },
			{ { id = "a", base = true, alt_gr = false }, true },
			{ { id = "a", base = false, alt_gr = true }, true },
			{ { id = "a", base = false, alt_gr = false }, false },
			{ { base = true, alt_gr = true }, false },
		}) do
			helpers.assert_eq(Settings.active(case[1]), case[2])
		end
		helpers.assert_eq(Settings.active(nil), false)
	end)
end

local function write_cases(helpers)
	helpers.it("reads the value of every menu switch", function()
		local settings = { base = true, alt_gr = false, layout = { emulate_number_row = true,
			emulate_top_row = false, emulate_home_row = true, emulate_bottom_row = false } }
		for path, expected in pairs({
			[KEY.LAYOUT_ERGOPTI_BASE] = true, [KEY.LAYOUT_ERGOPTI_ALT_GR] = false,
			[KEY.LAYOUT_EMULATE_NUMBER_ROW] = true, [KEY.LAYOUT_EMULATE_TOP_ROW] = false,
			[KEY.LAYOUT_EMULATE_HOME_ROW] = true, [KEY.LAYOUT_EMULATE_BOTTOM_ROW] = false,
		}) do
			helpers.assert_eq(Settings.switch_value(settings, path), expected, path)
		end
		helpers.assert_eq(Settings.switch_value({ base = false, alt_gr = true, layout = {} }, KEY.LAYOUT_ERGOPTI_ALT_GR), true)
		local known, reason = pcall(Settings.switch_value, settings, KEY.LAYOUT_EMULATED_LAYOUT)
		helpers.assert_eq(known, false)
		helpers.assert_contains(tostring(reason), "Not a layout emulation switch: " .. KEY.LAYOUT_EMULATED_LAYOUT)
	end)

	helpers.it("writes the selection leaves of a choice and its place among the recent ones", function()
		for _, case in ipairs({
			{ "none", "", "none" }, { "ergopti", "", "ergopti" }, { PLUS, "", PLUS },
			{ "bepo", "bepo", nil },
		}) do
			local values = Settings.choice_values(case[1])
			helpers.assert_eq(values[KEY.LAYOUT_EMULATED_LAYOUT], case[2])
			helpers.assert_eq(values[KEY.LAYOUT_ERGOPTI_VARIANT], case[3])
			helpers.assert_nil(values[KEY.LAYOUT_EMULATED_LAYOUT_RECENTS])
		end
		local function from(id, recents) return { id = id, recents = recents } end
		local values = Settings.choice_values("bepo", from("ergol", { "ergol" }))
		local recents = values[KEY.LAYOUT_EMULATED_LAYOUT_RECENTS]
		helpers.assert_eq(recents[1], "bepo")
		helpers.assert_eq(recents[2], "ergol")
		helpers.assert_nil(Settings.choice_values("none", from("ergol", { "ergol" }))[KEY.LAYOUT_EMULATED_LAYOUT_RECENTS],
			"turning the emulation off writes no list that stays the same")
		local left = Settings.choice_values("none", from("ergopti", { "ergol" }))[KEY.LAYOUT_EMULATED_LAYOUT_RECENTS]
		helpers.assert_eq(table.concat(left, " "), "ergopti ergol", "a layout nothing recorded is not lost")
		for _, choice in ipairs({ "Bad", "", "1a" }) do
			helpers.assert_nil(Settings.choice_values(choice, from(nil, { "ergol" })), choice)
		end
		helpers.assert_nil(Settings.choice_values(3))
	end)

	helpers.it("builds one sparse operation per path, in path order", function()
		local operations = Settings.operations({ ["b.y"] = 2, ["a.z"] = false, ["c.x"] = 3 },
			function(path, value) return { path, value } end)
		helpers.assert_eq(#operations, 3)
		helpers.assert_eq(operations[1][1], "a.z")
		helpers.assert_eq(operations[1][2], false)
		helpers.assert_eq(operations[2][1], "b.y")
		helpers.assert_eq(operations[3][2], 3)
	end)

	helpers.it("publishes a known switch or choice, and refuses anything else with one error", function()
		local published, errors = {}, {}
		local logger = { error = function(tag) errors[#errors + 1] = tag end }
		local function publish(values) published[#published + 1] = values; return "committed" end
		helpers.assert_eq(Settings.set_switch(KEY.LAYOUT_ERGOPTI_BASE, false, publish, logger, "t"), "committed")
		helpers.assert_eq(published[1][KEY.LAYOUT_ERGOPTI_BASE], false)
		helpers.assert_eq(Settings.choose("bepo", { recents = {} }, publish, logger, "t"), "committed")
		helpers.assert_eq(published[2][KEY.LAYOUT_EMULATED_LAYOUT], "bepo")
		helpers.assert_eq(published[2][KEY.LAYOUT_EMULATED_LAYOUT_RECENTS][1], "bepo")
		helpers.assert_eq(#errors, 0)
		helpers.assert_eq(Settings.set_switch("layout.other", true, publish, logger, "t"), false)
		helpers.assert_eq(Settings.set_switch(KEY.LAYOUT_ERGOPTI_BASE, "on", publish, logger, "t"), false)
		helpers.assert_eq(Settings.choose("Bad", { recents = {} }, publish, logger, "t"), false)
		helpers.assert_eq(#published, 2)
		helpers.assert_eq(#errors, 3)
		helpers.assert_eq(errors[1], "t")
	end)
end

--- Ports over an installed, a composed and a shipped copy; over sets each.
local function ports(over)
	local set = {
		composer_id = "composed",
		installed = { inst = { keycode_convention = "mac", family = "fam" }, composed = { keycode_convention = "iso" } },
		read_installed = function(id) return "installed " .. id end,
		shipped = function(id) return { text = "shipped " .. id, entry = { keycode_convention = "win", family = "s" } } end,
		read_emulation = function() return "table" end,
		read_composed = function() return { text = "stored", convention = "c" } end,
	}
	for key, value in pairs(over or {}) do set[key] = value or nil end
	return set
end

local function expect(helpers, result, expected)
	for _, key in ipairs({ "id", "text", "convention", "composer", "family", "emulation" }) do
		helpers.assert_eq(result[key], expected[key], key)
	end
end

local function source_cases(helpers)
	helpers.it("emulates the installed copy, with the composed layout's records", function()
		local result, err = Settings.source("inst", ports())
		helpers.assert_nil(err)
		expect(helpers, result, { id = "inst", text = "installed inst", convention = "mac", composer = false, family = "fam" })
		expect(helpers, Settings.source("composed", ports()),
			{ id = "composed", text = "installed composed", convention = "iso", composer = true, emulation = "table" })
		expect(helpers, Settings.source("composed", ports({ read_emulation = false })),
			{ id = "composed", text = "installed composed", convention = "iso", composer = true })
	end)

	helpers.it("answers why an installed copy or its records cannot be read", function()
		for _, case in ipairs({
			{ { read_installed = function() return nil, "gone" end }, "inst", "gone" },
			{ { read_installed = function() return 7 end }, "inst", "the installed copy of inst is unreadable" },
			{ { read_emulation = function() return nil, "bad records" end }, "composed", "bad records" },
		}) do
			local result, err = Settings.source(case[2], ports(case[1]))
			helpers.assert_nil(result)
			helpers.assert_eq(err, case[3])
		end
	end)

	helpers.it("emulates the composition stored for the emulation alone", function()
		local result, err = Settings.source("composed", ports({ installed = false }))
		helpers.assert_nil(err)
		expect(helpers, result, { id = "composed", text = "stored", convention = "c", composer = true, emulation = "table" })
		expect(helpers, Settings.source("composed", ports({ installed = false, read_emulation = false })),
			{ id = "composed", text = "stored", convention = "c", composer = true })
		result, err = Settings.source("composed", ports({ installed = false,
			read_composed = function() return nil, "torn" end }))
		helpers.assert_nil(result)
		helpers.assert_eq(err, "torn")
		result, err = Settings.source("composed", ports({ installed = false,
			read_emulation = function() return nil, "bad records" end }))
		helpers.assert_nil(result)
		helpers.assert_eq(err, "bad records")
	end)

	helpers.it("falls back to the shipped copy, or says the layout is nowhere", function()
		expect(helpers, Settings.source("other", ports()),
			{ id = "other", text = "shipped other", convention = "win", composer = false, family = "s" })
		for _, over in ipairs({ { installed = false, read_composed = false },
			{ installed = false, read_composed = function() return nil end } }) do
			expect(helpers, Settings.source("composed", ports(over)),
				{ id = "composed", text = "shipped composed", convention = "win", composer = true, family = "s" })
		end
		local result, err = Settings.source("x", ports({ shipped = function() return nil, "no such file" end }))
		helpers.assert_nil(result)
		helpers.assert_eq(err, "no such file")
		result, err = Settings.source("x", ports({ shipped = function() return nil end }))
		helpers.assert_eq(err, "the layout x is neither installed nor shipped")
		for _, id in ipairs({ "", 3 }) do
			local read, reason = pcall(Settings.source, id, ports())
			helpers.assert_eq(read, false)
			helpers.assert_contains(tostring(reason), "needs a layout id")
		end
		-- Without a composer the composed reads are never taken.
		expect(helpers, Settings.source("composed", ports({ composer_id = false, installed = false })),
			{ id = "composed", text = "shipped composed", convention = "win", composer = false, family = "s" })
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("layout emulation settings: reading and writing (shared contract)", function()
		read_cases(helpers)
		selection_cases(helpers)
		write_cases(helpers)
	end)
	helpers.describe("layout emulation settings: emulated copy (shared contract)", function()
		source_cases(helpers)
	end)
end

return M

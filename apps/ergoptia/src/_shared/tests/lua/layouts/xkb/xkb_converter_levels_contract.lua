--- _shared/tests/lua/layouts/xkb/xkb_converter_levels_contract.lua

--- ==============================================================================
--- MODULE: XKB Levels Contract
--- DESCRIPTION:
--- The levels `layouts.engine.composer.xkb_converter` writes and what it reports
--- about them: the keycode table read for one convention, the seven or eleven
--- levels of the key type, the types file of a fifth level, the modifiers the
--- shipped type projects elsewhere than the source, and the keys left unplaced.
--- ==============================================================================

local M = {}

local Builder = require("tests.lua.layouts.xkb.xkb_layout_builder")

local SEVEN = { {}, { "caps" }, { "shift" }, { "shift", "caps" }, { "command" }, { "option" }, { "shift", "option" } }
local LEVEL5 = { keys = { { xkb = "RCTL", keysym = "ISO_Level5_Shift" } } }

local SEVEN_BLOCK_HEAD = Builder.named('    type "SEVEN_TYPE" {\n        modifiers = Shift + LevelThree;\n')
local TYPES = 'xkb_types {\n    type "OTHER" {\n        level_name[1] = "x";\n    };\n'
	.. Builder.named('    type "SEVEN_TYPE_OLD" {\n        map[Shift] = Level2;\n    };\n') .. SEVEN_BLOCK_HEAD
	.. "        map[None] = Level1;\n        map[LevelThree] = 6;\n        preserve[Shift] = Shift;\n"
	.. '        level_name[Level1] = "Base";\n        level_name[Level6] = "AltGr";\n    };\n    type "LAST" {\n    };\n};\n'

local function converter() return require("layouts.engine.composer.xkb_converter") end

local function describe_keycodes(helpers)
	helpers.it("reads the keycodes of one convention, the optional keys last", function()
		local data = { conventions = { "iso", "ansi" }, extra_keys = { { xkb = "AE13", mac = 93 } },
			keys = { { xkb = "AC01", mac = 0 }, { xkb = "TLDE", mac = { iso = 10, ansi = 50 } } } }
		helpers.assert_eq(converter().keycodes(data, "iso"), { { "AC01", 0 }, { "TLDE", 10 }, { "AE13", 93, true } })
		helpers.assert_eq(converter().keycodes(data, "ansi"), { { "AC01", 0 }, { "TLDE", 50 }, { "AE13", 93, true } })
		data.extra_keys = nil
		helpers.assert_eq(converter().keycodes(data, "iso"), { { "AC01", 0 }, { "TLDE", 10 } })
	end)

	helpers.it("names the convention it does not know", function()
		local data = { conventions = { "iso" }, keys = {} }
		local keycodes, err = converter().keycodes(data, "ansi")
		helpers.assert_nil(keycodes)
		helpers.assert_contains(err, "unknown keycode convention 'ansi'")
		data.conventions = nil
		helpers.assert_nil((converter().keycodes(data, "iso")), "a table without conventions knows none")
	end)
end

local function describe_level_plan(helpers)
	helpers.it("plans seven levels, or eleven with a fifth-level key", function()
		local seven = converter().level_plan(nil)
		helpers.assert_eq(seven.levels, SEVEN)
		helpers.assert_not_nil(seven.name:match("^[%w_]+$"), "a type name")
		local eleven = { { "level5" }, { "shift", "level5" }, { "option", "level5" }, { "shift", "option", "level5" } }
		for index = 7, 1, -1 do table.insert(eleven, 1, SEVEN[index]) end
		for _, keysym in ipairs({ "ISO_Level5_Shift", "ISO_Level5_Lock" }) do
			local plan = converter().level_plan({ keys = { { xkb = "R2D", keysym = keysym } } })
			helpers.assert_eq(plan.levels, eleven)
			helpers.assert_not_nil(plan.name:match("^[%w_]+$"), "a type name")
			helpers.assert_true(plan.name ~= seven.name, "the two types keep apart")
		end
		helpers.assert_eq(#converter().level_plan(nil).levels, 7, "a fifth level does not grow the shipped plan")
	end)

	helpers.it("refuses a fifth level XKB could not hold", function()
		local good = LEVEL5.keys[1]
		local function key(xkb, keysym) return { keys = { good, { xkb = xkb, keysym = keysym or "ISO_Level5_Lock" } } } end
		for _, case in ipairs({
			{ {}, "no key" }, { { keys = "RCTL" }, "no key" }, { { keys = {} }, "no key" },
			{ key(nil), "XKB key name" }, { key(5), "XKB key name" }, { key("rctl"), "XKB key name" },
			{ key("R CTL"), "XKB key name" }, { key("1RCTL"), "XKB key name" },
			{ key("RCTL", "Control_R"), "ISO_Level5_Shift or ISO_Level5_Lock" },
		}) do
			local reason = Builder.refusal(converter().level_plan, case[1])
			helpers.assert_contains(tostring(reason), case[2])
		end
	end)
end

local function describe_types(helpers)
	helpers.it("ships the types file as it is without a fifth level", function()
		helpers.assert_eq(converter().types_text(TYPES, nil), TYPES)
	end)

	helpers.it("writes the eleven-level type after the seven-level one it is made from", function()
		local eleven = '\n\n    type "ELEVEN_TYPE" {\n        modifiers = Shift + LevelThree + LevelFive;\n'
			.. "        map[None] = Level1;\n        map[LevelThree] = 6;\n"
			.. "        map[LevelFive] = 8;\n        map[Lock + LevelFive] = 8;\n"
			.. "        map[Shift + LevelFive] = 9;\n        map[Lock + Shift + LevelFive] = 9;\n"
			.. "        map[LevelThree + LevelFive] = 10;\n        map[Lock + LevelThree + LevelFive] = 10;\n"
			.. "        map[Shift + LevelThree + LevelFive] = 11;\n        map[Lock + Shift + LevelThree + LevelFive] = 11;\n"
			.. '        preserve[Shift] = Shift;\n        level_name[Level1] = "Base";\n        level_name[Level6] = "AltGr";\n'
			.. '        level_name[8] = "Level5";\n        level_name[9] = "Shift + Level5";\n'
			.. '        level_name[10] = "AltGr + Level5";\n        level_name[11] = "Shift + AltGr + Level5";\n    };'
		local tail = '\n    type "LAST" {\n    };\n};\n'
		helpers.assert_eq(converter().types_text(TYPES, LEVEL5), TYPES:sub(1, #TYPES - #tail) .. Builder.named(eleven) .. tail)
	end)

	helpers.it("refuses a types file it cannot extend", function()
		for _, case in ipairs({
			{ 'type "OTHER" {\n};', "the types file has no SEVEN_TYPE type" },
			{ SEVEN_BLOCK_HEAD, "the SEVEN_TYPE type is not closed" },
			{ (TYPES:gsub("modifiers = Shift %+ LevelThree;", "modifiers = Shift;")), "the SEVEN_TYPE type has no LevelThree modifiers line" },
			{ (TYPES:gsub("level_name%[Level%d%][^\n]*\n", "")), "the SEVEN_TYPE type has no level names" },
		}) do
			helpers.assert_contains(tostring(Builder.refusal(converter().types_text, case[1], LEVEL5)), Builder.named(case[2]))
		end
	end)
end

--- Selectors where Shift reads keyMap 1 whatever else is held, and nothing else matters.
local function shift_selects()
	return { { index = 1, modifiers = { { required = { "shift" }, optional = { "caps", "option", "control", "command" } } } } }
end

local function types_of(maps)
	return Builder.named('type "SEVEN_TYPE" {\n    ') .. maps .. "\n    };\n"
end

local function describe_projection(helpers)
	helpers.it("reports each modifier combination the type sends to another keyMap", function()
		local canonical = Builder.layout({
			maps = { [0] = { "a", { "x" }, [4] = "x", [6] = "z" }, [1] = { "A", { "x" }, "c", { "x" }, [6] = "z" } },
			actions = { { "x", { "none", output = "x" } } }, selects = shift_selects(),
		})
		local types = types_of("map[None] = Level1; map[Shift] = Level3; map[Lock+Shift] = 4;")
		local report = converter().projection_report(canonical, Builder.keycodes(6), types, nil)
		local held = {}
		for index, difference in ipairs(report.modifier_differences) do
			held[index] = table.concat(difference.modifiers, " ")
			-- Key 2 is the same action on both, key 5 nothing on both, key 6 the same text.
			helpers.assert_eq(difference.key_codes, { 1, 3, 4 })
			helpers.assert_eq(difference.level, 1, "a combination the type does not map rests on level one")
		end
		helpers.assert_eq(held, {
			"shift option", "shift caps option", "shift control", "shift caps control", "shift option control",
			"shift caps option control", "shift command", "shift caps command", "shift option command",
			"shift caps option command", "shift control command", "shift caps control command",
			"shift option control command", "shift caps option control command",
		})
	end)

	helpers.it("names the level a wrong projection lands on", function()
		local canonical = Builder.layout({ maps = { [0] = { "a" }, [4] = { "b" }, [5] = { "a" } } })
		local types = types_of("map[None] = Level1; map[Mod4 + Control] = Level5; map[LevelThree] = Level5;")
		local report = converter().projection_report(canonical, Builder.keycodes(1), types, nil)
		local found = {}
		for index, difference in ipairs(report.modifier_differences) do
			found[index] = table.concat(difference.modifiers, " ") .. "=" .. difference.level
		end
		-- Command alone types b but the type leaves it at rest; AltGr types a but reaches b.
		helpers.assert_eq(found, { "shift=1", "caps=1", "shift caps=1", "option=5", "shift option=1",
			"command=1", "control command=5" })
	end)

	helpers.it("reads the type of the plan alone, between its neighbours", function()
		local canonical = Builder.layout({ maps = { [0] = { "a" }, [1] = { "b" } }, selects = shift_selects() })
		local types = Builder.named('type "SEVEN_TYPE_OLD" {\n map[Lock] = Level3;\n};\n'
			.. 'type "OLD_SEVEN_TYPE" {\n map[LevelThree] = Level3;\n};\n') .. types_of("map[None] = Level1; map[Shift] = Level3;")
			.. 'type "LATER" {\n map[LevelThree] = Level3;\n};\n'
		local report = converter().projection_report(canonical, Builder.keycodes(1), types, nil)
		for _, difference in ipairs(report.modifier_differences) do
			helpers.assert_eq(difference.level, 1, "no neighbour's level")
			helpers.assert_eq(difference.modifiers[1], "shift", "only a combination with Shift moves")
		end
		helpers.assert_eq(#report.modifier_differences, 15, "all but Shift alone")
	end)

	helpers.it("reads a key through eight base keyMaps", function()
		local maps = { [0] = { base = 10 }, [17] = { "z" } }
		for hop = 1, 7 do maps[9 + hop] = { base = 10 + hop } end
		for level = 1, 6 do maps[level] = { "z" } end
		local report = converter().projection_report(Builder.layout({ maps = maps }), Builder.keycodes(1),
			types_of("map[None] = Level1;"), nil)
		helpers.assert_eq(report.modifier_differences, {})
		helpers.assert_eq(report.empty_cells, {})
	end)
end

local function describe_projection_reports(helpers)
	helpers.it("compares the fifth level too when the source holds one", function()
		local canonical = Builder.layout({ maps = { [0] = { "a" }, [1] = { "b" } },
			selects = { { index = 1, modifiers = { { required = { "level5" }, optional = {} } } } } })
		local types = Builder.named('type "ELEVEN_TYPE" {\n map[None] = Level1; map[LevelFive] = 8;\n};\n')
		local report = converter().projection_report(canonical, Builder.keycodes(1), types, LEVEL5)
		helpers.assert_eq(report.modifier_differences, {})
		helpers.assert_eq(report.empty_cells, {}, "every level types a or b")
		helpers.assert_eq(report.source_levels[8], { "level5" })
		report = converter().projection_report(canonical, Builder.keycodes(1), types_of("map[None] = Level1;"), nil)
		helpers.assert_eq(report.modifier_differences, {}, "a plan without a fifth level compares none")
		canonical.selects[1].modifiers[1].required = { "control" }
		report = converter().projection_report(canonical, Builder.keycodes(1), types, LEVEL5)
		helpers.assert_eq(report.modifier_differences, { { modifiers = { "control" }, level = 1, key_codes = { 1 } } })
		canonical.selects[1].modifiers[1].required = { "level5" }
		types = types:gsub("map%[LevelFive%]", "map[LevelFive + Shift]")
		report = converter().projection_report(canonical, Builder.keycodes(1), types, LEVEL5)
		helpers.assert_eq(report.modifier_differences, {
			{ modifiers = { "level5" }, level = 1, key_codes = { 1 } }, { modifiers = { "shift", "level5" }, level = 8, key_codes = { 1 } },
		})
	end)

	helpers.it("lists the empty keys of each level and the actions no key reaches", function()
		local maps = {}
		for index = 0, 6 do maps[index] = { "a", "b" } end
		maps[2][2], maps[5] = nil, { { "used" }, "" }
		local canonical = Builder.layout({ maps = maps, actions = {
			{ "orphan", { "none", output = "o" }, { "s", output = "1" }, { "t", output = "2" } },
			{ "used", { "none", output = "u" }, { "s", output = "3" } }, { "resting", { "none", output = "r" } },
		} })
		local types = types_of("map[None] = Level1;")
		local report = converter().projection_report(canonical, Builder.keycodes(2), types, nil)
		helpers.assert_eq(report.empty_cells, { { level = 3, key_codes = { 2 } }, { level = 6, key_codes = { 2 } } })
		helpers.assert_eq(report.unbound_actions, { "orphan" }, "once, and only an action of a dead state")
		helpers.assert_eq(report.source_levels, SEVEN)
		report.source_levels[1][1] = "touched"
		helpers.assert_eq(converter().level_plan(nil).levels, SEVEN, "the report is a copy")
	end)

	helpers.it("stops on a types file that does not describe the plan", function()
		local canonical = Builder.layout({ maps = { [0] = { "a" } } })
		for _, case in ipairs({
			{ 'type "OTHER" {\n};\n', "has no SEVEN_TYPE type" },
			{ types_of("map[None] = Level1; map[Shift] = Level8;"), "unknown XKB projection level" },
			{ types_of("map[Shift] = Level3;"), "no base mapping" },
			{ types_of("map[None] = Level2;"), "no base mapping" },
		}) do
			local err = helpers.assert_throws(function()
				converter().projection_report(canonical, Builder.keycodes(1), case[1], nil)
			end)
			helpers.assert_contains(tostring(err), Builder.named(case[2]))
		end
	end)
end

local function describe_convert(helpers)
	helpers.it("refuses what is not a schema-1 layout, a plain id and its locale list", function()
		local canonical = Builder.layout({ maps = { [0] = { "a" } } })
		for _, case in ipairs({
			{ nil, {}, "schema 1" }, { "text", {}, "schema 1" }, { { schema = 2 }, {}, "schema 1" },
			{ canonical, { layout_id = "" }, "layout id ''" }, { canonical, { layout_id = "a-b" }, "layout id 'a-b'" },
			{ canonical, { locale_extended_prefixes = "none" }, "locale-extended" },
			{ canonical, { level5 = { keys = {} } }, "the fifth level has no key" },
			{ canonical, { level5 = { keys = { { xkb = "AC01", keysym = "ISO_Level5_Lock" } } } }, "<AC01> types characters" },
		}) do
			local result, err = converter().convert(case[1], Builder.options(1, case[2]))
			helpers.assert_nil(result)
			helpers.assert_contains(tostring(err), case[3])
		end
		helpers.assert_not_nil((converter().convert(canonical, Builder.options(1, { layout_id = "aZ_09" }))))
	end)

	helpers.it("lets a defect of the caller surface instead of calling it a refusal", function()
		local options = Builder.options(1)
		options.template = nil
		helpers.assert_throws(function() converter().convert(Builder.layout({ maps = { [0] = { "a" } } }), options) end)
		for _, raised in ipairs({ "a text without position", { code = 7 } }) do
			options = Builder.options(1, { keysyms = setmetatable({}, { __index = function() error(raised, 0) end }) })
			local err = helpers.assert_throws(function() converter().convert(Builder.layout({ maps = { [0] = { "a" } } }), options) end)
			helpers.assert_eq(err, raised, "unchanged")
		end
	end)

	helpers.it("holds the fifth level on its key, after every added key", function()
		local result = assert(converter().convert(Builder.layout({ maps = { [0] = { "a", "b" } } }), Builder.options(2, {
			keycodes = { { "AC01", 1 }, { "AE13", 2, true } }, template = 'xkb_symbols "x" {\n\tkey <AC01> { [ x ] };\n};\n',
			level5 = { keys = { LEVEL5.keys[1], { xkb = "MENU", keysym = "ISO_Level5_Lock" } } },
		})))
		helpers.assert_contains(result.symbols_text, "// b       b b b b\n\tkey <RCTL> { [ ISO_Level5_Shift ] };\n"
			.. "\tkey <MENU> { [ ISO_Level5_Lock ] };\n};\n")
		helpers.assert_contains(result.symbols_text, Builder.named('"ELEVEN_TYPE"'))
	end)

	-- The keypad keeps XKB's own keys: codes 65 to 92.
	helpers.it("reports the typing keys without an XKB key once, in order, keypad aside", function()
		local result = assert(converter().convert(Builder.layout({
			maps = { [0] = { "a", [100] = { "x" }, [93] = "y", [65] = "k", [92] = "k", [64] = "z", [70] = { "x" } },
				[1] = { [93] = "Y", [60] = "q", [99] = "\27", [101] = "" } },
			actions = { { "x", { "none", output = "x" } } },
		}), Builder.options(1)))
		helpers.assert_eq(result.unplaced, { 60, 64, 93, 100 })
		helpers.assert_nil(result.rows, "no number-row options, no report")
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("XKB levels (shared contract)", function()
		describe_keycodes(helpers)
		describe_level_plan(helpers)
		describe_types(helpers)
		describe_projection(helpers)
		describe_projection_reports(helpers)
		describe_convert(helpers)
	end)
end

return M

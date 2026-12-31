--- common/tests/lua/layouts/xkb_converter_contract.lua

--- ==============================================================================
--- MODULE: Keylayout to XKB Converter Contract
--- DESCRIPTION:
--- Replays the shared conversion vector against `layouts.xkb_converter`: the XKB
--- symbols and XCompose text it writes for a hand-written layout (dead keys, a
--- chained dead key, a multi-character output, XKB hints) must equal the Python
--- converter's, and a layout that cannot be converted is refused with a reason.
--- {tools.test}/test-keylayout-canonical-parity.cjs compares both converters on
--- every shipped layout; this contract keeps the pure module honest in the Lua
--- suites of both drivers.
--- ==============================================================================

local M = {}

--- Reads a whole file.
local function read_all(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param paths table { vectors, keycodes, data_dir }.
function M.register(helpers, paths)
	local Json = require("core.text.engine.json")
	local Keylayout = require("layouts.engine.composer.keylayout")
	local Converter = require("layouts.engine.composer.xkb_converter")

	local function options_of(vector)
		local keycodes = assert(Converter.keycodes(assert(Json.decode(read_all(paths.keycodes))), vector.convention))
		local keysym_table = assert(Json.decode(read_all(paths.data_dir .. "/key_sym.json")))
		return {
			keycodes = keycodes,
			keysyms = keysym_table.keysyms,
			locale_extended_prefixes = keysym_table.locale_extended_prefixes,
			template = read_all(paths.data_dir .. "/xkb_symbols.txt"),
			layout_id = vector.layout_id,
			display_name = vector.display_name,
			hints = vector.hints,
		}
	end

	helpers.describe("keylayout to XKB converter (shared contract)", function()
		helpers.it("writes the files the Python converter writes for every vector", function()
			local corpus = assert(Json.decode(read_all(paths.vectors)))
			helpers.assert_true(#corpus.vectors > 0, "the corpus holds vectors")
			for _, vector in ipairs(corpus.vectors) do
				local canonical = assert(Keylayout.parse(vector.keylayout))
				local result, err = Converter.convert(canonical, options_of(vector))
				helpers.assert_true(result ~= nil, vector.name .. " converts: " .. tostring(err))
				helpers.assert_eq(result.symbols_text, vector.symbols, vector.name .. " symbols")
				helpers.assert_eq(result.compose_text, vector.compose, vector.name .. " compose")
				helpers.assert_eq(#result.unplaced, 0, vector.name .. " places every key")
				helpers.assert_eq(table.concat(result.unheld_states, ","), table.concat(vector.unheld_states or {}, ","),
					vector.name .. " names the modes that do not hold")
			end
		end)

		-- The JIS Yen and Ro keys (93, 94) and the keypad comma (95) are the
		-- table's extra_keys and place (Yen is probed), so the unplaced keys are
		-- Eisu and Kana (102, 104), which it has no XKB key for. The keypad key
		-- (82) is XKB's own, and a control output (96) types nothing.
		helpers.it("reports the keys the keycode table cannot place, keypad and controls aside", function()
			local vector = assert(Json.decode(read_all(paths.vectors))).vectors[1]
			local extra = '<key code="102" output="&#x00A5;"/><key code="104" action="a"/>'
				.. '<key code="82" output="0"/><key code="96" output="&#x0001;"/>'
				.. '<key code="93" output="&#x00A5;"/>'
			local text = vector.keylayout:gsub('(<keyMap index="0">)', function(open) return open .. extra end, 1)
			local result = assert(Converter.convert(assert(Keylayout.parse(text)), options_of(vector)))
			helpers.assert_eq(table.concat(result.unplaced, ","), "102,104")
		end)

		helpers.it("refuses a layout id the XKB section cannot carry", function()
			local vector = assert(Json.decode(read_all(paths.vectors))).vectors[1]
			local options = options_of(vector)
			options.layout_id = "bad id"
			local result, err = Converter.convert(assert(Keylayout.parse(vector.keylayout)), options)
			helpers.assert_true(result == nil and type(err) == "string", "refused")
		end)

		helpers.it("refuses a key that uses an action the layout does not define", function()
			local vector = assert(Json.decode(read_all(paths.vectors))).vectors[1]
			local text = vector.keylayout:gsub('action="acute"', 'action="missing"', 1)
			local result, err = Converter.convert(assert(Keylayout.parse(text)), options_of(vector))
			helpers.assert_true(result == nil and tostring(err):find("undefined action", 1, true) ~= nil, "refused: " .. tostring(err))
		end)

		-- DKS-001: the table includes the locale's, whose longer sequences make Compose
		-- skip a shorter rule; the dead key starting it must not keep a standard keysym.
		helpers.it("borrows the trigger of a dead key whose sequence the locale extends (dks-001)", function()
			local vector = assert(Json.decode(read_all(paths.vectors))).vectors[1]
			local canonical = assert(Keylayout.parse(vector.keylayout))
			local options = options_of(vector)
			options.locale_extended_prefixes = {}
			local plain = assert(Converter.convert(canonical, options))
			helpers.assert_true(plain.compose_text:find("\n<dead_circumflex> <dead_acute>\t", 1, true) ~= nil,
				"control: without the locale list the standard trigger ends a written sequence")
			options.locale_extended_prefixes = { "dead_circumflex dead_acute" }
			local result = assert(Converter.convert(canonical, options))
			helpers.assert_true(result.compose_text:find("<dead_circumflex> <dead_acute>", 1, true) == nil,
				"no written sequence is one the locale extends")
			helpers.assert_true(result.compose_text:find("<dead_acute>\t", 1, true) ~= nil,
				"the other dead key keeps its standard keysym")
			helpers.assert_true(result.symbols_text:find("dead_circumflex", 1, true) == nil,
				"the shadowed dead key sends its borrowed trigger")
		end)

		helpers.it("refuses a conversion without the locale-extended prefixes", function()
			local vector = assert(Json.decode(read_all(paths.vectors))).vectors[1]
			local options = options_of(vector)
			options.locale_extended_prefixes = nil
			local result, err = Converter.convert(assert(Keylayout.parse(vector.keylayout)), options)
			helpers.assert_true(result == nil and tostring(err):find("locale-extended", 1, true) ~= nil, "refused: " .. tostring(err))
		end)

		-- A source compiled straight to XKB (layout_composer/target_compiler.js) keeps
		-- a layer held by a modifier no .keylayout has on XKB's fifth level.
		helpers.it("writes the fifth level a direct compilation holds on a modifier key", function()
			local vector = assert(Json.decode(read_all(paths.vectors))).vectors[1]
			local canonical = assert(Keylayout.parse(vector.keylayout))
			table.insert(canonical.selects, 1, { index = 99, modifiers = { { required = { "level5" }, optional = {} } } })
			for _, set in ipairs(canonical.key_map_sets) do
				if set.id == canonical.map_set then
					set.key_maps[#set.key_maps + 1] = { index = 99, keys = { { code = 0, output = "\206\177" } } }
				end
			end
			local options = options_of(vector)
			options.level5 = { keys = { { xkb = "RCTL", keysym = "ISO_Level5_Shift" } } }
			local result = assert(Converter.convert(canonical, options))
			local line = result.symbols_text:match("key <AC01> {[^\n]*")
			helpers.assert_true(line:find('"ERGOPTI_ELEVEN_LEVEL"', 1, true) ~= nil, "the eleven-level type: " .. line)
			local _, commas = line:match(", %[([^%]]*)%]"):gsub(",", "")
			helpers.assert_eq(commas, 10, "eleven levels")
			helpers.assert_true(line:find(", U03B1, ", 1, true) ~= nil, "the fifth level types alpha: " .. line)
			helpers.assert_true(result.symbols_text:find('\tkey <RCTL> { [ ISO_Level5_Shift ] };\n};', 1, true) ~= nil,
				"Right Ctrl holds the fifth level, after the level3 include")
			local types = Converter.types_text(read_all(paths.data_dir .. "/xkb_types.txt"), options.level5)
			helpers.assert_true(types:find('type "ERGOPTI_SEVEN_LEVEL"', 1, true) ~= nil, "the shipped type stays")
			helpers.assert_true(types:find("LevelThree + LevelFive + Control", 1, true) ~= nil, "the fifth level joins the modifiers")
			helpers.assert_true(types:find("map[Shift + LevelThree + LevelFive] = 11;", 1, true) ~= nil, "the eleventh level")
			local report = Converter.projection_report(canonical, options.keycodes, types, options.level5)
			helpers.assert_eq(#report.source_levels, 11, "eleven projected levels")
		end)

		helpers.it("refuses a fifth level on a character key or with another keysym", function()
			local vector = assert(Json.decode(read_all(paths.vectors))).vectors[1]
			local canonical = assert(Keylayout.parse(vector.keylayout))
			local options = options_of(vector)
			options.level5 = { keys = { { xkb = "AC01", keysym = "ISO_Level5_Shift" } } }
			local result, err = Converter.convert(canonical, options)
			helpers.assert_true(result == nil and tostring(err):find("cannot hold the fifth level", 1, true) ~= nil, "refused: " .. tostring(err))
			options.level5 = { keys = { { xkb = "RCTL", keysym = "Control_R" } } }
			result, err = Converter.convert(canonical, options)
			helpers.assert_true(result == nil and tostring(err):find("ISO_Level5_Shift", 1, true) ~= nil, "refused: " .. tostring(err))
		end)

		helpers.it("refuses an unknown keycode convention", function()
			local keycodes, err = Converter.keycodes(assert(Json.decode(read_all(paths.keycodes))), "dvorak")
			helpers.assert_true(keycodes == nil and type(err) == "string", "refused")
		end)
	end)
end

return M

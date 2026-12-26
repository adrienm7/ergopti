--- _shared/tests/lua/layouts/xkb/xkb_converter_symbols_contract.lua

--- ==============================================================================
--- MODULE: XKB Symbols Contract
--- DESCRIPTION:
--- What `layouts.engine.composer.xkb_converter` writes in the symbols file: which
--- keyMap each XKB level reads, the keysym of each character, the keysyms borrowed
--- for longer texts, the hints of the layout, and the template lines it replaces.
--- The dead-key triggers have their own contract (xkb/xkb_converter_dead_keys_contract.lua).
--- ==============================================================================

local M = {}

local Builder = require("tests.lua.layouts.xkb.xkb_layout_builder")

-- Keysyms XKB defines and no layout types, in the order they are borrowed.
local BORROWED = {
	"fiveeighths", "fivesixths", "fourfifths", "oneeighth", "onefifth", "onesixth",
	"onethird", "seveneighths", "threeeighths", "threefifths", "twofifths", "twothirds",
}

--- Converts a small layout, failing the test when it is refused.
local function convert(helpers, spec, count, changes)
	local Converter = require("layouts.engine.composer.xkb_converter")
	local result, err = Converter.convert(Builder.layout(spec), Builder.options(count, changes))
	helpers.assert_true(result ~= nil, "converts: " .. tostring(err))
	return result
end

--- The reason a small layout is refused for.
local function refused(helpers, spec, count, changes)
	local Converter = require("layouts.engine.composer.xkb_converter")
	local result, err = Converter.convert(Builder.layout(spec), Builder.options(count, changes))
	helpers.assert_nil(result, "refused")
	helpers.assert_type(err, "string", "the refusal says why")
	return err
end

local function describe_levels(helpers)
	helpers.it("writes the whole file around the template's own text", function()
		local result = convert(helpers, { maps = { [0] = { "a", "xy" }, [2] = { "A" } } }, 2, {
			layout_id = "my_layout", display_name = "100% mine",
			template = 'partial\nxkb_symbols   "old" {\n\n\tname[Group1]=  "Old name";\n'
				.. "\tkey <AC01> { [ q ] }; // q; kept\n\tkey <AC02>\t{ [ w ] };\n\tinclude \"level3\"\n};\n",
		})
		helpers.assert_eq(result.symbols_text, Builder.named('partial\nxkb_symbols "my_layout" {\n\n\tname[Group1] = "100% mine";\n'
			.. '\tkey <AC01> { type[group1] = "SEVEN_TYPE", [a, NoSymbol, A, NoSymbol, NoSymbol, NoSymbol, NoSymbol] };'
			.. " // a  A     kept\n"
			.. '\tkey <AC02> { type[group1] = "SEVEN_TYPE", [fiveeighths, NoSymbol, NoSymbol, NoSymbol, NoSymbol, NoSymbol, NoSymbol] };'
			.. ' // "xy"      \n\tinclude "level3"\n};\n'))
	end)

	helpers.it("reads each level from the keyMap its modifiers select", function()
		local maps = {}
		for index, letter in ipairs({ "a", "b", "c", "d", "e", "f", "g" }) do maps[index - 1] = { letter } end
		local result = convert(helpers, { maps = maps }, 1)
		helpers.assert_eq(Builder.levels(result.symbols_text, "AC01"), "a, b, c, d, e, f, g")
	end)

	-- Shift alone, or with Caps when the selector says Caps does not matter; AltGr
	-- answers the second of two alternatives; anything else rests on the default.
	helpers.it("honours optional modifiers, alternatives and the default keyMap", function()
		local result = convert(helpers, {
			maps = { [0] = { "a" }, [7] = { "s" }, [8] = { "o" } },
			selects = {
				{ index = 7, modifiers = { { required = { "shift" }, optional = { "caps" } } } },
				{ index = 8, modifiers = {
					{ required = { "control", "option" }, optional = {} }, { required = { "option" }, optional = {} } } },
			},
		}, 1)
		helpers.assert_eq(Builder.levels(result.symbols_text, "AC01"), "a, a, s, s, a, o, a")
	end)
end

local function describe_characters(helpers)
	helpers.it("names each character by its keysym, its code point, or nothing", function()
		for _, case in ipairs({
			{ "a", "a" }, { "~", "asciitilde" }, { " ", "space" }, { "!", "U0021" },
			{ "\195\128", "U00C0" }, { "\194\160", "U00A0" }, { "\223\191", "U07FF" },
			{ "\224\160\128", "U0800" }, { "\226\130\172", "U20AC" }, { "\239\191\189", "UFFFD" },
			{ "\240\144\128\128", "U10000" }, { "\240\157\146\156", "U1D49C" },
			{ "", "NoSymbol" }, { "\27", "NoSymbol" }, { "\31", "NoSymbol" }, { "\127", "NoSymbol" },
			{ "a\8", "NoSymbol" }, { "\194\128", "NoSymbol" }, { "\194\159", "NoSymbol" },
		}) do
			local result = convert(helpers, { maps = { [0] = { case[1], { "same" } } },
				actions = { { "same", { "none", output = case[1] } } } }, 2)
			local rest = ", NoSymbol, NoSymbol, NoSymbol, NoSymbol, NoSymbol, NoSymbol"
			helpers.assert_eq(Builder.levels(result.symbols_text, "AC01"), case[2] .. rest, "output " .. case[2])
			helpers.assert_eq(Builder.levels(result.symbols_text, "AC02"), case[2] .. rest, "action " .. case[2])
		end
	end)

	helpers.it("shows a character as it is and a longer text between quotes", function()
		local result = convert(helpers, { maps = { [0] = { "\195\128", "\195\128b", "", { "mute" } } },
			actions = { { "mute", { "s", output = "x" } } } }, 4)
		helpers.assert_eq(Builder.comment(result.symbols_text, "AC01"), "\195\128      ")
		helpers.assert_eq(Builder.comment(result.symbols_text, "AC02"), '"\195\128b"      ')
		helpers.assert_eq(Builder.comment(result.symbols_text, "AC03"), "      ")
		helpers.assert_eq(Builder.comment(result.symbols_text, "AC04"), "      ", "an action silent at rest shows nothing")
	end)

	helpers.it("types what the base keyMap types where a keyMap leaves a key out", function()
		local result = convert(helpers, { maps = { [0] = { "a", "b" }, [2] = { "A", base = 0 } } }, 2)
		helpers.assert_eq(Builder.levels(result.symbols_text, "AC01"), "a, NoSymbol, A, NoSymbol, NoSymbol, NoSymbol, NoSymbol")
		helpers.assert_eq(Builder.levels(result.symbols_text, "AC02"), "b, NoSymbol, b, NoSymbol, NoSymbol, NoSymbol, NoSymbol")
	end)

	helpers.it("follows eight base keyMaps and refuses a ninth, which a cycle would need", function()
		local function chain(length)
			local maps = { [0] = { base = 10 } }
			for hop = 1, length - 1 do maps[9 + hop] = { base = 10 + hop } end
			maps[9 + length] = { "z" }
			return maps
		end
		local reached = chain(8)
		reached[17][1] = { "z" }
		local result = convert(helpers, { maps = reached, actions = { { "z", { "none", output = "z" }, { "s", output = "Z" } } } }, 1)
		helpers.assert_eq(Builder.levels(result.symbols_text, "AC01"):sub(1, 2), "z,")
		helpers.assert_contains(refused(helpers, { maps = chain(9) }, 1), "too deep")
	end)

	helpers.it("refuses a base in a keyMapSet the layout does not define", function()
		local Converter = require("layouts.engine.composer.xkb_converter")
		local canonical = Builder.layout({ maps = { [0] = { "a" } } })
		canonical.key_map_sets[1].key_maps[1].base = { set = "ghost", index = 0 }
		local result, err = Converter.convert(canonical, Builder.options(2))
		helpers.assert_nil(result)
		helpers.assert_contains(tostring(err), "'ghost' is not defined")
	end)

	helpers.it("names the key and the action when the action is undefined", function()
		local err = refused(helpers, { maps = { [0] = { "a", { "ghost" } } } }, 2)
		helpers.assert_contains(err, "key 2 uses undefined action 'ghost'")
	end)
end

--- `count` texts of two letters, each its own, spread over the seven levels of the keys.
local function long_texts(count, first)
	local maps = {}
	for index = 0, 6 do maps[index] = {} end
	for position = 0, count - 1 do
		maps[position % 7][math.floor(position / 7) + 1] = position == 0 and first or ("t" .. string.char(97 + position))
	end
	return maps
end

local function describe_borrowed(helpers)
	helpers.it("borrows unused keysyms in order for longer texts, then private ones", function()
		-- The first text starts with the first private character: that takes nothing.
		local result = convert(helpers, { maps = long_texts(14, "\243\176\128\128b") }, 2)
		local borrowed = Builder.levels(result.symbols_text, "AC01") .. ", " .. Builder.levels(result.symbols_text, "AC02")
		helpers.assert_eq(borrowed, table.concat(BORROWED, ", ") .. ", UF0000, UF0001")
	end)

	helpers.it("borrows no keysym the layout already types", function()
		local maps = long_texts(13, "ta")
		maps[0][3], maps[2][3] = "\226\133\154", "\243\176\128\128"
		local result = convert(helpers, { maps = maps }, 3)
		helpers.assert_eq(Builder.levels(result.symbols_text, "AC01"),
			"fiveeighths, fourfifths, oneeighth, onefifth, onesixth, onethird, seveneighths")
		helpers.assert_eq(Builder.levels(result.symbols_text, "AC02"),
			"threeeighths, threefifths, twofifths, twothirds, UF0001, UF0002, NoSymbol")
	end)

	helpers.it("gives one text one keysym wherever it is typed", function()
		local result = convert(helpers, { maps = { [0] = { "ab", "cd" }, [2] = { "cd", "ab" } } }, 2)
		helpers.assert_eq(Builder.levels(result.symbols_text, "AC01"):sub(1, 35), "fiveeighths, NoSymbol, fivesixths, ")
		helpers.assert_eq(Builder.levels(result.symbols_text, "AC02"):sub(1, 35), "fivesixths, NoSymbol, fiveeighths, ")
	end)

	helpers.it("sends the keysym a hint chooses, and leaves the character's own free", function()
		local result = convert(helpers, { maps = { [0] = { "\226\133\157", "ab", "cd" } } }, 3,
			{ hints = { keysym_overrides = { { "\226\133\157", "fivesixths" } } } })
		local function first(key) return Builder.levels(result.symbols_text, key):match("^[^,]+") end
		helpers.assert_eq(first("AC01"), "fivesixths", "the hint")
		helpers.assert_eq(first("AC02"), "fiveeighths", "free: the character no longer sends it")
		helpers.assert_eq(first("AC03"), "fourfifths", "the hint's keysym is taken")
	end)
end

-- A layout's magic key: its star stands on the base level alone, and the other
-- levels type the letter its action is named after.
local function describe_base_level_only(helpers)
	helpers.it("keeps a base-level-only character on the base level of its key", function()
		local star = "\226\152\133"
		local spec = {
			maps = { [0] = { { "j" }, { "long" }, "a", { "d" } }, [1] = { { "j" }, { "long" }, star }, [6] = { { "j" }, { "d" }, "b", { "d" } } },
			actions = { { "j", { "none", output = star } }, { "long", { "none", output = star } }, { "d", { "none", next = "dead" } } },
			terminators = { dead = star },
		}
		local result = convert(helpers, spec, 4, { hints = { base_level_only = { star } } })
		helpers.assert_eq(Builder.levels(result.symbols_text, "AC01"), "U2605, j, NoSymbol, NoSymbol, NoSymbol, NoSymbol, j")
		helpers.assert_eq(Builder.comment(result.symbols_text, "AC01"), star .. " j     j")
		helpers.assert_eq(Builder.levels(result.symbols_text, "AC02"):sub(1, 12), "U2605, U2605", "no letter to type instead")
		helpers.assert_eq(Builder.levels(result.symbols_text, "AC03"), "a, U2605, NoSymbol, NoSymbol, NoSymbol, NoSymbol, b")
		helpers.assert_eq(Builder.comment(result.symbols_text, "AC04"), star .. "      " .. star, "a dead key keeps its sign")
		local plain = convert(helpers, spec, 4)
		helpers.assert_eq(Builder.levels(plain.symbols_text, "AC01"):sub(1, 12), "U2605, U2605", "control: no hint")
	end)
end

local function describe_template(helpers)
	local spec = { maps = { [0] = { "a" } } }
	local line = "\tkey <AC01> { [ x ] };\n"

	helpers.it("refuses a template without exactly one line for a key", function()
		for name, body in pairs({ missing = "", twice = line .. line, unterminated = "\tkey <AC01> { [ x ] }\n\tother;\n",
			next_line = "\tkey <AC01>\n;\n" }) do
			local err = refused(helpers, spec, 1, { template = 'xkb_symbols "old" {\n' .. body .. "};\n" })
			helpers.assert_contains(err, "no single line for <AC01>", name)
		end
	end)

	helpers.it("passes over a mention of the key that ends no statement", function()
		local template = 'xkb_symbols "old" {\n\t// key <AC01> is home\n\t// like key <AC01>\n' .. line .. "};"
		local result = convert(helpers, spec, 1, { template = template })
		helpers.assert_contains(result.symbols_text, "\t// key <AC01> is home\n\t// like key <AC01>\n\tkey <AC01> { type")
	end)

	helpers.it("takes no longer name for a key's own, and a bare statement for its line", function()
		local result = convert(helpers, { maps = { [0] = { "a", "b" } } }, 2, { keycodes = { { "I1", 1 }, { "I12", 2 } },
			template = 'xkb_symbols "old" {\n\tkey <I12> { [ x ] };\n\tkey <I1>;\n};\n' })
		helpers.assert_eq(Builder.levels(result.symbols_text, "I1"):sub(1, 2), "a,")
		helpers.assert_eq(Builder.levels(result.symbols_text, "I12"):sub(1, 2), "b,")
	end)

	helpers.it("replaces a key's line that ends the file, up to its last semicolon", function()
		local result = convert(helpers, spec, 1, { template = "key <AC01> { [ x ] };" })
		helpers.assert_eq(result.symbols_text,
			Builder.named('key <AC01> { type[group1] = "SEVEN_TYPE", [a, NoSymbol, NoSymbol, NoSymbol, NoSymbol, NoSymbol, NoSymbol] }; // a      '))
	end)

	-- The JIS and ABNT keys: a layout that does not type on them keeps its file.
	helpers.it("adds an optional key after the includes only when the layout types on it", function()
		local keycodes = { { "AC01", 1 }, { "AE13", 2, true }, { "AB11", 3, true }, { "KPPT", 4, true }, { "AE14", 5, true } }
		local template = 'xkb_symbols "old" {\n' .. line .. "\tkey <KPPT> { [ x ] };\n\tinclude \"level3\"\n};\n};\n"
		local result = convert(helpers, { maps = { [0] = { "a", [4] = "c", [5] = { "mute" } }, [6] = { [2] = "b" } },
			actions = { { "mute", { "s", output = "x" } } } }, 5,
			{ keycodes = keycodes, template = template })
		local text = result.symbols_text
		helpers.assert_contains(text, Builder.named('\tinclude "level3"\n};\n\n\tkey <AE13> { type[group1] = "SEVEN_TYPE", '
			.. "[NoSymbol, NoSymbol, NoSymbol, NoSymbol, NoSymbol, NoSymbol, b] }; //       b\n};\n"))
		helpers.assert_eq(text:sub(1, 21), 'xkb_symbols "small" {')
		helpers.assert_nil(text:find("AB11", 1, true), "nothing types on it")
		helpers.assert_nil(text:find("AE14", 1, true), "its action is silent at rest")
		helpers.assert_eq(Builder.levels(text, "KPPT"):sub(1, 3), "c, ", "the template's own line is used")
		helpers.assert_eq(select(2, text:gsub("<KPPT>", "")), 1)
	end)

	helpers.it("refuses an added key when the template never closes its section", function()
		local err = refused(helpers, { maps = { [0] = { "a", "b" } } }, 2,
			{ keycodes = { { "AC01", 1 }, { "AE13", 2, true } }, template = line })
		helpers.assert_contains(err, "no closing };")
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("XKB symbols (shared contract)", function()
		describe_levels(helpers)
		describe_characters(helpers)
		describe_borrowed(helpers)
		describe_base_level_only(helpers)
		describe_template(helpers)
	end)
end

return M

--- tests/unit/layouts/engine/composer/test_xkb_converter_quoted_name.lua

--- ==============================================================================
--- MODULE: Quoted XKB Display Name
--- DESCRIPTION:
--- A quote or a backslash in a layout's display name stays inside its XKB string.
---
--- ROOT CAUSE ENCODED:
--- The name was written between quotes without escaping them, so the symbols
--- file of a name holding a quote no longer parsed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Keylayout = require("layouts.engine.composer.keylayout")
local Converter = require("layouts.engine.composer.xkb_converter")
local Paths = require("core.fs.engine.paths")

local DATA = helpers.driver_root() .. "/"
	.. require("core.text.engine.repo_root").id_from_tree("ergopti.linux.xkb_generation") .. "/data"





-- ===================================
-- ===================================
-- ======= 1/ Display Name ===========
-- ===================================
-- ===================================

--- Reads a whole file.
--- @param path string
--- @return string
local function read_all(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

helpers.describe("XKB converter display name", function()
	helpers.it("escapes quotes and backslashes", function()
		local corpus = assert(Json.decode(read_all(Paths.shared("tests/corpus/keylayout/xkb_conversion_vectors.json"))))
		local vector = corpus.vectors[1]
		local table_data = assert(Json.decode(read_all(Paths.shared("layouts/data/mac_keycodes.json"))))
		local keysyms = assert(Json.decode(read_all(DATA .. "/key_sym.json")))
		local result = assert(Converter.convert(assert(Keylayout.parse(vector.keylayout)), {
			keycodes = assert(Converter.keycodes(table_data, vector.convention)),
			keysyms = keysyms.keysyms,
			locale_extended_prefixes = keysyms.locale_extended_prefixes,
			template = read_all(DATA .. "/xkb_symbols.txt"),
			layout_id = vector.layout_id,
			display_name = 'My "best" \\ one',
			hints = vector.hints,
		}))
		helpers.assert_true(result.symbols_text:find('name[Group1] = "My \\"best\\" \\\\ one";', 1, true) ~= nil,
			"the name stays one quoted string")
	end)
end)

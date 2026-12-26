--- _shared/tests/lua/layouts/xkb/xkb_converter_rows_contract.lua

--- ==============================================================================
--- MODULE: XKB Number Row Contract
--- DESCRIPTION:
--- The number-row options `layouts.engine.composer.xkb_converter` applies while it
--- converts: the digit keys, and the three edge keys when asked, trade their
--- unshifted and Shift levels in the symbols file and in every dead-key sequence;
--- a choice the layout cannot take changes nothing and says why.
--- ==============================================================================

local M = {}

local Builder = require("tests.lua.layouts.xkb.xkb_layout_builder")

local ROW = { "AE01", "AE02", "AE03", "AE04", "AE05", "AE06", "AE07", "AE08", "AE09", "AE10", "TLDE", "AE11", "AE12" }
local SYMBOLS = { "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m" }
local SHIFTED = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "K", "L", "M" }

--- Thirteen row keys, symbols first: letters stand for the symbols. Caps types "n",
--- Shift with Caps "o" and AltGr "p" on every key.
local function row_layout()
	local maps = { [0] = {}, [1] = {}, [2] = {}, [3] = {}, [5] = {} }
	for code = 1, #ROW do
		maps[0][code], maps[2][code] = SYMBOLS[code], SHIFTED[code]
		maps[1][code], maps[3][code], maps[5][code] = "n", "o", "p"
	end
	return { maps = maps, actions = {}, terminators = {} }
end

--- The first `count` keys of the row.
local function row_keycodes(count)
	local list = {}
	for code = 1, count do list[code] = { ROW[code], code } end
	return list
end

local function convert(spec, rows, count)
	local Converter = require("layouts.engine.composer.xkb_converter")
	local options = Builder.options(count or #ROW, { keycodes = row_keycodes(count or #ROW), rows = rows })
	return Converter.convert(Builder.layout(spec), options)
end

--- The key's four typing levels: rest, Caps, Shift, Shift+Caps.
local function typed(result, key)
	return (Builder.levels(result.symbols_text, key):gsub(", NoSymbol, p, NoSymbol$", ""))
end

local function describe_swap(helpers)
	helpers.it("puts the digits first on the ten digit keys, Caps with them", function()
		local result = assert(convert(row_layout(), { order = "digits" }))
		for code = 1, 10 do
			helpers.assert_eq(typed(result, ROW[code]), SHIFTED[code] .. ", o, " .. SYMBOLS[code] .. ", " .. SYMBOLS[code], ROW[code])
		end
		helpers.assert_eq(typed(result, "TLDE"), "k, n, K, o", "the edge keys were not asked for")
		helpers.assert_eq(result.rows, { order = "digits", reason = "", edges = { stored = false, applies = false, reason = "" } })
	end)

	helpers.it("takes the three edge keys along when asked", function()
		local result = assert(convert(row_layout(), { order = "digits", edges = true }))
		for code = 11, 13 do
			helpers.assert_eq(typed(result, ROW[code]), SHIFTED[code] .. ", o, " .. SYMBOLS[code] .. ", " .. SYMBOLS[code], ROW[code])
		end
		helpers.assert_eq(typed(result, "AE10"), "0, o, j, j")
		helpers.assert_eq(result.rows.edges, { stored = true, applies = true, reason = "" })
	end)

	helpers.it("changes nothing for a choice the layout cannot take, and says why", function()
		for _, case in ipairs({
			{ { order = "symbols", edges = true }, "already_symbols_first", { stored = true, applies = false, reason = "no_ordering" } },
			{ { order = "native" }, "", { stored = false, applies = false, reason = "" } },
			{ { order = "upside-down", edges = "yes" }, "", { stored = false, applies = false, reason = "" } },
		}) do
			local result = assert(convert(row_layout(), case[1]))
			helpers.assert_eq(result.rows, { order = "native", reason = case[2], edges = case[3] })
			helpers.assert_eq(typed(result, "AE01"), "a, n, 1, o")
			helpers.assert_eq(typed(result, "AE12"), "m, n, M, o")
		end
	end)

	helpers.it("needs the edge keys only when they are asked for", function()
		helpers.assert_eq(assert(convert(row_layout(), { order = "digits" }, 10)).rows.order, "digits")
		local result, err = convert(row_layout(), { order = "digits", edges = true }, 10)
		helpers.assert_nil(result)
		helpers.assert_contains(tostring(err), "has no <TLDE>")
		result, err = convert(row_layout(), { order = "digits" }, 9)
		helpers.assert_nil(result)
		helpers.assert_contains(tostring(err), "has no <AE10>")
	end)
end

local function describe_dead_keys(helpers)
	helpers.it("judges an edge dead key by what it types alone", function()
		local spec = row_layout()
		spec.actions = { { "circ", { "none", next = "c" } }, { "same", { "none", next = "t" } }, { "bare", { "none", next = "u" } },
			{ "empty", { "none", next = "v" } } }
		spec.terminators = { c = "^", t = "^", v = "" }
		for _, case in ipairs({
			{ { "circ" }, { "same" }, "edges_same" }, { { "circ" }, { "bare" }, "" }, { { "circ" }, "^", "" },
			{ { "empty" }, { "bare" }, "" }, { { "circ" }, nil, "edges_incomplete" },
		}) do
			spec.maps[0][12], spec.maps[2][12] = case[1], case[2]
			local result = assert(convert(spec, { order = "digits", edges = true }))
			helpers.assert_eq(result.rows.edges, { stored = true, applies = case[3] == "", reason = case[3] })
			helpers.assert_eq(result.rows.order, "digits", "the digit keys still reorder")
		end
	end)

	-- Inside a dead state the swapped key must reach the result of the character it now
	-- sends: each level reads the action its partner level holds in the keyMaps.
	helpers.it("follows the traded levels in the dead-key sequences", function()
		local spec = row_layout()
		local function letter(id, text, result) return { id, { "none", output = text }, { "s", output = result } } end
		spec.actions = { { "enter", { "none", next = "s" } }, letter("rest", "a", "R"), letter("shift", "1", "S"),
			letter("caps", "q", "C"), letter("both", "r", "B"), letter("altgr", "t", "G"), letter("command", "u", "D") }
		spec.terminators = { s = "" }
		spec.maps[4] = { { "command" } }
		spec.maps[0][1], spec.maps[1][1], spec.maps[2][1], spec.maps[3][1] = { "rest" }, { "caps" }, { "shift" }, { "both" }
		spec.maps[5][1], spec.maps[5][2] = { "altgr" }, { "enter" }
		local result = assert(convert(spec, { order = "digits" }))
		helpers.assert_eq(Builder.levels(result.symbols_text, "AE01"), "1, r, a, a, u, t, NoSymbol")
		-- Caps no longer types "q", so its action is one no key uses, named after its character.
		helpers.assert_eq(result.compose_text, 'include "%L"\n\n\n<fiveeighths>\t: ""\n<fiveeighths> <t>\t: "G"\n<fiveeighths> <r>\t: "B"\n'
			.. '<fiveeighths> <q>\t: "C"\n<fiveeighths> <u>\t: "D"\n<fiveeighths> <a>\t: "R"\n<fiveeighths> <1>\t: "S"\n')
		helpers.assert_eq(result.conflicts, {})
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("XKB number row (shared contract)", function()
		describe_swap(helpers)
		describe_dead_keys(helpers)
	end)
end

return M

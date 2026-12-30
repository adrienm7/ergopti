--- _shared/tests/lua/layouts/layers/layer_file_format_contract.lua

--- ==============================================================================
--- MODULE: Layer File Format Contract
--- DESCRIPTION:
--- What a layers.toml may be spelled like (layer_actions.toml, "File format").
--- The check runs before the TOML decoder, so the decoder is injected here: a
--- spelling is accepted when the text reaches it, and refused with the line and
--- the reason the drivers show the user otherwise.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.layouts.layers.layer_fixture")

local NOT_A_VALUE = "a value is a one-line string, true, false, a decimal integer or a decimal float"
local NOT_A_PAIR = "expected a table header or one key = value pair (dotted keys are not part of the format)"
local NOT_A_HEADER = "a table header names bare keys only, like [layers.nav.all]"
local CONTROL = "control characters other than tab are not allowed"
local TOO_LONG = "an integer has at most 15 digits"

--- Loads a text and returns the result with the text the decoder received.
local function load_text(Layers, text)
	local decoded
	local result = Layers.load(text, "linux", Fixture.context(Layers), function(body)
		decoded = body
		return {}
	end)
	return result, decoded
end

--- Registers one test per accepted text.
local function accepts(helpers, Layers, texts)
	for _, text in ipairs(texts) do
		helpers.it("reads " .. string.format("%q", text), function()
			local result, decoded = load_text(Layers, text)
			helpers.assert_eq(result, { ok = true, errors = {}, layers = {}, written = {} })
			helpers.assert_eq(decoded, text)
		end)
	end
end

--- Registers one test per refused text: { text, detail }.
local function refuses(helpers, Layers, rows)
	for _, row in ipairs(rows) do
		helpers.it("refuses " .. string.format("%q", row[1]), function()
			local result, decoded = load_text(Layers, row[1])
			helpers.assert_eq(result, { ok = false, layers = {}, written = {},
				errors = { { code = "toml_invalid", detail = row[2] } } })
			helpers.assert_nil(decoded, "a refused file never reaches the decoder")
		end)
	end
end

--- @return table rows `k = <value>` refused with one reason per value.
local function values(reason, list)
	local rows = {}
	for _, value in ipairs(list) do rows[#rows + 1] = { "k = " .. value, "line 1: " .. reason } end
	return rows
end

--- @return table texts `k = <value>` for each value.
local function value_texts(list)
	local texts = {}
	for i, value in ipairs(list) do texts[i] = "k = " .. value end
	return texts
end

local function register_lines(helpers, Layers)
	helpers.describe("layer file format: lines and headers", function()
		accepts(helpers, Layers, {
			"\n\n", " \t \n", "# note", "\t # note", "a = 1\nb = 2", "a = 1\r\nb = 2\r", "a = 1\t",
			"[a]", "[a.b-c.D_9]", "[ a\t. b ]", "[a] # note", "[a]\t#note", "\t[a]  ",
			"a=1", "a \t=\t 1", "Key-_9 = 1", '"a.b c"\t= 1', '"a\\tb" = 1', "'a.b' \t = 1", '""=1',
		})
		refuses(helpers, Layers, {
			{ "a = 1\n\n[a", "line 3: " .. NOT_A_HEADER }, { "[]", "line 1: " .. NOT_A_HEADER },
			{ "[a..b]", "line 1: " .. NOT_A_HEADER }, { "[a] b", "line 1: " .. NOT_A_HEADER },
			{ "[[a]]", "line 1: " .. NOT_A_HEADER }, { '["a"]', "line 1: " .. NOT_A_HEADER },
			{ "[a b.c]", "line 1: " .. NOT_A_HEADER }, { "[a.b c]", "line 1: " .. NOT_A_HEADER },
			{ "a", "line 1: " .. NOT_A_PAIR }, { "a.b = 1", "line 1: " .. NOT_A_PAIR },
			{ "a b = 1", "line 1: " .. NOT_A_PAIR }, { "= 1", "line 1: " .. NOT_A_PAIR },
			{ '"a = 1', "line 1: " .. NOT_A_PAIR }, { '"a" 1', "line 1: " .. NOT_A_PAIR },
			{ '"a"b = 1', "line 1: " .. NOT_A_PAIR }, { '"a"\\ = 1', "line 1: " .. NOT_A_PAIR }, { "'a = 1", "line 1: " .. NOT_A_PAIR },
			{ "'a'b = 1", "line 1: " .. NOT_A_PAIR },
			{ '"a\\q" = 1', 'line 1: "\\q" is not a TOML escape' },
			{ '"a" = nope', "line 1: " .. NOT_A_VALUE }, { "'a' = nope", "line 1: " .. NOT_A_VALUE },
		})
	end)
end

local function register_control_characters(helpers, Layers)
	helpers.describe("layer file format: control characters", function()
		helpers.it("refuses every control character but tab, wherever it stands", function()
			local refused = { 127 }
			for byte = 0, 31 do
				-- 9 is tab, 10 ends the line.
				if byte ~= 9 and byte ~= 10 then refused[#refused + 1] = byte end
			end
			for _, byte in ipairs(refused) do
				for _, text in ipairs({ string.char(byte) .. "# a", "# a" .. string.char(byte) .. "b", "k = 'a" .. string.char(byte) .. "b'" }) do
					local result = load_text(Layers, "\n" .. text)
					helpers.assert_eq(result.errors, { { code = "toml_invalid", detail = "line 2: " .. CONTROL } },
						"byte " .. byte)
				end
			end
		end)
		accepts(helpers, Layers, { "k = 'a\tb'", "k = ' ~'", "k = '\194\128é'" })
		refuses(helpers, Layers, {
			{ "a = 1\r\r\n", "line 1: " .. CONTROL }, { "a = 1\rb = 2", "line 1: " .. CONTROL },
		})

		helpers.it("reads past one byte order mark, and only one", function()
			local BOM = "\239\187\191"
			local result, decoded = load_text(Layers, BOM .. "a = 1")
			helpers.assert_eq({ result.ok, decoded }, { true, "a = 1" })
			helpers.assert_eq(load_text(Layers, BOM .. BOM .. "a = 1").errors,
				{ { code = "toml_invalid", detail = "line 1: " .. NOT_A_PAIR } })
		end)
	end)
end

local function register_strings(helpers, Layers)
	helpers.describe("layer file format: strings", function()
		accepts(helpers, Layers, value_texts({
			'""', '"a"', '"a" # note', '"a"#note', '"a # b"', "''", "'a'", "'a' # note", "'a\\q'",
			'"\\b\\t\\n\\f\\r\\"\\\\"', '"\\\\q"', '"a\\\\"',
			'"\\u0001"', '"\\u00e9q"', '"\\uD7FF"', '"\\uE000"', '"\\uabcf\\uABCF\\u0989"', '"\\U0010FFFF"', '"\\U0001F600z"',
		}))
		refuses(helpers, Layers, values(NOT_A_VALUE, {
			'"', '"a', '"a\\"', '"a\\', '"a" b', '"a"b"', '"""a"""', "'", "'a", "'a' b", "'a'b'",
		}))
		refuses(helpers, Layers, values('"\\q" is not a TOML escape', { '"\\q"', '"a\\n\\q"', '"\\\\\\q"', '"\\u0041\\q"', '"\\U00000041\\q"' }))
		refuses(helpers, Layers, values('"\\u" is not a TOML escape',
			{ '"\\u"', '"\\u004"', '"\\u004g"', '"\\u004G"', '"\\u004/"', '"\\u004:"', '"\\u004@"', '"\\u004`"', '"\\ug041"' }))
		refuses(helpers, Layers, values('"\\U" is not a TOML escape', { '"\\U0041"', '"\\U0000041"', '"\\U0000004g"' }))
		refuses(helpers, Layers, values('"\\e" is not a TOML escape', { '"\\e"', '"\\e1"' }))
		refuses(helpers, Layers, values('"\\." is not a TOML escape', { '"\\."' }))
		for _, hex in ipairs({ "u0000", "uD800", "uDFFF", "uDABC", "U00000000", "U00110000", "U0000D800" }) do
			refuses(helpers, Layers, values('"\\' .. hex .. '" is not a character a layer file can hold', { '"a\\' .. hex .. 'b"' }))
		end
	end)
end

local function register_scalars(helpers, Layers)
	helpers.describe("layer file format: booleans and numbers", function()
		accepts(helpers, Layers, value_texts({
			"true", "false", "true # note", "false#note",
			"0", "+0", "-0", "1", "9", "-12", "+12", "10", "1_000", "1_0_0", "5 # note",
			"999999999999999", "999_999_999_999_999", "-999999999999999",
			"0.5", "1.0", "10.25", "+1.5", "-1.5", "1e5", "1E5", "1e+5", "1E-05", "1.5e10 # note", "0e0", "1234567890123456.5",
		}))
		refuses(helpers, Layers, values(TOO_LONG, { "1000000000000000", "1_000_000_000_000_000", "-1000000000000000 # note" }))
		refuses(helpers, Layers, values(NOT_A_VALUE, {
			"", "# note", "truer", "falsey", "True", "true false", "nope", "[1]", "{ a = 1 }",
			"00", "01", "0_1", "1__0", "1_", "_1", "+", "- 1", "+-1", "1 2", "0x1", "12a",
			"1.", ".5", "1.x", "01.5", "00.5", "1_0.5", "1.5.5", "1.5x", "1e", "1e+", "1.5e", "1ex", "1e5x", "1f5", "inf", "nan",
		}))
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local Layers = require("layouts.engine.layers.layers")
	register_lines(helpers, Layers)
	register_control_characters(helpers, Layers)
	register_strings(helpers, Layers)
	register_scalars(helpers, Layers)
end

return M

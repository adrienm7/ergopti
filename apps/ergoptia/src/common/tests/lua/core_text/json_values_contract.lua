--- common/tests/lua/core_text/json_values_contract.lua

--- ==============================================================================
--- MODULE: JSON Values Contract
--- DESCRIPTION:
--- What common/core/text/engine/json.lua reads and writes, value by value, on
--- both Lua runners: the exact text of every encoded kind, the exact value of
--- every decoded one, and the malformed documents each decoder refuses. The
--- expectations are literal, never computed by the codec under test.
--- ==============================================================================

local M = {}

-- U+FFFD, what a lone surrogate reads as.
local REPLACEMENT = "\239\191\189"
-- More nested arrays than either interpreter's stack holds.
local OVERFLOWING_DEPTH = 400000
-- An integer takes 37 instructions on either runtime, 68 through the search of a
-- fraction's shortest text.
local INTEGERS, INSTRUCTIONS_PER_INTEGER_MAX = 1000, 50

--- Loads a second codec from the same file, under a given global utf8.
--- @param Json table The loaded codec, which names the file.
--- @param native any What the global utf8 holds while the file loads.
--- @return table codec
local function load_with_utf8(Json, native)
	local path = debug.getinfo(Json.decode, "S").source:sub(2)
	local saved = rawget(_G, "utf8")
	rawset(_G, "utf8", native)
	local ok, codec = pcall(assert(loadfile(path)))
	rawset(_G, "utf8", saved)
	assert(ok, codec)
	return codec
end

--- The exact text of every encoded value.
local function encoder(helpers, Json)
	local eq = helpers.assert_eq

	helpers.describe("shared JSON encoder: exact text", function()
		helpers.it("writes nil, null, Booleans and strings", function()
			eq(Json.encode(nil), "null")
			eq(Json.encode(Json.decode_lossless("null")), "null")
			eq(Json.encode(true), "true")
			eq(Json.encode(false), "false")
			eq(Json.encode("é"), '"é"')
		end)

		helpers.it("writes null for the numbers JSON cannot hold", function()
			eq(Json.encode(0 / 0), "null")
			eq(Json.encode(math.huge), "null")
			eq(Json.encode(-math.huge), "null")
		end)

		helpers.it("writes integral values as integers up to fifteen digits", function()
			eq(Json.encode(0), "0")
			eq(Json.encode(tonumber("-0.0")), "-0")
			eq(Json.encode(1), "1")
			eq(Json.encode(-7.0), "-7")
			eq(Json.encode(999999999999999), "999999999999999")
			eq(Json.encode(-999999999999999), "-999999999999999")
			eq(Json.encode(1e15), "1e+15")
			eq(Json.encode(-1e15), "-1e+15")
			eq(Json.encode(1e300), "1e+300")
		end)

		helpers.it("writes a fraction with its shortest round-trip text", function()
			eq(Json.encode(0.35), "0.35")
			eq(Json.encode(-2.5), "-2.5")
			eq(Json.encode(0.1 + 0.2), "0.30000000000000004")
		end)

		helpers.it("escapes every character JSON forbids raw, and no other", function()
			eq(Json.quote('a"b\\c/d'), '"a\\"b\\\\c/d"')
			eq(Json.quote("\b\f\n\r\t"), '"\\b\\f\\n\\r\\t"')
			eq(Json.quote("\0\1\31\127"), '"\\u0000\\u0001\\u001f\\u007f"')
			eq(Json.quote(" ~é"), '" ~é"')
		end)

		helpers.it("writes a sequence as an array and fills its holes with null", function()
			eq(Json.encode({ 1, "b", false }), '[1,"b",false]')
			eq(Json.encode({ [1] = "a", [3] = "c" }), '["a",null,"c"]')
			eq(Json.encode({ [2] = "b" }), '[null,"b"]')
		end)

		helpers.it("writes any other table as an object of its text keys, sorted", function()
			eq(Json.encode({}), "{}")
			eq(Json.encode({ d = 4, b = 2, a = 1, c = { x = true }, e = 5, f = 6 }),
				'{"a":1,"b":2,"c":{"x":true},"d":4,"e":5,"f":6}')
			eq(Json.encode({ [1] = "dropped", a = 2 }), '{"a":2}')
			eq(Json.encode({ [0] = "dropped" }), "{}")
			eq(Json.encode({ [0] = "zero", [1] = "one" }), "{}")
			eq(Json.encode({ [1.5] = "dropped" }), "{}")
		end)

		helpers.it("keeps an explicit array an array, even empty", function()
			eq(Json.encode(Json.array({})), "[]")
			eq(Json.encode(Json.array({ 1, Json.array({}), "x" })), '[1,[],"x"]')
		end)

		helpers.it("gives nil for what it cannot write", function()
			eq(Json.encode(print), nil)
			eq(Json.encode(Json.array({ 1, print })), nil)
			local holed = Json.array({ 1, 2, 3 })
			holed[2] = nil
			eq(Json.encode(holed), nil)
			local keyed = Json.array({ 1 })
			keyed.name = "x"
			eq(Json.encode(keyed), nil)
		end)
	end)
end

--- What writing the most common number costs.
local function integer_cost(helpers, Json)
	helpers.describe("shared JSON encoder: cost", function()
		helpers.it("writes an integer without the search a fraction needs", function()
			local Instructions = require("tests.lua.core.instruction_count")
			Json.encode(0.5)
			local spent = Instructions.of(function()
				for value = 1, INTEGERS do Json.encode(value) end
			end) / INTEGERS
			helpers.assert_true(spent > 0 and spent < INSTRUCTIONS_PER_INTEGER_MAX, spent .. " instructions an integer")
		end)
	end)
end

--- Explicit arrays and the null token.
local function identities(helpers, Json)
	local eq = helpers.assert_eq

	helpers.describe("shared JSON decoder: identities", function()
		helpers.it("tells explicit arrays and null from everything else", function()
			eq(Json.is_array(Json.array({})), true)
			eq(Json.is_array({}), false)
			eq(Json.is_array("[]"), false)
			eq(Json.is_array(nil), false)
			eq(Json.is_null(Json.decode_lossless("null")), true)
			eq(Json.is_null({}), false)
			eq(Json.is_null(nil), false)
		end)

		helpers.it("copies the values of an array and leaves its source alone", function()
			local child, source = {}, { "a", "b" }
			source[3] = child
			local copy = Json.array(source)
			eq(#copy, 3)
			eq(copy[1], "a")
			eq(copy[2], "b")
			helpers.assert_true(rawequal(copy[3], child), "a child keeps its identity")
			helpers.assert_true(not rawequal(copy, source), "the outer table is a copy")
			eq(Json.is_array(source), false)
		end)

		helpers.it("refuses to make an array of anything but dense values", function()
			for _, refused in ipairs({ "text", 3, { a = 1 }, { [0] = 1 }, { [1] = 1, [3] = 3 }, { [1.5] = 1 },
				{ [1] = 1, a = 2 }, Json.decode_lossless("null") }) do
				local failure = helpers.assert_throws(function() Json.array(refused) end)
				helpers.assert_contains(failure, "JSON arrays require dense numeric values")
			end
		end)

		helpers.it("keeps the null token immutable and its metatable closed", function()
			local null = Json.decode_lossless("null")
			local failure = helpers.assert_throws(function() null.field = 1 end)
			helpers.assert_contains(failure, "json_values_contract.lua")
			helpers.assert_contains(failure, "JSON null is immutable")
			eq(rawget(null, "field"), nil)
			eq(getmetatable(null), false)
			helpers.assert_throws(function() setmetatable(null, {}) end)
		end)

		helpers.it("lets go of arrays and receipts nobody holds", function()
			-- The probe holds its keys weakly: one that stays is held by the codec.
			local probe = setmetatable({}, { __mode = "k" })
			local function fill()
				probe[Json.array({})] = "array"
				probe[Json.decode_lossless("[]")] = "decoded array"
				probe[select(2, Json.decode_root_object_source('{"a":1}'))] = "receipt"
			end
			fill()
			collectgarbage("collect")
			collectgarbage("collect")
			local _, held = next(probe)
			eq(held, nil)
		end)
	end)
end

--- The documents both decoders accept, and those both refuse.
local function accepted(helpers, Json)
	local eq = helpers.assert_eq

	helpers.describe("shared JSON decoder: accepted documents", function()
		for name, decode in pairs({ default = Json.decode, lossless = Json.decode_lossless }) do
			helpers.it(name .. ": reads scalars with any JSON whitespace around them", function()
				eq(decode(" \t\r\ntrue \t\r\n"), true)
				eq(decode("false"), false)
				eq(decode('""'), "")
				eq(decode("[true,false]"), { true, false })
			end)

			helpers.it(name .. ": reads every number form", function()
				eq(decode("0"), 0)
				eq(decode("-12"), -12)
				eq(decode("10.25"), 10.25)
				eq(decode("-0.5"), -0.5)
				eq(decode("2e3"), 2000)
				eq(decode("2E+3"), 2000)
				eq(decode("25e-1"), 2.5)
				eq(decode("-1.5e2"), -150)
			end)

			helpers.it(name .. ": reads every escape", function()
				eq(decode([["\"\\\/\b\f\n\r\t"]]), '"\\/\b\f\n\r\t')
				eq(decode([["a\u0041\u00e9\u20ACz"]]), "aAé€z")
				eq(decode([["\ud7ff\ue000"]]), "\237\159\191\238\128\128")
				eq(decode([["\ud800\udc00"]]), "\240\144\128\128")
				eq(decode([["x\udbff\udfffy"]]), "x\244\143\191\191y")
				eq(decode([["\ud83d\ude00"]]), "😀")
			end)

			helpers.it(name .. ": reads nested and empty containers", function()
				eq(decode(' { "a" : [ 1 , { "b" : [ ] } , "c" ] , "d" : { } } '), { a = { 1, { b = {} }, "c" }, d = {} })
				eq(decode("[[1,2],[3]]"), { { 1, 2 }, { 3 } })
				eq(decode('{"a":false,"":true}'), { a = false, [""] = true })
			end)

			helpers.it(name .. ": refuses a malformed document", function()
				for _, refused in ipairs({ "", " ", "{", "[", "]", "}", '{"a"', '{"a":', '{"a":1', '{"a":1,', '{"a":1,}', '{"a" 1}',
					'{"a";1}', '{a:1}', '{1:1}', '{"a":}', '{"a":1 "b":2}', '{"a":1;"b":2}', "{,}", '{"a', '{":null}',
					"[1", "[1,", "[1,]", "[1 2]", "[1;2]", "[,1]", "[}", '"', '"a', '"\\', '"\\"', '"\\u00', '"\\u00g0"', '"\\u12"',
					'"\\u-001', "tru", "trux", "fals", "falsy", "nul", "nule", "nil", "x", "-", "+1", ".5", "1e", "1+2",
					"1 2", "true false", '{} {}', "\11true", "'a'" }) do
					eq(decode(refused), nil, refused)
				end
				for _, value in ipairs({ 1, true, {} }) do eq(decode(value), nil) end
				eq(decode(nil), nil)
			end)

			helpers.it(name .. ": gives nil when the nesting overflows the stack", function()
				eq(decode(("["):rep(OVERFLOWING_DEPTH) .. ("]"):rep(OVERFLOWING_DEPTH)), nil)
			end)
		end
	end)
end

--- What the default decoder reads and the lossless one refuses.
local function tolerated(helpers, Json)
	local eq = helpers.assert_eq

	helpers.describe("shared JSON decoder: what only the default reading tolerates", function()
		helpers.it("replaces each lone surrogate, the lossless decoder refuses it", function()
			for raw, expected in pairs({
				[ [["\ud800"]] ] = REPLACEMENT,
				[ [["\udbffa"]] ] = REPLACEMENT .. "a",
				[ [["\udc00"]] ] = REPLACEMENT,
				[ [["\udfff"]] ] = REPLACEMENT,
				[ [["\ud800\udbff"]] ] = REPLACEMENT .. REPLACEMENT,
				[ [["\ud800\ue000"]] ] = REPLACEMENT .. "\238\128\128",
				[ [["\ud800\n"]] ] = REPLACEMENT .. "\n",
				[ [["\udc00\udc00"]] ] = REPLACEMENT .. REPLACEMENT,
				[ [["\ud800xydc00"]] ] = REPLACEMENT .. "xydc00",
				[ [["\ud800\u"]] ] = false,
			}) do
				eq(Json.decode(raw) or false, expected, raw)
				eq(Json.decode_lossless(raw), nil, raw)
			end
		end)

		helpers.it("reads a signed or spaced hexadecimal escape, the lossless decoder refuses it", function()
			for _, raw in ipairs({ [["\u+041"]], [["\u 041"]] }) do
				eq(Json.decode(raw), "A", raw)
				eq(Json.decode_lossless(raw), nil, raw)
			end
		end)

		helpers.it("keeps the character of an unknown escape, the lossless decoder refuses it", function()
			eq(Json.decode([["a\qb"]]), "aqb")
			eq(Json.decode_lossless([["a\qb"]]), nil)
		end)

		helpers.it("keeps raw control characters and broken UTF-8, the lossless decoder refuses them", function()
			for _, text in ipairs({ "a\0b", "a\1b", "a\tb", "a\31b", "a\128b", "a\255b", "\195", "a\237\160\128" }) do
				eq(Json.decode('"' .. text .. '"'), text)
				eq(Json.decode_lossless('"' .. text .. '"'), nil)
			end
			for _, text in ipairs({ "a b", "a\127b", "é€😀" }) do eq(Json.decode_lossless('"' .. text .. '"'), text) end
		end)

		helpers.it("lets the last duplicate win, the lossless decoder refuses it", function()
			eq(Json.decode('{"a":1,"a":2}'), { a = 2 })
			eq(Json.decode('{"a":1,"a":null}'), { a = 1 })
			eq(Json.decode_lossless('{"a":false,"a":1}'), nil)
			eq(Json.decode_lossless('{"a":null,"a":1}'), nil)
		end)

		helpers.it("reads loose numbers, the lossless decoder refuses them", function()
			eq(Json.decode("01"), 1)
			eq(Json.decode("1."), 1)
			eq(Json.decode("-012.5"), -12.5)
			eq(Json.decode("1e400"), math.huge)
			eq(Json.decode("-1e400"), -math.huge)
			for _, refused in ipairs({ "01", "-01", "00", "1.", "0.", "-012.5", "1.e2", "01e2", "1e400", "-1e400" }) do
				eq(Json.decode_lossless(refused), nil, refused)
			end
		end)

		helpers.it("tags only the arrays the lossless decoder reads", function()
			eq(Json.is_array(Json.decode_lossless('{"a":[1]}').a), true)
			eq(Json.is_array(Json.decode('{"a":[1]}').a), false)
			eq(Json.is_array(Json.decode_lossless("{}")), false)
		end)
	end)
end

--- The root several readers of one document share.
local function shared_document(helpers, Json)
	local eq = helpers.assert_eq

	helpers.describe("shared JSON decoder: a document several owners read", function()
		helpers.it("shares one root while the text is unchanged, and reads an edited text again", function()
			local first = Json.decode_shared("contract/a.json", '{"v":1}')
			eq(first, { v = 1 })
			helpers.assert_true(rawequal(Json.decode_shared("contract/a.json", '{"v":1}'), first), "one root per text")
			helpers.assert_true(not rawequal(Json.decode_shared("contract/b.json", '{"v":1}'), first), "one root per document")
			eq(Json.decode_shared("contract/a.json", '{"v":2}'), { v = 2 })
			eq(Json.decode_shared("contract/a.json", "{"), nil)
			eq(Json.decode_shared("contract/a.json", '{"v":1}'), { v = 1 })
		end)
	end)
end

--- Which utf8 library writes an escaped character.
local function utf8_library(helpers, Json)
	local eq = helpers.assert_eq

	helpers.describe("shared JSON decoder: the utf8 library it writes escapes with", function()
		helpers.it("uses the interpreter's own when it has one", function()
			local codec = load_with_utf8(Json, { char = function(code) return "<" .. code .. ">" end })
			eq(codec.decode([["\u00e9"]]), "<233>")
		end)

		helpers.it("uses the shim when there is none, or an unusable one", function()
			for _, native in ipairs({ false, {}, "text" }) do
				eq(load_with_utf8(Json, native or nil).decode([["\u20ac"]]), "€")
			end
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param Json table The shared codec.
function M.register(helpers, Json)
	encoder(helpers, Json)
	integer_cost(helpers, Json)
	identities(helpers, Json)
	accepted(helpers, Json)
	tolerated(helpers, Json)
	shared_document(helpers, Json)
	utf8_library(helpers, Json)
end

return M

--- tests/unit/core/lifecycle/engine/test_engine_base64.lua

--- ==============================================================================
--- MODULE: Base64 Codec Contract
--- DESCRIPTION:
--- RFC 4648 vectors and an independent bit-string reference encoder over every
--- 12-bit group, plus refusal of every non-canonical input.
--- ==============================================================================

local helpers = require("tests.helpers")
local Base64 = require("core.lifecycle.engine.compat.base64")

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

--- RFC 4648 §4 spelled bit by bit, independent of the production arithmetic.
local function reference(bytes)
	local bits = {}
	for index = 1, #bytes do
		local value = bytes:byte(index)
		for shift = 7, 0, -1 do bits[#bits + 1] = math.floor(value / 2 ^ shift) % 2 end
	end
	while #bits % 6 ~= 0 do bits[#bits + 1] = 0 end
	local out = {}
	for start = 1, #bits, 6 do
		local digit = 0
		for offset = 0, 5 do digit = digit * 2 + bits[start + offset] end
		out[#out + 1] = ALPHABET:sub(digit + 1, digit + 1)
	end
	while #out % 4 ~= 0 do out[#out + 1] = "=" end
	return table.concat(out)
end

local VECTORS = {
	{ "", "" }, { "f", "Zg==" }, { "fo", "Zm8=" }, { "foo", "Zm9v" }, { "foob", "Zm9vYg==" },
	{ "fooba", "Zm9vYmE=" }, { "foobar", "Zm9vYmFy" }, { "\0", "AA==" }, { "\0\0\0", "AAAA" },
	{ "\255\255\255", "////" }, { "\251\239\190", "++++" },
}

helpers.describe("base64 codec (engine-base64)", function()
	helpers.it("encodes and decodes the RFC 4648 vectors", function()
		for _, vector in ipairs(VECTORS) do
			helpers.assert_eq(Base64.encode(vector[1]), vector[2])
			helpers.assert_eq(Base64.decode(vector[2]), vector[1])
		end
	end)

	helpers.it("matches the reference over every 12-bit group and both tail lengths", function()
		local parts = {}
		for group = 0, 4095 do
			local combined = group * 4096 + (4095 - group)
			parts[#parts + 1] = string.char(math.floor(combined / 65536), math.floor(combined / 256) % 256, combined % 256)
		end
		local whole = table.concat(parts)
		for _, bytes in ipairs({ whole, whole .. "\200", whole .. "\200\77" }) do
			local encoded = Base64.encode(bytes)
			helpers.assert_true(encoded == reference(bytes), "encoding differs at length " .. #bytes)
			helpers.assert_true(Base64.decode(encoded) == bytes, "round trip differs at length " .. #bytes)
		end
		for value = 0, 255 do
			local one, two = string.char(value), string.char(255 - value, value)
			helpers.assert_eq(Base64.encode(one), reference(one))
			helpers.assert_eq(Base64.encode(two), reference(two))
			helpers.assert_true(Base64.decode(reference(one)) == one)
			helpers.assert_true(Base64.decode(reference(two)) == two)
		end
	end)

	helpers.it("answers nil for a value that is not a string", function()
		helpers.assert_nil(Base64.encode(nil))
		helpers.assert_nil(Base64.encode(5))
		helpers.assert_nil(Base64.encode({}))
		helpers.assert_nil(Base64.decode(nil))
		helpers.assert_nil(Base64.decode(1234))
		helpers.assert_nil(Base64.decode({}))
	end)

	helpers.it("refuses malformed, misplaced-padding and non-canonical input", function()
		for _, bad in ipairs({ "Z", "Zg", "Zg=", "Zm9vY", "====", "Z===", "=AAA", "A=AA", "AA=A", "Zg==Zg==",
				"Zh==", "Zm9=", "Zm9v!A==", "Zm.v", "Zm%v", "Zm\nv", "Zm-v", "Zm_v" }) do
			helpers.assert_nil(Base64.decode(bad), bad)
		end
	end)
end)

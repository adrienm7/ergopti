--- tests/unit/settings/migration/test_registry_cache_codec_mutation.lua

--- ==============================================================================
--- MODULE: Registry Cache Payload And Envelope, Byte For Byte
--- DESCRIPTION:
--- The typed payload is read back into the registry that rewrites a user's
--- settings, so its bytes, its bounds and each refusal are pinned exactly: the
--- expected bytes are spelled here from the format (a one-byte tag, big-endian
--- counts, length-prefixed strings, sorted keys), never taken from the encoder.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cache = require("settings.engine.registry_cache")

local MAX_BYTES = 4194304
local IDENTITY = string.rep("a1", 32)
local CHECKSUM = string.rep("0b", 32)
local TRUNCATED = "registry cache is truncated"

--- Asserts one refusal by its whole message.
local function refused(message, body, ...)
	local ok, err = pcall(body, ...)
	helpers.assert_eq(ok, false, message)
	helpers.assert_eq(err, message)
end

--- One big-endian 32-bit count.
local function u32(value) return string.char(0, 0, value // 256, value % 256) end

--- One length-prefixed string.
local function text(value) return u32(#value) .. value end

local function hash() return CHECKSUM end

helpers.describe("registry cache payload bytes", function()
	helpers.it("writes one tag per value, dense items first and sorted keys after", function()
		helpers.assert_eq(Cache.encode({}), "T" .. u32(0) .. u32(0))
		helpers.assert_eq(Cache.encode({ "ab", true, false, 258 }),
			"T" .. u32(4) .. u32(0) .. "S" .. text("ab") .. "10" .. "I" .. string.rep("\0", 6) .. "\1\2")
		helpers.assert_eq(Cache.encode({ -1 }), "T" .. u32(1) .. u32(0) .. "I" .. string.rep("\255", 8))
		helpers.assert_eq(Cache.encode({ 1.0 }), "T" .. u32(1) .. u32(0) .. "F\63\240" .. string.rep("\0", 6))
		helpers.assert_eq(Cache.encode({ "x", b = {}, a = true }),
			"T" .. u32(1) .. u32(2) .. "S" .. text("x") .. text("a") .. "1" .. text("b") .. "T" .. u32(0) .. u32(0))
	end)

	helpers.it("orders the keys of a table by text, whatever the table's own order", function()
		local model, expected = {}, {}
		for index, key in ipairs({ "h", "c", "f", "a", "e", "b", "g", "d" }) do model[key] = index % 2 == 0 end
		for _, key in ipairs({ "a", "b", "c", "d", "e", "f", "g", "h" }) do
			expected[#expected + 1] = text(key) .. (model[key] and "1" or "0")
		end
		helpers.assert_eq(Cache.encode(model), "T" .. u32(0) .. u32(8) .. table.concat(expected))
	end)

	helpers.it("reads each value back with its type", function()
		local value = Cache.decode("T" .. u32(3) .. u32(2) .. "I" .. string.rep("\0", 7) .. "\7"
			.. "F\63\240" .. string.rep("\0", 6) .. "S" .. text("") .. text("a") .. "0"
			.. text("b") .. "T" .. u32(1) .. u32(0) .. "1")
		helpers.assert_eq(value, { 7, 1.0, "", a = false, b = { true } })
		helpers.assert_eq({ math.type(value[1]), math.type(value[2]) }, { "integer", "float" })
	end)

	helpers.it("reads a value that ends exactly with the payload", function()
		for _, value in ipairs({ "", "ab", 258, 1.0, true, false, {} }) do
			helpers.assert_eq(Cache.decode(Cache.encode({ value })), { value })
			helpers.assert_eq(Cache.decode(Cache.encode({ key = value })), { key = value })
		end
	end)

	helpers.it("refuses what a decoded TOML document cannot hold", function()
		refused("registry cache encodes a decoded table only", Cache.encode, "text")
		refused("registry cache encodes a decoded table only", Cache.encode, nil)
		refused("registry cache refuses a table with a metatable", Cache.encode, { setmetatable({}, {}) })
		refused("registry cache contains an unsupported function value", Cache.encode, { print })
		local keys = "registry cache keys must be strings or dense array indices"
		refused(keys, Cache.encode, { [true] = 1 })
		refused(keys, Cache.encode, { [0] = 1 })
		refused(keys, Cache.encode, { 1, [1.5] = 1 })
		refused(keys, Cache.encode, { 1, [3] = 1 })
		refused("registry cache arrays must be dense", Cache.encode, { 1, nil, 3 })
	end)

	helpers.it("bounds the payload in both directions at the shared limit", function()
		helpers.assert_eq(Cache.max_bytes(), MAX_BYTES)
		-- One item: 9 bytes of table header, 5 of string header.
		local largest = Cache.encode({ string.rep("x", MAX_BYTES - 14) })
		helpers.assert_eq(#largest, MAX_BYTES)
		helpers.assert_eq(#Cache.decode(largest)[1], MAX_BYTES - 14)
		refused("registry cache payload exceeds its size limit", Cache.encode, { string.rep("x", MAX_BYTES - 13) })
		refused("registry cache requires a bounded payload", Cache.decode, largest .. "x")
		refused("registry cache requires a bounded payload", Cache.decode, {})
	end)

	helpers.it("refuses a payload cut at any byte of a scalar", function()
		for _, payload in ipairs({
			"", "S\0\0\0", "S" .. u32(1), "S" .. u32(3) .. "ab", "I" .. string.rep("\0", 7), "F" .. string.rep("\0", 7),
			"T" .. string.rep("\0", 7), "T" .. u32(1) .. u32(0) .. "S", "T" .. u32(0) .. u32(1) .. "\0",
			"T" .. u32(0) .. u32(1) .. text("k"),
		}) do refused(TRUNCATED, Cache.decode, payload) end
	end)

	helpers.it("refuses a forged shape", function()
		local impossible = "registry cache has an impossible collection count"
		refused(impossible, Cache.decode, "T" .. u32(1) .. u32(0))
		refused(impossible, Cache.decode, "T" .. u32(3) .. u32(0) .. "11")
		refused(impossible, Cache.decode, "T" .. u32(1) .. u32(1) .. "1")
		refused("registry cache has an unknown value tag", Cache.decode, "return {}")
		refused("registry cache has trailing bytes", Cache.decode, "T" .. u32(0) .. u32(0) .. "1")
		refused("registry cache root is not a table", Cache.decode, "1")
		local order = "registry cache has an unsorted or duplicate key"
		refused(order, Cache.decode, "T" .. u32(0) .. u32(2) .. text("b") .. "1" .. text("a") .. "1")
		refused(order, Cache.decode, "T" .. u32(0) .. u32(2) .. text("a") .. "1" .. text("a") .. "1")
	end)
end)

helpers.describe("registry cache envelope", function()
	helpers.it("frames the identity, the payload checksum and the payload", function()
		helpers.assert_eq(Cache.envelope(IDENTITY, "bytes\n", function(bytes)
			helpers.assert_eq(bytes, "bytes\n")
			return CHECKSUM:upper()
		end), IDENTITY .. "\n" .. CHECKSUM .. "\nbytes\n")
		helpers.assert_eq(Cache.open_envelope(IDENTITY .. "\n" .. CHECKSUM .. "\nT" .. u32(1) .. u32(0) .. "1", IDENTITY, hash),
			{ true })
	end)

	helpers.it("refuses a hash port that answers no digest", function()
		for _, digest in ipairs({ false, 7, "", CHECKSUM:sub(2), CHECKSUM .. "0", CHECKSUM:sub(2) .. "g" }) do
			refused("registry cache could not hash the payload", Cache.envelope, IDENTITY, "bytes", function() return digest end)
		end
	end)

	helpers.it("separates a malformed file from one of another identity", function()
		local payload = "T" .. u32(0) .. u32(0)
		refused("registry cache envelope could not be read", Cache.open_envelope, nil, IDENTITY, hash)
		for _, malformed in ipairs({
			"", payload, IDENTITY .. "\n" .. payload, IDENTITY .. CHECKSUM .. "\n" .. payload,
			IDENTITY:sub(2) .. "\n" .. CHECKSUM .. "\n" .. payload, IDENTITY .. "a\n" .. CHECKSUM .. "\n" .. payload,
			IDENTITY .. "\n" .. CHECKSUM:sub(2) .. "\n" .. payload, IDENTITY .. "\n" .. CHECKSUM .. "0\n" .. payload,
			IDENTITY:upper() .. "\n" .. CHECKSUM .. "\n" .. payload, IDENTITY .. "\n" .. CHECKSUM:upper() .. "\n" .. payload,
		}) do refused("registry cache envelope is malformed", Cache.open_envelope, malformed, IDENTITY, hash) end
		local ok, err = pcall(Cache.open_envelope, CHECKSUM .. "\n" .. CHECKSUM .. "\ncorrupt", IDENTITY, hash)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(err, { stale = true, detail = "registry cache was built from another parser or registry" })
	end)

	helpers.it("refuses a payload its checksum does not cover", function()
		refused("registry cache payload checksum does not match", Cache.open_envelope,
			IDENTITY .. "\n" .. IDENTITY .. "\nT" .. u32(0) .. u32(0), IDENTITY, hash)
		refused("registry cache could not hash the payload", Cache.open_envelope,
			IDENTITY .. "\n" .. CHECKSUM .. "\nT" .. u32(0) .. u32(0), IDENTITY, function() return nil end)
	end)
end)

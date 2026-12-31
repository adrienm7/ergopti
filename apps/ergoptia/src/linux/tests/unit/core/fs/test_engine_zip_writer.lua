--- tests/unit/core/fs/test_engine_zip_writer.lua

--- ==============================================================================
--- MODULE: ZIP Writer Bytes and Refusals
--- DESCRIPTION:
--- Compares core/fs/engine/zip_writer with a golden archive built from the ZIP
--- specification by an independent writer (Python struct + zlib.crc32), and
--- pins every refusal and its limit. The macOS suite runs this file too, so the
--- Lua 5.4 bit operations answer the same bytes as the LuaJIT ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local Zip = require("core.fs.engine.zip_writer")

local STAMP = { year = 2026, month = 11, day = 25, hour = 13, min = 47, sec = 59 }

--- @return string bytes The bytes a hexadecimal text spells.
local function unhex(text)
	return (text:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

--- Every byte value once, in order.
local function every_byte()
	local out = {}
	for code = 0, 255 do out[#out + 1] = string.char(code) end
	return table.concat(out)
end

--- Three stored entries: text, every byte under a UTF-8 name, and an empty one.
local GOLDEN = unhex(table.concat({
	"504b0304140000080000fd6d795d9fa817f8040000000400000005000000612e6c6f676f6e650a504b03041400000800",
	"00fd6d795d738c052900010000000100000a0000006469722fc3a92e62696e000102030405060708090a0b0c0d0e0f10",
	"1112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f40",
	"4142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f70",
	"7172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0",
	"a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0",
	"d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff50",
	"4b0304140000080000fd6d795d00000000000000000000000005000000656d707479504b01021400140000080000fd6d",
	"795d9fa817f80400000004000000050000000000000000000000000000000000612e6c6f67504b010214001400000800",
	"00fd6d795d738c052900010000000100000a00000000000000000000000000270000006469722fc3a92e62696e504b01",
	"021400140000080000fd6d795d00000000000000000000000005000000000000000000000000004f010000656d707479",
	"504b050600000000030003009e000000720100000000",
}))

--- Little-endian integer of `size` bytes at `at` (1-based).
local function le(bytes, at, size)
	local value = 0
	for index = size, 1, -1 do value = value * 256 + bytes:byte(at + index - 1) end
	return value
end

--- The message of the error `call` raises; fails the case when it returns.
local function refusal(call)
	local ok, message = pcall(call)
	helpers.assert_eq(ok, false, "the call must be refused")
	return tostring(message)
end

--- A refusal names its reason and is reported at the caller's line.
local function refused(call, reason)
	local message = refusal(call)
	helpers.assert_true(message:find(reason, 1, true) ~= nil, "expected '" .. reason .. "', got: " .. message)
	helpers.assert_true(message:find("test_engine_zip_writer%.lua:%d+:") ~= nil,
		"the error must point at the caller: " .. message)
end

local function build(entries, stamp) return Zip.build(entries, stamp or STAMP) end

--- The upvalue `name` of a build function and its position.
local function build_upvalue(run, name)
	for index = 1, 64 do
		local found, value = debug.getupvalue(run, index)
		if found == nil then break end
		if found == name then return value, index end
	end
	error("Zip.build has no upvalue " .. name)
end

--- Runs body with a private build whose 4 GiB limit is lowered: a string that
--- long cannot be built under LuaJIT, so the boundary is exercised at a small
--- value. A private copy, set before its first call: LuaJIT may compile an
--- upvalue into its traces as a constant.
local function with_limit(limit, body)
	package.loaded["core.fs.engine.zip_writer"] = nil
	local private = require("core.fs.engine.zip_writer")
	package.loaded["core.fs.engine.zip_writer"] = Zip
	local _, index = build_upvalue(private.build, "LIMIT")
	debug.setupvalue(private.build, index, limit)
	body(function(entries) return private.build(entries, STAMP) end)
end

helpers.describe("ZIP writer: exact bytes (engine-zip-writer)", function()
	helpers.it("matches the golden archive byte for byte", function()
		local bytes = build({ { name = "a.log", data = "one\n" }, { name = "dir/\195\169.bin", data = every_byte() },
			{ name = "empty", data = "" } })
		helpers.assert_eq(#bytes, #GOLDEN)
		helpers.assert_true(bytes == GOLDEN, "the archive bytes differ from the golden")
	end)

	helpers.it("computes CRC-32 of known byte strings", function()
		helpers.assert_eq(Zip.crc32(every_byte()), 0x29058C73)
		helpers.assert_eq(Zip.crc32("one\n"), 0xF817A89F)
		helpers.assert_eq(Zip.crc32("a"), 0xE8B7BE43)
		helpers.assert_eq(Zip.crc32("\0"), 0xD202EF8D)
		helpers.assert_eq(Zip.crc32("\255"), 0xFF000000)
	end)

	helpers.it("dates an entry before 1980 with the first DOS day, and 1981 with year one", function()
		local function date_word(year)
			local bytes = build({ { name = "a", data = "" } },
				{ year = year, month = 1, day = 2, hour = 0, min = 0, sec = 0 })
			return le(bytes, 13, 2), le(bytes, 11, 2)
		end
		-- (year - 1980) * 512 + month * 32 + day
		helpers.assert_eq(date_word(1970), 34)
		helpers.assert_eq(date_word(1979), 34)
		helpers.assert_eq(date_word(1980), 34)
		helpers.assert_eq(date_word(1981), 546)
	end)

	helpers.it("pins the classic 4 GiB limit of an archive without ZIP64", function()
		helpers.assert_eq((build_upvalue(Zip.build, "LIMIT")), 4294967295)
	end)
end)

helpers.describe("ZIP writer: refusals (engine-zip-writer)", function()
	helpers.it("refuses a name whose first byte is a backslash or a NUL", function()
		for _, name in ipairs({ "\\a", "\0a" }) do
			refused(function() local out = build({ { name = name, data = "" } }); return out end,
				"zip_writer.build: invalid or repeated entry name " .. name)
		end
	end)

	helpers.it("refuses a non-string CRC input", function()
		refused(function() local crc = Zip.crc32(12); return crc end, "zip_writer.crc32: data must be a string")
	end)

	helpers.it("refuses a missing or empty entry list and a stamp without a year", function()
		local need = "zip_writer.build: at least one entry is required"
		refused(function() local out = build(nil); return out end, need)
		refused(function() local out = build({}); return out end, need)
		refused(function() local out = build("entries"); return out end, need)
		local date = "zip_writer.build: stamp must be a date table"
		refused(function() local out = Zip.build({ { name = "a", data = "" } }, nil); return out end, date)
		refused(function() local out = build({ { name = "a", data = "" } }, { year = "2026" }); return out end, date)
		refused(function() local out = build({ { name = "a", data = "" } }, "today"); return out end, date)
	end)

	helpers.it("refuses a name that is not a relative forward-slash path", function()
		for _, name in ipairs({ "", "/abs", "a\\b", "a\0b" }) do
			refused(function() local out = build({ { name = name, data = "" } }); return out end,
				"zip_writer.build: invalid or repeated entry name " .. name)
		end
		refused(function() local out = build({ { name = 7, data = "" } }); return out end,
			"zip_writer.build: invalid or repeated entry name 7")
		refused(function() local out = build({ { name = "a", data = "" }, { name = "a", data = "x" } }); return out end,
			"zip_writer.build: invalid or repeated entry name a")
	end)

	helpers.it("refuses a dot or dot-dot segment anywhere and admits dotted names", function()
		for _, name in ipairs({ "..", ".", "a/../b", "a/./b", "a/..", "../a" }) do
			refused(function() local out = build({ { name = name, data = "" } }); return out end,
				"zip_writer.build: entry name escapes the archive: " .. name)
		end
		for _, name in ipairs({ "...", ".hidden", "a..b", "a/b." }) do
			helpers.assert_type(build({ { name = name, data = "" } }), "string", name)
		end
	end)

	helpers.it("refuses data that is not a string", function()
		refused(function() local out = build({ { name = "a", data = 5 } }); return out end,
			"zip_writer.build: entry data must be a string: a")
	end)
end)

helpers.describe("ZIP writer: size limits (engine-zip-writer)", function()
	helpers.it("admits a 65535-byte name and refuses a longer one", function()
		helpers.assert_type(build({ { name = string.rep("n", 65535), data = "" } }), "string")
		refused(function() local out = build({ { name = string.rep("n", 65536), data = "" } }); return out end,
			"zip_writer.build: entry too large for ZIP: nnn")
	end)

	helpers.it("refuses an entry at the limit and admits one byte less", function()
		-- The archive limit is above the entry limit, so only the entry check can answer.
		with_limit(200, function(limited)
			refused(function() local out = limited({ { name = "a", data = string.rep("x", 200) } }); return out end,
				"zip_writer.build: entry too large for ZIP: a")
		end)
		with_limit(200, function(limited)
			refused(function() local out = limited({ { name = "a", data = string.rep("x", 199) } }); return out end,
				"zip_writer.build: archive too large for ZIP")
		end)
	end)

	helpers.it("refuses local records that reach the limit", function()
		-- One entry "a" with 10 bytes takes 30 + 1 + 10 = 41 bytes of local records.
		-- Its directory (47 bytes) then decides: 41 + 47 = 88.
		local entries = { { name = "a", data = string.rep("x", 10) } }
		with_limit(89, function(limited) helpers.assert_type(limited(entries), "string") end)
		with_limit(88, function(limited)
			refused(function() local out = limited(entries); return out end, "zip_writer.build: archive too large for ZIP")
		end)
		-- At exactly the local size, the refusal comes while the entries are added,
		-- before the second entry is looked at.
		with_limit(41, function(limited)
			local two = { entries[1], { name = "", data = "" } }
			refused(function() local out = limited(two); return out end, "zip_writer.build: archive too large for ZIP")
		end)
		with_limit(42, function(limited)
			local two = { entries[1], { name = "", data = "" } }
			refused(function() local out = limited(two); return out end, "invalid or repeated entry name")
		end)
	end)

	helpers.it("counts 65535 entries and refuses the 65536th", function()
		local entries = {}
		for index = 1, 65535 do entries[index] = { name = tostring(index), data = "" } end
		local bytes = build(entries)
		helpers.assert_eq(le(bytes, #bytes - 21 + 10, 2), 65535, "entry count")
		entries[65536] = { name = "65536", data = "" }
		refused(function() local out = build(entries); return out end, "zip_writer.build: archive too large for ZIP")
	end)
end)

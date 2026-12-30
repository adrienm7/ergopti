--- common/tests/lua/dictionary/words_unpack_contract.lua

--- ==============================================================================
--- MODULE: Unpacking The Words Of A Language (Shared)
--- DESCRIPTION:
--- The gzip file of a language read by the drivers' own Lua: the headers other
--- packers write, the pauses that let typing go on, and each file refused
--- instead of giving words that are not the ones published.
--- ==============================================================================

local MOST = 100000
local EXTRA, NAME, COMMENT = 4, 8, 16

local function little_endian(value, count)
	local bytes = {}
	for index = 1, count do
		bytes[index] = string.char(value % 256)
		value = math.floor(value / 256)
	end
	return table.concat(bytes)
end

--- A gzip file around a deflate stream.
--- @param stream string
--- @param length integer What the trailer says the text weighs.
--- @param flags integer|nil The header's flags.
--- @param fields string|nil What these flags announce.
local function gzip(stream, length, flags, fields)
	return "\31\139\8" .. string.char(flags or 0) .. ("\0"):rep(6) .. (fields or "") .. stream
		.. ("\0"):rep(4) .. little_endian(length, 4)
end

--- One last block that holds a text as it is.
local function stored(text)
	return "\1" .. little_endian(#text, 2) .. little_endian(65535 - #text, 2) .. text
end

--- The bytes of a list of bits, in the order a stream reads them.
local function packed_bits(bits)
	local bytes = {}
	for at = 1, #bits, 8 do
		local value = 0
		for index = 7, 0, -1 do value = value * 2 + (bits:byte(at + index) == 49 and 1 or 0) end
		bytes[#bytes + 1] = string.char(value)
	end
	return table.concat(bytes)
end

-- The codes of the fixed table (RFC 1951, 3.2.6): the last block, « a », the end, a length of 3.
local FIXED_BLOCK, LETTER_A, END, LENGTH_3 = "110", "10010001", "0000000", "0000001"

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local Inflate = require("dictionary.engine.words.data.inflate")

	local function refused(packed, why)
		local ok, raised = pcall(Inflate.gunzip, packed, MOST)
		helpers.assert_eq({ ok, raised }, { false, "inflate: " .. why })
	end

	helpers.describe("words of a language, unpacked", function()
		helpers.it("reads past what a packer adds to the header", function()
			for _, case in ipairs({
				{ EXTRA, "\3\0\1\2\3" }, { EXTRA, "\2\1" .. ("x"):rep(258) }, { NAME, "fr.txt\0" }, { COMMENT, "words\0" },
				{ EXTRA + NAME + COMMENT, "\1\0\9fr.txt\0words\0" },
			}) do
				helpers.assert_eq(Inflate.gunzip(gzip(stored("je suis"), 7, case[1], case[2]), MOST), "je suis")
			end
		end)

		helpers.it("refuses a header whose name never ends", function()
			refused("\31\139\8\8" .. ("\0"):rep(6) .. "fr.txt", "a gzip header cut short")
		end)

		helpers.it("lets typing go on while a long text is unpacked, and gives it whole", function()
			local pauses = 0
			local letters = 10000
			local stream = packed_bits(FIXED_BLOCK .. LETTER_A:rep(letters) .. END)
			local text = Inflate.gunzip(gzip(stream, letters), MOST, function() pauses = pauses + 1 end)
			helpers.assert_eq(text, ("a"):rep(letters))
			helpers.assert_eq(pauses, 2, "one pause every 4096 symbols")
		end)

		helpers.it("refuses a file that is not the one published", function()
			refused(gzip(stored("je suis"), 8), "the output is not the size the gzip trailer gives")
			refused(gzip(packed_bits("111"), 0), "a block of an unknown kind")
			refused(gzip(packed_bits(FIXED_BLOCK .. LETTER_A .. LENGTH_3 .. ("1"):rep(24)), 4),
				"a code that no symbol has")
		end)
	end)
end

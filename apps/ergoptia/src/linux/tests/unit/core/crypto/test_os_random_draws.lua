--- tests/unit/core/crypto/test_os_random_draws.lua

--- ==============================================================================
--- MODULE: Kernel Random Draws
--- DESCRIPTION:
--- Pins the arithmetic and the ownership of the two readers of /dev/urandom:
--- which scripted bytes give which integer, the first refused value of the
--- biased tail, a one-value range, an empty range, and the release of the
--- kernel handle on every path. The shared contracts check the draws of the
--- real generator only.
--- ==============================================================================

local helpers = require("tests.helpers")
local OsRandom = require("core.crypto.engine.os_random")
local RandomSource = require("core.crypto.engine.random_source")

--- An opener serving scripted reads, which records what it was asked.
--- @param reads table One string per read; a missing entry reads nothing.
--- @return function open
--- @return table seen { opened, counts, closed }
local function scripted(reads)
	local seen = { opened = {}, counts = {}, closed = 0 }
	return function(path, mode)
		seen.opened[#seen.opened + 1] = path .. " " .. mode
		return {
			read = function(_, count)
				seen.counts[#seen.counts + 1] = count
				return reads[#seen.counts]
			end,
			close = function() seen.closed = seen.closed + 1 end,
		}
	end, seen
end





-- ===================================
-- ===================================
-- ======= 1/ Bounded Integers =======
-- ===================================
-- ===================================

helpers.describe("a bounded draw of the kernel generator", function()
	helpers.it("reads its six bytes as one big-endian number", function()
		-- 0x010203040506 = 1108152157446
		helpers.assert_eq(OsRandom.integer(0, 2 ^ 48 - 1, (scripted({ "\1\2\3\4\5\6" }))), 1108152157446)
		helpers.assert_eq(OsRandom.integer(100, 199, (scripted({ "\1\2\3\4\5\6" }))), 146)
	end)

	helpers.it("refuses the first value of the biased tail and keeps the last fair one", function()
		-- 2^48 = 281474976710656, so ten divides it up to ...650: 0xFFFFFFFFFFFA
		local open, seen = scripted({ "\255\255\255\255\255\250", "\0\0\0\0\0\4" })
		helpers.assert_eq(OsRandom.integer(1, 10, open), 5, "the refused value would have given 1")
		helpers.assert_eq(#seen.counts, 2)
		open, seen = scripted({ "\255\255\255\255\255\249", "\0\0\0\0\0\4" })
		helpers.assert_eq(OsRandom.integer(1, 10, open), 10)
		helpers.assert_eq(#seen.counts, 1)
	end)

	helpers.it("draws the only value of a one-value range and refuses an empty range", function()
		helpers.assert_eq(OsRandom.integer(7, 7, (scripted({ "\255\255\255\255\255\255" }))), 7)
		local open, seen = scripted({ "\0\0\0\0\0\0" })
		local refusal = helpers.assert_throws(function() OsRandom.integer(8, 7, open) end)
		helpers.assert_eq((tostring(refusal):gsub("^.-:%d+: ", "")), "a random range must not be empty")
		helpers.assert_eq(#seen.opened, 0, "no byte is drawn for a refused range")
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Kernel Handle =======
-- ================================
-- ================================

helpers.describe("the kernel generator's handle", function()
	helpers.it("is read once, in binary, and released whether the read is whole or short", function()
		for _, case in ipairs({ { "abcd", "abcd" }, { "abc", nil }, { nil, nil } }) do
			local open, seen = scripted({ case[1] })
			helpers.assert_eq(OsRandom.bytes(4, open), case[2])
			helpers.assert_eq(seen, { opened = { "/dev/urandom rb" }, counts = { 4 }, closed = 1 })
		end
	end)

	helpers.it("is released by the key and token source too", function()
		local original = io.open
		for _, case in ipairs({ { "abcd", "abcd" }, { "abc", nil }, { nil, nil } }) do
			local open, seen = scripted({ case[1] })
			io.open = open
			local ok, bytes = pcall(RandomSource.bytes, 4)
			io.open = original
			helpers.assert_true(ok, tostring(bytes))
			helpers.assert_eq(bytes, case[2])
			helpers.assert_eq(seen, { opened = { "/dev/urandom rb" }, counts = { 4 }, closed = 1 })
		end
	end)
end)

--- _shared/tests/lua/core/os_random_contract.lua

--- ==============================================================================
--- MODULE: Operating System Random Numbers Contract
--- DESCRIPTION:
--- Passwords of a hotstring template are drawn through
--- core/crypto/engine/os_random.lua. The macOS and Linux suites both check that
--- the draw stays in its range, reaches both ends, throws away the biased tail
--- and answers nil (never a weaker number) when the kernel gives nothing.
--- ==============================================================================

local M = {}

--- An opener that serves scripted bytes, one string per read.
local function scripted(reads)
	local index = 0
	return function()
		return {
			read = function()
				index = index + 1
				return reads[index]
			end,
			close = function() end,
		}
	end
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
--- @param driver string The driver's name, for the case titles.
function M.register(helpers, driver)
	local OsRandom = require("core.crypto.engine.os_random")
	local ZERO, ALL = string.rep("\0", 6), string.rep("\255", 6)

	helpers.describe("operating system random numbers (os-random)", function()
		helpers.it("(os-random) " .. driver .. " draws from the kernel inside the range", function()
			local seen, count = {}, 0
			for _ = 1, 400 do
				local value = OsRandom.integer(3, 6)
				helpers.assert_true(value >= 3 and value <= 6, "a draw stays in its range")
				if not seen[value] then count = count + 1 end
				seen[value] = true
			end
			helpers.assert_eq(count, 4, "every value of the range is drawn")
			helpers.assert_eq(#OsRandom.bytes(16), 16)
		end)

		helpers.it("(os-random) " .. driver .. " redraws a value of the biased tail", function()
			helpers.assert_eq(OsRandom.integer(1, 10, scripted({ ZERO })), 1)
			-- 256^6 is not a multiple of 10: the last values would favour the low digits.
			helpers.assert_eq(OsRandom.integer(1, 10, scripted({ ALL, ZERO })), 1, "the tail is thrown away")
			helpers.assert_eq(OsRandom.integer(1, 16, scripted({ ALL, ZERO })), 16, "a power of two has no tail")
		end)

		helpers.it("(os-random) " .. driver .. " answers nil when the kernel gives nothing", function()
			helpers.assert_eq(OsRandom.integer(1, 10, function() return nil end), nil)
			helpers.assert_eq(OsRandom.integer(1, 10, scripted({ "short" })), nil, "a short read is no draw")
		end)
	end)
end

return M

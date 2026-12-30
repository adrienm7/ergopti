--- _shared/tests/lua/core_fs/os_random_range_contract.lua

--- ==============================================================================
--- MODULE: Operating System Random Numbers Range Contract
--- DESCRIPTION:
--- A draw uses six bytes of the kernel's generator. A range they cannot cover is
--- a bug of the caller and is refused: the rejection limit became zero, so the
--- draw read the kernel forever. The macOS and Linux suites both check it.
--- ==============================================================================

local M = {}

-- 256 ^ 6, the number of values six random bytes hold
local WIDEST = 281474976710656

--- An opener that serves the same bytes a bounded number of times, then nothing,
--- so a draw that would never end answers nil instead of hanging the suite.
local function repeating(bytes, count)
	local reads = 0
	return function()
		reads = reads + 1
		if reads > count then return nil end
		return { read = function() return bytes end, close = function() end }
	end
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
--- @param driver string The driver's name, for the case titles.
function M.register(helpers, driver)
	local OsRandom = require("core.crypto.engine.os_random")
	local ZERO, ALL = string.rep("\0", 6), string.rep("\255", 6)

	helpers.describe("operating system random numbers range (os-random-range)", function()
		helpers.it("(os-random-range) " .. driver .. " refuses a range wider than six bytes", function()
			for _, range in ipairs({ { 0, WIDEST }, { -1, WIDEST - 1 } }) do
				local ok, err = pcall(OsRandom.integer, range[1], range[2], repeating(ZERO, 3))
				helpers.assert_eq(ok, false, "a range no draw can cover is refused")
				helpers.assert_contains(tostring(err), "wider than the random bytes")
			end
		end)

		helpers.it("(os-random-range) " .. driver .. " draws both ends of the widest range", function()
			helpers.assert_eq(OsRandom.integer(0, WIDEST - 1, repeating(ZERO, 1)), 0)
			helpers.assert_eq(OsRandom.integer(0, WIDEST - 1, repeating(ALL, 1)), WIDEST - 1)
		end)
	end)
end

return M

--- _shared/tests/lua/core/random_source_contract.lua

--- The shared random source on both Lua drivers.

local M = {}

--- Registers the contract with a driver's test helpers.
--- @param helpers table
function M.register(helpers)
	local Random = require("core.crypto.engine.random_source")

	helpers.describe("random source", function()
		helpers.it("gives exactly the bytes asked for, never the same", function()
			local first, second = Random.bytes(32), Random.bytes(32)
			helpers.assert_eq({ #first, #second }, { 32, 32 })
			helpers.assert_true(first ~= second)
		end)

		helpers.it("answers nothing rather than fewer bytes", function()
			local open = io.open
			for _, handle in ipairs({ false, { read = function() return "short" end, close = function() end } }) do
				io.open = function() return handle or nil end
				local ok, bytes = pcall(Random.bytes, 32)
				io.open = open
				helpers.assert_true(ok)
				helpers.assert_nil(bytes)
			end
		end)
	end)
end

return M

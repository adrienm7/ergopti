--- _shared/tests/lua/core/scratch_path_contract.lua

--- ==============================================================================
--- MODULE: Shared Lua Scratch Path Contract
--- DESCRIPTION:
--- Two test processes that start in the same second, with the generator in the
--- same state, must still get different fixture files.
--- ==============================================================================

local M = {}
local MODULE = "tests.lua.core.scratch_path"
local FIXED_SECOND = 1700000000
local FIXED_SEED = 1

--- What a new process answers first: a fresh module, one clock, one seed.
--- @return string path
local function first_path_of_a_process()
	local loaded, time = package.loaded[MODULE], os.time
	package.loaded[MODULE] = nil
	os.time = function() return FIXED_SECOND end
	math.randomseed(FIXED_SEED)
	local ok, path = pcall(function() return require(MODULE).new("contract", ".toml") end)
	package.loaded[MODULE], os.time = loaded, time
	if not ok then error(path, 0) end
	return path
end

--- Registers the check in each driver's runner owner.
--- @param helpers table Actual driver's describe/it/assertion functions.
function M.run(helpers)
	helpers.describe("Lua test scratch paths", function()
		helpers.it("two processes of the same second never share a file (test-scratch-path)", function()
			local first, second = first_path_of_a_process(), first_path_of_a_process()
			helpers.assert_true(first ~= second, "both processes were given " .. first)
			helpers.assert_eq(first:sub(-5), ".toml")
			local file = io.open(first, "r")
			if file then file:close() end
			helpers.assert_nil(file, "nothing exists at a fresh path")
		end)
	end)
end

return M

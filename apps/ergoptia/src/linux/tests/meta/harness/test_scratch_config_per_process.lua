--- tests/meta/harness/test_scratch_config_per_process.lua

--- ==============================================================================
--- MODULE: One Scratch Configuration per Test Process
--- DESCRIPTION:
--- The test files run in several processes at once, and LuaJIT draws the same
--- random numbers in each. The shared scratch configuration was named after the
--- second, a draw and a counter, so two processes wrote the same file and read
--- each other's settings.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE_NAME = "tests.lua.settings.unused_keys_contract"

--- Runs body(path) with the scratch configuration another process would open:
--- the module loaded afresh.
--- @param body function
local function in_another_process(body)
	package.loaded[MODULE_NAME] = nil
	require(MODULE_NAME).sandbox.with_config(nil, body)
end

helpers.describe("scratch configuration of the settings tests", function()
	helpers.it("is another file in each test process (sandbox-path-collision)", function()
		local time, random, cached = os.time, math.random, package.loaded[MODULE_NAME]
		local mine, other
		os.time, math.random = function() return 0 end, function() return 100000 end
		local ok, err = pcall(in_another_process, function(path)
			mine = path
			in_another_process(function(second) other = second end)
		end)
		os.time, math.random, package.loaded[MODULE_NAME] = time, random, cached
		helpers.assert_true(ok, tostring(err))
		helpers.assert_true(other ~= nil and mine ~= other, "two processes write to " .. tostring(mine))
	end)
end)

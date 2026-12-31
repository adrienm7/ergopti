--- tests/unit/diagnostics/bench/test_spawned_script.lua

--- ==============================================================================
--- MODULE: The Spawned Script Harness Finds Its Checkout
--- DESCRIPTION:
--- The harness finds the mutation tool's line hook from its own path. A test that
--- reaches the shared tree through the driver folder loads it as
--- `linux/../_shared`, which is the same file and must work the same.
--- ==============================================================================

local helpers = require("tests.helpers")
local Spawned = require("tests.lua.platform.spawned_script")

helpers.describe("The spawned script harness", function()
	helpers.it("runs a script however the shared tree was reached (spawned-script-own-path)", function()
		local driver = helpers.driver_root()
		local relative = "/_shared/tests/lua/platform/spawned_script.lua"
		local parent = assert(driver:match("^(.*)/[^/]+$"))
		local tree = Spawned.tree({ ["hello.lua"] = "print('hello ' .. arg[1])" })
		local results = {}
		for _, path in ipairs({ parent .. relative, driver .. "/.." .. relative, driver .. "/tests/../.." .. relative }) do
			local ran, result = pcall(function()
				return assert(loadfile(path))().run({ script = tree.root .. "/hello.lua", args = { "you" } })
			end)
			results[#results + 1] = ran and (result.status .. " " .. result.out) or tostring(result)
		end
		tree.remove()
		helpers.assert_eq(results, { "0 hello you\n", "0 hello you\n", "0 hello you\n" })
	end)
end)

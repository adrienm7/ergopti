--- tests/unit/diagnostics/bench/test_spawned_script.lua

--- ==============================================================================
--- MODULE: Spawned Script Harness Unit Tests
--- DESCRIPTION:
--- The harness that runs a tool script finds the checkout whatever path it was
--- loaded by: the driver's engine puts « <driver>/../<shared> » first in
--- package.path, and a suite that loads it before the harness changes that path.
--- ==============================================================================

local helpers = require("tests.helpers")
local RepoPaths = require("core.text._generated.repo_paths")
local Spawned = require("tests.lua.platform.spawned_script")

local driver = helpers.driver_root()
local checkout = Spawned.checkout(driver, "ergoptia.linux")
local HARNESS = "/tests/lua/platform/spawned_script.lua"

local function says_hello(harness)
	local tree = harness.tree({ ["hello.lua"] = "io.write('hello ' .. arg[1])" })
	local result = harness.run({ script = tree.root .. "/hello.lua", args = { "you" } })
	tree.remove()
	return result
end

helpers.describe("the harness of the tool scripts", function()
	for name, shared in pairs({
		["by its own path"] = checkout .. "/" .. RepoPaths.ids["ergoptia.shared"],
		["through the folder of the driver"] = driver .. "/../" .. RepoPaths.ids["ergoptia.shared"]:match("[^/]+$"),
		["through two folders"] = driver .. "/tests/../../" .. RepoPaths.ids["ergoptia.shared"]:match("[^/]+$"),
	}) do
		helpers.it("runs a script when it was loaded " .. name, function()
			local result = says_hello(assert(loadfile(shared .. HARNESS))())
			helpers.assert_eq(result.status, 0, result.err)
			helpers.assert_eq(result.out, "hello you")
		end)
	end
end)

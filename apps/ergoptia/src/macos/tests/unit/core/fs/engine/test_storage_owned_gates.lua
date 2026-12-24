--- tests/unit/core/fs/engine/test_storage_owned_gates.lua

--- ==============================================================================
--- MODULE: Storage Owned-Alias Protocol Boundaries (macOS)
--- DESCRIPTION:
--- storage_owned copies native numbers, whose kinds differ under Lua 5.4, so
--- the Linux suite's boundary cases run here too, with an integer no JSON
--- double gives back.
--- ==============================================================================

local helpers = require("tests.helpers")
local RepoRoot = require("core.text.engine.repo_root")

local function linux_suite(name)
	dofile(helpers.driver_root() .. "/" .. RepoRoot.id_from_tree("ergoptia.linux", "tests/unit/core/fs/" .. name))
end

linux_suite("test_engine_storage_owned_values.lua")
linux_suite("test_engine_storage_owned_gates.lua")

local Owned = require("core.fs.engine.storage_owned")

helpers.describe("storage owned: Lua 5.4 integers (engine-storage-owned)", function()
	helpers.it("refuses an integer its JSON text does not give back", function()
		local ok, message = pcall(Owned.copy, math.maxinteger)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(message):find("numeric backup cannot round-trip", 1, true) ~= nil, tostring(message))
	end)
end)

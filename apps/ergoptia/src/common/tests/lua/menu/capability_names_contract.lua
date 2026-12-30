--- common/tests/lua/menu/capability_names_contract.lua

--- ==============================================================================
--- MODULE: Menu Capability Names Contract
--- DESCRIPTION:
--- The names of the menu capabilities are generated for both Lua drivers. A name
--- the menu does not declare raises where it is read or written, so a typing
--- mistake cannot silently disable a row.
--- ==============================================================================

local M = {}

--- Registers the capability name checks in a driver's existing owner.
--- @param helpers table The driver's describe/it/assertion functions.
function M.register(helpers)
	local Names = require("menu.engine._generated.capability_names")
	helpers.describe("menu capability names", function()
		helpers.it("answer the declared name", function()
			helpers.assert_eq(Names.REMAP_RUNTIME, "remap_runtime")
		end)
		helpers.it("raise on a name the menu does not declare", function()
			local read, detail = pcall(function() return Names.REMAP_RUNTIMES end)
			helpers.assert_eq(read, false)
			helpers.assert_contains(detail, "no capability REMAP_RUNTIMES")
			local written, refusal = pcall(function() Names.OTHER = "other" end)
			helpers.assert_eq(written, false)
			helpers.assert_contains(refusal, "read-only")
		end)
	end)
end

return M

--- tests/unit/core/lifecycle/bytecode/test_bytecode_short_shared_path.lua

--- ==============================================================================
--- MODULE: Bytecode Manifest With A Short Shared Path
--- DESCRIPTION:
--- A legal file just below _shared/ with a short name was refused, which failed
--- the compilation of the whole tree.
--- ==============================================================================

local helpers = require("tests.helpers")
local Package = helpers.fresh_module("core.lifecycle.engine.bytecode_package")
helpers.describe("bytecode manifest: short shared path", function()
	helpers.it("admits every Lua file below _shared/", function()
		local runtime = { version = "v", arch = "a", gc64 = "true" }
		for _, relative in ipairs({ "_shared/a.lua", "_shared/init.lua" }) do
			local text = Package.render("/r", runtime, { { relative = relative, offset = 0, length = 1, digest = "00" } })
			local plan, reason = Package.parse(text, "/r", runtime, 2)
			helpers.assert_not_nil(plan, relative .. ": " .. tostring(reason))
		end
	end)
end)

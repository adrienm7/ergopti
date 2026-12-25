--- tests/unit/diagnostics/engine/field_run/test_field_run_broken_declaration.lua

--- ==============================================================================
--- MODULE: Linux Field Run, Broken Declaration
--- DESCRIPTION:
--- The shared decoder answers nil instead of raising, so a truncated steps file
--- once loaded as nil and failed later under a misleading message.
--- ==============================================================================

local helpers = require("tests.helpers")
local FieldRun = require("diagnostics.engine.field_run.field_run")

helpers.describe("linux field run: a declaration that is not JSON", function()
	helpers.it("raises and names the file", function()
		local path = os.tmpname()
		local file = assert(io.open(path, "wb"))
		assert(file:write('{"truncated":'))
		assert(file:close())
		local ok, message = pcall(FieldRun.read_declaration, path)
		assert(os.remove(path))
		helpers.assert_eq(ok, false)
		helpers.assert_eq(message, "field run: the declaration is not JSON: " .. path)
	end)
end)

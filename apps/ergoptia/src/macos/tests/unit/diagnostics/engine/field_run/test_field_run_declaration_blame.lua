--- tests/unit/diagnostics/engine/field_run/test_field_run_declaration_blame.lua

--- ==============================================================================
--- MODULE: Field Run Declaration Blame (macOS)
--- DESCRIPTION:
--- A refused name list blames the line that validated the declaration.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_run_transcript")

helpers.describe("field run: who a bad declaration list blames", function()
	helpers.it("names the validating line with the whole message", function()
		local _, _, FieldRun = Fixture.started()
		local declaration = Fixture.declaration()
		declaration.verdicts = {}
		local function validate() FieldRun.validate(declaration) end
		local text = tostring(helpers.assert_throws(validate))
		local line = debug.getinfo(validate, "S").linedefined
		helpers.assert_contains(text, ":" .. line .. ": field run: verdicts must be a nonempty list")
	end)
end)

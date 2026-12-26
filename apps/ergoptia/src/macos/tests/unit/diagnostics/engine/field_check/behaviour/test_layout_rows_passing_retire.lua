--- tests/unit/diagnostics/engine/field_check/behaviour/test_layout_rows_passing_retire.lua

--- ==============================================================================
--- MODULE: Field Check, Layout Rows Passing Retirement
--- DESCRIPTION:
--- A retirement that removed every build carries no value: `retired and nil or x`
--- always yields x, so a passing step once read « left_0 ».
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_layout_rows_fixture")

helpers.describe("field layout rows: a passing retirement", function()
	helpers.it("carries no leftover count", function()
		helpers.assert_eq(Fixture.run({}).rows_retire, { id = "rows_retire", state = "pass" })
	end)
end)

--- tests/unit/settings/scope/test_script_scope_retry_mutation.lua

--- ==============================================================================
--- MODULE: Script Scope Owed Edit
--- DESCRIPTION:
--- A row edit whose rollback was refused is settled by the next edit of the
--- same row, over the real files and native owners.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.scope.script_scope_fixture")

helpers.describe("script scope owed edit", function()
	helpers.it("settles the owed rollback before admitting the next edit", function()
		Fixture.run({ config = "[script]\nconfirm_quit = false\n" }, function(fixture)
			local apply = fixture.refuse("script.confirm_quit", "scope_apply")
			local restore = fixture.refuse("script.confirm_quit", "scope_restore")
			helpers.assert_eq(fixture.scope.edit_setting("script.confirm_quit", true), false)
			apply()
			restore()
			helpers.assert_eq(fixture.scope.edit_setting("script.confirm_quit", true), true)
			Fixture.assert_row(fixture, "script.confirm_quit", true, true)
		end)
	end)
end)

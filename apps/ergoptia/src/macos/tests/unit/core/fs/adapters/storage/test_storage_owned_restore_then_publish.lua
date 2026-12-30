--- tests/unit/core/fs/adapters/storage/test_storage_owned_restore_then_publish.lua

--- ==============================================================================
--- MODULE: Owned Settings Restored Before Their Publication
--- DESCRIPTION:
--- Undoing a capture that published nothing has nothing to undo. The same receipt
--- may still publish afterwards, and that publication can be undone: an answer of
--- true must mean that the settings are back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.fs.owned_settings_fixture")

helpers.describe("Owned settings restored before their publication", function()
	helpers.it("puts the settings back when the restore that follows the publication says so", function()
		Fixture.with_storage({ a = "old" }, function(storage, state, values)
			local owner, receipt = Fixture.captured(storage, { "a" })
			helpers.assert_eq(storage.restore_owned(owner, receipt), true, "nothing was published")
			helpers.assert_eq(storage.publish_owned(owner, receipt, { a = Fixture.present("new") }, "/b", state.files), true)
			helpers.assert_eq(values["ergopti.a"], "new")
			helpers.assert_eq(storage.restore_owned(owner, receipt), true)
			helpers.assert_eq(values["ergopti.a"], "old")
		end)
	end)
end)

return true

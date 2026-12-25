--- tests/unit/core/fs/adapters/storage/test_storage_owned_debt.lua

--- ==============================================================================
--- MODULE: Owned Settings Debt
--- DESCRIPTION:
--- A setting written while another one changed under the owner is neither done
--- nor undone. The receipt must then stay pending: an owner told that nothing is
--- owed would release the settings and leave its half-made change in place.
--- ==============================================================================

local helpers = require("tests.helpers")
local Settings = require("tests.support.core.fs.owned_settings_fixture")

local with_storage, present, captured, published = Settings.with_storage, Settings.present, Settings.captured, Settings.published

helpers.describe("owned settings debt", function()
	helpers.it("is owed when another setting changed during the write", function()
		with_storage({ a = 1, z = 9 }, function(storage, state, values)
			local owner, receipt = captured(storage, { "a", "z" })
			state.on.set = function() values["ergopti.z"] = "foreign" end
			helpers.assert_eq(storage.publish_owned(owner, receipt, { a = present(2) }, "/b", state.files), false)
			helpers.assert_eq({ storage.pending_owned(owner, receipt), storage.release_owned(owner) }, { true, false })
			state.on.set, values["ergopti.z"] = nil, 9
			helpers.assert_eq(storage.restore_owned(owner, receipt), true)
			helpers.assert_eq({ values["ergopti.a"], storage.pending_owned(owner, receipt), storage.release_owned(owner) },
				{ 1, false, true })
		end)
	end)

	helpers.it("is owed when the undo of a finished change is refused", function()
		with_storage({ a = 1 }, function(storage, state, values)
			local owner, receipt = published(storage, state, { "a" }, { a = present(2) })
			helpers.assert_eq(storage.pending_owned(owner, receipt), false)
			values["ergopti.a"] = "foreign"
			helpers.assert_eq(storage.restore_owned(owner, receipt), false)
			helpers.assert_eq({ storage.pending_owned(owner, receipt), storage.release_owned(owner), values["ergopti.a"] },
				{ true, false, "foreign" })
			values["ergopti.a"] = 2
			helpers.assert_eq(storage.restore_owned(owner, receipt), true)
			helpers.assert_eq({ values["ergopti.a"], storage.release_owned(owner) }, { 1, true })
		end)
	end)
end)

return true

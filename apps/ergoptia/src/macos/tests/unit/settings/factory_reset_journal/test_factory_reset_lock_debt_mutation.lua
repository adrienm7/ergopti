--- tests/unit/settings/factory_reset_journal/test_factory_reset_lock_debt_mutation.lua

--- ==============================================================================
--- MODULE: Factory-Reset Journal, Settled Lock Debt
--- DESCRIPTION:
--- A released group is forgotten even when the next acquisition yields none.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.settings.factory_reset_journal.fixture")

helpers.describe("factory-reset settled lock debt", function()
	helpers.it("never releases a settled group again after a failed acquisition", function()
		Fixture.with_journal(function(f)
			f.files.faults.release_write_locks = function() return false, "unlock refused" end
			local settled, owner = Fixture.boot(f, "commit", nil, Fixture.CAPTURED)
			helpers.assert_eq(settled, false)
			f.files.faults.release_write_locks = nil
			f.files.faults.acquire_write_locks = function() error("lock raised") end
			f.files.log = {}
			helpers.assert_eq(owner:reconcile(), false)
			helpers.assert_eq(f.files.log, { Fixture.UNLOCK }, "the owed group is released first")
			f.files.faults.acquire_write_locks = nil
			f.files.log = {}
			helpers.assert_eq(owner:reconcile(), true)
			helpers.assert_eq(f.files.log, { Fixture.LOCK, Fixture.UNLOCK, "write" })
		end)
	end)
end)

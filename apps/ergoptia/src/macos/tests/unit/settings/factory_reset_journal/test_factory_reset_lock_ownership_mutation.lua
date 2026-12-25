--- tests/unit/settings/factory_reset_journal/test_factory_reset_lock_ownership_mutation.lua

--- ==============================================================================
--- MODULE: Factory-Reset Journal, Lock Ownership
--- DESCRIPTION:
--- Pins what reconciliation does with the write locks it takes, keeps and owes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.settings.factory_reset_journal.fixture")
local CAPTURED = Fixture.CAPTURED
local with_journal = Fixture.with_journal
local PERSISTED = Fixture.PERSISTED
local document = Fixture.document
local boot = Fixture.boot
local LOCK = Fixture.LOCK
local UNLOCK = Fixture.UNLOCK
local REMOVE_BACKUP = Fixture.REMOVE_BACKUP

local function register_acquisition_cases()
	helpers.it("touches nothing without its locks and logs why", function()
		with_journal(function(f)
			for _, case in ipairs({
				{ function() return nil, false, "lock contended" end, "': lock contended.", true },
				{ function() return { name = "group" }, 1, "loose commit" end, "': loose commit." },
				{ function() return "group", true, "no capability" end, "': no capability.", true },
				{ function() error("lock raised") end, "lock raised", true },
			}) do
				f.files.faults.acquire_write_locks = case[1]
				local settled, owner = boot(f, "commit", nil, CAPTURED)
				helpers.assert_eq(settled, false)
				f.logged(case[2])
				helpers.assert_eq(f.files.log, {})
				if case[3] then
					f.files.faults.acquire_write_locks = nil
					helpers.assert_eq(owner:reconcile(), true, "nothing was locked, so nothing is owed")
					helpers.assert_eq(f.files.log, { LOCK, REMOVE_BACKUP, UNLOCK, "write" })
					f.lines[1] = nil
				end
			end
		end)
	end)

	helpers.it("settles a partially acquired group before it locks again", function()
		with_journal(function(f)
			f.files.faults.acquire_write_locks = function() return { name = "partial" }, false, "half locked" end
			local settled, owner = boot(f, "commit", nil, CAPTURED)
			helpers.assert_eq(settled, false)
			f.logged("': half locked.")
			f.files.faults.acquire_write_locks = nil
			for _, case in ipairs({
				{ function() return false, "still held" end, "': still held." },
				{ function() return 1, "loose release" end, "': loose release." },
				{ function() error("release raised") end, "release raised" },
			}) do
				f.files.faults.release_write_locks = case[1]
				helpers.assert_eq(owner:reconcile(), false)
				f.logged(case[2])
				helpers.assert_eq(f.files.log, {}, "no new lock while the old group is owed")
			end
			f.files.faults.release_write_locks = nil
			helpers.assert_eq(owner:reconcile(), true)
			helpers.assert_eq(f.files.log, { "unlock partial", LOCK, REMOVE_BACKUP, UNLOCK, "write" })
		end)
	end)
end

local function register_release_cases()
	helpers.it("owes the release of a reconciled entry before it settles the journal", function()
		with_journal(function(f)
			for _, case in ipairs({
				{ function() return false, "unlock refused" end, "': unlock refused." },
				{ function() return 1, "loose unlock" end, "': loose unlock." },
				{ function() error("unlock raised") end, "unlock raised" },
			}) do
				f.files.faults.release_write_locks = case[1]
				local settled, owner = boot(f, "commit", nil, CAPTURED)
				helpers.assert_eq(settled, false)
				f.logged(case[2])
				helpers.assert_eq(f.files.log, { LOCK, REMOVE_BACKUP })
				helpers.assert_eq(f.files.document(), document("commit", { PERSISTED }))
				f.files.faults.release_write_locks = nil
				f.files.log = {}
				helpers.assert_eq(owner:reconcile(), true, "the next boot step retries the release")
				helpers.assert_eq(f.files.log, { UNLOCK, LOCK, UNLOCK, "write" })
				f.lines[1] = nil
			end
		end)
	end)

	helpers.it("reports the operation rather than the release when both fail", function()
		with_journal(function(f)
			f.files.faults.release_write_locks = function() return false, "unlock refused" end
			helpers.assert_eq(boot(f, "prepared", nil, nil), false)
			f.logged("': prepared reset paths conflict.")
		end)
	end)

	helpers.it("holds no debt after a clean release", function()
		with_journal(function(f)
			local settled, owner = boot(f, "prepared", nil, nil)
			helpers.assert_eq(settled, false)
			f.files.log, f.lines[1] = {}, nil
			helpers.assert_eq(owner:reconcile(), false)
			helpers.assert_eq(f.files.log, { LOCK, UNLOCK }, "a released group is never released again")
		end)
	end)
end

helpers.describe("factory-reset reconciliation lock ownership", function()
	register_acquisition_cases()
	register_release_cases()
end)

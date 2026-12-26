--- tests/unit/settings/factory_reset_journal/test_factory_reset_foreign_journal.lua

--- ==============================================================================
--- MODULE: Factory-Reset Journal, Another Writer
--- DESCRIPTION:
--- After a refused write the owner goes on with the journal it had or the one it
--- was writing, never with a third one: that file is kept as it is, and a
--- restart still resumes a reset interrupted half way.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.settings.factory_reset_journal.fixture")
local with_journal = Fixture.with_journal
local entry = Fixture.entry
local document = Fixture.document
local PERSISTED = Fixture.PERSISTED

local FOREIGN = { path = Fixture.OTHER, backup = Fixture.OTHER_BACKUP, existed = true, identity = { dev = "1", ino = "12" } }

--- Makes the next write be refused after `left` replaced the journal.
local function refuse_next_write(f, left)
	f.files.faults.write_if_unchanged = function()
		f.files.faults.write_if_unchanged = nil
		if left then f.files.store(left) end
		return false, "refused"
	end
end

helpers.describe("factory-reset journal: a foreign journal after a refused write", function()
	for _, case in ipairs({
		{ "another phase", document("prepared", { FOREIGN }) },
		{ "the phase it was writing, with other entries", document("commit", { FOREIGN }) },
		{ "a cleared one", document("cleared") },
	}) do
		helpers.it("keeps a journal of " .. case[1], function()
			with_journal(function(f)
				local owner = f.owner()
				helpers.assert_eq(owner:prepare({ entry() }), true)
				refuse_next_write(f, case[2])
				helpers.assert_eq(owner:mark_commit(), false)
				local kept = f.files.journal
				f.files.log = {}
				helpers.assert_eq(owner:mark_commit(), false)
				helpers.assert_eq(owner:mark_prepared(), false)
				if case[2].phase ~= "cleared" then helpers.assert_eq(owner:clear(), false) end
				helpers.assert_eq(owner:reconcile(), false)
				helpers.assert_eq(f.files.journal, kept, "the other writer's journal is untouched")
				helpers.assert_eq(f.files.log, {}, "no write and no file move")
				helpers.assert_contains(table.concat(f.lines, "\n"), "another writer")
			end)
		end)
	end

	helpers.it("goes on with its own journal when nothing replaced it", function()
		with_journal(function(f)
			local owner = f.owner()
			helpers.assert_eq(owner:prepare({ entry() }), true)
			refuse_next_write(f)
			helpers.assert_eq(owner:mark_commit(), false)
			helpers.assert_eq(owner:mark_commit(), true)
		end)
	end)

	helpers.it("goes on with the journal it was writing when that one landed", function()
		with_journal(function(f)
			local owner = f.owner()
			helpers.assert_eq(owner:prepare({ entry() }), true)
			refuse_next_write(f, document("commit", { PERSISTED }))
			helpers.assert_eq(owner:mark_commit(), false)
			helpers.assert_eq(owner:mark_prepared(), true)
		end)
	end)

	helpers.it("lets a restart resume the reset the refused writer left half way", function()
		with_journal(function(f)
			local owner = f.owner()
			helpers.assert_eq(owner:prepare({ entry() }), true)
			f.files.nodes = { [Fixture.BACKUP] = Fixture.copy(Fixture.CAPTURED) }
			refuse_next_write(f)
			helpers.assert_eq(owner:mark_commit(), false)
			helpers.assert_eq(f.owner():reconcile(), true)
			helpers.assert_eq(f.files.nodes[Fixture.SOURCE], Fixture.CAPTURED, "the user's file is back")
			helpers.assert_eq(f.files.document().phase, "cleared")
		end)
	end)
end)

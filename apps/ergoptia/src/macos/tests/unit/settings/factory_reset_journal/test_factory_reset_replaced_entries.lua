--- tests/unit/settings/factory_reset_journal/test_factory_reset_replaced_entries.lua

--- ==============================================================================
--- MODULE: Factory-Reset Journal, Telling Its Own Journal Apart
--- DESCRIPTION:
--- After a refused write the owner accepts only the journal it was writing. A
--- journal of the same phase that differs by a single recorded fact belongs to
--- another writer: it stays on disk, no file moves, and the refusal is logged.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.settings.factory_reset_journal.fixture")
local with_journal = Fixture.with_journal
local entry = Fixture.entry
local without = Fixture.without
local document = Fixture.document
local PERSISTED = Fixture.PERSISTED

--- The persisted entry with some fields replaced.
local function persisted(overrides)
	local result = Fixture.copy(PERSISTED)
	for key, value in pairs(overrides) do result[key] = value end
	return result
end

local ABSENT_ENTRY = { path = Fixture.OTHER, backup = Fixture.OTHER_BACKUP, existed = false }

--- Makes the next write be refused after `left` replaced the journal.
local function refuse_next_write(f, left)
	f.files.faults.write_if_unchanged = function()
		f.files.faults.write_if_unchanged = nil
		if left then f.files.store(left) end
		return false, "refused"
	end
end

--- Makes exactly the next journal read fail.
local function fail_next_read(f, detail)
	f.files.faults.read_with_status = function()
		f.files.faults.read_with_status = nil
		return nil, "error", detail
	end
end

local function lines(f) return table.concat(f.lines, "\n") end

helpers.describe("factory-reset journal: one fact apart is another writer's", function()
	for _, case in ipairs({
		{ "with no entry left", {} },
		{ "with one entry more", { PERSISTED, ABSENT_ENTRY } },
		{ "with another recovery path",
			{ persisted({ backup = Fixture.SOURCE .. ".ergopti-reset-backup-999-9" }) } },
		{ "saying the file did not exist", { { path = Fixture.SOURCE, backup = Fixture.BACKUP, existed = false } } },
		{ "naming another device", { persisted({ identity = { dev = "2", ino = "11" } }) } },
		{ "naming another inode", { persisted({ identity = { dev = "1", ino = "12" } }) } },
	}) do
		helpers.it("keeps a journal " .. case[1], function()
			with_journal(function(f)
				local owner = f.owner()
				helpers.assert_eq(owner:prepare({ entry() }), true)
				refuse_next_write(f, document("commit", case[2]))
				helpers.assert_eq(owner:mark_commit(), false)
				local kept = f.files.journal
				f.files.log, f.lines[1], f.lines[2] = {}, nil, nil
				helpers.assert_eq(owner:mark_prepared(), false)
				helpers.assert_eq(f.files.journal, kept, "the other writer's journal is untouched")
				helpers.assert_eq(f.files.log, {}, "no write and no file move")
				helpers.assert_contains(lines(f),
					"Factory-reset journal was replaced by another writer; it is kept.")
				helpers.assert_contains(lines(f),
					"Factory-reset rollback marker refused: journal replaced by another writer.")
			end)
		end)
	end

	helpers.it("recognizes its own journal when a file was absent before the reset", function()
		with_journal(function(f)
			local owner = f.owner()
			local absent = without("identity", { existed = false })
			helpers.assert_eq(owner:prepare({ absent }), true)
			refuse_next_write(f, document("commit", { absent }))
			helpers.assert_eq(owner:mark_commit(), false)
			helpers.assert_eq(owner:mark_prepared(), true)
		end)
	end)

	helpers.it("names the foreign journal when a new reset is refused", function()
		with_journal(function(f)
			local owner = f.owner()
			helpers.assert_eq(owner:prepare({ entry() }), true)
			refuse_next_write(f, document("cleared"))
			helpers.assert_eq(owner:mark_commit(), false)
			f.lines[1], f.lines[2] = nil, nil
			helpers.assert_eq(owner:prepare({ entry() }), false)
			helpers.assert_contains(lines(f),
				"Factory-reset journal is unreadable: journal replaced by another writer.")
		end)
	end)

	helpers.it("remembers its refused creation and leaves the journal that took its place", function()
		with_journal(function(f)
			local owner = f.owner()
			local foreign = document("prepared", { persisted({ identity = { dev = "2", ino = "11" } }) })
			f.files.faults.create_if_absent = function()
				f.files.store(foreign)
				return false, "exists"
			end
			helpers.assert_eq(owner:prepare({ entry() }), false)
			local kept = f.files.journal
			f.files.log = {}
			helpers.assert_eq(owner:mark_commit(), false)
			helpers.assert_eq(f.files.journal, kept)
			helpers.assert_eq(f.files.log, {})
			helpers.assert_contains(lines(f), "replaced by another writer")
		end)
	end)
end)

helpers.describe("factory-reset journal: reading again after a refused write", function()
	helpers.it("answers a refusal when the journal cannot be read back", function()
		with_journal(function(f)
			local owner = f.owner()
			helpers.assert_eq(owner:prepare({ entry() }), true)
			f.files.faults.write_if_unchanged = function()
				f.files.faults.write_if_unchanged = nil
				fail_next_read(f, "disk gone")
				return false, "refused"
			end
			helpers.assert_eq(owner:mark_commit(), false)
			helpers.assert_contains(lines(f), "Factory-reset commit marker refused: refused.")
		end)
	end)

	helpers.it("writes nothing while the journal stays unreadable, and says why", function()
		with_journal(function(f)
			local owner = f.owner()
			helpers.assert_eq(owner:prepare({ entry() }), true)
			refuse_next_write(f)
			helpers.assert_eq(owner:mark_commit(), false)
			fail_next_read(f, "disk on fire")
			f.files.log, f.lines[1] = {}, nil
			helpers.assert_eq(owner:mark_commit(), false)
			helpers.assert_eq(f.files.log, {}, "no write over an unread journal")
			helpers.assert_contains(lines(f), "Factory-reset commit marker refused: disk on fire.")
		end)
	end)

	helpers.it("learns at the next step that its refused write had landed", function()
		with_journal(function(f)
			local owner = f.owner()
			helpers.assert_eq(owner:prepare({ entry() }), true)
			f.files.faults.write_if_unchanged = function()
				f.files.faults.write_if_unchanged = nil
				f.files.store(document("commit", { PERSISTED }))
				fail_next_read(f, "busy")
				return false, "refused"
			end
			helpers.assert_eq(owner:mark_commit(), false)
			helpers.assert_eq(owner:mark_prepared(), true)
			helpers.assert_eq(f.files.document().phase, "prepared")
		end)
	end)
end)

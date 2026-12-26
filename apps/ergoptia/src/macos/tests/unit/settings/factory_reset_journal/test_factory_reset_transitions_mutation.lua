--- tests/unit/settings/factory_reset_journal/test_factory_reset_transitions_mutation.lua

--- ==============================================================================
--- MODULE: Factory-Reset Journal, Reading And Transitions
--- DESCRIPTION:
--- Pins the phase read from disk and every marker the owner writes or refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.settings.factory_reset_journal.fixture")
local with_journal = Fixture.with_journal
local entry = Fixture.entry
local PERSISTED = Fixture.PERSISTED
local document = Fixture.document

helpers.describe("factory-reset journal reading", function()
	helpers.it("reports the phase of a readable journal only", function()
		with_journal(function(f)
			helpers.assert_nil(f.owner():phase())
			for _, phase in ipairs({ "prepared", "commit", "cleared" }) do
				f.files.store(document(phase))
				helpers.assert_eq(f.owner():phase(), phase)
			end
			f.files.store(document("unknown"))
			helpers.assert_nil(f.owner():phase())
		end)
	end)

	helpers.it("refuses to boot on each unusable journal, with the reason", function()
		with_journal(function(f)
			local function refused(reason)
				helpers.assert_eq(f.owner():reconcile(), false, reason)
				f.logged("error factory_reset_journal Factory-reset boot journal is unreadable: ", reason)
				helpers.assert_eq(f.files.log, {}, "an unreadable decision moves no file")
			end
			f.files.journal = "damaged"
			refused(": undecodable bytes.")
			for _, record in ipairs({
				{ version = 2, phase = "prepared", entries = {} }, { version = 1, phase = "unknown", entries = {} },
				{ version = 1, entries = {} },
			}) do
				f.files.store(record)
				refused(": invalid journal envelope.")
			end
			f.files.store({ version = 1, phase = "prepared" })
			refused(": entries must be an array.")
			f.files.store(document("cleared", { PERSISTED }))
			refused(": cleared journal contains recovery entries.")
			for _, case in ipairs({
				{ function() error("read raised") end, "read raised" },
				{ function() return nil, "error", "volume gone" end, ": volume gone." },
				{ function() return nil, "locked" end, ": locked." },
				{ function() return "bytes", "absent" end, ": absent." },
				{ function() return "bytes", "error", "half read" end, ": half read." },
				{ function() return nil, "ok" end, ": ok." },
				{ function() return nil, nil end, ": journal read was unclassified." },
			}) do
				f.files.faults.read_with_status = case[1]
				refused(case[2])
			end
		end)
	end)

	helpers.it("needs no work for an absent or cleared journal", function()
		with_journal(function(f)
			helpers.assert_eq(f.owner():reconcile(), true)
			f.files.store(document("cleared"))
			helpers.assert_eq(f.owner():reconcile(), true)
			helpers.assert_eq(f.files.log, {})
			helpers.assert_eq(f.lines, {})
		end)
	end)
end)

local function register_marker_cases()
	helpers.it("commits, rolls back and clears with the entries it prepared", function()
		with_journal(function(f)
			local owner = f.owner()
			helpers.assert_eq(owner:prepare({ entry() }), true)
			helpers.assert_eq(owner:mark_commit(), true)
			helpers.assert_eq(f.files.document(), document("commit", { PERSISTED }))
			helpers.assert_eq(owner:mark_prepared(), true)
			helpers.assert_eq(f.files.document(), document("prepared", { PERSISTED }))
			helpers.assert_eq(owner:clear(), true)
			helpers.assert_eq(f.files.document(), document("cleared"))
			helpers.assert_eq(owner:clear(), true, "a cleared journal is already settled")
			helpers.assert_eq(f.files.log, { "create", "write", "write", "write" })
			helpers.assert_eq(f.lines, {})
		end)
	end)

	helpers.it("clears only a prepared journal and treats absence as settled", function()
		with_journal(function(f)
			helpers.assert_eq(f.owner():clear(), true)
			f.files.store(document("commit", { PERSISTED }))
			helpers.assert_eq(f.owner():clear(), false)
			f.files.journal = "damaged"
			helpers.assert_eq(f.owner():clear(), false)
			helpers.assert_eq(f.files.log, {})
			f.files.store(document("prepared", { PERSISTED }))
			f.files.faults.write_if_unchanged = function() return false, "bytes changed" end
			helpers.assert_eq(f.owner():clear(), false)
			f.logged("Factory-reset journal clear refused: bytes changed.")
		end)
	end)

	helpers.it("marks nothing on an owner that prepared no journal (factory-reset-foreign-mark)", function()
		with_journal(function(f)
			for _, phase in ipairs({ "prepared", "commit" }) do
				f.files.store(document(phase))
				helpers.assert_eq(f.owner():mark_commit(), false)
				helpers.assert_eq(f.owner():mark_prepared(), false)
				helpers.assert_eq(f.files.document(), document(phase), "the recovery entries stay")
			end
		end)
	end)

	helpers.it("refuses a marker out of order and names both phases", function()
		with_journal(function(f)
			local owner = f.owner()
			helpers.assert_eq(owner:mark_commit(), false)
			f.logged("Factory-reset commit marker refused: this owner prepared no journal.")
			helpers.assert_eq(owner:mark_prepared(), false)
			f.logged("Factory-reset rollback marker refused: this owner prepared no journal.")
			helpers.assert_eq(owner:prepare({ entry() }), true)
			helpers.assert_eq(owner:mark_prepared(), false)
			f.logged("Factory-reset rollback marker refused: journal phase is prepared, expected commit.")
			helpers.assert_eq(owner:mark_commit(), true)
			helpers.assert_eq(owner:mark_commit(), false)
			f.logged("Factory-reset commit marker refused: journal phase is commit, expected prepared.")
			f.codec.encode = function() return nil, "codec refused" end
			helpers.assert_eq(owner:mark_prepared(), false)
			f.logged("Factory-reset rollback marker refused: codec refused.")
		end)
	end)
end

local function register_write_failure_cases()
	helpers.it("keeps the inverse available after a write that landed but was not acknowledged", function()
		for _, late in ipairs({
			{ function() error("flush raised") end, "flush raised" },
			{ function() return false, "flush unconfirmed" end, "refused: flush unconfirmed." },
			{ function() return "written", "loose receipt" end, "refused: loose receipt." },
		}) do
			with_journal(function(f)
				local owner = f.owner()
				helpers.assert_eq(owner:prepare({ entry() }), true)
				f.files.faults.write_if_unchanged = function(_, content)
					f.files.journal = content
					return late[1]()
				end
				helpers.assert_eq(owner:mark_commit(), false)
				f.logged("Factory-reset commit marker ", late[2])
				f.files.faults.write_if_unchanged = nil
				helpers.assert_eq(owner:mark_prepared(), true)
				helpers.assert_eq(f.files.document(), document("prepared", { PERSISTED }))
			end)
		end
	end)

	helpers.it("reports the write failure even when the journal can no longer be read", function()
		for _, answer in ipairs({
			function() return nil, "absent" end, function() return nil, "error", "volume gone" end,
		}) do
			with_journal(function(f)
				local owner = f.owner()
				helpers.assert_eq(owner:prepare({ entry() }), true)
				f.files.faults.write_if_unchanged = function() return false, "write refused" end
				f.files.faults.read_with_status = answer
				helpers.assert_eq(owner:mark_commit(), false)
				f.logged("Factory-reset commit marker refused: write refused.")
				f.files.faults = {}
				helpers.assert_eq(owner:mark_commit(), true, "the prepared entries are still owned")
				helpers.assert_eq(f.files.document(), document("commit", { PERSISTED }))
			end)
		end
	end)
end

helpers.describe("factory-reset journal transitions", function()
	register_marker_cases()
	register_write_failure_cases()
end)

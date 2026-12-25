--- tests/unit/settings/factory_reset_journal/test_factory_reset_preparation_mutation.lua

--- ==============================================================================
--- MODULE: Factory-Reset Journal, Construction And Preparation
--- DESCRIPTION:
--- Pins how the journal owner is built and what a preparation persists or refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.settings.factory_reset_journal.fixture")
local TARGET = Fixture.TARGET
local JOURNAL = Fixture.JOURNAL
local SOURCE = Fixture.SOURCE
local BACKUP = Fixture.BACKUP
local OTHER = Fixture.OTHER
local OTHER_BACKUP = Fixture.OTHER_BACKUP
local copy = Fixture.copy
local make_codec = Fixture.make_codec
local make_files = Fixture.make_files
local with_journal = Fixture.with_journal
local entry = Fixture.entry
local without = Fixture.without
local PERSISTED = Fixture.PERSISTED
local document = Fixture.document

helpers.describe("factory-reset journal construction", function()
	helpers.it("derives the journal beside the configuration and refuses an unusable path", function()
		with_journal(function(f)
			helpers.assert_eq(f.Journal.path_for(SOURCE), JOURNAL)
			helpers.assert_nil(f.Journal.path_for(""))
			helpers.assert_nil(f.Journal.path_for(7))
			for _, path in ipairs({ "", 7, false }) do
				local owner, detail = f.Journal.create(path, { file_system = f.files, json_codec = f.codec })
				helpers.assert_nil(owner)
				helpers.assert_eq(detail, "journal path must be a non-empty string")
			end
		end)
	end)

	helpers.it("names each missing port", function()
		with_journal(function(f)
			for _, method in ipairs({
				"read_with_status", "create_if_absent", "write_if_unchanged", "classify_no_follow",
				"acquire_write_locks", "release_write_locks", "hard_link_create_only", "remove_exact",
			}) do
				local native = f.files[method]
				f.files[method] = nil
				local owner, detail = f.Journal.create(JOURNAL, { file_system = f.files, json_codec = f.codec })
				helpers.assert_nil(owner, method)
				helpers.assert_eq(detail, "missing file-system method: " .. method)
				f.files[method] = native
			end
			for _, codec in ipairs({ { encode = f.codec.encode }, { decode = f.codec.decode } }) do
				local owner, detail = f.Journal.create(JOURNAL, { file_system = f.files, json_codec = codec })
				helpers.assert_nil(owner)
				helpers.assert_eq(detail, "JSON codec is incomplete")
			end
			helpers.assert_eq(f.owner().journal_path, JOURNAL)
		end)
	end)

	helpers.it("falls back to the production adapters for each port not given", function()
		helpers.with_fresh_modules({
			TARGET, "core.logger.engine.logger", "core.fs.adapters.file_system", "core.fs.adapters.json_codec",
		}, function()
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			local codec = make_codec()
			local files = make_files(codec)
			package.loaded["core.fs.adapters.file_system"], package.loaded["core.fs.adapters.json_codec"] = files, codec
			local Journal = require(TARGET)
			files.store(document("prepared"))
			for _, overrides in ipairs({ false, "not a table", {} }) do
				helpers.assert_eq(assert(Journal.create(JOURNAL, overrides)):phase(), "prepared")
			end
			local owned = make_codec()
			local owned_files = make_files(owned)
			owned_files.store(document("commit"))
			helpers.assert_eq(assert(Journal.create(JOURNAL, { file_system = owned_files, json_codec = owned })):phase(), "commit",
				"a given port wins over the production one")
		end)
	end)
end)

local function register_persistence_cases()
	helpers.it("persists the sorted entries with textual inode identities", function()
		with_journal(function(f)
			local entries = {
				entry(),
				{ path = OTHER, backup = OTHER_BACKUP, existed = false },
			}
			helpers.assert_eq(f.owner():prepare(entries), true)
			helpers.assert_eq(f.files.document(), document("prepared", {
				{ path = OTHER, backup = OTHER_BACKUP, existed = false }, PERSISTED,
			}))
			helpers.assert_eq(f.files.log, { "create" })
			helpers.assert_eq(f.lines, {})
		end)
	end)

	helpers.it("sorts a whole cohort by path whatever its order", function()
		with_journal(function(f)
			local entries, expected = {}, {}
			for _, name in ipairs({ "b", "a", "d", "c", "e" }) do
				entries[#entries + 1] = { path = "/" .. name, backup = "/" .. name .. ".ergopti-reset-backup-1-1", existed = false }
			end
			for index, position in ipairs({ 2, 1, 4, 3, 5 }) do expected[index] = copy(entries[position]) end
			helpers.assert_eq(f.owner():prepare(entries), true)
			helpers.assert_eq(f.files.document(), document("prepared", expected))
		end)
	end)
end

local function register_malformed_entry_cases()
	helpers.it("refuses each malformed entry with its position", function()
		local second = " is malformed"
		local cases = {
			{ "entries must be an array", "text" },
			{ "entries must be a dense array", { [2] = entry() } },
			{ "entries must be a dense array", { entry(), extra = entry() } },
			{ "entries must be a dense array", { [0] = entry() } },
			{ "entries must be a dense array", { entry(), [1.5] = entry() } },
			-- A foreign key may hide a hole: the count of keys then equals the length.
			{ "entries must be a dense array", { entry(), entry({ path = OTHER, backup = OTHER_BACKUP }), nil, entry(), extra = 1 } },
			{ "entries must be a dense array", { entry(), entry({ path = OTHER, backup = OTHER_BACKUP }), nil, entry(), [0] = 1 } },
			{ "entries must be a dense array", { entry(), entry({ path = OTHER, backup = OTHER_BACKUP }), nil, entry(), [1.5] = 1 } },
			{ "entry 1" .. second, { "text" } },
			{ "entry 1" .. second, { without("path") } },
			{ "entry 1" .. second, { entry({ path = "", backup = ".ergopti-reset-backup-100-1" }) } },
			{ "entry 1" .. second, { without("backup") } },
			{ "entry 1" .. second, { entry({ backup = "" }) } },
			{ "entry 1" .. second, { entry({ existed = "yes" }) } },
			{ "entry 1 has no inode identity", { without("identity") } },
			{ "entry 1 has no inode identity", { entry({ identity = { ino = 11 } }) } },
			{ "entry 1 has no inode identity", { entry({ identity = { dev = 1 } }) } },
			{ "entry 1 has no inode identity", { entry({ identity = { dev = "1x", ino = 11 } }) } },
			{ "entry 1 has no inode identity", { entry({ identity = { dev = 1, ino = "x11" } }) } },
			{ "entry 1 has no inode identity", { entry({ identity = { dev = -1, ino = 11 } }) } },
			{ "entry 1 has an unexpected inode identity", { entry({ existed = false }) } },
			{ "entry 1 has an invalid recovery path", { entry({ backup = SOURCE .. ".bak" }) } },
			{ "entry 1 has an invalid recovery path", { entry({ backup = "/etc/config.toml.ergopti-reset-backup-100-1" }) } },
			{ "entry 1 has an invalid recovery path", { entry({ backup = BACKUP .. "x" }) } },
			{ "entry 1 has an invalid recovery path", { entry({ backup = SOURCE .. ".ergopti-reset-backup--1" }) } },
			{ "entry 1 has an invalid recovery path", { entry({ backup = SOURCE .. ".ergopti-reset-backup-x100-1" }) } },
			{ "entry 2 duplicates a journal pathname", { entry(), entry({ backup = SOURCE .. ".ergopti-reset-backup-100-9" }) } },
			{ "entry 2 duplicates a journal pathname", {
				entry(), entry({ path = BACKUP, backup = BACKUP .. ".ergopti-reset-backup-100-9" }),
			} },
		}
		with_journal(function(f)
			for _, case in ipairs(cases) do
				helpers.assert_eq(f.owner():prepare(case[2]), false, case[1])
				f.logged("error factory_reset_journal Factory-reset journal preparation refused: " .. case[1] .. ".")
			end
			helpers.assert_eq(f.files.log, {}, "a refused preparation writes nothing")
		end)
	end)
end

local function register_replacement_cases()
	helpers.it("prepares again only over a cleared journal", function()
		with_journal(function(f)
			f.files.store(document("cleared"))
			helpers.assert_eq(f.owner():prepare({ entry() }), true)
			helpers.assert_eq(f.files.document(), document("prepared", { PERSISTED }))
			helpers.assert_eq(f.files.log, { "write" }, "an existing journal is replaced, never created")
			for _, phase in ipairs({ "prepared", "commit" }) do
				f.files.store(document(phase, { PERSISTED }))
				local bytes = f.files.journal
				helpers.assert_eq(f.owner():prepare({ entry() }), false)
				f.logged("Factory-reset journal still owns phase '" .. phase .. "'.")
				helpers.assert_eq(f.files.journal, bytes)
			end
		end)
	end)

	helpers.it("logs why an unreadable journal, a creation or a transition refused", function()
		with_journal(function(f)
			f.files.faults.read_with_status = function() return nil, "error", "volume gone" end
			helpers.assert_eq(f.owner():prepare({ entry() }), false)
			f.logged("Factory-reset journal is unreadable: volume gone.")
			f.files.faults.read_with_status = function() error("read raised") end
			helpers.assert_eq(f.owner():prepare({ entry() }), false)
			f.logged("Factory-reset journal is unreadable: ", "read raised")
			f.files.faults.read_with_status = nil
			f.files.journal = "damaged"
			helpers.assert_eq(f.owner():prepare({ entry() }), false)
			f.logged("Factory-reset journal is unreadable: undecodable bytes.")
			f.files.journal = nil

			for _, case in ipairs({
				{ function() return false, "exists", "won by another" end, "creation refused: won by another." },
				{ function() return false, "exists" end, "creation refused: exists." },
				{ function() error("link raised") end, "link raised" },
				{ function() return "created" end, "creation refused: created." },
			}) do
				f.files.faults.create_if_absent = case[1]
				helpers.assert_eq(f.owner():prepare({ entry() }), false)
				f.logged("Factory-reset journal creation refused: ", case[2])
				helpers.assert_nil(f.files.journal)
			end
			f.files.faults.create_if_absent = nil

			f.files.store(document("cleared"))
			f.files.faults.write_if_unchanged = function() return false, "bytes changed" end
			helpers.assert_eq(f.owner():prepare({ entry() }), false)
			f.logged("Factory-reset journal prepare transition refused: bytes changed.")
		end)
	end)
end

local function register_race_and_encoding_cases()
	helpers.it("adopts a journal another process created first", function()
		with_journal(function(f)
			local owner = f.owner()
			f.files.faults.create_if_absent = function()
				f.files.store(document("prepared", { PERSISTED }))
				return false, "exists"
			end
			helpers.assert_eq(owner:prepare({ entry() }), false)
			f.logged("creation refused: exists.")
			helpers.assert_eq(owner:mark_commit(), true, "the observed bytes are the ones the next transition proves")
			helpers.assert_eq(f.files.document(), document("commit", { PERSISTED }))
		end)
	end)

	helpers.it("refuses a preparation it cannot encode", function()
		with_journal(function(f)
			for _, case in ipairs({
				{ function() return nil, "codec refused" end, "codec refused" },
				{ function() return "" end, "JSON encoding returned no bytes" },
				{ function() return 7 end, "JSON encoding returned no bytes" },
			}) do
				local native = f.codec.encode
				f.codec.encode = case[1]
				local prepared, detail = f.owner():prepare({ entry() })
				f.codec.encode = native
				helpers.assert_eq({ prepared, detail }, { false, case[2] })
				helpers.assert_nil(f.files.journal)
			end
		end)
	end)
end

helpers.describe("factory-reset journal preparation", function()
	register_persistence_cases()
	register_malformed_entry_cases()
	register_replacement_cases()
	register_race_and_encoding_cases()
end)

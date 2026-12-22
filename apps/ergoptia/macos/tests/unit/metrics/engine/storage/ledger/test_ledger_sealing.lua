--- tests/unit/metrics/engine/storage/ledger/test_ledger_sealing.lua

--- ==============================================================================
--- MODULE: Sealing Of A Stored Ledger (macOS)
--- DESCRIPTION:
--- Runs the shared ledger rewrite over real files, the real append owner and the
--- real log manager: the clear rows of data.sql are sealed in place of the old
--- file, an append waiting in the outbox is never lost or overtaken, and the
--- next append neither reads the whole ledger again nor meets a journal that
--- still names the old one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keystats.ledger_append_fixture")

local DEVICE = "local-device"
local SECRET = "phrase tapée en clair"

local function row(id, text)
	return "BEGIN TRANSACTION;\nINSERT OR IGNORE INTO events_typing (device_id, id, text, rich_text, events_json)\n"
		.. "VALUES ('" .. DEVICE .. "', " .. id .. ", '" .. text .. "', NULL, '[\"" .. text .. "\"]');\nCOMMIT;\n"
end

--- A vault cipher whose envelopes stay readable by the test.
local function cipher()
	local Vault = require("metrics.engine.privacy.vault_codec")
	return {
		legacy_available = function() return true end,
		encrypt = function(_, _, value) return Vault.MARKER .. ":" .. value:reverse() end,
		decrypt = function(value) return value:sub(#Vault.MARKER + 2):reverse() end,
	}
end

--- Builds the rewrite of the fixture's ledger; the flush answers on demand.
local function rewrite_of(manager, state, sync)
	package.loaded["core.process.adapters.shell_runner"] = {
		spawn = function(program, _, on_exit)
			helpers.assert_eq(program, "/bin/sync")
			return { start = function()
				sync.runs = (sync.runs or 0) + 1
				sync.finish = function() on_exit(0) end
				return true
			end }
		end,
	}
	package.loaded["core.fs.adapters.ledger_rewrite_files"] = nil
	local Files = require("core.fs.adapters.ledger_rewrite_files")
	local ledger = manager.ledger_for_rewrite()
	helpers.assert_eq(ledger.path, state.path)
	return require("metrics.engine.journal.ledger_rewrite").new({
		device_id = DEVICE, cipher = cipher(), files = Files.new(ledger.path, ledger.is_idle),
		now_ms = function() return 0 end, budget_ms = 1000,
	})
end

helpers.describe("sealing a stored ledger (ledger-rewrite)", function()
	helpers.with_stub_scope({ "core.process.adapters.shell_runner", "core.fs.adapters.ledger_rewrite_files" }, function()
		helpers.it("(ledger-rewrite) seals the clear rows once every pending append is in the file", function()
			Fixture.with_manager(function(manager, state)
				state.write(row(1, SECRET) .. row(2, SECRET))
				local sync = {}
				local rewrite = rewrite_of(manager, state, sync)
				helpers.assert_eq(rewrite.step(), "more", "a batch waits in the outbox")
				helpers.assert_nil(sync.runs, "nothing is published over it")
				manager.ingest_once()
				helpers.assert_eq(state.outbox, "")
				helpers.assert_eq(rewrite.step(), "more")
				helpers.assert_eq(sync.runs, 1)
				helpers.assert_eq(rewrite.step(), "more", "the stage is not on disk yet")
				helpers.assert_true(state.bytes():find(SECRET, 1, true) ~= nil, "the ledger is untouched meanwhile")
				sync.finish()
				helpers.assert_eq(rewrite.step(), "done")
				helpers.assert_nil(state.bytes():find(SECRET, 1, true), "no clear text is left")
				helpers.assert_true(state.bytes():find("(1,'new')", 1, true) ~= nil, "the appended batch is kept")
				helpers.assert_nil(require("hs.json").encode(state.journal()):find(SECRET, 1, true),
					"the append journal keeps no clear batch")
			end)
		end)

		helpers.it("(ledger-rewrite) lets the next batch append without reading the whole ledger", function()
			Fixture.with_manager(function(manager, state)
				state.write(row(1, SECRET))
				manager.ingest_once()
				local sync = {}
				local rewrite = rewrite_of(manager, state, sync)
				rewrite.step()
				sync.finish()
				helpers.assert_eq(rewrite.step(), "done")
				local sealed, whole_reads = state.bytes(), 0
				local read = state.files.read_with_status
				state.files.read_with_status = function(path, ...)
					if path == state.path then whole_reads = whole_reads + 1 end
					return read(path, ...)
				end
				state.outbox = state.batch
				manager.ingest_once()
				helpers.assert_eq(state.bytes(), sealed .. state.batch)
				helpers.assert_eq(state.outbox, "")
				helpers.assert_eq(whole_reads, 0)
			end)
		end)

		helpers.it("(ledger-rewrite) refuses a stage of another size and keeps the ledger", function()
			Fixture.with_manager(function(manager, state)
				state.write(row(1, SECRET))
				manager.ingest_once()
				local before = state.bytes()
				local Append = require("core.fs.adapters.ledger_append")
				state.write("short", state.path .. ".migrating")
				local outcome, reason = Append.replace(state.path, state.path .. ".migrating", #before, 99)
				helpers.assert_nil(outcome)
				helpers.assert_true(reason ~= nil)
				helpers.assert_eq(Append.replace(state.path, state.path .. ".migrating", #before - 1, 5), "wait",
					"a ledger that grew is copied further")
				helpers.assert_eq(state.bytes(), before)
			end)
		end)
	end)
end)

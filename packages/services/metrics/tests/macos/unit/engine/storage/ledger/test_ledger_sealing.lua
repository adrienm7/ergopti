--- tests/unit/metrics/engine/storage/ledger/test_ledger_sealing.lua

--- ==============================================================================
--- MODULE: Sealing Of A Stored Ledger (macOS)
--- DESCRIPTION:
--- Runs the shared ledger rewrite over real files, the real append owner and the
--- real log manager: the clear rows of data.sql are sealed in place of the old
--- file, an append waiting in the outbox is never lost or overtaken, and the
--- next append neither reads the whole ledger again nor meets a journal that
--- still names the old one. A stage that is not whole on disk replaces nothing.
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

--- Builds the rewrite of the fixture's ledger; the flush answers on demand, or
--- does not start when `sync.refused`.
local function rewrite_of(manager, state, sync, resumed)
	package.loaded["core.process.adapters.shell_runner"] = {
		spawn = function(program, _, on_exit)
			helpers.assert_eq(program, "/bin/sync")
			return { start = function()
				sync.runs = (sync.runs or 0) + 1
				sync.finish = function(exit_code) on_exit(exit_code or 0) end
				return not sync.refused
			end }
		end,
	}
	package.loaded["core.fs.adapters.ledger_rewrite_files"] = nil
	local Files = require("core.fs.adapters.ledger_rewrite_files")
	local ledger = manager.ledger_for_rewrite()
	helpers.assert_eq(ledger.path, state.path)
	return require("metrics.engine.journal.ledger_rewrite").new({
		device_id = DEVICE, cipher = cipher(), files = Files.new(ledger.path, ledger.is_idle), state = resumed,
		now_ms = function() return 0 end, budget_ms = 1000,
	})
end

--- What a rewrite leaves in the ledger.
local function sealing_cases()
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
end

--- The flush, which can fail or come too early.
local function flush_cases()
	helpers.it("(ledger-rewrite) replaces nothing when the new ledger cannot be flushed to disk", function()
		for label, case in pairs({ refused = { refused = true }, failed = { exit_code = 1 } }) do
			Fixture.with_manager(function(manager, state)
				state.write(row(1, SECRET))
				manager.ingest_once()
				local before = state.bytes()
				local sync = { refused = case.refused }
				local rewrite = rewrite_of(manager, state, sync)
				local status, reason = rewrite.step()
				if case.exit_code then
					helpers.assert_eq(status, "more", label)
					sync.finish(case.exit_code)
					status, reason = rewrite.step()
				end
				helpers.assert_eq(status, "failed", label)
				helpers.assert_true(reason ~= nil, label)
				helpers.assert_eq(state.bytes(), before, label)
			end)
		end
	end)

	helpers.it("(ledger-rewrite) flushes again the rows appended after the first flush started", function()
		Fixture.with_manager(function(manager, state)
			state.write(row(1, SECRET))
			manager.ingest_once()
			local sync = {}
			local rewrite = rewrite_of(manager, state, sync)
			helpers.assert_eq(rewrite.step(), "more")
			local first = sync.finish
			state.outbox = state.batch
			manager.ingest_once()
			local grown = state.bytes()
			first()
			helpers.assert_eq(rewrite.step(), "more", "the new rows are not on disk yet")
			helpers.assert_eq(sync.runs, 2)
			helpers.assert_eq(state.bytes(), grown)
			first()
			helpers.assert_eq(rewrite.step(), "more", "the first flush answers for the first rows only")
			sync.finish()
			helpers.assert_eq(rewrite.step(), "done")
			local _, batches = state.bytes():gsub("%(1,'new'%)", "")
			helpers.assert_eq(batches, 2, "both appended batches are kept")
		end)
	end)
end

--- A stage that is not what the ledger needs.
local function damage_cases()
	helpers.it("(ledger-rewrite) replaces nothing by a stage that changed on disk", function()
		Fixture.with_manager(function(manager, state)
			state.write(row(1, SECRET) .. row(2, SECRET))
			manager.ingest_once()
			local before, sync = state.bytes(), {}
			local rewrite = rewrite_of(manager, state, sync)
			helpers.assert_eq(rewrite.step(), "more")
			local resumed, stage = rewrite.state(), state.path .. ".migrating"
			local file = assert(io.open(stage, "rb"))
			local bytes = file:read("*a")
			file:close()
			state.write(bytes:sub(1, 200) .. ("\0"):rep(16) .. bytes:sub(217), stage)
			-- The next process finds the copy finished and the stage at its size
			rewrite = rewrite_of(manager, state, sync, resumed)
			helpers.assert_eq(rewrite.step(), "failed")
			helpers.assert_eq(state.bytes(), before)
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
end

helpers.describe("sealing a stored ledger (ledger-rewrite)", function()
	helpers.with_stub_scope({ "core.process.adapters.shell_runner", "core.fs.adapters.ledger_rewrite_files" }, function()
		sealing_cases()
		flush_cases()
		damage_cases()
	end)
end)

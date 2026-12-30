--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_meets_damage.lua

--- ==============================================================================
--- MODULE: A Purge That Meets A Refused Read, A Raising Cache Or An Odd Resume Point
--- DESCRIPTION:
--- One read refused while nothing had to be read must not leave purged text in the
--- history until the next start, a stop must work whatever left the job half made,
--- and a resume point must not name a position its first batch does not prove.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.metrics.purge_ledger_ports")
local Memory = require("tests.support.metrics.purge_rewrite_memory")
local Rewrite = require("metrics.engine.journal.purge_rewrite")
local Replay = require("metrics.engine.reader.ledger_replay")
local Cursor = require("metrics.engine.journal.ledger_cursor")

local PURGE = { ts = "2030-01-01 10:00:00.000", utc = "2030-01-01 10:00:00.000" }
local SOUND = { ts = PURGE.ts, utc = PURGE.utc, utc_offset_min = 0 }
local MAX_SLICES = 50

local function batch(ts, text)
	return string.format("\nBEGIN TRANSACTION;\nINSERT OR IGNORE INTO events_typing (device_id, id, ts, text, utc_offset_min) "
		.. "VALUES ('d', 1, '%s', '%s', 0);\nCOMMIT;\n", ts, text)
end

helpers.describe("a history file that cannot be read for a moment", function()
	helpers.it("is still purged when the writer was only waited for in that moment", function()
		local kept = batch("2031-01-01 10:00:00.000", "kept")
		local source, stage, published = batch("2029-01-01 10:00:00.000", "gone") .. kept, "", nil
		local busy, unreadable, clock = true, false, 0
		local files = {
			read = function(offset, count)
				if unreadable then return nil end
				return source:sub(offset + 1, offset + count)
			end,
			write = function(offset, text) stage = stage:sub(1, offset) .. text; return true end,
			discard = function() stage = "" end,
			publish = function() published = stage; return "done" end,
		}
		local rewrite = Rewrite.new({ files = files, purges = { PURGE }, budget_ms = math.huge,
			is_idle = function() return not busy end, now_ms = function() clock = clock + 1; return clock end })
		local status
		for _ = 1, MAX_SLICES do
			status = rewrite.step()
			if status ~= "more" then break end
		end
		helpers.assert_eq(status, "wait")
		-- Everything is copied and the writer is busy: this slice has nothing to read
		unreadable = true
		helpers.assert_eq({ rewrite.step() }, { "wait" })
		unreadable, busy = false, false
		for _ = 1, MAX_SLICES do
			status = rewrite.step()
			if status ~= "more" then break end
		end
		helpers.assert_eq({ status, published }, { "done", kept })
	end)
end)

helpers.describe("a purge whose preparation fails", function()
	helpers.it("is refused, and leaves nothing running", function()
		Ports.with(function(ledger, world)
			package.loaded["core.fs.adapters.ledger_rewrite_files"].identity = function() error("no such volume", 0) end
			for _ = 1, 2 do helpers.assert_eq({ pcall(ledger.advance, world.writer) }, { true, "refused" }) end
			helpers.assert_eq(ledger.is_running(), false)
			helpers.assert_contains(world.logs[#world.logs], "could not be erased from the history files (the rewrite could not be prepared)")
		end)
	end)

	helpers.it("is dropped by a stop ordered meanwhile, without an error", function()
		Ports.with(function(ledger, world)
			local stopped
			local ran = pcall(ledger.rewrite, { paths = Ports.PATHS, is_idle = function() return true end,
				settled = function() end, record = function() end,
				cache = function() stopped = pcall(ledger.cancel) return true end }, world.purges)
			helpers.assert_eq({ ran, stopped, ledger.is_running() }, { true, true, false })
			helpers.assert_eq(world.logs, {}, "a purge that was dropped is neither done nor refused")
		end)
	end)

	helpers.it("answers that it is refused when its own clean-up ordered the stop", function()
		Ports.with(function(ledger, world)
			package.loaded["metrics.engine.journal.purge_sources"].clean = function() ledger.cancel() return true end
			helpers.assert_eq({ ledger.advance(world.writer), ledger.is_running() }, { "refused", false })
		end)
	end)
end)

helpers.describe("a resume point read back from the cache", function()
	helpers.it("without its first batch names no position of the journal", function()
		local state = { version = Replay.STATE_VERSION, offset = 300,
			last_batch = "-- === ingest batch 2026-10-01 10:00:00.000 (offset 0 -> 42, 1 entry(ies)) ===" }
		helpers.assert_true(Replay.is_state(state))
		local status, cursor = Replay.step({ path = "/unused", size = 300, state = state, cursor = Cursor.cursor })
		helpers.assert_eq({ status, cursor.offset, cursor.date }, { "done", 0, nil })
	end)
end)

helpers.describe("a history that holds one damaged purge row", function()
	for name, damaged in pairs({
		["whose local time is no time"] = "'damaged', 'metrics_purge', '{\"utc\":\"2028-01-01 10:00:00.000\"}', 0",
		["whose offset is no offset"] = "'2028-01-01 10:00:00.000', 'metrics_purge', '{\"utc\":\"2028-01-01 10:00:00.000\"}', 5000",
	}) do
		helpers.it("still loses the text of the sound purge beside one " .. name, function()
			local typed = "INSERT OR IGNORE INTO events_typing (device_id, id, ts, text) VALUES ('d', %d, '%s', '%s');\n"
			local ledger = "\nBEGIN TRANSACTION;\n" .. typed:format(1, "2029-01-01 10:00:00.000", "gone")
				.. typed:format(3, "2031-01-01 10:00:00.000", "kept")
				.. "INSERT OR IGNORE INTO events_system (device_id, id, ts, action, metadata_json, utc_offset_min) VALUES "
				.. "('d', 2, " .. damaged .. ");\nCOMMIT;\n"
			local ran, status, published = pcall(Memory.run, ledger, { SOUND })
			helpers.assert_true(ran, tostring(status))
			helpers.assert_eq({ status, published:find("gone", 1, true) == nil, published:find("kept", 1, true) ~= nil },
				{ "done", true, true })
		end)
	end

	helpers.it("still erases what the damaged purge was for", function()
		Ports.with(function(ledger, world)
			world.purges = { { ts = "damaged", utc = "2028-01-01 10:00:00.000", utc_offset_min = 0 } }
			helpers.assert_eq(ledger.advance(world.writer), "running")
			helpers.assert_eq(world.copy.purges, { { ts = "2028-01-01 10:00:00.000", utc = "2028-01-01 10:00:00.000" } })
		end)
	end)
end)

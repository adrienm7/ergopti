--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_ledger_steps.lua

--- ==============================================================================
--- MODULE: One Rewrite Of The History File For Each New Purge (macOS)
--- DESCRIPTION:
--- When the rewrite starts, what it does first, how it goes on and what it leaves
--- recorded: a purge recorded too early is never applied to data.sql, one never
--- recorded rewrites the whole file at every start.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.metrics.purge_ledger_ports")

local MARK, RECORD = "1:7", "metrics_purge_ledger_rewritten"
local TELL, STAGE = "tell " .. Ports.PATHS.data_sql_path, Ports.PATHS.data_sql_path .. ".purge"

--- Whether one log line of a level names a thing.
local function logged(world, level, words)
	for _, line in ipairs(world.logs) do
		if line:find("^" .. level .. " keystats%.purge_ledger: ") and line:find(words, 1, true) then return true end
	end
	return false
end

helpers.describe("a purge the cache holds", function()
	helpers.it("starts nothing when there is none, or when it is already recorded", function()
		Ports.with(function(ledger, world)
			world.meta[RECORD] = MARK
			helpers.assert_eq(ledger.advance(world.writer), "done")
			world.mark, world.meta = nil, {}
			helpers.assert_eq(ledger.advance(world.writer), "done")
			helpers.assert_eq({ world.acts, world.logs, ledger.is_running() }, { {}, {}, false })
		end)
	end)

	helpers.it("has its sources cleaned before the ledger is copied into a new stage", function()
		Ports.with(function(ledger, world)
			world.meta.vault_ledger_rewrite = nil
			helpers.assert_eq(ledger.advance(world.writer), "running")
			helpers.assert_eq({ world.acts, world.stage }, { { "forget rewrite", "clean", "discard" }, STAGE })
			helpers.assert_eq({ world.cleaned_of, world.copy.purges }, { world.purges, world.purges })
			helpers.assert_eq({ ledger.is_running(), logged(world, "start", "purged text") }, { true, true })
			world.now_ns = 2e9
			helpers.assert_eq(world.copy.now_ms(), 2000.0)
			helpers.assert_true(world.copy.budget_ms > 0)
			for _, busy in ipairs({ true, false }) do
				world.busy = busy
				helpers.assert_eq({ world.copy.is_idle(), world.files_idle() }, { not busy, not busy })
			end
		end)
	end)

	helpers.it("drops the position of the vault's own rewrite, which names the old file", function()
		Ports.with(function(ledger, world)
			local key = require("metrics.engine.privacy.vault_data").migration.rewrite_meta
			world.meta = { [key] = "resumed" }
			ledger.advance(world.writer)
			helpers.assert_eq(world.meta, { [key] = "" })
		end)
	end)

	helpers.it("needs no vault pass to have run", function()
		Ports.with(function(ledger, world)
			package.loaded["metrics.engine.privacy.text_migration"] = nil
			helpers.assert_eq({ ledger.advance(world.writer), world.acts }, { "running", { "clean", "discard" } })
			helpers.assert_nil(package.loaded["metrics.engine.privacy.text_migration"], "nothing is loaded for it")
		end)
	end)

	helpers.it("holds a purge row at the time it tells, and ignores one that tells none", function()
		Ports.with(function(ledger, world)
			local whole = { ts = "2026-12-26 11:00:00", utc = "2026-12-26 10:00:00", utc_offset_min = "60" }
			world.purges = { {}, { ts = "z", utc = "z" }, { ts = whole.ts }, { utc = whole.utc }, whole,
				{ ts = whole.ts, utc = whole.utc } }
			ledger.advance(world.writer)
			helpers.assert_eq(world.copy.purges, { { ts = whole.ts, utc = whole.ts }, { ts = whole.utc, utc = whole.utc },
				{ ts = whole.ts, utc = whole.utc, utc_offset_min = 60 }, { ts = whole.ts, utc = whole.utc } })
		end)
	end)
end)

helpers.describe("the rewrite of the history file", function()
	helpers.it("goes on by timers, slower while the ledger is busy, and says when it ends", function()
		Ports.with(function(ledger, world)
			world.steps = { { "more" }, { "wait" }, { "more" }, { "done" } }
			helpers.assert_eq(ledger.advance(world.writer), "running")
			world.fire()
			helpers.assert_true(world.timers[2].delay > world.timers[1].delay, "a busy ledger is looked at less often")
			world.fire()
			helpers.assert_eq({ world.settled, world.meta[RECORD] }, { 0, nil }, "not finished yet")
			world.fire()
			helpers.assert_eq({ world.settled, world.meta[RECORD], ledger.is_running(), #world.timers }, { 1, MARK, false, 3 })
			helpers.assert_eq({ world.count(TELL), world.acts[#world.acts] }, { 1, TELL })
			helpers.assert_true(logged(world, "success", "nothing of the purged text"))
			helpers.assert_eq(ledger.advance(world.writer), "done")
			world.timers[1].fire()
			helpers.assert_eq(world.settled, 1, "a late timer changes nothing")
		end)
	end)

	helpers.it("is recorded at once when nothing had to be erased, without a second answer", function()
		Ports.with(function(ledger, world)
			world.steps = { { "unchanged" } }
			helpers.assert_eq(ledger.advance(world.writer), "done")
			helpers.assert_eq({ world.meta[RECORD], world.count(TELL), world.settled, #world.timers }, { MARK, 1, 0, 0 })
		end)
	end)

	helpers.it("keeps one timer when the ingest asks again, and tries a refused timer again", function()
		Ports.with(function(ledger, world)
			world.refuse_timer = true
			ledger.advance(world.writer)
			helpers.assert_eq(world.timers[1].canceled, true)
			world.refuse_timer = false
			helpers.assert_eq(ledger.advance(world.writer), "running")
			ledger.advance(world.writer)
			helpers.assert_eq({ #world.timers, world.timers[2].canceled }, { 2, nil })
		end)
	end)

	helpers.it("is followed by that of a purge which arrived meanwhile", function()
		Ports.with(function(ledger, world)
			world.steps = { { "more" }, { "done" }, { "more" } }
			ledger.advance(world.writer)
			world.mark = "2:9"
			helpers.assert_eq(ledger.advance(world.writer), "running")
			helpers.assert_eq({ world.meta[RECORD], world.count("clean") }, { MARK, 2 })
			helpers.assert_eq(world.timers[1].canceled, true, "the first rewrite keeps no timer")
		end)
	end)

	helpers.it("does nothing without a history file, and records nothing", function()
		Ports.with(function(ledger, world)
			world.no_ledger = true
			helpers.assert_eq(ledger.advance(world.writer), "done")
			helpers.assert_eq({ world.meta, world.copy, ledger.is_running(), world.count("clean") }, { {}, nil, false, 1 })
		end)
	end)

	helpers.it("sends a pending replay back to its start, and creates none", function()
		Ports.with(function(ledger, world)
			ledger.advance(world.writer)
			helpers.assert_eq({ world.copy.files.publish(10, 5), world.count("publish 10 5"), world.meta }, { "done", 1, {} })
			world.meta = { local_ledger_replay = "resumed" }
			world.copy.files.publish(10, 5)
			local Replay = require("metrics.engine.reader.ledger_replay")
			helpers.assert_eq(require("core.text.engine.json").decode(world.meta.local_ledger_replay), Replay.new_state())
		end)
	end)
end)

helpers.describe("a refused rewrite", function()
	local REFUSALS = {
		{ "a source keeps its text", function(world) world.refuse_clean = true end, "journal file", 0 },
		{ "cleaning a source raises", function(world) world.raise_clean = true end, "journal file", 0 },
		{ "the cache refuses", function(world) world.refuse_sql = "UPDATE" end, "cache", 0 },
		{ "a step raises", function(world) world.steps = { { raise = true } } end, "raised", 2 },
		{ "the copy fails", function(world) world.steps = { { "failed", "disk full" } } end, "disk full", 2 },
		{ "the safety copy is not told", function(world)
			world.steps, world.refuse_tell = { { "done" } }, true
		end, "safety copy", 2 },
	}
	for _, case in ipairs(REFUSALS) do
		helpers.it("leaves no record, drops its stage and waits for a start or a purge: " .. case[1], function()
			Ports.with(function(ledger, world)
				case[2](world)
				helpers.assert_eq(ledger.advance(world.writer), "refused")
				helpers.assert_eq({ world.meta[RECORD], ledger.is_running(), world.count("discard") }, { nil, false, case[4] })
				helpers.assert_true(logged(world, "error", case[3]), table.concat(world.logs, "\n"))
				helpers.assert_true(not table.concat(world.logs):find("typed text", 1, true), "the log quotes an error")
				world.refuse_clean, world.raise_clean, world.refuse_sql, world.refuse_tell = nil, nil, nil, nil
				world.steps = {}
				local cleaned = world.count("clean")
				helpers.assert_eq({ ledger.advance(world.writer), world.count("clean") }, { "refused", cleaned })
				world.mark = "2:9"
				helpers.assert_eq(ledger.advance(world.writer), "running", "another purge is tried")
				ledger.sweep(Ports.PATHS.data_sql_path)
				world.mark = MARK
				helpers.assert_eq(ledger.advance(world.writer), "running", "a start forgets the refusal")
			end)
		end)
	end

	helpers.it("answers its owner when a timer finds it", function()
		Ports.with(function(ledger, world)
			world.steps = { { "more" }, { "failed", "disk full" } }
			ledger.advance(world.writer)
			world.fire()
			helpers.assert_eq({ world.settled, world.meta[RECORD] }, { 1, nil })
		end)
	end)
end)

helpers.describe("dropping the rewrite in flight", function()
	helpers.it("cancels its timer and its stage, and records nothing", function()
		Ports.with(function(ledger, world)
			ledger.cancel()
			helpers.assert_eq(world.acts, {})
			ledger.advance(world.writer)
			ledger.cancel()
			helpers.assert_eq({ world.timers[1].canceled, world.count("discard"), ledger.is_running(), world.meta },
				{ true, 2, false, {} })
			ledger.advance(world.writer)
			ledger.sweep(Ports.PATHS.data_sql_path)
			helpers.assert_eq({ world.timers[2].canceled, ledger.is_running() }, { true, false })
			helpers.assert_eq(world.acts[#world.acts], "remove " .. STAGE, "the stage a kill left goes too")
		end)
	end)

	helpers.it("is possible while no timer could be armed", function()
		Ports.with(function(ledger, world)
			world.refuse_timer = true
			ledger.advance(world.writer)
			ledger.cancel()
			helpers.assert_eq(ledger.is_running(), false)
		end)
	end)
end)

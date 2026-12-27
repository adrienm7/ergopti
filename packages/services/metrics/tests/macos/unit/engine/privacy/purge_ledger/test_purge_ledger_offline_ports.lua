--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_ledger_offline_ports.lua

--- ==============================================================================
--- MODULE: Purges Known Outside The Writer's Turn (macOS)
--- DESCRIPTION:
--- Whether a cache already covered the purges found in the files, the rewrite made
--- with the metrics off, and the sources cleaned before a start reads them back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.metrics.purge_ledger_ports")

local MARK, RECORD = "1:7", "metrics_purge_ledger_rewritten"
local UTC = "2026-12-26 10:00:00"

helpers.describe("the purges a cache covers", function()
	helpers.it("are those of a finished rewrite, each of them", function()
		Ports.with(function(ledger, world)
			helpers.assert_eq(ledger.covers(world.db, {}), false, "no rewrite was recorded")
			world.meta[RECORD] = "0:0"
			helpers.assert_eq(ledger.covers(world.db, { { utc = UTC } }), false, "another set was covered")
			world.meta[RECORD] = MARK
			helpers.assert_eq(ledger.covers(world.db, { { utc = UTC } }), true)
			helpers.assert_eq(ledger.covers(world.db, { { utc = UTC }, { utc = "2026-12-27 10:00:00" } }), false)
			world.mark = nil
			helpers.assert_eq(ledger.covers(world.db, {}), false, "a cache without a purge covers none")
		end)
	end)
end)

helpers.describe("the rewrite with the metrics off", function()
	--- @return table owner What purge_offline.lua hands over.
	local function owner(world)
		return { paths = Ports.PATHS, is_idle = function() return true end, settled = function() end,
			record = function(mark) world.recorded = mark end,
			cache = function(change) return not world.closed and pcall(change, world.db) end }
	end

	helpers.it("runs its first slice at once and records its own end", function()
		Ports.with(function(ledger, world)
			world.steps = { { "more" }, { "done" } }
			ledger.rewrite(owner(world), world.purges)
			helpers.assert_eq({ #world.timers, world.recorded, world.copy.purges }, { 1, nil, world.purges })
			world.fire()
			helpers.assert_true(type(world.recorded) == "string")
			helpers.assert_eq(world.meta, {}, "a cache no writer owns gets no record")
		end)
	end)

	helpers.it("replaces the one in flight", function()
		Ports.with(function(ledger, world)
			ledger.rewrite(owner(world), {})
			ledger.rewrite(owner(world), world.purges)
			helpers.assert_eq({ world.timers[1].canceled, world.timers[2].canceled }, { true, nil })
		end)
	end)

	helpers.it("records nothing when it cannot start", function()
		for _, switch in ipairs({ "closed", "refuse_clean", "no_ledger" }) do
			Ports.with(function(ledger, world)
				world[switch] = true
				ledger.rewrite(owner(world), world.purges)
				helpers.assert_eq({ world.recorded, world.copy, #world.timers, ledger.is_running() }, { nil, nil, 0, false }, switch)
			end)
		end
	end)
end)

helpers.describe("the sources of a start", function()
	helpers.it("are cleaned of a purge still pending", function()
		Ports.with(function(ledger, world)
			ledger.clean_pending_sources(world.writer)
			helpers.assert_eq({ world.acts, world.cleaned_of, world.logs }, { { "clean" }, world.purges, {} })
		end)
	end)

	helpers.it("say in the log that a file keeps its text", function()
		for _, switch in ipairs({ "refuse_clean", "raise_clean" }) do
			Ports.with(function(ledger, world)
				world[switch] = true
				ledger.clean_pending_sources(world.writer)
				helpers.assert_eq(#world.logs, 1)
				helpers.assert_true(world.logs[1]:find("^warn .*keeps purged text") ~= nil, world.logs[1])
			end)
		end
	end)

	helpers.it("are left alone without a pending purge, or while its rewrite runs or was refused", function()
		for name, given in pairs({ none = function(_, world) world.mark = nil end,
			recorded = function(_, world) world.meta[RECORD] = MARK end,
			running = function(ledger, world) ledger.advance(world.writer) end,
			refused = function(ledger, world)
				world.steps = { { "failed", "disk full" } }
				ledger.advance(world.writer)
			end }) do
			Ports.with(function(ledger, world)
				given(ledger, world)
				world.acts = {}
				ledger.clean_pending_sources(world.writer)
				helpers.assert_eq(world.acts, {}, name)
			end)
		end
	end)
end)

--- tests/unit/metrics/engine/storage/ledger/test_device_erase.lua

--- ==============================================================================
--- MODULE: Erasing This Device's Ledger After A Purge (Linux)
--- DESCRIPTION:
--- The user asked for their statistics to be erased: data.sql is written again
--- without them, at once, and the answer they get says whether it holds none of
--- it any more. A refused replacement says no and is tried again.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.mutation.device_world")
local Isolated = require("tests.support.metrics.mutation.isolated")

local IDENTITY = { device_id = "linux-erase", name = "erase" }

--- A device whose ledger is exported, and the answers an erasure gave.
local function exported(body)
	World.with(nil, function(Ledger, world)
		Ledger.reset(world.store, world.on_purge)
		Ledger.start(IDENTITY, "/metrics")
		Ledger.pump()
		world.steps = 0
		local answers = {}
		body(Ledger, world, answers, function(erased) answers[#answers + 1] = erased end)
	end)
end

helpers.describe("device ledger: erasing what a purge removed", function()
	helpers.it("writes the file again at once, whatever the keyboard does, and answers when it is over", function()
		exported(function(Ledger, world, answers, done)
			world.quiet, world.statuses = false, { "more", "more", "idle" }
			Ledger.erase(done)
			helpers.assert_eq({ world.retries, world.rebuilds, world.steps }, { 1, 1, 1 })
			Ledger.pump()
			helpers.assert_eq(answers, {}, "the file is not in place yet")
			Ledger.pump()
			helpers.assert_eq({ answers, world.steps }, { { true }, 3 })
			Ledger.pump()
			Ledger.erase_step()
			helpers.assert_eq({ answers, world.steps }, { { true }, 3 }, "it is answered once")
		end)
	end)

	helpers.it("says no when the file cannot be replaced, and tries again without being asked", function()
		exported(function(Ledger, world, answers, done)
			world.statuses, world.reason = { "failed" }, "disk full"
			Ledger.erase(done)
			helpers.assert_eq(answers, { false })
			world.statuses = { "idle" }
			world.now = world.now + World.INTERVAL
			Ledger.pump()
			helpers.assert_eq({ world.retries, world.steps }, { 2, 2 })
			helpers.assert_eq(answers, { false })
		end)
	end)

	helpers.it("says no when a step raises, once in the log, and writes the file again later", function()
		World.with(nil, function(Ledger, world, lines)
			Ledger.reset(world.store, world.on_purge)
			Ledger.start(IDENTITY, "/metrics")
			Ledger.pump()
			local answers = {}
			world.raise = "attempt to index a nil value"
			Ledger.erase(function(erased) answers[#answers + 1] = erased end)
			helpers.assert_eq(answers, { false }, "the page that asked is answered")
			Ledger.pump()
			helpers.assert_eq(Isolated.count(lines, "error", "Metrics ledger export failed: attempt to index a nil value."), 1)
			world.raise, world.now = nil, world.now + World.INTERVAL
			local written = world.written
			Ledger.pump()
			helpers.assert_eq({ world.written, #answers }, { written + 1, 1 })
		end)
	end)

	helpers.it("waits for the rows being converted", function()
		exported(function(Ledger, world, answers, done)
			world.migrating = true
			Ledger.erase(done)
			Ledger.pump()
			helpers.assert_eq({ answers, world.steps }, { {}, 0 })
			world.migrating = false
			Ledger.pump()
			helpers.assert_eq({ answers, world.steps }, { { true }, 1 })
		end)
	end)
end)

helpers.describe("device ledger: who is told of an erasure", function()
	helpers.it("has nothing to erase without a ledger, unless one was refused", function()
		World.with(nil, function(Ledger, world)
			Ledger.reset(world.store, world.on_purge)
			local answers = {}
			local function done(erased) answers[#answers + 1] = erased end
			Ledger.erase_step()
			Ledger.erase(done)
			Ledger.refuse("the folder is read-only")
			Ledger.erase(done)
			helpers.assert_eq(answers, { true, false }, "a file that could not be read may still hold the text")
		end)
	end)

	helpers.it("passes on whether the safety copy was refreshed for this device", function()
		exported(function(_, world)
			for _, answer in ipairs({ true, false }) do
				world.copy_answer = answer
				helpers.assert_eq(world.exporter_given.after_purge(), answer)
			end
			helpers.assert_eq(world.copy_refreshed, "linux-erase")
		end)
	end)

	helpers.it("writes the file again in the next tick after a purge asked on another computer", function()
		exported(function(Ledger, world)
			world.purges = 2
			Ledger.pump()
			helpers.assert_eq({ world.rebuilds, world.steps }, { 1, 0 })
			Ledger.pump()
			helpers.assert_eq(world.steps, 1)
		end)
	end)
end)

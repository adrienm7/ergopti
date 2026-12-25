--- tests/unit/metrics/engine/journal/test_log_manager_recovery.lua

--- ==============================================================================
--- MODULE: Aggregate Recovery Lifecycle Tests
--- DESCRIPTION:
--- How a recovery shares the main thread with typing, what a stop keeps when it
--- interrupts one, and which lines explain a recovery that did not finish.
---
--- FEATURES & RATIONALE:
--- 1. While a recovery runs no journal row may be read: totals would double.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged, fire = World.logged, World.fire

local function long_replay(slices, extra)
	return function(world)
		World.replaying(world, slices)
		if extra then extra(world) end
	end
end





-- ==========================
-- ==========================
-- ======= 1/ Slicing =======
-- ==========================
-- ==========================

helpers.describe("a recovery in slices", function()
	helpers.it("holds ingest and rotation until its last slice, then says how long it took", function()
		World.with(long_replay(2), function(manager, world)
			helpers.assert_eq({ world.initialised, manager.is_recovering() }, { true, true })
			helpers.assert_eq(manager.ingest_once(), false)
			helpers.assert_eq({ manager.day_rollover() }, { false, manager.ROLLOVER_WAITS_FOR_RECOVERY })
			helpers.assert_eq(world.reads, 0)
			helpers.assert_true(logged(world, "info Aggregate cache recovery continues in 8 ms slices") ~= nil)
			helpers.assert_eq(fire(world), 0.01)
			fire(world)
			helpers.assert_eq(manager.is_recovering(), false)
			helpers.assert_true(logged(world, "done Aggregate cache recovery ended after 3 slice(s) over 18 ms.") ~= nil)
			manager.ingest_once()
			helpers.assert_eq(world.reads, 1)
		end)
	end)

	helpers.it("pauses longer on battery and asks the power source every five seconds", function()
		World.with(long_replay(5, function(world) world.battery = true end), function(_, world)
			helpers.assert_true(logged(world, "paced for the battery") ~= nil)
			helpers.assert_eq(fire(world), 9e-3 / 0.005)
			helpers.assert_eq(world.power_reads, 1, "a read is reused between close slices")
			world.battery = false
			world.clock = world.clock + 5 * 1000 * 1000 * 1000
			fire(world)
			helpers.assert_eq(world.power_reads, 2)
			helpers.assert_true(logged(world, "paced for the mains") ~= nil)
			helpers.assert_eq(fire(world), 0.01)
		end)
	end)

	helpers.it("waits while a reader holds it, and resumes once released", function()
		World.with(long_replay(3), function(manager, world)
			helpers.assert_eq(manager.hold_recovery(10), true)
			local left = #world.steps
			fire(world)
			fire(world)
			helpers.assert_eq(#world.steps, left, "no slice runs under a hold")
			helpers.assert_eq(world.timers[#world.timers].delay, 0.25)
			manager.hold_recovery(0)
			fire(world)
			helpers.assert_eq(#world.steps, left - 1)
		end)
		World.with(nil, function(manager)
			helpers.assert_eq(manager.hold_recovery(10), false)
		end)
	end)

	helpers.it("gives up with an error when the next slice cannot be scheduled", function()
		World.with(function(world)
			World.replaying(world, 2)
			local scheduler = package.loaded["core.events.timer_scheduler"]
			scheduler.after = function() return { committed = false }, false end
		end, function(manager, world)
			helpers.assert_true(logged(world, "error Aggregate cache recovery could not schedule its next slice") ~= nil)
			helpers.assert_eq(manager.is_recovering(), false)
		end)
	end)

	helpers.it("logs what a raising recovery raised and ends it", function()
		World.with(function(world)
			World.replaying(world, 0)
			package.loaded["metrics.engine.journal.rotation"].set_offset = function() error("offset exploded") end
		end, function(manager, world)
			helpers.assert_true(logged(world, "error Aggregate cache recovery raised:") ~= nil)
			helpers.assert_true(logged(world, "offset exploded") ~= nil)
			helpers.assert_eq(manager.is_recovering(), false)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Stored Context =======
-- =================================
-- =================================

helpers.describe("the typing context after a recovery", function()
	helpers.it("is the stored one", function()
		World.with(long_replay(1, function(world)
			world.rows.ngram_ctx_json = { { value = '{"word":"kept"}' } }
		end), function(_, world)
			world.ctx = { word = "replayed" }
			fire(world)
			helpers.assert_eq(world.ctx, { word = "kept" })
		end)
	end)

	helpers.it("is empty, not the rebuild's own, when the cache stores none", function()
		World.with(function(world)
			World.known_device(world)
			World.outdated(world)
			world.stage_rows["SELECT ts, app, title, layout, events_json"] =
				{ { id = 1, ts = "2026-03-04 10:00:00.000", events_json = "[]" } }
		end, function(_, world)
			helpers.assert_eq({ #world.entries, world.ctx }, { 1, {} })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Interruption =======
-- ===============================
-- ===============================

--- A recovery parked inside its snapshot copy, owning a staging cleanup.
local function in_snapshot(cleanup)
	return function(world)
		World.outdated(world)
		world.open = function(register)
			register(cleanup(world))
			world.clock = world.clock + World.OVER_SLICE_NS
			coroutine.yield()
			return nil, "cancelled"
		end
	end
end

helpers.describe("stopping during a recovery", function()
	helpers.it("cancels it and says it continues at the next start", function()
		World.with(long_replay(3), function(manager, world)
			helpers.assert_eq(manager.stop(), true)
			helpers.assert_true(logged(world, "warn Aggregate cache recovery interrupted after 1 slice(s)") ~= nil)
			helpers.assert_eq({ manager.is_recovering(), world.closed }, { false, true })
			helpers.assert_nil(fire(world), "the cancelled slice never runs")
			helpers.assert_eq(world.reads, 0, "a cancelled replay is not ingested over")
		end)
	end)

	for _, case in ipairs({
		{ "answers false", function() return false end },
		{ "raises", function() error("busy") end },
	}) do
		helpers.it("keeps the cache open while the staged copy's cleanup " .. case[1], function()
			local released = false
			World.with(in_snapshot(function()
				return function()
					if released then return true end
					return case[2]()
				end
			end), function(manager, world)
				helpers.assert_eq(manager.stop(), false)
				helpers.assert_eq({ manager.is_recovering(), world.closed == true }, { true, false })
				helpers.assert_true(logged(world, "error Database close waits for exact recovery cleanup.") ~= nil)
				helpers.assert_eq(manager.ensure_ingest_running(), false)
				released = true
				helpers.assert_eq(manager.stop(), true)
				helpers.assert_eq(world.closed, true)
			end)
		end)
	end

	helpers.it("keeps the recovery while its timer cannot be cancelled", function()
		World.with(long_replay(3), function(manager, world)
			local scheduler = package.loaded["core.events.timer_scheduler"]
			local cancel = scheduler.cancel
			scheduler.cancel = function() return false end
			helpers.assert_eq(manager.stop(), false)
			helpers.assert_true(logged(world, "error Aggregate recovery timer cleanup remains pending") ~= nil)
			scheduler.cancel = cancel
			helpers.assert_eq(manager.stop(), true)
		end)
	end)
end)

helpers.describe("a snapshot that cannot be opened", function()
	helpers.it("releases its cleanup, so the recovery ends and ingest resumes", function()
		World.with(function(world)
			World.outdated(world)
			world.open = function(register)
				register(function() return false end)
				return nil, "no room"
			end
		end, function(manager, world)
			helpers.assert_eq(manager.is_recovering(), false)
			helpers.assert_true(logged(world, "error Cannot create aggregate reconstruction snapshot: no room.") ~= nil)
			helpers.assert_true(logged(world, "failed at reconstruction snapshot: no room; raw events remain") ~= nil)
			manager.ingest_once()
			helpers.assert_eq(world.reads, 1)
		end)
	end)
end)

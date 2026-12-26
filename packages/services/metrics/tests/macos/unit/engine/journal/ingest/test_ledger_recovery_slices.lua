--- tests/unit/metrics/engine/journal/ingest/test_ledger_recovery_slices.lua

--- ==============================================================================
--- MODULE: Recovery Slicing And Cancellation Tests
--- DESCRIPTION:
--- When a sliced recovery waits, what it says, what a stop between two slices
--- leaves behind and which private copy stays owed.
---
--- FEATURES & RATIONALE:
--- 1. A walker left on another computer's partition files live keys under it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")
local Recovery = require("tests.support.metrics.log_manager_recovery_world")

local HUGE_NS = 10 ^ 13

--- Starts a replay that needs `slices` unfinished steps.
local function replaying(slices, body, before)
	World.with(function(world)
		Recovery.replaying(world, slices)
		if before then before(world) end
	end, body)
end

local function timer_port()
	return package.loaded["core.events.timer_scheduler"]
end

helpers.describe("what a recovery says about its slices", function()
	helpers.it("announces the slicing once and totals it at the end", function()
		replaying(3, function(manager, world)
			for _ = 1, 3 do
				world.clock = world.clock + HUGE_NS
				Recovery.fire(world)
			end
			helpers.assert_eq(manager.is_recovering(), false)
			helpers.assert_eq(World.count(world, "info Aggregate cache recovery continues in 8 ms slices"), 1)
			World.says(world, "done Aggregate cache recovery ended after 4 slice(s) over 30000027 ms.")
			helpers.assert_nil(World.logged(world, "error Aggregate cache recovery raised"))
		end)
	end)

	helpers.it("totals a recovery of two slices", function()
		replaying(1, function(_, world)
			Recovery.fire(world)
			World.says(world, "done Aggregate cache recovery ended after 2 slice(s)")
		end)
	end)

	helpers.it("says nothing about slicing when one slice was enough", function()
		replaying(0, function(_, world)
			helpers.assert_nil(World.logged(world, "Aggregate cache recovery ended after"))
			helpers.assert_nil(World.logged(world, "Aggregate cache recovery continues"))
		end)
	end)

	helpers.it("reads the power source again after five seconds exactly", function()
		replaying(3, function(_, world)
			helpers.assert_eq(world.power_reads, 1)
			world.clock = world.clock + 5 * 10 ^ 9 - Recovery.OVER_SLICE_NS
			Recovery.fire(world)
			helpers.assert_eq(world.power_reads, 2)
			helpers.assert_eq(World.count(world, "Aggregate cache recovery paced for"), 1)
		end)
	end)

	helpers.it("resumes at the very end of a one second hold", function()
		replaying(2, function(manager, world)
			manager.hold_recovery(1)
			local slices = #world.steps
			world.clock = world.clock + 10 ^ 9
			Recovery.fire(world)
			helpers.assert_eq(#world.steps, slices - 1)
		end)
	end)

	helpers.it("holds for half a second when asked to", function()
		replaying(2, function(manager, world)
			manager.hold_recovery(0.5)
			local slices = #world.steps
			Recovery.fire(world)
			helpers.assert_eq(#world.steps, slices)
		end)
	end)

	helpers.it("abandons cleanly when no timer can be created", function()
		replaying(2, function(manager, world)
			helpers.assert_eq(manager.is_recovering(), false)
			World.says(world, "error Aggregate cache recovery could not schedule its next slice")
			helpers.assert_nil(World.logged(world, "M.init() raised"))
		end, function()
			timer_port().after = function() return nil, false end
		end)
	end)
end)

--- Stops inside the walk of another computer's partition.
--- @param before function|nil More ports to script once the walk is set up.
local function canceled_walk(body, before)
	local devices, pending = {}, {}
	World.with(function(world)
		Recovery.known_device(world)
		Recovery.outdated(world)
		world.rows["SELECT DISTINCT device_id"] = { { device_id = "other" } }
		local rows = {}
		for index = 1, 65 do rows[index] = { id = index, ts = "2026-03-04 10:00:00.000", events_json = "[]" } end
		world.stage_rows = { ["SELECT ts, app, title, layout, events_json"] = rows }
		local aggregator = package.loaded["metrics.engine.aggregator.aggregator"]
		aggregator.set_device_id = function(id) devices[#devices + 1] = id end
		aggregator.walk_typing = function()
			pending[#pending + 1] = "row"
			world.clock = world.clock + 1000000
		end
		aggregator.reset_batch = function() pending = {} end
		world.rows["key='ngram_ctx_json'"] = { { value = '{"live":true}' } }
		if before then before(world) end
	end, function(manager, world)
		helpers.assert_eq(manager.is_recovering(), true)
		helpers.assert_eq({ devices[#devices], #pending > 0 }, { "other", true })
		manager.stop()
		body(world, devices[#devices], #pending, manager)
	end)
end

helpers.describe("a stop between two slices of a rebuild", function()
	helpers.it("hands the walker back to this computer, empty and with its context", function()
		canceled_walk(function(world, device, pending)
			helpers.assert_eq({ device, pending, world.ctx }, { "mine", 0, { live = true } })
		end)
	end)

	for _, case in ipairs({ { "a number", { { value = "5" } } }, { "no row", {} } }) do
		helpers.it("starts an empty context when the stored one is " .. case[1], function()
			canceled_walk(function(world)
				helpers.assert_eq(world.ctx, {})
				helpers.assert_nil(World.logged(world, "Cannot restore the live typing context"))
			end, function(world) world.rows["key='ngram_ctx_json'"] = case[2] end)
		end)
	end

	helpers.it("says when the stored context cannot be read", function()
		canceled_walk(function(world)
			World.says(world, "error Cannot restore the live typing context after recovery: database is locked")
			helpers.assert_eq(world.ctx, {})
		end, function(world)
			local nrows = world.db.nrows
			function world.db:nrows(sql)
				if sql:find("ngram_ctx_json", 1, true) and world.walked_far then error("database is locked", 0) end
				return nrows(self, sql)
			end
			local aggregator = package.loaded["metrics.engine.aggregator.aggregator"]
			local walk = aggregator.walk_typing
			aggregator.walk_typing = function(entry)
				world.walked_far = true
				walk(entry)
			end
		end)
	end)

	helpers.it("removes its copy once while the timer cleanup is owed", function()
		local removed = 0
		canceled_walk(function(_, _, _, manager)
			timer_port().cancel = function() return true end
			helpers.assert_eq(manager.stop(), true)
			helpers.assert_eq(removed, 1)
		end, function(world)
			timer_port().cancel = function() return false end
			local snapshot = package.loaded["metrics.engine.reader.rebuild_snapshot"]
			local open = snapshot.open
			snapshot.open = function(...)
				local register = select(7, ...)
				register(function() removed = removed + 1; return true end)
				world.opened_copy = true
				return open(...)
			end
		end)
	end)

	helpers.it("leaves the context alone while a replay is owed", function()
		replaying(2, function(manager, world)
			world.ctx = { walked = true }
			manager.stop()
			helpers.assert_eq(world.ctx, { walked = true })
		end, function(world) world.rows["key='ngram_ctx_json'"] = { { value = '{"live":true}' } } end)
	end)

	helpers.it("never resumes a canceled recovery whose timer survived", function()
		replaying(2, function(manager, world)
			timer_port().cancel = function() return false end
			helpers.assert_eq(manager.stop(), false)
			local slices = #world.steps
			Recovery.fire(world)
			helpers.assert_eq(#world.steps, slices)
		end)
	end)
end)

--- A rebuild whose copy was registered just before it raised.
local function raised_with_copy(cleanup, body)
	local calls = { count = 0 }
	World.with(function(world)
		Recovery.known_device(world)
		Recovery.outdated(world)
		world.open = function(register)
			register(function()
				calls.count = calls.count + 1
				return cleanup(calls.count)
			end)
			error("copy interrupted", 0)
		end
	end, function(manager, world) body(manager, world, calls) end)
end

helpers.describe("a copy left by a raised rebuild", function()
	for _, case in ipairs({
		{ "cannot be removed", function() return false end },
		{ "raises while being removed", function() error("busy", 0) end },
	}) do
		helpers.it("keeps the recovery owed while the copy " .. case[1], function()
			raised_with_copy(case[2], function(manager, world)
				World.says(world, "error Aggregate cache recovery raised: ")
				helpers.assert_eq(manager.is_recovering(), true)
				helpers.assert_eq(manager.stop(), false)
				helpers.assert_eq(manager.is_recovering(), true)
			end)
		end)
	end

	helpers.it("is removed once and frees the recovery", function()
		raised_with_copy(function() return true end, function(manager, _, calls)
			helpers.assert_eq({ calls.count, manager.is_recovering() }, { 1, false })
		end)
	end)

	helpers.it("is not removed twice when only the timer cleanup is owed", function()
		replaying(2, function(manager)
			local refused = true
			timer_port().cancel = function() return not refused end
			helpers.assert_eq(manager.stop(), false)
			refused = false
			helpers.assert_eq(manager.stop(), true)
		end)
	end)
end)

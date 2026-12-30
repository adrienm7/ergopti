--- tests/unit/metrics/engine/journal/test_log_manager_foreign_partition.lua

--- ==============================================================================
--- MODULE: The Computer Counted After A Refused Start
--- DESCRIPTION:
--- A start refused while another computer's rows were being counted must not leave
--- that computer selected: what is typed here later would be counted as typed there.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

--- The partition rules of the real aggregator, which are its own two functions.
local function real_partition(world)
	local stub = package.loaded["metrics.engine.aggregator.aggregator"]
	stub.set_device_id = function(id) if type(id) == "string" and id ~= "" then world.selected = id end end
	-- A second init of the aggregator is ignored as a duplicate
	stub.init = function(deps) world.selected = world.selected or deps.device_id end
	local walk = stub.walk_app_switch
	stub.walk_app_switch = function(entry)
		world.counted_for = world.selected
		world.clock = world.clock + World.OVER_SLICE_NS
		return walk(entry)
	end
end

--- Another computer's rows, more than one slice counts, and no ingest timer.
local function interrupted(world)
	World.known_device(world)
	World.outdated(world)
	real_partition(world)
	world.rows["SELECT DISTINCT device_id FROM"] = { { device_id = "other" } }
	local rows = {}
	for id = 1, 70 do rows[id] = { id = id, ts = "2026-03-04 10:00:00.000", utc_offset_min = 0 } end
	world.stage_rows["FROM events_app_switch WHERE"] = rows
	world.start_refused = true
end

helpers.describe("a start refused while another computer's rows are counted", function()
	helpers.it("does not count what is typed here later as typed there", function()
		World.with(interrupted, function(manager, world, state)
			helpers.assert_eq({ world.initialised, world.counted_for }, { false, "other" })
			world.start_refused = false
			-- The next start has no cache, only the journal; switching off and on opens it
			local writer = package.loaded["metrics.engine.journal.sqlite_writer"]
			local open = writer.open_db
			writer.open_db = function() return false end
			helpers.assert_eq(manager.init(state), true)
			writer.open_db = open
			manager.stop()
			helpers.assert_eq(manager.ensure_ingest_running(), true)
			world.turns = { { { { entry = { type = "app_switch" } } }, 42, "eof" } }
			manager.ingest_once()
			helpers.assert_eq(world.counted_for, "mine")
		end)
	end)
end)

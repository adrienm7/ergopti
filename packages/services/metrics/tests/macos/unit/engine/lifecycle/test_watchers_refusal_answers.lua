--- tests/unit/metrics/engine/lifecycle/test_watchers_refusal_answers.lua

--- ==============================================================================
--- MODULE: Sensor Refusals: What The Layer Answers And Records
--- DESCRIPTION:
--- A call before initialization, a midnight split without its tracker
--- boundary, a wake refresh that captures nothing, a refused timer stop and a lifecycle observer: each refusal states its cause and leaves
--- the data it protects untouched.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.lifecycle.watchers_world")

--- Observes the lifecycle receipts of one call.
--- @param watchers table Watcher layer under test.
--- @param call function The observed call.
--- @return table records Copied receipts, the binding one first.
local function observe(watchers, call)
	local records = {}
	local token = watchers.bind_physical_lifecycle_observer({}, 16, function(record)
		records[#records + 1] = record
		return true
	end)
	helpers.assert_eq(type(token), "table")
	call()
	return records
end

helpers.describe("calls before initialization", function()
	helpers.it("says the dependencies are missing and which call was refused", function()
		World.run({ uninitialized = true }, function(watchers, world)
			helpers.assert_eq(watchers.init_hardware_watchers(), false)
			local line = World.find(world.error, "init_hardware_watchers")
			helpers.assert_true(line ~= nil)
			helpers.assert_true(world.error[line]:find("dependencies not initialized", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("midnight rotation", function()
	helpers.it("waits while the context tracker cannot split the foreground interval", function()
		local original_date = os.date
		local day = "2026-08-07"
		os.date = function(format, time)
			if format == "%Y-%m-%d" then return day end
			return original_date(format, time)
		end
		local ok, err = xpcall(function()
			World.run(nil, function(watchers, world, state)
				package.loaded["metrics.engine.context_tracker"] = {}
				day = "2026-08-08"
				watchers.perform_maintenance()
				helpers.assert_eq(world.rollovers, 0, "the old day keeps its foreground time")
				helpers.assert_eq(state.today_idx, { "kept" })
			end)
		end, debug.traceback)
		os.date = original_date
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("refused context-refresh timers", function()
	helpers.it("reports the timer it keeps when its cancel is refused", function()
		World.run(nil, function(watchers, world)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			watchers.caffeinate_cb(World.EDGES.systemDidWake)
			world.cancel_refused = true
			helpers.assert_eq(watchers.stop_hardware_watchers(), false)
			helpers.assert_true(World.find(world.error, "Context-refresh timer cleanup failed") ~= nil)
		end)
	end)

	helpers.it("treats the field as secure when the wake refresh cannot capture the front app", function()
		World.run(nil, function(watchers, world, state)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			package.loaded["metrics.engine.context_tracker"] = {
				capture_frontmost_app = function() return false end }
			watchers.caffeinate_cb(World.EDGES.systemDidWake)
			helpers.assert_eq(state.is_secure_field, false)
			world.timers[1].timer = nil
			world.timers[1].callback()
			helpers.assert_eq(state.is_secure_field, true)
		end)
	end)
end)

helpers.describe("lifecycle observer answers", function()
	helpers.it("names a malformed initial-observation option", function()
		World.run(nil, function(watchers)
			local token, reason = watchers.bind_physical_lifecycle_observer({}, 4,
				function() return true end, nil, "yes")
			helpers.assert_nil(token)
			helpers.assert_eq(reason, "Invalid initial lifecycle observation option")
		end)
	end)

	helpers.it("labels the receipts of the initialization writer", function()
		World.run({ uninitialized = true }, function(watchers, _, state)
			local records = observe(watchers, function()
				watchers.init(state, function() return false end)
			end)
			helpers.assert_eq(records[#records].source, "initialization")
		end)
	end)

	helpers.it("retires the generation a refused start had opened", function()
		local generation = {}
		for _, case in ipairs({ { name = "committed" }, { name = "refused", refused = "spaces" } }) do
			World.run(nil, function(watchers, world)
				world.refused_start = case.refused
				local records = observe(watchers, function()
					helpers.assert_eq(watchers.init_hardware_watchers(), case.refused == nil)
				end)
				generation[case.name] = records[#records].hardware_generation
			end)
		end
		helpers.assert_true(generation.refused > generation.committed,
			"nothing built under the refused start's generation stays current")
	end)
end)

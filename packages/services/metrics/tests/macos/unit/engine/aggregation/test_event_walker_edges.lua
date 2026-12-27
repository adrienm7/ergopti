--- tests/unit/metrics/engine/aggregation/test_event_walker_edges.lua

--- Each event walker used on its own: before the start, as the first writer of
--- a batch, and with an entry that carries no figure.
local helpers = require("tests.helpers")
local with_aggregator = require("tests.support.metrics.aggregator_fixture")

local DAY = "2026-11-04"
local MORNING = DAY .. " 09:00:00.000"
local KEYCODE = 55

--- A system event of the day.
local function event(action, fields)
	local entry = { action = action, app = "Editor", timestamp = MORNING }
	for name, value in pairs(fields or {}) do entry[name] = value end
	return entry
end

helpers.describe("aggregator walkers on their own", function()
	helpers.it("name themselves when called before the start, and write nothing", function()
		for _, name in ipairs({ "walk_typing", "walk_app_switch", "walk_window_switch", "walk_system_event",
			"settle_contexts" }) do
			with_aggregator({ uninitialised = true }, function(aggregator, world)
				helpers.assert_true(not aggregator[name]({ timestamp = MORNING, events = {} }))
				helpers.assert_eq(#world.logs, 1)
				helpers.assert_contains(world.logs[1].text, "'" .. name .. "'")
				helpers.assert_nil(world.state.agg_batch)
			end)
		end
	end)

	helpers.it("open the batch they are the first to write in", function()
		local writers = {
			walk_typing = { { app = "Editor", timestamp = MORNING, events = { { "a", 100, {} } } }, "chars_class" },
			walk_app_switch = { { type = "app_switch", app = "Editor", prev_app = "Mail", duration_ms = 5000,
				timestamp = MORNING }, "app_time" },
			walk_window_switch = { { type = "window_switch", app = "Editor", title = "Notes", prev_title = "Draft",
				duration_ms = 5000, timestamp = MORNING }, "titles" },
			settle_contexts = { nil, nil },
		}
		for name, case in pairs(writers) do
			with_aggregator({}, function(aggregator, world)
				world.state.agg_batch = nil
				aggregator[name](case[1])
				helpers.assert_type(world.state.agg_batch, "table", name)
				if case[2] then helpers.assert_true(next(world.state.agg_batch[case[2]]) ~= nil, name) end
			end)
		end
	end)

	helpers.it("refuse a context they cannot close, by its reason alone", function()
		for reason, context in pairs({ ["invalid aggregate context"] = 5,
			["aggregate context has no typing date"] = { cur_word = "open" } }) do
			with_aggregator({}, function(aggregator, world)
				world.state.ngram_ctx = { Editor = context }
				helpers.assert_eq({ pcall(aggregator.settle_contexts) }, { false, reason })
			end)
		end
	end)
end)

helpers.describe("aggregator system events without a figure", function()
	helpers.it("measure no first key for another action", function()
		with_aggregator({}, function(aggregator, world)
			aggregator.walk_system_event(event("wifi_change"))
			helpers.assert_nil(next(world.state.agg_batch.ergo))
			helpers.assert_eq(world.state.agg_batch.system_day[DAY].wifi_changes, 1)
		end)
	end)

	helpers.it("start a hold row from zero, for a tap as for a hold", function()
		with_aggregator({}, function(aggregator, world)
			local long = world.core.HOLD_THRESHOLD_MS + 1
			for hold, expected in pairs({ [0] = { 1, 0, 0, 1, 0 }, [long] = { 1, long, long, 0, 1 } }) do
				world.core.reset_batch()
				aggregator.walk_system_event(event("modifier_hold", { keycode = KEYCODE, hold_ms = hold }))
				local _, row = next(world.state.agg_batch.kc_hold)
				helpers.assert_eq({ row.count, row.sum_ms, row.max_ms, row.tap_count, row.hold_count }, expected)
			end
		end)
	end)

	helpers.it("count a passive period that names no duration without adding time", function()
		with_aggregator({}, function(aggregator, world)
			for _, kind in ipairs({ "sleep", "lock", "awake" }) do
				aggregator.walk_system_event(event("passive_period", { kind = kind }))
			end
			local day = world.state.agg_batch.system_day[DAY]
			helpers.assert_eq({ day.passive_count, day.sleep_ms, day.locked_ms, day.awake_ms }, { 3, 0, 0, 0 })
		end)
	end)
end)

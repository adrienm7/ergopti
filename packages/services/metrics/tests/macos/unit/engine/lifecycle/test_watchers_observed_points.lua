--- tests/unit/metrics/engine/lifecycle/test_watchers_observed_points.lua

--- ==============================================================================
--- MODULE: What The Key History Is Told About The Watchers (macOS)
--- DESCRIPTION:
--- The physical key history keeps a key only between two points it can prove
--- belong to one run of the watchers. These cases state when a point says that
--- a run is over, that something is still owed, or that nothing is known.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.watchers_world")

--- Records the points one call of the watchers gives to an observer.
local function observed(watchers, call, ...)
	local records = {}
	assert(watchers.bind_physical_lifecycle_observer({}, 16, function(record)
		records[#records + 1] = record
		return true
	end))
	call(...)
	return records[#records]
end

--- The point seen now by an observer that leaves again.
local function now(watchers)
	local owner, records = {}, {}
	local token = assert(watchers.bind_physical_lifecycle_observer(owner, 8, function(record)
		records[#records + 1] = record
		return true
	end, nil, true))
	helpers.assert_eq(watchers.unbind_physical_lifecycle_observer(owner, token), true)
	return records[2]
end

helpers.describe("a point of the watchers", function()
	helpers.it("names another run after each start and each stop", function()
		world.run(function(watchers)
			local points = { now(watchers) }
			watchers.init_hardware_watchers()
			points[2] = now(watchers)
			watchers.stop_hardware_watchers()
			points[3] = now(watchers)
			for index = 2, 3 do
				for _, name in ipairs({ "hardware_generation", "context_refresh_generation" }) do
					helpers.assert_true(points[index][name] ~= points[index - 1][name], name .. " " .. index)
				end
			end
		end)
	end)

	helpers.it("says that something is owed as long as one of them is not released", function()
		for name, break_it in pairs({
			wifi = function(w) w.refuse.wifi_stop = true end,
			battery = function(w) w.refuse.battery_stop = true end,
			spaces = function(w) w.refuse.spaces_stop = true end,
			output = function(w) w.refuse.device_stop = true end,
			callback = function() _G.hs.audiodevice.watcher.setCallback = function() error("still in use") end end,
		}) do
			world.run(function(watchers, w)
				watchers.init_hardware_watchers()
				break_it(w)
				helpers.assert_eq(watchers.stop_hardware_watchers(), false, name)
				local point = now(watchers)
				helpers.assert_eq({ point.settled, point.observation_complete }, { false, false }, name)
			end)
		end
	end)

	helpers.it("knows nothing when the metrics were switched off and on again while it was asked", function()
		world.run(function(watchers, w, state)
			watchers.init_hardware_watchers()
			w.hooks.paused = function() state.is_enabled = not state.is_enabled end
			local point = now(watchers)
			helpers.assert_eq({ point.fields_complete, point.hardware_generation }, { false })
		end)
	end)

	helpers.it("names the stop that gave it, and asks once whether the script is paused", function()
		world.run(function(watchers, w)
			watchers.init_hardware_watchers()
			local asked = 0
			w.hooks.paused = function() asked = asked + 1 end
			local record = observed(watchers, watchers.stop_hardware_watchers)
			helpers.assert_eq({ record.source, record.complete, asked }, { "hardware_stop", true, 1 })
		end)
	end)
end)

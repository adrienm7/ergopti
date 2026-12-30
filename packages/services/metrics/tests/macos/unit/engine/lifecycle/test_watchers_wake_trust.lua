--- tests/unit/metrics/engine/lifecycle/test_watchers_wake_trust.lua

--- ==============================================================================
--- MODULE: What A Wake Is Trusted For (macOS)
--- DESCRIPTION:
--- The key history goes on after a wake only if the point it is given is
--- complete, and no key is kept while the front application is unknown.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.watchers_world")
local EDGES = world.EDGES

helpers.describe("the point given after a wake", function()
	helpers.it("tells the key history a complete point after every wake", function()
		world.run(function(watchers)
			watchers.init_hardware_watchers()
			local records = {}
			assert(watchers.bind_physical_lifecycle_observer({}, 32, function(record)
				records[#records + 1] = record
				return true
			end))
			for index, edge in ipairs({ EDGES.systemDidWake, EDGES.screensDidWake, EDGES.screensDidUnlock }) do
				watchers.caffeinate_cb(edge)
				local record = records[#records]
				helpers.assert_eq({ record.fields_complete, record.complete }, { true, true }, "wake " .. index)
			end
		end)
	end)
end)

helpers.describe("a wake whose context tracker is no module", function()
	helpers.it("takes the field for secure when the tracker loads as something that is no module", function()
		world.run(function(watchers, w, state)
			package.loaded["metrics.engine.context_tracker"] = true
			watchers.init_hardware_watchers()
			watchers.caffeinate_cb(EDGES.systemDidWake)
			w.timers[1].timer = nil
			helpers.assert_eq(pcall(w.timers[1].callback), true)
			helpers.assert_eq(state.is_secure_field, true)
			helpers.assert_true(w.logged("could not load the context tracker"))
		end)
	end)
end)

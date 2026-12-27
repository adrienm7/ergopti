--- tests/unit/diagnostics/ui/test_global_switcher_stages.lua

--- ==============================================================================
--- MODULE: Global Switcher Probe Task, Event and Retirement Controls
--- DESCRIPTION:
--- A helper that never starts or never stops, a key event that is not the
--- probe's own, a resource that will not retire or an application that never
--- comes to the front each stops the probe with its own reason and leaves no
--- unrelated key posted.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.global_switcher_world")

local function stops(reason, posts, faults, status, ticks)
	local world, report = World.run(faults, ticks)
	helpers.assert_not_nil(report, "nothing was published for " .. reason)
	helpers.assert_eq(report.status, status or "refused", reason)
	helpers.assert_eq(report.reason, reason)
	helpers.assert_eq(#world.posts, posts, reason)
	return world, report
end

helpers.describe("global switcher probe hardware tasks", function()
	helpers.it("stops when the constructor returns no task", function()
		local world = stops("hardware_constructor_refused", 0, { constructor = function() return false end })
		helpers.assert_eq(world.starts, 0)
	end)

	for label, faults in pairs({
		["a refused start"] = { start = function() return false end },
		["a start that answers another task"] = { start = function() return {} end },
	}) do
		helpers.it("stops after " .. label .. " once the task is not running", function()
			local world = World.tick(World.start(faults), 3)
			helpers.assert_eq(world.owner.cancelled, true)
			World.tick(world, 10)
			helpers.assert_eq(world.report.reason, "unadmitted_hardware_attempt")
			helpers.assert_eq(world.report.status, "refused")
			helpers.assert_eq(next(world.owner.tasks), nil)
		end)
	end

	for label, answer in pairs({ ["still running"] = true, ["unanswered"] = "raise", ["not a boolean"] = 0 }) do
		helpers.it("keeps a completed task whose retirement is " .. label, function()
			local world = World.run({ is_running = function() return answer end })
			helpers.assert_eq(world.report and world.report.reason or world.owner.cancelled and "hardware_not_retired",
				"hardware_not_retired")
			helpers.assert_true(next(world.owner.tasks) ~= nil)
			helpers.assert_eq(#world.posts, 0)
		end)
	end

	helpers.it("refuses a completion that belongs to another generation", function()
		local world = World.tick(World.start(), 3)
		world.owner.generation = 2
		World.tick(world, 30)
		helpers.assert_eq(world.report.reason, "stale_hardware_attempt")
		helpers.assert_eq(world.report.status, "refused")
	end)

	helpers.it("samples one task at a time", function()
		local world = World.tick(World.start(), 3)
		local constructed = #world.constructed
		world.pending = {}
		World.tick(world, 5)
		helpers.assert_eq(#world.constructed, constructed)
	end)

	helpers.it("publishes the refusal of a replaced hardware file", function()
		local world = World.tick(World.start(), 2)
		world.faults.attributes = function(_, path)
			if path == "/pin/hardware" then return false end
		end
		World.tick(world, 3)
		helpers.assert_eq(world.report.status, "refused")
		helpers.assert_eq(world.report.source_current, false)
	end)
end)

local PROPERTY_FAULTS = {
	["a tag the system did not keep"] = 1,
	["another source process"] = 2,
}

helpers.describe("global switcher probe posted events", function()
	for label, property in pairs(PROPERTY_FAULTS) do
		helpers.it("posts nothing for an event with " .. label, function()
			stops("native_event_identity_refused", 0, { property = function(_, _, name)
				if name == property then return 5000 end
			end })
		end)
	end

	for label, state in pairs({ ["-1"] = -1, ["0"] = 0, ["1"] = 1, ["the last 32 bit value"] = 4294967295,
		["a fraction"] = 7.5, ["text"] = "7", ["below 32 bits"] = -2147483649, ["above 32 bits"] = 4294967296 }) do
		helpers.it("refuses a private state of " .. label, function()
			local world = stops("native_event_identity_refused", 0, { property = function(_, _, name)
				if name == 3 then return state end
			end })
			helpers.assert_nil(world.owner.private_state)
		end)
	end

	for _, state in ipairs({ -2147483648, 4294967294, 2 }) do
		helpers.it("accepts the private state " .. state, function()
			local _, report = World.run({ property = function(_, _, name) if name == 3 then return state end end })
			helpers.assert_eq(report.status, "observed")
		end)
	end

end)

helpers.describe("global switcher probe constructed events and observations", function()
	for label, change in pairs({
		["another type"] = function(event) event.getType = function() return 99 end end,
		["another modifier state"] = function(event) event.command = false end,
	}) do
		helpers.it("posts nothing for a constructed event with " .. label, function()
			local world = stops("explicit_modifier_constructor_refused", 0,
				{ event = function(_, event) change(event) end })
			helpers.assert_eq(#world.report.event_identity, 0)
		end)
	end

	helpers.it("stops after a refused post", function()
		for _, answer in ipairs({ false, {} }) do
			local world = World.run({ post = function(_, event) if event.key == 55 and event.down then return answer end end })
			helpers.assert_eq(world.report.reason, "native_post_refused")
			helpers.assert_true(world.report.status ~= "observed")
		end
	end)

	for label, faults in pairs({
		["another process"] = { observed_as = function(_, event)
			event.properties[2] = 9 return event end },
		["another state"] = { observed_as = function(_, event) event.properties[3] = 9 return event end },
		["another key"] = { observed_as = function(_, event) event.getKeyCode = function() return 1 end return event end },
		["another type"] = { observed_as = function(_, event) event.getType = function() return 1 end return event end },
		["another modifier"] = { observed_as = function(_, event)
			event.command = not event.command return event end },
		["a second delivery"] = { observed = function(world, event) world.observer(event) end },
	}) do
		helpers.it("refuses an observation from " .. label, function()
			local seen = faults.observed_as
			if seen then
				-- Only the first delivery is foreign, so the compensating release can be seen.
				faults = { observed_as = function(w, event)
					if #w.posts > 1 then return nil end
					local copy = {}
					for key, value in pairs(event) do copy[key] = value end
					copy.properties = {}
					for key, value in pairs(event.properties) do copy.properties[key] = value end
					return seen(w, copy)
				end }
			end
			local world = World.run(faults)
			helpers.assert_eq(world.report.reason, "native_observation_refused", label)
			helpers.assert_true(world.report.status ~= "observed")
			for _, consumed in ipairs(world.consumed) do helpers.assert_eq(consumed, false) end
		end)
	end

	helpers.it("ignores an event that carries another tag", function()
		local world = World.run({ observed = function(w)
			w.foreign = w.observer({ getProperty = function() return 7 end })
		end })
		helpers.assert_eq(world.foreign, false)
		helpers.assert_eq(world.report.status, "observed")
	end)

	helpers.it("records at most eight event tuples and says so", function()
		local world = World.run({ no_effect = function() return true end })
		helpers.assert_eq(#world.report.event_identity, 4)
		for index = 5, 8 do world.report.event_identity[index] = {} end
		helpers.assert_eq(world.report.event_identity_truncated, false)
	end)

	helpers.it("releases Tab with Command held, then Command, after an interruption", function()
		local world = World.run({ swallow = function(_, event) return event.key == 48 and event.down end,
			before_tick = function(w) if #w.posts == 2 then w.owner.cancelled = true end end })
		helpers.assert_eq(world.posts[3], { key = 48, down = false, tag = 0x47534F80, command = true })
		helpers.assert_eq(world.posts[4], { key = 55, down = false, tag = 0x47534F81, command = false })
		helpers.assert_eq(#world.posts, 4)
		helpers.assert_eq(world.report.status, "refused")
		helpers.assert_eq(#world.report.observations, 1)
		helpers.assert_eq(world.report.cleanup_debt, false)
	end)
end)

helpers.describe("global switcher probe admission and retirement", function()
	helpers.it("publishes blocked without touching anything when not trusted", function()
		local world, report = World.run({ untrusted = function() return true end })
		helpers.assert_eq(report.status, "blocked_accessibility")
		helpers.assert_eq(report.ax_trusted, false)
		helpers.assert_eq(report.tap_retired, true)
		helpers.assert_eq(report.timer_retired, true)
		helpers.assert_eq(report.tasks_retired, true)
		helpers.assert_eq(report.session_retired, true)
		helpers.assert_eq(#world.activations, 0)
		helpers.assert_nil(world.timer)
	end)

	helpers.it("posts no key once trust is withdrawn", function()
		stops("source_revoked", 0, { untrusted = function(w) return w.timer ~= nil end }, "refused")
	end)

	for label, faults in pairs({
		["the same pid twice"] = { config = function(_, c) c.fixture_a = 202 end },
		["no first pid"] = { config = function(_, c) c.fixture_a = 0 end },
		["no second pid"] = { config = function(_, c) c.fixture_b = 0 end },
		["a foreign first bundle"] = { bundle = function(_, pid) if pid == 101 then return "other" end end },
		["a foreign second bundle"] = { bundle = function(_, pid) if pid == 202 then return "other" end end },
		["a refused activation"] = { activate = function() return false end },
		["a tap that did not start"] = { tap_start = function() return false end },
		["a tap that is not enabled"] = { tap_enabled = function() return false end },
	}) do
		helpers.it("refuses to begin with " .. label, function()
			local world, report = World.run(faults, 1)
			helpers.assert_eq(report.reason, "native_probe_constructor_refused", label)
			helpers.assert_eq(report.status, "pending")
			helpers.assert_nil(world.timer)
			helpers.assert_eq(world.owner.cancelled, true)
		end)
	end

	for _, app in ipairs({ { 202, "fixture_b_precondition_refused" }, { 101, "fixture_a_precondition_refused" } }) do
		helpers.it("gives up 8 s after it started when pid " .. app[1] .. " never comes to the front", function()
			local world = World.start({ activate = function(w, pid)
				if pid == app[1] then return true end
			end })
			World.tick(world, 79)
			helpers.assert_nil(world.report)
			World.tick(world, 1)
			helpers.assert_eq(world.owner.cancelled, true)
			helpers.assert_eq(world.owner.precondition, nil)
			World.tick(world, 3)
			helpers.assert_eq(world.report.status, "refused")
			-- The step that gave up, not the deadline the later ticks also see passed.
			helpers.assert_eq(world.report.reason, app[2])
			helpers.assert_eq(#world.posts, 0)
		end)
	end

	helpers.it("refuses a second activation the application declines", function()
		local world = World.run({ activate = function(_, pid) if pid == 101 then return false end end }, 1)
		helpers.assert_eq(world.report.reason, "native_probe_boundary_refused")
		helpers.assert_eq(world.report.status, "pending")
	end)

end)

helpers.describe("global switcher probe retirement", function()
	for label, faults in pairs({
		["a tap that stays enabled"] = { tap_enabled = function(w) if #w.posts == 4 then return true end end },
		["a tap stop that answers another object"] = { tap_stop = function() return {} end },
		["a timer that keeps running"] = { timer_running = function() return true end },
		["a timer stop that answers another object"] = { timer_stop = function() return {} end },
	}) do
		helpers.it("never reports success with " .. label, function()
			local world = World.run(faults)
			helpers.assert_eq(world.report.status, "pending", label)
			helpers.assert_true(world.report.tap_retired ~= true or world.report.timer_retired ~= true)
			helpers.assert_nil(world.owner.retired)
		end)
	end

	helpers.it("never reports success while the target stays behind", function()
		stops("observation_deadline", 4, { no_effect = function() return true end })
	end)

	helpers.it("gives up exactly at its deadline", function()
		local world = World.start({ no_effect = function() return true end })
		World.tick(world, 79)
		helpers.assert_true(world.owner.cancelled ~= true)
		World.tick(world, 1)
		helpers.assert_eq(world.owner.cancelled, true)
	end)
end)

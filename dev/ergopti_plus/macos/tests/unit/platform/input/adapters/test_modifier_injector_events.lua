--- tests/unit/platform/input/adapters/test_modifier_injector_events.lua

--- ==============================================================================
--- MODULE: Modifier Injector Events
--- DESCRIPTION:
--- Which key event spends the armed modifiers and what it becomes: the next key
--- the user really pressed, with its own flags kept. Every other event passes as
--- it came and leaves the modifiers armed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Injector = require("tests.support.platform.input_adapters_injector")

local with_injector, key = Injector.with_injector, Injector.key

helpers.describe("modifier injector: the next key", function()
	helpers.it("adds the armed flags to the key's own, once", function()
		with_injector(function(world)
			helpers.assert_eq(world.injector.is_armed(), false)
			helpers.assert_eq(world.injector.arm({ cmd = true, shift = true, fn = false }), true)
			helpers.assert_eq(world.injector.is_armed(), true)
			local tap = world.eventtap.taps[1]
			helpers.assert_eq(tap.types, { 10 }, "only key downs are watched")
			local event = key({ alt = true })
			local consumed, posted = tap.handler(event)
			helpers.assert_eq(consumed, false, "the real event goes on")
			helpers.assert_nil(posted)
			helpers.assert_eq(event.flags, { alt = true, cmd = true, shift = true })
			helpers.assert_eq(world.injector.is_armed(), false)
			helpers.assert_eq(tap.enabled, false, "the tap lives only while armed")
			local later = key()
			tap.handler(later)
			helpers.assert_eq(later.writes, 0, "a spent arm changes nothing")
			helpers.assert_eq(world.deferred, {}, "no policy asked to be told")
			helpers.assert_eq(world.logger.count("error"), 0)
		end)
	end)

	helpers.it("arms the flags as they were given, whatever the caller does with its table", function()
		with_injector(function(world)
			local flags = { cmd = true }
			world.injector.arm(flags)
			flags.ctrl = true
			local event = key()
			world.eventtap.taps[1].handler(event)
			helpers.assert_eq(event.flags, { cmd = true })
		end)
	end)

	helpers.it("tells the policy after the event, once", function()
		with_injector(function(world)
			local applied = 0
			world.injector.arm({ cmd = true }, function() applied = applied + 1 end)
			world.eventtap.taps[1].handler(key())
			helpers.assert_eq(applied, 0, "never inside the event callback")
			Injector.run_deferred(world)
			helpers.assert_eq(applied, 1)
		end)
	end)

	helpers.it("ignores a policy callback that is no function", function()
		with_injector(function(world)
			helpers.assert_eq(world.injector.arm({ cmd = true }, "applied"), true)
			local event = key()
			world.eventtap.taps[1].handler(event)
			helpers.assert_eq(event.flags, { cmd = true })
			helpers.assert_eq(world.deferred, {})
		end)
	end)

	helpers.it("gives back the older events a user's key releases", function()
		with_injector(function(world)
			world.verdict.fence = { events = { "older" } }
			world.injector.arm({ cmd = true })
			local event = key()
			local consumed, posted = world.eventtap.taps[1].handler(event)
			helpers.assert_eq(consumed, false)
			helpers.assert_eq(posted, { "older" })
			helpers.assert_eq(event.flags, { cmd = true })
		end)
	end)
end)

helpers.describe("modifier injector: the events that spend nothing", function()
	for _, case in ipairs({
		{ "the driver's own output", { provenance = { owned = true }, status = "owned" }, false },
		{ "an event of unreadable origin", { status = "unreadable" }, false },
		{ "a key that waited behind the main thread", { status = "foreign", late = true }, false },
		{ "a reserved control key", { status = "foreign", sentinel = 7 }, false },
		{ "a key its fence replaces", { status = "foreign", consume = true }, true },
	}) do
		helpers.it("passes " .. case[1] .. " untouched and stays armed", function()
			with_injector(function(world)
				world.injector.arm({ cmd = true }, function() end)
				local tap = world.eventtap.taps[1]
				world.verdict = case[2]
				world.verdict.fence = { events = { "older" }, consume_original = case[2].consume }
				local event = key()
				local consumed, posted = tap.handler(event)
				helpers.assert_eq(consumed, case[3])
				helpers.assert_eq(posted, { "older" }, "the older events are given back all the same")
				helpers.assert_eq(event.writes, 0)
				helpers.assert_eq(world.injector.is_armed(), true)
				helpers.assert_eq(world.deferred, {}, "nothing is announced")
				world.verdict = { status = "foreign" }
				tap.handler(event)
				helpers.assert_eq(event.flags, { cmd = true }, "the next key of the user spends the arm")
			end)
		end)
	end

	helpers.it("keeps the arm when the policy cannot be told", function()
		with_injector(function(world)
			world.injector.arm({ cmd = true }, function() end)
			world.schedules = false
			world.verdict.fence = { events = { "older" } }
			local event = key()
			local consumed, posted = world.eventtap.taps[1].handler(event)
			helpers.assert_eq(consumed, false)
			helpers.assert_eq(posted, { "older" })
			helpers.assert_eq(event.writes, 0)
			helpers.assert_eq(world.injector.is_armed(), true)
		end)
	end)

	helpers.it("keeps the arm and reports, after the event, flags macOS refused", function()
		with_injector(function(world)
			local applied = 0
			world.injector.arm({ cmd = true }, function() applied = applied + 1 end)
			world.verdict.fence = { events = { "older" } }
			local event = key()
			event.setFlags = function() error("flags refused") end
			local consumed, posted = world.eventtap.taps[1].handler(event)
			helpers.assert_eq(consumed, false)
			helpers.assert_eq(posted, { "older" })
			helpers.assert_eq(world.injector.is_armed(), true)
			helpers.assert_eq(world.logger.count("error"), 0, "no log line inside the event callback")
			Injector.run_deferred(world)
			helpers.assert_eq(applied, 0, "nothing was applied")
			helpers.assert_eq(world.logger.count("error", "flags refused"), 1)
		end)
	end)
end)

helpers.describe("modifier injector: a second arm", function()
	helpers.it("replaces the flags and the policy on the same tap", function()
		with_injector(function(world)
			local applied = {}
			world.injector.arm({ cmd = true }, function() applied[#applied + 1] = "first" end)
			helpers.assert_eq(world.injector.arm({ ctrl = true }, function() applied[#applied + 1] = "second" end), true)
			helpers.assert_eq(#world.eventtap.taps, 1)
			helpers.assert_eq(world.eventtap.taps[1].calls.stop, nil, "a live tap is kept as it is")
			local event = key()
			world.eventtap.taps[1].handler(event)
			Injector.run_deferred(world)
			helpers.assert_eq(event.flags, { ctrl = true })
			helpers.assert_eq(applied, { "second" })
		end)
	end)

	helpers.it("forgets the first policy when it gives none", function()
		with_injector(function(world)
			world.injector.arm({ cmd = true }, function() error("the first policy was replaced") end)
			world.injector.arm({ cmd = true })
			world.eventtap.taps[1].handler(key())
			helpers.assert_eq(world.deferred, {})
		end)
	end)

	for _, case in ipairs({
		{ "was disabled by macOS", function(tap) return tap.enabled end },
		{ "gives no state", function(tap) if tap.enabled then return nil end return false end },
		{ "raises on its state", function(tap) if tap.enabled then error("state raised") end return false end },
	}) do
		helpers.it("makes a new tap when the first " .. case[1], function()
			with_injector(function(world)
				world.injector.arm({ cmd = true })
				local first = world.eventtap.taps[1]
				if case[1] == "was disabled by macOS" then first.enabled = false end
				world.eventtap.hooks.isEnabled = function(tap)
					if tap == first then return case[2](tap) end
					return tap.enabled
				end
				local applied = 0
				helpers.assert_eq(world.injector.arm({ ctrl = true }, function() applied = applied + 1 end), true)
				helpers.assert_eq(#world.eventtap.taps, 2)
				helpers.assert_eq(first.enabled, false)
				local stale, event = key(), key()
				first.handler(stale)
				helpers.assert_eq(stale.writes, 0, "the first tap has no say any more")
				world.eventtap.taps[2].handler(event)
				helpers.assert_eq(event.flags, { ctrl = true })
				Injector.run_deferred(world)
				helpers.assert_eq(applied, 1)
			end)
		end)
	end
end)

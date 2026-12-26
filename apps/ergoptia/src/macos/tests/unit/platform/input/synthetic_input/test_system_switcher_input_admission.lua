--- tests/unit/platform/input/synthetic_input/test_system_switcher_input_admission.lua

--- ==============================================================================
--- MODULE: System Switcher Input Admission Tests
--- DESCRIPTION:
--- What the switcher input needs before it may press a key: its ports, the
--- permission, the pinned helper, its tap and its timer.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.switcher_input_world")
local eq = helpers.assert_eq

helpers.describe("switcher input: its parts (system-switcher-input)", function()
	helpers.it("is not built without a sound provenance owner and polling delay", function()
		World.run(function(world)
			local function provenance_without(name, value)
				local copy = {}
				for key, port in pairs(world.provenance) do copy[key] = port end
				copy[name] = value
				return copy
			end
			eq(type(world.build()), "table")
			eq(world.config, { path = "/helper" })
			helpers.assert_nil(world.build("text"))
			helpers.assert_nil(world.build(setmetatable(provenance_without("extra", true), {})))
			for _, port in ipairs({ "acquire", "tag", "release" }) do
				helpers.assert_nil(world.build(provenance_without(port, nil)), port)
				helpers.assert_nil(world.build(provenance_without(port, "text")), port)
			end
			for _, policy in ipairs({
				"text", {}, { poll_sec = "0.02" }, { poll_sec = 0 }, { poll_sec = -1 }, { poll_sec = math.huge },
			}) do helpers.assert_nil(world.build(nil, policy)) end
			eq(type(world.build(nil, { poll_sec = 0.001 })), "table")
		end, true)
	end)

	helpers.it("is not built without the helper, the event factory or its own process number", function()
		World.run(function(world)
			world.no_sampler = true
			helpers.assert_nil(world.build())
			world.no_sampler = false
			local create = world.hs.eventtap.event.newKeyEvent
			for _, absent in ipairs({ false, "text" }) do
				world.hs.eventtap.event.newKeyEvent = absent
				helpers.assert_nil(world.build())
			end
			world.hs.eventtap.event.newKeyEvent = create
			for _, pid in ipairs({ false, "none", 0, -1 }) do
				world.hs.processInfo.processID = pid or nil
				helpers.assert_nil(world.build(), "process number " .. tostring(pid))
			end
			for _, pid in ipairs({ 1, "99" }) do
				world.hs.processInfo.processID = pid
				eq(type(world.build()), "table")
			end
		end, true)
	end)
end)

helpers.describe("switcher input: whether it is ready (system-switcher-input)", function()
	helpers.it("needs the permission, the pinned helper and the original event factory", function()
		World.run(function(world)
			eq(world.owner.ready(), true)
			for _, answer in ipairs({ false, "yes" }) do
				world.on.access = function() return answer end
				eq(world.owner.ready(), false)
			end
			world.on.access = function() error("unavailable") end
			eq(world.owner.ready(), false)
			world.on.access = nil
			world.helper_current = false
			eq(world.owner.ready(), false)
			world.helper_current = true
			local create = world.hs.eventtap.event.newKeyEvent
			world.hs.eventtap.event.newKeyEvent = function() end
			eq(world.owner.ready(), false)
			world.hs.eventtap.event.newKeyEvent = create
			eq(world.owner.ready(), true, "a refusal is not remembered")
		end)
	end)

	helpers.it("answers no to a second check or a switch started during the check", function()
		World.run(function(world)
			local during
			world.on.access = function()
				world.on.access = nil
				during = { world.owner.ready(), world.prepare() }
				return true
			end
			eq(world.owner.ready(), true)
			eq(during, { false, false })
		end)
	end)

	helpers.it("is not ready while a switch is prepared", function()
		World.run(function(world)
			eq(world.prepare(), true)
			eq(world.owner.ready(), false)
			eq(world.owner.retire(world.cap), true)
			eq(world.owner.ready(), true)
		end)
	end)
end)

helpers.describe("switcher input: preparing a switch (system-switcher-input)", function()
	helpers.it("takes a lease, watches the keys and polls at the asked delay", function()
		World.run(function(world)
			eq(world.prepare(), true)
			helpers.assert_true(rawequal(world.acquired[1], world.cap))
			helpers.assert_true(rawequal(world.acquired[2], world.admission))
			eq(world.tap_types, { World.TYPES.flagsChanged, World.TYPES.keyDown, World.TYPES.keyUp })
			eq(world.tap.enabled, true)
			eq({ #world.timers, world.timers[1].delay }, { 1, World.POLL })
			eq(world.prepare(), false, "one switch at a time")
			eq(#world.timers, 1)
		end)
	end)

	helpers.it("refuses a wrong owner, observer or admission and reserves nothing", function()
		World.run(function(world)
			local function port() return true end
			eq(world.owner.prepare("cap", port, port), false)
			eq(world.owner.prepare({}, nil, port), false)
			eq(world.owner.prepare({}, port, "text"), false)
			helpers.assert_nil(world.acquired)
			eq(world.owner.ready(), true)
		end)
	end)

	helpers.it("gives back what it took when a part refuses, and only then", function()
		local rows = {
			{ "no lease", function(on) on.acquire = function() return nil end end, 0, 0 },
			{ "a refused lease", function(on) on.acquire = function() return false end end, 0, 0 },
			{ "no tap", function(on) on.tap_new = function() return nil end end, 0, 1 },
			{ "a tap that raises", function(on) on.tap_new = function() error("no tap") end end, 0, 1 },
			{ "a tap that answers something else", function(on) on.tap_start = function() return true end end, 0, 1 },
			{ "no timer", function(on) on.every = function() return nil, true end end, 0, 1 },
			{ "a timer that is not armed", function(on) on.every = function(timer) return timer, false end end, 1, 1 },
			{ "a timer without a verdict", function(on) on.every = function(timer) return timer end end, 1, 1 },
		}
		for _, row in ipairs(rows) do
			World.run(function(world)
				row[2](world.on)
				eq(world.prepare(), false, row[1])
				world.on = {}
				eq(world.owner.ready(), false, row[1] .. ": the reservation stays until it is retired")
				eq(world.owner.post(world.cap, 1), false, row[1])
				eq(world.owner.retire(world.cap), true, row[1])
				eq({ #world.canceled, #world.released }, { row[3], row[4] }, row[1])
				eq(world.owner.ready(), true, row[1])
			end)
		end
	end)
end)

helpers.describe("switcher input: a preparation cut short (system-switcher-input)", function()
	helpers.it("keeps the reservation when it cannot know what was taken", function()
		for _, name in ipairs({ "acquire", "every" }) do
			World.run(function(world)
				world.on[name] = function() error("raised after the handoff") end
				eq(world.prepare(), false)
				world.on = {}
				eq(world.owner.retire(world.cap), false, name)
				eq(world.owner.ready(), false, name)
			end)
		end
	end)

	helpers.it("stops at each step where the source, the tap or the helper is lost", function()
		-- The admission is asked after the lease, after the tap and after the timer.
		for step, expected in ipairs({ { 0, false }, { 0, true }, { 1, true } }) do
			World.run(function(world)
				local asked = 0
				world.on.admission = function() asked = asked + 1; return asked ~= step end
				eq(world.prepare(), false, "refused at step " .. step)
				eq(asked, step)
				eq({ #world.timers, world.tap ~= nil }, expected, "step " .. step)
			end)
		end
		for _, state in ipairs({ false, "yes" }) do
			World.run(function(world)
				world.on.tap_enabled = function() return state end
				eq(world.prepare(), false)
				eq(#world.timers, 0)
			end)
		end
		World.run(function(world)
			world.helper_current = false
			eq(world.prepare(), false)
			helpers.assert_nil(world.tap)
		end)
	end)

	helpers.it("refuses to retire or poll from inside its own preparation", function()
		World.run(function(world)
			local during
			world.on.acquire = function() during = world.owner.retire(world.cap); return world.lease end
			world.on.every = function(timer) timer.tick(); return timer, true end
			eq(world.prepare(), true)
			eq(during, false)
			eq(world.requests, 0, "a timer that fires early asks for no sample")
		end)
	end)
end)

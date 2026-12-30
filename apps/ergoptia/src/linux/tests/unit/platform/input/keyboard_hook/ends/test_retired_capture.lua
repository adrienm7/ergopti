--- tests/unit/platform/input/keyboard_hook/ends/test_retired_capture.lua

--- ==============================================================================
--- MODULE: A Capture That Ends Through Its Devices
--- DESCRIPTION:
--- A refused change of keymap or devices ends the capture by closing each device.
--- It leaves neither a mouse, nor an event already read, nor a held key to the
--- capture that is started after it.
---
--- ROOT CAUSE ENCODED:
--- Only a deliberate stop and an emergency forgot them. The next capture relayed
--- the motion of a mouse that it had never taken, which moved the pointer twice,
--- and typed a key read before it began. Each case is RED on that code.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, S = 30, 31
local EV_KEY, EV_REL = Dispatch.EV_KEY, Dispatch.EV_REL

--- Ends the capture as a keymap that changed again while it was applied does.
local function retire(s)
	s.map = 1
	s.hook.refresh_capture("qwerty", function() s.map = 2; return true end, function() return s.map == 1 end)
	assert_eq({ s.hook.isRunning(), s.hook.last_stop().reason }, { false, "capture_retired" })
end

helpers.describe("keyboard hook: a capture ended by a refused keymap", function()
	helpers.it("leaves its mouse to the desktop", function()
		local bound, relayed = true, 0
		local engine = Engines.new({}, { has_combinations = false, pointer_bound = function() return bound end })
		Dispatch.session({ engine = engine, pointers = { Dispatch.MOUSE }, start = { onPointerEvent = true,
			onEmitRelative = function() relayed = relayed + 1; return true end } }, function(s)
			s.type({ S, 1 }, { S, 0 })
			s.mouse({ EV_REL, 0, 1 })
			assert_eq(relayed, 1, "the layer holds the mouse")
			retire(s)
			bound = false
			s.hook.start(s.start)
			s.mouse({ EV_REL, 0, 1 })
			assert_eq({ relayed, s.hook.isRunning() }, { 1, true }, "the desktop already moved it")
		end)
	end)

	helpers.it("leaves no key that it had read but not typed", function()
		local session, ended
		Dispatch.session({ keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND }, start = { onPhysical = function()
			if ended then return end
			ended = true
			retire(session)
			session.hook.start(session.start)
		end } }, function(s)
			session = s
			s.queue(Dispatch.KEYBOARD_SLOT, { EV_KEY, A, 1, 1000 })
			s.queue(Dispatch.SECOND_SLOT, { EV_KEY, S, 1, 2000 })
			s.hook.pump()
			s.hook.pump()
			assert_eq({ #s.physical, s.hook.isRunning() }, { 1, true })
		end)
	end)

	helpers.it("counts no key as held", function()
		Dispatch.session(nil, function(s)
			s.type({ A, 1 })
			retire(s)
			assert_eq(s.hook.held_forwarded_keys(), {})
		end)
	end)

	helpers.it("stays the reason of the end when the callback that ended it fails after", function()
		local session, ended
		Dispatch.session({ start = { onPhysical = function()
			if ended then return end
			ended = true
			retire(session)
			error("unit: the callback fails once the capture is over")
		end } }, function(s)
			session = s
			s.type({ A, 1 })
			assert_eq({ s.hook.isRunning(), s.hook.last_stop().reason }, { false, "capture_retired" })
		end)
	end)
end)

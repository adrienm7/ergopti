--- tests/unit/platform/input/keyboard_hook/lifecycle/test_move_state.lua

--- ==============================================================================
--- MODULE: What Survives A Move, And A Wait For A Keyboard
--- DESCRIPTION:
--- A capture that waits for its keyboard keeps waiting whatever cannot be proven
--- of a device that is not there. A move that goes through forgets what only
--- concerned the old set and warns of nothing that went well.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT, THIRD = "/dev/input/event1", "/dev/input/event2", "/dev/input/event3"
local MOUSE, PAD = "/dev/input/event7", "/dev/input/event8"
local SHIFT, HEARD = 42, { onClick = function() end }

--- Makes the next read of the first keyboard find it unplugged.
local function lose(w)
	w.on.read_event = function(read, slot)
		if slot ~= "keyboard:" .. LEFT then return read(slot) end
		w.on.read_event = nil
		w.reader.close(slot)
		return nil, "fatal", "no such device"
	end
	w.hook.pump()
end

helpers.describe("waiting capture: its only keyboard is away", function()

	helpers.it("goes on waiting, even when it is owned", function()
		local cases = {
			["no keyboard is listed"] = { {}, function(w) w.keyboards = {} end },
			["the named one cannot be read"] = { { device = LEFT, pinned = true }, function(w) w.refused.available[LEFT] = true end },
			["the named one is something else"] = { { device = LEFT, pinned = true }, function(w) w.refused.kind[LEFT] = true end },
		}
		for label, case in pairs(cases) do
			Session.run({ managed = true, start = case[1] }, function(w)
				lose(w)
				case[2](w)
				helpers.assert_eq({ w.check(), w.hook.isRunning(), w.hook.isRecovering() }, { true, false, true }, label)
			end)
		end
	end)

	helpers.it("waits for nothing once stopped", function()
		for _, how in ipairs({ "stop", "emergency_stop" }) do
			Session.run({}, function(w)
				lose(w)
				w.hook[how]("ended")
				helpers.assert_eq(w.hook.isRecovering(), false, how)
			end)
		end
	end)

	helpers.it("leases no device again while the mice are the same", function()
		Session.run({ pointers = { MOUSE }, start = HEARD }, function(w)
			local leases = 0
			w.on.capture_source_owner = function(capture, slot) leases = leases + 1; return capture(slot) end
			w.keyboards = {}
			helpers.assert_eq({ w.check(), leases }, { true, 0 })
		end)
	end)

end)

helpers.describe("moved capture: what it keeps of the mice", function()

	helpers.it("is only the ones that are there", function()
		Session.run({ pointers = { MOUSE, PAD }, start = HEARD }, function(w)
			w.pointers = { MOUSE }
			helpers.assert_eq(w.check(), true)
			local leases = 0
			w.on.capture_source_owner = function(capture, slot) leases = leases + 1; return capture(slot) end
			helpers.assert_eq({ w.check(), leases }, { true, 0 }, "the next check finds the set it has")
		end)
	end)

end)

helpers.describe("moved capture: the keys and the queues", function()

	helpers.it("drops a Shift that only the desktop saw", function()
		Session.run({ observe = true, keyboards = { LEFT, RIGHT } }, function(w)
			w.type(LEFT, { SHIFT, 1 })
			w.keyboards = { LEFT }
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq(w.hook.held_modifiers(), {}, "the fresh layout state holds none either")
		end)
	end)

	helpers.it("ends when the layout refuses a modifier that is still down", function()
		Session.run({ keyboards = { LEFT, RIGHT } }, function(w)
			w.type(LEFT, { SHIFT, 1 })
			w.on.process = function(_, code) if code == SHIFT then return nil, nil, "keymap lost" end end
			w.keyboards = { LEFT, RIGHT, THIRD }
			helpers.assert_eq({ w.check(), w.hook.isRunning() }, { false, false })
		end)
	end)

	helpers.it("reads a keyboard whose lost queue was not settled yet", function()
		Session.run({ keyboards = { LEFT } }, function(w)
			w.queues[LEFT] = { { type = 0, code = 3, value = 0, timestamp_us = 1 } }
			w.hook.pump()
			w.keyboards = { LEFT, RIGHT }
			helpers.assert_eq(w.check(), true)
			w.type(LEFT, { 30, 1 })
			helpers.assert_eq(w.hook.held_forwarded_keys(), { 30 })
		end)
	end)

	helpers.it("warns of nothing when the state of a consumed key can be read", function()
		Session.run({ keyboards = { LEFT, RIGHT }, start = { onConsume = function() return true end } }, function(w)
			w.type(LEFT, { 48, 1 })
			w.held[LEFT], w.keyboards = { [48] = true }, { LEFT }
			helpers.assert_eq({ w.check(), w.lines("warn") }, { true, 0 })
		end)
	end)

end)

helpers.describe("next session: after a capture that was retired", function()

	--- Retires the capture by a keymap that cannot be read, then starts again.
	local function retire_and_start(w)
		w.on.inverse_table = function() return nil, "no map" end
		w.hook.refresh_capture("azerty", function() return true end, function() return true end)
		helpers.assert_eq(w.hook.isRunning(), false)
		w.on = {}
		helpers.assert_eq(w.hook.start(w.start_options), true)
		w.happened()
	end

	helpers.it("reads a keyboard that had lost events, and no key held before", function()
		Session.run({ managed = true }, function(w)
			w.type(LEFT, { 30, 1 })
			w.queues[LEFT] = { { type = 0, code = 3, value = 0, timestamp_us = w.stamp } }
			w.hook.pump()
			retire_and_start(w)
			w.type(LEFT, { 30, 2 })
			helpers.assert_eq(w.happened(), {}, "a repeat needs a press of this session")
			w.type(LEFT, { 48, 1 })
			helpers.assert_eq(w.hook.held_forwarded_keys(), { 48 })
		end)
	end)

	helpers.it("does not open a named device twice for an absence that is over", function()
		Session.run({ managed = true, start = { device = LEFT, pinned = true } }, function(w)
			w.refused.available[LEFT] = true
			helpers.assert_eq(w.check(), true)
			w.refused.available, w.on.inverse_table = {}, function() return nil, "no map" end
			w.hook.refresh_capture("azerty", function() return true end, function() return true end)
			w.on = {}
			helpers.assert_eq({ w.hook.isRunning(), w.hook.start(w.start_options) }, { false, true })
			w.happened()
			helpers.assert_eq({ w.check(), w.happened() }, { true, {} })
		end)
	end)

	helpers.it("says again that no keyboard is found", function()
		Session.run({}, function(w)
			w.keyboards = {}
			w.check()
			w.hook.stop()
			w.keyboards = { LEFT }
			w.hook.start(w.start_options)
			w.log, w.keyboards = {}, {}
			w.check()
			helpers.assert_eq(w.lines("warn"), 1)
		end)
	end)

end)

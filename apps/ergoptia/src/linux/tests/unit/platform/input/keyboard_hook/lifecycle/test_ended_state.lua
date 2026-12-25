--- tests/unit/platform/input/keyboard_hook/lifecycle/test_ended_state.lua

--- ==============================================================================
--- MODULE: What An Ended Capture Says And Leaves
--- DESCRIPTION:
--- The record of the last stop names what ended the capture and is never taken
--- over by a later clean-up of it. The next session starts from the devices it
--- opened itself, and an engine or an output the old one did not own is left
--- alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT, MOUSE = "/dev/input/event1", "/dev/input/event2", "/dev/input/event7"
local LEFT_SLOT, RIGHT_SLOT = "keyboard:" .. LEFT, "keyboard:" .. RIGHT

local function framed(w) return Session.engine(w, { [58] = 29 }, true) end
local function plain(w) return Session.engine(w, { [58] = 29 }) end
local function refuse() return false end

--- Whether a trail holds a step that starts so.
local function has(trail, start)
	for _, step in ipairs(trail) do if step:sub(1, #start) == start then return true end end
	return false
end

--- The record of the last stop, as { reason, detail }.
local function ended(w)
	local stop = w.hook.last_stop()
	return stop and { stop.reason, stop.detail }
end

helpers.describe("ended capture: the reason it gives", function()

	helpers.it("names the step that was refused", function()
		Session.run({ managed = true }, function(w)
			w.refused.open[RIGHT_SLOT], w.keyboards = true, { LEFT, RIGHT }
			w.check()
			helpers.assert_eq(ended(w), { "capture_retired", "source reconciliation refused" })
		end)
		Session.run({}, function(w)
			w.on.inverse_table = function() return nil, "no map" end
			w.hook.refresh_capture("azerty", function() return true end, function() return true end)
			helpers.assert_eq(ended(w), { "capture_retired", "selected-map refresh refused" })
		end)
	end)

	helpers.it("gives none for a start that never ran", function()
		Session.run({ idle = true, managed = true, keyboards = { LEFT, RIGHT } }, function(w)
			w.refused.open[RIGHT_SLOT] = true
			helpers.assert_eq({ w.hook.start(w.start_options), w.hook.last_stop() }, { false, nil })
		end)
	end)

	helpers.it("keeps the owner's own stop, made while the keyboards moved", function()
		for _, warm in ipairs({ false, true }) do
			Session.run({ warm_reader = warm }, function(w)
				w.keyboards = { LEFT, RIGHT }
				w.on.open = function(open, path, slot)
					local opened = open(path, slot)
					w.hook.stop()
					return opened
				end
				helpers.assert_eq(w.check(), false)
				helpers.assert_eq(ended(w), { "owner_stop", "stopped by its owner" }, "warm " .. tostring(warm))
			end)
		end
	end)

	helpers.it("names what a wanted stop could not release", function()
		Session.run({}, function(w)
			w.type(LEFT, { 30, 1 })
			w.refused.emit["30:0"] = true
			w.hook.stop()
			helpers.assert_eq(ended(w), { "emergency_stop", "could not release virtual keys during stop: owned source retirement refused" })
		end)
		Session.run({ engine = framed }, function(w)
			w.on.ack_retirement = refuse
			w.hook.stop()
			helpers.assert_eq(ended(w), { "emergency_stop", "combination key retirement refused during stop" })
		end)
	end)

	helpers.it("names a modifier the layout would not let go", function()
		Session.run({ keyboards = { LEFT, RIGHT } }, function(w)
			w.type(LEFT, { 42, 1 })
			w.on.process = function(_, code) if code == 42 then return nil, nil, "keymap lost" end end
			w.on.read_event = function(_, slot)
				w.on.read_event = nil
				w.reader.close(slot)
				return nil, "fatal", "no such device"
			end
			w.hook.pump()
			helpers.assert_eq(ended(w), { "emergency_stop",
				"could not release keys from failed source: departed modifier capture refused: keymap lost" })
		end)
	end)

end)

helpers.describe("ended capture: the devices of the next one", function()

	helpers.it("are only the ones it opened", function()
		for _, reopened in ipairs({ LEFT, RIGHT }) do
			Session.run({ managed = true, engine = plain, start = { onPointerEvent = function() end }, pointers = { MOUSE } }, function(w)
				w.on.publish, w.keyboards = refuse, { LEFT, RIGHT }
				helpers.assert_eq(w.check(), false)
				w.on, w.keyboards, w.pointers = {}, { reopened }, {}
				w.happened()
				helpers.assert_eq(w.hook.start(w.start_options), true)
				local trail = w.happened()
				helpers.assert_eq({ has(trail, "retire "), has(trail, "close "), has(trail, "engine release") }, { false, false, false })
				helpers.assert_eq(w.check(), true)
				helpers.assert_eq(w.happened(), {}, "nothing of the old set is left to move")
			end)
		end
	end)

	helpers.it("hear a first touch as a landing", function()
		local kinds = {}
		local start = { onPointerEvent = function(kind) kinds[#kinds + 1] = kind end }
		Session.run({ managed = true, pointers = { MOUSE }, start = start }, function(w)
			local function touch(value)
				w.stamp = w.stamp + 1000
				w.queues[MOUSE] = { { type = 3, code = 0, value = value, timestamp_us = w.stamp } }
				w.hook.pump()
			end
			touch(5)
			w.on.publish, w.keyboards = refuse, { LEFT, RIGHT }
			w.check()
			w.on = {}
			w.hook.start(w.start_options)
			kinds = {}
			touch(9)
			helpers.assert_eq(kinds, { "contact" })
		end)
	end)

end)

helpers.describe("ended capture: an engine and an output that are not its own", function()

	helpers.it("does not retire an output the writer does not own", function()
		Session.run({ idle = true }, function(w)
			local retired = 0
			local broker = w.brokers.controlled()
			local retire = broker.retire
			broker.retire = function(...) retired = retired + 1; return retire(...) end
			w.start_options.outputBroker = broker
			helpers.assert_eq(w.hook.start(w.start_options), true)
			w.keyboards, w.on.reset_state = { RIGHT }, refuse
			helpers.assert_eq({ w.check(), retired }, { false, 0 })
		end)
	end)

	helpers.it("does not tell an engine that gave no rows that they were written", function()
		for label, answer in pairs({ ["it raised"] = function() error("controlled engine failure", 0) end, ["it gave none"] = function() return nil end }) do
			Session.run({ engine = framed }, function(w)
				w.output.retired, w.on.reset_state, w.on.release_all = true, refuse, answer
				w.keyboards = { RIGHT }
				helpers.assert_eq(w.check(), false)
				helpers.assert_eq(has(w.happened(), "engine ack"), false, label)
				w.on, w.output.retired = {}, false
			end)
		end
	end)

end)

--- Loses the first of two keyboards, whose CapsLock the engine holds.
local function lose_keyboard(w)
	w.type(LEFT, { 58, 1 })
	w.happened()
	w.on.read_event = function(_, slot)
		w.on.read_event = nil
		w.reader.close(slot)
		return nil, "fatal", "no such device"
	end
	w.hook.pump()
end

helpers.describe("lost keyboard: an engine changed while it lets its keys go", function()

	helpers.it("is not started again, and the capture waits for no keyboard", function()
		local cases = {
			["stopped as it released"] = { "release_all", function(w) w.hook.stop() end },
			["removed as it released"] = { "release_all", function(w) w.hook.set_remapper(nil) end },
			["stopped as it started"] = { "activate", function(w) w.hook.stop() end },
		}
		for label, case in pairs(cases) do
			Session.run({ keyboards = { LEFT, RIGHT }, engine = plain }, function(w)
				w.on[case[1]] = function(usual, ...)
					w.on[case[1]] = nil
					local answer = usual(...)
					case[2](w)
					return answer
				end
				lose_keyboard(w)
				local starts = 0
				for _, step in ipairs(w.happened()) do if step == "engine activate" then starts = starts + 1 end end
				helpers.assert_eq(starts, case[1] == "activate" and 1 or 0, label)
				helpers.assert_eq({ w.hook.isRunning(), w.hook.isRecovering() }, { false, false }, label)
			end)
		end
	end)

	helpers.it("is refused when the capture ended as its new right was taken", function()
		Session.run({ keyboards = { LEFT, RIGHT }, engine = framed }, function(w)
			w.on.capture_input_owner = function(capture, engine)
				w.on.capture_input_owner = nil
				w.hook.stop()
				return capture(engine)
			end
			lose_keyboard(w)
			helpers.assert_eq({ w.hook.isRunning(), w.hook.isRecovering() }, { false, false })
		end)
	end)

end)

helpers.describe("lost keyboard: the engine's keys on the ones that stay", function()

	helpers.it("are swallowed up to their release, and owe nothing when that keyboard leaves too", function()
		Session.run({ keyboards = { LEFT, RIGHT, "/dev/input/event3" }, engine = plain }, function(w)
			w.type(RIGHT, { 58, 1 })
			lose_keyboard(w)
			w.happened()
			w.type(RIGHT, { 58, 2 })
			helpers.assert_eq(w.happened(), {}, "its repeat is swallowed at once")
			w.keyboards = { RIGHT, "/dev/input/event3" }
			helpers.assert_eq(w.check(), true)
			w.happened()
			w.type(RIGHT, { 58, 2 })
			helpers.assert_eq(w.happened(), {}, "its repeat neither types nor reaches the new engine state")
			w.keyboards = { "/dev/input/event3" }
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq(has(w.happened(), "engine release"), false)
		end)
	end)

end)

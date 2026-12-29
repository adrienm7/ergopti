--- tests/unit/platform/input/keyboard_hook/lifecycle/test_restart_and_loss.lua

--- ==============================================================================
--- MODULE: What A Restart, A Loss Or A New Keyboard Leaves Behind
--- DESCRIPTION:
--- The keys held on a kept keyboard still count for the engine once another one
--- is plugged in. A capture that was refused reports no start it never made, and one
--- that lost its keyboard or its engine lets the next one run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local assert_eq = helpers.assert_eq
local LEFT, RIGHT, MOUSE, THIRD = "/dev/input/event1", "/dev/input/event2", "/dev/input/event3", "/dev/input/event4"
local A, B, CTRL = 30, 48, 29
local SYN_DROPPED, SYN_REPORT = 3, 0

local function yes() return true end

--- Tells the hook that the queue of a keyboard lost events, then that it is whole.
local function lose_events(w, path)
	for _, code in ipairs({ SYN_DROPPED, SYN_REPORT }) do
		w.stamp = w.stamp + 1000
		w.queues[path] = w.queues[path] or {}
		table.insert(w.queues[path], { type = 0, code = code, value = 0, timestamp_us = w.stamp })
	end
	w.hook.pump()
end

helpers.describe("keyboard hook: keys held while a keyboard is plugged in", function()
	helpers.it("are still counted down for the engine, whatever key moves next", function()
		local seen
		Session.run({ engine = function(w)
			local engine = Session.engine(w, {})
			engine.process = function(_, code, value, _, receipt)
				if code == B then seen[value] = receipt.physical_down end
				return nil
			end
			return engine
		end }, function(w)
			seen = {}
			w.type(LEFT, { A, 1 })
			w.keyboards = { LEFT, RIGHT }
			assert_eq(w.check(), true)
			w.type(LEFT, { B, 1 }, { B, 0 })
			assert_eq(seen, { [1] = { [A] = true, [B] = true }, [0] = { [A] = true } })
		end)
	end)
end)

helpers.describe("keyboard hook: a recovery from lost events", function()
	helpers.it("is still possible after a keymap change on a reader that lends no lease", function()
		Session.run({ idle = true }, function(w)
			w.refused.lease["keyboard:" .. LEFT] = true
			assert_eq(w.hook.start(w.start_options), true)
			assert_eq(w.hook.refresh_capture("azerty", function()
				w.hook.set_layout("azerty")
				w.map = w.map + 1
				return true
			end, yes), true)
			lose_events(w, LEFT)
			assert_eq(w.hook.isRunning(), true)
		end)
	end)
end)

helpers.describe("keyboard hook: a managed capture", function()
	helpers.it("ends when a function of its reader is replaced", function()
		Session.run({ managed = true }, function(w)
			assert_eq(w.check(), true)
			local grab = w.reader.grab
			w.reader.grab = function(...) return grab(...) end
			assert_eq({ w.check(), w.hook.isRunning() }, { false, false })
		end)
	end)

	helpers.it("that a mouse refuses never says that it started", function()
		for _, refusal in ipairs({ "open", "lease" }) do
			Session.run({ managed = true, idle = true, pointers = { MOUSE }, start = { onClick = yes } }, function(w)
				w.refused[refusal]["pointer:" .. MOUSE] = true
				assert_eq({ w.hook.start(w.start_options), w.hook.isRunning(), w.hook.last_stop() }, { false, false }, refusal)
				assert_eq(w.lines("success"), 0, refusal)
			end)
		end
	end)

	helpers.it("publishes no keymap that changed again while its locks were read", function()
		Session.run({ managed = true }, function(w)
			w.happened()
			local applied = w.hook.refresh_capture("azerty", function()
				w.hook.set_layout("azerty")
				w.map = w.map + 1
				w.on.active_leds = function(modelled, ...) w.map = w.map + 1; return modelled(...) end
				return true
			end, yes)
			local published = 0
			for _, step in ipairs(w.happened()) do if step == "publish" then published = published + 1 end end
			assert_eq({ applied, published }, { false, 0 })
		end)
	end)
end)

helpers.describe("keyboard hook: started again while it waits for a keyboard", function()
	helpers.it("captures the keyboard it finds and waits no longer", function()
		for _, managed in ipairs({ false, true }) do
			Session.run({ managed = managed }, function(w)
				w.reader.close("keyboard:" .. LEFT)
				w.hook.pump()
				assert_eq({ w.hook.isRunning(), w.hook.isRecovering() }, { false, true })
				assert_eq(w.hook.start(w.start_options), true, "managed " .. tostring(managed))
				assert_eq({ w.hook.isRunning(), w.hook.isRecovering() }, { true, false })
				w.happened()
				w.type(LEFT, { CTRL, 1 })
				assert_eq(w.hook.held_modifiers(), { ctrl = true })
			end)
		end
	end)
end)

helpers.describe("keyboard hook: ended, and started again from inside the end", function()
	helpers.it("leaves the new capture alone when the engine did not settle", function()
		local settled = false
		Session.run({ engine = function(w) return Session.engine(w, { [A] = B }, true) end }, function(w)
			w.on.ack_retirement = function()
				if settled then return true end
				settled = true
				w.hook.emergency_stop("ended by the engine")
				assert(w.hook.start(w.start_options), "the engine starts another capture")
				return false
			end
			assert_eq({ w.hook.stop(), w.hook.isRunning() }, { false, true })
		end)
	end)

	helpers.it("retires nothing of the output that the new capture writes to", function()
		Session.run({ engine = function(w) return Session.engine(w, { [A] = B }) end }, function(w)
			local restarted = false
			w.on.release_all = function(modelled, ...)
				if not restarted then
					restarted = true
					w.hook.emergency_stop("ended by the engine")
					assert(w.hook.start(w.start_options), "the engine starts another capture")
					w.on.has_debt = function() return true end
					w.happened()
				end
				return modelled(...)
			end
			assert_eq({ w.hook.emergency_stop("the output failed"), w.hook.isRunning() }, { false, true })
			for _, step in ipairs(w.happened()) do assert_eq(step ~= "retire output", true) end
		end)
	end)

	helpers.it("says that it ended nothing when the output's own end started another", function()
		for name, owed in pairs({ ["a key it cannot lift"] = false, ["a debt it already had"] = true }) do
			Session.run({}, function(w)
				w.type(LEFT, { A, 1 })
				w.refused.emit["30:0"] = true
				if owed then w.on.has_debt = function() return true end end
				w.on.retire_output = function(modelled)
					w.on.retire_output, w.on.has_debt = nil, nil
					w.hook.emergency_stop("ended by the output")
					assert(w.hook.start(w.start_options), "the output's end starts another capture")
					return modelled()
				end
				assert_eq({ w.hook.emergency_stop("the output failed"), w.hook.isRunning() }, { false, true }, name)
			end)
		end
	end)
end)

helpers.describe("keyboard hook: keyboards let go of behind its back while it looks for new ones", function()
	helpers.it("end the capture rather than being read without their grab", function()
		local found = { ["another keyboard"] = { { LEFT, RIGHT, THIRD }, {} }, ["only a mouse"] = { {}, { MOUSE } } }
		for name, devices in pairs(found) do
			Session.run({ keyboards = { LEFT, RIGHT }, start = { onClick = yes } }, function(w)
				assert_eq(w.reader.ungrab("keyboard:" .. RIGHT), true)
				w.keyboards, w.pointers = devices[1], devices[2]
				w.finder.find_devices = function()
					w.reader.ungrab("keyboard:" .. LEFT)
					return w.keyboards, w.pointers
				end
				assert_eq({ w.check(), w.hook.isRunning() }, { false, false }, name)
			end)
		end
	end)
end)

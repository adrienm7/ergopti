--- tests/unit/platform/input/keyboard_hook/lifecycle/test_held_while_another_loses.lua

--- ==============================================================================
--- MODULE: A Key Held While Another Keyboard Loses Events
--- DESCRIPTION:
--- A second keyboard is plugged in while a key is held on the first one, then the
--- kernel drops events of the second. The held key stays down, a held Shift still
--- counts, and the first keyboard is asked nothing about a key typed as usual. A key
--- let go meanwhile is not put down again.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local assert_eq = helpers.assert_eq
local LEFT, RIGHT = "/dev/input/event1", "/dev/input/event2"
local A, SHIFT = 30, 42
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

helpers.describe("keyboard hook: a second keyboard that is plugged in, then loses events", function()
	--- Holds a key on the first keyboard through both, on a reader that lends no lease.
	--- @param plugged function|nil Runs just before the second one is found, and is undone after.
	local function through_both(options, key, check, plugged)
		options.idle = true
		Session.run(options, function(w)
			w.refused.lease["keyboard:" .. LEFT] = true
			assert_eq(w.hook.start(w.start_options), true)
			w.held[LEFT] = { [key] = true }
			w.type(LEFT, { key, 1 })
			w.keyboards = { LEFT, RIGHT }
			if plugged then plugged(w) end
			assert_eq(w.check(), true)
			w.on.pressed_keys = nil
			w.happened()
			lose_events(w, RIGHT)
			check(w)
		end)
	end

	helpers.it("leaves down the key held on the first one", function()
		through_both({}, A, function(w)
			assert_eq(w.hook.held_forwarded_keys(), { A })
			for _, step in ipairs(w.happened()) do assert_eq(step ~= "emit 30:0", true, "the key does not go up under the finger") end
		end)
	end)

	helpers.it("asks the first one nothing about a key that was typed as usual", function()
		local asked = 0
		through_both({ start = { onChar = yes } }, A, function(w) assert_eq({ asked, w.lines("warn") }, { 0, 0 }) end, function(w)
			w.on.pressed_keys = function() asked = asked + 1; return nil, "not readable" end
		end)
	end)

	helpers.it("still counts the Shift held on the first one, with and without the grab", function()
		for _, observe in ipairs({ false, true }) do
			local typed = {}
			through_both({ observe = observe, start = { onChar = function(char) typed[#typed + 1] = char end } }, SHIFT, function(w)
				w.type(LEFT, { A, 1 })
				assert_eq(typed, { "A" }, "observing " .. tostring(observe))
			end)
		end
	end)

	helpers.it("puts nothing down for a taken key that was let go meanwhile", function()
		through_both({ start = { onConsume = yes } }, A, function(w)
			for _, step in ipairs(w.happened()) do assert_eq(step ~= "emit 30:1", true, "a key nobody holds stays up") end
		end, function(w) w.held[LEFT] = {} end)
	end)
end)

--- tests/unit/hotstrings/engine/expander/tap_events/test_callback_failure.lua

--- ==============================================================================
--- MODULE: Keymap Callback Failure
--- DESCRIPTION:
--- What a physical key becomes when the key-down callback fails: it reaches the
--- application unless the serializer already owns it, the failure is logged
--- and counted, a disabled tap is re-armed and the typed text forgotten, and a
--- one-shot Shift that cannot settle fails the callback.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapWorld = require("tests.support.hotstrings.worlds.tap_world")

local FAILURE = "Keyboard interception failure"

--- A key whose modifiers cannot be read, so the callback raises.
local function broken_key(w)
	local event = w.event({ chars = "a" })
	event.getFlags = function() error("flags refused") end
	return event
end

local function integrity(w) return w.spy("core.logger.engine.keystroke_integrity", "note") end

helpers.describe("keymap callback failure", function()
	helpers.it("passes a physical key through, logged and counted as an error", function()
		local w = TapWorld.new()
		local notes = integrity(w)
		helpers.assert_eq((w.tap.fn(broken_key(w))), false)
		helpers.assert_true(w.logged(FAILURE))
		helpers.assert_eq(notes[1][1], "error")
		w.restore()
	end)

	helpers.it("still consumes Ergopti's own loopback", function()
		local w = TapWorld.new()
		w.classify(function() return { loopback = true }, "owned" end)
		helpers.assert_eq((w.tap.fn(broken_key(w))), true)
		w.restore()
	end)

	for _, broken in ipairs({ "leave_callback", "body" }) do
		helpers.it("consumes the key the serializer already owns when the " .. broken .. " fails", function()
			local w = TapWorld.new()
			local Synthetic = w.module("platform.input.synthetic_input")
			local abort = Synthetic.abort_callback
			Synthetic.abort_callback = function()
				abort()
				return true, true
			end
			if broken == "leave_callback" then
				Synthetic.leave_callback = function() error("handoff refused") end
				helpers.assert_eq((w.send({ chars = "a" })), true)
				helpers.assert_true(w.logged("handoff refused"), "the failure names its cause")
			else
				helpers.assert_eq((w.tap.fn(broken_key(w))), true)
			end
			w.restore()
		end)
	end

	for _, case in ipairs({
		{ label = "a consumed key", keys = { "x", "y" }, expected = { "passed", "consumed" } },
	}) do
		helpers.it("counts a passed key apart from " .. case.label, function()
			local w = TapWorld.new()
			w.add("xy", "done", { auto_expand = true })
			local notes = integrity(w)
			for _, key in ipairs(case.keys) do w.press(key) end
			helpers.assert_eq(notes[1][1], case.expected[1])
			helpers.assert_eq(notes[2][1], case.expected[2])
			w.restore()
		end)
	end
end)

helpers.describe("keymap one-shot Shift settlement failure", function()
	helpers.it("passes the key through and logs why", function()
		local w = TapWorld.new()
		local shift = w.start()
		local notes = integrity(w)
		shift.finish = function() error("settlement refused") end
		helpers.assert_eq((w.send({ chars = "a" })), false, "an unsettled hold never swallows the key")
		helpers.assert_true(w.logged("settlement refused"))
		helpers.assert_eq(notes[1][1], "error")
		w.restore()
	end)
end)

helpers.describe("keymap tap found disabled after a failure", function()
	--- Fails one key with the native tap answering as `native` says.
	local function fail_with(native)
		local w = TapWorld.new()
		w.type("ab")
		local event = broken_key(w)
		native(w.tap)
		w.tap.fn(event)
		return w
	end

	helpers.it("re-arms it, says so and forgets the typed text", function()
		local starts = 0
		local w = fail_with(function(tap)
			local start = tap.start
			tap.isEnabled = function() return starts > 0 end
			tap.start = function(self) starts = starts + 1; return start(self) end
		end)
		helpers.assert_eq(starts, 1)
		helpers.assert_true(w.logged("Event tap disabled after error — re-enabling."))
		helpers.assert_eq(w.buffer(), "", "keys may have been missed")
		w.restore()
	end)

	helpers.it("names the keyDown tap when its state and restart cannot be trusted", function()
		local w = fail_with(function(tap)
			tap.isEnabled = function() error("probe refused") end
		end)
		helpers.assert_true(w.logged("Keymap keyDown eventtap state probe failed"))
		for _, line in ipairs(w.logs) do
			if line:find("state probe failed", 1, true) then
				helpers.assert_contains(line, "keyDown", "both probes name the tap")
			end
		end
		w.restore()
		w = fail_with(function(tap)
			tap.isEnabled = function() return false end
			tap.start = function() error("start refused") end
		end)
		helpers.assert_true(w.logged("Keymap keyDown eventtap start failed"))
		w.restore()
	end)
end)

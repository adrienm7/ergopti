--- tests/unit/hotstrings/engine/expander/tap_events/test_retired_engine.lua

--- ==============================================================================
--- MODULE: Keymap Tap Outside Ordinary Typing
--- DESCRIPTION:
--- A tap left installed after the engine stopped consumes only Ergopti's own
--- control keys; a selftest key outside the field run's window reaches no
--- application; a collector that cannot open passes the key through; and
--- Ergopti's own echo leaves a pending programmable capture alive.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapWorld = require("tests.support.hotstrings.worlds.tap_world")

local F20, LETTER = 90, 0

local function answer(w, provenance, status)
	w.classify(function() return provenance, status end)
end

local CONTROL_CASES = {
	{ label = "a loopback", provenance = { loopback = true }, status = "owned", consumed = true },
	{ label = "a stale loopback", provenance = { stale_loopback = true }, status = "owned", consumed = true },
	{ label = "a selftest key", provenance = { selftest = true }, status = "owned", consumed = true },
	{ label = "Ergopti's ordinary output", provenance = {}, status = "owned", consumed = false },
	{ label = "a Karabiner sentinel", status = "foreign", keycode = F20, consumed = true },
	{ label = "an ordinary physical key", status = "foreign", keycode = LETTER, consumed = false },
	{ label = "an unreadable key on the sentinel code", status = "unreadable", keycode = F20, consumed = false },
}

helpers.describe("keymap tap after the engine stopped", function()
	local function stopped()
		local w = TapWorld.new()
		w.start()
		assert(w.keymap.stop() == true, "the engine must stop over the stub")
		return w
	end

	for _, case in ipairs(CONTROL_CASES) do
		helpers.it((case.consumed and "consumes " or "passes ") .. case.label, function()
			local w = stopped()
			answer(w, case.provenance, case.status)
			local slow = w.spy("metrics.engine.perf.hotpath_profiler", "log_if_slow")
			local consumed = w.send({ chars = "a", keycode = case.keycode })
			helpers.assert_eq(consumed, case.consumed)
			helpers.assert_eq(slow[1] and slow[1][1], "keydown")
			w.restore()
		end)
	end

	helpers.it("counts no key health and never reads a read failure as a key code", function()
		local w = stopped()
		local notes = w.spy("core.logger.engine.key_event_health", "note")
		local event = w.event({ chars = "a" })
		event.getKeyCode = function() error(F20) end
		helpers.assert_eq((w.tap.fn(event)), false)
		w.send({ chars = "a" })
		helpers.assert_eq(#notes, 0)
		w.restore()
	end)
end)

helpers.describe("keymap tap keys that are not typing", function()
	helpers.it("consumes a selftest key outside the field run's window", function()
		local w = TapWorld.new()
		answer(w, { selftest = true }, "owned")
		w.module("hotstrings.engine.expander.selftest_gate").admits = function() return false end
		local slow = w.spy("metrics.engine.perf.hotpath_profiler", "log_if_slow")
		helpers.assert_eq((w.send({ chars = "a" })), true)
		helpers.assert_eq(slow[1] and slow[1][1], "keydown")
		w.restore()
	end)

	helpers.it("types an admitted selftest key without counting it as a physical press", function()
		local w = TapWorld.new()
		answer(w, { selftest = true }, "owned")
		w.module("hotstrings.engine.expander.selftest_gate").admits = function() return true end
		local notes = w.spy("core.logger.engine.keystroke_integrity", "note")
		helpers.assert_eq((w.send({ chars = "a" })), false)
		helpers.assert_eq(#notes, 0)
		w.classify(nil)
		helpers.assert_eq(w.buffer(), " a")
		w.restore()
	end)

	for _, case in ipairs({
		{ label = "a loopback", provenance = { loopback = true }, status = "owned", consumed = true },
		{ label = "a stale loopback", provenance = { stale_loopback = true }, status = "owned", consumed = true },
		{ label = "Ergopti's ordinary output", provenance = {}, status = "owned", consumed = false },
		{ label = "a physical key", status = "foreign", consumed = false },
	}) do
		-- A live stale loopback is consumed before the collector is asked for.
		helpers.it("answers " .. case.label .. " without a collector", function()
			local w = TapWorld.new()
			local older = { "older" }
			w.classify(function() return case.provenance, case.status, { events = older } end)
			w.module("platform.input.synthetic_input").enter_callback = function() error("no collector") end
			local slow = w.spy("metrics.engine.perf.hotpath_profiler", "log_if_slow")
			local consumed, events = w.send({ chars = "a" })
			helpers.assert_eq(consumed, case.consumed)
			helpers.assert_eq(events, older)
			helpers.assert_eq(slow[1] and slow[1][1], "keydown")
			helpers.assert_true(w.logged("Synthetic callback collector failed to start"))
			w.restore()
		end)
	end

	helpers.it("keeps a programmable capture when Ergopti's own echo arrives", function()
		local w = TapWorld.new()
		local Utils = w.module("hotstrings.engine.expander.utils")
		Utils.capture_text_destination = function() return { pid = 1 } end
		Utils.owns_text_destination = function() return true end
		w.start()
		w.type("zz")
		local capture = w.keymap.capture_user_hotstring({ suffix = "zz" })
		helpers.assert_not_nil(capture, "the typed suffix must be capturable")
		answer(w, {}, "owned")
		w.send({ chars = "a" })
		helpers.assert_true(w.keymap.owns_user_hotstring(capture))
		answer(w, nil, "foreign")
		w.send({ chars = "" })
		helpers.assert_eq(w.keymap.owns_user_hotstring(capture), false, "a physical key ends the capture")
		w.restore()
	end)
end)

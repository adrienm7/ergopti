--- tests/unit/hotstrings/engine/expander/tap_typing/test_latency_sampling.lua

--- ==============================================================================
--- MODULE: Keymap Latency Sampling
--- DESCRIPTION:
--- The console controls of the key-down latency sampling: switching it on and
--- off, one sample per keystroke in the keymap_keydown bucket, the summary
--- lines and the reset. A keystroke typed while sampling is off records nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapWorld = require("tests.support.hotstrings.worlds.tap_world")

local BUCKET = "keymap_keydown"

local function world()
	local w = TapWorld.new()
	w.keymap.perf_enable(false)
	w.keymap.perf_reset()
	return w
end

local function samples(w)
	local report = w.keymap.perf_report(BUCKET)
	return report and report.count or 0
end

helpers.describe("keymap latency sampling", function()
	helpers.it("records one sample per keystroke only while it is on", function()
		local w = world()
		w.type("ab")
		helpers.assert_eq(samples(w), 0)
		w.forget_logs()
		w.keymap.perf_enable(true)
		helpers.assert_true(w.keymap.perf_is_enabled())
		helpers.assert_true(w.logged("Perf sampling enabled."))
		w.type("abc")
		helpers.assert_eq(samples(w), 3)
		w.forget_logs()
		w.keymap.perf_enable(false)
		helpers.assert_true(w.logged("Perf sampling disabled."))
		w.type("d")
		helpers.assert_eq(samples(w), 3)
		w.restore()
	end)

	helpers.it("starts with the next keystroke when switched on during one", function()
		local w = world()
		w.keymap.register_interceptor(function() w.keymap.perf_enable(true) end)
		helpers.assert_eq(w.press("a"), false, "the key that switched it on still reaches the application")
		helpers.assert_eq(samples(w), 0)
		w.press("b")
		helpers.assert_eq(samples(w), 1)
		w.restore()
	end)

	helpers.it("logs a summary line per bucket and forgets the samples on reset", function()
		local w = world()
		w.keymap.perf_enable(true)
		w.type("ab")
		w.keymap.perf_report_all()
		helpers.assert_true(w.logged("info: [" .. BUCKET .. "] n=2 "), "the summary names the bucket")
		w.keymap.perf_reset(BUCKET)
		helpers.assert_true(w.logged("Perf bucket reset: " .. BUCKET .. "."))
		helpers.assert_nil(w.keymap.perf_report(BUCKET))
		w.keymap.perf_reset()
		helpers.assert_true(w.logged("Perf bucket reset: <all>."))
		w.restore()
	end)
end)

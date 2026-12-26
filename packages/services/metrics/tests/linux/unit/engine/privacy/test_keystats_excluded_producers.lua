--- tests/unit/metrics/engine/privacy/test_keystats_excluded_producers.lua

--- ==============================================================================
--- MODULE: Keystats Excluded Producers (Linux)
--- DESCRIPTION:
--- Every recording entry point of the collector, run under every reason for not
--- recording: metrics off, the driver paused, a password field reported by name
--- or by the accessibility tree, a private window. Nothing may reach the store,
--- and nothing typed while excluded may be rebuilt once recording resumes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")

local APP = "editor"

--- One call of every producer that takes the collector's own gate. Each leaves
--- the marker « zq » in whatever text it carries.
local PRODUCERS = {
	{ "a typed key", function(w) w.kl.on_keydown("z", w.advance(50), APP, 30) end },
	{ "a Backspace", function(w) w.kl.record_correction(APP, w.advance(50)) end },
	{ "a key that types nothing", function(w) w.kl.record_marker(APP, "[ESC]", w.advance(50), 1) end },
	{ "an application key", function(w) w.kl.record_app_key(APP, "z", w.advance(50)) end },
	{ "a physical key", function(w) w.kl.record_physical_key(APP, 30, w.advance(50)) end },
	{ "a suggestion", function(w) w.kl.record_suggestion(APP, "hotstring", w.advance(50)) end },
	{ "an expansion", function(w) w.kl.record_hotstring(APP, "zq", "zq secret", w.advance(50), "autocorrect", 2) end },
	{ "a shortcut", function(w) w.kl.record_shortcut(APP, "zq_action", w.advance(50)) end },
	{ "a prediction event", function(w) w.kl.record_llm_event(APP, "accepted", { prediction = "zq secret" }) end },
	{ "a connectivity change", function(w) w.kl.record_network_event("vpn_connected", { adapter = "zq" }) end },
	{ "a window move", function(w) w.kl.record_topology_event("window_move", { from_x = 1, to_x = 2 }) end },
	{ "a screen recording", function(w) w.kl.record_topology_event("screen_recording_start", { exe = "zq" }) end },
	{ "a copy", function(w) w.kl.record_clipboard_chord(APP, "copy", w.advance(50)) end },
	{ "a paste", function(w) w.kl.record_clipboard_chord(APP, "paste", w.advance(50)) end },
	{ "a generated output", function(w) w.kl.record_synthetic_output(APP, "zq secret", "llm", w.advance(50), 1, 3) end },
	{ "a key hold", function(w) w.kl.record_hold(APP, 30, 400) end },
	{ "a media key", function(w)
		helpers.assert_eq(w.kl.record_media_press(APP, 164, "64"), false, "the media press says it was not recorded")
	end },
	{ "a window title", function(w) w.kl.set_window_title(APP, "zq secret title", w.advance(50)) end },
	{ "a focus change", function(w)
		w.kl.on_app_focus(APP, w.advance(50))
		w.kl.on_app_focus("other", w.advance(5000))
	end },
}

--- Each reason for recording nothing, and how it is lifted.
local REASONS = {
	{ "metrics are off",
		function(kl) kl.set_enabled(false) end,
		function(kl) kl.set_enabled(true) end },
	{ "the driver is paused",
		function(kl) kl.set_script_paused(true) end,
		function(kl) kl.set_script_paused(false) end },
	{ "a password application is in front",
		function(kl) kl.suppress() end,
		function(kl) kl.unsuppress() end },
	{ "the focused field is secure",
		function(kl) kl.set_secure_field(true, true) end,
		function(kl) kl.set_secure_field(false, true) end },
	{ "the window is private",
		function(kl) kl.set_private_window(true) end,
		function(kl) kl.set_private_window(false) end },
}

helpers.describe("keystats records nothing while it must not", function()
	for _, reason in ipairs(REASONS) do
		local name, enter, leave = reason[1], reason[2], reason[3]
		World.it("takes nothing from any producer while " .. name, function(w)
			enter(w.kl)
			for _, producer in ipairs(PRODUCERS) do producer[2](w) end
			helpers.assert_eq(w.kl._pending_buffer_count_for_test(), 0, "nothing waits in memory")
			w.kl.flush()
			helpers.assert_eq(#w.committed, 0, "nothing is written while " .. name)
			leave(w.kl)
			w.kl.flush()
			helpers.assert_eq(#w.committed, 0, "and nothing of it is written afterwards")
			helpers.assert_eq(w.kl.get_session_stats().keystrokes, 0)
		end)

		World.it("joins neither a delay nor a sequence across a span in which " .. name, function(w)
			w.kl.on_keydown("a", w.advance(100), APP)
			enter(w.kl)
			w.kl.on_keydown("z", w.advance(100), APP)
			leave(w.kl)
			w.kl.on_keydown("b", w.advance(100), APP)
			w.kl.flush()
			helpers.assert_eq(w.texts(), { "a", "b" }, "the hidden span starts a new row")
			helpers.assert_true(w.raw("typing")[2].events_json:find('[["b",0,', 1, true) ~= nil,
				"no delay is measured across the hidden span: " .. w.raw("typing")[2].events_json)
			helpers.assert_nil(w.ngrams(APP, "ngram_bigrams").ab, "no sequence spans hidden keys")
			helpers.assert_nil(w.ngrams(APP, "ngram_chars").z)
			helpers.assert_eq(w.app_day(APP).chars, 2)
			helpers.assert_eq(w.app_day(APP).time_ms, 0, "the hidden span is no typing time")
		end)

		World.it("credits no application or window time spent while " .. name, function(w)
			w.kl.set_window_title(APP, "Notes", w.advance(0))
			w.kl.on_app_focus(APP, w.now)
			w.advance(1000)
			enter(w.kl)
			w.advance(60000)
			leave(w.kl)
			w.advance(1000)
			w.kl.flush()
			local totals = w.app_day(APP)
			helpers.assert_true((totals.app_time_ms or 0) <= 1000,
				"at most the second before the exclusion, got " .. tostring(totals.app_time_ms))
			for _, args in ipairs(w.upserts("title")) do
				helpers.assert_true(args[1].ms <= 1000, "title credited " .. tostring(args[1].ms))
			end
			helpers.assert_eq(#w.raw("switches"), 0)
		end)
	end

	World.it("records in a secure field or a private window once the user turns that filter off", function(w)
		helpers.assert_true(w.kl.set_secure_filter_enabled(false))
		w.kl.set_secure_field(true, true)
		w.kl.on_keydown("s", w.advance(100), APP)
		w.kl.set_secure_field(false, true)
		helpers.assert_true(w.kl.set_private_filter_enabled(false))
		w.kl.set_private_window(true)
		w.kl.on_keydown("p", w.advance(100), APP)
		w.kl.flush()
		helpers.assert_eq(table.concat(w.texts()), "sp")
		helpers.assert_eq(w.app_day(APP).chars, 2)
	end)

	World.it("stops recording the moment a filter is turned back on over an open window", function(w)
		w.kl.set_private_filter_enabled(false)
		w.kl.set_private_window(true)
		w.kl.on_app_focus(APP, w.advance(100))
		w.advance(500)
		helpers.assert_true(w.kl.set_private_filter_enabled(true))
		w.kl.on_keydown("z", w.advance(100), APP)
		w.advance(5000)
		w.kl.flush()
		helpers.assert_eq(#w.raw("typing"), 0)
		helpers.assert_eq(w.app_day(APP).app_time_ms or 0, 0, "the interval open before the filter is dropped")
	end)
end)

helpers.describe("keystats records nothing while it must not (2)", function()
	World.it("answers whether it is collecting from consent and pause alone", function(w)
		helpers.assert_true(w.kl.is_collecting())
		w.kl.set_private_window(true)
		w.kl.set_secure_field(true, true)
		helpers.assert_true(w.kl.is_collecting(), "a private window does not turn collection off")
		w.kl.set_script_paused(true)
		helpers.assert_eq(w.kl.is_collecting(), false)
		w.kl.set_script_paused(false)
		w.kl.suppress()
		helpers.assert_eq(w.kl.is_collecting(), false)
		w.kl.unsuppress()
		w.kl.set_enabled(false)
		helpers.assert_eq(w.kl.is_collecting(), false)
		helpers.assert_eq(w.kl.is_enabled(), false)
	end)

	World.it("reports the privacy state it is in", function(w)
		w.kl.set_private_window(true)
		local state = w.kl.get_privacy_state()
		helpers.assert_eq(state.enabled, true)
		helpers.assert_eq(state.storage_blocked, false)
		helpers.assert_eq(state.private_window, true)
		helpers.assert_eq(state.secure_field, false)
		helpers.assert_eq(state.suppressed, false)
		helpers.assert_eq(state.private_filter_enabled, true)
		helpers.assert_eq(state.secure_filter_enabled, true)
		helpers.assert_eq(state.system_auth_filter_enabled, true)
		w.kl.suppress()
		w.kl.set_private_window(false)
		w.kl.set_secure_field(true)
		state = w.kl.get_privacy_state()
		helpers.assert_eq(state.suppressed, true)
		helpers.assert_eq(state.private_window, false)
		helpers.assert_eq(state.secure_field, true)
		helpers.assert_eq(w.kl.is_suppressed(), true)
		w.kl.unsuppress()
		helpers.assert_eq(w.kl.is_suppressed(), false)
		helpers.assert_eq(w.kl.export_session().suppressed, false)
	end)

	World.it("treats only the value true as a private window or a secure field", function(w)
		w.kl.set_private_window("yes")
		w.kl.set_secure_field(1)
		w.kl.on_keydown("a", w.advance(100), APP)
		w.kl.flush()
		helpers.assert_eq(w.texts(), { "a" })
	end)

	World.it("refuses a pause state that is not a boolean", function(w)
		helpers.assert_eq(pcall(w.kl.set_script_paused, nil), false)
		helpers.assert_eq(pcall(w.kl.set_script_paused, 1), false)
		helpers.assert_true(w.kl.is_collecting(), "a refused call changes nothing")
	end)
end)

--- tests/unit/hotstrings/engine/expander/typing/test_settings_reports.lua

--- ==============================================================================
--- MODULE: Keymap Settings Reports
--- DESCRIPTION:
--- What each keymap setting says when it applies a value or refuses one, and
--- what a refusal leaves unchanged.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

--- Calls a setter and answers its result with the lines it logged at `level`.
local function report(w, level, text, call)
	w.clear()
	local result = call()
	return result, w.logged(level, text)
end

helpers.describe("keymap boolean and numeric setting reports", function()
	local CASES = {
		{ "set_idle_reset_seconds", 2, -1, "Idle reset: 2s.", "Idle reset refused: '-1'" },
		{ "set_cascade_max_arrows", 4, 0, "Cascade arrows: 4.", "Cascade arrow count refused: '0'" },
		{ "set_click_resets_word", false, "no", "Click starts a new word: false.", "Click reset refused: 'no'" },
		{ "set_backspace_restore_enabled", true, 1, "Backspace restore: true.", "Backspace restore refused: '1'" },
		{ "set_arrow_resets_word", false, "x", "Arrow starts a new word: false.", "Arrow reset refused: 'x'" },
		{ "set_shortcut_resets_word", false, "x", "Shortcut starts a new word: false.",
			"Shortcut reset refused: 'x'" },
		{ "set_tap_hold_resets_word", false, "x", "Tap-hold command starts a new word: false.",
			"Tap-hold reset refused: 'x'" },
	}

	it("names the value it applied and the value it refused", function()
		World.with(function(w)
			for _, case in ipairs(CASES) do
				local name, good, bad, applied, refused = table.unpack(case)
				local ok, lines = report(w, "debug", applied, function() return w.keymap[name](good) end)
				helpers.assert_eq({ ok, lines }, { true, 1 }, name)
				ok, lines = report(w, "error", refused, function() return w.keymap[name](bad) end)
				helpers.assert_eq({ ok, lines }, { false, 1 }, name .. " refusal")
			end
		end)
	end)

	it("seeds the space after a magic-key expansion from its default when it loads", function()
		World.with(function(w)
			helpers.assert_eq(w.keymap.is_magic_key_space_enabled(), w.keymap.DEFAULT_STATE.magic_key_space_enabled)
			helpers.assert_eq(w.logged("debug", "Space after a magic-key expansion: "
				.. tostring(w.keymap.DEFAULT_STATE.magic_key_space_enabled) .. "."), 1)
		end)
	end)

	it("keeps the undo record while the restore stays on", function()
		World.with(function(w)
			local record = {}
			w.state.undoable = record
			w.keymap.set_backspace_restore_enabled(true)
			helpers.assert_eq(w.state.undoable == record, true)
			w.keymap.set_backspace_restore_enabled(false)
			helpers.assert_eq(w.state.undoable, nil)
		end)
	end)

	it("reports the restore window it applied or refused", function()
		World.with(function(w)
			local window = w.keymap.get_backspace_restore_window_ms()
			local ok, lines = report(w, "debug", "Backspace restore window: " .. window .. " ms.", function()
				return w.keymap.set_backspace_restore_window_ms(window)
			end)
			helpers.assert_eq({ ok, lines }, { true, 1 })
			ok, lines = report(w, "error", "Backspace restore window refused: 'x'", function()
				return w.keymap.set_backspace_restore_window_ms("x")
			end)
			helpers.assert_eq({ ok, lines }, { false, 1 })
		end)
	end)
end)

helpers.describe("keymap base delay reports", function()
	it("reports each way a base delay can be refused", function()
		World.with(function(w)
			local previous = w.keymap.get_base_delay()
			local ok, lines = report(w, "error", "Base delay 'x' refused", function()
				return w.keymap.set_base_delay("x")
			end)
			helpers.assert_eq({ ok, lines, w.keymap.get_base_delay() }, { false, 1, previous })
			w.answers.invalidate_hotstring_preview = false
			ok, lines = report(w, "error", "hotstring preview could not be revoked", function()
				return w.keymap.set_base_delay(1)
			end)
			helpers.assert_eq({ ok, lines, w.keymap.get_base_delay() }, { false, 1, previous })
			w.answers.invalidate_hotstring_preview = true
			w.keymap.on_base_delay_change(function() return false end)
			ok, lines = report(w, "error", "a delay owner could not apply it", function()
				return w.keymap.set_base_delay(1)
			end)
			helpers.assert_eq({ ok, lines, w.keymap.get_base_delay() }, { false, 1, previous })
		end)
	end)

	it("reports the base delay it applied", function()
		World.with(function(w)
			local ok, lines = report(w, "debug", "Base delay: 1.000s.", function() return w.keymap.set_base_delay(1) end)
			helpers.assert_eq({ ok, lines }, { true, 1 })
		end)
	end)

	it("says what an observer must be", function()
		World.with(function(w)
			local ok, err = pcall(w.keymap.on_base_delay_change, "not a function")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(tostring(err):find("a base-delay observer is a function", 1, true) ~= nil, true)
		end)
	end)
end)

helpers.describe("keymap delay and magic key reports", function()
	it("sets only a known delay, reports it and keeps the word timeout current", function()
		World.with(function(w)
			local recomputed = 0
			w.state.recompute_word_timeout = function() recomputed = recomputed + 1 end
			local ok, lines = report(w, "debug", "Delay 'rolls': 1.000s.", function()
				return w.keymap.set_delay("rolls", 1)
			end)
			helpers.assert_eq({ ok, lines, recomputed }, { true, 1, 1 })
			helpers.assert_eq(w.keymap.set_delay("nothing", 1), false)
			helpers.assert_eq(w.state.DELAYS.nothing, nil)
		end)
	end)

	it("reports each way a magic key can be refused and the one applied", function()
		World.with(function(w)
			local ok, lines = report(w, "warn", "set_trigger_char: candidate refused", function()
				return w.keymap.set_trigger_char("")
			end)
			helpers.assert_eq({ ok, lines }, { false, 1 })
			w.answers.invalidate_hotstring_preview = false
			ok, lines = report(w, "error", "Trigger-key change refused because the active", function()
				return w.keymap.set_trigger_char("m")
			end)
			helpers.assert_eq({ ok, lines, w.keymap.get_trigger_char() }, { false, 1, "\226\152\133" })
			w.answers.invalidate_hotstring_preview = true
			local Registry = require("hotstrings.engine.expander.registry")
			local update = Registry.update_trigger_char
			Registry.update_trigger_char = function() return false end
			ok, lines = report(w, "error", "because the registry did not commit", function()
				return w.keymap.set_trigger_char("m")
			end)
			Registry.update_trigger_char = update
			helpers.assert_eq({ ok, lines }, { false, 1 })
			ok, lines = report(w, "debug", "Trigger char: 'm'.", function() return w.keymap.set_trigger_char("m") end)
			helpers.assert_eq({ ok, lines, w.keymap.get_trigger_char() }, { true, 1, "m" })
		end)
	end)

	it("reports a registry change refused over a preview that stays up", function()
		World.with(function(w)
			w.answers.invalidate_hotstring_preview = false
			local ok, lines = report(w, "error", "Registry mutation refused", function()
				return w.keymap.enable_group("nothing")
			end)
			helpers.assert_eq({ ok, lines }, { false, 1 })
		end)
	end)
end)

helpers.describe("keymap ignored windows and extensions", function()
	it("adds only a text title or pattern and announces the change once", function()
		World.with(function(w)
			local changes = 0
			w.utils.ignored_window_rules_changed = function() changes = changes + 1 end
			w.keymap.ignore_window_title(12)
			w.keymap.ignore_window_pattern(12)
			helpers.assert_eq({ changes, w.state.ignored_window_titles[12], #w.state.ignored_window_patterns },
				{ 0, nil, 0 })
			w.keymap.ignore_window_title("Secret")
			w.keymap.ignore_window_title("Secret")
			w.keymap.ignore_window_pattern("^Bank")
			helpers.assert_eq({ changes, w.state.ignored_window_patterns }, { 2, { "^Bank" } })
		end)
	end)

	it("keeps only functions as interceptors and preview providers", function()
		World.with(function(w)
			local interceptors, providers = #w.state.interceptors, #w.state.preview_providers
			w.keymap.register_interceptor("no")
			w.keymap.register_preview_provider("no")
			helpers.assert_eq({ #w.state.interceptors, #w.state.preview_providers }, { interceptors, providers })
		end)
	end)
end)

helpers.describe("keymap pause, resume and recording field reports", function()
	it("says when processing paused and resumed", function()
		World.with(function(w)
			local ok, lines = report(w, "debug", "Processing paused.", w.keymap.pause_processing)
			helpers.assert_eq({ ok, lines }, { true, 1 })
			ok, lines = report(w, "debug", "Processing resumed.", w.keymap.resume_processing)
			helpers.assert_eq({ ok, lines }, { true, 1 })
		end)
	end)

	it("forgets a pending dead key and the programmable input on a pause", function()
		World.with(function(w)
			local dropped, stopped = 0, {}
			require("layouts.engine.registry.emulation").drop_pending_dead_key = function() dropped = dropped + 1 end
			require("hotstrings.engine.template.runtime").stop = function(reason) stopped[#stopped + 1] = reason end
			local lifecycle = w.keymap.current_hotstring_lifecycle()
			w.keymap.pause_processing()
			helpers.assert_eq({ dropped, stopped }, { 1, { "paused" } })
			helpers.assert_eq(w.keymap.current_hotstring_lifecycle() == lifecycle, false)
		end)
	end)

	it("says which timer it could not stop on a pause", function()
		World.with(function(w)
			w.down(0, "x", { lateness = 100000 })
			w.cancel_refused = true
			local ok, lines = report(w, "error", "Processing pause retained", w.keymap.pause_processing)
			helpers.assert_eq({ ok, lines }, { false, 1 })
		end)
	end)

	it("reports a resume blocked by the timer it cannot stop", function()
		World.with(function(w)
			w.down(0, "x", { lateness = 100000 })
			w.cancel_refused = true
			w.keymap.pause_processing()
			local ok, lines = report(w, "error", "Processing resume is blocked", w.keymap.resume_processing)
			helpers.assert_eq({ ok, lines, w.keymap.is_processing_paused() }, { false, 1, true })
		end)
	end)

	it("stays paused when the pending reconciliation cannot be armed again", function()
		World.with(function(w)
			w.down(0, "x", { lateness = 100000 })
			w.keymap.pause_processing()
			w.timer_committed = false
			local ok, lines = report(w, "error", "could not re-arm pending context", w.keymap.resume_processing)
			helpers.assert_eq({ ok, lines, w.keymap.is_processing_paused() }, { false, 1, true })
		end)
	end)

	it("says which field withheld the hotstrings, and when they came back", function()
		World.with(function(w)
			local dropped = 0
			require("layouts.engine.registry.emulation").drop_pending_dead_key = function() dropped = dropped + 1 end
			local _, lines = report(w, "debug", "Recording field editor: emulation and hotstrings withheld.",
				function() w.keymap.set_recording_field("editor", true) end)
			helpers.assert_eq({ lines, dropped }, { 1, 1 })
			w.keymap.set_recording_field("palette", true)
			helpers.assert_eq(dropped, 1, "a second field changes nothing")
			w.keymap.set_recording_field("palette", false)
			_, lines = report(w, "debug", "Recording field editor: emulation and hotstrings restored.",
				function() w.keymap.set_recording_field("editor", false) end)
			helpers.assert_eq({ lines, dropped }, { 1, 2 })
		end)
	end)

	it("says what a recording field owner and state must be", function()
		World.with(function(w)
			local _, owner = pcall(w.keymap.set_recording_field, "", true)
			local _, held = pcall(w.keymap.set_recording_field, "editor", "yes")
			helpers.assert_eq(tostring(owner):find("owner must be a non-empty string", 1, true) ~= nil, true)
			helpers.assert_eq(tostring(held):find("held must be a boolean", 1, true) ~= nil, true)
		end)
	end)
end)

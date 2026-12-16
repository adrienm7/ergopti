--- tests/unit/hotstrings/engine/expander/synthetic/test_action_epoch_reconciliation.lua

--- ==============================================================================
--- MODULE: Keymap action-epoch reconciliation
--- DESCRIPTION:
--- Drives the real keymap eventtap wrapper and its registered SyntheticInput
--- listener. The fixture varies listener/event order and injects a transient LLM
--- teardown failure to prove an epoch is acknowledged only after the stale UI,
--- typing buffer, and word-boundary state have all been reconciled.
--- ==============================================================================

local helpers = require("tests.helpers")

local RESET_MODULES = {
	"hotstrings.engine.expander", "hotstrings.engine.expander.init", "hotstrings.engine.expander.registry",
	"hotstrings.engine.expander.expander", "ai.engine.bridge", "hotstrings.engine.expander.state",
	"hotstrings.engine.expander.terminator_replay", "hotstrings.engine.expander.utils",
	"platform.input.synthetic_input", "diagnostics.adapters.event_provenance",
	"core.logger.engine.logger", "core.logger.engine.perf",
	"metrics.engine.perf.hotpath_profiler", "menu.engine.manifest_reader", "platform.input.keycodes",
}


local function noop() end

local function api(overrides)
	return setmetatable(overrides or {}, {
		__index = function(t, key)
			local value = noop
			rawset(t, key, value)
			return value
		end,
	})
end


local function load_fixture()
	for _, name in ipairs(RESET_MODULES) do package.loaded[name] = nil end

	package.loaded["tests.stubs.hs"] = nil
	local hs_stub = require("tests.stubs.hs")
	hs_stub.__reset()
	local taps = {}
	local base_new = hs_stub.eventtap.new
	hs_stub.eventtap.new = function(types, callback)
		local tap = base_new(types, callback)
		tap.callback = callback
		taps[#taps + 1] = tap
		return tap
	end
	_G.hs = hs_stub
	package.loaded["hs"] = hs_stub

	local epoch = {}
	local pending_fence = nil
	local listener = nil
	local register_calls = 0
	local unregister_calls = 0
	local registered_epoch = nil
	local deferred = {}
	local abort_requires_consumption = false
	local raw_failure = false
	local admission_is_open = true
	local key_provenance_status = "foreign"
	local synthetic_stub = {
		current_action_epoch = function() return epoch, 125 end,
		claim_physical_fence = function()
			if pending_fence == nil then return nil end
			local fence = pending_fence
			pending_fence = nil
			epoch = {}
			return fence
		end,
		register_action_listener = function(id, callback, acknowledged_epoch)
			helpers.assert_eq(id, "modules.keymap.action_epoch")
			register_calls = register_calls + 1
			listener = callback
			registered_epoch = acknowledged_epoch
			return true
		end,
		unregister_action_listener = function(id)
			helpers.assert_eq(id, "modules.keymap.action_epoch")
			unregister_calls = unregister_calls + 1
			listener = nil
			return true
		end,
		enter_callback = function() end,
		leave_callback = function(consume) return consume == true, {} end,
		abort_callback = function() return true, abort_requires_consumption end,
		admission_open = function() return admission_is_open end,
		defer_after_callback = function(_label, callback)
			deferred[#deferred + 1] = callback
			return true
		end,
	}
	package.loaded["platform.input.synthetic_input"] = synthetic_stub
	package.loaded["diagnostics.adapters.event_provenance"] = {
		STATUS_OWNED = "owned",
		STATUS_FOREIGN = "foreign",
		STATUS_UNREADABLE = "unreadable",
		classify_with_fence = function()
			return nil, key_provenance_status, synthetic_stub.claim_physical_fence()
		end,
	}

	local state = {
		buffer = "typed",
		start_is_word_boundary = true,
		processing_paused = false,
		ignored_window_titles = {},
		ignored_window_patterns = {},
		last_key_time = 0,
		WORD_TIMEOUT_SEC = 0,
		no_rescan_until = 0,
		last_key_was_complex = false,
		magic_key = "★",
		DELAYS = { STAR_TRIGGER = 0 },
		groups = {},
		interceptors = {},
		preview_providers = {},
		shift_side = nil,
	}
	package.loaded["hotstrings.engine.expander.state"] = {
		new = function() return state end,
	}
	package.loaded["hotstrings.engine.expander.registry"] = api({
		init = function() return true end,
		is_repeat_feature_enabled = function() return false end,
		set_repeat_feature_enabled = noop,
	})
	-- The keystroke's arbitration is the first expander call of the trigger
	-- checks (Expander.expand_typed), so the forced post-commit failure raises
	-- there.
	package.loaded["hotstrings.engine.expander.expander"] = api({
		init = function() return true end,
		expand_typed = function()
			if raw_failure then error("forced post-commit callback failure") end
			return false
		end,
	})

	local calls = {}
	local callback_errors = {}
	local reset_should_fail = false
	local record_nav_reset = false
	local llm_quarantined = false
	local safe_epoch = epoch
	package.loaded["ai.engine.bridge"] = api({
		init = function() return true end,
		reset_predictions = function()
			calls[#calls + 1] = "ordinary-reset"
			return not llm_quarantined
		end,
		reset_for_teardown = function()
			calls[#calls + 1] = "teardown-reset"
			return true
		end,
		stop = function()
			calls[#calls + 1] = "bridge-stop"
			return true
		end,
		check_nav_reset = function()
			if record_nav_reset then calls[#calls + 1] = "ordinary-reset" end
		end,
		observe_action_epoch = function(observed)
			calls[#calls + 1] = "observe"
			if observed ~= safe_epoch then llm_quarantined = true end
			return observed == epoch
		end,
		reset_for_action_epoch = function(observed)
			calls[#calls + 1] = "observe"
			if observed ~= safe_epoch then llm_quarantined = true end
			calls[#calls + 1] = "reset"
			if reset_should_fail then error("transient prediction reset") end
			if observed ~= epoch then return false end
			safe_epoch = observed
			llm_quarantined = false
			return true
		end,
		is_runtime_available = function()
			return not llm_quarantined and safe_epoch == epoch
		end,
		handle_llm_keys = function()
			if llm_quarantined or safe_epoch ~= epoch then return false end
			calls[#calls + 1] = "handle"
			return true
		end,
		update_preview = function(buf)
			if llm_quarantined then return end
			calls[#calls + 1] = "preview:" .. tostring(buf)
		end,
	})
	package.loaded["hotstrings.engine.expander.terminator_replay"] = api({
		flush_now = function() return true end,
		is_pending = function() return false end,
		is_settled = function() return true end,
	})
	package.loaded["hotstrings.engine.expander.utils"] = api({
		start_ignored_win_tracking = function() return 1 end,
		prewarm_ignored_win_watchers = function() return true end,
		stop = function() return true end,
		is_ignored_window = function() return false, 1 end,
		window_mode_admits = function() return false end,
		is_secure_field = function() return false, 1 end,
	})
	local mailbox_running = false
	package.loaded["diagnostics.engine.hid_diagnostic_mailbox"] = {
		start = function() mailbox_running = true; return true end,
		stop = function() mailbox_running = false; return true end,
		is_running = function() return mailbox_running end,
	}
	local infos = {}
	package.loaded["core.logger.engine.logger"] = api({
		LEVELS = { DEBUG = 10 },
		is_enabled = function() return false end,
		error = function(_, fmt, ...)
			local ok, message = pcall(string.format, tostring(fmt), ...)
			callback_errors[#callback_errors + 1] = ok and message or tostring(fmt)
		end,
		info = function(_, fmt, ...)
			local ok, message = pcall(string.format, tostring(fmt), ...)
			infos[#infos + 1] = ok and message or tostring(fmt)
		end,
	})
	package.loaded["core.logger.engine.perf"] = api({ is_enabled = function() return false end })
	package.loaded["metrics.engine.perf.hotpath_profiler"] = api({ now = function() return 0 end })
	package.loaded["menu.engine.manifest_reader"] = {
		default_for = function(key)
			if key == "hotstrings.expansion_delay" then return 0 end
			if key == "hotstrings.trigger_char" then return "★" end
			-- The word-reset policy stays neutral: these scenarios are not about pauses.
			if key == "hotstrings.idle_reset_seconds" then return 0 end
			if key == "hotstrings.cascade_max_arrows" then return 1 end
			return false
		end,
	}
	package.loaded["platform.input.keycodes"] = { ESCAPE = 53, BACKSPACE = 51, RETURN = 36 }

	local keymap = require("hotstrings.engine.expander.init")
	keymap.start()
	-- Startup observes the already-safe token. Individual cases below assert only
	-- work caused by the action they create, not that one-time registration step.
	for i = #calls, 1, -1 do calls[i] = nil end

	local function physical_key(key_code, chars)
		local before = #callback_errors
		local results = table.pack(taps[1].callback({
			getKeyCode = function() return key_code end,
			getFlags = function() return {} end,
			getCharacters = function() return chars end,
			getProperty = function() return 0 end,
		}))
		helpers.assert_eq(#callback_errors, before,
			"the keymap wrapper must not hide a fixture/runtime error as physical pass-through")
		return table.unpack(results, 1, results.n)
	end
	local function failing_physical_key(key_code, chars)
		local before = #callback_errors
		local results = table.pack(taps[1].callback({
			getKeyCode = function() return key_code end,
			getFlags = function() return {} end,
			getCharacters = function() return chars end,
			getProperty = function() return 0 end,
		}))
		helpers.assert_eq(#callback_errors, before + 1,
			"the forced raw failure must reach the wrapper's diagnostic path")
		return table.unpack(results, 1, results.n)
	end
	local function tap_for(event_type)
		for _, candidate in ipairs(taps) do
			for _, watched in ipairs(candidate.types or {}) do
				if watched == event_type then return candidate end
			end
		end
		return nil
	end

	return {
		keymap = keymap,
		taps = taps,
		state = state,
		calls = calls,
		errors = function() return callback_errors end,
		infos = function() return infos end,
		advance = function() epoch = {} end,
		dispatch = function()
			helpers.assert_type(listener, "function")
			return listener(epoch, 125)
		end,
		physical_enter = function() return physical_key(36, "\r") end,
		physical_letter = function(chars) return physical_key(0, chars or "x") end,
		fail_after_paced_commit = function()
			abort_requires_consumption = true
			raw_failure = true
			return failing_physical_key(0, "x")
		end,
		physical_click = function()
			local mouse_tap = tap_for(hs_stub.eventtap.event.types.leftMouseDown)
			helpers.assert_type(mouse_tap and mouse_tap.callback, "function")
			local before = #callback_errors
			record_nav_reset = true
			local results = table.pack(mouse_tap.callback({
				getType = function() return hs_stub.eventtap.event.types.leftMouseDown end,
			}))
			helpers.assert_eq(#callback_errors, before,
				"the mouse wrapper must not hide a fixture/runtime error as pass-through")
			local pending = deferred
			deferred = {}
			for _, callback in ipairs(pending) do callback() end
			record_nav_reset = false
			return table.unpack(results, 1, results.n)
		end,
		shift_failure = function()
			local shift_tap = tap_for(hs_stub.eventtap.event.types.flagsChanged)
			helpers.assert_type(shift_tap and shift_tap.callback, "function")
			return shift_tap.callback({
				getKeyCode = function() error("SHIFT_KEYCODE_THROW") end,
				getFlags = function() return { shift = true } end,
			})
		end,
		deferred_count = function() return #deferred end,
		queue_fence = function(events) pending_fence = { events = events } end,
		set_admission = function(value) admission_is_open = value == true end,
		set_key_provenance_status = function(value) key_provenance_status = value end,
		set_reset_failure = function(value) reset_should_fail = value end,
		llm_quarantined = function() return llm_quarantined end,
		registered_epoch = function() return registered_epoch end,
		register_calls = function() return register_calls end,
		unregister_calls = function() return unregister_calls end,
	}
end


helpers.describe("keymap action epochs", function()
	helpers.it("keeps a retained keydown tap inert after native stop refusal (keymap-stop-retained-tap)", function()
		local fixture = load_fixture()
		local old_stops = {}
		for _, index in ipairs({ 1, 2, 3, 4 }) do
			local tap = fixture.taps[index]
			old_stops[index] = tap.stop
			tap.stop = function() return false end
		end
		helpers.assert_eq(fixture.keymap.stop(), false)
		helpers.assert_eq(fixture.state.buffer, "")
		helpers.assert_eq(fixture.physical_letter("x"), false)
		helpers.assert_eq(fixture.state.buffer, "", "the stopped keymap must not process a retained native tap")
		local sentinel = fixture.taps[1].callback({ getKeyCode = function() return 90 end,
			getFlags = function() return {} end, getProperty = function() return 0 end })
		helpers.assert_true(sentinel, "a retained tap must still swallow the reserved sentinel")
		local sentinel_up = fixture.taps[2].callback({ getKeyCode = function() return 90 end,
			getFlags = function() return {} end, getProperty = function() return 0 end })
		helpers.assert_true(sentinel_up, "the matching reserved release must remain swallowed")
		fixture.taps[3].callback({ getKeyCode = function() return 56 end,
			getFlags = function() return { shift = true } end })
		helpers.assert_nil(fixture.keymap.get_shift_side(), "a retained flags tap cannot mutate stopped state")
		fixture.state.buffer = "guard"
		fixture.taps[4].callback({ getType = function() return hs.eventtap.event.types.leftMouseDown end })
		helpers.assert_eq(fixture.state.buffer, "guard", "a retained mouse tap cannot mutate stopped state")
		for index, stop in pairs(old_stops) do fixture.taps[index].stop = stop end
		helpers.assert_true(fixture.keymap.stop())
	end)
	helpers.it("drops Shift attribution when the tap stops across an unseen release (shift-side-stop-reset)", function()
		local fixture = load_fixture()
		fixture.taps[3].callback({ getKeyCode = function() return 56 end,
			getFlags = function() return { shift = true } end })
		helpers.assert_eq(fixture.keymap.get_shift_side(), "left")
		helpers.assert_true(fixture.keymap.stop())
		helpers.assert_true(fixture.keymap.start())
		helpers.assert_nil(fixture.keymap.get_shift_side(), "a release while stopped cannot remain attributed")
		fixture.keymap.stop()
	end)

	helpers.it("drops Shift attribution when the flags tap is recovered after an outage (shift-side-tap-outage)", function()
		local fixture = load_fixture()
		package.loaded["core.logger.engine.logger"].pcall = function(_, fn, ...) return pcall(fn, ...) end
		fixture.taps[3].callback({ getKeyCode = function() return 56 end,
			getFlags = function() return { shift = true } end })
		helpers.assert_eq(fixture.keymap.get_shift_side(), "left")
		fixture.taps[3]:stop()
		local fired = false
		for _, timer in ipairs(_G.hs.timer.__timers) do
			if timer.running and timer.delay == 1 then timer:fire(); fired = true end
		end
		helpers.assert_true(fired, "the keymap watchdog must be exercised")
		helpers.assert_nil(fixture.keymap.get_shift_side(), "events missed during the outage invalidate the side")
		fixture.keymap.stop()
	end)
	helpers.it("reads sided Shift state after a previously unseen held key releases (shift-side-raw-flags)", function()
		local fixture = load_fixture()
		local masks = { deviceLeftShift = 2, deviceRightShift = 4 }
		_G.hs.eventtap.event.rawFlagMasks = masks
		local function edge(code, raw)
			fixture.taps[3].callback({ getKeyCode = function() return code end,
				getFlags = function() return { shift = true } end, rawFlags = function() return raw end })
		end
		-- Left was already down before the watcher started. Right is pressed,
		-- then left releases while right remains down.
		edge(60, 6)
		edge(56, 4)
		helpers.assert_eq(fixture.keymap.get_shift_side(), "right")
		fixture.keymap.stop()
	end)

	helpers.it("retains observed Shift transitions when sided raw flags are unavailable (shift-side-raw-flags)", function()
		local fixture = load_fixture()
		_G.hs.eventtap.event.rawFlagMasks = nil
		local function edge(code, down)
			fixture.taps[3].callback({ getKeyCode = function() return code end,
				getFlags = function() return { shift = down } end })
		end
		edge(56, true); helpers.assert_eq(fixture.keymap.get_shift_side(), "left")
		edge(60, true); helpers.assert_eq(fixture.keymap.get_shift_side(), "right")
		edge(60, true); helpers.assert_eq(fixture.keymap.get_shift_side(), "left")
		edge(56, false); helpers.assert_nil(fixture.keymap.get_shift_side())
		fixture.keymap.stop()
	end)
	helpers.it("passes keys raw while an Ergopti recording field has the focus (own-fields-recording)", function()
		local fixture = load_fixture()
		fixture.keymap.set_recording_field("hotstring_editor", true)
		fixture.keymap.set_recording_field("shortcut_capture", true)
		helpers.assert_eq(fixture.state.buffer, "", "the text typed before the recording is not continued")
		helpers.assert_true(not fixture.physical_letter("x"), "the recorded key reaches the field untouched")
		helpers.assert_eq(fixture.state.buffer, "")
		helpers.assert_eq(#fixture.calls, 0, "no engine consumer sees a recorded key")
		fixture.keymap.set_recording_field("hotstring_editor", false)
		helpers.assert_eq(fixture.keymap.is_recording_field_held(), true,
			"one field losing the focus never frees another field's claim")
		fixture.physical_letter("x")
		helpers.assert_eq(#fixture.calls, 0)
		fixture.keymap.set_recording_field("shortcut_capture", false)
		helpers.assert_eq(fixture.keymap.is_recording_field_held(), false)
		fixture.physical_letter("x")
		helpers.assert_eq(table.concat(fixture.calls, ","), "handle", "the engine sees the keys again")
		fixture.keymap.stop()
	end)

	helpers.it("passes physical input without engine mutation while pause owns admission", function()
		local fixture = load_fixture()
		fixture.set_admission(false)
		local consumed = fixture.physical_letter("x")

		helpers.assert_true(not consumed)
		helpers.assert_eq(fixture.state.buffer, "typed",
			"the idle-to-PAUSED fence must not start a new logical replacement")
		helpers.assert_eq(#fixture.calls, 0)
		fixture.keymap.stop()
	end)

	helpers.it("passes unreadable keyDown without context invalidation while PAUSED", function()
		local fixture = load_fixture()
		helpers.assert_eq(fixture.keymap.pause_processing(), true)
		fixture.state.buffer = "pause-owned"
		fixture.state.start_is_word_boundary = true
		fixture.set_key_provenance_status("unreadable")

		local consumed = fixture.physical_letter("x")

		helpers.assert_true(not consumed,
			"an unreadable physical event must still pass through under PAUSED")
		helpers.assert_eq(fixture.state.buffer, "pause-owned",
			"unreadable delivery may not invalidate the paused text snapshot")
		helpers.assert_eq(fixture.state.start_is_word_boundary, true)
		helpers.assert_eq(#fixture.calls, 0,
			"PAUSED unreadable delivery may not observe epochs or reset predictions")
		fixture.keymap.stop()
	end)

	helpers.it("does not defer shift diagnostics after PAUSED is published", function()
		local fixture = load_fixture()
		helpers.assert_eq(fixture.keymap.pause_processing(), true)
		helpers.assert_eq(fixture.deferred_count(), 0)

		local consumed = fixture.shift_failure()

		helpers.assert_true(not consumed)
		helpers.assert_eq(fixture.deferred_count(), 0,
			"a paused flagsChanged failure may not acquire a deferred logger callback")
		fixture.keymap.stop()
	end)

	helpers.it("drops the emulation's pending dead key when processing pauses (pause-drops-dead-key)", function()
		local fixture = load_fixture()
		local emulation = package.loaded["layouts.engine.registry.emulation"]
		local original, original_reset, drops, resets = emulation.drop_pending_dead_key, emulation.reset, 0, 0
		emulation.drop_pending_dead_key = function() drops = drops + 1; return true end
		emulation.reset = function() resets = resets + 1 end
		local ok, err = pcall(function()
			helpers.assert_eq(fixture.keymap.pause_processing(), true)
			helpers.assert_eq(drops, 1, "the pause reaches the emulation's dead key")
			helpers.assert_eq(resets, 0,
				"a full reset at pause would drop a held modifier's release (pause-keeps-held-modifier)")
			helpers.assert_eq(fixture.keymap.resume_processing(), true)
			helpers.assert_eq(drops, 1, "a resume drops nothing")
		end)
		emulation.drop_pending_dead_key = original
		emulation.reset = original_reset
		fixture.keymap.stop()
		if not ok then error(err, 0) end
	end)

	helpers.it("an action with no following key clears the buffer and hides predictions", function()
		local fixture = load_fixture()
		fixture.advance()
		fixture.dispatch()

		helpers.assert_eq(fixture.state.buffer, "")
		helpers.assert_true(not fixture.state.start_is_word_boundary)
		helpers.assert_eq(table.concat(fixture.calls, ","), "observe,reset")
		fixture.keymap.stop()
	end)

	helpers.it("the per-event backstop reconciles before reversed-order physical input", function()
		local fixture = load_fixture()
		fixture.advance()
		local consumed = fixture.physical_enter()

		helpers.assert_true(not consumed,
			"the physical Enter must pass through while stale LLM state is quarantined")
		helpers.assert_eq(table.concat(fixture.calls, ","), "observe",
			"the eventtap backstop must perform no full reset or external work")
		helpers.assert_eq(fixture.state.buffer, "\r")
		fixture.dispatch()
		fixture.physical_enter()
		helpers.assert_eq(table.concat(fixture.calls, ","), "observe,observe,reset,handle")
		fixture.keymap.stop()
	end)

	helpers.it("claims older output before processing the overtaking physical key", function()
		local fixture = load_fixture()
		local older_events = { { key = "older-action" } }
		fixture.queue_fence(older_events)
		local consumed, returned_events = fixture.physical_enter()

		helpers.assert_true(not consumed)
		helpers.assert_eq(#returned_events, 1)
		helpers.assert_true(returned_events[1] == older_events[1],
			"the keymap tap must return older output before the physical original")
		helpers.assert_eq(table.concat(fixture.calls, ","), "observe",
			"the fence epoch must close stale LLM state without resetting on the HID path")
		fixture.keymap.stop()
	end)

	helpers.it("consumes a physical key already owned by paced output when the wrapper aborts", function()
		local fixture = load_fixture()
		fixture.advance()
		local consumed = fixture.fail_after_paced_commit()

		helpers.assert_true(consumed,
			"post-commit callback failure must not pass the owned magic key through")
		fixture.keymap.stop()
	end)

	helpers.it("claims older output before a focus-changing click without keystats", function()
		local fixture = load_fixture()
		local older_events = { { key = "before-focus-change" } }
		fixture.queue_fence(older_events)
		local consumed, returned_events = fixture.physical_click()

		helpers.assert_true(not consumed)
		helpers.assert_eq(#returned_events, 1)
		helpers.assert_true(returned_events[1] == older_events[1],
			"the always-on keymap mouse tap must return queued output before the original click")
		helpers.assert_true(not fixture.state.start_is_word_boundary,
			"a focus-changing click must close the stale word-boundary state synchronously")
		fixture.keymap.stop()
	end)

	helpers.it("passes clicks without context mutation or deferred reset while PAUSED", function()
		local fixture = load_fixture()
		helpers.assert_eq(fixture.keymap.pause_processing(), true)
		fixture.state.buffer = "pause-owned"
		fixture.state.start_is_word_boundary = true

		local consumed = fixture.physical_click()

		helpers.assert_true(not consumed)
		helpers.assert_eq(fixture.state.buffer, "pause-owned",
			"the installed mouse tap must not mutate keymap context under PAUSED")
		helpers.assert_eq(fixture.state.start_is_word_boundary, true)
		helpers.assert_eq(#fixture.calls, 0,
			"the paused click must not enqueue nav-reset or reconciliation work")
		fixture.keymap.stop()
	end)

	helpers.it("a click cancels pre-click preview recovery even when buffer reset is disabled", function()
		local fixture = load_fixture()
		fixture.advance()
		fixture.set_reset_failure(true)
		helpers.assert_true(not pcall(fixture.dispatch))
		fixture.physical_letter("x")
		fixture.physical_click()

		fixture.set_reset_failure(false)
		fixture.dispatch()
		helpers.assert_eq(table.concat(fixture.calls, ","),
			"observe,reset,ordinary-reset,observe,reset",
			"recovery must not arm a timer for text typed at the cursor position before the click")
		fixture.keymap.stop()
	end)

	helpers.it("a permanent reset failure quarantines only LLM while ordinary typing accumulates", function()
		local fixture = load_fixture()
		fixture.advance()
		fixture.set_reset_failure(true)

		local first_listener_ok = pcall(fixture.dispatch)
		helpers.assert_true(not first_listener_ok,
			"the listener must raise so SyntheticInput does not acknowledge the epoch")
		local first_consumed = fixture.physical_letter("x")
		local second_consumed = fixture.physical_letter("y")
		helpers.assert_true(not first_consumed and not second_consumed,
			"quarantine must never consume physical text")
		helpers.assert_eq(fixture.state.buffer, "xy",
			"context must reset once; repeated LLM retries cannot erase later typing")
		helpers.assert_true(fixture.llm_quarantined())
		helpers.assert_eq(table.concat(fixture.calls, ","),
			"observe,reset",
			"physical keys must not retry the throwing reset on the HID path")

		fixture.set_reset_failure(false)
		fixture.dispatch()
		helpers.assert_true(not fixture.llm_quarantined())
		helpers.assert_eq(fixture.state.buffer, "xy",
			"successful LLM recovery must not repeat the already-completed context reset")
		helpers.assert_eq(table.concat(fixture.calls, ","),
			"observe,reset,observe,reset,preview:xy",
			"recovery must rebuild the preview and re-arm LLM from every key typed during quarantine")
		fixture.physical_enter()
		helpers.assert_eq(table.concat(fixture.calls, ","),
			"observe,reset,observe,reset,preview:xy,handle")
		fixture.keymap.stop()
	end)

	helpers.it("pause cancels a preview catch-up recorded before reconciliation", function()
		local fixture = load_fixture()
		fixture.advance()
		fixture.set_reset_failure(true)
		helpers.assert_true(not pcall(fixture.dispatch))
		fixture.physical_letter("x")

		fixture.keymap.pause_processing()
		fixture.set_reset_failure(false)
		fixture.dispatch()
		helpers.assert_eq(table.concat(fixture.calls, ","),
			"observe,reset,observe,reset",
			"a listener recovering during pause must not re-arm predictions from pre-pause text")
		fixture.keymap.resume_processing()
		fixture.keymap.stop()
	end)

	helpers.it("resume starts from fresh text after unobserved paused typing", function()
		local fixture = load_fixture()
		fixture.state.buffer = "ae"
		fixture.state.start_is_word_boundary = true

		fixture.keymap.pause_processing()
		local paused_consumed = fixture.physical_letter("x")
		helpers.assert_true(not paused_consumed,
			"typing while paused must continue to reach the frontmost application")
		fixture.keymap.resume_processing()

		helpers.assert_eq(fixture.state.buffer, "",
			"resume must discard text that predates unobserved paused edits")
		helpers.assert_true(not fixture.state.start_is_word_boundary,
			"an unknown cursor context must not be advertised as a proven word boundary")
		fixture.physical_letter("u")
		helpers.assert_true(not fixture.state.buffer:find("ae", 1, true),
			"the post-resume key must not join text from before the pause boundary")
		fixture.keymap.stop()
	end)

	helpers.it("reports a tap macOS keeps disabling once, then its recovery once (tap-outage-reported)", function()
		local fixture = load_fixture()
		package.loaded["core.logger.engine.logger"].pcall = function(_, fn, ...) return pcall(fn, ...) end
		local function tick()
			local fired = false
			for _, timer in ipairs(_G.hs.timer.__timers) do
				if timer.running and timer.delay == 1 then timer:fire(); fired = true end
			end
			helpers.assert_true(fired, "the keymap watchdog must be exercised")
		end
		local function count(lines, needle)
			local found = 0
			for _, line in ipairs(lines) do
				if line:find(needle, 1, true) then found = found + 1 end
			end
			return found
		end
		local keydown = fixture.taps[1]
		local native_start = keydown.start
		-- macOS refuses the restart: the tap stays disabled
		keydown.start = function(self) return self end
		keydown:stop()
		local errors_before = #fixture.errors()
		for _ = 1, 3 do tick() end
		helpers.assert_eq(#fixture.errors() - errors_before, 1,
			"three failed restarts log one ERROR, not one a second")
		helpers.assert_eq(count(fixture.errors(), "stays disabled"), 1, "the outage is named once")
		helpers.assert_type(fixture.keymap.taps_down, "function", "the engine must expose its tap outage")
		local down = fixture.keymap.taps_down()
		helpers.assert_eq(type(down) == "table" and table.concat(down, ",") or tostring(down), "keyDown",
			"the menu must learn which typing tap stays disabled")

		keydown.start = native_start
		tick()
		helpers.assert_nil(fixture.keymap.taps_down(), "a restart that commits clears the outage")
		helpers.assert_eq(count(fixture.infos(), "keyDown event tap re-enabled after its outage"), 1,
			"the recovery is the pair of the outage line")
		tick()
		helpers.assert_eq(count(fixture.infos(), "re-enabled after its outage"), 1, "and is logged once")
		helpers.assert_eq(#fixture.errors() - errors_before, 1, "a recovered tap logs no further ERROR")
		fixture.keymap.stop()
	end)

	helpers.it("a passive mouse tap outage never reads as the hotstrings being down (tap-outage-reported)", function()
		local fixture = load_fixture()
		package.loaded["core.logger.engine.logger"].pcall = function(_, fn, ...) return pcall(fn, ...) end
		local mouse = fixture.taps[4]
		mouse.start = function(self) return self end
		mouse:stop()
		for _, timer in ipairs(_G.hs.timer.__timers) do
			if timer.running and timer.delay == 1 then timer:fire() end
		end
		helpers.assert_nil(fixture.keymap.taps_down(), "clicks only reset predictions; typing still expands")
		-- A stop forgets the outage: the next start owns the taps afresh
		fixture.taps[1].start = function(self) return self end
		fixture.taps[1]:stop()
		for _, timer in ipairs(_G.hs.timer.__timers) do
			if timer.running and timer.delay == 1 then timer:fire() end
		end
		helpers.assert_eq(#(fixture.keymap.taps_down() or {}), 1)
		fixture.keymap.stop()
		helpers.assert_nil(fixture.keymap.taps_down(), "a stopped engine reports no outage")
	end)

	helpers.it("tap_states reads each tap's native state without changing it", function()
		local fixture = load_fixture()
		local states = fixture.keymap.tap_states()
		helpers.assert_true(states.started)
		helpers.assert_true(states.watchdog)
		local names = {}
		for index, entry in ipairs(states.taps) do
			names[index] = entry.name
			helpers.assert_eq(entry.state, "enabled", entry.name .. " must read enabled after start")
		end
		helpers.assert_eq(table.concat(names, ","), "keyDown,loopbackKeyUp,flagsChanged,mouse")
		-- macOS disabling the keyDown tap is what the field run must name
		fixture.taps[1]:stop()
		states = fixture.keymap.tap_states()
		helpers.assert_eq(states.taps[1].state, "disabled")
		helpers.assert_eq(states.taps[3].state, "enabled")
		helpers.assert_true(not fixture.taps[1]:isEnabled(), "reading the states must not revive a tap")
		fixture.keymap.stop()
		helpers.assert_true(not fixture.keymap.tap_states().started)
	end)

	helpers.it("start and stop register the stable listener exactly once", function()
		local fixture = load_fixture()
		fixture.keymap.start()
		helpers.assert_eq(fixture.register_calls(), 1)
		helpers.assert_type(fixture.registered_epoch(), "table")
		fixture.keymap.stop()
		fixture.keymap.stop()
		helpers.assert_eq(fixture.unregister_calls(), 1)
	end)

	helpers.it("stop uses the teardown reset even while the ordinary runtime is quarantined", function()
		local fixture = load_fixture()
		fixture.advance()
		fixture.physical_letter("x")
		helpers.assert_true(fixture.llm_quarantined())

		local generation_before_stop = fixture.state.lifecycle_generation or 0
		helpers.assert_eq(fixture.keymap.stop(), true,
			"teardown must not wait for a listener that stop has already unregistered")
		helpers.assert_eq(fixture.state.lifecycle_generation, generation_before_stop + 1,
			"stop must invalidate every pending replacement completion callback")
		helpers.assert_eq(table.concat(fixture.calls, ","),
			"observe,teardown-reset,bridge-stop",
			"keymap.stop must bypass the ordinary quarantine gate and still stop the sibling trap")
	end)
end)

for _, name in ipairs(RESET_MODULES) do package.loaded[name] = nil end

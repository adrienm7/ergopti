--- hotstrings/engine/expander/init.lua

--- ==============================================================================
--- MODULE: Keymap Core
--- DESCRIPTION:
--- Core engine for Ergoptia. Initializes the central eventtap loop, manages
--- the typing buffer, and routes interactions to the Registry, LLM Bridge, and
--- Expander. This module is the single source of truth for all keymap defaults.
---
--- FEATURES & RATIONALE:
--- 1. Single Source of Truth: All keymap-wide defaults live in M.DEFAULT_STATE
---    and M.DELAYS_DEFAULT. Menu modules read from here — never re-declare them.
--- 2. Shared State: Centralizes runtime state via CoreState without globals.
--- 3. Zero-Latency Execution: Uses an ultra-fast event loop directly connected
---    to the OS, with a pcall safety wrapper to prevent keyboard lockups.
--- 4. Modularity: Defers specific responsibilities to specialized submodules.
--- ==============================================================================

local hs         = hs
local eventtap   = hs.eventtap
local text_utils = require("core.text.engine.utils")
local ComposedText = require("keyboard.engine.composed_text")
local LlmContext = require("ai.engine.api.context")
local EventProvenance = require("diagnostics.adapters.event_provenance")
local EventTapGate = require("keyboard.adapters.event_tap_gate")
local KeyboardGeometry = require("platform.input.keyboard_geometry")
local ControlSentinels = require("hotstrings.engine.expander.control_sentinels")
local SelftestGate = require("hotstrings.engine.expander.selftest_gate")
local SyntheticInput = require("platform.input.synthetic_input")
local TimerScheduler = require("core.events.timer_scheduler")
local TypedWordOwner = require("hotstrings.engine.catalogue.typed_word_owner")
local km_utils   = require("hotstrings.engine.expander.utils")
local Logger     = require("core.logger.engine.logger")
local Keycodes   = require("platform.input.keycodes")
local Manifest   = require("menu.engine.manifest_reader")
local HotstringCore = require("hotstrings.engine.matcher.engine")
local DelayRules = require("hotstrings.engine.matcher.delay_rules")
local TextSender = require("platform.input.text_sender")
local AppFilter  = require("ai.engine.prediction.app_filter")

local Registry   = require("hotstrings.engine.expander.registry")
local Expander   = require("hotstrings.engine.expander.expander")
local LLMBridge  = require("ai.engine.bridge")
local DictionaryLayer = require("dictionary.engine.dictionary_layer")
local HotstringReminder = require("hotstrings.engine.expander.reminder")
local TypographyLayer = require("hotstrings.engine.dynamic.typography.layer")
local MagicKeySpace = require("hotstrings.engine.matcher.magic_key_space")
local CoreStateM = require("hotstrings.engine.expander.state")
local TerminatorReplay = require("hotstrings.engine.expander.terminator_replay")
local TemplateRuntime = require("hotstrings.engine.template.runtime")
local LayoutEmulation = require("layouts.engine.registry.emulation")
local GameChatMode = require("hotstrings.engine.expander.game_chat_mode")
local GameChat = require("layouts.engine.emulation.game_chat")
local Terminators = require("layouts.engine.layers.terminators")
local Perf       = require("core.logger.engine.perf")
local HotPath    = require("metrics.engine.perf.hotpath_profiler")
local KeystrokeIntegrity = require("core.logger.engine.keystroke_integrity")
local KeyEventHealth = require("core.logger.engine.key_event_health")
local UnicodeCarrier = require("platform.input.unicode_carrier")
local EventClock = require("core.events.clock")
local CapsLockChordEvidence = require("keyboard.engine.keys.capslock_chord_evidence")
local HidDiagnosticMailbox = require("diagnostics.engine.hid_diagnostic_mailbox")
local ConfigKeys = require("settings.engine.keys")

local M   = {}
local LOG = "keymap"





-- ================================
-- ================================
-- ======= 1/ Default State =======
-- ================================
-- ================================

-- Per-group expansion delay thresholds (in seconds).
-- A value of 0 means the expansion fires regardless of typing speed.
-- These values are the ULTIMATE fallback. The live values are resolved at
-- startup by `modules.hotstrings_config` from each category TOML's `[_meta]`
-- block and from `<config folder>/hotstrings_config.toml` user overrides.
M.DELAYS_DEFAULT = {
	STAR_TRIGGER       = 2.0,  -- Manual expansions with ★ (magic key)
	dynamichotstrings  = 2.0,  -- Phone numbers, SSN, dates…
	autocorrection     = 0.5,  -- Spell checking
	rolls              = 0.5,  -- Rolls (e.g. sx → sk)
	sfbsreduction      = 0.5,  -- Comma combos (e.g. ,t → pt)
	distancesreduction = 0.5,  -- Dead keys and suffixes
	llm_prediction     = 20.0, -- AI prediction tooltip timeout
}

-- Maps DELAYS_DEFAULT keys to the category names used by `hotstrings_config`
-- (i.e. the basename of each hotstring TOML file). Keys present here have
-- their delay sourced from the TOML metadata + user overrides; keys absent
-- (`dynamichotstrings`, `llm_prediction`) keep DELAYS_DEFAULT as authoritative.
M.DELAY_KEY_TO_CATEGORY = {
	STAR_TRIGGER       = "magickey",
	autocorrection     = "autocorrection",
	rolls              = "rolls",
	sfbsreduction      = "sfbsreduction",
	distancesreduction = "distancesreduction",
}

--- Canonical defaults exposed to menu modules (single source of truth).
--- Menu modules MUST read from here instead of re-declaring their own values.
--- The hotstring/preview values are sourced from the shared features manifest
--- (`_shared/settings/data/features/manifest.toml` -> `_generated/features_manifest.lua`) via
--- `lib.manifest_reader`, so they stay in lock-step with the AHK driver (which
--- builds its whole `Features` map from the same manifest). `default_for` fails
--- fast if a path is missing, so a renamed feature never silently becomes nil.
M.DEFAULT_STATE = {
	keymap                      = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_ENABLED),
	repeat_key_enabled          = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_REPEAT_KEY_ENABLED),
	magic_key_space_enabled     = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_MAGIC_KEY_SPACE_ENABLED),
	typed_sums_enabled          = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_TYPED_SUMS_ENABLED),
	expansion_delay             = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_EXPANSION_DELAY),
	idle_reset_seconds          = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_IDLE_RESET_SECONDS),
	cascade_max_arrows          = Manifest.default_for(require("settings.engine.keys").KEY.HOTSTRINGS_CASCADE_MAX_ARROWS),
	click_resets_word           = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_CLICK_RESETS_WORD),
	backspace_restore_enabled   = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_BACKSPACE_RESTORE_ENABLED),
	backspace_restore_window_ms = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS),
	arrow_resets_word           = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_ARROW_RESETS_WORD),
	shortcut_resets_word        = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_SHORTCUT_RESETS_WORD),
	tap_hold_resets_word        = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_TAP_HOLD_RESETS_WORD),
	reminder_mode               = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_REMINDER_MODE),
	delays                      = {},     -- Per-group overrides; empty = use DELAYS_DEFAULT
	trigger_char                = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_TRIGGER_CHAR),
	preview_star_enabled        = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_PREVIEW_STAR_ENABLED),
	preview_autocorrect_enabled = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_PREVIEW_AUTOCORRECT_ENABLED),
	preview_ai_enabled          = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_PREVIEW_AI_ENABLED),
	preview_colored_tooltips    = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_PREVIEW_COLORED_TOOLTIPS),
	preview_category_glyphs     = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_PREVIEW_CATEGORY_GLYPHS),
	preview_announcements       = Manifest.default_for(ConfigKeys.KEY.HOTSTRINGS_PREVIEW_ANNOUNCEMENTS),
}





-- ======================================
-- ======================================
-- ======= 2/ Constants And State =======
-- ======================================
-- ======================================

-- Maximum length of the rolling keystroke buffer, expressed in UTF-8
-- CODEPOINTS (not bytes). Triggers are bounded well under this; the cap
-- only exists to keep memory and per-keystroke work bounded for users
-- who go an extraordinarily long time between resets.
local BUFFER_MAX_CHARS = 500

-- Every UTF-8 codepoint occupies at least one byte, so at or below this byte
-- count the codepoint cap cannot be exceeded. Above it, check the actual tail.
local BUFFER_TRIM_BYTE_GATE = BUFFER_MAX_CHARS

-- Complex-keystroke delay multiplier. Shift- or Alt-held keystrokes take
-- longer finger-path time than a bare letter, so the expansion window widens
-- for them by this factor. Declared once for the three drivers in the shared
-- timing registry ([hotstrings] complex_key_delay_multiplier, complex_key_carry_ms);
-- the rule is the shared delay_rules.complex_delay_multiplier.
local COMPLEX_DELAY_MULT = require("core.timing.engine.timings").ms("hotstrings", "complex_key_delay_multiplier")

-- How long after a complex keystroke the bonus multiplier still applies to
-- the next keystroke — this covers the small lag between releasing Shift
-- and pressing the next letter. Beyond this window the bonus is dropped so
-- it cannot inadvertently stretch an expansion on an unrelated later key.
local COMPLEX_CARRY_MS = require("core.timing.engine.timings").ms("hotstrings", "complex_key_carry_ms")

-- Central memory struct passed via reference to all sub-modules. The shape,
-- invariants, and default seeding live in hotstrings/engine/expander/state.lua; keeping
-- them out of init.lua prevents three separate files (Registry, Expander,
-- LLMBridge) from silently assuming divergent field sets.
local CoreState = CoreStateM.new(M.DEFAULT_STATE, M.DELAYS_DEFAULT)
LlmContext.reset(CoreState)
TypedWordOwner.attach(CoreState)
-- Prospective UI cannot know which modifiers the next physical magic-key event
-- will carry. Expose the largest policy multiplier so a visible timed literal
-- remains a valid promise for every event shape the tap can still accept. The
-- event path may use the narrower live multiplier when no preview owns a lease.
CoreState.COMPLEX_DELAY_MULT = COMPLEX_DELAY_MULT

-- Registry exposes the repeat-feature toggle used by the event loop. Binding
-- it after state.new() avoids a circular require (state.lua cannot reference
-- Registry without pulling the full keymap module in).
CoreState.is_repeat_feature_enabled  = Registry.is_repeat_feature_enabled
CoreState.set_repeat_feature_enabled = Registry.set_repeat_feature_enabled

-- Mount dependencies (order matters: Registry before Expander/LLMBridge).
if Registry.init(CoreState) ~= true then
	error("Keymap registry initialization did not commit.", 0)
end
if LLMBridge.init(CoreState, M.DEFAULT_STATE) ~= true then
	error("Keymap LLM bridge initialization did not commit.", 0)
end
if Expander.init(CoreState, Registry, LLMBridge) ~= true then
	error("Keymap expander initialization did not commit.", 0)
end
local LanguageFilter = require("hotstrings.engine.expander.language_filter")
local function reminder_now_ms() return TimerScheduler.hotstring_time() * 1000 end
local Reminder = HotstringReminder.new(CoreState, {
	erase = require("hotstrings.engine.expander.typed_text_erase").new(CoreState, Expander.perform_text_replacement,
		reminder_now_ms), timings = require("core.timing.engine.timings"),
	generation = require("hotstrings.engine.expander.registry_groups").publication_token,
	is_terminal = function() return M.focused_input_is_terminal() end, is_off = function() return not LanguageFilter.runs(true) end,
	is_blocked = function(entry) return LanguageFilter.silences(entry) or LanguageFilter.blocks(entry.conflicts) end,
	defer = function(fn)
		if select(2, TimerScheduler.after(0, fn)) ~= true then Logger.error(LOG, "A reminder step could not be scheduled.") end
	end,
	now_ms = reminder_now_ms,
	translate = function(key) return require("core.i18n.engine.i18n").get(key) end,
	show = require("hotstrings.adapters.reminder_notice").show,
})
-- Switching application or window is user activity: a pending prediction stops.
km_utils.set_context_change_listener(function()
	LLMBridge.note_user_activity("application or window switch")
end)

local tap       = nil
local shift_tap = nil
local mouse_tap = nil
local loopback_keyup_tap = nil
local eventtap_is_enabled
local start_eventtap
local _started = false
local _callbacks_retired = false
local _user_hotstring_lifecycle = {}
local _user_hotstring_input = {}
local _user_hotstring_elapsed = 0
local _one_shot_shift = nil
-- The copy watch participates in pause and stop as well as tap callbacks.
local _tap_copy = nil
local _diagnostic_mailbox_started = false

local ACTION_EPOCH_LISTENER_ID = "modules.keymap.action_epoch"
local _action_listener_registered = false
local _last_action_epoch = SyntheticInput.current_action_epoch()
local _last_context_epoch = _last_action_epoch
local _action_preview_refresh_pending = false
local _context_reconcile_pending = false
local _context_reconcile_timer = nil
local _context_reconcile_quiet = false
local _context_reconcile_generation = 0
local _window_context_reconcile_pending = false
local _last_window_context_generation = 0
-- Whether the last input was a navigation the user made: Tab, Shift+Tab,
-- Return, Enter, or a click while hotstrings.click_resets_word is on. A
-- focused-element change that follows one is that navigation landing in the
-- next field, a word start; one that follows a letter is spontaneous (an
-- address bar autocompleting) and keeps the run mid-word.
local _last_input_navigated = false


--- Checks the native diagnostic pump without trusting the local owner latch.
--- @return boolean running
local function diagnostic_mailbox_is_running()
	local ok, running = pcall(HidDiagnosticMailbox.is_running)
	return ok and running == true
end


--- Reconciles only the keymap context for one action epoch.
--- This helper deliberately performs no logging, timer, canvas, or LLM work.
--- @param epoch table Opaque token returned by SyntheticInput.
--- @return boolean current True when epoch is still current.
local function observe_context_epoch(epoch)
	if epoch ~= SyntheticInput.current_action_epoch() then return false end
	if epoch ~= _last_context_epoch then
		TypedWordOwner.empty(CoreState, "unsure", false)
		LlmContext.reset(CoreState)
		CoreState.llm_private_mark = ""
		-- Deliberately not governed by hotstrings.arrow_resets_word or
		-- shortcut_resets_word. An epoch is an opaque token for "an Ergopti
		-- action handed output to Quartz": it does not say whether that output was
		-- an arrow, a shortcut, typed text or a paste of unknown length, so the
		-- only safe claim is an unknown boundary. Hotstring expansions are
		-- replacements, not actions, so they keep their own buffer handling; the
		-- arrows and chords of the Karabiner layers are foreign events and do
		-- follow the options in the keyDown tap.
		_action_preview_refresh_pending = false
		_last_context_epoch = epoch
	end
	return true
end


--- Observes one action epoch using Lua-only, constant-time state mutations.
--- This is the only action-epoch work permitted inside the keyDown eventtap.
--- @param epoch table Opaque token returned by SyntheticInput.
--- @return boolean current True when epoch is still current.
local function observe_action_epoch(epoch)
	if not observe_context_epoch(epoch) then return false end
	LLMBridge.observe_action_epoch(epoch)
	return true
end


--- Async action-listener entry point. It deliberately propagates reset failures
--- so the adapter applies its bounded retry/quarantine policy off the HID path.
--- @param epoch table Opaque action epoch.
local function reconcile_action_epoch_async(epoch)
	if not observe_context_epoch(epoch) then return true end
	if epoch == _last_action_epoch then return true end
	local reconciled = LLMBridge.reset_for_action_epoch(epoch)
	if not reconciled then
		-- A newer token superseded this callback. The adapter notices its own token
		-- changed and schedules the latest epoch; the stale one must not reopen it.
		if epoch ~= SyntheticInput.current_action_epoch() then return true end
		error("LLM action-epoch reset did not reconcile the current token", 0)
	end
	-- Physical typing can overtake the async listener. The HID callback still
	-- updates the authoritative buffer and hotstring preview while the LLM runtime
	-- is quarantined, but it deliberately cannot arm the prediction timer. Re-run
	-- the normal preview path here, off the eventtap, so every character typed in
	-- that window participates in the first post-recovery prediction.
	if _action_preview_refresh_pending then
		-- A window quarantine is independent from the action epoch. Do not consume
		-- its catch-up marker until both gates are actually open.
		if LLMBridge.is_runtime_available() and not _window_context_reconcile_pending then
			LLMBridge.update_preview(CoreState.buffer)
			if epoch ~= SyntheticInput.current_action_epoch() then return true end
			if LLMBridge.is_runtime_available() then _action_preview_refresh_pending = false end
		end
	end
	_last_action_epoch = epoch
	return true
end


--- Refreshes the preview and remembers when the LLM half was quarantined.
--- The async action listener consumes the marker after reopening the exact epoch.
--- @param buffer string Current authoritative typing buffer.
local function update_preview_with_action_recovery(buffer)
	if not LLMBridge.is_runtime_available() then
		_action_preview_refresh_pending = true
	end
	LLMBridge.update_preview(buffer)
end


--- Cancels a pending catch-up when navigation made the current buffer ineligible.
local function cancel_action_preview_recovery()
	_action_preview_refresh_pending = false
end


--- Discards every belief the driver holds about the text around the cursor.
---
--- Called after a keyDown outage — macOS silently disables an event tap whose
--- callback overruns the system timeout, and the user keeps typing into a driver
--- that no longer sees anything. Reviving the tap without this left the buffer
--- describing a line that no longer exists, so the next expansion sized its
--- backspaces against stale text and erased characters the user had just typed.
--- That is the second half of "my keystrokes get swallowed", and it outlives the
--- outage that caused it.
---
--- Declared HERE, above every caller. A Lua local's scope starts after its
--- declaration, so a copy placed further down would bind the never-assigned
--- GLOBAL in the error handler that needs it most.
local function reconcile_observed_context_async()
	if not _context_reconcile_pending then return end
	_context_reconcile_pending = false
	local quiet = _context_reconcile_quiet
	local keep_quarantined = _window_context_reconcile_pending
	local ok, result = xpcall(function()
		if keep_quarantined then return LLMBridge.reset_quarantined_context() end
		return LLMBridge.reconcile_observation_gap()
	end, debug.traceback)
	if not ok or result ~= true then
		-- Keep the runtime fail-closed; the watchdog will retry outside CGEventTap.
		_context_reconcile_pending = true
		Logger.error(LOG, "Typing-context reconciliation failed - %s.", tostring(result))
		return
	end
	_context_reconcile_quiet = false
	if not keep_quarantined
		and _action_preview_refresh_pending
		and LLMBridge.is_runtime_available()
	then
		-- The first key in the newly classified normal window was processed while
		-- the runtime latch was still closed. Replay the authoritative buffer once
		-- after reopening so its tooltip/LLM request is not missing until key #2.
		LLMBridge.update_preview(CoreState.buffer)
		if LLMBridge.is_runtime_available() and not _window_context_reconcile_pending then
			_action_preview_refresh_pending = false
		end
	end
	if quiet then
		Logger.debug(LOG, "Typing context invalidated after a focus transition.")
	else
		Logger.warn(LOG, "Typing context invalidated - keystrokes were missed.")
	end
end


--- Arms external reconciliation after the constant-time context close.
--- @param quiet boolean Log expected focus changes at DEBUG instead of WARNING.
local function arm_observed_context_reconcile(quiet)
	local was_pending = _context_reconcile_pending
	_context_reconcile_pending = true
	if quiet == true then
		if not was_pending then _context_reconcile_quiet = true end
	else
		_context_reconcile_quiet = false
	end
	if CoreState.processing_paused == true then return true end
	if _context_reconcile_timer and _context_reconcile_timer.timer ~= nil then return true end
	_context_reconcile_timer = nil
	_context_reconcile_generation = _context_reconcile_generation + 1
	local generation = _context_reconcile_generation
	local handle, committed = TimerScheduler.after(0, function()
		if generation ~= _context_reconcile_generation
			or CoreState.processing_paused == true then return end
		reconcile_observed_context_async()
	end)
	if handle and handle.timer ~= nil then
		_context_reconcile_timer = handle
		TimerScheduler.onSettled(handle, function()
			if _context_reconcile_timer == handle then
				_context_reconcile_timer = nil
			end
		end)
	end
	return committed == true
end


--- Fences and settles the exact reconciliation timer without consuming the
--- pending context intent. A refused native stop remains retryable by the next
--- PAUSE/RESUME attempt; TimerScheduler keeps its callback logically inert.
--- @return boolean settled
local function pause_observed_context_reconcile()
	_context_reconcile_generation = _context_reconcile_generation + 1
	local handle = _context_reconcile_timer
	if not handle then return true end
	if TimerScheduler.cancel(handle) ~= true then return false end
	if _context_reconcile_timer == handle then _context_reconcile_timer = nil end
	return true
end


--- Closes cursor/prediction state in O(1), then schedules external work after
--- the eventtap returns. The retained pending flag lets the watchdog retry if a
--- timer allocation fails without performing file/canvas work on the HID path.
local function invalidate_observed_context()
	if _one_shot_shift then _one_shot_shift.disarm() end
	CoreState.undoable = nil
	-- A key was missed: the buffer may no longer read what is on screen.
	TypedWordOwner.empty(CoreState, "gone", false)
	LlmContext.reset(CoreState)
	CoreState.llm_private_mark = ""
	cancel_action_preview_recovery()
	-- Not a word boundary: the cursor sits in territory we never observed, so
	-- word-anchored triggers must stay silent until a real terminator is seen.
	-- A tap outage loses the target and ordering proof. Replaying a submit key into
	-- an unknown context is unsafe, so revoke every still-reversible owner.
	TerminatorReplay.discard_pending("keyboard tap outage", true)
	LLMBridge.set_runtime_quarantined(true)
	arm_observed_context_reconcile(false)
end

--- Discards text observed before a pause boundary.
--- Physical keys pass through while paused, so neither side of that boundary
--- may reuse a buffer or word-start claim assembled in the other context.
local function discard_paused_text_context()
	if _one_shot_shift then _one_shot_shift.disarm() end
	if _tap_copy then _tap_copy:stop() end
	TypedWordOwner.empty(CoreState, "unsure", false)
	LlmContext.reset(CoreState)
	CoreState.llm_private_mark = ""
	cancel_action_preview_recovery()
end


--- Severs text ownership at a focus/title boundary without replaying an old-app
--- terminator into the new app. Reconciliation stays closed until AX says the
--- destination is known-normal; ignored/unknown destinations never reopen LLM.
--- After another application or window the next run starts a word, as on
--- Windows (a new focused control, _PrefixEnsureInputContext): an unknown start
--- let a mid-word rule beat the word-start mask that guards it, so « arrête »
--- typed after a window change became « arrute » (`rrê` > `rru` beat `arrê`).
--- Any other context change (a focused element, the cache's TTL) empties the
--- buffer but leaves the caret where it was, possibly mid-word: a browser's address bar
--- raises them while a word is typed, and a word start there made « ab »,
--- reset, « c » offer and fire « c’est » (maintainer report of 2026-12-09).
--- A title change of the same window and focused element keeps the typed
--- buffer and its start: emptying it there lost « ab » of « abc★ », which then
--- did not expand (maintainer report of 2026-12-09).
--- @param focus_moved boolean Whether the focus moved to another app or window.
--- @param field_kept boolean Whether only the title changed, every key seen.
local function invalidate_window_context(focus_moved, field_kept)
	CoreState.undoable = nil
	if not field_kept then
		TypedWordOwner.empty(CoreState, focus_moved and "elsewhere" or "unsure", focus_moved == true)
	elseif CoreState.llm_private_mark ~= "" then
		-- The mark goes below and the secret stays in the buffer.
		CoreState.typed_word_withheld = true
	end
	-- The AI reads the kept text too: an editor renames its window at the first
	-- key, and the prediction then missed the letters typed before.
	if not field_kept or CoreState.llm_private_mark ~= "" then LlmContext.reset(CoreState) end
	CoreState.llm_private_mark = ""
	cancel_action_preview_recovery()
	TerminatorReplay.discard_pending("window context changed", true)
	LLMBridge.set_runtime_quarantined(true)
	_window_context_reconcile_pending = true
	arm_observed_context_reconcile(true)
end





-- ==========================================
-- ==========================================
-- ======= 3/ Base API And Forwarding =======
-- ==========================================
-- ==========================================

--- Returns the current baseline inter-key delay threshold.
--- @return number The delay in seconds.
function M.get_base_delay()
	return CoreState.BASE_DELAY_SEC
end

--- Observers of the baseline delay. The override file stores each delay as an
--- offset of it, so whoever projects delays (the hotstring config) must project
--- them again when it changes.
local _base_delay_observers = {}

--- Registers a function called after every change of the baseline delay.
--- A false answer refuses the change: the previous baseline is put back.
--- @param observer function Called with no argument, returns true when it applied the change.
function M.on_base_delay_change(observer)
	assert(type(observer) == "function", "a base-delay observer is a function")
	_base_delay_observers[#_base_delay_observers + 1] = observer
end

--- Sets the baseline inter-key delay threshold used for all unmapped groups.
--- A value its shared value schema declaration refuses (a string, a negative
--- delay, past the maximum) fails fast with a log line: it was clamped to 0,
--- which means « no time limit », without a word.
--- @param secs number The new threshold in seconds.
--- @return boolean applied
function M.set_base_delay(secs)
	local ValueCheck = require("settings.engine.value_check")
	local checked = ValueCheck.check_value(ValueCheck.declaration(ValueCheck.KEY.HOTSTRINGS_EXPANSION_DELAY), secs)
	if not checked.ok then
		Logger.error(LOG, "Base delay '%s' refused (%s, %s..%s s).", tostring(secs), checked.reason,
			tostring(checked.min), tostring(checked.max))
		return false
	end
	local v = secs
	if LLMBridge.invalidate_hotstring_preview() ~= true then
		Logger.error(LOG, "Base-delay change refused because the active hotstring preview could not be revoked.")
		return false
	end
	local previous = CoreState.BASE_DELAY_SEC
	CoreState.BASE_DELAY_SEC = v
	for _, observer in ipairs(_base_delay_observers) do
		local called, applied = pcall(observer)
		if not called or applied ~= true then
			CoreState.BASE_DELAY_SEC = previous
			Logger.error(LOG, "Base-delay change refused because a delay owner could not apply it.")
			return false
		end
	end
	Logger.debug(LOG, "Base delay: %.3fs.", v)
	return true
end

--- Returns the pause after which the next key starts a new word.
--- @return number Seconds; 0 means the buffer is never reset by a pause.
function M.get_idle_reset_seconds()
	return CoreState.IDLE_RESET_SEC
end

--- Sets the pause after which the next key starts a new word.
--- @param secs number hotstrings.idle_reset_seconds; 0 disables the reset.
--- @return boolean committed False for a value that is not a non-negative number.
function M.set_idle_reset_seconds(secs)
	if not DelayRules.valid_idle_reset_seconds(secs) then
		Logger.error(LOG, "Idle reset refused: '%s' is not a non-negative number of seconds.", tostring(secs))
		return false
	end
	-- Both fields at once: the same projection recompute_word_timeout makes.
	CoreState.IDLE_RESET_SEC = secs
	CoreState.WORD_TIMEOUT_SEC = secs
	Logger.debug(LOG, "Idle reset: %gs.", secs)
	return true
end

--- Returns how many expansions (arrows) a chain of hotstrings may hold.
--- @return number Arrows; 1 means a single expansion, no cascade.
function M.get_cascade_max_arrows()
	return CoreState.CASCADE_MAX_ARROWS
end

--- Sets the longest chain of hotstrings.
--- @param arrows number hotstrings.cascade_max_arrows; a whole number from 1 (a single expansion) to 10.
--- @return boolean committed False for a value outside that range.
function M.set_cascade_max_arrows(arrows)
	if not HotstringCore.valid_cascade_max_arrows(arrows) then
		Logger.error(LOG, "Cascade arrow count refused: '%s' is not a whole number from 1 to 10.", tostring(arrows))
		return false
	end
	CoreState.CASCADE_MAX_ARROWS = arrows
	Logger.debug(LOG, "Cascade arrows: %d.", arrows)
	return true
end

--- Publishes « Je tape aussi en » and the disabled entries (hotstrings.typed_languages,
--- typed_languages_apps, disabled_entries); the languages apply at once, a
--- disabled-entry change needs the groups reloaded by its caller.
--- @param hotstrings table The three [hotstrings] leaves.
--- @return boolean committed
function M.set_language_settings(hotstrings)
	if hotstrings ~= nil and type(hotstrings) ~= "table" then
		Logger.error(LOG, "Typed-language settings refused: not a table.")
		return false
	end
	require("hotstrings.engine.expander.language_filter").publish(hotstrings)
	return true
end

--- Publishes the dictionary layer's settings (dictionary/engine/dictionary_layer.lua).
--- @param dictionary table The hotstrings.dictionary leaves; an absent one is its manifest default.
--- @return boolean committed
function M.set_dictionary_settings(dictionary)
	return DictionaryLayer.publish(dictionary or {})
end

--- Returns what a text typed by hand although a hotstring produces it does.
--- @return string "off", "reminder" or "strict".
M.get_reminder_mode = Reminder.mode

--- Sets what a text typed by hand although a hotstring produces it does.
--- @param mode string hotstrings.reminder_mode.
--- @return boolean committed False for a value that is not one of its modes.
M.set_reminder_mode = Reminder.set_mode

--- Publishes the hotstrings.typography settings (hotstrings/engine/dynamic/typography/layer.lua).
--- @param typography table Its leaves; an absent one is its manifest default.
--- @return boolean committed
function M.set_typography_settings(typography)
	return require("hotstrings.engine.dynamic.typography.typography_settings").publish(typography or {})
end

--- Returns whether a mouse click starts a new word.
--- @return boolean
function M.is_click_resets_word_enabled()
	return CoreState.click_resets_word == true
end

--- Sets whether a mouse click starts a new word.
--- @param enabled boolean hotstrings.click_resets_word.
--- @return boolean committed False for a non-boolean value.
function M.set_click_resets_word(enabled)
	if type(enabled) ~= "boolean" then
		Logger.error(LOG, "Click reset refused: '%s' is not a boolean.", tostring(enabled))
		return false
	end
	CoreState.click_resets_word = enabled
	Logger.debug(LOG, "Click starts a new word: %s.", tostring(enabled))
	return true
end

--- Returns whether a Backspace right after an expansion undoes it.
--- @return boolean
function M.is_backspace_restore_enabled()
	return CoreState.backspace_restore_enabled == true
end

--- Sets whether a Backspace right after an expansion undoes it. Off, that
--- Backspace is a plain Backspace; an undo record kept before is dropped.
--- @param enabled boolean hotstrings.backspace_restore_enabled.
--- @return boolean committed False for a non-boolean value.
function M.set_backspace_restore_enabled(enabled)
	if type(enabled) ~= "boolean" then
		Logger.error(LOG, "Backspace restore refused: '%s' is not a boolean.", tostring(enabled))
		return false
	end
	CoreState.backspace_restore_enabled = enabled
	if not enabled then CoreState.undoable = nil end
	Logger.debug(LOG, "Backspace restore: %s.", tostring(enabled))
	return true
end

--- Returns how long after an expansion a Backspace still undoes it.
--- @return number|nil Milliseconds.
function M.get_backspace_restore_window_ms()
	return CoreState.backspace_restore_window_ms
end

--- Sets how long after an expansion a Backspace still undoes it.
--- @param ms number hotstrings.backspace_restore_window_ms, within its declared range.
--- @return boolean committed False for a value the shared value check refuses.
function M.set_backspace_restore_window_ms(ms)
	local ValueCheck = require("settings.engine.value_check")
	local checked = ValueCheck.check_value(
		ValueCheck.declaration(ConfigKeys.KEY.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS), ms)
	if not checked.ok then
		Logger.error(LOG, "Backspace restore window refused: '%s' (%s).", tostring(ms), tostring(checked.reason))
		return false
	end
	CoreState.backspace_restore_window_ms = checked.value
	Logger.debug(LOG, "Backspace restore window: %d ms.", checked.value)
	return true
end

--- Returns whether an arrow key starts a new word.
--- @return boolean
function M.is_arrow_resets_word_enabled()
	return CoreState.arrow_resets_word == true
end

--- Sets whether an arrow key (any modifiers held) starts a new word.
--- @param enabled boolean hotstrings.arrow_resets_word.
--- @return boolean committed False for a non-boolean value.
function M.set_arrow_resets_word(enabled)
	if type(enabled) ~= "boolean" then
		Logger.error(LOG, "Arrow reset refused: '%s' is not a boolean.", tostring(enabled))
		return false
	end
	CoreState.arrow_resets_word = enabled
	Logger.debug(LOG, "Arrow starts a new word: %s.", tostring(enabled))
	return true
end

--- Returns whether a Cmd/Ctrl shortcut starts a new word.
--- @return boolean
function M.is_shortcut_resets_word_enabled()
	return CoreState.shortcut_resets_word == true
end

--- Sets whether a Cmd/Ctrl shortcut starts a new word.
--- @param enabled boolean hotstrings.shortcut_resets_word.
--- @return boolean committed False for a non-boolean value.
function M.set_shortcut_resets_word(enabled)
	if type(enabled) ~= "boolean" then
		Logger.error(LOG, "Shortcut reset refused: '%s' is not a boolean.", tostring(enabled))
		return false
	end
	CoreState.shortcut_resets_word = enabled
	Logger.debug(LOG, "Shortcut starts a new word: %s.", tostring(enabled))
	return true
end

--- Returns whether a tap-hold command, or a shortcut under a tap-hold or
--- navigation-layer hold, starts a new word.
--- @return boolean
function M.is_tap_hold_resets_word_enabled()
	return CoreState.tap_hold_resets_word == true
end

--- Sets whether a tap-hold command, or a shortcut under a tap-hold or
--- navigation-layer hold, starts a new word.
--- @param enabled boolean hotstrings.tap_hold_resets_word.
--- @return boolean committed False for a non-boolean value.
function M.set_tap_hold_resets_word(enabled)
	if type(enabled) ~= "boolean" then
		Logger.error(LOG, "Tap-hold reset refused: '%s' is not a boolean.", tostring(enabled))
		return false
	end
	CoreState.tap_hold_resets_word = enabled
	Logger.debug(LOG, "Tap-hold command starts a new word: %s.", tostring(enabled))
	return true
end

-- The modifiers that make shortcuts; Shift only types.
local SHORTCUT_FLAGS = { "cmd", "ctrl", "alt" }

--- The Cmd, Ctrl and Option flags of one event.
--- @param flags table|nil Quartz modifier flags.
--- @return table held Flag name → true.
local function shortcut_flags_of(flags)
	local held = {}
	for _, flag in ipairs(SHORTCUT_FLAGS) do
		if type(flags) == "table" and flags[flag] == true then held[flag] = true end
	end
	return held
end

--- Whether a tap-hold key's Ctrl, Cmd or Option hold is still down under these
--- flags: one of them is beyond what the hand held at its marker. Once none is,
--- the hold was released and the record is dropped, so the hand's own chords
--- follow shortcut_resets_word again.
--- @param flags table|nil Quartz modifier flags.
--- @return boolean
local function tap_hold_modifier_down(flags)
	local hand = CoreState.tap_hold_modifier_hand
	if hand == nil then return false end
	for flag in pairs(shortcut_flags_of(flags)) do
		if not hand[flag] then return true end
	end
	CoreState.tap_hold_modifier_hand = nil
	return false
end

--- Follows a modifier edge for the tap-hold modifier record: the release of the
--- hold's modifiers is the hold's end (Karabiner sends no marker for it).
--- Runs inside the flagsChanged eventtap: in-memory work only.
--- @param flags table|nil Quartz modifier flags after the edge.
function M.observe_modifier_edge(flags)
	tap_hold_modifier_down(flags)
end

--- Applies one Karabiner marker to the word state. A tap-hold command applies
--- its option at once (its keys may be no shortcut at all) and lends it to the
--- shortcut that carries it; the navigation layer lends it to every shortcut
--- struck while it is on. A Ctrl, Cmd or Option hold is led by the untagged
--- context-menu key, whose flags are the hand's own modifiers: every shortcut
--- carrying another one of them is the hold's until its modifiers go up.
--- Runs inside the eventtap that claimed the marker: in-memory work only.
--- @param signal string A control sentinel signal.
--- @param flags table|nil The marker's modifier flags.
function M.observe_tap_hold_signal(signal, flags)
	if signal == ControlSentinels.TAP_HOLD_MODIFIER then
		-- A second hold under the first: the hand holds at most what both saw.
		local hand, previous = shortcut_flags_of(flags), CoreState.tap_hold_modifier_hand
		if previous ~= nil then
			for flag in pairs(hand) do
				if not previous[flag] then hand[flag] = nil end
			end
		end
		CoreState.tap_hold_modifier_hand = hand
	elseif signal == ControlSentinels.TAP_HOLD_COMMAND then
		local resets = CoreState.tap_hold_resets_word == true
		if resets then
			TypedWordOwner.empty(CoreState, "unsure", true)
		end
		CoreState.tap_hold_command_pending = true
		-- One line per marker, written after the eventtap returns, which the
		-- field run counts: the tagged F20 reached Ergopti before its chord.
		SyntheticInput.defer_after_callback("tap-hold marker log", function()
			Logger.debug(LOG, "Tap-hold command marker received (word reset: %s).", resets and "yes" or "no")
		end)
	elseif signal == ControlSentinels.NAV_LAYER_ENTERED then
		CoreState.nav_layer_active = true
	elseif signal == ControlSentinels.NAV_LAYER_EXITED then
		CoreState.nav_layer_active = false
	end
end

-- In-memory flags only, so the keyed slot is taken at load: a reload replaces
-- it, and the sentinels it reads are claimed whether or not the tap runs.
ControlSentinels.set_listener("keymap.tap_hold_word_reset", M.observe_tap_hold_signal)

-- The word-reset policy is neutral in state.lua; this module owns it and seeds
-- it from the features manifest through its own setters, which refuse an
-- invalid default with an ERROR and keep the neutral policy.
M.set_idle_reset_seconds(M.DEFAULT_STATE.idle_reset_seconds)
M.set_cascade_max_arrows(M.DEFAULT_STATE.cascade_max_arrows)
M.set_click_resets_word(M.DEFAULT_STATE.click_resets_word)
MagicKeySpace.install(M, CoreState)
M.set_magic_key_space_enabled(M.DEFAULT_STATE.magic_key_space_enabled)
require("hotstrings.engine.matcher.typed_sums").install(M, CoreState, M.DEFAULT_STATE.typed_sums_enabled)
M.set_backspace_restore_enabled(M.DEFAULT_STATE.backspace_restore_enabled)
M.set_backspace_restore_window_ms(M.DEFAULT_STATE.backspace_restore_window_ms)
M.set_arrow_resets_word(M.DEFAULT_STATE.arrow_resets_word)
M.set_shortcut_resets_word(M.DEFAULT_STATE.shortcut_resets_word)
M.set_tap_hold_resets_word(M.DEFAULT_STATE.tap_hold_resets_word)
M.set_reminder_mode(M.DEFAULT_STATE.reminder_mode)

--- Returns the side of the last shift key pressed.
--- @return string|nil "left", "right", or nil if Shift is not held.
function M.get_shift_side()
	return CoreState.shift_side
end

--- Returns the current magic-key character (e.g. "★").
--- @return string
function M.get_trigger_char()
	return CoreState.magic_key or M.DEFAULT_STATE.trigger_char
end

--- Arms the same one-shot owner for a Karabiner tap or a gesture action.
--- @return boolean accepted
function M.arm_one_shot_shift()
	if not _started or CoreState.processing_paused == true or not SyntheticInput.admission_open() then return false end
	local remap = package.loaded["keyboard.engine"]
	assert(type(remap) == "table" and type(remap.get_sticky_timeout) == "function",
		"one-shot Shift requires the initialized remap configuration")
	-- The engine boundary: 0 is no time limit, anything else refused fails fast.
	local timeout_ms = remap.get_sticky_timeout()
	assert(require("tap_hold.engine.one_shot_timeout").is_valid(timeout_ms), "invalid one-shot Shift timeout")
	_one_shot_shift.arm(timeout_ms / 1000)
	return true
end

--- Pauses eventtap processing — all keystrokes pass through unmodified.
--- @return boolean committed
function M.pause_processing()
	_user_hotstring_lifecycle = {}
	CoreState.processing_paused = true
	TemplateRuntime.stop("paused")
	-- A dead key pending in the emulation must not compose after the resume.
	LayoutEmulation.drop_pending_dead_key()
	discard_paused_text_context()
	if pause_observed_context_reconcile() ~= true then
		Logger.error(LOG, "Processing pause retained an exact context-reconcile timer.")
		return false
	end
	Logger.debug(LOG, "Processing paused.")
	return true
end

--- Resumes eventtap processing after a pause.
--- @return boolean committed
function M.resume_processing()
	discard_paused_text_context()
	if pause_observed_context_reconcile() ~= true then
		Logger.error(LOG, "Processing resume is blocked by context-reconcile cleanup debt.")
		return false
	end
	CoreState.processing_paused = false
	if _context_reconcile_pending and arm_observed_context_reconcile(
		_context_reconcile_quiet) ~= true then
		CoreState.processing_paused = true
		pause_observed_context_reconcile()
		Logger.error(LOG, "Processing resume could not re-arm pending context reconciliation.")
		return false
	end
	Logger.debug(LOG, "Processing resumed.")
	return true
end

--- Returns true when the eventtap is currently paused.
--- @return boolean
function M.is_processing_paused()
	return CoreState.processing_paused
end

-- The Ergopti fields that record raw keys and have the focus now (owner -> true).
local _recording_fields = {}

--- Withholds the layout emulation and the hotstrings while an Ergopti field
--- that records a trigger, a key or a shortcut has the focus (maintainer
--- decision of 2026-11-25): that field receives the raw keys, every other
--- Ergopti field types like any other application. Each field holds its own
--- claim, so one field losing the focus never frees another's.
--- @param owner string The recording field, e.g. "hotstring_editor".
--- @param held boolean Whether that field has the focus.
function M.set_recording_field(owner, held)
	assert(type(owner) == "string" and owner ~= "", "set_recording_field: owner must be a non-empty string")
	assert(type(held) == "boolean", "set_recording_field: held must be a boolean")
	_recording_fields[owner] = held or nil
	local any_held = next(_recording_fields) ~= nil
	if any_held == CoreState.recording_field_held then return end
	CoreState.recording_field_held = any_held
	-- The typed text before or during the recording is not the text the next
	-- key continues, and a dead key pending in the emulation must not compose
	-- into the recorded keys.
	LayoutEmulation.drop_pending_dead_key()
	discard_paused_text_context()
	Logger.debug(LOG, "Recording field %s: emulation and hotstrings %s.", owner,
		any_held and "withheld" or "restored")
end

--- Whether an Ergopti recording field has the focus.
--- @return boolean
function M.is_recording_field_held()
	return CoreState.recording_field_held == true
end

--- Returns the opaque input lifecycle shared by callback-owned hotstring work.
--- Registry changes and stop/pause revoke it even when settings return to their prior values.
--- @return table token Current immutable generation identity.
function M.current_hotstring_lifecycle()
	return _user_hotstring_lifecycle
end

--- Sets the per-group delay threshold for the given key.
--- Only keys present in DELAYS_DEFAULT are accepted; unknown keys are silently ignored.
--- @param key string The group identifier (must be a key of DELAYS_DEFAULT).
--- @param val number The new threshold in seconds.
function M.set_delay(key, val)
	if M.DELAYS_DEFAULT[key] == nil then return false end
	if LLMBridge.invalidate_hotstring_preview() ~= true then
		Logger.error(LOG, "Delay change refused because the active hotstring preview could not be revoked.")
		return false
	end

	CoreState.DELAYS[key] = math.max(0, tonumber(val) or M.DELAYS_DEFAULT[key])
	Logger.debug(LOG, "Delay '%s': %.3fs.", key, CoreState.DELAYS[key])

	-- Recompute WORD_TIMEOUT_SEC whenever any delay changes — factors in the
	-- per-section overrides too (see CoreState.recompute_word_timeout).
	CoreState.recompute_word_timeout()
	return true
end



--- Globally reassigns the magic expansion key (the "★" character by default).
--- Registry.update_trigger_char owns the write to CoreState.magic_key because
--- it needs the previous value to rename every affected mapping. Do not
--- pre-assign CoreState.magic_key here — Registry handles it atomically.
--- @param char string The new trigger character (must be a non-empty string).
function M.set_trigger_char(char)
	local valid, reason = Terminators.validate_character(char)
	if not valid then
		Logger.warn(LOG, "set_trigger_char: candidate refused (%s).", tostring(reason))
		return false
	end
	if LLMBridge.invalidate_hotstring_preview() ~= true then
		Logger.error(LOG, "Trigger-key change refused because the active hotstring preview could not be revoked.")
		return false
	end
	if Registry.update_trigger_char(char) ~= true then
		Logger.error(LOG, "Trigger-key change refused because the registry did not commit.")
		return false
	end
	Logger.debug(LOG, "Trigger char: '%s'.", char)
	return true
end

--- Ignores a specific window title from hotstring processing.
--- @param title string The exact window title to ignore.
function M.ignore_window_title(title)
	if type(title) == "string" and not CoreState.ignored_window_titles[title] then
		CoreState.ignored_window_titles[title] = true
		km_utils.ignored_window_rules_changed()
	end
end

--- Ignores windows whose title matches a Lua pattern.
--- @param pattern string A Lua pattern matched against window titles.
function M.ignore_window_pattern(pattern)
	if type(pattern) == "string" then
		table.insert(CoreState.ignored_window_patterns, pattern)
		km_utils.ignored_window_rules_changed()
	end
end

--- Registers a keystroke interceptor called before the expansion engine.
--- Return "consume" to swallow the event, "suppress" to skip triggers.
--- @param fn function The interceptor callback.
function M.register_interceptor(fn)
	if type(fn) == "function" then
		table.insert(CoreState.interceptors, fn)
	end
end

--- Registers a custom preview provider called by the LLM bridge on each keystroke.
--- Return a non-nil value to display a custom tooltip; return nil to fall through.
--- @param fn function The provider callback.
function M.register_preview_provider(fn)
	if type(fn) == "function" then
		table.insert(CoreState.preview_providers, fn)
	end
end

-- Exact visible-action lease queried by interceptor-backed preview providers.
-- The tooltip owns physical visibility; the bridge owns the buffer/action pair.
M.owns_visible_magic_action = LLMBridge.owns_visible_magic_action
M.invalidate_hotstring_preview = LLMBridge.invalidate_hotstring_preview

--- Wraps a registry mutation with a prospective/visible preview fence.
--- @param fn function Registry mutation.
--- @param changes_source boolean|nil Whether this mutation can change replacement admission.
--- @return function wrapped
local function preview_fenced_registry_mutation(fn)
	return function(...)
		_user_hotstring_lifecycle = {}
		if LLMBridge.invalidate_hotstring_preview() ~= true then
			Logger.error(LOG, "Registry mutation refused because the active hotstring preview could not be revoked.")
			return false
		end
		return fn(...)
	end
end

-- ── Registry proxies ─────────────────────────────────────────────────────────

M.add                   = preview_fenced_registry_mutation(Registry.add)
M.load_file             = preview_fenced_registry_mutation(Registry.load_file)
M.load_toml             = preview_fenced_registry_mutation(Registry.load_toml)
-- The hotstring editor reloads the personal group after each save; disable and
-- load run as one registry transaction that keeps the old mappings on failure.
M.reload_toml           = preview_fenced_registry_mutation(Registry.reload_toml)
-- A layout extension installed or removed moves a bundled category to another
-- file, or removes a pack's group, without a driver reload (extension_live).
M.reroute_toml          = preview_fenced_registry_mutation(Registry.reroute_toml)
M.unregister_group      = preview_fenced_registry_mutation(Registry.unregister_group)
M.replace_personal_source = preview_fenced_registry_mutation(Registry.replace_personal_source)
-- Exposed so the hotstring editor can show the personal source default (the
-- single source kept in sync with _shared/hotstrings/data/catalogue/priority.json) instead of
-- hardcoding it in the UI.
M.source_priority       = Registry.source_priority
M.personal_file_scope_binding = Registry.personal_file_scope_binding
M.capture_publication_owner = Registry.capture_publication_owner
M.is_section_enabled    = Registry.is_section_enabled
M.migrate_legacy_section_settings = Registry.migrate_legacy_section_settings
M.disable_section       = preview_fenced_registry_mutation(Registry.disable_section)
M.enable_section        = preview_fenced_registry_mutation(Registry.enable_section)
-- Batch form. The menu toggles every section of a group at once, and routing that
-- through the single-section API rebuilt the group once per section.
M.set_sections_enabled  = preview_fenced_registry_mutation(Registry.set_sections_enabled)
-- Multi-group batch form used by whole-tree menu actions. One exact boolean
-- commitment covers every setting and live registry rebuild in the click.
M.set_groups_sections_enabled = preview_fenced_registry_mutation(Registry.set_groups_sections_enabled)
M.set_category_scope_enabled = preview_fenced_registry_mutation(Registry.set_category_scope_enabled)
M.apply_hotstring_preferences = preview_fenced_registry_mutation(Registry.apply_hotstring_preferences)
M.get_sections          = Registry.get_sections
M.get_meta_description  = Registry.get_meta_description
M.set_group_context     = Registry.set_group_context
M.set_post_load_hook    = Registry.set_post_load_hook
M.disable_group         = preview_fenced_registry_mutation(Registry.disable_group)
M.is_group_enabled      = Registry.is_group_enabled
M.list_groups           = Registry.list_groups
M.palette_mappings      = Registry.palette_mappings
M.list_toml_groups      = Registry.list_toml_groups
M.register_lua_group    = preview_fenced_registry_mutation(Registry.register_lua_group)
M.registry_transaction = preview_fenced_registry_mutation(Registry.registry_transaction)
M.with_hotstring_delays = preview_fenced_registry_mutation(Registry.with_hotstring_delays)
M.hotstring_delay_inventory = Registry.hotstring_delay_inventory
M.enable_group          = preview_fenced_registry_mutation(Registry.enable_group)
M.sort_mappings         = preview_fenced_registry_mutation(Registry.sort_mappings)
M.defer_sort            = Registry.defer_sort
M.flush_sort            = Registry.flush_sort
M.collision_report      = Registry.collision_report

M.is_repeat_feature_enabled  = Registry.is_repeat_feature_enabled
M.set_repeat_feature_enabled = preview_fenced_registry_mutation(Registry.set_repeat_feature_enabled)

M.set_terminator_enabled   = preview_fenced_registry_mutation(Registry.set_terminator_enabled)
M.set_terminators_enabled  = preview_fenced_registry_mutation(Registry.set_terminators_enabled)
M.is_terminator_enabled    = Registry.is_terminator_enabled
M.set_terminators_consume  = preview_fenced_registry_mutation(Registry.set_terminators_consume)
M.is_terminator_consume    = Registry.is_terminator_consume
M.get_terminator_defs      = Registry.get_terminator_defs
M.validate_custom_terminator = Registry.validate_custom_terminator
local add_custom_terminator_fenced = preview_fenced_registry_mutation(
	Registry.add_custom_terminator)
function M.add_custom_terminator(...)
	if Terminators.validate_custom_terminator(...) ~= true then return false end
	return add_custom_terminator_fenced(...)
end
M.remove_custom_terminator = preview_fenced_registry_mutation(Registry.remove_custom_terminator)


-- ── LLM bridge proxies ───────────────────────────────────────────────────────

M.set_llm_model              = LLMBridge.set_llm_model
M.set_llm_configuration_model = LLMBridge.set_llm_configuration_model
M.set_llm_display_model_name = LLMBridge.set_llm_display_model_name
M.set_llm_context_length     = LLMBridge.set_llm_context_length
M.set_llm_reset_on_nav       = LLMBridge.set_llm_reset_on_nav
M.set_llm_temperature        = LLMBridge.set_llm_temperature
M.set_llm_max_words          = LLMBridge.set_llm_max_words
M.set_llm_min_words          = LLMBridge.set_llm_min_words
M.set_llm_backend_name       = LLMBridge.set_llm_backend_name
M.set_llm_num_predictions    = LLMBridge.set_llm_num_predictions
M.set_llm_show_info_bar      = LLMBridge.set_llm_show_info_bar
M.set_llm_pred_indent        = LLMBridge.set_llm_pred_indent
M.set_llm_sequential_mode    = LLMBridge.set_llm_sequential_mode
M.set_llm_val_modifiers      = LLMBridge.set_llm_val_modifiers
M.set_llm_nav_modifiers      = LLMBridge.set_llm_nav_modifiers
M.get_llm_enabled            = LLMBridge.get_llm_enabled
M.get_llm_runtime_setting    = LLMBridge.get_llm_runtime_setting
M.set_llm_disabled_apps      = LLMBridge.set_llm_disabled_apps
M.set_llm_app_profile_overrides = LLMBridge.set_llm_app_profile_overrides
M.set_llm_enabled            = LLMBridge.set_llm_enabled
M.set_llm_after_hotstring    = LLMBridge.set_llm_after_hotstring
M.set_llm_while_hotstring_tooltip = LLMBridge.set_llm_while_hotstring_tooltip
M.set_llm_debounce           = LLMBridge.set_llm_debounce
M.set_llm_min_request_interval = LLMBridge.set_llm_min_request_interval
M.set_llm_auto_raise_temp    = LLMBridge.set_llm_auto_raise_temp
M.set_llm_streaming              = LLMBridge.set_llm_streaming
M.set_llm_streaming_multi        = LLMBridge.set_llm_streaming_multi
M.set_llm_url_bar_filter_enabled      = LLMBridge.set_llm_url_bar_filter_enabled
M.set_llm_secure_field_filter_enabled = LLMBridge.set_llm_secure_field_filter_enabled
M.set_llm_instant_on_word_end         = LLMBridge.set_llm_instant_on_word_end
M.set_llm_inline_autotype             = LLMBridge.set_llm_inline_autotype
M.set_llm_agent_system1               = LLMBridge.set_llm_agent_system1
M.set_llm_agent_system2               = LLMBridge.set_llm_agent_system2
M.set_llm_agent_mode                  = LLMBridge.set_llm_agent_mode
M.set_llm_agent_disabled_apps         = LLMBridge.set_llm_agent_disabled_apps

M.set_preview_enabled             = LLMBridge.set_preview_enabled
M.set_preview_star_enabled        = LLMBridge.set_preview_star_enabled
M.set_preview_autocorrect_enabled = LLMBridge.set_preview_autocorrect_enabled
M.set_preview_ai_enabled          = LLMBridge.set_preview_ai_enabled
M.set_preview_colored_tooltips    = LLMBridge.set_preview_colored_tooltips
M.set_preview_category_glyphs     = LLMBridge.set_preview_category_glyphs
M.set_preview_announcements       = LLMBridge.set_preview_announcements

M.trigger_prediction = LLMBridge._perform_llm_check
M.request_manual_prediction = LLMBridge.request_manual_prediction
M.test_prediction = LLMBridge.test_prediction
M.request_prompt_prediction = LLMBridge.request_prompt_prediction
M.toggle_live_prompt = LLMBridge.toggle_live_prompt
M.set_live_prompt    = LLMBridge.set_live_prompt
M.get_live_prompt    = LLMBridge.get_live_prompt
M.request_tone_step = LLMBridge.request_tone_step
M.request_screen_answers = LLMBridge.request_screen_answers
M.request_selection_translation = LLMBridge.request_selection_translation
M.request_agent_selection = LLMBridge.request_agent_selection
M.request_agent_command = LLMBridge.request_agent_command
M.toggle_agent_auto = LLMBridge.toggle_agent_auto
M.reset_predictions  = LLMBridge.reset_predictions
-- Configuration retires prediction identity without reopening quarantined input.
M.reset_predictions_for_configuration = LLMBridge.reset_quarantined_context
M.reset_predictions_for_pause = LLMBridge.reset_predictions_for_pause

M.classify_trigger   = Registry.classify_trigger
M.has_exact_trigger  = Registry.has_exact_trigger
M.is_known_trigger   = Registry.is_known_trigger
-- The group name personal hotstrings are registered under. infra/personal_hotstrings
-- loads the file with it at boot and hotstrings/ui/hotstring_editor reloads the SAME file with
-- it on save. Exported so the two cannot drift: reloading under a different name
-- left both copies alive, and the sort tie-break handed the win to whichever loaded
-- first — always the boot one — so an edited hotstring kept expanding to its old text.
M.PERSONAL_GROUP_NAME = require("hotstrings.engine.catalogue.files").PERSONAL_CATEGORY

M.has_trigger_prefix = Registry.has_trigger_prefix
M.has_trigger_suffix = Registry.has_trigger_suffix

--- The last word typed, as it reads on screen, for a new hotstring.
--- @return string|nil word
function M.last_typed_word()
	return TypedWordOwner.find(CoreState)
end

--- Suppresses rescan for a short window so dynamic-hotstring injectors
--- (personal_info, rules_engine) can issue their synthetic keystrokes without
--- triggering a parallel hotstring expansion on the same buffer content.
--- @param duration number|nil Suppression window in seconds (default 0.5 s).
function M.suppress_rescan(duration)
	-- The caller types a text it does not describe over the buffer's trigger.
	TypedWordOwner.leave(CoreState, "gone")
	CoreState.buffer = ""
	CoreState.suppress_rescan(duration)
	-- External fallback emitters do not supply a logical edit; forget the
	-- independent context rather than infer what their output changed.
	LlmContext.reset(CoreState)
end

--- Centralized entry point for external modules (rules_engine, personal_info)
--- to emit synthetic keystrokes and accurately sync the core buffer.
---
--- `is_private` is NOT optional decoration: it is the only channel through which
--- a dynamic injector can tell the keystats that what it just emitted is a
--- secret. perform_text_replacement forwards it to notify_synthetic, which keeps
--- the discard markers intact and redacts only what it persists. Omitting it —
--- which this function structurally forced, by stopping one argument short —
--- means an @-tag expansion of an SSN, IBAN, card or phone number is recorded
--- verbatim in a 14-day log, while the injectors above it carry comments
--- asserting that exact plaintext must never reach the log.
--- @param deletes integer Codepoints to erase before injecting.
--- @param result_text string Logical text the buffer must end up holding.
--- @param emit_action function Emitter returning (count, emitted[, logical]).
--- @param source_variant string|nil Telemetry variant tag.
--- @param is_private boolean|nil True when the payload is PII and must be redacted.
--- @param publication table|nil Retained programmable output guards.
--- @param target table|userdata|nil Exact captured target for guarded publication.
function M.inject_dynamic(deletes, result_text, emit_action, source_variant, is_private, publication, target)
	local next_buffer, splice_error =
		text_utils.replace_utf8_tail(CoreState.buffer, deletes, result_text)
	if next_buffer == nil then
		Logger.error(LOG, "Dynamic replacement cursor context is invalid; output rejected: %s.",
			tostring(splice_error))
		TypedWordOwner.empty(CoreState, "gone", false)
		LlmContext.reset(CoreState)
		CoreState.llm_private_mark = ""
		local cleanup_ok, cleanup_result = xpcall(LLMBridge.reset_predictions, debug.traceback)
		if not cleanup_ok or cleanup_result ~= true then
			Logger.error(LOG, "Dynamic replacement context cleanup did not commit (result: %s).",
				tostring(cleanup_result))
		end
		return false
	end

	return Expander.perform_text_replacement(
		deletes,
		emit_action,
		function()
			CoreState.buffer = next_buffer
			LlmContext.replace_tail(CoreState, deletes, result_text)
		end,
		true, -- is_final (suppress rescan)
		false, -- is_ignored
		"hotstring",
		source_variant,
		is_private, nil, target, publication
	)
end

--- Applies the canonical programmable-family delay through the existing owner.
--- @param seconds number Nonnegative activation interval.
--- @return boolean committed
function M.set_user_hotstring_time_activation(seconds)
	if type(seconds) ~= "number" or seconds < 0 or seconds ~= seconds or seconds == math.huge then return false end
	_user_hotstring_lifecycle = {}
	local sections = CoreState.SECTION_DELAYS.dynamichotstrings
	if not sections then sections = {}; CoreState.SECTION_DELAYS.dynamichotstrings = sections end
	sections.user_code = seconds
	CoreState.recompute_word_timeout()
	return true
end

--- Returns whether ordinary registered mappings already own this magic action.
--- @param buffer string Text preceding the physical magic event.
--- @return boolean owned
function M.has_registered_magic_action(buffer)
	local resolution = Expander.resolve_magic_action(buffer)
	return resolution ~= nil and #resolution.attempts > 0
end

--- Captures the exact input, lifecycle and classified native destination.
--- @param rule table Admitted programmable suffix descriptor.
--- @return table|nil capture
function M.capture_user_hotstring(rule)
	if not _started or CoreState.processing_paused == true
		or not SyntheticInput.admission_open() then return nil end
	local destination = km_utils.capture_text_destination()
	if not destination or CoreState.buffer:sub(-#rule.suffix) ~= rule.suffix
		or M.has_registered_magic_action(CoreState.buffer) then return nil end
	if CoreState.mapping_delay_remaining({ group = "dynamichotstrings", section = require("settings.engine.keys").LEAF.USER_CODE },
		_user_hotstring_elapsed, 1) ~= true then return nil end
	return { lifecycle = _user_hotstring_lifecycle, input = _user_hotstring_input,
		epoch = SyntheticInput.current_action_epoch(), buffer = CoreState.buffer,
		destination = destination, magic = M.get_trigger_char() }
end

--- Whether a dynamic rule the magic key completes is within its expansion
--- delay, as Windows (TimeActivationSeconds) and Linux (within_delay) gate the
--- date hotstrings: the gap from the preceding physical key to the magic key,
--- under the dynamic family's delay for the rule's section.
--- @param section string The rule's section (date_fr, date, ...).
--- @param elapsed number|nil Seconds since the preceding physical key; nil fails closed.
--- @return boolean allowed
function M.dynamic_rule_within_delay(section, elapsed)
	return CoreState.mapping_delay_remaining({ group = "dynamichotstrings", section = section }, elapsed, 1) == true
end

--- Admits a deferred programmable action only for its original cursor context.
--- @param capture table Exact receipt returned by capture_user_hotstring().
--- @return boolean current
function M.owns_user_hotstring(capture)
	return type(capture) == "table" and _started == true
		and CoreState.processing_paused ~= true and SyntheticInput.admission_open()
		and capture.lifecycle == _user_hotstring_lifecycle
		and capture.input == _user_hotstring_input
		and capture.epoch == SyntheticInput.current_action_epoch()
		and capture.buffer == CoreState.buffer and capture.magic == M.get_trigger_char()
		and km_utils.owns_text_destination(capture.destination) == true
end

--- Checks the original physical owner after its own logical buffer commit.
--- @param capture table Programmable input receipt.
--- @return boolean current
function M.owns_user_hotstring_publication_cached(capture)
	local destination = km_utils.capture_text_destination()
	return type(capture) == "table" and _started == true and CoreState.processing_paused ~= true
		and SyntheticInput.admission_open() and capture.lifecycle == _user_hotstring_lifecycle
		and capture.input == _user_hotstring_input and capture.magic == M.get_trigger_char()
		and M.is_group_enabled("dynamichotstrings") == true and destination ~= nil
		and destination.generation == capture.destination.generation
		and destination.pid == capture.destination.pid and destination.window_id == capture.destination.window_id
		and destination.element == capture.destination.element
end

--- Probes native destination only outside the raw event tap.
--- @param capture table Programmable input receipt.
--- @return boolean current
function M.owns_user_hotstring_publication(capture)
	return M.owns_user_hotstring_publication_cached(capture) == true
		and km_utils.owns_text_destination(capture.destination) == true
		and M.owns_user_hotstring_publication_cached(capture) == true
end

--- Retains exact native output, scheduler cleanup and clipboard debt settlement.
--- @param transaction table Synthetic replacement transaction.
--- @param capture table Original physical owner.
--- @return table receipt Strict asynchronous cancellation and settlement ports.
local function publication_receipt(transaction, capture)
	local callbacks, notified, observers_ready = {}, false, true
	local receipt = {}
	function receipt.is_settled()
		if transaction.completed ~= true or km_utils.publication_clipboard_settled(transaction) ~= true then return false end
		for _, batch in ipairs(transaction.batches) do
			if batch.paced_owner and batch.paced_owner.timer ~= nil then return false end
		end
		return true
	end
	local function notify()
		if notified or receipt.is_settled() ~= true then return end
		notified = true
		if transaction.completion_status ~= "complete" and capture.input == _user_hotstring_input then
			TypedWordOwner.leave(CoreState, "gone")
			CoreState.buffer, CoreState.llm_private_mark = "", ""
			LlmContext.reset(CoreState)
			CoreState.start_is_word_boundary = false
			CoreState.start_is_line_start = false
		end
		for _, callback in ipairs(callbacks) do callback(transaction.completion_status) end
	end
	function receipt.on_settled(callback)
		if type(callback) ~= "function" then return false end
		if notified then callback(transaction.completion_status); return true end
		callbacks[#callbacks + 1] = callback
		notify()
		return observers_ready
	end
	function receipt.cancel()
		if transaction.completed ~= true then pcall(SyntheticInput.cancel, transaction) end
		if transaction.completed == true then km_utils.cancel_publication_clipboard(transaction) end
		notify()
		return receipt.is_settled() == true
	end
	local observed = pcall(SyntheticInput.on_complete, transaction, function()
		local ok, registered = pcall(km_utils.observe_publication_clipboard, transaction, notify)
		if not ok or registered ~= true then observers_ready = false end
		notify()
	end)
	if not observed then observers_ready = false end
	for _, batch in ipairs(transaction.batches) do
		local owner = batch.paced_owner
		if owner and owner.timer then
			local ok, registered = pcall(TimerScheduler.onSettled, owner.timer, notify)
			if not ok or registered ~= true then observers_ready = false end
		end
	end
	local ok, registered = pcall(km_utils.observe_publication_clipboard, transaction, notify)
	if not ok or registered ~= true then observers_ready = false end
	return receipt, observers_ready
end

--- Commits one admitted user result through the ordinary replacement owner.
--- @param result string|boolean Replacement, action acknowledgement or cancellation.
--- @param capture table Original input owner.
--- @param rule table Original suffix descriptor.
--- @param admit function|nil Full retained source/generation guard for completion.
--- @param publication table|nil Independent guards surviving callback completion.
--- @return boolean committed Native publication accepted.
--- @return table|nil receipt Actual output and cleanup settlement owner.
function M.commit_user_hotstring(result, capture, rule, admit, publication)
	if admit then
		if admit() ~= true then return false end
	elseif M.owns_user_hotstring(capture) ~= true then return false end
	if result == true then return true end
	local deletes, replacement = utf8.len(rule.suffix), result
	if result == false then deletes, replacement = 0, capture.magic end
	local guarded = result ~= false and publication or nil
	local committed, transaction = M.inject_dynamic(deletes, replacement, function()
		return km_utils.emit_text(replacement)
	end, "user_dynamic", true, guarded, guarded and capture.destination.app or nil)
	if guarded and transaction ~= nil then
		local receipt, observed = publication_receipt(transaction, capture)
		return committed == true and observed == true, receipt
	end
	return committed == true
end

--- Starts a provenance-bearing replacement transaction for an external injector.
--- Must be called before the first synthetic event and sealed after the final
--- event has been queued. Every producer gets a fresh generation; elapsed time
--- is never used as transaction identity.
---
--- Arming only: does NOT emit any keystroke. The caller is responsible for
--- also calling suppress_rescan() and keystats.notify_synthetic() to complete
--- the synthetic-injection contract (see docs/memory §synthetic).
---
--- @param deletes number Retained for compatibility with legacy callers.
--- @param text string Retained for compatibility with legacy callers.
--- @param pastes number|nil Retained for compatibility with legacy callers.
--- @return table transaction SyntheticInput transaction handle.
function M.arm_synthetic(deletes, text, pastes)
	local transaction = SyntheticInput.begin("external_replacement", "replacement")
	return transaction
end

--- Runs `fn` inside the explicit external transaction returned by arm_synthetic.
--- @param transaction table SyntheticInput transaction handle.
--- @param fn function Injection callback.
--- @return ... Return values from fn.
function M.with_synthetic_transaction(transaction, fn, ...)
	return SyntheticInput.with_transaction(transaction, fn, ...)
end

--- Seals an external transaction after its final event has been queued.
--- @param transaction table SyntheticInput transaction handle.
function M.finish_synthetic(transaction)
	SyntheticInput.seal(transaction)
end


--- Cancels an external transaction whose producer failed before handoff.
--- Every event already built under the transaction is discarded atomically.
--- @param transaction table SyntheticInput transaction handle.
--- @return boolean changed False when the transaction was already terminal.
function M.cancel_synthetic(transaction)
	return SyntheticInput.cancel(transaction)
end


-- ── Perf telemetry proxies ───────────────────────────────────────────────────
-- Exposed on M so the Hammerspoon console can toggle sampling and read the
-- per-bucket p50/p99/max stats without having to `require("core.logger.engine.perf")` by
-- hand. Sampling defaults to disabled so production typing pays no cost;
-- `M.perf_enable(true)` arms it, `M.perf_report_all()` emits the summary.

--- Enables or disables latency sampling in the hot path.
--- @param v boolean
function M.perf_enable(v)
	Perf.set_enabled(v == true)
	Logger.info(LOG, "Perf sampling %s.", (v == true) and "enabled" or "disabled")
end

--- Returns true when samples are being recorded.
--- @return boolean
function M.perf_is_enabled()
	return Perf.is_enabled()
end

--- Returns aggregate stats for a single bucket (e.g. "keymap_keydown"),
--- or nil when no samples have been recorded yet.
--- @param name string Bucket identifier.
--- @return table|nil
function M.perf_report(name)
	return Perf.report(name)
end

--- Emits one INFO log line per populated bucket via the keymap logger.
function M.perf_report_all()
	Perf.report_all(function(_, fmt, ...)
		Logger.info(LOG, fmt, ...)
	end)
end

--- Clears the samples for `name`, or every bucket when `name` is nil.
--- @param name string|nil
function M.perf_reset(name)
	Perf.reset(name)
	Logger.debug(LOG, "Perf bucket reset: %s.", tostring(name or "<all>"))
end


-- Per-call state for run_trigger_checks, stored at module level to avoid
-- allocating a closure on every keystroke. Updated by onKeyDownRaw just
-- before calling run_trigger_checks().
local _tc_chars        = ""
local _tc_char_len     = 1
local _tc_dt           = 0
local _tc_complex_mult = 1
-- An unread field admitted plain hotstrings only (km_utils.window_mode_admits):
-- the dictionary layer needs a field verdict, like the AI.
local _tc_window_mode  = false
-- Whether the space of a magic-key expansion is right before the character.
local _tc_after_space  = false
-- The modifiers held with the character: a held-back Shift+Return is pressed again as such.
local _tc_flags        = nil

--- Per-mapping delay + group-enable gate, module-level to avoid closure allocation.
--- @param m table The mapping entry.
--- @return boolean True when the current timing/group state allows m to fire.
local function mapping_fires(m)
	if m.group and CoreState.groups[m.group] and not CoreState.groups[m.group].enabled then
		return false
	end
	-- Delay precedence (highest first), mirroring the AHK HotstringsResolve chain:
	--   user-overridden group delay > TOML per-section delay > group delay > base.
	-- A group delay that differs from its hardcoded default is treated as a user
	-- override (priority 0) and wins over a per-section TOML value.
	-- Resolved by CoreState so the PREVIEW gets the identical answer: it sizes
	-- the row's lifetime from this, and a second implementation is exactly how
	-- the tooltip came to promise expansions the engine would refuse.
	local allowed = CoreState.mapping_delay_remaining(m, _tc_dt, _tc_complex_mult)
	return allowed
end

--- Corrects the last word before the shortcut that sends (Cmd or Ctrl and Return) reaches the application, as the
--- end-character path does for Return alone.
--- @param flags table The modifiers held.
--- @return boolean corrected The key is held back, and pressed once the word is corrected.
local function correct_before_sending(flags)
	if flags.alt or LLMBridge.is_hotstring_preview_visible() then return false end
	-- A trigger is typed as meant, though the shortcut fires no hotstring.
	local word = CoreState.buffer:match("[^%s]+$")
	if word ~= nil and Registry.is_known_trigger(word) then return false end
	local correction = DictionaryLayer.correction_for(CoreState.buffer, CoreState.start_is_word_boundary, "\r")
	return correction ~= nil and Expander.try_dictionary_correction(correction, "\r", 1, flags)
end

--- The typed path's delay gate, asked of a mapping once it won: an expired
--- winner fires nothing, and no shorter or lower rule fires in its place, as on
--- Windows (HSE_TimeGateExpired), Linux (within_delay) and the shared engine
--- (maintainer decision HCD-1, 2026-11-21). Only the repeat fallback remains.
--- @param m table The winning mapping.
--- @return boolean
local function mapping_delay_ok(m)
	return CoreState.mapping_delay_remaining(m, _tc_dt, _tc_complex_mult) == true
end

--- Runs trigger matching against the current buffer. Module-level function
--- instead of a per-keystroke closure — saves one closure allocation + one
--- inner closure allocation (mapping_fires) on every single keyDown event.
local function run_trigger_checks()
	local chars        = _tc_chars
	local char_len     = _tc_char_len
	local complex_mult = _tc_complex_mult

	-- Pressing ★ is an explicit validation of whatever the tooltip is displaying,
	-- so a star trigger must never lose to the typing-speed delay: the fallback for
	-- a missed delay is try_repeat_feature below, which doubles the last letter —
	-- the user asked for an expansion and would silently get "aa". The terminator
	-- branch already bypasses the delay for exactly this reason; without the same
	-- bypass here the tooltip (which applies no delay gate when it collects star
	-- matches) and the engine disagree, and the disagreement is what reaches the
	-- screen.
	local star_validated = Terminators.matches_magic_event(chars, CoreState.magic_key)
	-- A letter magic key pressed with Shift completes an uppercase trigger, as on
	-- Windows (HSE-004); it never repeats a letter, and when no mapping fires it
	-- stays an ordinary typed capital.
	local cased_magic = not star_validated and chars == Expander.cased_magic(CoreState.magic_key)
	if cased_magic then
		local before_magic = CoreState.buffer:sub(1, #CoreState.buffer - #chars)
		local resolution = Expander.resolve_magic_action(before_magic, function(mapping)
			if LLMBridge.owns_visible_magic_action(mapping, before_magic) then return true end
			return mapping_fires(mapping)
		end, chars)
		-- Over a shorter one, fired or waiting, expand_typed below decides.
		for _, action in ipairs(resolution and not resolution.over and not CoreState.longer_wait and resolution.attempts or {}) do
			if action.kind ~= "autocorrect" and Expander.try_auto_expand(
				action.mapping, text_utils.utf8_len(chars), false, before_magic .. chars) then
				return true
			end
		end
	end
	if star_validated then
		-- Ask the same prospective resolver the tooltip uses. It owns candidate
		-- eligibility and cross-kind ordering, so pressing the advertised key cannot
		-- select a different mapping from the row that was shown immediately before.
		local before_magic = CoreState.buffer:sub(1, #CoreState.buffer - #chars)
		local function ordinary_magic_auto_allowed(mapping)
			if LLMBridge.owns_visible_magic_action(mapping, before_magic) then return true end
			return mapping_fires(mapping)
		end
		local fired, masked = Expander.expand_magic(chars, char_len, ordinary_magic_auto_allowed)
		if fired then return true end
		if masked then return false end

		local star_allowed = CoreState.DELAYS.STAR_TRIGGER * complex_mult
		if (star_allowed == 0 or _tc_dt <= star_allowed)
			and Expander.try_repeat_feature(chars, false) then
			return true
		end
		return false
	end

	-- The typed character's arbitration over both paths (length, then priority,
	-- a mask blocking every lower candidate) is owned by Expander.expand_typed,
	-- which try_expand and the corpus replays reach too. An expired winner fires
	-- nothing else, but the repeat fallback below still applies; a mask ends the
	-- keystroke.
	local fired, reason = Expander.expand_typed(chars, char_len, false, mapping_delay_ok)
	if fired then return true end
	if Expander.is_mask_reason(reason) then return false end

	local star_allowed = CoreState.DELAYS.STAR_TRIGGER * complex_mult
	if (star_allowed == 0 or _tc_dt <= star_allowed)
		and Expander.try_repeat_feature(chars, false) then
		return true
	end

	-- The space after a magic-key expansion: a sign of the word takes it back. Then « = » after a sum types its result (typed_sums_enabled), never in a field nobody could read.
	if (_tc_after_space and Expander.decide_magic_key_space(chars)) or (not _tc_window_mode and Expander.type_sum(chars)) then return true end

	-- hotstrings.reminder_mode: a text typed by hand although a hotstring
	-- produces it is reminded, or in strict mode erased with the character that
	-- ended it. Only in a field whose verdict is known, as the text is shown.
	if reason == nil and not cased_magic and not _tc_window_mode
		and Reminder.on_char(chars, _tc_char_len) then
		return true
	end

	-- The dictionary layer comes last: only an end character no hotstring took,
	-- not even an expired one, and never under a hotstring preview the user
	-- was shown ({ergoptia.docs}/design/dictionary-autocorrect.md, Safety and priority).
	if reason == nil and not cased_magic and not _tc_window_mode
		and Registry.is_terminator(chars) and not star_validated
		and not LLMBridge.is_hotstring_preview_visible() then
		local correction = DictionaryLayer.correction_for(
			CoreState.buffer:sub(1, #CoreState.buffer - #chars), CoreState.start_is_word_boundary, chars)
		if correction and Expander.try_dictionary_correction(correction, chars, _tc_char_len, _tc_flags) then
			return true
		end
	end

	-- Typography comes last of all: apostrophes, quotes, spaces, ellipsis, dashes.
	return TypographyLayer.is_on()
		and require("hotstrings.engine.dynamic.typography.typography_output")
			.try(CoreState, chars, Expander.apply_typography, _tc_window_mode or not LanguageFilter.runs(false))
end





-- =========================================
-- =========================================
-- ======= 4/ Keyboard Event Handler =======
-- =========================================
-- =========================================

-- Escape (53) and the Karabiner Escape sentinel F15 (113): either stops the
-- running user workflows (modules/shortcuts/workflows).
local WORKFLOW_ABORT_KEYCODES = { [53] = true, [113] = true }

--- Inner keyboard handler — never called directly; always wrapped in a pcall.
--- @param e table The macOS keystroke event payload.
--- @return boolean True to consume the event, false to pass it through.
-- Keycodes that must exit the callback immediately with no side-effects.
-- Merges synthetic OS-signals and Karabiner/layer sentinels (F13–F17,
-- LAYER_SYN_1–3) into a single O(1) set tested once at the very top of
-- onKeyDownRaw, eliminating the old 12-branch `or` chain.
local FAST_EXIT_KEYCODES = {
	-- F19 (keycode 80) and F20 (keycode 90) are absent: ControlSentinels
	-- consumes them just above.
	[105] = true,  -- F13 Karabiner Return sentinel
	[107] = true,  -- F14 Karabiner Backspace sentinel
	[113] = true,  -- F15 Karabiner Escape sentinel
	[79]  = true,  -- F18 Karabiner Delete sentinel
	-- F16 (keycode 106) intentionally absent: it is the LLM chain signal injected
	-- by apply_prediction and must reach handle_llm_keys further down in this
	-- handler. Fast-exiting it forced the 500 ms fallback timer path every time.
	[64]  = true,  -- F17 cycle-windows hotkey
	[131] = true,  -- LAYER_SYN_1
	[134] = true,  -- LAYER_SYN_2
	[135] = true,  -- LAYER_SYN_3
}

-- The four arrows, governed by hotstrings.arrow_resets_word whatever modifiers
-- are held with them.
-- Literal like FAST_EXIT_KEYCODES above: this table is built when the module
-- loads, and the keycode registry's LEFT_ARROW … UP_ARROW and FORWARD_DELETE
-- (the same numbers) are not part of every narrowed registry fixture.
local ARROW_KEYCODES = {
	[123] = true,  -- Left
	[124] = true,  -- Right
	[125] = true,  -- Down
	[126] = true,  -- Up
}

-- Forward Delete, Home, End, Page Up and Page Down: they delete text or jump to
-- a place the buffer never observed, so the next run always starts at an
-- unknown boundary. No word-reset option governs them.
local UNOBSERVED_JUMP_KEYCODES = {
	[117] = true,  -- Forward Delete
	[115] = true,  -- Home
	[116] = true,  -- Page Up
	[119] = true,  -- End
	[121] = true,  -- Page Down
}

--- The kind of application that receives typing, for the empty-line rules:
--- "terminal", "browser" or "other". Read only on Return, Cmd+A and Cmd+L, never
--- on ordinary typing. An identity that cannot be read is logged and makes no
--- empty-line promise.
--- @return string kind
local function focused_input_kind()
	local ok, bundle, name = pcall(TextSender.focusedAppIdentity)
	if not ok then
		Logger.error(LOG, "Focused application identity unreadable: %s.", tostring(bundle))
		return "other"
	end
	if TextSender.isTerminalInputHost(bundle, name) then return "terminal" end
	if AppFilter.is_browser_bundle(bundle) then return "browser" end
	return "other"
end

--- Whether a terminal receives the typing.
--- @return boolean
function M.focused_input_is_terminal()
	return focused_input_kind() == "terminal"
end

--- Whether Cmd and the character `chars` select the whole text of the field:
--- Cmd+A outside a terminal (whose Cmd+A selects the scrollback, not the
--- prompt), Cmd+L in a browser (its address bar).
--- @param chars string|nil The event's characters.
--- @return boolean
local function selects_whole_field(chars)
	if type(chars) ~= "string" then return false end
	local key = chars:lower()
	if key ~= "a" and key ~= "l" then return false end
	local kind = focused_input_kind()
	if key == "a" then return kind ~= "terminal" end
	return kind == "browser"
end

-- One-shot per interceptor index, so a throwing interceptor is reported once
-- instead of on every keystroke.
--
-- DECLARED HERE, ABOVE onKeyDownRaw, and it must stay above it. In Lua a local's
-- scope begins AFTER its declaration, so a closure written earlier in the file
-- binds the never-assigned GLOBAL of the same name instead. Indexing that nil
-- raises on the very first throwing interceptor -- inside the handler whose
-- whole purpose is to REPORT one -- and the outer pcall then logs a misdirecting
-- "Keyboard interception failure" while every keystroke loses Escape handling,
-- backspace handling, buffer tracking and expansions.
local _interceptor_error_logged = {}

-- What the wrapper already read of the physical key-down it hands to
-- onKeyDownRaw: its key code (read once per event, the keycode budget the
-- ignored-window tests pin) and whether it waited behind the main thread.
-- Declared above onKeyDownRaw for the same reason; cleared after every call.
local _key_down_context = { keycode = nil, stale = false }

-- Whether the layout emulation owner was started (once per Lua VM, M.start).
local _layout_emulation_started = false

-- The tap-hold copy watch (hotstrings/engine/expander/tap_copy.lua), built by M.start.
local function onKeyDownRaw(e, provenance, provenance_status)
	-- A stale internal loopback has lost the live transaction identity required to
	-- re-enter the LLM, but it is still an Ergopti-only control key. Consume it in
	-- every state (including pause) instead of leaking F16 to the frontmost app.
	local internal_loopback = provenance
		and (provenance.loopback == true or provenance.stale_loopback == true)
	if provenance and provenance.stale_loopback then return true end

	-- Ordinary owned output is already represented logically by its transaction.
	-- Only the explicit live loopback control is allowed to reach key decoding;
	-- every replacement/action echo exits before the native getKeyCode call.
	if provenance and not internal_loopback then return false end

	-- A press already consumed before PAUSE still owns its repeats and release.
	-- Ordinary paused keys retain the no-decode fast path below.
	if provenance == nil and provenance_status == EventProvenance.STATUS_FOREIGN
		and _one_shot_shift then
		if _key_down_context.stale and not FAST_EXIT_KEYCODES[_key_down_context.keycode]
			and CoreState.processing_paused ~= true and SyntheticInput.admission_open() then
			-- This press can already belong to the application, including a repeat
			-- of an earlier consumed press. Its release must pass with it.
			_one_shot_shift.forget_passed_key(_key_down_context.keycode)
		elseif _one_shot_shift.claim_repeat(e) then
			return true
		end
	end

	-- The pause transaction closes new synthetic admission immediately after the
	-- global drain reaches idle and keeps it closed through PAUSED/rollback. Raw
	-- physical keys remain pass-through in that acknowledgement window; letting
	-- the engine start an expansion would either cross the drain or trip the
	-- adapter's fail-fast admission assertion.
	if not SyntheticInput.admission_open()
		or CoreState.processing_paused == true then
		-- No key decode here: the audited gate order keeps it after provenance.
		-- PAUSE needs no sentinel claim because the PAUSED Karabiner graph emits
		-- no F20 (pinned by the generator suite).
		return internal_loopback == true
	end

	-- Tap order is not stable: an action can advance the shared epoch before this
	-- keymap tap sees its tagged echo. The wrapper also claims older deferred
	-- output before entering this function, so re-read the epoch only after the
	-- pause/admission fence and never mutate context on a pass-through PAUSED key.
	local action_epoch = SyntheticInput.current_action_epoch()
	if action_epoch ~= _last_context_epoch then
		observe_action_epoch(action_epoch)
	end

	-- A failed native user-data read is neither proof of physical input nor proof
	-- of ownership. Pass the event through, but discard every cursor/text belief so
	-- an unreadable synthetic echo cannot be appended as human typing. PAUSED and
	-- admission-closed delivery returned above without touching this belief state.
	if provenance_status == EventProvenance.STATUS_UNREADABLE then
		invalidate_observed_context()
		return false
	end

	-- Single getKeyCode() call — reused for every subsequent keyCode check
	local keyCode = _key_down_context.keycode or e:getKeyCode()
	-- Escape stops every running user workflow at once; the key still reaches
	-- the application. Karabiner signals a physical Escape with its F15 sentinel,
	-- which fast-exits below, so both codes are read here. Only a loaded owner
	-- is asked.
	if WORKFLOW_ABORT_KEYCODES[keyCode] then
		local workflows = package.loaded["shortcuts.engine.workflows"]
		if workflows then workflows.on_escape() end
	end

	-- Explicit user-data tags are the only synthetic identity. The wrapper reads
	-- provenance once before its physical-ordering fence and passes the result in,
	-- avoiding a second ObjC property read on the hottest callback in the driver.
	if internal_loopback then
		-- Quartz may duplicate an injected event during tap recovery. A control
		-- signal is edge-triggered, so only its first delivery may reach the LLM.
		if provenance.duplicate then return true end
	end
	-- A loopback tag is an explicit control signal (currently F16 for chained
	-- LLM completion). It is still synthetic for every other consumer, but this
	-- keymap callback must deliberately route it through handle_llm_keys below.

	-- The keymap taps own the Karabiner control sentinels (F20 layer entry):
	-- delete them here, before ignored-window and secure-field pass-through, so
	-- no application ever receives one, and publish the signal in-process.
	if ControlSentinels.is_sentinel(keyCode)
		and ControlSentinels.claim_key(keyCode, true, e:getFlags()) then return true end
	-- Game mode (hotstrings/engine/expander/game_chat_mode.lua): in a listed game every key
	-- reaches it untouched, as plain QWERTY, until its chat key opens the chat;
	-- the key that changes the mode follows the mode it was pressed in. The
	-- resync chord is deleted. A change of mode starts the typed text over.
	if not internal_loopback then
		local game_consumed, game_mode, game_changed = GameChatMode.key_down(e, keyCode)
		if game_changed then invalidate_observed_context() end
		if game_consumed then return true end
		if game_mode == GameChat.GAME then return false end
		-- A double tap or a chord sequence (ADR 013) claims its steps before anything decodes them.
		local sequences = package.loaded["shortcuts.engine.sequences"]
		if sequences and sequences.on_event(e, keyCode) then return true end
	end
	-- An Ergopti field that records a trigger, a key or a shortcut has the
	-- focus (M.set_recording_field): the key reaches it raw, with neither the
	-- emulation nor the hotstrings.
	if not internal_loopback and CoreState.recording_field_held == true then return false end
	-- A key that waited behind the main thread may already be in the application
	-- (SyntheticInput.STALE_PHYSICAL_EVENT_MS): an expansion or a repeat built on
	-- it now would delete or retype text the user never saw that way. It passes
	-- untouched and the buffer starts over.
	if _key_down_context.stale and not FAST_EXIT_KEYCODES[keyCode] then
		invalidate_observed_context()
		pcall(KeyEventHealth.note_stale_pass)
		return false
	end

	-- The layout emulation: the key-down carries what the [layout] chosen layout
	-- types on this physical key, over the selected input source, as on Windows.
	if LayoutEmulation.key_down(e, keyCode) then return true end

	if _one_shot_shift and _one_shot_shift.key_down(e, keyCode) then return true end

	-- O(1) fast-exit for synthetic signals and Karabiner/layer sentinels.
	-- This replaces both the old SYNTHETIC_SIGNAL_KEYCODES check and the
	-- 9-branch `or` chain further down, saving ~10 comparisons per keystroke.
	if FAST_EXIT_KEYCODES[keyCode] then return false end

	-- Fast-exit when a Hammerspoon webview has focus. The is_ignored_window cache
	-- makes this nearly free on repeated keystrokes; it already treats the HS app
	-- as always-ignored, so we move the check before the expensive LLM/interceptor
	-- path so typing in any HS dialog or webview incurs no processing overhead.
	-- The ignored-window and secure-field caches share their civil-clock read.
	-- Ignored windows are a total pass-through boundary: no LLM,
	-- interceptor, buffer, preview, or expansion runs there; only an unknown
	-- classification may arm its off-tap AX refresh.
	local context_now = hs.timer.secondsSinceEpoch()

	local is_ignored, window_generation = km_utils.is_ignored_window(
		CoreState.ignored_window_titles, CoreState.ignored_window_patterns, context_now)
	if type(window_generation) == "number"
		and window_generation ~= _last_window_context_generation
	then
		local focus_moved = km_utils.focus_moved_since(_last_window_context_generation)
			or _last_input_navigated
		-- A retitle keeps the field only while the classification stayed readable:
		-- a key that passed through an unclassified window never reached the buffer.
		local field_kept = not focus_moved and is_ignored == false
			and not km_utils.field_changed_since(_last_window_context_generation)
		_last_window_context_generation = window_generation
		-- A focus/title transition severs every relationship between the rolling
		-- buffer and the new cursor. Keep a held physical terminator untouched here:
		-- replaying it after focus moved would inject the old app's key into the new.
		invalidate_window_context(focus_moved, field_kept)
	end
	_last_input_navigated = keyCode == Keycodes.TAB or keyCode == Keycodes.RETURN or keyCode == Keycodes.ENTER
	if is_ignored ~= false then
		return internal_loopback == true
	end
	-- An expansion is undoable by the very next keystroke only (Expander.undo_on_backspace).
	local undo = CoreState.undoable
	CoreState.undoable = nil
	local is_secure = km_utils.is_secure_field(context_now)
	-- An unreadable focused element in an ordinary window admits the plain
	-- hotstrings only (km_utils.window_mode_admits, as on Linux): the AI keys,
	-- its context and the preview keep needing a field verdict. Withholding
	-- every hotstring there with a debug line only was silent (TODO.md,
	-- maintainer 2026-11-25).
	local window_mode = is_secure == nil and km_utils.window_mode_admits(context_now) == true
	if is_secure ~= false and not window_mode then
		return internal_loopback == true
	end
	if window_mode then LlmContext.reset(CoreState) end
	if _window_context_reconcile_pending then
		_window_context_reconcile_pending = false
		arm_observed_context_reconcile(true)
	end

	local now = TimerScheduler.hotstring_time()
	local dt  = now - CoreState.last_key_time
	_user_hotstring_elapsed = dt
	-- 0 is the "no key yet" seed, not a timestamp: the first key has no pause.
	local previous_key_ms = CoreState.last_key_time > 0 and CoreState.last_key_time * 1000 or nil
	CoreState.last_key_time = now
	local flags = e:getFlags()

	-- 2. Route LLM prediction keys (Tab / Enter / digits / arrows) before the
	-- pause wipe and the buffer logic. Tagged synthetic keys already returned
	-- above, so every event here is a real input/control event and must retain
	-- the normal LLM semantics. A chord the visible tooltip owns types nothing:
	-- reading the predictions for longer than the word timeout must not dismiss
	-- them and hand that chord to the application (llm-tooltip-chords-consumed).
	-- F16 is an internal control channel only when its exact Quartz tag says so.
	-- A physical/programmable F16 must never satisfy chain_pending ahead of the
	-- delayed loopback that owns that edge.
	if not internal_loopback and not window_mode and keyCode ~= Keycodes.F16_LLM_CHAIN_SIGNAL
		and LLMBridge.handle_llm_keys(keyCode, flags, false) then return true end
	-- Any other key is user activity: a pending prediction is cancelled before
	-- the typing path below can arm the next debounce.
	if not internal_loopback and not window_mode then LLMBridge.note_key_activity(keyCode) end

	-- Wipe the buffer after the user pauses for hotstrings.idle_reset_seconds:
	-- the pause itself stands in for a word terminator, so the post-wipe
	-- context starts on a fresh word boundary and word-boundary-required
	-- triggers are allowed to fire. The rule is the shared engine's; the
	-- seconds clock is exact enough that no resolution is taken off.
	-- A bare Backspace is no new word: it edits the word typed before the pause,
	-- so that word stays in the buffer for it ("ab", a pause, Backspace,
	-- Backspace, "c★" expands). An empty buffer at a word start has nothing to
	-- forget and keeps the empty line a terminal Return left.
	if DelayRules.idle_resets_word(previous_key_ms, now * 1000, CoreState.WORD_TIMEOUT_SEC, 0) then
		local edits_word = keyCode == Keycodes.BACKSPACE
			and not (flags.cmd or flags.ctrl or flags.alt)
		if not edits_word and (CoreState.buffer ~= "" or not CoreState.start_is_word_boundary) then
			-- The caret has not moved: a quotation opened before the pause stays open.
			if CoreState.llm_private_mark == "" then TypographyLayer.hold(CoreState.buffer) end
			TypedWordOwner.empty(CoreState, "here", true)
		end
		-- A hotstring word timeout does not discard the independent AI context.
		-- The mark describes the hotstring buffer: it goes with it, and stays while a
		-- bare Backspace keeps the word before the pause (and so a secret in it).
		if CoreState.buffer == "" then CoreState.llm_private_mark = "" end
		LLMBridge.reset_predictions()
	end

	if internal_loopback then
		-- F16 is an internal edge, never application input. A declined chain (for
		-- example after a reset) is still consumed; only the first live delivery may
		-- ask the engine to advance.
		LLMBridge.handle_llm_keys(keyCode, flags, false)
		return true
	end
	if keyCode == Keycodes.F16_LLM_CHAIN_SIGNAL then return false end

	-- 3. Run custom interceptors registered by external modules.
	-- The character is read HERE rather than at step 8, because the interceptors
	-- below need it too and each was fetching it through its own ObjC accessor.
	-- One read now serves all three consumers; the only keystrokes that pay for
	-- it without using it are those an interceptor suppresses, which are rare
	-- next to the ones that fall through to step 8 and read it anyway.
	local chars = e:getCharacters(false)
	local _interceptor_ctx = { keyCode = keyCode, flags = flags, chars = chars,
		start_is_word_boundary = CoreState.start_is_word_boundary, elapsed = dt }
	local suppress_triggers = false
	for idx, interceptor in ipairs(CoreState.interceptors) do
		-- The already-fetched event fields are handed over as a third argument.
		-- Every interceptor needs the same flags and characters this callback has
		-- just read, and each was re-fetching them through its own ObjC accessors
		-- — on every keystroke, once per interceptor. Passed additively so an
		-- interceptor that only declares (event, buffer) is unaffected.
		local ok, result = pcall(interceptor, e, CoreState.buffer, _interceptor_ctx)
		if not ok then
			-- The failure branch logged NOTHING, so a throwing interceptor silently
			-- disabled whatever it implements — @-tag and date expansion both run from
			-- here — with no trace anywhere. Reported once per interceptor rather than
			-- per keystroke: this is the hot path and the fault is persistent.
			if not _interceptor_error_logged[idx] then
				_interceptor_error_logged[idx] = true
				Logger.error(LOG, "Interceptor #%d raised — skipping it for this session: %s.",
					idx, tostring(result))
			end
		else
			if result == "consume"   then return true end
			if result == "suppress"  then suppress_triggers = true; break end
		end
	end

	-- 4. Handle Escape — dismiss predictions or optionally clear the buffer.
	-- The cursor stays where it is; the next keystroke starts a fresh run.
	if keyCode == Keycodes.ESCAPE then
		CoreState.start_is_word_boundary = true
		TypedWordOwner.leave_in_place(CoreState, "unsure")
		cancel_action_preview_recovery()
		return LLMBridge.check_escape_reset()
	end

	-- 5. Cmd/Ctrl shortcuts, Shift or Option added or not. Option alone types
	-- characters on macOS and is no shortcut modifier, and an arrow with
	-- modifiers is an arrow: step 7 and its own option own it.
	-- Cmd/Ctrl + Backspace / Forward Delete delete an unknown amount of text and
	-- Cmd/Ctrl + Home/End/PgUp/PgDn jump somewhere unobserved: they keep the
	-- unconditional reset to an unknown boundary. Every other chord (cut, paste,
	-- undo, select-all, app shortcuts, …) follows hotstrings.shortcut_resets_word:
	-- on, the next run starts a new word; off, the buffer and the word-start
	-- state are left exactly as they were and the word continues. The prediction
	-- side is the same either way: a shortcut still withdraws a visible
	-- prediction.
	-- Cmd+A outside a terminal and Cmd+L in a browser select the whole text of
	-- the field: once a Backspace or a character replaces it the field is empty,
	-- and a further Backspace deletes nothing (start_is_line_start).
	-- A chord a tap-hold sent, struck under a tap-hold key's Ctrl, Cmd or
	-- Option hold, or struck while the navigation layer is on, follows
	-- hotstrings.tap_hold_resets_word instead, as on Windows and Linux;
	-- Karabiner's markers say which (observe_tap_hold_signal).
	local from_tap_hold = CoreState.tap_hold_command_pending == true or CoreState.nav_layer_active == true
		or tap_hold_modifier_down(flags)
	CoreState.tap_hold_command_pending = false
	if (flags.cmd or flags.ctrl) and not ARROW_KEYCODES[keyCode] then
		Reminder.caret_moved()
		-- The application's own undo brings an erased text back: the user keeps it.
		if undo and undo.on_undone and flags.cmd and chars == "z" then undo.on_undone() end
		local sent = (keyCode == Keycodes.RETURN or keyCode == Keycodes.ENTER) and not window_mode
			and not suppress_triggers and correct_before_sending(flags)
		local resets = CoreState.shortcut_resets_word == true
		if from_tap_hold then resets = CoreState.tap_hold_resets_word == true end
		if keyCode == Keycodes.BACKSPACE or UNOBSERVED_JUMP_KEYCODES[keyCode] then
			TypedWordOwner.empty(CoreState, keyCode == Keycodes.BACKSPACE and "gone" or "unsure", false)
		elseif resets then
			TypedWordOwner.empty(CoreState, "unsure", true, flags.cmd == true and not flags.ctrl and not flags.alt and selects_whole_field(chars))
		end
		cancel_action_preview_recovery()
		LLMBridge.check_nav_reset()
		return sent
	end

	-- 6. Handle Backspace.
	if keyCode == Keycodes.BACKSPACE then
		-- Right after an expansion, a Backspace brings the trigger back (as on Linux).
		-- The space after a magic-key expansion goes first, as any character does.
		if undo and not flags.alt then
			if undo.magic_key_space then CoreState.undoable = MagicKeySpace.backspaced(undo, now * 1000)
			elseif Expander.undo_on_backspace(undo) then return true end
		end
		-- Option+Backspace deletes the previous word: the caret now sits where
		-- that word began, so the next character starts a word. (Cmd and Ctrl
		-- with Backspace were handled above, at an unknown position.)
		if flags.alt then
			TypedWordOwner.empty(CoreState, "word_deleted", true)
			cancel_action_preview_recovery()
			LLMBridge.check_nav_reset()
			return false
		end
		if #CoreState.buffer > 0 then
			local before = CoreState.buffer
			if not window_mode then DictionaryLayer.erased(before) end
			-- macOS Backspace deletes a composed character, not just its last scalar.
			local ok, offset = pcall(ComposedText.last_start, CoreState.buffer)
			if ok and offset then
				CoreState.buffer = CoreState.buffer:sub(1, offset - 1)
				-- A proven deletion to the buffer's start restores that boundary.
				if CoreState.buffer == "" then CoreState.start_is_word_boundary = true end
			else
				-- Malformed text cannot prove where the caret landed.
				TypedWordOwner.empty(CoreState, "gone", false)
				LlmContext.reset(CoreState)
			end
			Reminder.backspaced(before)
			TypographyLayer.erased(ok and offset and before:sub(offset) or nil)
			if not window_mode then
				LlmContext.backspace(CoreState)
				update_preview_with_action_recovery(CoreState.buffer)
			end
		elseif CoreState.start_is_line_start and CoreState.start_is_word_boundary then
			-- The start of an empty line: the Backspace deleted nothing.
			cancel_action_preview_recovery()
		else
			-- Backspace pressed against an already-empty buffer: the user
			-- has just deleted a character that lived to the LEFT of where
			-- the buffer ever started, into territory we never observed.
			-- Flip the boundary flag so subsequent word-boundary-required
			-- triggers refuse to fire until a real terminator is observed.
			CoreState.start_is_word_boundary = false
			CoreState.start_is_line_start = false
			-- The character erased may be one the typography layer keeps.
			TypographyLayer.erased(nil)
			TypedWordOwner.backspace(CoreState)
			if not window_mode then LlmContext.backspace(CoreState) end
			cancel_action_preview_recovery()
		end
		return false
	end

	-- 7. Navigation. Forward Delete, Home, End, Page Up and Page Down always
	-- empty the buffer at an unknown boundary. An arrow (with any modifier; the
	-- Karabiner navigation layer's arrows are foreign events and arrive here the
	-- same way) follows hotstrings.arrow_resets_word: on, the next run starts a
	-- new word; off, the buffer and the word-start state are left untouched and
	-- the word continues. Predictions are withdrawn in every case.
	if UNOBSERVED_JUMP_KEYCODES[keyCode] then
		TypedWordOwner.empty(CoreState, "unsure", false)
		cancel_action_preview_recovery()
		LLMBridge.check_nav_reset()
		return false
	end
	if ARROW_KEYCODES[keyCode] then
		Reminder.caret_moved()
		if CoreState.arrow_resets_word == true then
			TypedWordOwner.empty(CoreState, "unsure", true)
		end
		cancel_action_preview_recovery()
		LLMBridge.check_nav_reset()
		return false
	end

	-- 8. The character was gathered above, before the interceptors, so it is read
	-- from the event exactly once per keystroke.
	if not chars or chars == "" then return false end

	-- Append to the rolling buffer and cap it at BUFFER_MAX_CHARS CODEPOINTS.
	-- The cap used to be a byte-count cap (500 bytes) but that silently kept
	-- far fewer actual characters when the buffer held multi-byte codepoints
	-- (e.g. accented latin = 2 bytes/char, emoji = 4 bytes/char), and the
	-- utf8.offset call against a count that didn't exist returned nil, leaving
	-- the buffer untrimmed. The fast-path byte gate avoids paying for the
	-- utf8 scan on every keystroke.
	local observed = window_mode or pcall(LlmContext.append, CoreState, chars)
	if not observed then
		invalidate_observed_context()
		return false
	end
	local buffer_before = CoreState.buffer
	CoreState.buffer = CoreState.buffer .. chars
	CoreState.last_typed_sec = now
	-- A field nobody could classify may be a password: its text is no last word.
	-- A run typed into an empty buffer starts clean.
	if buffer_before == "" then CoreState.typed_word_withheld = false end
	if window_mode then CoreState.typed_word_withheld = true end
	if #CoreState.buffer > BUFFER_TRIM_BYTE_GATE then
		local ok, off = pcall(utf8.offset, CoreState.buffer, -BUFFER_MAX_CHARS)
		-- nil is normal when multibyte text has fewer than 500 codepoints.
		-- Only a raised offset error proves the tail is malformed.
		local removed = not ok and #CoreState.buffer or (off and off - 1 or 0)
		if removed > 0 then
			CoreState.buffer = CoreState.buffer:sub(removed + 1)
			-- A trimmed start is no longer a known word boundary on screen.
			CoreState.start_is_word_boundary = false
			CoreState.start_is_line_start = false
		end
	end

	Reminder.typed(buffer_before, chars)

	-- 9. Run expansion trigger checks. The LLM preview used to be refreshed
	-- unconditionally before this block, but when a trigger fires the
	-- expander already re-evaluates the preview on the post-expansion
	-- buffer (via perform_text_replacement), so the pre-expansion preview
	-- was pure waste. We now defer the preview call to the branch below
	-- that actually keeps the buffer unchanged.
	-- After a wiping expansion the window only fences Ergopti's own loopback:
	-- the replacement it injected exits above as owned output, and the buffer
	-- holds none of it. Applied to the user's own keys, it swallowed every
	-- trigger typed within a second of a final-result expansion: typing
	-- "sru sru sru sru" fast expanded one word in two (field report of
	-- 2026-10-30). A chain step keeps its replacement in the buffer, so there
	-- the window still holds for every key.
	local rescan_suppressed = now < CoreState.no_rescan_until
		and (internal_loopback or CoreState.no_rescan_keeps_buffer == true)
	if suppress_triggers or rescan_suppressed then
		-- Buffer didn't expand, so refresh the tooltip/predictions once here.
		if not window_mode then update_preview_with_action_recovery(CoreState.buffer) end
		return false
	end

	-- Complex keystrokes (involving Shift or Alt) allow a wider timing window
	-- to accommodate the extra finger movement required by the modifier. The
	-- bonus also carries over to the NEXT keystroke to cover Shift-release lag
	-- — but only within a short window (COMPLEX_CARRY_MS). A long pause
	-- between a complex key and the following one means the two are unrelated,
	-- and we must not stretch an expansion delay across that gap.
	local is_complex       = (flags.shift or flags.alt) and true or false
	-- The shared rule (autocorrections are excluded later, by the mapping's group).
	local complex_mult     = DelayRules.complex_delay_multiplier(is_complex,
		CoreState.last_key_was_complex == true, dt * 1000, COMPLEX_DELAY_MULT, COMPLEX_CARRY_MS, true)
	CoreState.last_key_was_complex = is_complex

	-- Populate module-level upvalues consumed by run_trigger_checks / mapping_fires.
	-- One byte is one ASCII scalar, but a two-byte event may contain two
	-- separate ASCII characters rather than one two-byte Unicode scalar.
	local chars_bytes = #chars
	_tc_chars = chars
	if chars_bytes == 1 then
		_tc_char_len = 1
	elseif chars_bytes == 2 then
		local first, second = chars:byte(1, 2)
		if first >= 0xC2 and first <= 0xDF and second >= 0x80 and second <= 0xBF then
			_tc_char_len = 1
		elseif first < 0x80 and second < 0x80 then
			_tc_char_len = 2
		else
			_tc_char_len = text_utils.utf8_len(chars)
		end
	else
		_tc_char_len = text_utils.utf8_len(chars)
	end
	_tc_dt           = dt
	_tc_window_mode  = window_mode
	_tc_flags        = flags
	_tc_after_space  = MagicKeySpace.precedes(undo, keyCode, flags)
	_tc_complex_mult = complex_mult
	-- The same two values for the cascade's further steps (expander.lua).
	CoreState.cascade_elapsed      = dt
	CoreState.cascade_complex_mult = complex_mult

	-- Sub-segment timing, always on: it feeds the phase counters summarised
	-- every interval, and the nesting tracker reports a slow match or preview
	-- rebuild with keydown as its parent instead of billing keydown for it.
	local ck0 = HotPath.now()
	local fired = run_trigger_checks()
	HotPath.log_if_slow("hotstring.match", ck0)
	if fired then return true end

	-- No trigger fired — the buffer is still the one we appended `chars` to,
	-- so refresh the preview now (expander.update_preview is only reached
	-- when an expansion happens, which we just ruled out).
	local pv0 = HotPath.now()
	if not window_mode then update_preview_with_action_recovery(CoreState.buffer) end
	HotPath.log_if_slow("preview.rebuild", pv0)

	-- Enter / Tab with no predictions visible clears prediction state.
	-- When predictions ARE visible, Tab is consumed upstream by handle_llm_keys
	-- (fast-accepts pred #1) and never reaches this point.
	if keyCode == Keycodes.RETURN or keyCode == Keycodes.ENTER or keyCode == Keycodes.TAB then
		cancel_action_preview_recovery()
		LLMBridge.check_nav_reset()
	end
	-- Tab and Shift+Tab move to another field or cell in a form: whatever the
	-- end characters say, the next run is a new word (maintainer, 2026-12-09).
	if keyCode == Keycodes.TAB then
		TypedWordOwner.empty(CoreState, "elsewhere", true)
	end

	-- A bare Return in a terminal submits the line: the prompt that follows is
	-- empty and a Backspace there deletes nothing. Shift+Return inserts a
	-- newline in the multi-line TUIs and keeps no such promise.
	if (keyCode == Keycodes.RETURN or keyCode == Keycodes.ENTER) and not (flags.shift or flags.alt or flags.cmd or flags.ctrl)
		and focused_input_kind() == "terminal" then
		TypedWordOwner.empty(CoreState, "elsewhere", true, true)
	end

	return false
end

--- Concatenates two callback-return event arrays while preserving FIFO order.
--- The common one-sided cases are O(1) and allocate nothing.
--- @param older table|nil Events that must precede newer.
--- @param newer table|nil Later callback output.
--- @return table|nil events
local function merge_returned_events(older, newer)
	if older == nil then return newer end
	if newer == nil then return older end
	local merged = {}
	for _, event in ipairs(older) do merged[#merged + 1] = event end
	for _, event in ipairs(newer) do merged[#merged + 1] = event end
	return merged
end

local AUTOREPEAT_PROPERTY = eventtap.event.properties.keyboardEventAutorepeat

--- Feeds one physical key event to the session's pairing counters
--- (core/logger/engine/key_event_health.lua) and to the held keys synthetic text avoids
--- (platform/input/unicode_carrier.lua). Never changes what the key does: every read
--- is protected and both only write tables.
--- @param e table Physical keyDown or keyUp event.
--- @param phase string "down" or "up".
--- @param lateness_ms number|nil Callback lateness from core/events/clock.lua.
--- @param stamp integer|nil Raw event stamp from core/events/clock.lua.
--- @return any keycode The key code read, or nil when it could not be read.
local function observe_key_health(e, phase, lateness_ms, stamp)
	local ok_code, keycode = pcall(e.getKeyCode, e)
	if not ok_code or keycode == nil then return nil end
	local autorepeat = false
	if phase == "down" then
		local ok_repeat, value = pcall(e.getProperty, e, AUTOREPEAT_PROPERTY)
		autorepeat = ok_repeat and value ~= nil and value ~= 0
	end
	local ok_char, character = pcall(Keycodes.character_for, keycode)
	KeyEventHealth.note(phase, keycode, autorepeat, ok_char and character ~= nil, lateness_ms, stamp)
	-- Synthetic text must not ride a key the user still holds (hsfix-held-carrier).
	if type(keycode) == "number" then UnicodeCarrier.note_physical_key(phase, keycode) end
	return keycode
end

--- pcall wrapper around onKeyDownRaw to prevent keyboard lockups on uncaught errors.
--- Latency sampling is gated on Perf.is_enabled() so the measurement path adds
--- no steady-state cost in production; when disabled the wrapper is a single
--- `and` short-circuit before the pcall.
--- @param e table Event parameters.
--- @return boolean Pass-through result from the inner handler.
local function onKeyDown(e)
	-- Always-on latency tripwire (ported from the AHK hot-path profiler): two
	-- monotonic clock reads per keystroke, logging a WARNING only when a keystroke
	-- exceeds the slow threshold on its own time. Normal typing stays silent; a
	-- real hitch surfaces with the segment that spent the time, never the typed
	-- text. Opt-in Perf.sample below adds the p50/p99 distribution.
	local t0_hot = HotPath.now()
	local t0 = Perf.is_enabled() and Perf.now() or nil
	-- Clear last keystroke's characters so trigger matching never reads stale
	-- input from an earlier keystroke that took a different branch.
	_tc_chars = ""

	-- Classify once before any physical-input state mutation. Action-epoch
	-- reconciliation deliberately runs from this immutable provenance result.
	-- The first Ergopti tap reached by a
	-- physical event claims every older deferred action, publishes its epoch and
	-- returns its payload before the original. This makes keymap/keystats ordering
	-- independent of Quartz tap insertion order.
	local provenance = nil
	local provenance_status = EventProvenance.STATUS_UNREADABLE
	local event_lateness_ms, event_stamp = EventClock.lateness_ms(e)
	local stale = false
	local physical_keycode = nil
	local classify_ok, provenance_or_err, status_or_nil, fence_or_nil, replay_or_nil = pcall(
		EventProvenance.classify_with_fence, e, "keymap")
	local fence_events = nil
	local fence_consumes_original = false
	if classify_ok then
		provenance = provenance_or_err
		provenance_status = status_or_nil or EventProvenance.STATUS_UNREADABLE
		if fence_or_nil then
			fence_events = fence_or_nil.events
			fence_consumes_original = fence_or_nil.consume_original == true
		end
		if provenance_status == EventProvenance.STATUS_FOREIGN and replay_or_nil ~= true then
			if not _callbacks_retired then
				physical_keycode = observe_key_health(e, "down", event_lateness_ms, event_stamp)
			else
				local key_ok, code = pcall(e.getKeyCode, e)
				if key_ok then physical_keycode = code end
			end
			stale = event_lateness_ms ~= nil
				and event_lateness_ms >= SyntheticInput.STALE_PHYSICAL_EVENT_MS
			-- First delivery only: the application has not received this key yet, so
			-- a tap-hold's Cmd+C is checked against the clipboard as it was before.
			if not _callbacks_retired and _tap_copy and CoreState.processing_paused ~= true and SyntheticInput.admission_open()
				and _tap_copy:watching() then
				pcall(_tap_copy.key_down, _tap_copy, e, event_stamp, event_lateness_ms)
			end
		end
	else
		pcall(Logger.error, LOG, "Synthetic event provenance classification failed: %s.",
			tostring(provenance_or_err))
		-- Preserve output ordering even if adapter bookkeeping itself failed. The
		-- event remains unreadable and therefore cannot mutate keymap state.
		local fence_ok, fence_or_err = pcall(SyntheticInput.claim_physical_fence, e)
		if fence_ok and fence_or_err then
			fence_events = fence_or_err.events
			fence_consumes_original = fence_or_err.consume_original == true
		elseif not fence_ok then
			pcall(Logger.error, LOG, "Synthetic physical-input fence failed: %s.",
				tostring(fence_or_err))
		end
	end
	if fence_consumes_original then
		HotPath.log_if_slow("keydown", t0_hot)
		return true, fence_events
	end
	if _callbacks_retired then
		-- A refused native stop can leave this tap installed. Retain only the
		-- control-key fence; ordinary input must not enter the stopped engine.
		local consume = (provenance and (provenance.loopback or provenance.stale_loopback or provenance.selftest == true))
			or (provenance == nil and provenance_status == EventProvenance.STATUS_FOREIGN
				and ControlSentinels.is_sentinel(physical_keycode))
		HotPath.log_if_slow("keydown", t0_hot)
		return consume == true, fence_events
	end
	-- A field-run selftest key is the driver's own output, typed to prove this
	-- very path. It is decoded as typing only while the field run's scratch
	-- window has the focus; anywhere else it is consumed, so no application
	-- receives it. An admitted key takes no physical fence: a fenced replay
	-- would carry a physical tag and lose the class for every other tap.
	local selftest_admitted = false
	if provenance and provenance.selftest == true then
		if not SelftestGate.admits(provenance) then
			HotPath.log_if_slow("keydown", t0_hot)
			return true
		end
		provenance, provenance_status, selftest_admitted = nil, EventProvenance.STATUS_FOREIGN, true
	end
	if provenance_status ~= EventProvenance.STATUS_OWNED then _user_hotstring_input = {} end

	-- Synthetic injectors reached below build tagged Quartz events instead of
	-- posting them recursively from inside this eventtap. The collector hands the
	-- complete ordered batch back as the callback's second result, which keeps the
	-- HID callback non-blocking and gives every echo immutable provenance.
	local entered, enter_err = pcall(SyntheticInput.enter_callback)
	if not entered then
		Logger.error(LOG, "Synthetic callback collector failed to start: %s.", tostring(enter_err))
		HotPath.log_if_slow("keydown", t0_hot)
		return (provenance and (provenance.loopback or provenance.stale_loopback)) == true,
			fence_events
	end

	_key_down_context.keycode = physical_keycode
	_key_down_context.stale = stale
	local ok, result = pcall(onKeyDownRaw, e, provenance, provenance_status)
	_key_down_context.keycode = nil
	_key_down_context.stale = false
	local returned_events = nil
	local abort_requires_consumption = false
	if ok then
		local left, consume_or_err, events = pcall(SyntheticInput.leave_callback, result)
		if left then
			result = consume_or_err
			returned_events = merge_returned_events(fence_events, events)
		else
			ok = false
			result = consume_or_err
			-- leave_callback is designed to unwind atomically. Keep this backstop
			-- idempotent so a future implementation cannot strand ambient state.
			local abort_ok, _, consume_original = pcall(SyntheticInput.abort_callback)
			abort_requires_consumption = abort_ok and consume_original == true
		end
	else
		-- Discard every event created before the exception. Returning a partial
		-- replacement would be worse than passing through the user's original key.
		local abort_ok, _, consume_original = pcall(SyntheticInput.abort_callback)
		abort_requires_consumption = abort_ok and consume_original == true
	end
	if _one_shot_shift then
		local settled, settle_error = pcall(_one_shot_shift.finish, ok or abort_requires_consumption)
		if not settled then
			ok = false
			result = settle_error
		end
	end
	if t0 then Perf.sample("keymap_keydown", t0) end
	HotPath.log_if_slow("keydown", t0_hot)
	-- Owned echoes are the driver's own output; only physical presses (replays
	-- included) enter the integrity ring, never an admitted selftest key.
	if provenance_status ~= EventProvenance.STATUS_OWNED and not selftest_admitted then
		KeystrokeIntegrity.note(not ok and "error" or (result == true and "consumed" or "passed"))
	end
	if not ok then
		pcall(Logger.error, LOG, "Keyboard interception failure: %s.", tostring(result))
		if abort_requires_consumption then
			-- The serializer already owns the completing key. Passing it through here
			-- would append the physical terminator after the delayed replacement
			return true, fence_events
		end
		-- An uncaught error inside the callback can cause macOS to disable the
		-- tap on the next run-loop cycle; proactively re-arm it here
		if tap and not eventtap_is_enabled("keyDown", tap) then
			Logger.warn(LOG, "Event tap disabled after error — re-enabling.")
			start_eventtap("keyDown", tap)
			-- Re-arming here means the watchdog never sees the tap down and never
			-- runs its own invalidation, so this path has to do it: keystrokes were
			-- missed between the fault and the recovery attempt, and every belief
			-- about the text around the cursor is now a guess. An unknown native
			-- state is treated identically: the watchdog owns the later retry.
			invalidate_observed_context()
		end
		return (provenance and (provenance.loopback or provenance.stale_loopback)) == true,
			fence_events
	end
	return result, returned_events
end





-- ===================================
-- ===================================
-- ======= 5/ Module Lifecycle =======
-- ===================================
-- ===================================

tap = EventTapGate.new({ eventtap.event.types.keyDown }, onKeyDown)

-- Loopback controls are emitted as Quartz down/up pairs. The main keymap tap
-- consumes the down phase; this minimal sibling consumes the exact tagged up
-- phase so an application/hotkey cannot observe an orphan F16 release.
loopback_keyup_tap = EventTapGate.new({ eventtap.event.types.keyUp }, function(e)
	local event_lateness_ms, event_stamp = EventClock.lateness_ms(e)
	local provenance, status, fence, replay = EventProvenance.classify_with_fence(
		e, "keymap.loopback_keyup")
	local observed_keycode = nil
	if not _callbacks_retired and status == EventProvenance.STATUS_FOREIGN and replay ~= true then
		observed_keycode = observe_key_health(e, "up", event_lateness_ms, event_stamp)
	end
	local fence_events = fence and fence.events or nil
	if fence and fence.consume_original == true then return true, fence_events end
	-- The release of a selftest key follows its press's rule (keyDown wrapper).
	if provenance and provenance.selftest == true then
		if not SelftestGate.admits(provenance) then return true, fence_events end
		provenance, status = nil, EventProvenance.STATUS_FOREIGN
	end
	if provenance and (provenance.loopback or provenance.stale_loopback) then
		return true, fence_events
	end
	-- Release phase of a Karabiner control sentinel: its key-down was deleted by
	-- the keyDown tap, so an orphan release must not reach the application.
	if provenance == nil and status == EventProvenance.STATUS_FOREIGN then
		local ok, keycode = true, observed_keycode
		if keycode == nil then ok, keycode = pcall(e.getKeyCode, e) end
		if ok and ControlSentinels.claim_key(keycode, false) then return true, fence_events end
		-- The layout source emulation's held keys (custom modifiers, tap-holds) end
		-- here, and a key-down it rewrote to another key releases that key.
		-- A release follows its press's game or chat mode (game_chat_mode.lua).
		if ok then
			local followed, follow_err = pcall(GameChatMode.key_up, e, keycode)
			if not followed then
				SyntheticInput.defer_after_callback("game chat release failure", function()
					Logger.error(LOG, "Game chat release failed: %s.", tostring(follow_err))
				end)
			end
		end
		if ok then
			local settled, consumed = pcall(LayoutEmulation.key_up, e, keycode)
			if not settled then
				LayoutEmulation.reset()
				SyntheticInput.defer_after_callback("layout emulation release failure", function()
					Logger.error(LOG, "Layout emulation release failed: %s.", tostring(consumed))
				end)
			elseif consumed then return true, fence_events end
		end
		if ok and _one_shot_shift then
			local settled, consumed = pcall(_one_shot_shift.key_up, e, keycode)
			if not settled then
				_one_shot_shift.reset()
				SyntheticInput.defer_after_callback("one-shot Shift release failure", function()
					Logger.error(LOG, "One-shot Shift release failed: %s.", tostring(consumed))
				end)
			elseif consumed then return true, fence_events end
		end
	end
	return false, fence_events
end)

-- Per-side shift state. flagsChanged only tells us "shift is down or up" at
-- the aggregate level; with both shifts pressed, the old single-slot tracker
-- was rewritten to whichever side fired the event — including on release,
-- which left shift_side pointing to the wrong side. We now track each shift
-- key independently via its own keycode and derive shift_side from the pair.
local SHIFT_KC_LEFT  = 56
local SHIFT_KC_RIGHT = 60
-- kVK_CapsLock: its flagsChanged with Control held is a Ctrl+Caps Lock press,
-- counted so the field run can judge the secondary_capslock slot.
local CAPS_LOCK_KC   = 57
local _shift_left_down   = false
local _shift_right_down  = false
-- When both shifts are held simultaneously, shift_side reflects the most
-- recently pressed one — that matches the user's "active" intent.
local _shift_last_side   = nil

local function update_shift_side()
	if _shift_left_down and _shift_right_down then
		CoreState.shift_side = _shift_last_side or "left"
	elseif _shift_left_down then
		CoreState.shift_side = "left"
	elseif _shift_right_down then
		CoreState.shift_side = "right"
	else
		CoreState.shift_side = nil
	end
end

local function reset_shift_side()
	_shift_left_down, _shift_right_down, _shift_last_side = false, false, nil
	update_shift_side()
end

shift_tap = EventTapGate.new({ eventtap.event.types.flagsChanged },
	function(e)
		local provenance, provenance_status, fence = EventProvenance.classify_with_fence(
			e, "keymap.shift")
		local fence_events = fence and fence.events or nil
		if fence and fence.consume_original == true then return true, fence_events end
		-- A selftest modifier edge follows the selftest key rule (keyDown wrapper).
		if provenance and provenance.selftest == true then
			if not SelftestGate.admits(provenance) then return true, fence_events end
			provenance, provenance_status = nil, EventProvenance.STATUS_FOREIGN
		end
		if provenance then return false end
		if _callbacks_retired then return false, fence_events end
		_user_hotstring_input = {}
		-- Right Option holding a custom modifier of the emulated layout (Neo's
		-- Mod4): its edges are that key's press and release, never Option's.
		if provenance_status ~= EventProvenance.STATUS_UNREADABLE then
			local read, keycode = pcall(e.getKeyCode, e)
			if read then
				local settled, consumed = pcall(LayoutEmulation.flags_changed, e, keycode)
				if not settled then
					LayoutEmulation.reset()
					SyntheticInput.defer_after_callback("layout emulation modifier failure", function()
						Logger.error(LOG, "Layout emulation modifier edge failed: %s.", tostring(consumed))
					end)
				elseif consumed then return true, fence_events end
			end
		end
		if provenance_status == EventProvenance.STATUS_UNREADABLE then
			_shift_left_down = false
			_shift_right_down = false
			_shift_last_side = nil
			update_shift_side()
			-- An unread edge may be the hold's release: its shortcuts are no longer known.
			CoreState.tap_hold_modifier_hand = nil
			return false, fence_events
		end
		local ok, result = pcall(function()
			local kc = e:getKeyCode()
			local f  = e:getFlags()
			M.observe_modifier_edge(f)
			local sequences = package.loaded["shortcuts.engine.sequences"]
			if sequences then pcall(sequences.on_flags_changed, kc, f) end
			-- Its own pcall: a watch failure must never pass for a shift-side one.
			if _tap_copy and CoreState.processing_paused ~= true and SyntheticInput.admission_open() then
				local _, stamp = EventClock.lateness_ms(e)
				pcall(_tap_copy.modifier_edge, _tap_copy, kc, f, stamp)
			end

			local masks = eventtap.event.rawFlagMasks
			local raw_ok, raw = pcall(function() return e:rawFlags() end)
			raw = raw_ok and math.tointeger(raw) or nil
			local left_mask = type(masks) == "table" and math.tointeger(masks.deviceLeftShift) or nil
			local right_mask = type(masks) == "table" and math.tointeger(masks.deviceRightShift) or nil
			local sided = raw ~= nil and left_mask and left_mask > 0 and right_mask and right_mask > 0
				and ((raw & (left_mask | right_mask)) ~= 0 or not f.shift)
			if sided then
				local left, right = (raw & left_mask) ~= 0, (raw & right_mask) ~= 0
				if kc == SHIFT_KC_LEFT and left and not _shift_left_down then _shift_last_side = "left" end
				if kc == SHIFT_KC_RIGHT and right and not _shift_right_down then _shift_last_side = "right" end
				_shift_left_down, _shift_right_down = left, right
			elseif kc == SHIFT_KC_LEFT then
				_shift_left_down = not _shift_left_down
				if _shift_left_down then _shift_last_side = "left" end
			elseif kc == SHIFT_KC_RIGHT then
				_shift_right_down = not _shift_right_down
				if _shift_right_down then _shift_last_side = "right" end
			end
			if kc == CAPS_LOCK_KC and f.ctrl then
				CapsLockChordEvidence.note_press()
			end

			-- Hard reconcile: if the OS says shift is not down, neither side
			-- can be down — clears any drift from missed events.
			if not f.shift then
				_shift_left_down  = false
				_shift_right_down = false
				_shift_last_side  = nil
			end

			update_shift_side()
			return false
		end)
		if not ok then
			_shift_left_down = false
			_shift_right_down = false
			_shift_last_side = nil
			update_shift_side()
			if CoreState.processing_paused ~= true then
				SyntheticInput.defer_after_callback("shift-side diagnostic", function()
					Logger.error(LOG, "Shift-side detection failure: %s.", tostring(result))
				end)
			end
			return false, fence_events
		end
		return result, fence_events
	end
)

-- Pointer activity that never moves the text cursor: motion, drags, scroll and
-- trackpad gestures. They reach this tap only to cancel a pending prediction
-- (maintainer decision 2026-11-06: predictions run only while the user does
-- nothing). These types fire at 60-200 Hz, so their branch is one type lookup
-- and one engine flag read while no prediction is pending, and never touches
-- the hotstring buffer: scroll and motion leave the caret where it was.
local POINTER_ACTIVITY_TYPES = {}
for _, type_name in ipairs({ "mouseMoved", "leftMouseDragged", "rightMouseDragged",
	"otherMouseDragged", "scrollWheel", "gesture", "magnify", "swipe", "rotate",
	"smartMagnify" }) do
	local type_code = eventtap.event.types[type_name]
	if type_code ~= nil then POINTER_ACTIVITY_TYPES[type_code] = type_name end
end
local MOUSE_TAP_TYPES = {
	eventtap.event.types.leftMouseDown,
	eventtap.event.types.rightMouseDown,
	eventtap.event.types.middleMouseDown,
}
for type_code in pairs(POINTER_ACTIVITY_TYPES) do MOUSE_TAP_TYPES[#MOUSE_TAP_TYPES + 1] = type_code end
local MOUSE_DELTA_X = eventtap.event.properties.mouseEventDeltaX
local MOUSE_DELTA_Y = eventtap.event.properties.mouseEventDeltaY

--- Cancels a pending prediction on cursor-neutral pointer activity.
--- @param e userdata The pointer event.
--- @param type_name string Its POINTER_ACTIVITY_TYPES name.
--- @return boolean false Never consumes the event.
local function observe_pointer_activity(e, type_name)
	if _callbacks_retired or CoreState.processing_paused == true then return false end
	if not LLMBridge.has_pending_prediction() then return false end
	-- Ergopti's own pointer output (mouse keys, gestures) is not user activity.
	if EventProvenance.is_owned(e) then return false end
	if type_name == "mouseMoved" and MOUSE_DELTA_X and MOUSE_DELTA_Y then
		local ok, dx, dy = pcall(function()
			return e:getProperty(MOUSE_DELTA_X), e:getProperty(MOUSE_DELTA_Y)
		end)
		if ok and dx == 0 and dy == 0 then return false end
	end
	LLMBridge.note_user_activity(type_name)
	return false
end

--- Forgets the typed word and quarantines the predictions after a click: the
--- caret moved somewhere unobservable. The mouse tap calls it for a physical
--- click, a pointer action for its own, which that tap skips.
function M.note_click()
	-- Close the runtime in O(1): Canvas, AX, task cancellation and logging run
	-- only after Quartz received the original mouse event.
	CoreState.undoable = nil
	TypedWordOwner.empty(CoreState, "elsewhere", CoreState.click_resets_word == true)
	-- hotstrings.click_resets_word: the caret moved somewhere unobservable;
	-- by default the next run is a new word, as on the other drivers.
	_last_input_navigated = CoreState.click_resets_word == true
	cancel_action_preview_recovery()
	LLMBridge.set_runtime_quarantined(true)
	local scheduled = SyntheticInput.defer_after_callback("keymap mouse reset",
		function()
			local reset_ok, reset_err = xpcall(function()
				LLMBridge.check_nav_reset()
				LLMBridge.reconcile_observation_gap()
			end, debug.traceback)
			if reset_ok then return end
			-- Reuse the retained outage retry if a downstream reset fails. This
			-- stays off CGEventTap and leaves the runtime closed meanwhile.
			invalidate_observed_context()
			error(reset_err, 0)
		end)
	if not scheduled then
		-- A failed timer allocation must not reopen stale prediction state.
		invalidate_observed_context()
	end
end

-- Clicks reset the word: the caret moved somewhere unobservable. The other
-- pointer types only cancel a pending prediction (observe_pointer_activity).
mouse_tap = EventTapGate.new(
	MOUSE_TAP_TYPES,
	function(e)
		local activity_type = POINTER_ACTIVITY_TYPES[e:getType()]
		if activity_type then return observe_pointer_activity(e, activity_type) end
		-- A click can move focus to another app before the deferred broker runs.
		-- Claim older output here and return it ahead of the original mouseDown, even
		-- when the optional keystats tap is disabled. Otherwise an Ergopti shortcut
		-- queued for app A can land in app B after the click changes focus.
		local provenance, provenance_status, fence = EventProvenance.classify_with_fence(
			e, "keymap.mouse")
		local fence_events = fence and fence.events or nil
		if fence and fence.consume_original == true then return true, fence_events end
		if provenance then return false end
		if _callbacks_retired then return false, fence_events end
		-- ScriptControl leaves the physical tap installed so the click itself still
		-- passes through, but PAUSE owns every keymap mutation and deferred reset.
		-- Claim any older synthetic fence above, then stop before touching context.
		if CoreState.processing_paused == true then return false, fence_events end
		-- A modifier held through a click was used with it: its release is no tap.
		if _tap_copy then _tap_copy:activity() end
		local sequences = package.loaded["shortcuts.engine.sequences"]
		if sequences then sequences.on_pointer() end
		if provenance_status == EventProvenance.STATUS_UNREADABLE then
			invalidate_observed_context()
			return false, fence_events
		end
		M.note_click()
		return false, fence_events
	end
)

-- Bundled Hammerspoon normally re-enables a tap in native code when
-- CoreGraphics reports a callback timeout, before returning to Lua. Keep an
-- independent watchdog for any tap that remains disabled after another native
-- or lifecycle failure; otherwise keystrokes pass through without expansions.
--
-- The interval bounds the outage when native recovery does not restore the tap.
-- It was 5 s — several sentences of typing during which no expansion fires and
-- the buffer stops tracking the screen. The check is three CGEventTapIsEnabled
-- reads on a timer, nowhere near the keystroke path, so buying back four
-- seconds of dead typing costs nothing worth measuring.
local TAP_WATCHDOG_SEC = 1
local _watchdog_timer  = nil
local _watchdog_generation = 0
local _watchdog_committed = false
local tap_watchdog

-- The taps the watchdog could not re-enable, by name. A tap macOS keeps
-- disabling (a revoked Accessibility or Input Monitoring permission) failed its
-- restart every second with an ERROR each time and nothing in the menu: the
-- hotstrings were dead while every switch read on. The first failed restart is
-- logged once and paired with the line of its recovery; the retries between
-- them are silent, and the Hotstrings title reads the typing taps among them
-- (M.taps_down, hotstrings/ui/menu/status.lua).
local _restart_failed = {}

-- The taps every keystroke goes through: while one of them stays disabled, no
-- hotstring expands. The passive mouse tap only resets predictive state.
local TYPING_TAPS = { "keyDown", "loopbackKeyUp", "flagsChanged" }

--- Reads the native enablement of one keymap event tap.
--- @param name string Tap name for the log lines.
--- @param event_tap table|nil Native event tap.
--- @param quiet boolean|nil True while the tap is already known down: its
---   failed probes were logged when it went down.
--- @return boolean enabled
--- @return boolean state_ok False when the native state could not be read.
eventtap_is_enabled = function(name, event_tap, quiet)
	if not event_tap or type(event_tap.isEnabled) ~= "function" then
		if not quiet then Logger.error(LOG, "Keymap %s eventtap has no verifiable native state.", name) end
		return false, false
	end
	local ok, enabled = pcall(event_tap.isEnabled, event_tap)
	if not ok then
		if not quiet then
			Logger.error(LOG, "Keymap %s eventtap state probe failed: %s.", name, tostring(enabled))
		end
		return false, false
	end
	return enabled == true, true
end


--- Starts one keymap event tap and verifies its native enablement.
--- @param name string Tap name for the log lines.
--- @param event_tap table|nil Native event tap.
--- @param quiet boolean|nil True when the caller logs the failure itself: the
---   watchdog names it once in its outage line, then retries silently.
--- @return boolean started
--- @return string|nil detail Why the start failed.
start_eventtap = function(name, event_tap, quiet)
	if not event_tap or type(event_tap.start) ~= "function" then
		if not quiet then Logger.error(LOG, "Keymap %s eventtap cannot be started.", name) end
		return false, "the tap cannot be started"
	end
	local ok, result = pcall(event_tap.start, event_tap)
	local enabled, state_ok = eventtap_is_enabled(name, event_tap, quiet)
	if state_ok and enabled then
		if not ok then
			Logger.warn(LOG,
				"Keymap %s eventtap start raised after native enablement: %s.",
				name, tostring(result))
		end
		return true
	end
	local detail = not ok and ("its start failed: " .. tostring(result))
		or (state_ok and "its start did not commit" or "its native state is unreadable")
	if quiet then return false, detail end
	if not ok then
		Logger.error(LOG, "Keymap %s eventtap start failed: %s.", name, tostring(result))
	elseif state_ok then
		Logger.error(LOG, "Keymap %s eventtap start did not commit.", name)
	end
	return false, detail
end


--- Whether a tap is one every keystroke goes through.
--- @param name string Tap name.
--- @return boolean
local function is_typing_tap(name)
	for _, typing in ipairs(TYPING_TAPS) do
		if typing == name then return true end
	end
	return false
end


--- Records that the watchdog could not re-enable a tap, logged once per outage.
--- @param name string Tap name.
--- @param detail string|nil Why its restart failed.
local function note_tap_down(name, detail)
	_restart_failed[name] = true
	if is_typing_tap(name) then
		Logger.error(LOG,
			"Keymap %s event tap stays disabled (%s): no hotstring expands until it recovers; "
				.. "the watchdog retries it every %s s without logging each attempt.",
			name, tostring(detail), tostring(TAP_WATCHDOG_SEC))
	else
		Logger.warn(LOG,
			"Keymap %s event tap stays disabled (%s): clicks no longer reset the predictions; "
				.. "the watchdog retries it every %s s without logging each attempt.",
			name, tostring(detail), tostring(TAP_WATCHDOG_SEC))
	end
end


--- Records that a tap reported down runs again, the pair of its down line.
--- @param name string Tap name.
local function note_tap_recovered(name)
	_restart_failed[name] = nil
	Logger.info(LOG, "Keymap %s event tap re-enabled after its outage.", name)
end


--- Forgets every outage when the engine stops or starts afresh, closing each
--- down line with its pair: the restart owns the taps from here.
--- @param reason string What ends the watch, for the log line.
local function forget_taps_down(reason)
	for _, name in ipairs({ "keyDown", "loopbackKeyUp", "flagsChanged", "mouse" }) do
		if _restart_failed[name] then
			_restart_failed[name] = nil
			Logger.info(LOG, "Keymap %s event tap outage no longer watched: %s.", name, reason)
		end
	end
end


local function stop_eventtap(name, event_tap)
	if not event_tap or type(event_tap.stop) ~= "function" then
		Logger.error(LOG, "Keymap %s eventtap cannot be stopped.", name)
		return false
	end
	local ok, result = pcall(event_tap.stop, event_tap)
	if not ok then
		Logger.error(LOG, "Keymap %s eventtap stop failed: %s.", name, tostring(result))
		return false
	end
	local enabled, state_ok = eventtap_is_enabled(name, event_tap)
	if not state_ok or enabled then
		Logger.error(LOG, "Keymap %s eventtap stop did not commit.", name)
		return false
	end
	return true
end


local function watchdog_is_running(timer)
	if not timer then return false, false end
	local member_ok, member_or_err = pcall(function() return timer.running end)
	if not member_ok then return false, false end
	if type(member_or_err) == "function" then
		local ok, running = pcall(member_or_err, timer)
		return ok and running == true, ok and type(running) == "boolean"
	end
	-- The pure-Lua test adapter exposes native timer state as a boolean field.
	if type(timer) == "table" and type(member_or_err) == "boolean" then
		return member_or_err == true, true
	end
	return false, false
end


local function stop_watchdog()
	local timer = _watchdog_timer
	-- Fence every callback generation before crossing the native stop boundary.
	_watchdog_generation = _watchdog_generation + 1
	_watchdog_committed = false
	if not timer then return true end
	local method_ok, stop_method = pcall(function() return timer.stop end)
	if not method_ok or type(stop_method) ~= "function" then
		Logger.error(LOG, "Keymap watchdog has no stop capability: %s.", tostring(stop_method))
		return false
	end
	local ok, result = pcall(stop_method, timer)
	if not ok then
		Logger.error(LOG, "Keymap watchdog stop failed: %s.", tostring(result))
		return false
	end
	local running, state_ok = watchdog_is_running(timer)
	if not state_ok or running then
		Logger.error(LOG, "Keymap watchdog stop did not commit.")
		return false
	end
	_watchdog_timer = nil
	return true
end


local function start_watchdog()
	if not stop_watchdog() then return false end
	local candidate = nil
	local generation = _watchdog_generation + 1
	local ok_new, timer = pcall(hs.timer.new, TAP_WATCHDOG_SEC, function()
		Logger.pcall(LOG, tap_watchdog, candidate, generation)
	end)
	local method_ok, start_method = pcall(function() return timer and timer.start end)
	if not ok_new or not timer or not method_ok or type(start_method) ~= "function" then
		Logger.error(LOG, "Keymap watchdog creation failed: %s.", tostring(timer))
		return false
	end
	candidate = timer
	_watchdog_timer = candidate
	_watchdog_generation = generation
	local ok_start, result = pcall(start_method, timer)
	if not ok_start then
		Logger.error(LOG, "Keymap watchdog start failed: %s.", tostring(result))
		stop_watchdog()
		return false
	end
	if not watchdog_is_running(timer) then
		Logger.error(LOG, "Keymap watchdog start did not commit.")
		stop_watchdog()
		return false
	end
	_watchdog_committed = true
	return true
end


local function taps_are_enabled()
	return eventtap_is_enabled("keyDown", tap)
		and eventtap_is_enabled("loopbackKeyUp", loopback_keyup_tap)
		and eventtap_is_enabled("flagsChanged", shift_tap)
		and eventtap_is_enabled("mouse", mouse_tap)
end

--- The native state of each keymap event tap, read without changing any, for
--- the field run's event tap check (diagnostics/engine/field_check/probes.lua).
--- @return table states { started, watchdog, taps = { { name, state } } } where
---   state is "enabled", "disabled", "absent" or "unreadable", in a fixed order.
function M.tap_states()
	local taps = {}
	for _, entry in ipairs({ { "keyDown", tap }, { "loopbackKeyUp", loopback_keyup_tap },
		{ "flagsChanged", shift_tap }, { "mouse", mouse_tap } }) do
		local state = "absent"
		if entry[2] then
			local enabled, state_ok = eventtap_is_enabled(entry[1], entry[2])
			state = not state_ok and "unreadable" or (enabled and EventTapGate.is_open() and "enabled" or "disabled")
		end
		taps[#taps + 1] = { name = entry[1], state = state }
	end
	return { started = _started == true, watchdog = _watchdog_committed == true, taps = taps }
end

--- The text automation mode of the focused window, for the Hotstrings title
--- (hotstrings/ui/menu/status.lua): mode, reason and its start in monotonic
--- nanoseconds (km_utils.text_automation_state). An in-memory read.
--- @return string mode
--- @return string reason
--- @return number|nil since_ns
function M.text_automation_state()
	return km_utils.text_automation_state()
end

--- The typing taps the watchdog could not re-enable, for the Hotstrings title
--- (hotstrings/ui/menu/status.lua). An in-memory read: the menu
--- watch calls it every second.
--- @return table|nil names Tap names in a fixed order; nil while none is down
---   or the engine is stopped.
function M.taps_down()
	if _started ~= true then return nil end
	local names = {}
	for _, name in ipairs(TYPING_TAPS) do
		if _restart_failed[name] then names[#names + 1] = name end
	end
	return #names > 0 and names or nil
end

tap_watchdog = function(timer, generation)
	if _started ~= true
		or _watchdog_committed ~= true
		or _watchdog_timer ~= timer
		or _watchdog_generation ~= generation then
		return
	end
	-- Timer allocation in the HID callback is best-effort. This periodic path is
	-- the independent retry that guarantees a closed observation-gap latch cannot
	-- strand predictions forever.
	if CoreState.processing_paused ~= true
		and _context_reconcile_pending and _context_reconcile_timer == nil then
		reconcile_observed_context_async()
	end
	local function revive(name, t)
		if not t then return false end
		local was_down = _restart_failed[name] == true
		if eventtap_is_enabled(name, t, was_down) then
			-- Re-armed elsewhere (the keyDown error handler): it invalidated
			if was_down then note_tap_recovered(name) end
			return false
		end
		if name == "flagsChanged" then reset_shift_side() end
		if not was_down then
			-- The passive mouse tap only resets predictive state and its recovery never
			-- interrupts typing, so reserve WARNING for the typing-critical taps
			local recovery_logger = name == "mouse" and Logger.debug or Logger.warn
			recovery_logger(LOG, "macOS disabled the %s event tap — re-enabling.", name)
		end
		-- Always quiet: a first failure is named once below, the retries are silent
		local started, detail = start_eventtap(name, t, true)
		if started then
			if was_down then note_tap_recovered(name) end
			return true
		end
		if not was_down then note_tap_down(name, detail) end
		return false
	end
	local keydown_revived = revive("keyDown", tap)
	local keyup_revived = revive("loopbackKeyUp", loopback_keyup_tap)
	-- A press made while the tap was off reached the application undecided:
	-- name the outage when the user was typing around it.
	if keydown_revived then KeystrokeIntegrity.note_exposure("a keyDown event-tap outage") end
	if keydown_revived or keyup_revived then
		pcall(KeyEventHealth.note_transition, "a keymap event-tap outage")
	end
	if (keydown_revived or keyup_revived) and _one_shot_shift then _one_shot_shift.reset() end
	revive("flagsChanged", shift_tap)
	revive("mouse", mouse_tap)
	-- The key pairing lines queued by the taps are written here, off the taps.
	pcall(KeyEventHealth.flush)
	-- Only the keyDown tap feeds the buffer, so only its outage invalidates it.
	if keydown_revived and CoreState.processing_paused ~= true then
		invalidate_observed_context()
	end
end

--- Builds the tap-hold copy watch over the live adapters.
--- @return table watch hotstrings/engine/expander/tap_copy.lua owner.
local function build_tap_copy()
	local TapCopy = require("hotstrings.engine.expander.tap_copy")
	local CopyCheck = require("tap_hold.engine.copy_check")
	local Clipboard = require("clipboard.adapters.clipboard")
	local log_name = "keymap.tap_copy"
	local function log(level, fmt, ...) Logger[level](log_name, fmt, ...) end
	local function warn_user()
		local ok, sent_or_err = pcall(require("core.ui.engine.notifications").notify,
			require("core.i18n.engine.i18n").get("notify.tap_hold.copy_failed"), nil, "warning")
		if not ok or sent_or_err ~= true then
			Logger.error(log_name, "Copy failure notice was not delivered: %s.", tostring(sent_or_err))
		end
	end
	local report = CopyCheck.reporter(log, warn_user)
	local watch
	local checker = CopyCheck.new({
		verify_ms = require("core.timing.engine.timings").ms("tap_hold", "copy_verify_ms"),
		read_counter = function() return (Clipboard._change_count()) end,
		send_copy = function() return SyntheticInput.emit_key_stroke({ "cmd" }, "c", 0) == true end,
		after = function(delay_ms, callback)
			local handle, committed = TimerScheduler.after(delay_ms / 1000, callback)
			return committed == true and handle or nil
		end,
		cancel = TimerScheduler.cancel,
		-- Each outcome is counted for the field run (TapCopy statistics).
		report = function(outcome, detail)
			if watch then watch:note_outcome(outcome) end
			report(outcome, detail)
		end,
	})
	watch = TapCopy.new({
		change_count = function() return (Clipboard._change_count()) end,
		capture_destination = km_utils.capture_text_destination,
		destination_current = km_utils.owns_text_destination,
		duration_ms = EventClock.duration_ms,
		defer = SyntheticInput.defer_after_callback,
		event_flags = function(event) return event:getFlags() end,
		event_chars = function(event) return event:getCharacters(true) end,
		key_config = require("tap_hold.engine.deployed_tap")(function() return require("keyboard.engine"), require("keyboard.engine.runtime.generator") end),
		tap_wait_ms = function(key_id) return require("keyboard.engine.runtime.generator").last_tap_waits()[key_id] or 0 end,
		log = log,
		checker = checker,
	})
	return watch
end

--- The tap-hold copy watch's statistics since the keymap started, for the field
--- run (diagnostics/engine/field_check/tap_copy.lua).
--- @return table|nil stats nil before the keymap started.
function M.tap_copy_statistics()
	return _tap_copy and _tap_copy:statistics() or nil
end

--- Starts the eventtap listeners and attaches them to the OS event queue.
--- Starts the layout emulation owner (layouts/engine/registry/emulation.lua) and
--- game chat mode (hotstrings/engine/expander/game_chat_mode.lua) once
--- per Lua VM, before the keymap tap: the tap rewrites key-downs through it. The
--- boot calls it; a layout that cannot be emulated is logged by its owner and
--- leaves the system layout typing.
--- @return boolean ok The emulation's first reload answer.
function M.start_layout_emulation()
	if _layout_emulation_started then error("the layout emulation is already started", 2) end
	_layout_emulation_started = true
	local ok = LayoutEmulation.start({
		-- Game mode leaves every key to macOS, as a pause does (game_chat_mode.lua).
		is_paused = function() return CoreState.processing_paused == true or not GameChatMode.ergopti_on() end,
		-- What a layout's own repeat and magic keys read: the hotstrings' buffer.
		typed_text = function() return CoreState.buffer end,
	})
	-- Game mode and chat mode in the listed games, read by the keymap tap.
	GameChatMode.init(require("platform.system.game_chat_ports").ports({ read_config = LayoutEmulation.read_config }))
	GameChatMode.start()
	return ok
end

function M.start()
	_user_hotstring_lifecycle = {}
	if _started and _watchdog_committed == true
		and taps_are_enabled() and watchdog_is_running(_watchdog_timer)
		and diagnostic_mailbox_is_running()
	then
		return true
	end
	-- No event from a partial acquisition may enter the engine until every
	-- native owner has committed, even when rollback itself cannot finish.
	_callbacks_retired = true
	if _started or _action_listener_registered or _watchdog_timer
		or _diagnostic_mailbox_started or diagnostic_mailbox_is_running()
		or eventtap_is_enabled("keyDown", tap)
		or eventtap_is_enabled("loopbackKeyUp", loopback_keyup_tap)
		or eventtap_is_enabled("flagsChanged", shift_tap)
		or eventtap_is_enabled("mouse", mouse_tap)
	then
		Logger.warn(LOG, "Keymap start found partial native ownership — rolling it back before retry.")
		if M.stop(true) ~= true then
			Logger.error(LOG, "Keymap start refused: partial ownership could not be rolled back.")
			return false
		end
	end
	if not _one_shot_shift then
		_one_shot_shift = require("keyboard.adapters.one_shot_shift").new({ magic = M.get_trigger_char })
	end

	if not _tap_copy then _tap_copy = build_tap_copy() end
	ControlSentinels.set_listener("keymap.one_shot_shift", function(signal)
		if signal == ControlSentinels.ONE_SHOT_SHIFT then M.arm_one_shot_shift() end
	end)
	local tracking_generation = km_utils.start_ignored_win_tracking(
		CoreState.ignored_window_titles, CoreState.ignored_window_patterns)
	if type(tracking_generation) ~= "number" then
		Logger.error(LOG, "Keymap start refused: ignored-window tracking is not settled.")
		return false
	end
	_last_window_context_generation = tracking_generation
	-- Establish the narrow current-app/current-window watchers before key capture.
	-- The former deferred hs.window.filter.default setup still shared HS's runloop:
	-- a key arriving during its multi-second global enumeration could time out the
	-- tap. The replacement performs no global window enumeration and publishes a
	-- clean cache before the tap starts; a transient AX failure stays fail-closed.
	local prepared, prepare_result = xpcall(function()
		return km_utils.prewarm_ignored_win_watchers(
			CoreState.ignored_window_titles, CoreState.ignored_window_patterns)
	end, debug.traceback)
	if not prepared or prepare_result ~= true then
		Logger.warn(LOG, "Ignored-window watcher preparation incomplete; tracking remains fail-closed: %s.",
			tostring(prepare_result))
	end
	if not _action_listener_registered then
		-- Register the last fully safe epoch, not the current one. If an action
		-- occurred while taps were stopped, the adapter immediately schedules the
		-- async reset instead of falsely acknowledging that unreset token.
		local listener_ok, listener_result = pcall(SyntheticInput.register_action_listener,
			ACTION_EPOCH_LISTENER_ID, reconcile_action_epoch_async, _last_action_epoch)
		if not listener_ok or listener_result ~= true then
			Logger.error(LOG, "Keymap action-listener start failed: %s.", tostring(listener_result))
			M.stop(true)
			return false
		end
		_action_listener_registered = true
		observe_action_epoch(SyntheticInput.current_action_epoch())
	end
	Logger.start(LOG, "Starting keymap engine…")
	local mailbox_ok, mailbox_result = xpcall(HidDiagnosticMailbox.start, debug.traceback)
	if not mailbox_ok or mailbox_result ~= true then
		Logger.error(LOG,
			"Keymap start rolled back because the off-HID diagnostic pump is unavailable.")
		M.stop(true)
		return false
	end
	_diagnostic_mailbox_started = true
	-- Auto-arm latency sampling when the log level is already DEBUG so the user
	-- gets measurements without any console intervention. In production (INFO or
	-- WARNING) _enabled stays false and Perf.is_enabled() in onKeyDown short-circuits
	-- in a single table read — zero steady-state cost.
	if Logger.is_enabled(Logger.LEVELS.DEBUG) then
		Perf.set_enabled(true)
		Logger.info(LOG, "Perf sampling auto-enabled (DEBUG log level active).")
	end
	local tap_specs = {
		{ "keyDown", tap },
		{ "loopbackKeyUp", loopback_keyup_tap },
		{ "flagsChanged", shift_tap },
		{ "mouse", mouse_tap },
	}
	for _, spec in ipairs(tap_specs) do
		if not start_eventtap(spec[1], spec[2]) then
			Logger.error(LOG, "Keymap start rolled back after %s eventtap failure.", spec[1])
			M.stop(true)
			return false
		end
	end

	-- Arm the independent backstop for any tap still observed disabled.
	if not start_watchdog() then
		Logger.error(LOG, "Keymap start rolled back after watchdog failure.")
		M.stop(true)
		return false
	end

	_callbacks_retired = false
	forget_taps_down("the keymap engine restarted its taps")
	TypedWordOwner.start(CoreState)
	_started = true
	require("hotstrings.engine.access_grant").follow(function() return _started end, CoreState, _one_shot_shift, reset_shift_side, invalidate_observed_context)
	Logger.success(LOG, "Keymap engine started.")
	return true
end

--- Stops the eventtap listeners and cleans up prediction state.
--- @param teardown boolean|nil Also destroy ignored-window watchers on reload/quit.
function M.stop(teardown)
	_user_hotstring_lifecycle = {}
	Logger.start(LOG, "Stopping keymap engine…")
	-- A held submit key still depends on the replacement's settle fence. Keep
	-- context guards and taps alive until replay settles; an early teardown would
	-- leave an autonomous global Enter without focus-change revocation authority.
	local replay_ok, replay_result = xpcall(function()
		return TerminatorReplay.flush_now("keymap engine stopping")
	end, debug.traceback)
	local terminator_settled = replay_ok
		and TerminatorReplay.is_settled() == true
	if not terminator_settled then
		Logger.error(LOG, "Pending terminator teardown did not commit (result: %s).", tostring(replay_result))
		return false
	end
	CoreState.lifecycle_generation = (CoreState.lifecycle_generation or 0) + 1
	TemplateRuntime.stop("driver_stopped")
	_started = false
	forget_taps_down("the keymap engine stopped")
	_callbacks_retired = true
	reset_shift_side()
	if _one_shot_shift then _one_shot_shift.reset() end
	if _tap_copy then _tap_copy:stop() end
	local listener_stopped = true
	if _action_listener_registered then
		local ok, result = pcall(SyntheticInput.unregister_action_listener, ACTION_EPOCH_LISTENER_ID)
		listener_stopped = ok and result ~= false
		if listener_stopped then
			_action_listener_registered = false
		else
			Logger.error(LOG, "Keymap action-listener stop did not commit (result: %s).", tostring(result))
		end
	end
	local watchdog_stopped = stop_watchdog()
	local context_reconcile_stopped = pause_observed_context_reconcile()
	if not context_reconcile_stopped then
		Logger.error(LOG,
			"Context-reconcile timer teardown remains incomplete and retryable.")
	end
	_context_reconcile_pending = false
	_context_reconcile_quiet = false
	_window_context_reconcile_pending = false
	if TypedWordOwner.stop(CoreState) ~= true then
		Logger.error(LOG, "The lock and sleep watcher did not stop; a later stop retries it.")
	end
	CoreState.buffer = ""
	LlmContext.reset(CoreState)
	CoreState.llm_private_mark = ""
	CoreState.start_is_word_boundary = false
	CoreState.start_is_line_start = false
	cancel_action_preview_recovery()
	local taps_stopped = stop_eventtap("keyDown", tap)
	if not stop_eventtap("loopbackKeyUp", loopback_keyup_tap) then taps_stopped = false end
	if not stop_eventtap("flagsChanged", shift_tap) then taps_stopped = false end
	if not stop_eventtap("mouse", mouse_tap) then taps_stopped = false end
	local reset_ok, reset_result = xpcall(LLMBridge.reset_for_teardown, debug.traceback)
	local predictions_reset = reset_ok and reset_result == true
	if not predictions_reset then
		Logger.error(LOG, "LLM teardown reset did not commit (result: %s).", tostring(reset_result))
	end
	-- Stop the escape trap so it does not intercept Escape after reload
	-- (escape-trap-ghost-tap).
	local trap_ok, trap_result = xpcall(LLMBridge.stop, debug.traceback)
	local escape_trap_stopped = trap_ok and trap_result == true
	if not escape_trap_stopped then
		Logger.error(LOG, "LLM Escape-trap teardown did not commit (result: %s).", tostring(trap_result))
	end
	-- Unsubscribe focus-change watchers so callbacks do not accumulate across
	-- reloads (watcher-leak-on-reload).
	local filter_ok, filter_result = true, true
	if teardown == true then
		filter_ok, filter_result = xpcall(km_utils.stop, debug.traceback)
	end
	local window_filter_stopped = filter_ok and filter_result == true
	if not window_filter_stopped then
		Logger.error(LOG, "Ignored-window teardown did not settle (result: %s).",
			tostring(filter_result))
	end

	-- The pump remains live until every key-producing tap is observably stopped.
	-- If native tap teardown fails, retaining the pump is the only way a late
	-- callback can still publish its diagnostic without touching the logger.
	local diagnostic_mailbox_stopped = true
	if _diagnostic_mailbox_started or diagnostic_mailbox_is_running() then
		if not taps_stopped then
			diagnostic_mailbox_stopped = false
			Logger.error(LOG,
				"HID diagnostic pump retained because an event tap is still live.")
		else
			local mailbox_ok, mailbox_result = xpcall(HidDiagnosticMailbox.stop, debug.traceback)
			diagnostic_mailbox_stopped = mailbox_ok and mailbox_result == true
			if diagnostic_mailbox_stopped then
				_diagnostic_mailbox_started = false
			else
				Logger.error(LOG,
					"HID diagnostic pump teardown did not commit; ownership retained for retry.")
			end
		end
	end

	-- CoreState.interceptors and CoreState.preview_providers are deliberately NOT
	-- cleared here. Their only writers are M.register_interceptor and
	-- M.register_preview_provider, called once at boot by dynamic_hotstrings;
	-- M.start() restarts the taps, watchdog and window tracking but has no way to
	-- re-register them. Wiping them on stop() therefore made a disable/enable
	-- cycle ("Tout désactiver" then "Tout activer") permanently kill @-tag
	-- expansion and the dynamic-hotstring preview until a full reload, while
	-- static TOML hotstrings kept working — so the breakage looked arbitrary.
	-- They are already inert while stopped: both are only consulted from
	-- onKeyDownRaw, which cannot run once the tap is stopped.

	local stopped = listener_stopped and watchdog_stopped
		and context_reconcile_stopped and terminator_settled
		and taps_stopped and predictions_reset and escape_trap_stopped
		and window_filter_stopped and diagnostic_mailbox_stopped
	if stopped then
		Logger.success(LOG, "Keymap engine stopped.")
		else
		Logger.error(LOG, "Keymap engine teardown remains incomplete and retryable.")
	end
	return stopped
end

return M

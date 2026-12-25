--- ai/engine/bridge.lua

--- ==============================================================================
--- MODULE: Keymap LLM Bridge
--- DESCRIPTION:
--- Thin orchestrator that connects the keymap core to the LLM prediction engine.
--- Handles the keymap-specific concerns that do not belong in ai/engine/:
--- hotstring detection and preview, keystroke routing for prediction acceptance,
--- and buffer management on navigation or escape events.
---
--- RESPONSIBILITIES:
--- 1. Hotstring preview: each keystroke calls update_preview(), which decides
---    whether to show a hotstring tooltip or arm the inactivity debounce timer.
--- 2. Prediction acceptance: apply_prediction() types the selected completion,
---    updates the in-memory buffer, and delegates chain arming to the engine.
--- 3. Keystroke routing: intercepts arrow keys, Enter, and modifier+digit combos
---    to navigate, accept, or dismiss predictions without disturbing the buffer.
--- 4. Configuration forwarding: all LLM settings flow through here so the
---    menu's public API surface on keymap/init.lua does not need to change.
---
--- NOTE: The actual LLM request, streaming, deduplication, app exclusion, and
--- state management all live in ai/engine/prediction/engine.lua.
--- ==============================================================================

local M = {}

local hs        = hs
local km_utils         = require("hotstrings.engine.expander.utils")
local EventProvenance  = require("diagnostics.adapters.event_provenance")
local SyntheticInput   = require("platform.input.synthetic_input")
local text_utils       = require("core.text.engine.utils")
local core_llm         = require("ai.engine")
local Logger           = require("core.logger.engine.logger")
local InitGuard = require("core.lifecycle.engine.init_guard")
local PhaseStats       = require("metrics.engine.perf.phase_stats")
local Keycodes         = require("platform.input.keycodes")
local keystats        = require("metrics.engine")
local tooltip          = require("core.ui.ui.tooltip")
local PreviewRequests  = require("core.ui.ui.tooltip.preview_requests")
local engine           = require("ai.engine.prediction.engine")
local ToneRewrite      = require("ai.engine.prediction.tone_rewrite")
local ScreenAnswer     = require("ai.engine.prediction.screen_answer")
local SelectionTranslation = require("ai.engine.prediction.selection_translation")
local AgentRunner      = require("ai.engine.agent.runner")
local Registry         = require("hotstrings.engine.expander.registry")
local hotstrings_config = require("hotstrings.engine.catalogue.config")
local expander         = require("hotstrings.engine.expander.expander")
local DictionaryLayer  = require("dictionary.engine.dictionary_layer")
local TimerScheduler   = require("core.events.timer_scheduler")
local DrawThrottle     = require("core.ui.engine.tooltip.draw_throttle")
local ManifestReader = require("menu.engine.manifest_reader")
local HidDiagnosticMailbox = require("diagnostics.engine.hid_diagnostic_mailbox")
local Timings          = require("core.timing.engine.timings")
local ConfigKeys = require("settings.engine.keys")
local LlmContext       = require("ai.engine.api.context")
local ContextBuffer    = require("ai.engine.policy.context_buffer")  -- shared navigation rule of the AI context
local DebouncePlan     = require("ai.engine.request_plan.debounce")  -- shared word-boundary rule of the trigger

local LOG    = "keymap.llm_bridge"
local _state = nil  -- Shared CoreState, injected via M.init().
local _keymap_defaults = nil  -- Exact defaults owner paired with _state.
-- A failed action-epoch reset must not let stale prediction state consume user
-- input. This gate is intentionally bridge-wide: keymap, expander, tooltip and
-- menu callbacks all enter the prediction engine through this module.
local _runtime_quarantined = false
local _safe_action_epoch = SyntheticInput.current_action_epoch()
local _quarantine_hide_pending = false





-- ===================================
-- ===================================
-- ======= 1/ Module Constants =======
-- ===================================
-- ===================================

-- ── macOS key codes ──────────────────────────────────────────────────────────

-- Digit row 1–0 mapped to prediction slot indices 1–10.
local KEYCODE_DIGITS = {
	[18] = 1, [19] = 2, [20] = 3, [21] = 4, [23] = 5,
	[22] = 6, [26] = 7, [28] = 8, [25] = 9, [29] = 10,
}

local KEYCODE_ESCAPE    = Keycodes.ESCAPE   -- Escape key consumed by the dynamic escape trap
local KEYCODE_RETURN    = Keycodes.RETURN   -- Main Return key (accepts the active prediction)
local KEYCODE_ENTER     = 76   -- Numpad Enter (same behaviour as Return)
local KEYCODE_TAB       = 48   -- Tab: accepts the highlighted prediction and stops all streaming
local EMPTY_MODIFIERS   = {}   -- Submit keys are owned only as bare physical keys.

-- Step of each arrow keycode through the shown predictions: ↑/← previous,
-- ↓/→ next, as the tooltip watcher moves and as its footer (↑/← ◀ ▶ ↓/→) says.
local ARROW_NAVIGATION_DELTA = {
	[123] = -1,  -- Left arrow
	[126] = -1,  -- Up arrow
	[124] = 1,   -- Right arrow
	[125] = 1,   -- Down arrow
}

-- ── UI / display parameters ──────────────────────────────────────────────────

-- Fallback sentinel used when no row contributes a timeout. A committed row
-- with no deadline carries duration 0, which TooltipConfig turns into the shared
-- safety lifetime (TWD-1).
local INFINITE_TOOLTIP_SEC       = Timings.sec("tooltip", "infinite_ttl_ms")  -- 24h stand-in for "never auto-dismiss"
-- The shortest time between two draws of the preview. The first is drawn on the
-- next runloop tick, and keystrokes that follow within the window fold into one
-- draw of the newest rows (core.ui.engine.tooltip.draw_throttle, the rule of the
-- three drivers): a canvas layout, an anchor query and a VoiceOver notice each.
local PREVIEW_DRAW_WINDOW_MS = Timings.ms("tooltip", "preview_render_throttle_ms")
local MILLISECONDS_PER_SECOND = 1000
-- Tiny offset added on top of the tooltip timeout when chaining LLM after a hotstring,
-- so the LLM fires just after the tooltip would normally close.
local HOTSTRING_CHAIN_OFFSET_SEC = 0.05

-- Upper bound on the raw→plain cache populated by provider callbacks. Previews
-- run on every keystroke and each provider returns a raw replacement that
-- needs tokens_from_repl() + plain_text() before it can be compared against
-- the buffer. In practice providers emit a small handful of distinct raw
-- strings, so a cache makes the per-keystroke work a single table lookup.
-- The cap exists purely as a safety net: a pathological provider returning
-- an unbounded set of unique strings would otherwise grow the table
-- forever. When the cap is hit we reset the table — simpler than LRU
-- bookkeeping and fine for a rare overflow.
local PROVIDER_CACHE_MAX = 1024

-- Width of the placeholder a row falls back to when the personal-info field
-- classification cannot be reached at all. Fixed rather than the value's own
-- length: how long a secret is, is itself a hint about which one it is.
local UNCLASSIFIED_PREVIEW_BULLETS = 8

-- Canonical LLM defaults, owned by ai/engine; used to seed bridge-local flags.
local LLM_DEFAULTS = core_llm.DEFAULT_STATE





-- ================================
-- ================================
-- ======= 2/ Mutable State =======
-- ================================
-- ================================

-- The most recently shown hotstring suggestion; kept for dismissal telemetry.
local last_shown_hotstring = nil

--- Whether a previewed match may be written to the PERSISTED telemetry.
---
--- A named predicate rather than an inline `not m.is_private` at each of the two
--- call sites, because those two sites are 100 lines apart, one of them fires
--- from a different function entirely (reset_predictions, on dismissal), and the
--- last time this rule was applied per-site rather than at the decision it was
--- applied to one of them and missed the other for months.
---
--- The rule: both columns are secret. The replacement IS the IBAN and the
--- trigger is a fragment of it, so redacting one and keeping the other still
--- leaks — the row is withheld whole.
---
--- This is NOT the same rule as the tooltip's. The screen shows a declared
--- secret partially masked (last four characters, so the user can still confirm
--- WHICH value is about to be typed); the persisted row shows nothing at all,
--- because a log outlives the moment and is read by tools, not by the person who
--- owns the value. Neither rule touches what gets TYPED.
--- @param match table|nil A preview match, or the last_shown_hotstring record.
--- @return boolean True when the row may be persisted.
local function may_persist_preview(match)
	if type(match) ~= "table" then return false end
	return not match.is_private
end

--- Exposed for tests. The two call sites are deferred through a timer and land
--- in a module the harness cannot substitute reliably, so the decision is
--- asserted here directly rather than through a preview that never reaches it.
M._may_persist_preview = may_persist_preview

-- Persistent Escape trap, created lazily on first tooltip show.
-- Inserting a new eventtap at HEAD ensures it fires before any pre-existing tap (e.g. Raycast).
-- The trap checks tooltip.is_visible() at runtime so it never needs to be disarmed.
local _escape_trap = nil

-- Identity of the most recently REQUESTED preview render.
--
-- The hotstring preview used to render synchronously inside the HID callback,
-- and rendering is not cheap: resolving the anchor performs cross-process
-- accessibility IPC and creates and destroys eventtaps, on EVERY preview
-- keystroke. Against a beach-balling front app that IPC blocks until the AX
-- timeout, which is long enough for macOS to disable the whole keyboard tap for
-- being unresponsive — taking the driver down with it. The render is therefore
-- deferred by one runloop tick, exactly as the LLM tooltip already defers its
-- own re-renders.
--
-- Deferring introduces a gap in which the preview can be superseded or
-- dismissed, so each request is stamped: a pending render that is no longer the
-- newest drops itself rather than resurrecting a tooltip the user has already
-- dismissed or replaced. Declared above every closure that reads it — a local
-- declared below one binds a nil global instead.
local _preview_render_generation = 0

-- Every zero-delay preview/telemetry callback is still a native capability.
-- A logical generation fence prevents stale business delivery, while this
-- registry retains the exact scheduler handle until native settlement.
local _prediction_deferred_generation = 0
local _prediction_deferred_handles = {}

-- The armed preview throttle timer and the newest render it will run. A
-- keystroke inside the window replaces the render and leaves the timer alone,
-- so a burst draws once, from the latest rows.
local _preview_throttle_handle = nil
local _preview_throttle_render = nil
-- When the preview last reached the screen, on preview_clock_ms; nil until it
-- has. Hiding it does not reset this, so a preview cannot flicker back.
local _preview_drawn_ms = nil

--- The clock of the draws: monotonic, and running while the Mac sleeps.
--- @return number milliseconds
local function preview_clock_ms()
	return TimerScheduler.hotstring_time() * MILLISECONDS_PER_SECOND
end

-- A finite-delay literal auto can outlive its nominal gate on screen if a native
-- tooltip timer fires late. While that exact committed row is still visible, the
-- eventtap honours the promise instead of falling through to a different action.
-- This is a UI lease, not registry ownership: key changes still use has_magic.
local _visible_magic_lease = nil

--- Invalidates any preview render still waiting on its deferral tick.
--- Called wherever the tooltip is hidden or the predictions reset, so a render
--- requested moments earlier cannot land afterwards.
local function invalidate_pending_preview(keep_visible_lease)
	_preview_render_generation = _preview_render_generation + 1
	if not keep_visible_lease then _visible_magic_lease = nil end
end


--- Retires one deferred prediction handle and its optional local latch.
--- @param handle table Scheduler handle.
local function retire_prediction_deferred_handle(handle)
	local entry = _prediction_deferred_handles[handle]
	if not entry then return end
	_prediction_deferred_handles[handle] = nil
	if type(entry.on_settled) == "function" then
		local ok, err = xpcall(entry.on_settled, debug.traceback)
		if not ok then
			Logger.error(LOG, "Deferred prediction settlement '%s' raised: %s",
				tostring(entry.label), tostring(err))
		end
	end
end


--- Retains a deferred prediction timer in the shared registry until it settles.
--- @param handle table Scheduler handle.
--- @param label string Diagnostic label.
--- @param on_settled function|nil Optional local-latch cleanup.
local function own_prediction_deferred(handle, label, on_settled)
	if type(handle) ~= "table" or handle.timer == nil then return end
	_prediction_deferred_handles[handle] = {
		label = label,
		on_settled = on_settled,
	}
	local observer_ok, observer_result = xpcall(function()
		return TimerScheduler.onSettled(handle, function()
			retire_prediction_deferred_handle(handle)
		end)
	end, debug.traceback)
	if not observer_ok or observer_result ~= true then
		Logger.error(LOG,
			"Deferred prediction settlement observer '%s' was not accepted: %s",
			tostring(label), tostring(observer_result))
	end
end


--- Schedules prediction work behind a shared lifecycle generation and retains
--- the exact native timer until settlement.
--- @param label string Diagnostic label.
--- @param callback function Deferred business callback.
--- @param on_settled function|nil Optional local-latch cleanup.
--- @return table handle Scheduler handle.
--- @return boolean committed True only when the timer committed.
local function schedule_prediction_deferred(label, callback, on_settled)
	local generation = _prediction_deferred_generation
	local handle, committed = TimerScheduler.after(0, function()
		if generation ~= _prediction_deferred_generation then return end
		callback()
	end)
	own_prediction_deferred(handle, label, on_settled)
	return handle, committed == true
end


--- The same ownership for work that waits a delay instead of one runloop turn.
--- @param delay_sec number Delay before the callback, in seconds.
--- @param label string Diagnostic label.
--- @param callback function Deferred business callback.
--- @param on_settled function|nil Optional local-latch cleanup.
--- @return table handle Scheduler handle.
--- @return boolean committed True only when the timer committed.
local function schedule_prediction_deferred_after(delay_sec, label, callback, on_settled)
	local generation = _prediction_deferred_generation
	local handle, committed = TimerScheduler.after(delay_sec, function()
		if generation ~= _prediction_deferred_generation then return end
		callback()
	end)
	own_prediction_deferred(handle, label, on_settled)
	return handle, committed == true
end


--- Queues a preview render for the next runloop tick, or for the end of the
--- window the last draw opened. A request while a render waits only replaces it.
--- Each request is noted, so the tooltip's keyDown dismissal leaves the pixels
--- to this render instead of hiding them first.
--- @param render function The render of the newest rows.
--- @return table handle Scheduler handle of the armed window.
--- @return boolean committed True when a render is owned by an armed timer.
local function schedule_preview_render(render)
	_preview_throttle_render = render
	PreviewRequests.note()
	if _preview_throttle_handle ~= nil then return _preview_throttle_handle, true end
	-- Forward-declared: both closures compare against the handle being created.
	local handle, committed
	local wait_ms = DrawThrottle.wait_ms(preview_clock_ms(), _preview_drawn_ms, PREVIEW_DRAW_WINDOW_MS)
	handle, committed = schedule_prediction_deferred_after(wait_ms / MILLISECONDS_PER_SECOND,
		"hotstring preview render", function()
			local latest = _preview_throttle_render
			_preview_throttle_render = nil
			if _preview_throttle_handle == handle then _preview_throttle_handle = nil end
			if latest then latest() end
		end, function()
			-- Settlement precedes the callback of a timer that fires, so only the
			-- handle is released here; the render stays for that callback to run.
			if _preview_throttle_handle == handle then _preview_throttle_handle = nil end
		end)
	if committed == true then
		_preview_throttle_handle = handle
	else
		_preview_throttle_render = nil
	end
	return handle, committed
end


--- Fences and settles every bridge-owned deferred prediction capability.
--- No callback is replayed after RESUME; all work in this registry is one-way.
--- @return boolean settled True only when every exact timer settled.
local function settle_prediction_deferred_handles()
	_prediction_deferred_generation = _prediction_deferred_generation + 1
	local snapshot = {}
	for handle in pairs(_prediction_deferred_handles) do
		snapshot[#snapshot + 1] = handle
	end
	local all_settled = true
	for _, handle in ipairs(snapshot) do
		local ok, result = xpcall(function()
			return TimerScheduler.cancel(handle)
		end, debug.traceback)
		if ok and result == true then
			retire_prediction_deferred_handle(handle)
		else
			all_settled = false
			local entry = _prediction_deferred_handles[handle]
			Logger.error(LOG, "Deferred prediction timer '%s' remains owned: %s",
				tostring(entry and entry.label or "unknown"), tostring(result))
		end
	end
	return all_settled
end


--- Invalidates cursor-relative hotstring eligibility and returns the exact state
--- needed to compensate a refusal at the eventtap deferral boundary.
--- @param clear_llm boolean|nil Whether the independent LLM context is revoked too.
--- @return table snapshot
local function invalidate_cursor_context(clear_llm)
	local snapshot = {
		buffer = _state.buffer,
		llm_buffer = _state.llm_buffer,
		llm_context_text = _state.llm_context_text,
		llm_context_mark = _state.llm_context_mark,
		start_is_word_boundary = _state.start_is_word_boundary,
	}
	_state.buffer = ""
	if clear_llm == true then
		LlmContext.reset(_state)
	end
	_state.start_is_word_boundary = false
	return snapshot
end


--- Restores a cursor-context snapshot after ownership was not transferred.
--- @param snapshot table
local function restore_cursor_context(snapshot)
	_state.buffer = snapshot.buffer
	_state.llm_buffer = snapshot.llm_buffer
	_state.llm_context_text = snapshot.llm_context_text
	_state.llm_context_mark = snapshot.llm_context_mark
	_state.llm_context_generation = (_state.llm_context_generation or 0) + 1
	_state.start_is_word_boundary = snapshot.start_is_word_boundary
end


--- Transfers Escape dismissal to the retained post-eventtap scheduler. Cursor
--- eligibility is invalidated before publication, but is restored exactly when
--- scheduling throws or refuses so a physical Escape that passes through cannot
--- silently destroy an otherwise fireable buffer.
--- @param label string
--- @param callback function
--- @param clear_llm boolean|nil
--- @return boolean committed
local function defer_escape_dismissal(label, callback, clear_llm)
	local snapshot = invalidate_cursor_context(clear_llm)
	local schedule_ok, scheduled_or_err = xpcall(function()
		return SyntheticInput.defer_after_callback(label, callback)
	end, debug.traceback)
	if not schedule_ok or scheduled_or_err ~= true then
		restore_cursor_context(snapshot)
		Logger.error(LOG, "%s could not be deferred; Escape passed through and cursor context was restored: %s",
			label, tostring(scheduled_or_err))
		return false
	end
	return true
end

--- Returns whether a visibly committed row leases this exact magic action.
--- O(1) and safe on the eventtap path; TooltipHotstring.is_visible is local state.
--- @param action_token any Exact mapping/provider action identity.
--- @param buffer string Buffer before the magic key.
--- @return boolean
function M.owns_visible_magic_action(action_token, buffer)
	local lease = _visible_magic_lease
	if not lease or lease.action_token ~= action_token or lease.buffer ~= buffer then return false end
	if type(tooltip.has_visible_hotstring_lease) ~= "function" then return false end
	local ok, visible = pcall(tooltip.has_visible_hotstring_lease, action_token)
	return ok and visible == true
end


--- Enables/disables the explicit fail-closed runtime interaction latch.
--- This function is intentionally O(1) and performs no timer, canvas, logger or
--- engine calls; it is safe to call from an eventtap callback.
--- @param value boolean True to quarantine runtime LLM interactions.
function M.set_runtime_quarantined(value)
	local quarantined = value == true
	if quarantined == _runtime_quarantined then return end
	_runtime_quarantined = quarantined
	if quarantined then invalidate_pending_preview() end
end


--- Cancels every pending prediction because the user did something: moved or
--- clicked the pointer, scrolled, made a gesture, switched application or
--- window, or pressed a key the shown tooltip does not own. Predictions run only
--- while the user does nothing (maintainer decision 2026-11-06).
---
--- Safe inside an eventtap: when nothing is pending this is one flag read; the
--- revocation itself is O(1) and the native cleanup (curl, timers, canvas)
--- runs once the callback has returned.
--- @param reason string Diagnostic label of the activity.
--- @return boolean cancelled True when pending prediction work was revoked.
function M.note_user_activity(reason)
	if not engine.has_pending_work() then return false end
	local token = engine.revoke_for_activity()
	if token == nil then return false end
	local scheduled = SyntheticInput.defer_after_callback("prediction activity cancel",
		function()
			Logger.debug(LOG, "User activity (%s) — pending prediction cancelled.", tostring(reason))
			local ok, result = xpcall(engine.settle_activity_cancel, debug.traceback, token)
			if not ok or result ~= true then
				Logger.error(LOG, "Activity cancellation did not commit (result: %s).", tostring(result))
			end
		end)
	if not scheduled then
		-- The revocation already discards every late answer; the next activity
		-- or reset retries the native cleanup.
		Logger.error(LOG, "Activity cancellation cleanup could not be scheduled (%s).", tostring(reason))
	end
	return true
end


--- Whether a hotstring preview is on screen: the dictionary correction never
--- fires under one. O(1), eventtap-safe.
--- @return boolean
function M.is_hotstring_preview_visible()
	return type(tooltip.is_hotstring_visible) == "function" and tooltip.is_hotstring_visible() == true
end


--- Reports whether user activity would cancel prediction work. O(1).
--- @return boolean pending True while a prediction is pending or shown.
function M.has_pending_prediction() return engine.has_pending_work() end


-- Internal sentinels the keymap tap sees as keys though no user pressed them
-- as such: Karabiner's remap carriers, the layer signals and the chain edge.
local ACTIVITY_NEUTRAL_KEYCODES = {}
for _, name in ipairs({ "F13_KARABINER_RETURN", "F14_KARABINER_BACKSPACE",
	"F15_KARABINER_ESCAPE", "F18_KARABINER_DELETE", "F16_LLM_CHAIN_SIGNAL",
	"F17_CYCLE_WINDOWS", "F20_LAYER_NAV_ENTERED", "F19_LAYER_NAV_EXITED",
	"LAYER_SYN_1", "LAYER_SYN_2", "LAYER_SYN_3", "CONTEXT_MENU_TAP_HOLD_MODIFIER" }) do
	local code = Keycodes[name]
	if code ~= nil then ACTIVITY_NEUTRAL_KEYCODES[code] = true end
end

--- Cancels a pending prediction for a physical key the tooltip did not own.
--- Modifier presses arrive as flagsChanged and never reach this function, so
--- the validation and navigation chords stay usable.
--- @param keyCode number The macOS key code.
--- @return boolean cancelled True when pending prediction work was revoked.
function M.note_key_activity(keyCode)
	if not engine.has_pending_work() or ACTIVITY_NEUTRAL_KEYCODES[keyCode] then return false end
	return M.note_user_activity("keystroke")
end


--- Reports whether prediction/preview interactions are currently safe.
--- @return boolean True when runtime calls may reach the prediction engine.
function M.is_runtime_available()
	return not _runtime_quarantined
		and _safe_action_epoch == SyntheticInput.current_action_epoch()
end


--- Observes a new action epoch without doing any external work.
--- The live-token comparison in is_runtime_available already closes the gate
--- before this callback runs; the explicit latch also invalidates a pending
--- hotstring render in constant time.
--- @param epoch table Opaque SyntheticInput action token.
--- @return boolean current True when epoch is still the current token.
function M.observe_action_epoch(epoch)
	if epoch ~= SyntheticInput.current_action_epoch() then return false end
	if epoch ~= _safe_action_epoch then M.set_runtime_quarantined(true) end
	return true
end

-- ── Preview visibility toggles ────────────────────────────────────────────────
-- Initial values are set in M.init() from the keymap defaults passed by keymap/init.lua.
-- The menu overrides them at startup via set_preview_*_enabled().

local is_star_preview_enabled        = nil  -- Set in M.init()
local is_autocorrect_preview_enabled = nil  -- Set in M.init()

-- ── Behavioral flags ──────────────────────────────────────────────────────────
-- Sourced from LLM_DEFAULTS so both this module and menu_llm share the same value.

-- Chain LLM immediately after a hotstring tooltip closes.
-- Guard against nil LLM_DEFAULTS so modules.llm stub omitting DEFAULT_STATE
-- does not crash the load-time expression (adapters-input-2 pattern).
local fire_llm_after_hotstring   = LLM_DEFAULTS and LLM_DEFAULTS.llm_after_hotstring
-- Clear the buffer when the user presses an arrow key or Escape outside prediction mode.
local reset_buffer_on_navigation = LLM_DEFAULTS and LLM_DEFAULTS.llm_reset_on_nav

-- Memoization of plain-text projections for strings returned by preview
-- providers. Each keystroke used to call tokens_from_repl() + plain_text()
-- on the provider result, both of which scan the whole string; now we pay
-- that cost exactly once per distinct raw value. See PROVIDER_CACHE_MAX
-- for the overflow policy.
local _provider_plain_cache      = {}
local _provider_plain_cache_size = 0
-- Weak identities avoid retaining a provider after its registry releases it
local _provider_error_reported = setmetatable({}, { __mode = "k" })

--- Returns the plain-text projection of a raw provider replacement, using a
--- module-local memoization table so the per-keystroke preview path does no
--- tokenization work for previously-seen strings.
--- @param raw string Raw replacement returned by a provider callback.
--- @return string Plain text with tokens resolved.
local function provider_plain(raw)
	-- Defensive: providers are external callbacks, so nothing guarantees they
	-- return a string. A non-string key in the cache would crash downstream
	-- concatenation in plain_text; bail out early and return empty.
	if type(raw) ~= "string" then return "" end
	local cached = _provider_plain_cache[raw]
	if cached ~= nil then return cached end
	if _provider_plain_cache_size >= PROVIDER_CACHE_MAX then
		_provider_plain_cache      = {}
		_provider_plain_cache_size = 0
	end
	local plain = km_utils.plain_text(km_utils.tokens_from_repl(raw))
	_provider_plain_cache[raw] = plain
	_provider_plain_cache_size = _provider_plain_cache_size + 1
	return plain
end

--- Reports one provider failure outside the latency-critical eventtap callback.
--- @param provider function Provider identity used by the one-shot latch.
--- @param provider_index number Stable index for diagnosis.
local function report_preview_provider_failure(provider, provider_index)
	if _provider_error_reported[provider] then return end
	if HidDiagnosticMailbox.report_preview_provider_failure(provider_index) == true then
		_provider_error_reported[provider] = true
	end
end


--- Guard: verifies that M.init() was called before any public function that
--- depends on _state. Logs an error and returns false on failure.
--- @param func_name string Name of the calling function.
--- @return boolean
local function require_state(func_name)
	return InitGuard.ready(Logger, LOG, _state, func_name, "M.init()", "shared state not initialized")
end

--- Returns true when buf ends with the trigger (with optional word-boundary check).
--- Defined at module level so it is not re-allocated as a closure on every keystroke.
--- @param buffer string The current typed buffer.
--- @param trigger string The hotstring trigger to match.
--- @param is_word boolean When true, rejects matches preceded by a letter or "@".
--- @return boolean
-- The preview's own copy of the word-boundary rule used to live here. It has been
-- deleted rather than kept as a helper: it disagreed with the engine's
-- word_boundary_blocks at the buffer start (this version allowed any match when
-- nothing preceded the trigger; the engine consults start_is_word_boundary and
-- refuses), and for separator-prefixed triggers. Both sides now call
-- expander.resolve_magic_action, so there is one arbitration result and nothing
-- left to keep in sync.

--- Whether the AI typing context ends at a word boundary: the shared rule of
--- every driver (_shared/ai/engine/request_plan/debounce.lua), so an automatic
--- prediction never fires inside a word.
--- @param text string|nil The AI typing context (_state.llm_buffer).
--- @return boolean
local function ends_word(text)
	return type(text) == "string" and DebouncePlan.ends_at_word_boundary(text)
end




-- ==========================================
-- ==========================================
-- ======= 3/ Configuration Setters =========
-- ==========================================
-- ==========================================



-- ================================
-- ===== 3.1) Preview Toggles =====
-- ================================

--- Enables or disables the ★ hotstring preview tooltip.
--- @param v boolean
function M.set_preview_star_enabled(v)
	local enabled = v == true
	if not enabled and M.invalidate_hotstring_preview() ~= true then
		Logger.error(LOG, "Star-preview disable refused because its visible promise could not be revoked.")
		return false
	end
	is_star_preview_enabled = enabled
	Logger.debug(LOG, "Star preview: %s.", enabled and "on" or "off")
	return true
end

--- Enables or disables the autocorrect hotstring preview tooltip.
--- @param v boolean
function M.set_preview_autocorrect_enabled(v)
	local enabled = v == true
	if not enabled and M.invalidate_hotstring_preview() ~= true then
		Logger.error(LOG, "Autocorrect-preview disable refused because its visible promise could not be revoked.")
		return false
	end
	is_autocorrect_preview_enabled = enabled
	Logger.debug(LOG, "Autocorrect preview: %s.", enabled and "on" or "off")
	return true
end

--- Enables or disables the AI prediction tooltip.
--- Delegates to the prediction engine which owns this flag.
--- @param v boolean
function M.set_preview_ai_enabled(v)
	return engine.set_preview_ai_enabled(v)
end

--- Enables or disables all non-LLM preview tooltips simultaneously.
--- @param enabled boolean
function M.set_preview_enabled(enabled)
	local next_enabled = enabled == true
	if not next_enabled and M.invalidate_hotstring_preview() ~= true then
		Logger.error(LOG, "Hotstring-preview disable refused because its visible promise could not be revoked.")
		return false
	end
	is_star_preview_enabled        = next_enabled
	is_autocorrect_preview_enabled = next_enabled
	Logger.debug(LOG, "All hotstring tooltips: %s.", next_enabled and "on" or "off")
	return true
end

--- Enables or disables background tinting for all tooltip types.
--- Delegates to the tooltip module, which is the single owner of colorization state.
--- @param v boolean
function M.set_preview_colored_tooltips(v)
	if M.invalidate_hotstring_preview() ~= true then
		Logger.error(LOG, "Tooltip colorization change refused because the active preview could not be revoked.")
		return false
	end
	tooltip.set_colorization_enabled(v == true)
	Logger.debug(LOG, "Colored tooltips: %s.", v and "on" or "off")
	return true
end

--- Lets or stops VoiceOver being told the previews and finished predictions
--- (hotstrings.preview_announcements). Nothing drawn changes, so the visible
--- preview stays.
--- @param v boolean
--- @return boolean applied
function M.set_preview_announcements(v)
	tooltip.set_announcements_enabled(v == true)
	Logger.debug(LOG, "Preview announcements: %s.", v and "on" or "off")
	return true
end

--- Shows or hides the category glyph beside each preview row's trigger label.
--- Delegates to the tooltip module, which owns the flag, after revoking the
--- visible preview so no bubble keeps the old look.
--- @param v boolean
function M.set_preview_category_glyphs(v)
	if M.invalidate_hotstring_preview() ~= true then
		Logger.error(LOG, "Category glyph change refused because the active preview could not be revoked.")
		return false
	end
	tooltip.set_category_glyphs_enabled(v == true)
	Logger.debug(LOG, "Category glyphs: %s.", v and "on" or "off")
	return true
end

--- Overrides the accent tint for ★ hotstring tooltips.
--- @param color table|nil RGBA table, or nil to restore the default.
function M.set_preview_star_color(color)
	tooltip.set_accent_color("hotstring_star", color)
end

--- Overrides the accent tint for autocorrect hotstring tooltips.
--- @param color table|nil RGBA table, or nil to restore the default.
function M.set_preview_autocorrect_color(color)
	tooltip.set_accent_color("hotstring_autocorrect", color)
end

--- Overrides the accent tint for AI prediction tooltips.
--- @param color table|nil RGBA table, or nil to restore the default.
function M.set_preview_ai_color(color)
	return engine.set_preview_ai_color(color)
end


-- =============================================
-- ===== 3.2) LLM Settings Forwarding ==========
-- =============================================
-- All LLM configuration is owned by the prediction engine; the bridge
-- forwards these calls so the menu's public API surface does not change.

function M.set_llm_enabled(v)               return engine.set_llm_enabled(v)               end
function M.get_llm_enabled()                return engine.get_llm_enabled()          end
function M.set_llm_configuration_model(name) return engine.set_llm_configuration_model(name) end
function M.set_llm_model(name)              return engine.set_llm_model(name)              end
function M.set_llm_display_model_name(name) return engine.set_llm_display_model_name(name) end
function M.set_llm_backend_name(label)      return engine.set_llm_backend_name(label)      end
function M.set_llm_context_length(l)
	local result = engine.set_llm_context_length(l)
	if result ~= false and _state then LlmContext.configure(_state, l) end
	return result
end
function M.set_llm_temperature(t)           return engine.set_llm_temperature(t)           end
function M.set_llm_num_predictions(n)       return engine.set_llm_num_predictions(n)       end
function M.set_llm_pred_indent(v)           return engine.set_llm_pred_indent(v)           end
function M.set_llm_show_info_bar(v)         return engine.set_llm_show_info_bar(v)         end
function M.set_llm_sequential_mode(v)       return engine.set_llm_sequential_mode(v)       end
function M.set_llm_auto_raise_temp(v)       return engine.set_llm_auto_raise_temp(v)       end
function M.set_llm_disabled_apps(apps)           return engine.set_llm_disabled_apps(apps)           end
function M.set_llm_app_profile_overrides(text)   return engine.set_llm_app_profile_overrides(text)   end
function M.set_llm_url_bar_filter_enabled(v)      return engine.set_llm_url_bar_filter_enabled(v)      end
function M.set_llm_secure_field_filter_enabled(v) return engine.set_llm_secure_field_filter_enabled(v) end
function M.set_llm_instant_on_word_end(v)         return engine.set_llm_instant_on_word_end(v)         end
function M.set_llm_inline_autotype(v)             return engine.set_llm_inline_autotype(v)             end
function M.set_llm_while_hotstring_tooltip(v)     return engine.set_llm_while_hotstring_tooltip(v)     end
function M.set_llm_val_modifiers(mods)      return engine.set_llm_val_modifiers(mods)      end
function M.set_llm_nav_modifiers(mods)      return engine.set_llm_nav_modifiers(mods)      end
function M.set_llm_min_words(w)             return engine.set_llm_min_words(w)             end
function M.set_llm_max_words(w)             return engine.set_llm_max_words(w)             end
function M.set_llm_debounce(seconds)        return engine.set_llm_debounce(seconds)        end
function M.set_llm_min_request_interval(seconds) return engine.set_llm_min_request_interval(seconds) end
function M.set_llm_streaming(v)             return engine.set_llm_streaming(v)             end
function M.set_llm_streaming_multi(v)       return engine.set_llm_streaming_multi(v)       end
function M.set_llm_agent_system1(v)         return AgentRunner.set_system1(v)              end
function M.set_llm_agent_system2(v)         return AgentRunner.set_system2(v)              end
function M.set_llm_agent_mode(v)            return AgentRunner.set_mode(v)                 end
function M.set_llm_agent_disabled_apps(apps) return AgentRunner.set_disabled_apps(apps)    end

--- Sets the "chain LLM after hotstring" flag, owned here because
--- update_preview() consumes it directly.
--- @param v boolean
function M.set_llm_after_hotstring(v)
	fire_llm_after_hotstring = (v == true)
	Logger.debug(LOG, "LLM chain after hotstring: %s.", fire_llm_after_hotstring and "on" or "off")
end

--- Sets the "reset LLM context on navigation" flag, owned here because
--- check_escape_reset() and check_nav_reset() consume it directly.
--- @param v boolean
function M.set_llm_reset_on_nav(v)
	reset_buffer_on_navigation = (v == true)
	Logger.debug(LOG, "LLM context reset on nav: %s.", reset_buffer_on_navigation and "yes" or "no")
end

--- Reads the actual bridge/engine runtime value for a transactional menu key.
--- @param key string Canonical preference key.
--- @return boolean found True when the runtime owner recognizes the key.
--- @return any value Current runtime value.
function M.get_llm_runtime_setting(key)
	if key == ConfigKeys.COMMAND.LLM_AFTER_HOTSTRING then return true, fire_llm_after_hotstring end
	if key == ConfigKeys.COMMAND.LLM_RESET_ON_NAV then return true, reset_buffer_on_navigation end
	local found, value = engine.get_llm_runtime_setting(key)
	if found then return found, value end
	return AgentRunner.get_runtime_setting(key)
end





-- ====================================
-- ====================================
-- ======= 4/ Hotstring Preview =======
-- ====================================
-- ====================================

--- What a preview ROW may show for a match's replacement.
---
--- Only values built from personal_info.toml carry a `field`, and only those are
--- ever masked: an ordinary hotstring has no field, is not in the declaration,
--- and passes through untouched. Note that this candidate-level gate is the
--- OPPOSITE default from the shared masker, which masks a nil field — deliberately
--- so, because there "no field" means provenance was lost on the way to the
--- bubble, while here it means the row was never personal-info to begin with.
---
--- DISPLAY ONLY. `m.repl` and `m.plain_repl` stay in clear and the expander reads
--- the registry entry through an entirely different call, so a masked row cannot
--- change what gets typed — which is the failure that matters most, because
--- typing a row of bullets into a bank form is silent, corrupts real data, and
--- looks exactly like the feature working.
--- @param m table A preview match record.
--- @return string What the row may render.
local function masked_for_preview(m)
	local value = m.plain_repl
	if type(value) ~= "string" or m.field == nil then return value end

	local ok, Fields = pcall(require, "hotstrings.engine.catalogue.personal_info_fields")
	if not ok or type(Fields) ~= "table" or type(Fields.for_preview) ~= "function" then
		-- Fail closed. A match that declared itself a personal-info value and a
		-- classifier that cannot be reached is the one combination where showing
		-- the value is the wrong guess.
		Logger.error(LOG, "Field classification unavailable — withholding a personal-info preview.")
		return ("•"):rep(UNCLASSIFIED_PREVIEW_BULLETS)
	end
	return Fields.for_preview(value, m.field)
end


--- Arms one prediction-engine timer through its strict native ownership contract.
--- @param label string Diagnostic label.
--- @param fn function Engine timer method.
--- @param delay number|nil Optional delay override.
--- @return boolean committed True only when the delayed timer is running.
local function arm_llm_timer(label, fn, delay)
	local ok, result = xpcall(function()
		if delay ~= nil then return fn(delay) end
		return fn()
	end, debug.traceback)
	if not ok or result ~= true then
		Logger.error(LOG, "%s did not commit (result: %s).", tostring(label), tostring(result))
		return false
	end
	return true
end

--- Declares that a private expansion just landed: the AI forgets the buffer.
---
--- Called by the expander once the replacement is committed, with the buffer
--- the engine now holds, so the secret (and the trigger, a fragment of it)
--- stays out of every later prompt.
--- @param buffer string The hotstring buffer after the private replacement.
function M.mark_private_context(buffer)
	if not require_state("mark_private_context") then error("keymap LLM bridge is not initialised", 2) end
	if type(buffer) ~= "string" then error("private context buffer must be a string", 2) end
	_state.llm_private_mark = buffer
	LlmContext.mark_private(_state)
	Logger.debug(LOG, "Private expansion — AI typing context forgotten.")
end

--- Refreshes the preview tooltip from the current buffer content.
---
--- Decision tree:
---   1. Custom preview providers take precedence (registered externally).
---   2. Walk the static mappings looking for a trigger or star-trigger match.
---   3. If a match is found → show the hotstring tooltip (and optionally chain LLM).
---   4. Otherwise → reset predictions and arm the inactivity timer.
---
--- @param buf string The current typed buffer.
--- Offers the dictionary completion of the word being typed
--- (dictionary/engine/dictionary_layer.lua) in the prediction tooltip, as a
--- local suggestion Tab accepts. Called where the preview found no hotstring
--- for the keystroke; the work runs once the eventtap callback has returned,
--- behind the dismissals that keystroke queued, and is dropped when a newer
--- preview or reset came first or something already shows (a hotstring
--- preview, an AI prediction or its loading row win).
--- @param buf string The buffer the preview ran for.
local function offer_dictionary_completion(buf)
	if not DictionaryLayer.completion_wanted() then return end
	local generation = _preview_render_generation
	local state = _state
	local scheduled_ok, scheduled = xpcall(function()
		return SyntheticInput.defer_after_callback("dictionary completion", function()
			if generation ~= _preview_render_generation or _state ~= state or state.buffer ~= buf then return end
			if not M.is_runtime_available() or tooltip.is_visible() then return end
			local suggestion = DictionaryLayer.completion_for(buf, state.start_is_word_boundary)
			if suggestion == nil then return end
			local shown = engine.show_local_suggestion(suggestion.output, function()
				return expander.apply_dictionary_completion(suggestion, buf)
			end)
			if shown ~= true then Logger.warn(LOG, "Dictionary completion was not shown.") end
		end)
	end, debug.traceback)
	if not scheduled_ok or scheduled ~= true then
		Logger.error(LOG, "Dictionary completion could not be scheduled: %s.", tostring(scheduled))
	end
end

local function update_preview_body(buf)
	if not require_state("update_preview") then return end
	local context_generation = _state.llm_context_generation
	-- The keymap applies physical edits to the independent AI context before
	-- this preview. Hotstring matching continues to use its shorter buffer.
	local ai_context = _state.llm_buffer
	-- The agent's automatic mode waits for a pause in the typing: every
	-- keystroke drops what it had in flight and re-arms its own timer
	local agent_ok, agent_error = xpcall(AgentRunner.observe_typing, debug.traceback, ai_context)
	if not agent_ok then Logger.error(LOG, "Agent typing observer raised: %s.", tostring(agent_error)) end

	-- Skip timer ops entirely when LLM is off: stop_timer()/start_timer() involve
	-- ObjC dispatch calls that add up on every keystroke even when the engine is idle
	local llm_on = M.is_runtime_available() and engine.get_llm_enabled()
	if llm_on then
		local stop_ok, stop_result = xpcall(engine.stop_timer, debug.traceback)
		if not stop_ok or stop_result ~= true then
			Logger.error(LOG, "LLM timer/stream cancellation did not commit (result: %s).", tostring(stop_result))
			-- Keep hotstring previews available, but never queue new LLM work behind a
			-- stream whose native capability could not be terminated. The next physical
			-- key retries this exact cancellation path.
			llm_on = false
		end
	end

	if not buf then
		Logger.debug(LOG, "Empty buffer — predictions cleared.")
		M.reset_predictions()
		return
	end
	local empty_buffer = #buf == 0

	-- When LLM is off and both preview toggles are off, no tooltip can ever be
	-- shown and no inactivity timer needs arming. The remaining work -- provider
	-- iteration, star/tail bucket scans, row building -- is pure per-keystroke
	-- waste on the latency-critical keymap tap. Providers are themselves gated
	-- by is_autocorrect_preview_enabled, so they can't surface a tooltip either.
	-- Reset predictions (clean up stale state) and return immediately.
	if not llm_on and not is_star_preview_enabled and not is_autocorrect_preview_enabled then
		if M.reset_predictions() == true and not empty_buffer then offer_dictionary_completion(buf) end
		return
	end

	-- Empty and whitespace-ended buffers are both real prospective states: a bare
	-- magic mapping or a custom `" ★"` mapping can fire now. Do not run the LLM
	-- word-end branch until providers and the shared resolver have declined the
	-- buffer; returning here made the engine fire whitespace-base mappings that the
	-- tooltip could never advertise.
	local last_word = empty_buffer and "" or buf:match("([^%s]+)$")

	-- The expansion engine is hard-blocked during the rescan-suppression window
	-- that follows an expansion, so any hotstring row offered now names a trigger
	-- that CANNOT fire. The user pressed the validation key, nothing happened,
	-- and the window then wiped the buffer — the trigger was lost with no way to
	-- retry it except retyping the whole word. Read from the same CoreState field
	-- the tap tests, so the preview and the engine cannot disagree about whether
	-- a trigger is live. Custom providers above are unaffected: they do not go
	-- through the trigger engine.
	local deadline_now = TimerScheduler.hotstring_time
	local preview_now = deadline_now()
	local engine_blocked = preview_now < (_state.no_rescan_until or 0)
	if engine_blocked then
		Logger.debug(LOG, "Preview: static mappings skipped — engine suppressed for %.3fs more.",
			(_state.no_rescan_until or 0) - deadline_now())
	end

	-- Interceptor-backed providers run before the static engine on the real
	-- eventtap, so ask them first here too. Each provider owns the same prospective
	-- gate as its interceptor (including static-claim checks where applicable).
	-- When none claims the key, the static engine owns selection and the bridge
	-- consumes its records without scanning registry buckets or re-arbitrating.
	local matches = {}
	local winner_match = nil
	local providers_started = PhaseStats.now()
	for provider_index, provider in ipairs(_state.preview_providers) do
		-- The optional second result is an opaque action identity. It lets a
		-- side-effectful provider bind the successfully rendered row to the exact
		-- result its interceptor must later consume without changing the long-lived
		-- provider API's first (string) return value.
		local ok, res, provider_action_token = pcall(provider, buf, _state.start_is_word_boundary)
		if not ok then
			report_preview_provider_failure(provider, provider_index)
			goto continue_provider
		end
		if res then
			local provider_text = type(res) == "table" and res.text or res
			local action_token = provider_action_token
				or (type(res) == "table" and res.action_token or nil)
			if type(provider_text) ~= "string" or provider_text == "" then
				Logger.error(LOG, "Preview provider returned an invalid payload (%s).", type(provider_text))
				goto continue_provider
			end
			winner_match = {
				repl       = provider_text,
				-- A literal result (programmable preview metadata) is shown
				-- byte for byte; other providers speak the TOML token grammar.
				plain_repl = (type(res) == "table" and res.literal == true)
					and provider_text or provider_plain(provider_text),
				input      = nil,
				type       = "provider",
				group      = nil,
				-- Provider output is treated as private unconditionally. Both
				-- shipped providers resolve personal_info.toml content.
				is_private = true,
				is_winner  = true,
				validation_key = "magic",
				action_token = action_token,
			}
			matches[#matches + 1] = winner_match
			break
		end
		::continue_provider::
	end

	-- Literal autos created by a magic-key collision keep the ordinary timing
	-- gate. Resolve their remaining lifetime from the same CoreState function as
	-- the eventtap, and carry an absolute deadline through the deferred renderer
	-- so a 10 ms mapping cannot be advertised for the 50 ms UI minimum.
	local function literal_preview_allowed(mapping)
		if type(_state.mapping_delay_remaining) ~= "function" then return true, nil end
		local elapsed = math.max(0, preview_now - (_state.last_key_time or preview_now))
		-- The next magic-key event can itself be Shift/Alt-complex. Use the
		-- eventtap's maximum accepted window here; while the row is visibly
		-- committed its exact lease is the action-path authority. Without this,
		-- Shift+magic could still expand after the row had disappeared.
		local allowed, remaining = _state.mapping_delay_remaining(
			mapping, elapsed, tonumber(_state.COMPLEX_DELAY_MULT) or 1)
		-- The exact deadline instant still fires, but a row with no time left is
		-- never advertised (Windows refuses RemainingMs == 0 the same way).
		if allowed and remaining == 0 then return false, 0 end
		return allowed, remaining
	end
	PhaseStats.stop("preview.providers", providers_started)
	local resolve_started = PhaseStats.now()
	local resolution = #matches == 0 and not engine_blocked
		and expander.resolve_magic_action(buf, literal_preview_allowed) or nil
	PhaseStats.stop("preview.resolve", resolve_started)
	if resolution and resolution.winner then
		for _, action in ipairs(resolution.candidates) do
			local mapping = action.mapping
			local match = {
				repl       = action.eff_repl,
				plain_repl = action.eff_plain,
				input      = action.kind == "star" and mapping.star_base or action.typed,
				type       = action.kind,
				group      = mapping.group,
				section    = mapping.section,
				has_magic  = mapping.has_magic,
				is_private = mapping.is_private,
				field      = mapping.field,
				mapping    = mapping,
				is_winner  = action == resolution.winner,
				-- Every action in this ledger was resolved for the question "what
				-- happens if magic is pressed now?", including end-char mappings.
				validation_key = "magic",
				expires_at = action.remaining_delay and (preview_now + action.remaining_delay) or nil,
			}
			matches[#matches + 1] = match
			if match.is_winner then winner_match = match end
		end
	end

	if #matches > 0 then
		if M.reset_predictions(true) ~= true then llm_on = false end

		-- Build tooltip rows (one per match). Exactly one record carries
		-- `is_winner`: the prospective resolver's engine winner. Every alternative
		-- is dimmed regardless of kind, so cross-kind collisions cannot create two
		-- simultaneously active promises.
		-- The key the user actually has to press to validate a star row. Read from
		-- CoreState, which also owns the prospective resolver's input: a hard-coded
		-- ★ told anyone who customised the magic key to press a
		-- character their layout no longer produces. The literal remains only as
		-- the fallback for a state that has not resolved one yet.
		local magic_key = (_state and _state.magic_key ~= nil and _state.magic_key ~= "")
			and _state.magic_key or ManifestReader.default_for(ConfigKeys.KEY.HOTSTRINGS_TRIGGER_CHAR)
		-- « ★ (ù) »: the real marker and the key the user presses (2026-11-21).
		local magic_label = require("hotstrings.engine.magic_key_display").display(magic_key)
		local rows          = {}
		local any_enabled   = false
		local min_timeout   = nil
		local primary_match = winner_match or matches[1]
		local winner_expired_during_build = false
		-- Re-order matches so end-char (↵) rows come first, then star (★) rows,
		-- then providers. End-char triggers usually have a shorter delay (the
		-- user types space/tab quickly) so they need maximum visibility on top.
		-- Preserves intra-group order, which is priority order from the registry.
		local ordered = {}
		local function append_kind(kind)
			for _, m in ipairs(matches) do
				if m.type == kind then ordered[#ordered + 1] = m end
			end
		end
		append_kind("autocorrect")
		append_kind("literal_auto")
		append_kind("star")
		append_kind("provider")

		local enabled_cache = {}
		local function preview_enabled(m)
			if enabled_cache[m] ~= nil then return enabled_cache[m] end
			local is_star = (m.type == "star")
			local enabled = is_star and is_star_preview_enabled
				or (not is_star and is_autocorrect_preview_enabled)
			if enabled and m.group and type(hotstrings_config.resolve) == "function" then
				local ok_cfg, cfg = pcall(function()
					return hotstrings_config.resolve(m.group, m.section)
				end)
				if ok_cfg and cfg and cfg.show_tooltip == false then enabled = false end
			end
			enabled_cache[m] = enabled == true
			return enabled_cache[m]
		end

		-- If the real winner is hidden, every remaining row is an action the engine
		-- will not choose. In that state the truthful surface is no surface at all.
		local winner_enabled = preview_enabled(primary_match)

		for _, m in ipairs(ordered) do
			local is_star = (m.type == "star")
			local validates_magic = m.validation_key == "magic"

			local tint_key
			if m.group == "personal" or m.group == "custom" or m.type == "provider" then
				tint_key = "hotstring_personal"
			elseif is_star then
				tint_key = "hotstring_star"
			else
				tint_key = "hotstring_autocorrect"
			end

			local enabled = winner_enabled and preview_enabled(m)

			-- Sized by the SAME precedence chain the engine uses to decide
			-- whether the trigger may still fire. The old three-way key
			-- (STAR_TRIGGER / autocorrection / dynamichotstrings) ignored
			-- per-section overrides and user-overridden group delays entirely, so
			-- the row could vanish while its trigger was still live — or linger
			-- after it had expired, offering an expansion the engine would refuse.
			-- Providers do not go through that chain and keep the group default.
			-- Resolver-owned star/end/provider actions are explicit magic-key
			-- actions: the engine does not expire them while the buffer is intact,
			-- so their truthful UI lifetime is infinite too. Only an ordinary
			-- literal auto that collides with a custom magic key retains a finite
			-- typing-speed deadline. A nil literal deadline means configured delay
			-- 0 (always active), not "already expired".
			local row_timeout = 0
			if m.type == "literal_auto" and m.expires_at then
				row_timeout = math.max(0, m.expires_at - deadline_now())
				if row_timeout <= 0 then
					enabled = false
					if m.is_winner then winner_expired_during_build = true end
				end
			end

			if enabled then
				any_enabled = true
				if not min_timeout or row_timeout < min_timeout then
					min_timeout = row_timeout
				end
				-- The category glyph rides beside the trigger label, from the same
				-- category as the tint, so a reader who cannot tell the tints apart
				-- still tells the categories apart; nil when its switch is off.
				local glyph, glyph_name_key = tooltip.glyph(tint_key)
				rows[#rows + 1] = {
					-- Masked when the value is a declared secret, in full otherwise.
					-- Which fields are secrets, and how much of one stays visible, is
					-- _shared/hotstrings/data/personal_info/fields.toml — read at runtime, so
					-- this driver holds no opinion of its own about it.
					text          = masked_for_preview(m),
					personal_source_id = m.mapping and m.mapping.personal_source and m.mapping.personal_source.id or nil,
					tint          = tooltip.tint(tint_key),
					-- This candidate came from resolve_magic_action (or a provider
					-- interceptor that runs on the same key). An autocorrection may also
					-- accept Enter, but advertising Enter is false whenever that
					-- terminator is disabled; magic is the action actually resolved.
					trigger_label = validates_magic and magic_label or "↵",
					glyph         = glyph,
					glyph_name_key = glyph_name_key,
					dimmed        = not m.is_winner,
					duration      = row_timeout,
					expires_at    = m.expires_at,
					-- TooltipHotstring's canonical dequeue field is singular. Keep the
					-- bridge-local plural deadline above for pre-render validation, and
					-- hand the same absolute timestamp to the real dequeue so it neither
					-- applies the 50 ms floor nor treats a single row as non-dequeue.
					expire_at     = m.expires_at,
					lease_token   = m.is_winner and (m.action_token
						or (m.type == "literal_auto" and m.mapping)) or nil,
					on_expire     = m.type == "literal_auto" and m.is_winner and m.expires_at
						and function()
							_visible_magic_lease = nil
							if _state.buffer == buf and _state.llm_context_generation == context_generation then
								M.update_preview(buf)
							else
								M.reset_predictions(false)
							end
						end or nil,
				}
			end

			-- Same privacy contract as the expander's two expansion sinks: a private
			-- mapping's replacement AND its trigger are both secrets, and DEBUG is
			-- the driver's default level, so this line would otherwise write
			-- personal_info.toml content (phone, IBAN, SSN, card) into the 14-day log
			-- on every preview keystroke.
			--
			-- This used to add that the TOOLTIP still renders the value in full,
			-- because the user is looking at their own screen. That stopped being
			-- true on 2026-08-05: shoulder-surfing and screen sharing mean the screen
			-- is not only theirs, and the bubble's job — confirming WHICH value is
			-- about to be typed — needs the last four characters, not all of them. So
			-- the row above is masked for a declared secret. The two decisions are
			-- separate and both stand: the LOG withholds the row whole (trigger
			-- included, since a private trigger is a fragment of the secret), while
			-- the SCREEN shows a partial reveal. What is TYPED is unaffected by
			-- either.
			if m.is_private then
				Logger.debug(LOG, "Hotstring preview: private mapping matched (content withheld) [%s].", m.type)
			else
				Logger.debug(LOG, "Hotstring '%s' → '%s' [%s].",
					tostring(m.input), m.plain_repl, m.type)
			end
		end

		if winner_expired_during_build then
			-- Resolution and row construction straddle a clock boundary. No row
			-- derived from the old winner may paint, because its dimmed fallback is
			-- now the action the engine would actually execute
			invalidate_pending_preview()
			local refresh_generation = _preview_render_generation
			local schedule_ok, handle_or_err, refresh_committed = xpcall(function()
				return schedule_prediction_deferred("winner-expiry refresh", function()
					local callback_ok, callback_err = xpcall(function()
						if refresh_generation ~= _preview_render_generation then return end
						if _state.buffer == buf and _state.llm_context_generation == context_generation then
							M.update_preview(buf)
						else
							M.reset_predictions(false)
						end
					end, debug.traceback)
					if not callback_ok then
						Logger.error(LOG, "Hotstring winner-expiry refresh raised: %s.",
							tostring(callback_err))
					end
				end)
			end, debug.traceback)
			if not schedule_ok or refresh_committed ~= true then
				Logger.error(LOG, "Hotstring winner-expiry refresh could not be scheduled (result: %s).",
					tostring(handle_or_err))
				if refresh_generation == _preview_render_generation then
					M.reset_predictions(false)
				end
			end
			return
		end

		local tooltip_timeout = min_timeout or INFINITE_TOOLTIP_SEC
		tooltip.set_timeout(tooltip_timeout)

		local trigger_key = primary_match.input or last_word or buf
		local type_str    = primary_match.type == "star" and "star"
			or ((primary_match.type == "autocorrect" or primary_match.type == "literal_auto")
				and "autocorrect" or "personal")

		--- Arms the LLM timer appropriate for this match after its UI decision.
		local function arm_match_timer()
			-- Chain: arm the LLM timer so it fires just as the tooltip window closes.
			-- An intentionally hidden row has no finite surface to wait for, so it keeps
			-- the short offset without fabricating a visible suggestion record.
			-- Shown together with the rows, the suggestion keeps the keystroke's own
			-- delay: chaining would show the two one after the other.
			local shown_together = type(engine.shows_with_hotstring_rows) == "function"
				and engine.shows_with_hotstring_rows() == true
			-- update_preview stopped the inactivity timer at entry; inside a word
			-- nothing re-arms it, a chain included: predictions wait for a word end.
			if llm_on and not ends_word(ai_context) then
				Logger.debug(LOG, "Matched hotstring inside a word: no LLM timer armed.")
				return true
			end
			if fire_llm_after_hotstring and llm_on and not shown_together then
				local chain_delay = (any_enabled and tooltip_timeout < INFINITE_TOOLTIP_SEC)
					and (tooltip_timeout + HOTSTRING_CHAIN_OFFSET_SEC)
					or HOTSTRING_CHAIN_OFFSET_SEC
				if arm_llm_timer("Hotstring-chain LLM timer", engine.start_timer, chain_delay) then
					Logger.debug(LOG, "LLM chain scheduled in %.3gs.", chain_delay)
					return true
				end
				return false
			elseif llm_on then
				-- update_preview stopped the inactivity timer at entry, so a matching
				-- trigger at a word end must re-arm it when chain-after-hotstring is disabled.
				return arm_llm_timer("Matched word-end LLM timer", engine.start_timer_word_end)
			end
			return true
		end

		--- Publishes state and telemetry for a physically committed preview.
		local function publish_visible_match()
			arm_match_timer()
			local action_token = primary_match.action_token or primary_match.mapping
			if primary_match.validation_key == "magic" and action_token then
				_visible_magic_lease = { action_token = action_token, buffer = buf }
			else
				_visible_magic_lease = nil
			end
			if last_shown_hotstring and last_shown_hotstring.trigger == trigger_key then return end
			-- is_private travels with the record because the DISMISS telemetry fires
			-- from reset_predictions, long after `matches` is gone — so the flag has
			-- to be carried, not looked up again.
			last_shown_hotstring = {
				trigger     = trigger_key,
				replacement = primary_match.repl,
				h_type      = type_str,
				is_private  = primary_match.is_private,
			}
			-- Off the HID thread. This is pure telemetry: nothing downstream depends
			-- on it landing before the keystroke completes, and it ends in a
			-- synchronous file write on the very callback whose overrun makes macOS
			-- disable the keyboard tap. The values are captured now so a later
			-- keystroke cannot change what gets recorded.
			--
			-- Withheld entirely for a private mapping, exactly as expander.lua
			-- withholds log_hotstring: both columns are secret — the replacement IS
			-- the IBAN and the trigger is a fragment of it — so redacting one and
			-- keeping the other still leaks. The DEBUG line sixty lines above names
			-- the persisted sink that must withhold the row whole; these two ARE
			-- that sink, and they were writing the value verbatim.
			-- docs/memory records the same class shipping once before.
			if may_persist_preview(primary_match) then
				local t_key, t_repl, t_type = trigger_key, primary_match.repl, type_str
				local schedule_ok, telemetry_handle, telemetry_committed = xpcall(function()
					return schedule_prediction_deferred("hotstring suggestion telemetry", function()
						pcall(keystats.log_hotstring_suggested, nil, t_key, t_repl, t_type)
					end)
				end, debug.traceback)
				if not schedule_ok or telemetry_committed ~= true then
					Logger.error(LOG, "Hotstring suggestion telemetry could not be scheduled (result: %s).",
						tostring(telemetry_handle))
				end
			end
		end

		if any_enabled then
			-- Off the HID thread: see _preview_render_generation. One runloop tick
			-- is imperceptible for a preview; a blocked AX query on this thread is
			-- not — it can trip the tap-timeout that disables the keyboard tap.
			invalidate_pending_preview(true)
			local my_generation = _preview_render_generation
			local function render_preview()
				local callback_ok, callback_err = xpcall(function()
					if my_generation ~= _preview_render_generation then return end
					local render_now = deadline_now()
					local live_rows = {}
					local live_timeout = nil
					local winner_expired = false
					for _, row in ipairs(rows) do
						local remaining = row.expires_at and (row.expires_at - render_now) or row.duration
						if row.expires_at and remaining <= 0 then
							if row.dimmed == false then winner_expired = true end
						else
							if row.expires_at then row.duration = remaining end
							live_rows[#live_rows + 1] = row
							if not live_timeout or row.duration < live_timeout then live_timeout = row.duration end
						end
					end
					if winner_expired then
						-- Re-resolve off the HID thread: a lower-priority star/end action may
						-- have become the winner exactly when the timed literal expired.
						if _state.buffer == buf and _state.llm_context_generation == context_generation then M.update_preview(buf) else M.reset_predictions(false) end
						return
					end
					if #live_rows == 0 then M.reset_predictions(false); return end
					tooltip_timeout = live_timeout or tooltip_timeout
					tooltip.set_timeout(tooltip_timeout)
					local render_result = tooltip.show_stacked(live_rows, true)
					if render_result ~= true then
						Logger.error(LOG, "Hotstring preview did not commit (result: %s).", tostring(render_result))
						if my_generation == _preview_render_generation then M.reset_predictions(false) end
						return
					end
					_preview_drawn_ms = preview_clock_ms()
					if my_generation ~= _preview_render_generation then return end
					publish_visible_match()
				end, debug.traceback)
				if not callback_ok then
					Logger.error(LOG, "Hotstring preview callback raised — visible surface revoked: %s",
						tostring(callback_err))
					if my_generation == _preview_render_generation then
						local cleanup_ok, cleanup_err = xpcall(function()
							M.reset_predictions(false)
						end, debug.traceback)
						if not cleanup_ok then
							Logger.error(LOG, "Hotstring preview failure cleanup raised: %s", tostring(cleanup_err))
						end
					end
				end
			end
			local schedule_ok, handle_or_err, render_committed = xpcall(function()
				return schedule_preview_render(render_preview)
			end, debug.traceback)
			if not schedule_ok or render_committed ~= true then
				Logger.error(LOG, "Hotstring preview render could not be scheduled (result: %s).",
					tostring(handle_or_err))
				if my_generation == _preview_render_generation then
					local cleanup_ok, cleanup_err = xpcall(function()
						M.reset_predictions(false)
					end, debug.traceback)
					if not cleanup_ok then
						Logger.error(LOG, "Hotstring preview schedule-failure cleanup raised: %s",
							tostring(cleanup_err))
					end
				end
			end
		else
			-- No-row is deliberate (preview toggle or per-section show_tooltip=false).
			-- Preserve LLM scheduling, but do not claim a suggestion was displayed.
			if arm_match_timer() ~= true then
				M.reset_predictions(true)
			end
		end
	else
		-- No hotstring match — let the inactivity timer drive the LLM.
		if empty_buffer then
			Logger.debug(LOG, "Empty buffer — predictions cleared.")
			M.reset_predictions()
			return
		end
		local reset_committed = M.reset_predictions() == true
		if reset_committed then offer_dictionary_completion(buf) end
		-- Inside a word nothing is armed: an automatic prediction waits for a word end.
		if llm_on and reset_committed and ends_word(ai_context) then
			local timer_committed = arm_llm_timer("No-match word-end LLM timer", engine.start_timer_word_end)
			if timer_committed then
				Logger.debug(LOG, "No hotstring for '%s' — LLM timer armed.", tostring(last_word))
			end
		end
	end
end

--- Refreshes the hotstring preview for the buffer, timing the whole refresh as
--- the `preview.total` phase so a slow keystroke can be split into providers,
--- the magic-action resolution and the remaining row and tooltip work.
--- @param buf string The current typed buffer.
function M.update_preview(buf)
	local started = PhaseStats.now()
	update_preview_body(buf)
	PhaseStats.stop("preview.total", started)
end




-- ================================================
-- ================================================
-- ======= 5/ Buffer & Keystroke Handlers ==========
-- ================================================
-- ================================================



-- ============================
-- ===== 5.1) Escape Trap =====
-- ============================

--- Arms a single persistent eventtap that intercepts Escape before it reaches the
--- underlying application, but only when a tooltip is actually visible.
--- Creating the tap on first use inserts it at the head of the macOS event tap chain
--- (kCGHeadInsertEventTap), so it fires before any pre-existing tap registered by apps
--- such as Raycast. Once armed, the trap runs permanently — no disarm needed.
--- The runtime check on tooltip.is_visible() handles all state transitions safely
--- without any lifecycle coupling to the tooltip show/hide flow.
---
--- WHY not recreate on every tooltip show: creating an eventtap is synchronous and
--- non-trivial. Doing so on every preview keystroke blows the macOS 50 ms HID-callback
--- budget on the NEXT keystroke, causing the triggering key to leak through to the
--- app (e.g. "hs★" → "hsammerspoon" because ★ reached the screen before our deletes).
local function escape_trap_enabled(trap)
	local trap_type = type(trap)
	if (trap_type ~= "table" and trap_type ~= "userdata")
		or type(trap.isEnabled) ~= "function" then
		return nil, "eventtap isEnabled() is unavailable"
	end
	local ok, enabled_or_err = xpcall(function()
		return trap:isEnabled()
	end, debug.traceback)
	if not ok then return nil, enabled_or_err end
	if type(enabled_or_err) ~= "boolean" then
		return nil, "eventtap isEnabled() returned " .. tostring(enabled_or_err)
	end
	return enabled_or_err, nil
end


--- Starts a candidate trap and verifies the native capability, not merely the Lua call.
--- @param trap table|userdata Candidate eventtap.
--- @return boolean committed True only when Quartz reports the tap enabled.
--- @return string|nil err Failure detail.
local function start_escape_trap(trap)
	local trap_type = type(trap)
	if (trap_type ~= "table" and trap_type ~= "userdata")
		or type(trap.start) ~= "function" then
		return false, "eventtap start() is unavailable"
	end
	local ok, start_err = xpcall(function()
		trap:start()
	end, debug.traceback)
	if not ok then return false, start_err end
	local enabled, enabled_err = escape_trap_enabled(trap)
	if enabled ~= true then return false, enabled_err or "eventtap remained disabled" end
	return true, nil
end


--- Best-effort cleanup for a candidate that never committed ownership.
--- @param trap table|userdata Candidate eventtap.
--- @return boolean stopped True only when the tap is verified disabled.
local function stop_escape_trap_candidate(trap)
	local trap_type = type(trap)
	if (trap_type ~= "table" and trap_type ~= "userdata")
		or type(trap.stop) ~= "function" then return false end
	local stop_ok = xpcall(function()
		trap:stop()
	end, debug.traceback)
	if not stop_ok then return false end
	local enabled = escape_trap_enabled(trap)
	return enabled == false
end


local function arm_escape_trap()
	if _escape_trap then
		local enabled, enabled_err = escape_trap_enabled(_escape_trap)
		if enabled == true then return true end
		if enabled == nil then
			Logger.error(LOG, "Escape trap state is unreadable; ownership not published: %s",
				tostring(enabled_err))
			return false
		end
		local restarted, restart_err = start_escape_trap(_escape_trap)
		if restarted then
			Logger.debug(LOG, "Escape trap re-armed after a disabled state.")
			return true
		end
		Logger.error(LOG, "Escape trap restart did not commit: %s", tostring(restart_err))
		return false
	end

	local create_ok, candidate_or_err = xpcall(function()
		return require("keyboard.adapters.event_tap_gate").new({ hs.eventtap.event.types.keyDown }, function(event)
		local fence_events = nil
		local callback_ok, consume_or_err, returned_events = xpcall(function()
			local provenance, status, fence = EventProvenance.classify_with_fence(
				event, "llm.escape_trap")
			fence_events = fence and fence.events or nil
			local function finish(consume) return consume == true, fence_events end
			if fence and fence.consume_original == true then return finish(true) end
			if provenance ~= nil or status == EventProvenance.STATUS_UNREADABLE then
				return finish(false)
			end
			local key_ok, keycode = pcall(event.getKeyCode, event)
			if not key_ok or keycode ~= KEYCODE_ESCAPE then return finish(false) end
			if not M.is_runtime_available() then
				-- Hotstring previews remain a valid non-LLM feature during quarantine.
				-- Dismiss only that surface; stale LLM state is logically invisible and
				-- must never make Escape consume an application keystroke.
				if type(tooltip.is_hotstring_visible) == "function"
					and tooltip.is_hotstring_visible() then
					local scheduled = defer_escape_dismissal(
						"hotstring Escape dismissal", function()
							invalidate_pending_preview()
							local hide = tooltip.hide_forced_silent or tooltip.hide_forced
							if type(hide) == "function" then hide() end
						end, reset_buffer_on_navigation)
					return finish(scheduled)
				end
				return finish(false)
			end
			-- Let Escape through when no tooltip is on screen — Raycast (or the system)
			-- should handle it normally in that case.
			if not tooltip.is_visible() then return finish(false) end
			local scheduled = defer_escape_dismissal(
				"LLM Escape dismissal", function()
					if not M.is_runtime_available() or not tooltip.is_visible() then return end
					Logger.debug(LOG, "Escape trap — Escape consumed, tooltip dismissed.")
					M.reset_predictions()
				end, reset_buffer_on_navigation)
			return finish(scheduled)
		end, debug.traceback)
		if not callback_ok then
			Logger.error(LOG, "Escape trap callback raised; event passed through: %s", tostring(consume_or_err))
			return false, fence_events
		end
		return consume_or_err == true, returned_events
		end)
	end, debug.traceback)
	local candidate_type = type(candidate_or_err)
	if not create_ok or (candidate_type ~= "table" and candidate_type ~= "userdata") then
		Logger.error(LOG, "Escape trap creation did not commit: %s", tostring(candidate_or_err))
		return false
	end

	local candidate = candidate_or_err
	local started, start_err = start_escape_trap(candidate)
	if not started then
		local stopped = stop_escape_trap_candidate(candidate)
		if not stopped then
			-- Never lose the only handle to a candidate whose native state could not
			-- be proven disabled. M.stop() and the next show can retry its teardown.
			_escape_trap = candidate
		end
		Logger.error(LOG, "Escape trap start did not commit: %s", tostring(start_err))
		return false
	end

	_escape_trap = candidate
	Logger.debug(LOG, "Escape trap armed (persistent).")
	return true
end



--- Schedules one coalesced surface hide while the full LLM runtime is closed.
--- Canvas work stays off the eventtap; a later hotstring preview scheduled on the
--- same run-loop tick renders after this hide and remains fully available.
local function schedule_quarantine_surface_hide()
	if _quarantine_hide_pending then return end
	_quarantine_hide_pending = true
	local ok, handle_or_err, committed = pcall(schedule_prediction_deferred,
		"quarantine surface hide", function()
		_quarantine_hide_pending = false
		if not M.is_runtime_available() then
			local hide = tooltip.hide_forced_silent or tooltip.hide_forced
			if type(hide) == "function" then pcall(hide) end
		end
	end, function() _quarantine_hide_pending = false end)
	if not ok or committed ~= true then
		_quarantine_hide_pending = false
	end
end


--- Clears prediction state, optionally bypassing the action-epoch runtime gate.
--- @param keep_hotstring_log boolean When true, skips dismiss telemetry.
--- @param force_full boolean True only for a trusted lifecycle reconciler.
--- @param suppress_telemetry boolean True at a global pause boundary, where
---   scheduling a file-write callback would escape the pause transaction.
--- @return boolean full_reset True when engine.reset ran.
local function reset_predictions_impl(keep_hotstring_log, force_full, suppress_telemetry)
	-- A preview render requested a tick ago must not land after this reset and
	-- put the tooltip back on screen.
	invalidate_pending_preview()
	if not keep_hotstring_log and last_shown_hotstring then
		-- Deferred and pcall'd, exactly like the log_hotstring_suggested sibling a
		-- few hundred lines up. That one was moved off the HID thread and this one
		-- was not, because the deferral was applied per call site instead of at the
		-- sink — so the telemetry writer still ran an open/write/flush inside the
		-- keyDown tap on every dismissal.
		--
		-- The pcall matters for a second reason, and it is not about the throw being
		-- silent: on the keyDown and mouse paths it is logged. It is about STATE. A
		-- throw here skipped both `last_shown_hotstring = nil` below and
		-- `engine.reset()`, leaving the tooltip state and the engine live, so every
		-- later reset re-emitted the same stale dismiss event. The Escape trap path
		-- has no pcall of its own, so there it was silent as well.
		--
		-- The values are captured NOW: a later keystroke must not change what gets
		-- recorded, and the field is cleared immediately below.
		local dismissed = last_shown_hotstring
		local d_trigger = dismissed.trigger
		local d_repl    = dismissed.replacement
		local d_type    = dismissed.h_type
		-- Relinquish the record before crossing the fallible scheduler boundary.
		-- Telemetry is best-effort; engine teardown is the user-visible contract.
		last_shown_hotstring = nil
		-- Withheld for a private mapping, like its suggested sibling. This one is
		-- the easier of the two to miss: the value was captured on a keystroke that
		-- has already happened, and the record outlives the match it came from.
		if may_persist_preview(dismissed) and suppress_telemetry ~= true then
			local schedule_ok, handle_or_err, telemetry_committed = xpcall(function()
				return schedule_prediction_deferred("hotstring dismissal telemetry", function()
					pcall(keystats.log_hotstring_dismissed, nil, d_trigger, d_repl, d_type)
				end)
			end, debug.traceback)
			if not schedule_ok or telemetry_committed ~= true then
				Logger.error(LOG, "Hotstring dismissal telemetry could not be scheduled (result: %s).",
					tostring(handle_or_err))
			end
		end
	end
	if not force_full and not M.is_runtime_available() then
		schedule_quarantine_surface_hide()
		return false
	end
	local reset_ok, reset_result = xpcall(function()
		return engine.reset(suppress_telemetry == true
			and { suppress_telemetry = true } or nil)
	end, debug.traceback)
	if not reset_ok or reset_result ~= true then
		Logger.error(LOG, "Prediction-engine reset did not commit (result: %s).", tostring(reset_result))
		return false
	end
	return true
end


--- Reconciles an observation gap after the key event callback has returned.
--- The HID path first closes the O(1) runtime latch with
--- set_runtime_quarantined(true); this function performs canvas/timer/task work
--- later and reopens only that explicit latch. A newer action epoch remains
--- independently closed by the exact _safe_action_epoch comparison.
--- @return boolean True after the full reset completed.
function M.reconcile_observation_gap()
	if reset_predictions_impl(false, true) ~= true then return false end
	M.set_runtime_quarantined(false)
	return true
end


--- Performs the off-eventtap surface/engine cleanup for a context that must
--- remain quarantined (for example an ignored or not-yet-classified window).
--- Unlike reconcile_observation_gap(), this never reopens runtime interaction.
--- @return boolean True after the full reset committed.
function M.reset_quarantined_context()
	return reset_predictions_impl(false, true)
end


--- Clears all active predictions and optionally emits hotstring-dismissed telemetry.
--- During an action-epoch quarantine this only invalidates hotstring/surface state;
--- the throwing full engine reset is reserved for the async reconciler.
--- @param keep_hotstring_log boolean When true, skips the dismiss telemetry event.
--- @return boolean full_reset True when engine.reset ran.
function M.reset_predictions(keep_hotstring_log)
	return reset_predictions_impl(keep_hotstring_log, false)
end


--- Performs the authoritative prediction reset for a global pause transaction.
--- Dismissal telemetry is intentionally omitted: it is not a user dismissal,
--- and a timer scheduled here would remain natively deliverable after PAUSED.
--- @return boolean committed True only after the full engine reset settles.
function M.reset_predictions_for_pause()
	-- A pause ends live mode: resuming must not redraw a translation unannounced
	engine.stop_live_prompt("pause", true)
	AgentRunner.cancel_typing("pause")
	local deferred_settled = settle_prediction_deferred_handles()
	local reset_committed = reset_predictions_impl(true, true, true)
	return deferred_settled and reset_committed
end

--- Invalidates any prospective/visible hotstring action before registry or
--- provider semantics mutate. Without a committed row this is an O(1)
--- generation fence; visible pixels and their exact lease are revoked together.
--- @return boolean committed
function M.invalidate_hotstring_preview()
	local had_visible_owner = _visible_magic_lease ~= nil or last_shown_hotstring ~= nil
	-- Fence deferred renders immediately, but retain the exact lease until the
	-- native pixels are confirmed gone. Otherwise a failed hide leaves an old
	-- promise visible with no owner able to honor it.
	invalidate_pending_preview(had_visible_owner)
	if not had_visible_owner then return true end

	-- Revoke pixels before logical state. reset_predictions_impl clears its lease
	-- first, so it cannot be the first step of a transactional semantic mutation.
	local hide = tooltip.hide_forced_silent or tooltip.hide_forced
	if type(hide) ~= "function" then
		Logger.error(LOG, "Hotstring preview invalidation has no authoritative hide operation.")
		return false
	end
	local hide_ok, hide_result = xpcall(hide, debug.traceback)
	if not hide_ok or hide_result ~= true then
		Logger.error(LOG, "Hotstring preview invalidation could not revoke native pixels (result: %s).",
			tostring(hide_result))
		return false
	end
	return reset_predictions_impl(false, false)
end


--- Performs a force-full reset for module teardown without reopening runtime gates.
--- Unlike an ordinary user reset, this must work while an action epoch is
--- quarantined; the listener that could reconcile that epoch is being removed.
--- @return boolean committed True when engine teardown completed.
function M.reset_for_teardown()
	local deferred_settled = settle_prediction_deferred_handles()
	local reset_committed = reset_predictions_impl(false, true, true)
	return deferred_settled and reset_committed
end


--- Performs the full reset for one exact action token outside the eventtap.
--- Success opens the runtime only if no newer action arrived while reset ran.
--- @param epoch table Opaque SyntheticInput action token.
--- @return boolean current True when this exact epoch became safe.
function M.reset_for_action_epoch(epoch)
	M.observe_action_epoch(epoch)
	if epoch ~= SyntheticInput.current_action_epoch() then return false end
	if reset_predictions_impl(false, true) ~= true then return false end
	if epoch ~= SyntheticInput.current_action_epoch() then return false end
	_safe_action_epoch = epoch
	_runtime_quarantined = false
	return true
end

--- Hands an accepted candidate that applies itself (the translation, which
--- replaces the selection) to its owner, once the tooltip is closed. Nothing
--- is typed at the caret and the buffer is left alone: the owner changes the
--- document through its own pipeline.
--- @param idx number 1-based index of the accepted candidate.
--- @param pred table The consumed candidate, whose on_accept receives its text.
--- @return boolean applied True when the owner took the text.
local function apply_own_acceptance(idx, pred)
	if type(pred.on_accept) ~= "function" or type(pred.to_type) ~= "string" then
		error("apply_prediction: a candidate's on_accept must be a function with a text to apply")
	end
	Logger.start(LOG, "Handing candidate #%d to its owner (%d byte(s)).", idx, #pred.to_type)
	local reset_ok, reset_result = xpcall(M.reset_predictions, debug.traceback)
	if not reset_ok or reset_result ~= true then
		Logger.error(LOG, "Candidate #%d acceptance cleanup did not commit (result: %s).",
			idx, tostring(reset_result))
	end
	local ok, applied = xpcall(pred.on_accept, debug.traceback, pred.to_type)
	if not ok then
		Logger.error(LOG, "Candidate #%d owner raised: %s.", idx, tostring(applied))
		return false
	end
	if applied ~= true then
		Logger.warn(LOG, "Candidate #%d was refused by its owner.", idx)
		return false
	end
	Logger.success(LOG, "Candidate #%d handed to its owner.", idx)
	return true
end

--- Applies the selected prediction: issues deletions, types the completion,
--- updates the in-memory buffer, and arms the chained LLM request.
--- @param idx number 1-based index of the prediction to apply.
--- @return boolean True when the prediction was successfully applied.
function M.apply_prediction(idx)
	if not require_state("apply_prediction") then return false end
	if not M.is_runtime_available() then return false end

	local pred, all_preds = engine.consume(idx)
	if not pred then return false end
	if pred.on_accept ~= nil then return apply_own_acceptance(idx, pred) end

	local delete_count = pred.deletes or 0
	local text_to_type = pred.to_type or ""

	-- Resolve overlap between the buffer tail and the prediction to prevent ghost-text
	-- duplication when the user is mid-word (e.g. typed "tex", prediction starts with "texte").
	-- Also enforces correct spacing at the join point as a safety net for cases the
	-- parser may not have handled (e.g. raw-mode output with no leading space).
	-- This call was accidentally dropped during the 183effff refactor.
	-- A rewrite already names the exact span it replaces: an overlap match between
	-- the buffer tail and the rewritten sentence would shrink its deletions.
	local resolve_overlap = km_utils.resolve_prediction_overlap
	-- A screen-reading answer is typed verbatim at the caret: it does not
	-- continue the buffer, so the buffer tail must not trim it either.
	if pred.rewrite == true or pred.verbatim == true then
		resolve_overlap = function(_, deletes, text) return deletes, text end
	end
	local ok_overlap, res_deletes, res_text = pcall(
		resolve_overlap, _state.buffer, delete_count, text_to_type)
	if not ok_overlap or res_deletes == nil or res_text == nil then
		Logger.error(LOG, "Prediction overlap resolution failed; output rejected before injection: %s",
			tostring(ok_overlap and "invalid nil result" or res_deletes))
		local cleanup_ok, cleanup_result = xpcall(M.reset_predictions, debug.traceback)
		if not cleanup_ok or cleanup_result ~= true then
			Logger.error(LOG, "Prediction overlap failure cleanup did not commit (result: %s).",
				tostring(cleanup_result))
		end
		return false
	end
	delete_count = res_deletes
	text_to_type = res_text
	local next_buffer, splice_error =
		text_utils.replace_utf8_tail(_state.buffer, delete_count, text_to_type)
	if next_buffer == nil then
		Logger.error(LOG, "Prediction cursor context is invalid; output rejected before injection: %s.",
			tostring(splice_error))
		invalidate_cursor_context(true)
		local cleanup_ok, cleanup_result = xpcall(M.reset_predictions, debug.traceback)
		if not cleanup_ok or cleanup_result ~= true then
			Logger.error(LOG, "Invalid prediction context cleanup did not commit (result: %s).",
				tostring(cleanup_result))
		end
		return false
	end

	Logger.start(LOG, "Applying prediction #%d: '%s' (%d deletion(s)).",
		idx, tostring(text_to_type), delete_count)

	-- Capture the text about to be erased for telemetry.
	local deleted_text = ""
	if delete_count > 0 and type(_state.buffer) == "string" and #_state.buffer > 0 then
		local ok, offset = pcall(utf8.offset, _state.buffer, -delete_count)
		if ok and offset then deleted_text = _state.buffer:sub(offset) end
	end

	local reset_ok, reset_result = xpcall(function()
		return M.reset_predictions()
	end, debug.traceback)
	if not reset_ok then
		Logger.error(LOG, "Prediction acceptance reset raised before output: %s", tostring(reset_result))
		return false
	end
	local cleanup_committed = reset_result == true
	if not cleanup_committed then
		-- engine.consume() already fenced the accepted generation, so preserving the
		-- user's requested text is safe. Do not chain another request behind native
		-- work that failed to terminate; retry cleanup after this callback instead.
		Logger.error(LOG, "Prediction acceptance cleanup remains incomplete; text will apply without chaining.")
	end

	-- Route through the single injection choke point so deletion, text and paste
	-- events share one immutable generation and owner — the same transaction path
	-- used by hotstring expansion.
	-- is_final=true: suppress hotstring re-scan after LLM accept.
	-- is_ignored=true: reset_predictions() already hid the tooltip; the F16 chain
	--   signal (injected below) handles the next prediction — do not arm the LLM
	--   inactivity timer or trigger update_preview here.
	local replaced, replacement_transaction = expander.perform_text_replacement(
		delete_count,
		function() return km_utils.emit_text(text_to_type) end,
		function()
			-- Sync the in-memory buffer to reflect the accepted completion. Tagged
			-- transaction events already carry their provenance independently of
			-- whether the text path used direct key pairs or Cmd+V.
			_state.buffer = next_buffer
			LlmContext.replace_tail(_state, delete_count, text_to_type)
		end,
		true,   -- is_final
		true,   -- is_ignored
		"llm"
	)
	if not replaced then
		Logger.error(LOG, "Prediction #%d could not be injected; action was not accepted.", idx)
		return false
	end
	local telemetry_ok, telemetry_err = xpcall(function()
		keystats.log_llm_accepted(text_to_type, nil, all_preds, idx, delete_count, deleted_text)
	end, debug.traceback)
	if not telemetry_ok then
		Logger.error(LOG, "Prediction acceptance telemetry raised after text commit: %s", tostring(telemetry_err))
	end

	Logger.success(LOG, "Prediction #%d applied — buffer updated.", idx)

	-- Chain trigger: register against the exact replacement transaction before it
	-- can complete. F16 is constructed only from status=complete, after every
	-- paced deletion and suffix post has settled. engine.arm_chain() owns the
	-- fallback timer in case the later loopback signal is missed.
	-- F16 (not F15) so the script-control kill-switch keycode stays exclusive.
	if not cleanup_committed then
		local retry_ok, retry_handle, retry_committed = xpcall(function()
			return schedule_prediction_deferred("post-accept cleanup retry", function()
				local callback_ok, callback_result = xpcall(function()
					return M.reset_predictions(true)
				end, debug.traceback)
				if not callback_ok or callback_result ~= true then
					Logger.error(LOG, "Deferred post-accept cleanup did not commit (result: %s).",
						tostring(callback_result))
				end
			end)
		end, debug.traceback)
		if not retry_ok or retry_committed ~= true then
			Logger.error(LOG, "Post-accept cleanup retry could not be scheduled (result: %s).",
				tostring(retry_handle))
		end
		return true
	end

	local completion_state = _state
	local completion_generation = completion_state.lifecycle_generation
	local registered, registration_error = pcall(SyntheticInput.on_complete,
		replacement_transaction, function(_transaction, status)
			if status ~= "complete" or _state ~= completion_state
				or completion_state.lifecycle_generation ~= completion_generation
				or not M.is_runtime_available() then return end
			local arm_ok, arm_result = xpcall(engine.arm_chain, debug.traceback)
			if not arm_ok or arm_result ~= true then
				Logger.error(LOG,
					"Prediction applied, but LLM chain ownership did not commit (result: %s).",
					tostring(arm_result))
				return
			end
			local signal_ok, signal_result = xpcall(function()
				return SyntheticInput.emit_loopback_key_stroke(
					{}, Keycodes.to_name(Keycodes.F16_LLM_CHAIN_SIGNAL), 0)
			end, debug.traceback)
			if not signal_ok or signal_result ~= true then
				Logger.error(LOG,
					"Prediction applied; F16 signal failed, so the owned fallback remains active (result: %s).",
					tostring(signal_result))
				return
			end
			Logger.debug(LOG, "F16 signal sent after replacement completion — LLM chain pending.")
		end)
	if not registered then
		Logger.error(LOG, "Prediction applied, but completion-gated F16 registration failed: %s.",
			tostring(registration_error))
	end
	return true
end

--- Routes keystrokes that interact with the prediction pipeline.
--- Called from the main eventtap before any buffer logic runs.
--- Returns true to consume the event and prevent it from reaching the buffer.
--- @param keyCode number The macOS key code of the pressed key.
--- @param flags table The active modifier flags.
--- @param is_ignored boolean True when the current app is on the keymap ignore list.
--- @return boolean True when the event was consumed by the prediction pipeline.
function M.handle_llm_keys(keyCode, flags, is_ignored)
	if not M.is_runtime_available() then return false end
	-- F16: precise "typing complete" signal sent by apply_prediction().
	if engine.handle_chain_signal(keyCode) then return true end

	-- Always handle navigation when predictions are on screen, even in keymap-ignored apps
	-- (e.g. Raycast): the user must be able to navigate/dismiss the tooltip regardless of context.
	-- The is_ignored flag only suppresses hotstring expansion and buffer tracking, not LLM interaction.
	if not engine.is_visible() then return false end

	local preds = engine.get_predictions()

	-- A local dictionary completion is accepted with Tab only: Return, a digit
	-- or an arrow keeps its meaning and the typing path dismisses the suggestion.
	if engine.local_suggestion_visible() and keyCode ~= KEYCODE_TAB then return false end

	-- The exact navigation chord moves through several predictions and is
	-- consumed, so the application never sees it and the main eventtap does not
	-- call check_nav_reset(), which would clear the buffer and dismiss the
	-- tooltip. Any other chord, and every arrow over a single prediction, is the
	-- application's (llm-tooltip-chords-consumed).
	local delta = ARROW_NAVIGATION_DELTA[keyCode]
	if delta and #preds > 1 and core_llm.check_modifiers(flags, engine.get_navigation_mods()) then
		Logger.debug(LOG, "Prediction navigation: %+d.", delta)
		engine.navigate(delta)
		return true
	end

	-- Tab accepts the currently highlighted prediction, cancelling any in-flight
	-- streaming for the other slots. The tooltip watcher uses the same selected
	-- index, so a scheduling refusal cannot redirect the keymap fallback to row one.
	if keyCode == KEYCODE_TAB and core_llm.check_modifiers(flags, EMPTY_MODIFIERS) then
		local idx = engine.get_current_index() or 1
		Logger.debug(LOG, "Tab — accepting prediction #%d.", idx)
		if not M.apply_prediction(idx) then M.reset_predictions() end
		return true
	end

	-- Return / Enter accepts the currently highlighted prediction.
	if (keyCode == KEYCODE_RETURN or keyCode == KEYCODE_ENTER)
		and core_llm.check_modifiers(flags, EMPTY_MODIFIERS) then
		local idx = engine.get_current_index() or 1
		Logger.debug(LOG, "Return — accepting prediction #%d.", idx)
		if not M.apply_prediction(idx) then M.reset_predictions() end
		return true
	end

	-- The exact validation chord plus digit N selects prediction N (bare digits
	-- when no modifier is configured). A matched digit is consumed even when the
	-- injection fails, like Tab, so it can never reach the application instead.
	local n = KEYCODE_DIGITS[keyCode]
	if n and n <= #preds and core_llm.check_modifiers(flags, engine.get_validation_mods()) then
		Logger.debug(LOG, "Direct selection — prediction #%d.", n)
		if not M.apply_prediction(n) then M.reset_predictions() end
		return true
	end

	return false
end

--- Handles Escape: dismisses any visible tooltip (hotstring, LLM loading indicator, or
--- AI predictions), consuming the event so it never reaches the underlying application.
--- Without this, apps like Raycast receive the Escape and reset their own state.
--- @return boolean True when a tooltip was visible and the event was consumed.
function M.check_escape_reset()
	if not require_state("check_escape_reset") then return false end
	if not M.is_runtime_available() then
		if reset_buffer_on_navigation then _state.buffer = "" end
		if reset_buffer_on_navigation then LlmContext.reset(_state) end
		if type(tooltip.is_hotstring_visible) == "function"
			and tooltip.is_hotstring_visible() then
			invalidate_cursor_context(reset_buffer_on_navigation)
			invalidate_pending_preview()
			local hide = tooltip.hide_forced_silent or tooltip.hide_forced
			if type(hide) == "function" then pcall(hide) end
			return true
		end
		return false
	end

	-- Use tooltip.is_visible() rather than engine.is_visible() so we also catch
	-- the LLM loading spinner and hotstring previews, which are shown through the
	-- tooltip module but do not set the prediction-engine "visible" flag.
	if tooltip.is_visible() then
		Logger.debug(LOG, "Escape — tooltip dismissed.")
		invalidate_cursor_context(reset_buffer_on_navigation)
		M.reset_predictions()
		return true
	end
	if reset_buffer_on_navigation then
		Logger.debug(LOG, "Escape — buffer cleared.")
		_state.buffer = ""
	end
	if reset_buffer_on_navigation then LlmContext.reset(_state) end
	M.reset_predictions()
	return false
end

--- Handles navigation keys (arrows, Enter, mouse) outside prediction mode.
--- Cursor-relative hotstring eligibility is always revoked by the caller. The
--- preference controls only whether the separate LLM prompt context is retained.
function M.check_nav_reset()
	if not require_state("check_nav_reset") then return end

	if reset_buffer_on_navigation then LlmContext.reset(_state) end
	local retained = ContextBuffer.retained_after_navigation(_state.llm_buffer, reset_buffer_on_navigation == true)
	if retained ~= _state.llm_buffer then
		Logger.debug(LOG, "LLM context cleared on navigation.")
		_state.llm_buffer = retained
	end
	M.reset_predictions()
end





-- =============================
-- =============================
-- ======= 6/ Module API =======
-- =============================
-- =============================

--- Delegates to the prediction engine for callers that reference _perform_llm_check.
--- @param force_trigger boolean When true, bypasses freshness and word-count guards.
--- @param profile_name string|nil Optional profile label shown in the info bar.
function M._perform_llm_check(force_trigger, profile_name)
	if not M.is_runtime_available() then return end
	engine.perform_check(force_trigger, profile_name)
end

--- Runs a prediction now on the user's request (the llm_generate_prediction
--- action). The engine logs and shows every refusal; the one left here is a
--- synthetic action still in flight, which clears within the same keystroke.
--- @return boolean requested True when the engine accepted the request.
function M.request_manual_prediction()
	if not M.is_runtime_available() then
		Logger.info(LOG, "Manual prediction skipped: a synthetic action is still in flight.")
		return false
	end
	return engine.request_manual_prediction()
end

--- Runs the AI menu's test prediction. The engine logs and shows every refusal.
--- @return boolean sent True when the request left.
function M.test_prediction()
	return engine.test_prediction()
end

--- Runs a prediction now with a chosen prompt profile and count (the
--- llm_prompt_prediction action and its presets). The engine logs and shows
--- every refusal, an unknown prompt included.
--- @param value string The binding's parameter: "<profile_id>" or "<profile_id>|<count>".
--- @return boolean requested True when the engine accepted the request.
function M.request_prompt_prediction(value)
	if not M.is_runtime_available() then
		Logger.info(LOG, "Prompt prediction skipped: a synthetic action is still in flight.")
		return false
	end
	return engine.request_prompt_prediction(value)
end

--- Turns live mode on with the binding's prompt, or off when it is on (the
--- llm_live_prompt_toggle action). The engine owns the live state and shows
--- every transition and refusal.
--- @param value string The binding's parameter: "<profile_id>" or "<profile_id>|<count>".
--- @return boolean handled True when live mode changed state.
function M.toggle_live_prompt(value)
	if not M.is_runtime_available() then
		Logger.info(LOG, "Live mode toggle skipped: a synthetic action is still in flight.")
		return false
	end
	return engine.toggle_live_prompt(value)
end

--- Turns live mode on with a prompt, or off with nil (the AI menu's live-mode
--- submenu). Same engine state as the action.
--- @param value string|nil "<profile_id>" (the menu's count), or nil for off.
--- @return boolean committed True when live mode is in the requested state.
function M.set_live_prompt(value)
	if value == nil then
		engine.stop_live_prompt("menu", false)
		return engine.get_live_prompt() == nil
	end
	return engine.start_live_prompt(value)
end

--- @return table|nil live The engine's live prompt { profile_id, num_predictions }, or nil when off.
function M.get_live_prompt()
	return engine.get_live_prompt()
end

--- Rewrites the selection one step along the tone ladder (the llm_tone_*
--- actions). The tone module logs and shows every refusal.
--- @param direction number Tone.MORE_FORMAL or Tone.MORE_FAMILIAR.
--- @param cycle boolean Whether to wrap around at the ends of the ladder.
--- @param parent string|nil Stable action parent of the text actions.
--- @return boolean started True when the selection is being read.
function M.request_tone_step(direction, cycle, parent)
	if not M.is_runtime_available() then
		Logger.info(LOG, "Tone step skipped: a synthetic action is still in flight.")
		return false
	end
	return ToneRewrite.step(direction, cycle, parent)
end

--- Reads the screen and offers answers in the prediction tooltip (the
--- llm_screen_region, llm_screen_full and llm_screen_error actions). The
--- screen-answer module logs and shows every refusal.
--- @param value string The binding's parameter: "<backend>" or "<backend>|<model>".
--- @param mode string ScreenAnswer.MODE_REGION or ScreenAnswer.MODE_FULL.
--- @param parent string|nil Stable action parent of the screenshot actions.
--- @param answers string ScreenAnswer.ANSWERS_SCREEN or ScreenAnswer.ANSWERS_ERROR.
--- @return boolean started True when the screenshot is being taken.
function M.request_screen_answers(value, mode, parent, answers)
	if not M.is_runtime_available() then
		Logger.info(LOG, "Screen reading skipped: a synthetic action is still in flight.")
		return false
	end
	return ScreenAnswer.run(value, mode, parent, answers)
end

--- Translates the selection and offers the translation in the prediction
--- tooltip (the llm_translate_selection action). The translation module logs
--- and shows every refusal.
--- @param value string The binding's parameter: "ui" or a locale code.
--- @param parent string|nil Stable action parent of the text actions.
--- @return boolean started True when the selection is being read.
function M.request_selection_translation(value, parent)
	if not M.is_runtime_available() then
		Logger.info(LOG, "Selection translation skipped: a synthetic action is still in flight.")
		return false
	end
	return SelectionTranslation.run(value, parent)
end

--- Offers the actions the selection implies (the llm_agent_selection action).
--- The agent logs and shows every refusal.
--- @param parent string|nil Stable action parent of the text actions.
--- @return boolean started True when the selection is being read.
function M.request_agent_selection(parent)
	if not M.is_runtime_available() then
		Logger.info(LOG, "Agent on the selection skipped: a synthetic action is still in flight.")
		return false
	end
	return AgentRunner.run_selection(parent)
end

--- Asks for a command and offers the actions it implies (the llm_agent_command
--- action). The agent logs and shows every refusal.
--- @return boolean started True when the command dialog is about to open.
function M.request_agent_command()
	if not M.is_runtime_available() then
		Logger.info(LOG, "Agent command skipped: a synthetic action is still in flight.")
		return false
	end
	return AgentRunner.run_command()
end

--- Switches the agent between its automatic mode and "on action" (the
--- llm_agent_auto_toggle action).
--- @return boolean changed True when the mode changed.
function M.toggle_agent_auto()
	return AgentRunner.toggle_auto()
end

--- Re-arms the LLM timer when the AI typing context ends at a word boundary.
--- Called by the expander after a text replacement to trigger a fresh prediction;
--- a replacement that leaves the text inside a word arms nothing.
--- @return boolean committed True when armed, or when nothing was to be armed.
function M.start_timer()
	if not M.is_runtime_available() then return false end
	if not ends_word(_state.llm_buffer) then return true end
	return arm_llm_timer("Public word-end LLM timer", engine.start_timer_word_end)
end

--- Initializes the bridge with the shared CoreState and keymap defaults.
--- Must be called exactly once before any other public function in this module.
--- @param core_state table The shared state object from keymap/init.lua.
--- @param keymap_defaults table The DEFAULT_STATE table from keymap/init.lua.
--- @return boolean committed True only when the prediction engine is ready.
function M.init(core_state, keymap_defaults)
	Logger.start(LOG, "Initializing LLM bridge…")

	if type(core_state) ~= "table" then
		Logger.error(LOG, "M.init(): core_state must be a table (got %s) — bridge non-functional.", type(core_state))
		return false
	end
	if type(core_state.llm_context_text) ~= "string" or type(core_state.llm_context_mark) ~= "string" then
		Logger.error(LOG, "M.init(): independent AI context is unavailable.")
		return false
	end

	if type(keymap_defaults) ~= "table" then
		Logger.error(LOG, "M.init(): keymap_defaults must be a table (got %s) — bridge non-functional.", type(keymap_defaults))
		return false
	end

	if _state then
		if _state == core_state and _keymap_defaults == keymap_defaults then
			Logger.warn(LOG, "M.init() called more than once with the active dependencies — ignoring duplicate call.")
			return true
		end
		Logger.error(LOG, "M.init(): different dependencies are already active — replacement refused.")
		return false
	end

	if engine.init(core_state) ~= true then
		Logger.error(LOG, "M.init(): prediction-engine dependency initialization refused.")
		return false
	end
	_state = core_state
	if type(engine.get_llm_runtime_setting) == "function" then
		local ok, found, configured = pcall(engine.get_llm_runtime_setting, "llm_context_length")
		if ok and found == true then LlmContext.configure(_state, configured) end
	end
	_keymap_defaults = keymap_defaults
	if type(engine.set_runtime_guard) == "function" then
		engine.set_runtime_guard(M.is_runtime_available)
	end
	if type(tooltip.set_runtime_guard) == "function" then
		tooltip.set_runtime_guard(M.is_runtime_available)
	end
	-- Seed preview toggles from the canonical keymap defaults.
	-- The menu will override these values at startup via set_preview_*_enabled().
	is_star_preview_enabled        = (keymap_defaults.preview_star_enabled        ~= false)
	is_autocorrect_preview_enabled = (keymap_defaults.preview_autocorrect_enabled ~= false)

	Logger.success(LOG, "LLM bridge initialized (buffer: '%s', %d mapping(s)).",
		tostring(_state.buffer or ""), #(_state.mappings or {}))
	return true
end

--- Stops the persistent Escape trap event tap and releases the reference.
--- Must be called from keymap/init.lua M.stop() so that Escape is not
--- intercepted after the module is unloaded (escape-trap-ghost-tap).
function M.stop()
	if not _escape_trap then return true end
	local trap = _escape_trap
	local trap_type = type(trap)
	if (trap_type ~= "table" and trap_type ~= "userdata") or type(trap.stop) ~= "function" then
		Logger.error(LOG, "Escape trap stop() is unavailable; handle retained for retry.")
		return false
	end
	local stop_ok, stop_err = xpcall(function()
		trap:stop()
	end, debug.traceback)
	if not stop_ok then
		Logger.error(LOG, "Escape trap stop raised; handle retained for retry: %s", tostring(stop_err))
		return false
	end
	local enabled, enabled_err = escape_trap_enabled(trap)
	if enabled ~= false then
		Logger.error(LOG, "Escape trap stop did not commit; handle retained for retry: %s",
			tostring(enabled_err or ("isEnabled=" .. tostring(enabled))))
		return false
	end
	_escape_trap = nil
	Logger.debug(LOG, "Escape trap stopped.")
	return true
end

-- Wire tooltip callbacks so the tooltip module can call back into the bridge.
-- Closures ensure the functions are resolved at call time, not at bind time.
if type(tooltip.set_accept_callback) == "function" then
	tooltip.set_accept_callback(function(idx) return M.apply_prediction(idx) end)
end
if type(tooltip.set_cancel_callback) == "function" then
	tooltip.set_cancel_callback(function() return M.reset_predictions() end)
end
-- Create the persistent Escape trap the first time any tooltip appears.
-- This guarantees the tap is inserted at HEAD after Raycast (or any other app) has
-- already registered its own tap, so our Escape always takes priority while a tooltip
-- is visible. The trap is never destroyed — tooltip.is_visible() drives its behaviour.
if type(tooltip.set_on_show_callback) == "function" then
	tooltip.set_on_show_callback(arm_escape_trap)
end

return M

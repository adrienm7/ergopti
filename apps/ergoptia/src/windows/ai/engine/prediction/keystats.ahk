; ai/engine/prediction/keystats.ahk

; ==============================================================================
; MODULE: LLM Prediction Engine — Keystroke Handler
; DESCRIPTION:
; Handles incoming keystrokes for the debounce-based prediction engine.
; Arms and cancels the debounce timer, cancels in-flight generation on each
; keystroke, and exposes busy-query and stop-generation helpers.
;
; Included by ai/engine/prediction/engine.ahk after the lifecycle section.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk





; ====================================
; ====================================
; ======= 1/ Keystroke Handler =======
; ====================================
; ====================================

; Capture the top-level window and focused-control identity as one immutable
; acceptance origin. Both values are required: two editors can share a single
; top-level HWND, while a windowless/restricted control may only expose the
; adapter's foreground-window fallback. Any probe failure returns BOTH fields
; zeroed so acceptance fails closed instead of reusing an older request origin.
; @returns {Map} Map("hwnd", Integer, "control", Integer).
_LLM_Engine_CaptureAcceptSource() {
	Source := Map("hwnd", 0, "control", 0)
	PreviousCritical := Critical("On")
	try {
		try {
			Hwnd := WinGetID("A")
			ControlToken := WIGetFocusedControlToken()
			if (Hwnd is Integer and Hwnd > 0
					and ControlToken is Integer and ControlToken > 0) {
				Source["hwnd"] := Hwnd
				Source["control"] := ControlToken
			}
		} catch {
			; Keep the zeroed pair: focus could not be verified.
		}
	} finally {
		Critical(PreviousCritical)
	}
	return Source
}

/**
 * Called on every relevant keystroke. Resets the debounce timer, and arms it
 * again only when the buffer ends at a word boundary: an automatic prediction
 * never fires inside a word (the shared plan's word_boundary rule).
 * Callers (llm_bridge.ahk) pass the current typed buffer.
 * @param {string} buffer - Full typed context up to the caret.
 * @param {Func|Integer} ScheduleFn - A scheduler of SetTimer's signature that
 *     arms this debounce, or 0 for the engine's TimerScheduler port.
 */
LLM_Engine_OnKeystroke(buffer, ScheduleFn := 0,
		PublishGuard := unset, SourceReceipt := unset) {
	global _LLM_Engine
	local _c := Critical("On")
	try {
		if IsSet(PublishGuard) && !PublishGuard.Call()
			return false
		if !_LLM_Engine["enabled"]
			return

		LLM_Engine_CancelTimer()
		; Mirror macOS update_preview -> engine.stop_timer(): every keystroke cancels
		; any in-flight generation before re-arming. Without it a superseded request
		; (the user typed past it) kept the "génération en cours" spinner alive and
		; blocked Ollama's single queue behind stale work, draining for many seconds
		; after the user stopped typing — the lingering-spinner parity bug. Windows
		; previously cancelled only the debounce timer here.
		LLM_Engine_CancelInflight(IsSet(PublishGuard) ? PublishGuard : (*) => true)
		if IsSet(PublishGuard) && !PublishGuard.Call()
			return false

		; Arm debounce timer — closure captures the full buffer AND its focused
		; control. PromptBuilder (macOS parity) derives capped context + tail
		; inside FirePrediction. Binding the origin prevents a later keystroke in
		; another control from re-attributing this request before the timer fires.
		; Live mode redirects this same trigger to its own prompt, count and
		; debounce; the override is bound with the buffer like the focus origin.
		AcceptSource := IsSet(SourceReceipt) ? _LLM_Engine_NormalizeAcceptSource(SourceReceipt) : _LLM_Engine_CaptureAcceptSource()
		if IsSet(PublishGuard) && !PublishGuard.Call()
			return false
		_LLM_Engine["last_buffer"] := buffer
		; The plan arms a completed word only: at once with instant_on_word_end, else
		; after the configured debounce, or nothing when that is "never".
		Decision := _LLM_Engine_PlanInput(Map("cause", "typing",
			"ends_word", LLMRequestPlan.EndsAtWordBoundary(buffer)))
		if Decision["action"] != "arm"
			return
		_LLM_Engine["pending_timer"] := _LLM_Engine_FireArmed.Bind(Decision["token"], buffer, AcceptSource,
			LLM_Engine_LiveOverride())
		_LLM_Engine_ArmTimer(_LLM_Engine["pending_timer"], _LLM_Engine_ArmPeriod(Decision), ScheduleFn)
		_LLM_Engine["timer_active"] := true
	} finally {
		Critical(_c)
	}
}

/**
 * Feeds one input event to the plan under the engine's current settings.
 * @param {Map} Event The plan's input event.
 * @returns {Map} Its last decision: the arm, or the skip.
 */
_LLM_Engine_PlanInput(Event) {
	global _LLM_Engine
	Plan := _LLM_Engine_Plan()
	Plan.Configure(Map("enabled", _LLM_Engine["enabled"] ? true : false,
		ConfigLeaf.DEBOUNCE_MS, _LLM_Engine[ConfigLeaf.DEBOUNCE_MS],
		ConfigLeaf.INSTANT_ON_WORD_END, _LLM_Engine[ConfigLeaf.INSTANT_ON_WORD_END] ? true : false,
		"live_debounce_ms", LLM_Engine_LiveIsActive() ? LLM_Live_Config()[ConfigLeaf.DEBOUNCE_MS] : false))
	Decisions := Plan.OnInput(Event)
	return Decisions[Decisions.Length]
}

/**
 * The one-shot SetTimer period of an arm. A zero delay (an instant word end, an
 * override of 0) stays near-immediate: SetTimer's period 0 would delete the timer.
 */
_LLM_Engine_ArmPeriod(Decision) {
	if Decision["why"] == LLMRequestPlan.REASON["override"] || Decision["delay_ms"] == 0
		return -Max(1, Decision["delay_ms"])
	return LLM_Option_DebounceTimerPeriod(Decision["delay_ms"])
}

/**
 * Arms a debounce callback once: through the caller's scheduler when it passes
 * one, else through the engine's TimerScheduler port.
 * @param {Func} Callback The bound debounce callback, also its cancel handle.
 * @param {Integer} Period The one-shot SetTimer period (negative milliseconds).
 * @param {Func|Integer} ScheduleFn A scheduler of SetTimer's signature, or 0.
 */
_LLM_Engine_ArmTimer(Callback, Period, ScheduleFn) {
	if HasMethod(ScheduleFn, "Call")
		return ScheduleFn.Call(Callback, Period)
	if !(ScheduleFn is Integer && ScheduleFn == 0)
		throw TypeError("A debounce scheduler must be callable, or 0 for the engine's timer port.", -1)
	return _LLM_Engine_Port("timer").After(Callback, -Period)
}

/** A timer the plan no longer holds was superseded: it never sends. */
_LLM_Engine_FireArmed(Token, Buffer, AcceptSource, Override) {
	if _LLM_Engine_Plan().OnTimer(Token)[1]["action"] != "fire"
		return
	return LLM_Engine_FirePrediction(Buffer, AcceptSource, Override)
}

/**
 * Arms the debounce timer with an optional delay override in seconds.
 * Mirrors HS prediction_engine.start_timer(delay_override). When omitted,
 * uses the configured debounce_ms. The buffer defaults to last_buffer,
 * then falls back to the LLM bridge rolling context.
 * @param {number} delaySec - Optional timer delay in seconds (0 = immediate).
 * @param {string} buffer - Optional context override captured at schedule time.
 * @param {Func|Integer} ScheduleFn - A scheduler of SetTimer's signature, or 0
 *     for the engine's TimerScheduler port.
 */
LLM_Engine_StartTimer(delaySec := "", buffer := "", PublishGuard := unset,
		ScheduleFn := 0, SourceReceipt := unset) {
	global _LLM_Engine
	if !_LLM_Engine["enabled"]
		return false

	if (buffer == "") {
		buffer := _LLM_Engine.Has("last_buffer") ? _LLM_Engine["last_buffer"] : ""
		if (buffer == "" and IsSet(_LLM_Bridge_Buffer))
			buffer := _LLM_Bridge_Buffer
	}
	if (buffer == "")
		return false

	; Focus capture and delay calculation may query adapters; perform them before
	; the guarded mutation span. A token-aware caller rechecks only at the exact
	; cancel/re-arm transaction, so a stale callback cannot cancel a newer timer.
	AcceptSource := IsSet(SourceReceipt) ? _LLM_Engine_NormalizeAcceptSource(SourceReceipt) : _LLM_Engine_CaptureAcceptSource()
	HasOverride := delaySec != "" and IsNumber(delaySec)
	EndsWord := LLMRequestPlan.EndsAtWordBoundary(buffer)
	; A hotstring chain inside a word would predict there once the tooltip
	; closed: an automatic prediction waits for a completed word.
	if HasOverride && !EndsWord
		return false
	Override := LLM_Engine_LiveOverride()
	PreviousCritical := Critical("On")
	try {
		if IsSet(PublishGuard) && !PublishGuard.Call()
			return false
		LLM_Engine_CancelTimer()
		; The hotstring chain is the automatic trigger too: live mode redirects it,
		; and "never" arms nothing unless an override asks for a delay of its own.
		Decision := _LLM_Engine_PlanInput(HasOverride
			? Map("cause", "override", "delay_ms", Max(0, Round(delaySec * 1000)))
			: Map("cause", "typing", "ends_word", EndsWord))
		if Decision["action"] != "arm"
			return false
		_LLM_Engine["last_buffer"] := buffer
		_LLM_Engine["pending_timer"] := _LLM_Engine_FireArmed.Bind(Decision["token"], buffer, AcceptSource, Override)
		_LLM_Engine_ArmTimer(_LLM_Engine["pending_timer"], _LLM_Engine_ArmPeriod(Decision), ScheduleFn)
		_LLM_Engine["timer_active"] := true
	} finally {
		Critical(PreviousCritical)
	}
	return true
}

/**
 * Cancels any pending debounce timer.
 */
LLM_Engine_CancelTimer() {
	global _LLM_Engine
	local _c := Critical("On")
	try {
		; Always clear state so callers that pre-delete pending_timer still get a clean
		; result. The timer_active guard is skipped intentionally — an extra no-op
		; cancel of an already-elapsed timer is harmless and avoids subtle state
		; divergence when the guard and the actual timer state disagree.
		if _LLM_Engine.Has("pending_timer") and IsObject(_LLM_Engine["pending_timer"])
			_LLM_Engine_Port("timer").Cancel(_LLM_Engine["pending_timer"])
		_LLM_Engine_Plan().OnCancel()
		_LLM_Engine["pending_timer"] := ""
		_LLM_Engine["timer_active"]  := false
	} finally {
		Critical(_c)
	}
}

/**
 * Returns true while a debounce timer, HTTP request, or curl stream is active.
 * Used by the pointer-dismiss watcher to avoid polling work when idle.
 */
LLM_Engine_IsBusy() {
	global _LLM_Engine, _LLM_Ollama_ActiveStreams, _LLM_Ollama_Async, _LLM_Remote_Async
	if (IsSet(_LLM_Engine) and _LLM_Engine.Has("timer_active") and _LLM_Engine["timer_active"])
		return true
	if (IsSet(_LLM_Ollama_ActiveStreams) and _LLM_Ollama_ActiveStreams.Length > 0)
		return true
	if (IsSet(_LLM_Ollama_Async)) {
		for , entry in _LLM_Ollama_Async {
			if (IsObject(entry) and (!entry.Has("cancelled") or !entry["cancelled"]))
				return true
		}
	}
	if (IsSet(_LLM_Remote_Async)) {
		for , entry in _LLM_Remote_Async {
			if (IsObject(entry) and (!entry.Has("cancelled") or !entry["cancelled"]))
				return true
		}
	}
	return false
}

/**
 * Stops debounced and in-flight generation without hiding the tooltip.
 * Mirrors HS prediction_engine.stop_timer() + cancel_streaming().
 */
LLM_Engine_StopGeneration() {
	global _LLM_Engine
	if IsSet(LLM_Bridge_CancelPrefixObserver)
		LLM_Bridge_CancelPrefixObserver()
	local _c := Critical("On")
	NewRequestId := -1
	try {
		LLM_Engine_CancelTimer()
		if IsSet(_LLM_Engine) {
			_LLM_Engine["request_id"] := (_LLM_Engine.Has("request_id") ? _LLM_Engine["request_id"] : 0) + 1
			NewRequestId := _LLM_Engine["request_id"]
			; Drop the prediction cache on every explicit stop (navigation reset,
			; pause/suspend). Context and semantic configuration jointly own a cache
			; entry; without this a context the user returns to — or rebuilds after a
			; pause/resume — would instantly replay a prediction they already
			; dismissed, surfacing as a "ghost" suggestion. The next fire on that
			; context must take the network path, not the cache branch.
			_LLM_Engine["last_ctx"]     := ""
			_LLM_Engine["last_results"] := []
			_LLM_Engine["last_result"]  := ""
			_LLM_Engine["last_semantic_signature"]  := ""
			_LLM_Engine["active_request_signature"] := ""
			_LLM_Engine_ForgetSlotDisplays()
		}
		try LLM_OllamaCancelStreams()
		try LLM_OllamaCancelAllAsync()
		; Spare the explicit user probe: typing during a Test-selected-API run
		; must not silently kill it (the poller would fire neither callback).
		try _LLM_Engine_Port("http").Cancel(LLM_REMOTE_KIND_API_TEST)
	} finally {
		Critical(_c)
	}
	return NewRequestId
}

/**
 * Cancels in-flight generation (streaming + async + remote) and invalidates any
 * stale callbacks by bumping request_id — WITHOUT cancelling the debounce timer or
 * dropping the prediction cache. Mirrors macOS prediction_engine cancel_streaming(),
 * which update_preview() calls on every keystroke so typing always kills a
 * superseded request before re-arming. StopGeneration (which also cancels the timer
 * and drops the cache) stays for the heavier nav-reset / pause path.
 */
LLM_Engine_CancelInflight(PublishGuard := unset) {
	global _LLM_Engine
	local _c := Critical("On")
	try {
		if IsSet(PublishGuard) && !PublishGuard.Call()
			return false
		if IsSet(_LLM_Engine) {
			_LLM_Engine["request_id"] := (_LLM_Engine.Has("request_id") ? _LLM_Engine["request_id"] : 0) + 1
			_LLM_Engine["active_request_signature"] := ""
		}
		try LLM_OllamaCancelStreams()
		try LLM_OllamaCancelAllAsync()
		; Same owned-probe spare as StopGeneration: a per-keystroke cancel must
		; never silently kill an explicit Test-selected-API run.
		try _LLM_Engine_Port("http").Cancel(LLM_REMOTE_KIND_API_TEST)
	} finally {
		Critical(_c)
	}
}

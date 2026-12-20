; tests/meta/core/ui/tooltip/test_debounce_is_load_bearing.ahk

; ==============================================================================
; MODULE: The Tooltip Render Debounce Is Load-Bearing
; DESCRIPTION:
; The former fixed render waits also admitted the idle UIA provider. Removing
; those waits without a separate obligation made positioning unreachable.
; Exercise the real idle owner with early pixels, a cold worker, key release,
; and same-surface refinement; keep provider admission off the keyboard path.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Constants =======
; ============================
; ============================

; Minimum slack between the preview render and the idle gate it must clear.
; Windows timer resolution is ~15.6 ms and A_TimeIdlePhysical is quantised the
; same way, so a margin thinner than one tick makes the UIA stage fire or not
; fire at random — which is worse than either outcome, because the tooltip would
; then anchor under the caret only some of the time and the bug would read as
; "flaky in Electron" rather than as a timing relationship.
global _TDB_MIN_IDLE_MARGIN_MS := 16





; ===================================
; ===================================
; ======= 2/ The relationship =======
; ===================================
; ===================================

_TDB_Constant(Name) {
	Src := _DriverSourceNoComments()
	Assert(RegExMatch(Src, "m)^global\s+" . Name . "\s*:=\s*(\d+)", &M) > 0,
		Name . " must be declared as a numeric global in the driver source")
	return M[1] + 0
}

; The preview throttle is the shared registry's, read the way the driver reads it.
_TDB_PreviewThrottleMs() {
	global _TimingsCache
	if (Type(_TimingsCache) != "Map")
		TimingsLoadShared()
	return TimingsGet("tooltip", "preview_render_throttle_ms")
}

_TDB_TheDebounceKeepsTheUiaGateReachable() {
	global _TDB_MIN_IDLE_MARGIN_MS
	PrefixMs := _TDB_PreviewThrottleMs()
	RenderMs := _TDB_Constant("TOOLTIP_RENDER_DEBOUNCE_MS")
	IdleMs := _TDB_Constant("TOOLTIP_UIA_IDLE_REQUIRED_MS")

	; The preview render is throttled (maintainer decision 2026-12-12: at most
	; one redraw per 30 ms while typing), never held back until typing pauses:
	; both waits together stay a fraction of the idle gate, so the early pixels
	; never decide whether the UIA stage is reachable.
	Assert(PrefixMs + RenderMs + _TDB_MIN_IDLE_MARGIN_MS < IdleMs,
		"preview scheduling must stay a throttle, far below the UIA idle gate, never a typing pause")
	_TPR_EarlyPixelsKeepIndependentIdleAdmission()

	; The reason the margin cannot simply be bought by lowering the gate: the gate
	; is what keeps a cross-process COM round-trip off an in-flight typing burst,
	; and a burst at a comfortable 6 characters per second leaves ~167 ms gaps.
	Assert(IdleMs >= 150,
		"TOOLTIP_UIA_IDLE_REQUIRED_MS (" . IdleMs . " ms) must stay above the gap between keystrokes in a normal typing burst (~167 ms at 6 char/s). Lowering it to buy margin for a shorter render debounce would put the cross-process UIA round-trip back inside the burst it exists to avoid, which is the 2560 ms stall this driver already measured once")
}





; =====================================================
; =====================================================
; ======= 3/ The delay armed is the delay named =======
; =====================================================
; =====================================================

_TDB_TheArmedDelayIsNotComputed() {
	Body := _DriverFuncBody("TooltipShow")
	Assert(Body != "", "TooltipShow() must exist in the driver source")

	Assert(InStr(Body,
		"Request.TimerFn := _TooltipDeferredShowFn.Bind(Request.Serial)") > 0
		and RegExMatch(Body,
			"SetTimer\(Request\.TimerFn,\s*-TOOLTIP_RENDER_DEBOUNCE_MS\s*,\s*TimerPriority\s*\)") > 0,
		"TooltipShow must arm the next-turn render with its named delay; provider admission has a separate owner")

	; The specific shape that was proposed and rejected: a last-render timestamp
	; used to skip the wait when the previous render is already old. On the
	; preview path the previous render is ALWAYS older than 75 ms, so this is not
	; a coalescing optimisation at all — it deletes the delay outright.
	Assert(InStr(Body, "_LastRenderTick") == 0,
		"TooltipShow must not shorten its deferral based on when the last render happened. Two preview renders are always at least [tooltip] preview_render_throttle_ms apart, so such a check always takes the short branch: the effect is to remove the debounce entirely from the one path it is load-bearing on")
}


Test("meta tooltip-debounce: next-turn pixels retain independent idle admission",
	_TDB_TheDebounceKeepsTheUiaGateReachable)
Test("meta tooltip-debounce: the deferred render is armed with the named constant, not a computed delay",
	_TDB_TheArmedDelayIsNotComputed)

; F-17  TOOLTIP_POSITION_CACHE_MS (150) was SHORTER than the combined debounce
; gating the preview path (150 + 75 = ~225 ms), so the cache was always
; past its expiry when consulted and never hit — every preview render in a
; caret-less app paid a fresh out-of-proc UIA COM round-trip.
; Root cause: a cache TTL shorter than the minimum interval between two
; consultations is dead code. Derives all three constants from source so a future
; debounce change re-checks the relationship instead of silently breaking it.
_A0720B4_PositionCacheOutlivesTheDebounce() {
	Src := _DriverSourceNoComments()
	Get(Name) {
		Assert(RegExMatch(Src, Name . "\s*:=\s*(\d+)", &M) > 0, Name . " must be a numeric global")
		return M[1] + 0
	}
	CacheMs   := Get("TOOLTIP_POSITION_CACHE_MS")
	PrefixMs  := _TDB_PreviewThrottleMs()
	RenderMs  := Get("TOOLTIP_RENDER_DEBOUNCE_MS")

	Assert(CacheMs > PrefixMs + RenderMs,
		"TOOLTIP_POSITION_CACHE_MS (" . CacheMs . ") must EXCEED the combined debounce gating the preview path (preview_render_throttle_ms " . PrefixMs . " + TOOLTIP_RENDER_DEBOUNCE_MS " . RenderMs . "). Otherwise the cache is always past its expiry when consulted and never hits, so every preview render in a caret-less app pays a fresh unbounded out-of-proc UIA COM round-trip on the thread that serves the keyboard hook")
}
Test("tooltip: the position cache outlives the debounce that gates it (F-17)",
	_A0720B4_PositionCacheOutlivesTheDebounce)

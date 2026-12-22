; tests/unit/metrics/engine/capture/test_hook_tick_pause.ahk

; ==============================================================================
; MODULE: Keystats Flush Tick Under Pause
; DESCRIPTION:
; KL_Hook_Tick is the recurring buffer flush of the keystats hook, and SetTimer
; callbacks keep firing under native Suspend. A paused tick must neither flush
; the typing buffer nor arm the live-push debounce
; (metrics-timers-bypass-pause). The runner's KL_FlushBuffer records each call
; (test_stubs.ahk), so the flush count shows whether the paused tick ran; the
; resumed tick is the positive control.
; ==============================================================================

#Requires AutoHotkey v2.0

_KLHTP_CancelLivePush() {
	if KLHook.HasOwnProp("live_push_timer") && IsObject(KLHook.live_push_timer)
		SetTimer(KLHook.live_push_timer, 0)
}

_KLHTP_PausedTickFlushesNothing() {
	global _Stub_FlushBufferCalls, _Stub_FlushBufferMutates, _Stub_FlushBufferDeferred
	SavedCalls := _Stub_FlushBufferCalls
	SavedMutates := _Stub_FlushBufferMutates
	SavedDeferred := _Stub_FlushBufferDeferred
	SavedEvents := Keystats.buffer_events
	SavedActivity := Keystats.row_activity_tick
	SavedPushActivity := KLHook.live_push_activity
	SavedRetry := Keystats._retry_snapshots
	HadTimer := KLHook.HasOwnProp("live_push_timer")
	SavedTimer := HadTimer ? KLHook.live_push_timer : 0
	WasSuspended := A_IsSuspended
	try {
		_Stub_FlushBufferMutates := false
		_Stub_FlushBufferDeferred := false
		Keystats.buffer_events := [Map("type", "keypress")]
		; An open row idle for the shared cut is due, so the running tick flushes it.
		Keystats.row_activity_tick := A_TickCount - LEDGER_ROW_IDLE_CUT_MS
		; A fresh debounce slot shows whether the paused tick armed one.
		KLHook.live_push_timer := 0
		KLHook.live_push_activity := 0
		Keystats._retry_snapshots := []
		_Stub_FlushBufferCalls := 0
		Suspend(true)
		KL_Hook_Tick()
		AssertEqual(0, _Stub_FlushBufferCalls, "a paused flush tick must not flush the typing buffer")
		AssertFalse(IsObject(KLHook.live_push_timer), "a paused flush tick must not arm the live push")
		Suspend(false)
		KL_Hook_Tick()
		AssertEqual(1, _Stub_FlushBufferCalls, "positive control: a running tick flushes the buffer once")
		AssertTrue(IsObject(KLHook.live_push_timer), "positive control: a running tick that flushes arms the live push")
		_Stub_FlushBufferCalls := 0
		Keystats.row_activity_tick := A_TickCount - 1
		_KLHTP_CancelLivePush()
		KLHook.live_push_timer := 0
		KL_Hook_Tick()
		AssertEqual(0, _Stub_FlushBufferCalls, "a running tick leaves a row typed into a moment ago open")
		AssertTrue(IsObject(KLHook.live_push_timer), "positive control: a running tick arms the live push")
		; The debounce counts from the last keystroke: a tick without a new one
		; must not push the refresh further away.
		_KLHTP_CancelLivePush()
		KLHook.live_push_timer := 0
		KL_Hook_Tick()
		AssertFalse(IsObject(KLHook.live_push_timer), "a tick without new activity leaves the running debounce alone")
		Keystats.row_activity_tick += 1
		KL_Hook_Tick()
		AssertEqual(0, _Stub_FlushBufferCalls, "a new keystroke still leaves its row open")
		AssertTrue(IsObject(KLHook.live_push_timer), "a new keystroke re-arms the live push")
	} finally {
		if A_IsSuspended != WasSuspended
			Suspend(WasSuspended)
		_KLHTP_CancelLivePush()
		_Stub_FlushBufferCalls := SavedCalls
		_Stub_FlushBufferMutates := SavedMutates
		_Stub_FlushBufferDeferred := SavedDeferred
		Keystats.buffer_events := SavedEvents
		Keystats.row_activity_tick := SavedActivity
		KLHook.live_push_activity := SavedPushActivity
		Keystats._retry_snapshots := SavedRetry
		if HadTimer
			KLHook.live_push_timer := SavedTimer
		else
			KLHook.DeleteProp("live_push_timer")
	}
}
Test("keystats hook: a paused flush tick flushes nothing (metrics-timers-bypass-pause)",
	_KLHTP_PausedTickFlushesNothing)

; KL_Hook_LivePush is the debounced companion of the flush tick: it marks every
; painted metrics window for a manifest projection. A private window entry
; records that mark, and a busy projection job keeps the tick from launching
; one, so a paused push must leave the entry unmarked.
_KLHTP_PausedLivePushMarksNoWindow() {
	SavedWindows := KLWV.windows, SavedJobs := KLPFWorker.jobs, SavedDir := KLWV.metrics_dir
	WasSuspended := A_IsSuspended
	Entry := Map("epoch", 77, "first_paint_done", true)
	try {
		KLWV.windows := Map("keystats", Entry)
		KLPFWorker.jobs := Map("keystats", "busy")
		KLWV.metrics_dir := A_Temp . "\ergopti_live_push_unused"
		Suspend(true)
		KL_Hook_LivePush()
		AssertFalse(Entry.Has("pending_ingest_mode"), "a paused live push must not schedule a metrics projection")
		Suspend(false)
		KL_Hook_LivePush()
		AssertEqual("manifest", Entry.Get("pending_ingest_mode", ""),
			"positive control: a running live push marks the window for a manifest projection")
	} finally {
		if A_IsSuspended != WasSuspended
			Suspend(WasSuspended)
		KLWV.windows := SavedWindows, KLPFWorker.jobs := SavedJobs, KLWV.metrics_dir := SavedDir
	}
}
Test("keystats hook: a paused live push schedules no projection (metrics-timers-bypass-pause)",
	_KLHTP_PausedLivePushMarksNoWindow)

; tests/unit/metrics/engine/view_edges/test_reset_retry.ahk

; ==============================================================================
; MODULE: Whole Read After a Reset Tests
; DESCRIPTION:
; The whole read a Reset asks for replaces what the page showed: when it fails, it is
; tried again like any other one, also when newer rows were read since the last whole
; read. The same holds for a refresh the page asks for.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

_VRR_Failed(Home) {
	Send(Entry, Text) => KLWV_OnWebMessage("apps", 1, Entry["webview"], {Source: "", TryGetWebMessageAsString: (*) => Text})
	for Message in ['{"action":"clear_cache","reset_id":3}', '{"action":"request_refresh"}'] {
		KLPFWorker.jobs := Map()
		; Its whole read answered for the first rows, and a live read showed newer ones
		Entry := Dashboard_Window(Home, "apps", 1, "first_paint_done", true, "full_build_done", A_Index = 1,
			"full_build_requested_revision", 1, "ingest_revision", 2)
		Dashboard_Timers(Home)
		Send(Entry, Message)
		Dashboard_Finish(Home, 1)
		AssertEqual("full_build " . -KLWV.FULL_BUILD_RETRY_MS, Dashboard_Timers(Home), Message)
		Home.Last.Call()
		AssertEqual(1, KLPFWorker.jobs.Has("apps"), "the history is read again")
	}
}
Test("Reset: a whole read that fails is tried again (reset-retry)", Dashboard_Run.Bind(_VRR_Failed))

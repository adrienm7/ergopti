; tests/unit/metrics/engine/journal_edges/test_window_doubt.ahk

; ==============================================================================
; MODULE: Window In Doubt Tests
; DESCRIPTION:
; The time still running in the window in front is added to a read only when
; everything was in order at the moment it was asked: a doubt that ends while the
; question is studied is still a doubt.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk
#Include %A_ScriptDir%/support/metrics/open_interval.ahk

; The list of the applications left out, asked once the window was captured: it puts
; what was in doubt back in order.
class _WDT_List extends Map {
	Act := 0
	Has(*) {
		(this.Act)()
		return false
	}
}

_WDT_Passing(Home) {
	Now := A_TickCount
	Doubts := [[Keystats, "initialized", false, true], [KLHook, "capture_stopping", true, false], [KLHook, "context_transition", {}, false], [KLHook, "context_stop", {}, false], [KLHook, "context_observations", [1], []]]
	for Entry in Doubts {
		OpenInterval_Settle(Home)
		List := _WDT_List(), List.Act := _WDT_Restore.Bind(Entry[1], Entry[2], Entry[4])
		MetricsFilters.disabled_apps := List
		AssertTrue(IsObject(KLPF_CaptureForegroundProjection(Home.Root)), "in order")
		Entry[1].%Entry[2]% := Entry[3]
		AssertEqual(0, KLPF_CaptureForegroundProjection(Home.Root), Entry[2])
	}
	OpenInterval_Settle(Home)
	List := _WDT_List(), List.Act := (*) => Suspend(false)
	MetricsFilters.disabled_apps := List
	Suspend(true)
	try AssertEqual(0, KLPF_CaptureForegroundProjection(Home.Root), "a pause that ends")
	finally Suspend(false)
	OpenInterval_Settle(Home)
	KLHook.app_entered_at := 1
	AssertEqual(1, KLPF_CaptureForegroundProjection(Home.Root).Wire["origin"], "a window opened as the computer started")
	for Name in ["é", "mutated"] {
		OpenInterval_Settle(Home)
		KLHook.prev_app := Name, MetricsFocusCache.state.process_name := Name
		AssertEqual(Name, KLPF_CaptureForegroundProjection(Home.Root).Wire["app"], "any name is a name")
	}
	for Name in ["é", "mutated"] {
		OpenInterval_Settle(Home)
		KLHook.prev_app := Name, MetricsFocusCache.state.process_name := Name
		AssertEqual(Name, KLPF_CaptureForegroundProjection(Home.Root).Wire["app"], "any name is a name")
	}
	for Name in ["é", "mutated"] {
		OpenInterval_Settle(Home)
		KLHook.prev_app := Name, MetricsFocusCache.state.process_name := Name
		AssertEqual(Name, KLPF_CaptureForegroundProjection(Home.Root).Wire["app"], "any name is a name")
	}
	for Name in ["é", "mutated"] {
		OpenInterval_Settle(Home)
		KLHook.prev_app := Name, MetricsFocusCache.state.process_name := Name
		AssertEqual(Name, KLPF_CaptureForegroundProjection(Home.Root).Wire["app"], "any name is a name")
	}
	for Name in ["é", "mutated"] {
		OpenInterval_Settle(Home)
		KLHook.prev_app := Name, MetricsFocusCache.state.process_name := Name
		AssertEqual(Name, KLPF_CaptureForegroundProjection(Home.Root).Wire["app"], "any name is a name")
	}
	; The same doubt when the read comes back
	OpenInterval_Settle(Home)
	Receipt := KLPF_CaptureForegroundProjection(Home.Root), Source := Receipt.Source
	Receipt.DefineProp("Source", {Get: (This) => (KLHook.capture_stopping := false, Source)})
	AssertEqual(1, KLPF_ForegroundProjectionSourceCurrent(Receipt))
	KLHook.capture_stopping := true
	AssertEqual(0, KLPF_ForegroundProjectionSourceCurrent(Receipt))
}
_WDT_Restore(Owner, Name, Value) {
	Owner.%Name% := Value
}
Test("Window in doubt: a doubt that ends meanwhile still counts (window-doubt-passing)", OpenInterval_Run.Bind(_WDT_Passing))

Test("Window in doubt: a ledger that cannot be described proves nothing (window-doubt-ledger)", ChildCases_Run.Bind("journal\window_doubt_body.ahk", 1))

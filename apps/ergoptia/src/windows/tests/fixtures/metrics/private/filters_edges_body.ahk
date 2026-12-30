; tests/fixtures/metrics/private/filters_edges_body.ahk

; ==============================================================================
; MODULE: Privacy Filter Edge Child
; DESCRIPTION:
; A window without a title asked first, a reader whose clock breaks, a list that
; is no longer shown, a title that is scanned once, the watch of the front window under a dry run, and a caller
; whose first moments nothing may interrupt.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include filters_doubles.ahk

Case_NoTitle() {
	MetricsFocusCache.state := _MF_NormalizeFocusProbe(Front("app.exe", ""), 1000)
	Same(false, MF_ShouldFilter(), "the first question of a process")
	for Name in ["", "app.exe"] {
		Same(false, MF_ShouldFilterFor(Name, ""))
		MetricsFocusCache.state := {valid: true, process_name: Name, title: "", class: ""}
		Same(false, MF_ShouldFilter())
	}
}

Case_BrokenClock() {
	Ticks := [2000, "late"], Message := ""
	try _MF_RefreshFocusNonCritical(true, (*) => Front(), () => Ticks.RemoveAt(1))
	catch TypeError as Err
		Message := Err.Message
	Same("Focus refresh clock must return a number timed Metrics.FocusRefresh 44 ", Message . " " . Calls())
	Same("app.exe", MetricsFocusCache.state.process_name)
}

Case_StaleList() {
	Child.answers["claim"] := false
	Same(false, _MF_BuildDisabledAppsPlan(["a.exe"], Map("name", "list")))
	Same("claim list 0", Calls())
}

; A start whose timer was refused after another stop took its place.
Case_StartReplaced() {
	Child.answers["hook"] := 0, Child.answers["callback"] := 500
	Child.answers["timer"] := (*) => (MetricsFocusCache.timer_fn := 0, Refuse())
	Same(false, MF_StartFocusRefresh())
	Same("1 0 31 20", MetricsFocusCache.running . " " . MetricsFocusCache.timer_fn . " " . MetricsFocusCache.lifecycle_generation . " "
		. MetricsFocusCache.refresh_generation)
}

Case_DryRun() {
	global _AHK_DRY_RUN := true
	Child.answers["callback"] := 500, Child.answers["hook"] := 600
	try {
		Same(false, _MF_StartFocusWinEvents())
		Same("", Calls())
		Same(true, _MF_StartFocusWinEvents(true))
		Same("callback _MF_FocusWinEvent F 7, hook 3 500", Calls())
	} finally _AHK_DRY_RUN := unset
}

; Every event of a window asks: its title is looked through the first time only.
Case_ScannedOnce() {
	global MF_PRIVATE_TITLE_PATTERNS
	Scans := 0
	Counted(This, Count) {
		Scans += 1
		return ["i)Secret"].__Enum(Count)
	}
	Shipped := MF_PRIVATE_TITLE_PATTERNS, MF_PRIVATE_TITLE_PATTERNS := {__Enum: Counted}
	try {
		for Title, Private in Map("A letter", false, "A secret", true) {
			MetricsFocusCache.state := _MF_NormalizeFocusProbe(Front("app.exe", Title), 1000)
			Same(Private, MF_ShouldFilter())
			Same(Private, MF_ShouldFilter())
			Same(A_Index, Scans, Title)
		}
	} finally MF_PRIVATE_TITLE_PATTERNS := Shipped
}

; AutoHotkey lets nothing interrupt the first moments of a thread.
Case_FirstMoments() {
	static APP_MESSAGE := 0x8001
	Seen := [], Interrupted := false, Done := false
	Interrupt(*) {
		Interrupted := true
	}
	Clock() {
		PostMessage(APP_MESSAGE, 0, 0, , A_ScriptHwnd)
		Sleep(-1)
		Seen.Push(Interrupted)
		return 2000
	}
	Caller() {
		try MF_RefreshFocus(true, (*) => Front(), Clock)
		finally Done := true
	}
	OnMessage(APP_MESSAGE, Interrupt)
	Thread("Interrupt", 5000)
	SetTimer(Caller, -1)
	while !Done
		Sleep(-1)
	Thread("Interrupt", 17)
	Same(false, Seen[1], "nothing runs before the request has its number")
}

Child_RunCases(Reset, Case_NoTitle, Case_BrokenClock, Case_StaleList, Case_StartReplaced, Case_DryRun, Case_ScannedOnce,
	Case_FirstMoments)

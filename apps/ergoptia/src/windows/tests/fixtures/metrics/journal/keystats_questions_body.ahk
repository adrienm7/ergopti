; tests/fixtures/metrics/journal/keystats_questions_body.ahk

; ==============================================================================
; MODULE: Journal Question Cases
; DESCRIPTION:
; What the journal asks before it writes a row, in a process whose privacy filter
; records each question: the window a row names is judged, a row that names none
; asks nothing, and a paused driver asks nothing at all.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/keystats.ahk

MF_ShouldFilter() => Called("front") == "private"
MF_ShouldFilterFor(App, Title) => Called("asked", "<" . App . ">", "<" . Title . ">") == "private"
WallClockTimestamp(Separator) => "now"
BootClockWallMs() => 5
BootClockCpuMs() => Child.answers["cpu"]
HotPath_RecordLatency(Args*) => 0

Reset() {
	Keystats.initialized := true, Keystats._pending_entries := [], Keystats.next_event_id := 1, Keystats.health_privacy_hits := 0
}

; What a row had the filter asked, then what the journal answered.
Asked(Fields*) {
	Row := Map(Fields*)
	Said := KL_AppendLog(Row)
	return Calls() . " " . Said
}

; Before a journal is read, nothing is known to wait for a cleaning.
Case_NothingToClean() {
	Same("", Keystats.ledger_purge)
}

Case_NamedWindow() {
	Same("front, asked <a.exe> <> 1", Asked("type", "app_switch", "prev_app", "a.exe", "prev_title", "Letter"), "a title is not judged with an application")
	Same("front, asked <a.exe> <> 1", Asked("type", "window_switch", "app", "a.exe"))
	Same("front, asked <> <Letter> 1", Asked("type", "window_switch", "prev_title", "Letter"))
	Same("front, asked <a.exe> <> 1", Asked("type", "typing", "app", "a.exe"))
	Same("front, asked <> <Letter> 1", Asked("type", "typing", "title", "Letter"))
}

Case_NoWindow() {
	Same("front 1", Asked("type", "app_switch"))
	Same("front 1", Asked("type", "window_switch"))
	Same("front 1", Asked("type", "typing"))
}

; A pause comes first: the row waits, and no refusal is counted against privacy.
Case_Paused() {
	Child.answers["front"] := "private"
	Later := "stale"
	Said := Suspended(() => KL_AppendLog(Map("type", "typing", "app", "a.exe"), &Later))
	Same("0 1 0 ", Said . " " . Later . " " . Keystats.health_privacy_hits . " " . Calls())
	Said := KL_AppendLog(Map("type", "typing", "app", "a.exe"), &Later)
	Same("0 0 1 front", Said . " " . Later . " " . Keystats.health_privacy_hits . " " . Calls(), "a refusal is counted")
}

; An application left without a title is judged on its name alone, and refused when nothing can judge it.
Case_LeftApplication() {
	Same("1 asked <a.exe> <>, front, asked <a.exe> <>", KL_LogAppSwitch("a.exe", "b.exe") . " " . Calls())
	Child.answers["asked"] := (*) => Broken_()
	Written := Keystats._pending_entries.Length
	Same(false, KL_LogAppSwitch("a.exe", "b.exe", 0, "Letter"))
	Same("0 1", Keystats._pending_entries.Length - Written . " " . Keystats.health_privacy_hits)
	Same("warn Keystats Outgoing app-switch privacy could not be classified: no answer.", Logs())
}
Broken_() {
	throw Error("no answer")
}

; A processor time of zero is a measure; only a refused one is unknown.
Case_ProcessorTime() {
	for Row in [[0, 0, "0.000"], [3, 0, "3.000"], [-1, 0, "unknown"], [3, -1, "unknown"]] {
		Child.answers["cpu"] := Row[1]
		_KL_StopTimingMark("hook", {Wall: 1, Cpu: Row[2]})
		Same("info Keystats Shutdown stage 'hook': wall=4.000 ms, process_cpu=" . Row[3] . " ms.", Logs())
	}
}

Child_RunCases(Reset, Case_NothingToClean, Case_NamedWindow, Case_NoWindow, Case_Paused, Case_LeftApplication, Case_ProcessorTime)

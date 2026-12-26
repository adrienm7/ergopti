; tests/fixtures/metrics/journal/keystats_alone_body.ahk

; ==============================================================================
; MODULE: Lone Journal Cases
; DESCRIPTION:
; The journal in a process that loads neither the application categories nor the
; expansion counters: it writes its rows all the same.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/keystats.ahk

MF_ShouldFilter() => Child.answers.Get("private", false)
MF_ShouldFilterFor(App, Title) => Called("asked", App, Title) == "private"
WallClockTimestamp(Separator) => "now"

Reset() {
	Keystats.initialized := true, Keystats._pending_entries := [], Keystats.next_event_id := 1, Keystats.health_privacy_hits := 0
}

Case_Category() {
	Keystats.buffer_events := [["a", 100, Map()]], Keystats.buffer_text := "a"
	Same(true, KL_FlushBuffer())
	Row := Keystats._pending_entries[1]
	Same("a unknown Unknown", Row["text"] . " " . Row["app_category"] . " " . Row["app"])
}

Case_Marks() {
	Owner := KL_MarkSynthetic("llm")
	Same("1 llm", Keystats.synth_active . " " . Keystats.synth_type)
	Same(true, KL_ClearSynthetic(Owner))
	Same(false, KL_ClearSynthetic(Owner))
}

Child_RunCases(Reset, Case_Category, Case_Marks)

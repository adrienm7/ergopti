; tests/fixtures/metrics/journal/hotstring_row_body.ahk

; ==============================================================================
; MODULE: Expansion Row Cases
; DESCRIPTION:
; The row an expansion writes after the text typed before it: once, in its order,
; with private text hidden everywhere, and kept for later when the pause wins.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk
#Include ../../../../metrics/engine/journal/hotstring_log.ahk

HotstringCategoryLogName(Category) => "<" . Category . ">"
KL_Roi_OnHotstring(Args*) => Called("roi", Args*)
WPMWidget_Retract(Args*) => Called("erased", Args*)

; What the journal holds: "text" of a typed row, or the fields of an expansion.
Rows() {
	Text := ""
	for Row in Keystats._pending_entries
		Text .= Row["type"] == "typing" ? "[" . Row["text"] . "] " : Row["type"] . " " . Row["app"] . " " . Row["trigger"] . ">"
			. Row["replacement"] . " " . Row["h_type"] . " " . Row["net_saved_chars"] . " " . Row["tag"] . " "
	return RTrim(Text)
}

Typed(Text) {
	Keystats.buffer_events.Push([Text, 100, Map()]), Keystats.buffer_text .= Text
}





; =======================
; =======================
; ======= 1/ Rows =======
; =======================
; =======================

Case_Row() {
	Typed("ab")
	Same(true, KL_LogHotstring("btw", "by the way", , "mail.exe", "personal", "work"))
	Same("[ab] hotstring mail.exe btw>by the way " . KL_HotstringFamily("personal") . " 7 <hotstring>by the way</hotstring>", Rows())
	Same("debug KL_LogHotstring: trigger='btw' cat='<personal>' sec='work' init=1", Child.logs[1])
	Pushes := ""
	loop 10
		Pushes .= ", speed 1 0 0 personal work"
	Same("roi btw 7 0, erased 3" . Pushes, Calls(), "one produced character is one sample")
	Same(true, A_TickCount - Keystats.last_flush_time < 5000 && Keystats.last_flush_time > 0)
}

Case_Defaults() {
	Keystats.last_flush_time := 5
	Same(true, KL_LogHotstring("abc", "a"))
	Same("hotstring editor.exe abc>a " . KL_HotstringFamily("unknown") . " -2 <hotstring>a</hotstring>", Rows())
	Same("debug KL_LogHotstring: trigger='abc' cat='<>' sec='' init=1", Child.logs[1])
	Same("roi abc -2 0, erased 3, speed 1 0 0  ", Calls())
	Same(true, Keystats.last_flush_time > 5, "an expansion ends the pause before the next row")
	Same(true, KL_LogHotstring("abc", "a", "dictionary"))
	Same(KL_HotstringFamily("dictionary"), Keystats._pending_entries[2]["h_type"])
	Same(false, KL_HotstringFamily("unknown") == KL_HotstringFamily("personal"), "the two families differ")
}

Case_Private() {
	Same(true, KL_LogHotstring("@iban", "FR761234", , , "personal", "money", true))
	Same("hotstring editor.exe *****>******** " . KL_HotstringFamily("personal") . " 3 <hotstring>********</hotstring>", Rows())
	Same("debug KL_LogHotstring: private mapping cat='<personal>' sec='money' init=1 (trigger withheld).", Child.logs[1])
	Same(1, Child.logs.Length)
	Same(1, InStr(Calls(), "roi ***** 3 1, erased 5, speed 1 0 0 personal money"))
}

Case_Closed() {
	Keystats.initialized := false
	Same(true, KL_LogHotstring("btw", "by the way"), "metrics are off: the expansion is done with")
	Same(true, KL_LogHotstring("btw", "by the way", , , , , true))
	Same("debug KL_LogHotstring: trigger='btw' cat='<>' sec='' init=0", Child.logs[1])
	Same("debug KL_LogHotstring: private mapping cat='<>' sec='' init=0 (trigger withheld).", Child.logs[2])
	Same(" ", Rows() . " " . Calls())
}





; ========================
; ========================
; ======= 2/ Later =======
; ========================
; ========================

Case_Paused() {
	Typed("ab")
	Suspend(true)
	try {
		Same(false, KL_LogHotstring("btw", "by the way"))
		Same("ab 0", Keystats.buffer_text . " " . Child.logs.Length, "nothing is touched")
		Keystats._shutting_down := true
		Same(true, KL_LogHotstring("btw", "by the way"))
	} finally Suspend(false)
	Same(1, InStr(Rows(), "[ab] hotstring editor.exe btw>by the way"))
	Same("", Calls(), "the counters of the session stay still while it is paused")
	Same(true, Keystats.last_flush_time > 0)
}

Case_Busy() {
	Keystats._flush_in_progress := true, Typed("ab")
	Same(false, KL_LogHotstring("btw", "by the way"), "the text before it is still being written")
	Same(false, KL_LogHotstring("btw", "by the way", , , , , , () => true))
	Same("", Rows() . Calls())
	Keystats._flush_in_progress := false
	Same(true, KL_LogHotstring("btw", "by the way", , , , , , () => true))
	Same(1, InStr(Rows(), "[ab] hotstring"))
}

; An owner revoked at each of its questions, and what is left of the expansion.
Case_Revoked() {
	; Asked first; by the flush three times; before the row; by the row; after it
	Results := ""
	loop 9 {
		Last := A_Index, Asked := 0
		Keystats._pending_entries := [], Keystats._retry_snapshots := [], Keystats.buffer_events := [], Keystats.buffer_text := ""
		Calls(), Typed("ab")
		Done := KL_LogHotstring("btw", "x", , , , , , () => ++Asked < Last)
		Kept := Keystats.buffer_text != "" || Keystats._retry_snapshots.Length ? "kept" : ""
		Results .= Done . (InStr(Rows(), "[ab]") ? "t" : Kept) . (InStr(Rows(), "hotstring") ? "h" : "") . (Calls("roi") != "" ? "c" : "") . " "
	}
	Same("0kept 0kept 0kept 0kept 0t 0t 1th 1thc 1thc ", Results)
}

Case_PausedMeanwhile() {
	Typed("ab")
	Asked := 0
	; The pause arrives while the text before it is being written
	Guard := () => (++Asked == 4 ? Suspend(true) : 0, true)
	try Same(false, KL_LogHotstring("btw", "x", , , , , , Guard))
	finally Suspend(false)
	Same("", Calls("roi"))
}

Case_Dropped() {
	MetricsFilters.disabled_apps := Map("bank.exe", true)
	Same(true, KL_LogHotstring("btw", "by the way", , "bank.exe"), "a refused row is done with, not kept")
	Same("0", Keystats.last_flush_time)
	Same("", Rows() . Calls(), "and moves no counter")
}

Child_Main([Case_Row, Case_Defaults, Case_Private, Case_Closed, Case_Paused, Case_Busy, Case_Revoked, Case_PausedMeanwhile, Case_Dropped])
ExitApp(0)

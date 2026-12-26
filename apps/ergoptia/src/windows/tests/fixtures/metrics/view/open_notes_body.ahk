; tests/fixtures/metrics/view/open_notes_body.ahk

; ==============================================================================
; MODULE: Dashboard Opening Note Cases
; DESCRIPTION:
; What the driver notes while a dashboard opens, so that a slow or blocked opening
; can be read from its log: every step in order, and the time to two decimals.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include open_doubles.ahk

; The noted lines of a level, without the timing of each stage.
Notes_At(Level) {
	Text := ""
	for Line in Child.logs
		if InStr(Line, Level . " ") == 1 && !InStr(Line, " stage '")
			Text .= (Text == "" ? "" : "|") . SubStr(Line, StrLen(Level . " Keystats ") + 1)
	return Text
}

Case_Steps() {
	Same(true, KLWV_Open("typing", "C:\m\"))
	Same("KLWV_Open: dashboard=typing begin.|KLWV_Open: centered dashboard work=1000x760 window=720x601.|KLWV_Open: creating WebView2 controller.|"
		. "KLWV_Open: WebView2 controller created.|KLWV_Open: i18n seed prepared for locale=fr.|KLWV_Open: navigating dashboard=typing.", Notes_At("debug"))
	Child.logs := []
	KLWV.opening["apps"] := true
	Same(true, KLWV_Open("apps", "C:\m\"))
	Same("Dashboard apps opening already in progress.", Notes_At("debug"))
}

Case_Times() {
	KLWV_Open("apps", "C:\m\")
	Lines := StrSplit(Notes_At("info"), "|")
	Same(2, Lines.Length)
	for Pattern in ["^Dashboard apps host shown in \d+\.\d\d ms \(reused=0\)\.$", "^Dashboard apps controller prepared in \d+\.\d\d ms \(reused=0\)\.$"]
		Same(1, RegExMatch(Lines[A_Index], Pattern), Lines[A_Index])
}

Child_RunCases(Reset, Case_Steps, Case_Times)

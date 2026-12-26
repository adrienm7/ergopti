; tests/fixtures/metrics/journal/window_time.ahk

; ==============================================================================
; MODULE: Window Time Helpers
; DESCRIPTION:
; Puts a window in front with a known start, and shows the rows its end wrote.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk

; A window in front for this many milliseconds, projected already.
Front(App := "editor.exe", Title := "Letter", AppMs := 5000, TitleMs := 3000) {
	Now := A_TickCount
	KLHook.prev_app := App, KLHook.prev_title := Title
	KLHook.app_entered_at := Now - AppMs, KLHook.title_entered_at := Now - TitleMs
	Keystats.session_app := App, Keystats.session_title := Title
	KLHook.context_at := Now - 1
}

; The written rows: what changed and how long before the projection it had begun.
Rows(From := 1) {
	Text := ""
	for Row in Keystats._pending_entries {
		if A_Index < From
			continue
		if Row["type"] == "typing"
			Text .= "[" . Row["text"] . " in " . Row["app"] . "/" . Row["title"] . "] "
		else if Row["type"] == "app_switch"
			Text .= Row["prev_app"] . ">" . Row["next_app"] . " " . Row["duration_ms"] . " "
		else if Row["type"] == "window_switch"
			Text .= Row["app"] . ":" . Row["prev_title"] . ">" . Row["next_title"] . " " . Row["duration_ms"] . " "
		else
			Text .= Row["type"] . " "
	}
	return RTrim(Text)
}

; The window the next key will be recorded under, and whether both clocks start now.
Now_() => Keystats.session_app . "/" . Keystats.session_title . " " . KLHook.prev_app . "/" . KLHook.prev_title . " "
	. (KLHook.app_entered_at = KLHook.context_at) . (KLHook.title_entered_at = KLHook.context_at)

Type_(Text, Delay := 100) {
	Keystats.buffer_events.Push([Text, Delay, Map()]), Keystats.buffer_text .= Text
}

Broken_() {
	throw Error("no answer")
}

; When both open intervals began.
Clocks() => KLHook.app_entered_at . " " . KLHook.title_entered_at

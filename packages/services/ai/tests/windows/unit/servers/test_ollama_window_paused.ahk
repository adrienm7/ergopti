; tests/unit/ai/servers/test_ollama_window_paused.ahk

; ==============================================================================
; MODULE: Download Window During A Pause
; DESCRIPTION:
; A pause stops the typing, not an update the user asked for: its progress window
; keeps its percentage and its Cancel. The downloads of the AI stop at a pause, so
; their window waits with them. A private child replaces the window, the browser
; and the timers by recording stand-ins; nothing is shown.
; ==============================================================================

#Requires AutoHotkey v2.0

for _LOWZ_Row in [["percentage", "an update keeps its percentage"], ["opened", "an update that starts shows itself"],
	["cancel", "an update keeps its Cancel"], ["reading", "a page being served is not held"],
	["others", "the downloads of the AI wait"]]
	Test("download window during a pause: " . _LOWZ_Row[2] . " (update-window-pause)",
		_LOCH_Verdict.Bind(_LOWZ_Row[1], "OllamaWV_FlushQueue", "ollama_window_paused_body.ahk",
			"#Include " . _DriverDir . "\_generated\identifiers.ahk`n"))

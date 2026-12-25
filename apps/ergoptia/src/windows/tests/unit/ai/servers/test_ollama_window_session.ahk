; tests/unit/ai/servers/test_ollama_window_session.ahk

; ==============================================================================
; MODULE: Ollama Download Window Session
; DESCRIPTION:
; The download window from its opening to its close: what is created and in
; which order, one script a timer turn, what a pause or a close keeps, and
; which page messages are believed. A private child replaces the window, the
; browser and the timers by recording stand-ins; nothing is shown.
; ==============================================================================

#Requires AutoHotkey v2.0

for _LOWP_Row in [["open", "opens its window, browser and page in order"], ["again", "keeps an open window"],
	["refused", "leaves nothing behind when it cannot open"], ["reopened", "retires the replaced page first"],
	["alive", "tells whether its window is there"], ["closed", "closes the page before its browser and profile"],
	["commands", "hands each command to the page"], ["done", "closes itself after a success only"],
	["locales", "gives the page its words"], ["fifo", "delivers one script a timer turn, in order"],
	["paused", "delivers nothing during a pause"], ["nested", "never delivers one script inside another"],
	["timer", "keeps a script whose timer was refused"], ["owner", "refuses a ready page without its delivery owner"],
	["flush-paused", "remembers a page that became ready during a pause"], ["flush-stale", "ignores another window's readiness"],
	["flush-interrupted", "keeps what changed while its words were read"], ["place", "keeps its gap from the edges at every scale"],
	["released", "releases what it replaced last"], ["fenced", "keeps a script whose page changed as it was taken"],
	["committed", "changes the page's state in one piece"], ["messages", "obeys the page's buttons"],
	["message-refused", "ignores a page that changed meanwhile"], ["presenter", "shows an update in its own window only"]]
	Test("Ollama download window: " . _LOWP_Row[2] . " (ollama-window-session)",
		_LOCH_Verdict.Bind(_LOWP_Row[1], "OllamaWV_FlushQueue", "ollama_window_session_body.ahk",
			"#Include " . _DriverDir . "\_generated\identifiers.ahk`n"))

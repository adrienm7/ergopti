; tests/support/core/process_residue.ahk

; ==============================================================================
; MODULE: Process Residue
; DESCRIPTION:
; Names what the driver holds for the whole process and a later test refuses to
; share or reads as its own: the configuration write leases, the error window, the
; pending timers, the AI requests and the interface language. The suite compares
; them before and after each test (test_framework.ahk), so the test that leaves one
; behind is red itself, in every order.
;
; What nobody owns is simply put back before each test: an expansion the next
; Backspace would undo, the time of the last key, the application in front, the
; one the metrics time.
; ==============================================================================

#Requires AutoHotkey v2.0

; @returns {Map} label -> true for each owner held now.
ProcessResidueHeld() {
	global _ED_Busy, _ED_PendingRecord, _TIMER_ADAPTER_REGISTRY, _I18nLocale, _I18nCache, _I18nCacheLoaded
	global _LLM_Remote_Async
	static MIN_CATALOGUE := 1000
	Held := Map()
	for Key, _ in _ConfigWriteLeaseState().owners
		Held["configuration writer of " . Key] := true
	if _ConfigWriteTerminalIsActive()
		Held["terminal configuration barrier"] := true
	if FileReadActivityBusy()
		Held["file read"] := true
	if _ED_Busy
		Held["error window"] := true
	if _ED_PendingRecord is Map
		Held["pending error window"] := true
	for Id, Handle in _TIMER_ADAPTER_REGISTRY
		Held["timer " . Id . ", " . Handle["Kind"] . " " . Abs(Handle["Interval"]) . " ms"] := true
	if _LLM_Remote_Async.Count
		Held["AI request in flight"] := true
	Held["interface language " . _I18nLocale] := true
	; A test's own few entries: every other text would be read as its raw key.
	if _I18nCacheLoaded && _I18nCache.Count < MIN_CATALOGUE
		Held["partial translations"] := true
	return Held
}

; Gives a test the state the first one had, whatever ran before it.
ProcessStatePutBack() {
	global HSE_Undoable, _PrefixIdleForgotten, _PrefixLastKeyTick
	HSE_Undoable := ""
	_PrefixIdleForgotten := 0
	; The key of an earlier test would read as a pause, which starts a new word.
	_PrefixLastKeyTick := ""
	_Stub_ResetOutputHost()
	KLHook.prev_app := "", KLHook.prev_title := ""
	KLHook.app_entered_at := 0, KLHook.title_entered_at := 0
}

; tests/unit/ai/ui_mutation/settings/test_g2kill_persist.ahk

; ==============================================================================
; MODULE: AI Menu Persistence Mutation Tests: Edge Values
; DESCRIPTION:
; Text the cache may hold where a list or a number is expected, a negative zero
; temperature, and the refusal of validation modifiers that cannot be split.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Cached Values =======
; ================================
; ================================

_G2KP_PlainTextList() {
	_Persist_Same(["mutated"], _LLM_Menu_CoerceIniArray("mutated"), "a plain word is a list of one")
	_Persist_Same([], _LLM_Menu_CoerceIniArray(""), "empty text is an empty list")
}
Test("[g2kill-persist] any plain word becomes a one-item list", _G2KP_PlainTextList)

_G2KP_CachedText() {
	_Persist_AssertCache(Map("llm", Map("ollama_port", "12001")), Map("ollama_port", 12001), [])
	_Persist_AssertCache(Map("llm.trigger", Map("disabled_apps", "Slack.exe")),
		Map("disabled_apps", ["slack.exe"]), [])
}
Test("[g2kill-persist] a port and an application list cached as text are restored", _G2KP_CachedText)

; TOML accepts -0.0, and it names the temperature zero.
_G2KP_NegativeZeroTemperature() {
	Source := _Persist_Source()
	Source["llm"]["generation"]["temperature"] := -0.0
	Expected := _Persist_ExpectedOpts()
	Expected["temperature"] := "0.00"
	_Persist_AssertBuild(Expected, [], unset, Source)
}
Test("[g2kill-persist] a negative zero temperature is restored as zero", _G2KP_NegativeZeroTemperature)





; ===============================
; ===============================
; ======= 2/ Sync Refusal =======
; ===============================
; ===============================

; The splitter is made to fail on the already validated modifiers: nothing may
; reach the Features tree, and the refusal is reported.
_G2KP_UnsplittableModifiers() {
	Target := _Persist_Skeleton(), Results := []
	Scope := _APDL_SetPort(_LLM_Menu_ModifiersStringToArray, (This, Text) => false)
	try Lines := _Persist_Logs(_Persist_Sync.Bind(Target, _Persist_SyncMenu(), Results))
	finally _APDL_RestorePort(Scope)
	AssertEqual(false, Results[1])
	_Persist_Same(_Persist_Skeleton(), Target, "no leaf is written")
	_Persist_Same(["[ERROR] [LLM] Refusing to sync invalid validation modifiers into Features."], Lines)
}
Test("[g2kill-persist] modifiers that cannot be split refuse the whole sync", _G2KP_UnsplittableModifiers)

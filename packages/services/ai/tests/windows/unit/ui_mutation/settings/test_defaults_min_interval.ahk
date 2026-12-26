; tests/unit/ai/ui_mutation/settings/test_defaults_min_interval.ahk

; ==============================================================================
; MODULE: Shared minimum request interval
; DESCRIPTION:
; The loader left llm_min_request_interval_ms out of its number keys, so the
; shared value was ignored and the menu's reset row had no default to show.
; ==============================================================================

#Requires AutoHotkey v2.0

_DFMI_SharedIntervalIsLoaded() {
	global LLM_Defaults
	HadShared := IsSet(LLM_Defaults)
	if HadShared
		Saved := LLM_Defaults
	try {
		LLM_Defaults_Load()
		Raw := FileRead(LLM_GetSharedPath("defaults.json"), "UTF-8")
		Assert(RegExMatch(Raw, '"llm_min_request_interval_ms"\s*:\s*(\d+)', &Declared) > 0,
			"the shared file declares the interval")
		AssertEqual(Number(Declared[1]), _LLM_DefaultFor("llm_min_request_interval_ms"),
			"the menu resets to the shared interval")
	} finally
		LLM_Defaults := HadShared ? Saved : unset
}

Test("LLM defaults: the shared minimum request interval is loaded", _DFMI_SharedIntervalIsLoaded)

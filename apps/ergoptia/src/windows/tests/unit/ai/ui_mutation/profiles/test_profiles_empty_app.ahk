; tests/unit/ai/ui_mutation/test_profiles_empty_app.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: empty application name
; DESCRIPTION:
; The per-application profile overrides refuse an empty application name in both
; directions, as the shared rule of app_profile_overrides.lua does.
;
; ROOT CAUSE:
; The Windows codec accepted a name equal to its normalised form, and the empty
; name normalises to the empty string, so it passed as "already normalised".
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Both Directions =======
; ==================================
; ==================================

_ProfilesEmptyApp_WriteRefused() {
	AssertEqual(false, _LLM_Menu_SerializeAppProfileOverrides(Map("", "raw")),
		"an empty application name is never written")
	AssertEqual(false, _LLM_Menu_SerializeAppProfileOverrides(Map("slack", "raw", "", "basic")),
		"one empty name refuses the whole map")
}
Test("app profile overrides: an empty application name is not written", _ProfilesEmptyApp_WriteRefused)

_ProfilesEmptyApp_ReadRefused() {
	Alone := "v1:" . CryptoBase64EncodeUtf8('[{"app":"","profile":"raw"}]')
	Mixed := "v1:" . CryptoBase64EncodeUtf8(
		'[{"app":"slack","profile":"raw"},{"app":"","profile":"basic"}]')
	AssertEqual(false, _LLM_Menu_DeserializeAppProfileOverrides(Alone),
		"a stored empty name is refused")
	AssertEqual(false, _LLM_Menu_DeserializeAppProfileOverrides(Mixed),
		"a damaged map is refused whole, never half-read")
}
Test("app profile overrides: a stored empty application name is refused", _ProfilesEmptyApp_ReadRefused)

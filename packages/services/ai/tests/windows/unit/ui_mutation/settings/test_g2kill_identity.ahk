; tests/unit/ai/ui_mutation/settings/test_g2kill_identity.ahk

; ==============================================================================
; MODULE: AI Hotkey Identity Mutation Tests: Defaults And Refusals
; DESCRIPTION:
; A plan entry missing a field, a spec read as any other text, and the refusal of
; a modifier spelling that the validator admits but the translator does not.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Plan Entries =======
; ===============================
; ===============================

; "mutated" is an ordinary key name to the parser and to a resolver that accepts
; every key, so an entry built for it shows what an absent field is read as.
_G2KI_EntryFieldsAreRequired() {
	Parsed := _LLM_Menu_ParseHotkeyNativeSpec("mutated")
	AssertTrue(Parsed is Map, "an ordinary word is a key")
	AssertEqual("mutated", Parsed["key"])
	Entry := _HKM_ValidEntry("mutated", _HKM_PermissiveKey)
	for Field in ["spec", "native_spec", "native_id"] {
		Missing := Entry.Clone()
		Missing.Delete(Field)
		AssertEqual(false, _LLM_Menu_PlanEntryDescriptorIsValid(Missing),
			"an entry without " . Field . " is never completed by a default")
	}
}
Test("[g2kill-identity] an absent entry field never stands for a value", _G2KI_EntryFieldsAreRequired)





; ====================================
; ====================================
; ======= 2/ Modifier Prefixes =======
; ====================================
; ====================================

; The validator is made to admit every spelling: the prefix builder must still
; refuse the one the translator cannot express, on either setting alone.
_G2KI_UntranslatedModifiersAreRefused() {
	Scope := _APDL_SetPort(LLM_Menu_IsValidModifierString, (This, Raw) => true)
	try {
		_HKM_AssertPrefixes(Map("nav_modifiers", "crtl", "val_modifiers", "ctrl"), false, , 1)
		_HKM_AssertPrefixes(Map("nav_modifiers", "ctrl", "val_modifiers", "crtl"), false, , 1)
		_HKM_AssertPrefixes(Map("nav_modifiers", "crtl", "val_modifiers", "shfit"), false, , 2)
		_HKM_AssertPrefixes(Map("nav_modifiers", "ctrl", "val_modifiers", "shift"), "^", "+")
	} finally _APDL_RestorePort(Scope)
}
Test("[g2kill-identity] a modifier without a native prefix refuses both prefixes",
	_G2KI_UntranslatedModifiersAreRefused)

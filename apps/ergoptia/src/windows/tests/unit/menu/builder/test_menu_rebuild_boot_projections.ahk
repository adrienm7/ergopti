; tests/unit/menu/builder/test_menu_rebuild_boot_projections.ahk

; ==============================================================================
; MODULE: Boot Projections Before the AI Menu Exists
; DESCRIPTION:
; The boot asks whether the AI submenu needs its deferred population before the
; AI module created its handle: no handle at all needs it, without an error. An
; api backend whose switch was never stored is off, and arms nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMRBBP_NoHandleYet() {
	global _LLM_Menu_Handle
	Saved := IsSet(_LLM_Menu_Handle) ? _LLM_Menu_Handle : unset
	try {
		_LLM_Menu_Handle := unset
		AssertTrue(_TrayRootBootIaPopulationNeeded(), "a handle not created yet needs the population")
	} finally _LLM_Menu_Handle := IsSet(Saved) ? Saved : unset
}
Test("tray root: an AI handle not created yet needs its population", _TMRBBP_NoHandleYet)

_TMRBBP_ApiWithoutSwitch() {
	global _LLM_Menu
	Saved := IsSet(_LLM_Menu) ? _LLM_Menu : unset
	try {
		_LLM_Menu := Map("backend", "api")
		AssertFalse(_TrayRootApiBootProjectionNeeded(), "an api backend never switched on arms nothing")
	} finally _LLM_Menu := IsSet(Saved) ? Saved : unset
}
Test("tray root: an api backend whose switch was never stored arms nothing", _TMRBBP_ApiWithoutSwitch)

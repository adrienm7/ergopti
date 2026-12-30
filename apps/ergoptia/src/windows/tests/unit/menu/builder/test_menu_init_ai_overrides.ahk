; tests/unit/menu/builder/test_menu_init_ai_overrides.ahk

; ==============================================================================
; MODULE: AI profiles per application at boot
; DESCRIPTION:
; What the boot hands the AI menu from the saved configuration. The isolated AI
; persistence runner does not load the menu builder, so this test stays out of
; the files it runs.
; ==============================================================================

#Requires AutoHotkey v2.0

; The next full save writes what the boot gave the menu, so an override the boot
; leaves behind is erased from the file.
Test_LLM_Persist_BootHandsTheSavedOverridesToTheMenu() {
	global _IniCache, _LLM_Menu_Loaded, _LLM_Menu_InTray
	; The boot sets these; a run of this file alone may reach it first.
	SavedCache := IsSet(_IniCache) ? _IniCache : unset
	SavedLoaded := IsSet(_LLM_Menu_Loaded) ? _LLM_Menu_Loaded : unset
	SavedInTray := IsSet(_LLM_Menu_InTray) ? _LLM_Menu_InTray : unset
	Received := []
	LLM_Menu_Init.DefineProp("Call", {Call: (_, Opts, *) => Received.Push(Opts)})
	try {
		_LLM_Menu_Loaded := false
		_IniCache := Map("llm", Map("app_profile_overrides",
			_LLM_Menu_SerializeAppProfileOverrides(Map("editor", "advanced"))))
		_MI_StageLlm()
		AssertEqual(1, Received.Length, "the boot starts the AI menu once")
		AssertTrue(Received[1].Has("app_profile_overrides"), "the saved overrides reach the menu")
		AssertEqual("advanced", Received[1]["app_profile_overrides"]["editor"])
	} finally {
		LLM_Menu_Init.DeleteProp("Call")
		_IniCache := IsSet(SavedCache) ? SavedCache : unset
		_LLM_Menu_Loaded := IsSet(SavedLoaded) ? SavedLoaded : unset
		_LLM_Menu_InTray := IsSet(SavedInTray) ? SavedInTray : unset
	}
}
Test("LLM persist: the boot hands the saved app overrides to the menu (AHK-019)",
	Test_LLM_Persist_BootHandsTheSavedOverridesToTheMenu)

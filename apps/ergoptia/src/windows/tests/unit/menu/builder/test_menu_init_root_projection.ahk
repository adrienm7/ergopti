; tests/unit/menu/builder/test_menu_init_root_projection.ahk

; ==============================================================================
; MODULE: Full Root Projection of initMenu
; DESCRIPTION:
; A full pass of initMenu stages the feature rows the boot shell leaves out,
; and a caller's AI submenu becomes the AI row of that root only while it is
; the live one; any other child is refused with the reason the log reads.
;
; FEATURES & RATIONALE:
; 1. The ticket reads the staged root, then refuses: nothing is published, so
;    the tray of the suite is never replaced.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMIRP_Refusal(Body) {
	try {
		Body.Call()
	} catch Error as Err
		return Err.Message
	return ""
}

_TMIRP_CallerChild() {
	global _LLM_Menu_Handle, _LLM_Menu, _TrayMenuStage, _DriverReady
	SavedHandle := IsSet(_LLM_Menu_Handle) ? _LLM_Menu_Handle : unset
	SavedMenu := IsSet(_LLM_Menu) ? _LLM_Menu : unset
	SavedReady := IsSet(_DriverReady) ? _DriverReady : unset
	Child := Menu()
	Records := []
	Ticket() {
		for Record in _TrayMenuStage
			Records.Push(Record)
		return 0
	}
	try {
		_LLM_Menu_Handle := Child, _LLM_Menu := Map("enabled", false), _DriverReady := false
		Why := "The caller-owned AI submenu cannot enter this root projection."
		AssertEqual(Why, _TMIRP_Refusal(() => initMenu(0, true, Child)), "a globals-only pass takes no caller child")
		AssertEqual(Why, _TMIRP_Refusal(() => initMenu(0, false, Menu())), "another menu is not the live AI submenu")
		AssertEqual(Why, _TMIRP_Refusal(() => initMenu(0, false, "x")), "nor is a value that is no menu")
		_HSCS_WithLiveConfig("", Map("Hotstrings", true, "Layout", true, "Shortcuts", true),
			(*) => AssertEqual(false, initMenu(Ticket, false, Child), "a refused ticket publishes nothing"))
		AssertFalse(IsObject(_TrayMenuStage), "and leaves no stage")
		Ai := 0, Features := 0
		for Record in Records {
			if Record["label"] == LLM_Menu_TrayTitle()
				Ai := Record
			if InStr(Record["label"], t("menu.hotstrings.title")) == 1
				Features += 1
		}
		AssertTrue(Ai is Map, "the full root carries the AI row")
		Assert(Ai["target"] == Child, "and that row opens the caller's own submenu")
		Assert(Features > 0, "a full pass stages the feature rows the boot shell leaves out")
	} finally {
		_LLM_Menu_Handle := IsSet(SavedHandle) ? SavedHandle : unset
		_LLM_Menu := IsSet(SavedMenu) ? SavedMenu : unset
		_DriverReady := IsSet(SavedReady) ? SavedReady : unset
	}
}
Test("root stages: a full pass stages the feature rows and the caller's AI submenu", _TMIRP_CallerChild)

; static/ergopti_plus/windows/tests/unit/hotstrings/engine/engine/test_live_toggle.ahk

; ==============================================================================
; MODULE: Hotstring Live-Toggle Classification Tests
; DESCRIPTION:
; Pins the pure personal-section detection of
; hotstrings/engine/matcher/live_toggle.ahk. Every hotstring section toggles
; live (no reload-only exception since 2026-12-12); the tray glue is covered by
; tests/unit/menu/test_live_apply.ahk and the hotstring scope tests.
; ==============================================================================





; =====================================
; =====================================
; ======= 1/ Personal Detection =======
; =====================================
; =====================================

TestHSLT_PersonalDetection() {
	AssertTrue(_HS_IsPersonalLiveToggle("Personal.EmailShortcuts"))
	AssertTrue(_HS_IsPersonalLiveToggle("Personal.code"))
	AssertFalse(_HS_IsPersonalLiveToggle("Autocorrection.Errors"),
		"a bundled hotstring path is not a personal section")
	AssertFalse(_HS_IsPersonalLiveToggle("Personal"),
		"a bare 'Personal' with no section id is not a personal section toggle")
	AssertFalse(_HS_IsPersonalLiveToggle("Shortcuts.Personal.Foo"),
		"Shortcuts.Personal.* (3 segments) is a shortcut, not a hotstring section")
}
Test("HSLT personal section detection", TestHSLT_PersonalDetection)

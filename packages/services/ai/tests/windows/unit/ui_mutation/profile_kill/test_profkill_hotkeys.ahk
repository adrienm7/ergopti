; tests/unit/ai/ui_mutation/profile_kill/test_profkill_hotkeys.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: profile hotkey Critical intervals
; DESCRIPTION:
; Where the Ctrl+<n> registration may hold Critical and where it must not.
; ==============================================================================

#Requires AutoHotkey v2.0






; =========================================
; =========================================
; ======= 1/ Registration intervals =======
; =========================================
; =========================================

_PKH_PlanOutsideCritical() {
	Real := _LLM_Menu_HotkeyKeyResolverSnapshot()
	Samples := []
	Resolver := (Args*) => (Samples.Push(A_IsCritical), Real(Args*))
	Critical(41)
	try {
		AssertEqual(1, LLM_Menu_BindProfileHotkeys(_LPHT_Hotkey, _LPHT_HotIf, (M) => 0,
			_LPHT_ForceReset, _LPHT_Select, Resolver))
		AssertEqual(41, A_IsCritical)
	} finally Critical("Off")
	AssertTrue(Samples.Length >= 9)
	for Sample in Samples
		AssertEqual(0, Sample, "the layout is read outside Critical")
}
Test("profkill hotkeys: the physical plan is resolved outside an inherited Critical",
	_PRF_Keys.Bind(_PKH_PlanOutsideCritical))

_PKH_NativeOutsideCritical() {
	Samples := []
	_PRF_StubNativePorts()
	_PRF_Stub(_LLM_Menu_ActivateInitialNativeProfileOwner, (Plan) => (Samples.Push(A_IsCritical), true))
	AssertEqual(1, LLM_Menu_BindProfileHotkeys())
	AssertEqual(0, Samples[1], "the native publication runs outside Critical")
	AssertEqual(0, A_IsCritical, "no interval is left behind")
}
Test("profkill hotkeys: the native publication runs outside Critical", _PRF_Keys.Bind(_PKH_NativeOutsideCritical))





; ==========================================
; ==========================================
; ======= 2/ Omitted ports and state =======
; ==========================================
; ==========================================

_PKH_DefaultReset() {
	global _LPHT_FailCloseRemaining, _LLM_Menu_ProfileHotkeyOwner
	_PRF_StubNativePorts()
	_LPHT_FailCloseRemaining := 2
	AssertEqual(1, LLM_Menu_BindProfileHotkeys(_LPHT_Hotkey, _LPHT_HotIf, (M) => 0),
		"the omitted reset port is the native HotIf")
	AssertTrue(_LLM_Menu_ProfileHotkeyOwner is Map)
}
Test("profkill hotkeys: an omitted reset port closes a context that refused twice", _PRF_Keys.Bind(_PKH_DefaultReset))

_PKH_NoMenuYet() {
	global _LLM_Menu
	Saved := _LLM_Menu
	try {
		_LLM_Menu := unset
		AssertEqual(0, _LLM_Menu_ActivateInitialNativeProfileOwner([]), "nothing is published before the menu exists")
	} finally _LLM_Menu := Saved
	AssertEqual(0, _PRF_Calls.Length)
}
Test("profkill hotkeys: the first publication waits for the menu state", _PRF_Keys.Bind(_PKH_NoMenuYet))

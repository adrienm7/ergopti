; tests/unit/ai/ui_mutation/profiles/test_g7kill_hotkeys.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: profile hotkey survivors
; DESCRIPTION:
; The native owner publication defaults, its refusals, the fatal error's origin,
; the Critical interval of a refused publication and malformed hotkey plans.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Native publication =======
; =====================================
; =====================================

_G7K_ResumeNotAssumed() {
	global _LLM_Menu_ProfileHotkeyOwner, _PRF_Native, _PRF_Calls
	_LLM_Menu_ProfileHotkeyOwner := Map("native", true, "plan", [])
	_PRF_Native["commit"] := 1
	AssertEqual(1, _LLM_Menu_PublishCurrentNativeProfileOwner())
	AssertEqual("begin", _PRF_Calls[3][1])
	AssertEqual(0, _PRF_Calls[3][7], "a publication does not resume the lifecycle unless asked")
}
Test("profiles g7kill: the live surface is published without a resume by default",
	_PRF_Keys.Bind(_G7K_ResumeNotAssumed))

_G7K_NoMenuToPublish() {
	global _LLM_Menu, _LLM_Menu_ProfileHotkeyOwner, _PRF_Logs, _PRF_Calls
	_LLM_Menu_ProfileHotkeyOwner := Map("native", true, "plan", [])
	_LLM_Menu := 0
	AssertEqual(0, _LLM_Menu_PublishCurrentNativeProfileOwner())
	_LLM_Menu := unset
	AssertEqual(0, _LLM_Menu_PublishCurrentNativeProfileOwner())
	AssertEqual(0, _PRF_Calls.Length)
	AssertEqual(0, _PRF_Logs.Length, "a menu not yet built is not a refused hotkey preparation")
}
Test("profiles g7kill: nothing is prepared without a menu state", _PRF_Keys.Bind(_G7K_NoMenuToPublish))

_G7K_DegradedPublicationCritical() {
	global _LLM_Menu_ProfileHotkeyOwner, _LLM_Menu_ProfileHotkeyFailureCount
	_PRF_StubNativePorts()
	_PRF_Stub(_LLM_Menu_ActivateInitialNativeProfileOwner, (Plan) => false)
	Seen := []
	_PRF_Stub(Min, (A, B) => (Seen.Push(A_IsCritical), A < B ? A : B))
	_LLM_Menu_ProfileHotkeyFailureCount := 0
	LLM_Menu_BindProfileHotkeys(, , (M) => 0)
	AssertEqual(1, Seen.Length)
	AssertTrue(Seen[1] != 0, "the refused publication counts its attempt under Critical")
	AssertEqual(0, A_IsCritical)
}
Test("profiles g7kill: a refused native publication is counted atomically",
	_PRF_Keys.Bind(_G7K_DegradedPublicationCritical))

_G7K_FatalOrigin() {
	global _LPHT_FailCloseRemaining, _LPHT_FailReset
	_LPHT_FailCloseRemaining := 2, _LPHT_FailReset := true
	Raised := 0
	try LLM_Menu_BindProfileHotkeys(_LPHT_Hotkey, _LPHT_HotIf, (M) => 0, _LPHT_ForceReset)
	catch TrayRootFatalContextError as Failure
		Raised := Failure
	AssertEqual("LLM_Menu_BindProfileHotkeys", Raised.What, "the error names the registration")
	Raised := 0
	Refuse := (*) => _PRF_Raise("refused")
	try _LLM_Menu_ProfileCloseHotIf(Refuse, Refuse)
	catch Error as Failure
		Raised := Failure
	AssertEqual("_LLM_Menu_ProfileCloseHotIf", Raised.What, "the error names the close")
}
Test("profiles g7kill: a fatal HotIf error names where it was raised", _PRF_Keys.Bind(_G7K_FatalOrigin))





; ===================================
; ===================================
; ======= 2/ Plans and chords =======
; ===================================
; ===================================

_G7K_MissingIndex() {
	global _LLM_Menu_ProfileHotkeyOwner
	_LLM_Menu_ProfileHotkeyOwner := _PRF_ValidOwner()
	AssertTrue(_LLM_Menu_ProfileHotkeyOwnerReady())
	_LLM_Menu_ProfileHotkeyOwner["plan"][1].Delete("profile_idx")
	AssertFalse(_LLM_Menu_ProfileHotkeyOwnerReady(), "the first entry needs its own digit")
}
Test("profiles g7kill: an entry without its digit is not ready", _PRF_Keys.Bind(_G7K_MissingIndex))

; A plan entry without an identity must match no chord, whatever the chord's text.
_G7K_IdentityFallback() {
	global _LLM_Menu_ProfileHotkeyOwner
	_LLM_Menu_ProfileHotkeyOwner := Map("plan", [Map("profile_idx", 3)])
	AssertEqual(0, _LLM_Menu_ProfileHotkeyIndex(""), "no chord")
	AssertEqual(0, _LLM_Menu_ProfileHotkeyIndex("mutated"), "a chord spelled like any word")
}
Test("profiles g7kill: an entry without an identity owns no chord", _PRF_Keys.Bind(_G7K_IdentityFallback))

_G7K_OwnerWithoutNativeFlag() {
	global _LLM_Menu_ProfileHotkeyOwner, _LPHT_SelectedProfiles
	_LLM_Menu_ProfileHotkeyOwner := Map()
	AssertEqual(1, _LLM_Menu_OnProfileHotkey(1, _LPHT_Select), "only a native owner holds the event")
	AssertEqual("raw", _LPHT_SelectedProfiles[1])
}
Test("profiles g7kill: an owner that does not claim the native hook dispatches",
	_PRF_Keys.Bind(_G7K_OwnerWithoutNativeFlag))

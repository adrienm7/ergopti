; tests/unit/keyboard/engine/altgr/test_takes_its_lctrl.ahk

; ==============================================================================
; MODULE: An AltGr press takes back the fake LCtrl a left_ctrl tap-hold took
; DESCRIPTION:
; On a standard AltGr layout every AltGr press starts with a fake LCtrl that
; the hook reads as SC01D. With LCtrl's tap-hold holding anything but Ctrl
; (Alt, Shift, Ctrl+Shift from the hold picker):
; - with AltGr's own tap-hold off, the suppressing "*$SC01D" fired on that fake
;   LCtrl, suppressed it and pressed its hold, so the system got [hold]+RAlt,
;   not AltGr (std-altgr-fake-lctrl-2026-09-26);
; - with AltGr's tap-hold on, "SC01D & SC138" made SC01D a suppressed prefix:
;   AutoHotkey held the fake LCtrl back and dropped it, so the system saw a lone
;   RAlt (a plain Alt), and the same deferral postponed a real LCtrl's hold to
;   its release: LCtrl held as Alt then Tab typed Tab, not Alt+Tab
;   (lctrl-hold-deferred-2026-09-26).
; The SC01D combinations now carry ~ on the prefix, so the left_ctrl hotkey
; fires on the press, and when that press turns out to be AltGr's the hold is
; handed back and LCtrl held for AltGr. The cases drive the real owner with a
; recorded sender; no key is sent.
; ==============================================================================

#Requires AutoHotkey v2.0

global _ATIL_Sent := []

; The real left_ctrl owner holding ModKey on the given layout family; the
; release wait lets AltGr arrive (Arrive) mid-hold before the key comes up.
; Returns the wire, the owner's verdict and the ledger it left.
_ATIL_Press(Kana, AltGrLevel, ModKey, Arrive, AsAltGr := true, KeyId := "left_ctrl") {
	global _AHK_SendBatch, _TapHoldKeyIsDown, _ATIL_Sent
	global _TH_SyntheticHeldKeys, _TH_SyntheticReleasePendingKeys, _TH_SyntheticUserHeldKeys
	Saved := { Send: _AHK_SendBatch, KeyIsDown: _TapHoldKeyIsDown, Held: _TH_SyntheticHeldKeys,
		Pending: _TH_SyntheticReleasePendingKeys, UserHeld: _TH_SyntheticUserHeldKeys,
		Family: _TestSetAltGrFamily(Kana, AltGrLevel) }
	_ATIL_Sent := []
	_TH_SyntheticHeldKeys := Map()
	_TH_SyntheticReleasePendingKeys := Map()
	_TH_SyntheticUserHeldKeys := Map()
	_AHK_SendBatch := (Keys) => _ATIL_Sent.Push(Keys)
	; SC01D physically down (the fake LCtrl this press began with), nothing
	; else down.
	_TapHoldKeyIsDown := (Name, Mode) => (Name == "SC01D" and Mode == "P")
	try {
		Wait := (*) => (Arrive ? TapHoldAltGrTakesItsLCtrl(AsAltGr) : 0, true)
		; A press of 100 ms: a tap, above the shared minimum and below the threshold.
		Clock := 900
		Tick := (*) => (Clock += 100)
		Result := TapHoldOwnImmediateModifier(KeyId, "SC01D", ModKey, 0.2,
			Wait, (*) => false, Tick, , , (*) => "")
		Wire := ""
		for _, Keys in _ATIL_Sent
			Wire .= (Wire == "" ? "" : "|") . Keys
		return { Wire: Wire, Tap: Result["tap"], Released: Result["released"],
			Left: _TH_SyntheticHeldKeys.Count + _TH_SyntheticReleasePendingKeys.Count }
	} finally {
		_AHK_SendBatch := Saved.Send
		_TapHoldKeyIsDown := Saved.KeyIsDown
		_TH_SyntheticHeldKeys := Saved.Held
		_TH_SyntheticReleasePendingKeys := Saved.Pending
		_TH_SyntheticUserHeldKeys := Saved.UserHeld
		_TestRestoreAltGrFamily(Saved.Family)
	}
}

_ATIL_AltGrGetsItsLCtrlBack() {
	Mask := "{Blind}{" . A_MenuMaskKey . "}"
	Press := _ATIL_Press(false, true, "LAlt", true)
	AssertEqual("{LAlt Down}|" . Mask . "|{LAlt Up}|{LCtrl Down}|{LCtrl Up}", Press.Wire,
		"AZERTY: the LAlt hold is handed back (masked) and LCtrl held for AltGr until the press ends")
	AssertFalse(Press.Tap, "an AltGr press is never the left_ctrl tap")
	AssertTrue(Press.Released, "the handed-back hold counts as released")
	AssertEqual(0, Press.Left, "nothing is left held or release-pending")
	Press := _ATIL_Press(false, true, ["LCtrl", "LShift"], true)
	AssertEqual("{LCtrl Down}|{LShift Down}|{LCtrl Up}|{LShift Up}|{LCtrl Down}|{LCtrl Up}", Press.Wire,
		"a Ctrl+Shift hold is handed back too, and LCtrl alone is held for AltGr")
	Press := _ATIL_Press(false, true, "LAlt", true, false)
	AssertEqual("{LAlt Down}|" . Mask . "|{LAlt Up}", Press.Wire,
		"AltGr held as another modifier: the left_ctrl hold is handed back and no LCtrl given")
}
Test("altgr lctrl: an AltGr press takes back the fake LCtrl a left_ctrl hold took (std-altgr-fake-lctrl-2026-09-26)",
	_ATIL_AltGrGetsItsLCtrlBack)

_ATIL_OnlyWhereAltGrHasAFakeLCtrl() {
	Mask := "{Blind}{" . A_MenuMaskKey . "}"
	Normal := "{LAlt Down}|" . Mask . "|{LAlt Up}"
	Press := _ATIL_Press(true, false, "LAlt", true)
	AssertEqual(Normal, Press.Wire, "Kana: the AltGr key adds no LCtrl, the left_ctrl hold is the user's")
	AssertTrue(Press.Tap, "Kana: the left_ctrl press keeps its tap")
	Press := _ATIL_Press(false, false, "LAlt", true)
	AssertEqual(Normal, Press.Wire, "QWERTY: right Alt is a plain Alt, LCtrl then RAlt is the user's chord")
	Press := _ATIL_Press(false, true, "LAlt", false)
	AssertEqual(Normal, Press.Wire, "no AltGr during the press: the hold is untouched")
	AssertTrue(Press.Tap, "and its tap survives")
	Press := _ATIL_Press(false, true, "LCtrl", true, true, "caps_lock")
	AssertEqual("{LCtrl Down}|{LCtrl Up}", Press.Wire, "another key's hold is never taken for AltGr's LCtrl")
}
Test("altgr lctrl: only a layout whose AltGr adds a fake LCtrl hands the hold back (std-altgr-fake-lctrl-2026-09-26)",
	_ATIL_OnlyWhereAltGrHasAFakeLCtrl)

; The SC01D combinations carry ~ on the prefix, so the left_ctrl hotkey fires on
; the LCtrl press instead of its release, and both detectors are wired.
_ATIL_TheWiringIsInPlace() {
	Src := _StripFullLineComments(_DriverDirsConcat("tap_hold/engine", "keyboard/engine"))
	Bare := RegExMatch(Src, "m)^SC01D & ")
	AssertEqual(0, Bare, "every SC01D combination must carry ~ on its prefix, or AutoHotkey postpones the left_ctrl hold to the LCtrl release")
	StrReplace(Src, "~SC01D & ", , , &Tilded)
	AssertTrue(Tilded >= 3, "the AltGr owners and the navigation Escape must still be SC01D combinations (found " . Tilded . ")")
	Owner := _DriverFuncBody("_AltGrHandleHold")
	AssertTrue(InStr(Owner, "TapHoldAltGrTakesItsLCtrl(Passthrough)") > 0,
		"the AltGr owner must take its fake LCtrl back from a left_ctrl hold")
	Dispatcher := _StripFullLineComments(_DriverDirsConcat("shortcuts/engine", "metrics/engine", "keyboard/engine", "onboarding/engine", "hotstrings/engine", "diagnostics/engine/reports", "diagnostics/engine/field_run", "apps/engine", "ai/engine", "tray", "menu/engine", "settings/engine", "platform/input", "core/ui/engine", "core/timing/engine", "core/text/engine", "core/network/engine", "core/logger/engine", "core/lifecycle/engine", "core/i18n/engine", "core/fs/engine"))
	KeyDown := InStr(Dispatcher, "static _OnKeyDown(ih, vk, sc) {")
	AssertTrue(KeyDown > 0, "HookDispatcher._OnKeyDown must exist")
	Body := SubStr(Dispatcher, KeyDown, InStr(Dispatcher, "static _OnKeyUp(", , KeyDown) - KeyDown)
	AssertTrue(InStr(Body, "TapHoldTrackAltGrLCtrl(vk, sc)") > 0,
		"the key-down dispatcher must let a passed-through AltGr RAlt take its fake LCtrl back")
}
Test("altgr lctrl: the SC01D prefixes pass through and both detectors are wired (lctrl-hold-deferred-2026-09-26)",
	_ATIL_TheWiringIsInPlace)

_ATIL_RetiredCompanionPreservesSuccessor() {
	global _TH_SyntheticHeldKeys
	Family := _TestSetAltGrFamily(false, true)
	_TSUH_Begin(Map(), Map("SC01D", true))
	Paused := A_IsSuspended, Clock := 900, B := 0
	Wait(*) {
		AssertTrue(TapHoldAltGrTakesItsLCtrl(true))
		AssertEqual(1, _TH_SyntheticHeldKeys["LCtrl"], "The actual AltGr path must first own its genuine companion")
		Suspend(true)
		try AssertTrue(TapHoldReleaseSyntheticKeys())
		finally Suspend(false)
		B := TapHoldNewOwner()
		AssertTrue(TapHoldSyntheticKeyDown("LCtrl", B))
		return true
	}
	try {
		Suspend(false)
		Result := TapHoldOwnImmediateModifier("left_ctrl", "SC01D", "LShift", 0.2,
			Wait, (*) => false, (*) => (Clock += 100), 0, 0, (*) => "")
		AssertFalse(Result["tap"])
		AssertEqual(1, _TH_SyntheticHeldKeys["LCtrl"], "A retired parent must not release B through its old companion")
		AssertEqual(1, _TSUH_Count("{LCtrl Up}"), "Only the actual companion teardown may precede B's release")
		AssertTrue(TapHoldSyntheticKeyUp("LCtrl", B))
		AssertEqual(2, _TSUH_Count("{LCtrl Up}"))
	} finally {
		Suspend(Paused)
		_TSUH_End()
		_TestRestoreAltGrFamily(Family)
	}
}
Test("altgr lctrl: a revoked companion cannot consume a resumed owner (synthetic-owner-altgr)", _ATIL_RetiredCompanionPreservesSuccessor)

_ATIL_ExpiredReadCannotMarkSuccessor() {
	global _TapHoldKeyIsDown, _TH_AltGrPresses, _TH_ModifierOwners, _TH_SyntheticHeldKeys
	Family := _TestSetAltGrFamily(false, true)
	_TSUH_Begin(Map(), Map())
	Paused := A_IsSuspended, B := 0
	Read(Name, Mode) {
		if Name != "SC01D" || Mode != "P"
			return false
		_TapHoldKeyIsDown := _TSUH_KeyIsDown
		Suspend(true)
		try AssertTrue(TapHoldReleaseSyntheticKeys())
		finally Suspend(false)
		B := TapHoldNewOwner(), B.KeyId := "left_ctrl"
		AssertTrue(TapHoldSyntheticKeyDown("LShift", B))
		return true
	}
	try {
		Suspend(false)
		_TapHoldKeyIsDown := Read
		TapHoldAltGrTakesItsLCtrl(true)
		AssertFalse(_TH_AltGrPresses.Has("left_ctrl"), "An old key-state callout must not mark the new parent as a fake Ctrl press")
		AssertTrue(_TH_ModifierOwners["left_ctrl"] == B)
		AssertEqual(1, _TH_SyntheticHeldKeys["LShift"])
		AssertFalse(B.Retracted)
		AssertTrue(TapHoldSyntheticKeyUp("LShift", B))
	} finally {
		Suspend(Paused)
		_TSUH_End()
		_TestRestoreAltGrFamily(Family)
	}
}
Test("altgr lctrl: a revoked physical-state read cannot mark a successor (synthetic-owner-altgr)", _ATIL_ExpiredReadCannotMarkSuccessor)

_ATIL_HandbackRequiresExpectedParent() {
	global _TH_ModifierOwners, _TH_SyntheticHeldKeys
	_TSUH_Begin(Map(), Map())
	Paused := A_IsSuspended
	try {
		Suspend(false)
		A := TapHoldNewOwner(), A.KeyId := "left_ctrl"
		AssertTrue(TapHoldSyntheticKeyDown("LShift", A))
		Suspend(true)
		try AssertTrue(TapHoldReleaseSyntheticKeys())
		finally Suspend(false)
		B := TapHoldNewOwner(), B.KeyId := "left_ctrl"
		AssertTrue(TapHoldSyntheticKeyDown("LShift", B))
		AssertFalse(TapHoldRetractOwnedModifier("left_ctrl", A), "A handback must not recapture a different parent after yielding")
		AssertTrue(_TH_ModifierOwners["left_ctrl"] == B && !B.Retracted)
		AssertEqual(1, _TH_SyntheticHeldKeys["LShift"])
		AssertEqual(1, _TSUH_Count("{LShift Up}"), "Only the acknowledged teardown may have released A")
		AssertTrue(TapHoldSyntheticKeyUp("LShift", B))
	} finally {
		Suspend(Paused)
		_TSUH_End()
	}
}
Test("altgr lctrl: delayed handback requires the exact captured parent (synthetic-owner-altgr)", _ATIL_HandbackRequiresExpectedParent)

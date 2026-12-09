; tests/unit/platform/remap/tap_hold/test_tap_hold_key_history.ahk

; ==============================================================================
; MODULE: A modifier hold taps only when the key history shows it alone
; DESCRIPTION:
; A key whose hold is a modifier taps up to the lone tap window when nothing
; else was pressed under it. The activity tracker that decided « nothing else »
; reads an InputHook, which never sees a key a driver hotkey suppresses nor what
; that hotkey sends with SendInput: Caps Lock held as Ctrl, then the Ergopti
; « % » zoom (Ctrl+% suppressed, Ctrl+NumpadSub sent with SendInput), typed
; Enter at the release within the window (issue #115). The owner now also reads
; AutoHotkey's key history, which records every key its hook sees and leaves
; the script's own output out (issue-115-key-history). The fake LCtrl Windows
; adds to an AltGr the hold pressed itself is no key of the user's: Left Alt
; tapped alone while held as AltGr still types its Backspace (issue #109).
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs one press of KeyId through the real modifier owner and its default tap
; gate, with the key history answering Prior and the press lasting ElapsedMs.
; @param RealLCtrl {Boolean} Whether the native press ledger holds a real LCtrl.
_THKH_Press(KeyId, KeyName, ModKey, Prior, ElapsedMs, RealLCtrl := false) {
	global _TapHoldPriorKeyRead, _TH_TapHoldTrackState, TAP_HOLD_LONE_TAP_MAX_MS
	Saved := { Read: _TapHoldPriorKeyRead, Track: _TH_TapHoldTrackState,
		Window: TAP_HOLD_LONE_TAP_MAX_MS, Ledger: KS_NativeKeyPressPort() }
	_TapHoldPriorKeyRead := () => Prior
	_TH_TapHoldTrackState := Map()
	TapHoldSetLoneTapMaxMs(1000)
	KS_NativeKeyPressPort((Sc) => (RealLCtrl && Sc == 0x1D)
		? { flags: KS_NATIVE_KEY_REAL_DOWN, sequence: 7 } : { flags: 0, sequence: 0 })
	Ticks := 0
	Tick := (*) => (Ticks++ == 0 ? 1000 : 1000 + ElapsedMs)
	try {
		; No CancelTapFn: the owner's own default gate is what is under test.
		return TapHoldOwnImmediateModifier(KeyId, KeyName, ModKey, 0.2,
			(*) => true, (*) => false, Tick, (*) => true, (*) => true, , false, (*) => false)
	} finally {
		_TapHoldPriorKeyRead := Saved.Read
		_TH_TapHoldTrackState := Saved.Track
		TAP_HOLD_LONE_TAP_MAX_MS := Saved.Window
		KS_NativeKeyPressPort(Saved.Ledger)
	}
}

_THKH_CapsThenPercentTypesNoEnter() {
	global _TH_LastTapHoldCancelReason
	Result := _THKH_Press("caps_lock", "CapsLock", "LCtrl", GetKeyName("SC00C"), 400)
	AssertTrue(Result["activated"] and Result["released"], "the Ctrl hold must engage and end")
	AssertFalse(Result["tap"],
		"Caps Lock held as Ctrl, then « % », released within the lone tap window must type no Enter")
	AssertEqual(TAPHOLD_CANCEL_BY_KEY_HISTORY, _TH_LastTapHoldCancelReason,
		"the key history, not the tracker, is what saw « % »")
}
Test("tap-hold key history: Caps Lock as Ctrl, then %, then a release within 1 s types no Enter (issue-115-key-history)",
	_THKH_CapsThenPercentTypesNoEnter)

_THKH_LoneCapsStillTaps() {
	Result := _THKH_Press("caps_lock", "CapsLock", "LCtrl", GetKeyName("SC03A"), 400)
	AssertTrue(Result["tap"], "Caps Lock pressed alone still taps within the lone tap window")
	Result := _THKH_Press("caps_lock", "CapsLock", "LCtrl", GetKeyName("SC03A"), 1100)
	AssertFalse(Result["tap"], "past the window a lone press stays a hold")
}
Test("tap-hold key history: a lone Caps Lock still taps within the window (issue-115-key-history)",
	_THKH_LoneCapsStillTaps)

; Every key the coordinator listed, whose hotkey dispatched the tap without a
; key-history guard of its own: the owner's gate covers each of them.
_THKH_EveryUnguardedKeyIsCovered() {
	Cases := [["caps_lock", "CapsLock", "LCtrl"], ["left_alt", "SC038", "LShift"],
		["right_ctrl", "SC11D", "LShift"], ["tab", "SC00F", "LAlt"], ["space", "SC039", "LShift"]]
	for _, Row in Cases {
		Result := _THKH_Press(Row[1], Row[2], Row[3], GetKeyName("SC010"), 150)
		AssertFalse(Result["tap"], Row[1] . " must not tap after another key in the key history")
		Result := _THKH_Press(Row[1], Row[2], Row[3],
			GetKeyName(Format("SC{:03X}", _TapHoldScanCodeOf(Row[1]))), 150)
		AssertTrue(Result["tap"], Row[1] . " pressed alone must still tap")
	}
}
Test("tap-hold key history: every modifier-hold key is gated by the owner (issue-115-key-history)",
	_THKH_EveryUnguardedKeyIsCovered)

; Left Alt held as AltGr on an AltGr layout: the driver's SendInput of RAlt
; makes Windows add a fake LCtrl the key history records after the physical
; Left Alt, as the last key of a lone tap.
_THKH_FakeLCtrlOfOwnAltGrKeepsTheTap() {
	FakeLCtrl := GetKeyName("SC01D")
	Result := _THKH_Press("left_alt", "SC038", KS_AltGrKeyName(), FakeLCtrl, 150)
	AssertTrue(Result["tap"], "the fake LCtrl of the AltGr the hold pressed is no other key: Left Alt still taps")
	Result := _THKH_Press("right_ctrl", "SC11D", [KS_AltGrKeyName(), "LShift"], FakeLCtrl, 150)
	AssertTrue(Result["tap"], "a combination that holds AltGr keeps its tap through the same fake LCtrl")
	Result := _THKH_Press("left_alt", "SC038", KS_AltGrKeyName(), FakeLCtrl, 150, true)
	AssertFalse(Result["tap"], "a real LCtrl the user holds is another key")
	Result := _THKH_Press("caps_lock", "CapsLock", "LShift", FakeLCtrl, 150)
	AssertFalse(Result["tap"], "an LCtrl under a hold without AltGr is the user's")
}
Test("tap-hold key history: the fake LCtrl of the hold's own AltGr keeps a lone tap (issue-115-key-history)",
	_THKH_FakeLCtrlOfOwnAltGrKeepsTheTap)

; A keyboard macro's Ctrl+V on a left Ctrl whose tap pastes and whose hold is
; its own native Ctrl (passed through): the V under it must keep that press from
; tapping, or the macro would paste twice (macro-ctrl-shift-v). Checked at a
; firmware's few milliseconds and past the bounce floor.
_THKH_MacroCtrlVIsNoLCtrlTap() {
	global _TapHoldPriorKeyRead, _TH_TapHoldTrackState
	Saved := { Read: _TapHoldPriorKeyRead, Track: _TH_TapHoldTrackState }
	try {
		for _, Row in [[GetKeyName("SC023"), 4], [GetKeyName("SC023"), 60], [GetKeyName("SC01D"), 60]] {
			Prior := Row[1], ElapsedMs := Row[2]
			_TapHoldPriorKeyRead := () => Prior
			_TH_TapHoldTrackState := Map()
			Ticks := 0
			Tick := (*) => (Ticks++ == 0 ? 1000 : 1000 + ElapsedMs)
			Result := TapHoldOwnImmediateModifier("left_ctrl", "SC01D", "LCtrl", 0.5,
				(*) => true, (*) => false, Tick, (*) => true, (*) => true, , true, (*) => false)
			Tapped := Result["tap"] && TapHoldPriorKeyIsSelf("left_ctrl", Prior)
			if (Prior == GetKeyName("SC023"))
				AssertFalse(Tapped, "a V struck under the macro's Ctrl (" . ElapsedMs . " ms) must not fire the Ctrl tap")
			else
				AssertTrue(Tapped, "a lone left Ctrl press still taps: the guard is the V, not the duration")
		}
	} finally {
		_TapHoldPriorKeyRead := Saved.Read
		_TH_TapHoldTrackState := Saved.Track
	}
}
Test("tap-hold key history: a macro's Ctrl+V does not fire the left Ctrl tap (macro-ctrl-shift-v)",
	_THKH_MacroCtrlVIsNoLCtrlTap)

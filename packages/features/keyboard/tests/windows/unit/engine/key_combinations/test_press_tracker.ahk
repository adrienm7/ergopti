; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_press_tracker.ahk

; ==============================================================================
; MODULE: Tap-Hold Press Tracker
; DESCRIPTION:
; What the driver knows of a tap-hold key while it is down: which key it is,
; what was used under it, and so whether its release is a tap. A key, a click or
; the wheel used under a held key must keep it from typing; the LCtrl Windows
; adds to an AltGr must not.
; ==============================================================================

#Requires AutoHotkey v2.0

; The tracker's record of a key, its times told as « now » when they are.
_PTRK_State(KeyId) {
	global _TH_TapHoldTrackState
	if !_TH_TapHoldTrackState.Has(KeyId)
		return "no record"
	Text := ""
	for Name, Value in _TH_TapHoldTrackState[KeyId]
		Text .= " " . Name . "=" . (_PTRK_IsNow(Value) ? "now" : Value)
	return Trim(Text)
}
_PTRK_IsNow(Value) => Value is Integer && Value > 1000 && Abs(A_TickCount - Value) < 60000
; One step of the tracker, its events and its ticks out of the way.
_PTRK_Step(Fn, Args*) {
	Scene := KTX_Scene({ Doors: Map("TapDanceOnActivity", 0, "HomeRowOnOtherKey", 0, "HomeRowOnPointer", 0, "OneShotShiftRestart", 0) })
	return RegExReplace(KTX_Tell(Scene, () => Fn.Call(Args*)), "tick=\d+", "tick=now")
}

_PTRK_KeysAreKnownByTheirCodes() {
	Codes := Map("escape", [0x1B, 0x001], "tab", [0x09, 0x00F], "caps_lock", [0x14, 0x03A], "left_shift", [0xA0, 0x02A],
		"left_ctrl", [0xA2, 0x01D], "win", [0x5B, 0x15B], "left_alt", [0xA4, 0x038], "space", [0x20, 0x039], "alt_gr", [0xA5, 0x138],
		"right_ctrl", [0xA3, 0x11D], "right_shift", [0xA1, 0x036], "enter", [0x0D, 0x01C], "backspace", [0x08, 0x00E],
		"delete", [0x2E, 0x153], "copilot", [0x86, 0x06E], "context_menu", [0x5D, 0x15D])
	for KeyId, Code in Codes {
		AssertEqual(KeyId, TapHoldResolveKeyIdFromVkSc(0, Code[2]), "by its scan code")
		AssertEqual(KeyId, TapHoldResolveKeyIdFromVkSc(Code[1], 0), "or by its virtual key")
		AssertEqual(Code[2], _TapHoldScanCodeOf(KeyId), KeyId . "'s scan code")
	}
	AssertEqual("16 16", _TH_TapHoldScToKeyId.Count . " " . _TH_TapHoldVkToKeyId.Count, "no key has another code")
	AssertEqual("enter", TapHoldResolveKeyIdFromVkSc(0x09, 0x01C), "the scan code wins: a layout moves the other")
	AssertEqual("", TapHoldResolveKeyIdFromVkSc(0x41, 0x01E), "a letter is no tap-hold key")
	AssertEqual("ValueError of _TapHoldScanCodeOf: Unknown tap-hold key id for the prior-key guard. [fn]", KCX_Raised(_TapHoldScanCodeOf, "fn"))
}
Test("press tracker: a key is known by its scan code, or by its virtual key", _PTRK_KeysAreKnownByTheirCodes)

_PTRK_KeyDown() {
	KTX_World(KTX_Scene(), _PTRK_KeyDownBody)
}
_PTRK_KeyDownBody() {
	global _TH_TapHoldTrackState
	Doors := Map("TapDanceOnActivity", 0, "HomeRowOnOtherKey", 0, "LoggerIsDebugEnabled", false, "LoggerDebug", 0)
	AssertEqual("'' | TapDanceOnActivity('') HomeRowOnOtherKey('', 65, 30)", KCX_Play(Doors, TapHoldTrackKeyDownByScancode.Bind(0x41, 0x1E)), "a letter is told to the dance and the home row, and not kept")
	AssertEqual(0, _TH_TapHoldTrackState.Count)
	AssertEqual("'' | TapDanceOnActivity('caps_lock') HomeRowOnOtherKey('caps_lock', 20, 58) LoggerIsDebugEnabled()", KCX_Play(Doors, TapHoldTrackKeyDownByScancode.Bind(0x14, 0x3A)), "nothing is logged without detailed logs")
	AssertEqual("altgr_fake=0 cancel_reason= canceled_by_activity=0 canceled_by_scroll=0 down=1 down_at=now last_sc=58 last_seen=now last_vk=20", _PTRK_State("caps_lock"), "a tap-hold key is kept")
	State := _TH_TapHoldTrackState["caps_lock"]
	State["down_at"] := 5, State["canceled_by_activity"] := true, State["canceled_by_scroll"] := true
	State["cancel_reason"] := "a click", State["altgr_fake"] := true
	AssertEqual("'' | D<Key down tracked for tap-hold: key='caps_lock', vk=0x15, sc=58, tick=now, was_already_down=true.> | ", _PTRK_Step(TapHoldTrackKeyDownByScancode, 0x15, 0x3A), "its repeat")
	AssertEqual("altgr_fake=1 cancel_reason=a click canceled_by_activity=1 canceled_by_scroll=1 down=1 down_at=5 last_sc=58 last_seen=now last_vk=21", _PTRK_State("caps_lock"), "is the same press: what happened under it stands")
	State["down"] := false
	AssertEqual("'' | D<Key down tracked for tap-hold: key='caps_lock', vk=0x14, sc=58, tick=now, was_already_down=false.> | ", _PTRK_Step(TapHoldTrackKeyDownByScancode, 0x14, 0x3A), "a new press")
	AssertEqual("altgr_fake=0 cancel_reason= canceled_by_activity=0 canceled_by_scroll=0 down=1 down_at=now last_sc=58 last_seen=now last_vk=20", _PTRK_State("caps_lock"), "starts clean")
}
Test("press tracker: a key-down starts a press, its repeats do not", _PTRK_KeyDown)

_PTRK_KeyUp() {
	KTX_World(KTX_Scene(), _PTRK_KeyUpBody)
}
_PTRK_KeyUpBody() {
	AssertEqual("'' | | ", _PTRK_Step(TapHoldTrackKeyUpByScancode, 0x41, 0x1E), "a letter")
	AssertEqual("'' | | ", _PTRK_Step(TapHoldTrackKeyUpByScancode, 0x14, 0x3A), "a key whose press was not seen")
	_PTRK_Step(TapHoldTrackKeyDownByScancode, 0x14, 0x3A)
	AssertEqual("'' | D<Key up tracked for tap-hold: key='caps_lock', canceled_by_activity=false, reason='', tick=now.> | ", _PTRK_Step(TapHoldTrackKeyUpByScancode, 0x14, 0x3A), "a release")
	AssertEqual("altgr_fake=0 cancel_reason= canceled_by_activity=0 canceled_by_scroll=0 down=0 down_at=now last_sc=58 last_seen=now last_vk=20 up_at=now", _PTRK_State("caps_lock"), "keeps the press until its tap is decided")
	_PTRK_Step(TapHoldTrackKeyDownByScancode, 0x14, 0x3A), _PTRK_Step(TapHoldTrackActivityCancel, "", "a click")
	AssertEqual("'' | D<Key up tracked for tap-hold: key='caps_lock', canceled_by_activity=true, reason='a click', tick=now.> | ", _PTRK_Step(TapHoldTrackKeyUpByScancode, 0x14, 0x3A), "with what happened under it")
	Doors := Map("LoggerIsDebugEnabled", false, "LoggerDebug", 0)
	AssertEqual("'' | LoggerIsDebugEnabled()", KCX_Play(Doors, TapHoldTrackKeyUpByScancode.Bind(0x14, 0x3A)), "nothing is logged without detailed logs")
	AssertEqual("'' | D<Track state forgotten for key='caps_lock'.> | ", _PTRK_Step(TapHoldForgetTrackedKey, "caps_lock"), "the press is forgotten once decided")
	AssertEqual("'' | | no record", _PTRK_Step(TapHoldForgetTrackedKey, "caps_lock") . _PTRK_State("caps_lock"), "once")
	_PTRK_Step(TapHoldTrackKeyDownByScancode, 0x14, 0x3A)
	AssertEqual("'' | LoggerIsDebugEnabled()", KCX_Play(Doors, TapHoldForgetTrackedKey.Bind("caps_lock")))
}
Test("press tracker: a release keeps the press until its tap is decided", _PTRK_KeyUp)

_PTRK_ActivityUnderAKey() {
	KTX_World(KTX_Scene(), _PTRK_ActivityUnderAKeyBody)
}
_PTRK_Press(Keys*) {
	global _TH_TapHoldTrackState := Map()
	for KeyId in Keys
		_PTRK_Step(TapHoldTrackKeyDownByScancode, 0, _TapHoldScanCodeOf(KeyId))
}
_PTRK_Marks() {
	global _TH_TapHoldTrackState
	Text := ""
	for KeyId, State in _TH_TapHoldTrackState
		Text .= KeyId . ":" . State["canceled_by_activity"] . State["canceled_by_scroll"] . State["cancel_reason"] . " "
	return Trim(Text)
}
_PTRK_ActivityUnderAKeyBody() {
	global TAPHOLD_CANCEL_BY_OTHER_KEY
	Doors := Map("TapDanceOnActivity", 0, "HomeRowOnPointer", 0)
	_PTRK_Press("caps_lock", "tab", "enter"), _PTRK_Step(TapHoldTrackKeyUpByScancode, 0, 0x01C)
	AssertEqual("'' | TapDanceOnActivity() HomeRowOnPointer()", KCX_Play(Doors, TapHoldTrackActivityCancel.Bind("tab")), "a click is told to the dance and the home row")
	AssertEqual("caps_lock:10other input enter:00 tab:00", _PTRK_Marks(), "it marks every key held, but the one that caused it")
	_PTRK_Press("caps_lock", "tab")
	AssertEqual("'' |", KCX_Play(Doors, TapHoldTrackOtherKeyActivityByScancode.Bind(0, 0x00F)), "a key was told at its key-down")
	AssertEqual("caps_lock:10another key during hold tab:00", _PTRK_Marks(), "and never cancels itself")
	_PTRK_Press("caps_lock", "tab"), TapHoldTrackOtherKeyActivityByScancode(0x41, 0x1E)
	AssertEqual("caps_lock:10another key during hold tab:10another key during hold", _PTRK_Marks(), "a letter cancels them all")
}
Test("press tracker: whatever is used under a held key keeps it from typing", _PTRK_ActivityUnderAKey)

_PTRK_Wheel() {
	KTX_World(KTX_Scene(), _PTRK_WheelBody)
}
_PTRK_WheelBody() {
	global _TH_LastTapHoldWheelCancelTick := 0
	Doors := Map("TapDanceOnActivity", 0, "HomeRowOnPointer", 0, "LoggerIsDebugEnabled", false, "LoggerDebug", 0)
	AssertEqual("'' | TapDanceOnActivity() HomeRowOnPointer() LoggerIsDebugEnabled()", KCX_Play(Doors, TapHoldTrackScrollCancel), "a wheel turn is told to the dance and the home row")
	AssertTrue(_PTRK_IsNow(_TH_LastTapHoldWheelCancelTick), "its time is kept")
	AssertEqual("'' | D<Wheel seen without active held tap-hold key, tick=now.> | ", _PTRK_Step(TapHoldTrackScrollCancel), "under no key")
	_PTRK_Press("caps_lock", "tab", "enter"), _PTRK_Step(TapHoldTrackKeyUpByScancode, 0, 0x01C)
	AssertEqual("'' | D<Wheel canceled 2 held tap-hold key(s), tick=now.> D<Wheel-cancelled key list: caps_lock, tab.> | ", _PTRK_Step(TapHoldTrackScrollCancel), "under two")
	AssertEqual("caps_lock:11wheel/trackpad during hold enter:00 tab:11wheel/trackpad during hold", _PTRK_Marks(), "both are marked, the one released is not")
	_PTRK_Press("space")
	AssertEqual("'' | D<Wheel canceled 1 held tap-hold key(s), tick=now.> D<Wheel-cancelled key list: space.> | ", _PTRK_Step(TapHoldTrackScrollCancel), "under one")
}
Test("press tracker: the wheel cancels the tap of every key held", _PTRK_Wheel)

_PTRK_AltGrsOwnLCtrl() {
	Window := TimingsGet("tap_hold", "altgr_fake_lctrl_window_ms")
	for Row in [[{}, 0, 0, 1, "the LCtrl that came just before AltGr is its own"], [{}, Window, 0, 1, "up to the window"],
			[{}, Window + 1, 0, 0, "one pressed earlier is the user's"], [{}, 0, 1, 0, "so is one the native ledger saw pressed"],
			[{}, 0, -1, 1, "one it knows nothing of is not"], [{ Fake: false }, 0, 0, 0, "a layout that adds none has none"]]
		AssertEqual(Row[4], KTX_World(KTX_Scene(Row[1]), _PTRK_FakeBody.Bind(Row[2], Row[3])), Row[5])
	KTX_World(KTX_Scene(), _PTRK_FakeUpBody)
	AssertEqual("0 | KS_RealPressState('SC01D')", KCX_Play(Map("KS_RealPressState", 0), _TapHoldLCtrlPressIsReal), "the ledger is asked by the scan code")
}
_PTRK_FakeBody(Before, Real) {
	global _TapHoldLCtrlPressIsReal := () => Real, _TH_TapHoldTrackState
	_TH_MarkAltGrFakeLCtrl(1000)
	_PTRK_Press("left_ctrl")
	_TH_TapHoldTrackState["left_ctrl"]["down_at"] := 1000 - Before
	_TH_MarkAltGrFakeLCtrl(1000)
	return _TH_TapHoldTrackState["left_ctrl"]["altgr_fake"]
}
_PTRK_FakeUpBody() {
	global _TapHoldLCtrlPressIsReal := () => 0, _TH_TapHoldTrackState
	_PTRK_Press("left_ctrl", "alt_gr")
	AssertEqual(1, _TH_TapHoldTrackState["left_ctrl"]["altgr_fake"], "the AltGr key-down marks it")
	TapHoldTrackOtherKeyActivityByScancode(0, 0x01D)
	AssertEqual("alt_gr:00 left_ctrl:00", _PTRK_Marks(), "its own LCtrl does not cancel AltGr")
	_TH_TapHoldTrackState["left_ctrl"]["altgr_fake"] := false
	_PTRK_Step(TapHoldTrackKeyDownByScancode, 0, 0x138)
	AssertEqual(0, _TH_TapHoldTrackState["left_ctrl"]["altgr_fake"], "a repeat of AltGr marks nothing")
	_PTRK_Step(TapHoldTrackKeyDownByScancode, 0, 0x00F)
	AssertEqual(0, _TH_TapHoldTrackState["left_ctrl"]["altgr_fake"], "nor does another key")
	TapHoldTrackOtherKeyActivityByScancode(0, 0x01D)
	AssertEqual("alt_gr:10another key during hold left_ctrl:00 tab:10another key during hold", _PTRK_Marks(), "a real LCtrl does cancel it")
	_PTRK_Press("tab"), _TH_TapHoldTrackState["left_ctrl"] := Map("down", false)
	TapHoldTrackOtherKeyActivityByScancode(0, 0x01D)
	AssertEqual("another key during hold", _TH_TapHoldTrackState["tab"]["cancel_reason"], "a LCtrl nothing is known of is the user's")
	_PTRK_Press("left_ctrl")
	_TH_TapHoldTrackState["left_ctrl"]["down"] := false
	_TH_MarkAltGrFakeLCtrl(_TH_TapHoldTrackState["left_ctrl"]["down_at"])
	AssertEqual(0, _TH_TapHoldTrackState["left_ctrl"]["altgr_fake"], "a LCtrl already up is not AltGr's")
}
Test("press tracker: the LCtrl of an AltGr press is no other key", _PTRK_AltGrsOwnLCtrl)

_PTRK_OneShotTappedAgain() {
	KTX_World(KTX_Scene(), _PTRK_OneShotTappedAgainBody)
}
_PTRK_OneShotTappedAgainBody() {
	global TapHold, TAP_MIN_DURATION_MS := 30, _TH_TapHoldTrackState
	Keys := Map("left_shift", Map("tap_action", "one_shot_shift", "time_activation_seconds", 0.2), "tab", Map("tap_action", "copy", "time_activation_seconds", 0.2))
	TapHold := Map("keys", Keys, "layers", Map())
	Tap := (KeyId, Ms, Canceled := false) => KCX_Play(Map("OneShotShiftRestart", 0),
		() => _TH_RestartOneShotOnTap(KeyId, Map("canceled_by_activity", Canceled, "down_at", 100, "up_at", 100 + Ms)))
	for Ms in [30, 100, 200]
		AssertEqual("'' | OneShotShiftRestart()", Tap("left_shift", Ms), "a tap of " . Ms . " ms starts the one-shot Shift again")
	for Ms in [29, 201]
		AssertEqual("'' |", Tap("left_shift", Ms), Ms . " ms is no tap")
	AssertEqual("'' |", Tap("left_shift", 100, true), "nor is a press something happened under")
	AssertEqual("'' |", Tap("tab", 100), "another key's tap has nothing to restart")
	_PTRK_Step(TapHoldTrackKeyDownByScancode, 0, 0x02A), _TH_TapHoldTrackState["left_shift"]["down_at"] := A_TickCount - 100
	Keys["left_shift"]["time_activation_seconds"] := 60
	AssertEqual("'' | LoggerIsDebugEnabled() OneShotShiftRestart()", KCX_Play(Map("OneShotShiftRestart", 0, "LoggerIsDebugEnabled", false), TapHoldTrackKeyUpByScancode.Bind(0, 0x02A)),
		"the release of the key itself does it")
	Keys["left_shift"]["time_activation_seconds"] := 5
	AssertEqual("'' | OneShotShiftRestart()", Tap("left_shift", 5000), "up to the key's own threshold")
	AssertEqual("'' |", Tap("left_shift", 5001), "and not past it")
}
Test("press tracker: a second tap starts a waiting one-shot Shift again", _PTRK_OneShotTappedAgain)

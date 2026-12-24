; tests/unit/keyboard/engine/altgr/test_azerty_fake_lctrl.ahk

; ==============================================================================
; MODULE: AltGr tap-holds on a layout whose AltGr adds a fake LCtrl
; DESCRIPTION:
; v1.1.5 on AZERTY: LAlt tapped as Backspace and held as AltGr typed
; Ctrl+Backspace and left Ctrl down, and the AltGr key tapped as Tab typed
; nothing. Neither happened on the Kana Ergopti layout, whose AltGr adds no
; LCtrl. The driver's RAlt went out with SendInput, so AutoHotkey took the fake
; LCtrl Windows adds to it for someone else's Ctrl and pressed it again after
; its next Sends; and the tracker read the fake LCtrl's Up, which comes just
; before the AltGr's, as another key struck during AltGr and canceled its tap.
; ==============================================================================

#Requires AutoHotkey v2.0

; Run Body with the send ports recorded as "input:" or "event:" entries, on
; the given layout family.
_AZFL_WithSends(Kana, AltGrLevel, Body) {
	global _AHK_SendBatch, _AHK_SendEvent
	Sent := []
	Saved := { Input: _AHK_SendBatch, Event: _AHK_SendEvent, Family: _TestSetAltGrFamily(Kana, AltGrLevel) }
	_AHK_SendBatch := (Keys) => Sent.Push("input:" . Keys)
	_AHK_SendEvent := (Keys) => Sent.Push("event:" . Keys)
	try {
		Body.Call()
		return Sent
	} finally {
		_AHK_SendBatch := Saved.Input
		_AHK_SendEvent := Saved.Event
		_TestRestoreAltGrFamily(Saved.Family)
	}
}

_AZFL_Joined(Sent) {
	Text := ""
	for _, Entry in Sent
		Text .= (Text == "" ? "" : "|") . Entry
	return Text
}

_AZFL_AltGrEdgesGoOutAsEvents() {
	Press := () => (TextPressKey("RAlt", "Down", false), TextPressKey("RAlt", "Up", false),
		TextPressKey("LCtrl", "Up", false), TextPressKey(["RAlt"], "Down", false))
	AssertEqual("event:{RAlt Down}|event:{RAlt Up}|input:{LCtrl Up}|event:{RAlt Down}",
		_AZFL_Joined(_AZFL_WithSends(false, true, Press)),
		"AZERTY: the RAlt edges must be keybd_event Sends, so AutoHotkey owns the LCtrl Windows adds")
	AssertEqual("input:{RAlt Down}|input:{RAlt Up}|input:{LCtrl Up}|input:{RAlt Down}",
		_AZFL_Joined(_AZFL_WithSends(false, false, Press)),
		"QWERTY: right Alt adds no LCtrl and keeps SendInput")
}
Test("azerty altgr: a synthetic AltGr's RAlt goes out with SendEvent only where AltGr adds an LCtrl (azerty-altgr-fake-lctrl)",
	_AZFL_AltGrEdgesGoOutAsEvents)

; Feed the tracker the hook's order for one AltGr tap: LCtrl then RAlt down in
; the same tick, LCtrl then RAlt up. Returns alt_gr's tracked state.
_AZFL_TrackAltGrTap(AltGrLevel, LCtrlIsReal) {
	global _TH_TapHoldTrackState, _TapHoldLCtrlPressIsReal
	Saved := { Track: _TH_TapHoldTrackState, Real: _TapHoldLCtrlPressIsReal,
		Family: _TestSetAltGrFamily(false, AltGrLevel) }
	_TH_TapHoldTrackState := Map()
	_TapHoldLCtrlPressIsReal := () => LCtrlIsReal
	try {
		for _, Edge in [[0xA2, 0x1D, false], [0xA5, 0x138, false], [0xA2, 0x1D, true], [0xA5, 0x138, true]] {
			if Edge[3] {
				TapHoldTrackKeyUpByScancode(Edge[1], Edge[2])
				TapHoldTrackOtherKeyActivityByScancode(Edge[1], Edge[2])
			} else {
				TapHoldTrackKeyDownByScancode(Edge[1], Edge[2])
				TapHoldTrackOtherKeyActivityByScancode(Edge[1], Edge[2])
			}
		}
		return _TH_TapHoldTrackState["alt_gr"]
	} finally {
		_TH_TapHoldTrackState := Saved.Track
		_TapHoldLCtrlPressIsReal := Saved.Real
		_TestRestoreAltGrFamily(Saved.Family)
	}
}

_AZFL_FakeLCtrlKeepsAltGrTap() {
	AssertFalse(_AZFL_TrackAltGrTap(true, 0)["canceled_by_activity"],
		"AZERTY: AltGr's own fake LCtrl must not cancel AltGr's tap")
	AssertFalse(_AZFL_TrackAltGrTap(true, -1)["canceled_by_activity"],
		"AZERTY without the native ledger: the LCtrl of the same tick is still AltGr's")
	AssertTrue(_AZFL_TrackAltGrTap(true, 1)["canceled_by_activity"],
		"a real LCtrl the ledger saw, released during AltGr, still cancels the tap")
	AssertTrue(_AZFL_TrackAltGrTap(false, -1)["canceled_by_activity"],
		"QWERTY: right Alt adds no LCtrl, so any LCtrl is another key")
}
Test("azerty altgr: AltGr's fake LCtrl does not cancel the AltGr tap (azerty-altgr-fake-lctrl)",
	_AZFL_FakeLCtrlKeepsAltGrTap)

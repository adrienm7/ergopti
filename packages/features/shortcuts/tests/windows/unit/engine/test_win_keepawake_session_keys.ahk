; tests/unit/shortcuts/engine/test_win_keepawake_session_keys.ahk

; ==============================================================================
; MODULE: Keep-Awake Cancellation By Hand (Windows)
; DESCRIPTION:
; A mouse button or a key of the user ends the activity simulation; a modifier
; chord, such as the one that started it, does not. Runs on the recorded desktop
; of test_win_keepawake_session.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Keys and buttons =======
; ===================================
; ===================================

_WKA_Click(Rig) {
	global ActivitySimulation
	AwakeCancelOnMouse()
	AssertEqual("", Rig.Text(), "a click without a session does nothing")
	_WKA_Running(Rig)
	Suspend(true)
	AwakeCancelOnMouse()
	AssertTrue(ActivitySimulation)
	Suspend(false)
	AwakeCancelOnMouse()
	AssertFalse(ActivitySimulation)
}
Test("keep-awake: a mouse button ends the session", _WKA_With.Bind(_WKA_Click))

_WKA_OtherHooks(Rig) {
	global ActivitySimulation, AwakeInputHook
	_WKA_Running(Rig)
	AwakeCancelOnKeypress(_WKA_Hook(Rig))
	AwakeCancelOnKeypress("")
	Suspend(true)
	AwakeCancelOnKeypress(AwakeInputHook)
	Suspend(false)
	AssertTrue(ActivitySimulation)
	AssertEqual("", Rig.Text())
	AwakeInputHook := ""
	AwakeCancelOnKeypress("")
	AssertTrue(ActivitySimulation, "no observer, nothing to cancel")
	ActivitySimulation := false
	AwakeInputHook := _WKA_Hook(Rig)
	AwakeCancelOnKeypress(AwakeInputHook)
	AssertEqual("", Rig.Text(), "an idle session has nothing to stop")
}
Test("keep-awake: only the session's own observer cancels it", _WKA_With.Bind(_WKA_OtherHooks))

; Only a real input hook carries a key, so only it is excused by a modifier.
_WKA_OtherObserver(Rig) {
	global ActivitySimulation, AwakeInputHook
	_WKA_Running(Rig)
	Rig.Held := "Ctrl"
	AwakeCancelOnKeypress(AwakeInputHook)
	AssertFalse(ActivitySimulation)
}
Test("keep-awake: the session's observer cancels it whatever is held when it is no key hook",
	_WKA_With.Bind(_WKA_OtherObserver))

; A key seen by a real input hook, never started, with a modifier held or not.
_WKA_Key(Held, VirtualKey, ScanCode, Cancels, Rig) {
	global ActivitySimulation, AwakeInputHook
	Hook := Rig.RealHook
	_WKA_Running(Rig)
	AwakeInputHook := Hook
	Rig.Held := Held == "altgr" ? KS_AltGrKeyName() : Held
	AwakeCancelOnKeypress(Hook, VirtualKey, ScanCode)
	AssertEqual(!Cancels, ActivitySimulation, "held=<" . Held . "> vk=" . VirtualKey . " sc=" . ScanCode)
}
_WKA_KeyCase(Held, VirtualKey, ScanCode, Cancels) {
	Hook := InputHook("V L0 I")
	_WKA_With(Body)
	Body(Rig) {
		Rig.RealHook := Hook
		_WKA_Key(Held, VirtualKey, ScanCode, Cancels, Rig)
	}
}
for _WKA_Index, _WKA_Case in [
	["", 0x41, 0x1E, true], ["", 0x10, 0x2A, true], ["", "a", "", true], ["", 0x11, "", true],
	["", "", 0x1D, true],
	["", 0x11, 0x1D, false], ["", 0x12, 0x38, false],
	["Ctrl", 0x41, 0x1E, false], ["Alt", 0x41, 0x1E, false], ["LWin", 0x41, 0x1E, false],
	["RWin", 0x41, 0x1E, false], ["altgr", 0x41, 0x1E, false], ["altgr", "a", "", false],
	["Shift", 0x41, 0x1E, true]]
	Test("keep-awake: a key ends the session, a modifier chord does not " . _WKA_Index,
		_WKA_KeyCase.Bind(_WKA_Case[1], _WKA_Case[2], _WKA_Case[3], _WKA_Case[4]))

; A hook's callback can arrive without the key's codes.
_WKA_KeyWithoutCodes() {
	Hook := InputHook("V L0 I")
	_WKA_With(Body)
	Body(Rig) {
		global ActivitySimulation, AwakeInputHook
		_WKA_Running(Rig)
		AwakeInputHook := Hook
		AwakeCancelOnKeypress(Hook)
		AssertFalse(ActivitySimulation)
	}
}
Test("keep-awake: a key reported without its codes ends the session", _WKA_KeyWithoutCodes)

_WKA_ReplacedWhileReadingKeys() {
	Hook := InputHook("V L0 I")
	_WKA_With(Body)
	Body(Rig) {
		global ActivitySimulation, AwakeInputHook
		_WKA_Running(Rig)
		AwakeInputHook := Hook
		Replace(Key, *) {
			AwakeInputHook := _WKA_Hook(Rig)
			return false
		}
		UpdaterDoubles_With([[GetKeyState, Replace]], () => AwakeCancelOnKeypress(Hook, 0x41, 0x1E))
		AssertTrue(ActivitySimulation, "a key of a replaced observer cancels nothing")
	}
}
Test("keep-awake: a key of a replaced observer does not end its successor", _WKA_ReplacedWhileReadingKeys)

_WKA_IgnoredModifiers() {
	for _, VirtualKey in [0x11, 0x12, 0x5B, 0x5C, 0xA2, 0xA3, 0xA4, 0xA5]
		AssertTrue(AwakeIsIgnoredModifierKey(VirtualKey, 0), "vk " . VirtualKey)
	AssertTrue(AwakeIsIgnoredModifierKey(0xE9, KS_AltGrScanCode()), "the layout's AltGr by its scan code")
	for _, VirtualKey in [0, 0x10, 0x41, 0xA0]
		AssertFalse(AwakeIsIgnoredModifierKey(VirtualKey, 0), "vk " . VirtualKey)
}
Test("keep-awake: Ctrl, Alt, Win and AltGr never end the session alone", _WKA_IgnoredModifiers)

; tests/unit/core/lifecycle/engine/test_boot_hotkey_window_states.ahk

; ==============================================================================
; MODULE: Boot Hotkey Window State Tests
; DESCRIPTION:
; What the window answers at each of its three stages, the message of a call out
; of turn, and how the process's real suspension is read. Its cost and its place
; in the boot are in test_boot_hotkey_window.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; What Body threw, "" when it returned.
_BHS_Thrown(Body) {
	try Body.Call()
	catch as Err
		return Err.Message
	return ""
}

_BHS_EachStageAnswers() {
	for AlreadySuspended in [false, true] {
		State := BootHotkeyWindowNew(), Asked := []
		Record := (Value) => Asked.Push(Value)
		AssertEqual("idle", State["stage"])
		AssertEqual(0, State["took_suspend"])
		AssertEqual(0, BootHotkeyWindowIsOpen(State))
		AssertEqual(0, BootHotkeyWindowHoldsSuspend(State))
		AssertEqual(0, BootHotkeyWindowIsOver(State), "no key is served before the window")
		AssertEqual("The boot hotkey window is idle, not open.", _BHS_Thrown(BootHotkeyWindowClose.Bind(State, Record)))
		AssertEqual("idle", State["stage"], "a refused close changes nothing")

		AssertEqual(!AlreadySuspended, BootHotkeyWindowOpen(State, Record, _BHS_Same.Bind(AlreadySuspended)))
		AssertEqual(1, BootHotkeyWindowIsOpen(State))
		AssertEqual(!AlreadySuspended, BootHotkeyWindowHoldsSuspend(State), "only its own suspension is the window's")
		AssertEqual(0, BootHotkeyWindowIsOver(State))
		AssertEqual(AlreadySuspended ? 0 : 1, Asked.Length)
		AssertEqual("The boot hotkey window is open, not idle.",
			_BHS_Thrown(BootHotkeyWindowOpen.Bind(State, Record, _BHS_Same.Bind(false))))

		AssertEqual(!AlreadySuspended, BootHotkeyWindowClose(State, Record))
		AssertEqual("closed", State["stage"])
		AssertEqual(0, BootHotkeyWindowIsOpen(State))
		AssertEqual(0, BootHotkeyWindowHoldsSuspend(State), "after the window a suspension is a pause")
		AssertEqual(1, BootHotkeyWindowIsOver(State))
		AssertEqual(AlreadySuspended ? 0 : 2, Asked.Length)
		if !AlreadySuspended {
			AssertEqual(1, Asked[1], "the window suspends")
			AssertEqual(0, Asked[2], "then lifts")
		}
		AssertEqual("The boot hotkey window is closed, not idle.",
			_BHS_Thrown(BootHotkeyWindowOpen.Bind(State, Record, _BHS_Same.Bind(false))))
		AssertEqual("The boot hotkey window is closed, not open.", _BHS_Thrown(BootHotkeyWindowClose.Bind(State, Record)))
	}
}
_BHS_Same(Value) => Value
Test("boot hotkey window: each stage has its own answers (boot-hotkey-window-states)", _BHS_EachStageAnswers)

_BHS_TheRealSuspensionIsRead() {
	WasSuspended := A_IsSuspended
	try {
		Suspend(true)
		AssertEqual(1, _BootHotkeyWindowIsSuspended())
		AssertEqual(0, BootHotkeyWindowOpen(BootHotkeyWindowNew()), "a process already suspended stays its own")
		AssertEqual(1, A_IsSuspended)
		Suspend(false)
		AssertEqual(0, _BootHotkeyWindowIsSuspended())
		State := BootHotkeyWindowNew()
		AssertEqual(1, BootHotkeyWindowOpen(State))
		AssertEqual(1, A_IsSuspended, "the window really suspends the hotkeys")
		AssertEqual(1, BootHotkeyWindowClose(State))
		AssertEqual(0, A_IsSuspended, "and really lifts them")
	} finally Suspend(WasSuspended)
}
Test("boot hotkey window: the process's own suspension is read and set (boot-hotkey-window-states)",
	_BHS_TheRealSuspensionIsRead)

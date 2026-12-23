; tests/unit/gestures/engine/actions/test_radio_actions.ahk

; ==============================================================================
; MODULE: Radio Actions (Windows)
; DESCRIPTION:
; Checks the hidden worker each radio action starts: its program, the radio kind
; it names and the shape of its script. The radios themselves are a hardware
; check (TODO-tests-windows.md).
;
; ROOT CAUSE ENCODED:
; The worker's script is one argument: a line break in it would split the command
; line, and a placeholder left in it would make PowerShell compare each radio
; with « {1} » and report that the computer has none.
; ==============================================================================

#Requires AutoHotkey v2.0

class _RadioActionsFake {
	Calls := []
	SpawnObserved(Executable, Args, OnDone) {
		this.Calls.Push({ Executable: Executable, Args: Args })
		return true
	}
}

_RDA_WorkerNamesItsRadio() {
	global GESTURE_ACTIONS
	for Action, Kind in Map("wifi_toggle", "WiFi", "bluetooth_toggle", "Bluetooth") {
		Fake := _RadioActionsFake()
		AssertTrue(GestureSysRadioToggle(Action, Fake))
		AssertEqual(ShellRunner_WinPsPath(), Fake.Calls[1].Executable)
		Script := Fake.Calls[1].Args[Fake.Calls[1].Args.Length]
		AssertTrue(InStr(Script, "$_.Kind -eq '" . Kind . "'", true) > 0, Action . " switches its own radio: " . Script)
		AssertFalse(RegExMatch(Script, "\{\d\}|[\r\n]") > 0, "no placeholder and no line break is left")
		AssertTrue(GESTURE_ACTIONS.Has(Action), Action . " must be a registered action")
	}
}
Test("radio actions: each worker names its own radio on one line (radio-actions)", _RDA_WorkerNamesItsRadio)

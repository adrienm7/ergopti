; tests/unit/shortcuts/engine/system_native/test_sysa3_radio.ahk

; ==============================================================================
; MODULE: Radio Actions, script and outcomes (Windows)
; DESCRIPTION:
; What the Wi-Fi and Bluetooth workers are told to do, and what the user reads in
; the log when one cannot start or ends. PowerShell is never started.
; ==============================================================================

#Requires AutoHotkey v2.0

; Toggles one radio with no adapter passed in. Returns { Answer, Lines, Power }.
_SysA3_Radio(Action, Power) {
	Result := { Answer: "", Power: Power }
	Body() {
		Result.Lines := _SysA3_Logged(() => Result.Answer := GestureSysRadioToggle(Action))
	}
	_SysA3_WithNative(Power.Stubs(), Body)
	return Result
}

_SysA3_RadioStarts() {
	Power := _SysA3Power()
	Result := _SysA3_Radio("wifi_toggle", Power)
	AssertEqual(true, Result.Answer)
	AssertContains(Power.Calls[1], GestureRadioScript("wifi_toggle"))
	AssertEqual(1, _SysA3_Count(Result.Lines, "INFO", "wifi_toggle was requested."))

	Power := _SysA3Power()
	Power.Spawns := false
	Result := _SysA3_Radio("bluetooth_toggle", Power)
	AssertEqual(false, Result.Answer)
	AssertEqual(1, _SysA3_Count(Result.Lines, "ERROR", "bluetooth_toggle: its PowerShell worker did not start."))
	AssertEqual(0, _SysA3_Count(Result.Lines, "INFO", "was requested"))

	Power := _SysA3Power()
	Power.Failure := "blocked by policy"
	Result := _SysA3_Radio("wifi_toggle", Power)
	AssertEqual(false, Result.Answer)
	AssertEqual(1, _SysA3_Count(Result.Lines, "ERROR", "wifi_toggle could not start: blocked by policy"))
}
Test("radio actions: a worker that cannot start is reported (sysa3-radio)", _SysA3_RadioStarts)

; The statements the radio logic rests on: each must be its own statement, and a
; computer without the radio must leave with the code the driver reads.
_SysA3_RadioScript() {
	Script := GestureRadioScript("bluetooth_toggle")
	AssertContains(Script, "if ($radios.Count -eq 0) { exit 3 }")
	AssertContains(Script, "$ErrorActionPreference = 'Stop'; [void]")
	AssertContains(Script, "$wanted = if ($radios[0].State -eq 'On') { 'Off' } else { 'On' }; foreach")
}
Test("radio actions: the worker leaves with the code of a missing radio (sysa3-radio)", _SysA3_RadioScript)

_SysA3_RadioExit() {
	Power := _SysA3Power()
	_SysA3_Radio("wifi_toggle", Power)
	OnDone := Power.Observers[1]
	Done := _SysA3_Logged(() => OnDone.Call(0, ""))
	AssertEqual(1, Done.Length)
	AssertEqual(1, _SysA3_Count(Done, "INFO", "wifi_toggle: done."))
	Absent := _SysA3_Logged(() => OnDone.Call(3, ""))
	AssertEqual(1, Absent.Length)
	AssertEqual(1, _SysA3_Count(Absent, "WARNING", "wifi_toggle: this computer has no such radio."))
	Failed := _SysA3_Logged(() => OnDone.Call(1, "`r`n Radio access: DeniedByUser `t`r`n"))
	AssertEqual(1, Failed.Length)
	AssertEqual(1, _SysA3_Count(Failed, "ERROR", "wifi_toggle failed (1): Radio access: DeniedByUser"))
	AssertFalse(InStr(Failed[1], "DeniedByUser `t") > 0, "the output is trimmed")
	Silent := _SysA3_Logged(() => OnDone.Call(7))
	AssertTrue(RegExMatch(Silent[1], "wifi_toggle failed \(7\): \s*$") > 0, "no output adds nothing: " . Silent[1])
}
Test("radio actions: the worker's exit says what happened (sysa3-radio)", _SysA3_RadioExit)

_SysA3_RegisteredRadio() {
	for Action, Kind in Map("wifi_toggle", "WiFi", "bluetooth_toggle", "Bluetooth") {
		Power := _SysA3Power()
		_SysA3_RunRegistered(Action, Power)
		AssertEqual(1, Power.Calls.Length, Action)
		AssertContains(Power.Calls[1], "$_.Kind -eq '" . Kind . "'")
		_SysA3_PausedRegistered(Action, _SysA3Power())
	}
}
Test("radio actions: each registered action switches its own radio (sysa3-radio)", _SysA3_RegisteredRadio)

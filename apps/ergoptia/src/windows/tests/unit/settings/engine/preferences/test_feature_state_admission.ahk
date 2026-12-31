; tests/unit/settings/engine/preferences/test_feature_state_admission.ahk

; ==============================================================================
; MODULE: Feature State Admission
; DESCRIPTION:
; Whose value wins when config.toml holds one the driver no longer reads,
; checked in an isolated process without the hotstring engine.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\long_temp.ahk





_FSM_RunHarness() {
	Harness := A_ScriptDir . "\fixtures\settings\feature_state_admission_smoke.ahk"
	Report := TestLongTemp() . "\feature_state_admission_" . A_ScriptHwnd . "_" . A_TickCount . ".txt"
	Command := ""
	for Part in [A_AhkPath, Harness, Report]
		Command .= Chr(34) . Part . Chr(34) . " "
	try {
		ExitCode := RunWait(Command, A_ScriptDir, "Hide")
		AssertEqual("ok", FileExist(Report) ? FileRead(Report, "UTF-8") : "no report")
		AssertEqual(0, ExitCode)
	} finally {
		if FileExist(Report)
			FileDelete(Report)
	}
}
Test("feature state: an outdated setting is its default, never a setting turned off (feature-state-admission)",
	_FSM_RunHarness)

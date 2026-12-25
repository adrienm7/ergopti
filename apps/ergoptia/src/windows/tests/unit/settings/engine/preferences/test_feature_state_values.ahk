; tests/unit/settings/engine/preferences/test_feature_state_values.ahk

; ==============================================================================
; MODULE: Feature State Value Admission
; DESCRIPTION:
; Which stored values the boot accepts, refuses or reads as absent, and what a
; category gate answers, checked in an isolated process with the real readers.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\long_temp.ahk





_FSV_RunHarness() {
	Harness := A_ScriptDir . "\support\feature_state_values_smoke.ahk"
	Report := TestLongTemp() . "\feature_state_values_" . A_ScriptHwnd . "_" . A_TickCount . ".txt"
	try {
		ExitCode := RunWait(Chr(34) . A_AhkPath . Chr(34) . " " . Chr(34) . Harness
			. Chr(34) . " " . Chr(34) . Report . Chr(34), A_ScriptDir, "Hide")
		Text := FileExist(Report) ? FileRead(Report, "UTF-8") : "no report"
		AssertEqual("ok", Text)
		AssertEqual(0, ExitCode)
	} finally {
		if FileExist(Report)
			FileDelete(Report)
	}
}
Test("feature state: stored values are admitted, refused or read as absent (feature-state-values)",
	_FSV_RunHarness)

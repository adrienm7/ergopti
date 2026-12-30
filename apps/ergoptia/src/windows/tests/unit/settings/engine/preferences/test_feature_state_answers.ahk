; tests/unit/settings/engine/preferences/test_feature_state_answers.ahk

; ==============================================================================
; MODULE: Feature State Boot Answers
; DESCRIPTION:
; What the boot tables hold before a configuration is read, and what a stored,
; an absent and an outdated setting become, checked in an isolated process with
; the real readers.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\long_temp.ahk





_FSN_RunHarness(Mode) {
	Harness := A_ScriptDir . "\fixtures\settings\feature_state_answers_smoke.ahk"
	Report := TestLongTemp() . "\feature_state_answers_" . A_ScriptHwnd . "_" . A_TickCount . ".txt"
	Command := ""
	for Part in [A_AhkPath, Harness, Report]
		Command .= Chr(34) . Part . Chr(34) . " "
	try {
		ExitCode := RunWait(Command . Mode, A_ScriptDir, "Hide")
		AssertEqual("ok", FileExist(Report) ? FileRead(Report, "UTF-8") : "no report")
		AssertEqual(0, ExitCode)
	} finally {
		if FileExist(Report)
			FileDelete(Report)
	}
}
Test("feature state: every setting is the stored one, or its default (feature-state-answers)",
	_FSN_RunHarness.Bind(""))
Test("feature state: the tables stand alone before the boot owns a folder (feature-state-answers)",
	_FSN_RunHarness.Bind("alone"))

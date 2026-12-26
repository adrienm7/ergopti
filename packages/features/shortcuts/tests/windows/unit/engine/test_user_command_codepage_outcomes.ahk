; tests/unit/shortcuts/engine/test_user_command_codepage_outcomes.ahk

; ==============================================================================
; MODULE: User Command Code Page Program (Windows)
; DESCRIPTION:
; Runs a real hidden command from a profile folder that holds a program named
; like the one switching the console to UTF-8.
;
; ROOT CAUSE ENCODED:
; The shell line named chcp with no folder, so cmd.exe looked for it in the
; command's starting folder, the user's profile, then along PATH. A file of that
; name ran instead, and a PATH without System32 left the console in its OEM code
; page, where accented output is refused as not being text.
; ==============================================================================

#Requires AutoHotkey v2.0

_A4CodePageBody(Profile, Records) {
	global _UserActionPorts, GestureActionParameters, _UserCommandEntries
	Copied := [], Notices := []
	_UserActionPorts := Map("notify", (Text) => Notices.Push(Text),
		"copy", (Text) => (Copied.Push(Text), true), "type", (*) => false,
		"open_terminal", (*) => false, "shell_open", (*) => false)
	GestureActionParameters := Map(GestureActionParameterKey("a4_codepage", "run_command"),
		UserActionSpellCommand("echo done", "hidden", "copy"))
	EnvSet("USERPROFILE", Profile)
	AssertTrue(UserActions_RunCommand("a4_codepage"))
	Started := A_TickCount
	while _UserCommandEntries.Has("a4_codepage") && TickElapsed64(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(20)  ; host-bound: the real cmd.exe ends when Windows says so
	AssertFalse(_UserCommandEntries.Has("a4_codepage"), "the command ends")
	AssertEqual("done ", RTrim(Copied[1], " ") . " ", "its output is delivered")
	AssertFalse(FileExist(Profile . "\ran.txt"), "no file of the profile stands in for a Windows program")
}

_A4CodePageProgram() {
	global _UserActionPorts, GestureActionParameters
	Saved := [_UserActionPorts, GestureActionParameters, EnvGet("USERPROFILE")]
	Profile := A_Temp . "\ergopti_a4_profile_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Profile)
	try {
		FileAppend('@echo ran>"%~dp0ran.txt"`r`n', Profile . "\chcp.bat", "UTF-8-RAW")
		_A4CodePageBody(Profile, _A4Logs())
	} finally {
		_A4Unstub()
		UserActions_StopCommands()
		_UserActionPorts := Saved[1], GestureActionParameters := Saved[2]
		EnvSet("USERPROFILE", Saved[3])
		DirDelete(Profile, true)
	}
}
Test("user command: the UTF-8 switch is Windows' own program (user-command-codepage)", _A4CodePageProgram)

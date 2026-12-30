; tests/unit/diagnostics/ui/test_log_openers_commands.ahk

; ==============================================================================
; MODULE: Log Opener Command Tests (Windows)
; DESCRIPTION:
; The exact program and file each Debug row hands to Windows, and the click that
; opens nothing because the log cannot be made current.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Commands =======
; ===========================
; ===========================

_LOC_FolderBody() {
	global _LogsDir
	Saved := _LogsDir
	Root := _LEX_Folder("openers")
	Launched := []
	try {
		_LogsDir := Root . "logs\"
		Launch := (Command) => Launched.Push(Command)
		AssertTrue(LogOpeners_OpenFolder(Launch))
		AssertTrue(DirExist(LoggerLogsDir()) != "", "the folder is created on first use")
		AssertEqual('"' . A_WinDir . '\explorer.exe" "' . LoggerLogsDir() . '"', Launched[1])
		AssertTrue(LogOpeners_OpenTodayLog(Launch))
		AssertEqual(ShellRunner_SystemProgramCommand("notepad.exe", '"' . LoggerTodayLogPath() . '"'), Launched[2])
		AssertContains(Launched[2], 'notepad.exe" "')
	} finally {
		_LogsDir := Saved
		DirDelete(Root, true)
	}
}
Test("log openers: each row opens its own file by an absolute program (log-openers-command)", _LEX_Isolated.Bind(_LOC_FolderBody))

_LOC_RefusedBody() {
	Launched := [], Notified := []
	Launch := (Command) => Launched.Push(Command)
	Ports := Map("flush", (*) => false, "settled", () => true)
	AssertFalse(LogOpeners_OpenTodayLog(Launch, Ports), "a log missing its last lines is not opened")
	AssertFalse(LogOpeners_OpenTodayErrors(Launch, _LEX_Recorder.Bind(Notified, 1), Ports))
	AssertEqual(0, Launched.Length)
	AssertEqual(0, Notified.Length, "and no notice claims that nothing warned")
}
Test("log openers: a log that cannot be flushed opens nothing (log-openers-flush)", _LEX_Isolated.Bind(_LOC_RefusedBody))

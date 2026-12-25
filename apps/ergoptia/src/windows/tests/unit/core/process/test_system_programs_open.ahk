; tests/unit/core/process/test_system_programs_open.ahk

; ==============================================================================
; MODULE: Opening A Folder Or A File In Explorer Tests
; DESCRIPTION:
; Explorer is started by its own path, never by a search a planted program could
; answer, with the folder or the file quoted whole. What names nothing is
; refused in words instead of opening the user's documents.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk

_SPO_Started(Fn, Path) {
	Started := []
	UpdaterDoubles_With([[Run, (Command, *) => Started.Push(Command)]], () => Fn(Path))
	AssertEqual(1, Started.Length)
	return Started[1]
}

_SPO_Refusal(Fn) {
	try
		Fn()
	catch as Err
		return Type(Err) . ": " . Err.Message . " " . Err.Extra
	return "nothing"
}

_SPO_Opens() {
	Explorer := '"' . A_WinDir . '\explorer.exe" '
	AssertEqual(Explorer . '"C:\a b\c"', _SPO_Started(ShellRunner_OpenFolder, "C:\a b\c"))
	AssertEqual(Explorer . '/select,"C:\a b\c.txt"', _SPO_Started(ShellRunner_RevealFile, "C:\a b\c.txt"))
}
Test("system programs: a folder opens and a file is shown selected", _SPO_Opens)

_SPO_Refuses() {
	Started := 0
	UpdaterDoubles_With([[Run, (*) => Started += 1]], Check)
	Check() {
		for Pair in [[ShellRunner_OpenFolder, "A folder to open is a nonempty path."], [ShellRunner_RevealFile, "A file to show is a nonempty path."]] {
			AssertEqual("ValueError: " . Pair[2] . " ", _SPO_Refusal(Pair[1].Bind("")))
			AssertEqual("ValueError: " . Pair[2] . " Array", _SPO_Refusal(Pair[1].Bind([])), "the wrong kind is named")
		}
		AssertEqual("ValueError: A system program is named by a plain .exe file name. a.txt", _SPO_Refusal(() => ShellRunner_SystemProgramPath("a.txt")))
		AssertEqual("ValueError: A system program is named by a plain .exe file name. Map", _SPO_Refusal(() => ShellRunner_SystemProgramPath(Map())))
		AssertEqual("TypeError: System program arguments must be a string. Integer", _SPO_Refusal(() => ShellRunner_SystemProgramCommand("cmd.exe", 5)))
	}
	AssertEqual(0, Started, "nothing is started")
	AssertEqual(A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe", ShellRunner_WinPsPath())
}
Test("system programs: what names nothing is refused in words", _SPO_Refuses)

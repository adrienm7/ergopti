; tests/unit/diagnostics/tools/diagnostic_child.ahk

; ==============================================================================
; MODULE: Bounded Diagnostic Child
; DESCRIPTION:
; Runs one AutoHotkey script of the diagnostics tools as a child process, with
; its standard streams in a file, and ends it when it outlives its bound: a
; script stopped on an error dialog must fail the case, never hang the suite.
; ==============================================================================

#Requires AutoHotkey v2.0

; @param Script {String} Script to run. @param Arguments {Array} Its arguments.
; @param Folder {String} Existing private folder that receives the output.
; @returns {Object} Exit (code), Output (standard output and error), Ended.
DiagnosticChild_Run(Script, Arguments, Folder, TimeoutMs := TEST_NATIVE_SETTLE_TIMEOUT_MS) {
	static GENERIC_WRITE := 0x40000000, CREATE_ALWAYS := 2, STARTF_USESTDHANDLES := 0x100
	static CREATE_NO_WINDOW := 0x08000000
	Line := '"' . A_AhkPath . '" /ErrorStdOut "' . Script . '"'
	for Argument in Arguments
		Line .= ' "' . Argument . '"'
	Path := Folder . "\output.txt"
	Inherit := Buffer(A_PtrSize == 8 ? 24 : 12, 0)
	NumPut("UInt", Inherit.Size, Inherit)
	NumPut("Int", 1, Inherit, A_PtrSize == 8 ? 16 : 8)
	File := DllCall("CreateFileW", "WStr", Path, "UInt", GENERIC_WRITE, "UInt", 3,
		"Ptr", Inherit, "UInt", CREATE_ALWAYS, "UInt", 0, "Ptr", 0, "Ptr")
	if File == -1
		throw OSError(A_LastError, "CreateFile " . Path)
	Startup := Buffer(A_PtrSize == 8 ? 104 : 68, 0)
	NumPut("UInt", Startup.Size, Startup)
	NumPut("UInt", STARTF_USESTDHANDLES, Startup, A_PtrSize == 8 ? 60 : 44)
	NumPut("Ptr", File, Startup, A_PtrSize == 8 ? 88 : 60)
	NumPut("Ptr", File, Startup, A_PtrSize == 8 ? 96 : 64)
	Info := Buffer(A_PtrSize == 8 ? 24 : 16, 0)
	Command := Buffer(StrPut(Line, "UTF-16") * 2, 0)
	StrPut(Line, Command, "UTF-16")
	Started := DllCall("CreateProcessW", "Ptr", 0, "Ptr", Command, "Ptr", 0, "Ptr", 0,
		"Int", true, "UInt", CREATE_NO_WINDOW, "Ptr", 0, "Ptr", 0, "Ptr", Startup, "Ptr", Info)
	Failure := A_LastError
	DllCall("CloseHandle", "Ptr", File)
	if !Started
		throw OSError(Failure, "CreateProcess " . Script)
	Process := NumGet(Info, 0, "Ptr")
	DllCall("CloseHandle", "Ptr", NumGet(Info, A_PtrSize, "Ptr"))
	Ended := DllCall("WaitForSingleObject", "Ptr", Process, "UInt", TimeoutMs, "UInt") == 0
	if !Ended {
		DllCall("TerminateProcess", "Ptr", Process, "UInt", 259)
		DllCall("WaitForSingleObject", "Ptr", Process, "UInt", 5000, "UInt")
	}
	Code := 0
	DllCall("GetExitCodeProcess", "Ptr", Process, "UInt*", &Code)
	DllCall("CloseHandle", "Ptr", Process)
	return { Exit: Code, Output: FileRead(Path, "UTF-8"), Ended: Ended }
}

; A script of the Windows diagnostics, by its file name.
DiagnosticChild_Tool(Name) => RepoPaths.Abs("tools") . "\diagnostics\windows\" . Name

; A private folder for one case; the caller removes it.
DiagnosticChild_Folder(Name) {
	static Ordinal := 0
	Ordinal += 1
	Folder := A_Temp . "\" . Name . "_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount . "_" . Ordinal
	DirCreate(Folder)
	return Folder
}

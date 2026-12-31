; tests/fixtures/metrics/transfer/adapters_body.ahk

; ==============================================================================
; MODULE: Transfer Adapter Child
; DESCRIPTION:
; Whose an old temporary file is, to the very tick, over a Windows whose clocks and
; processes the case chooses, and a link the listing of a folder leaves out: a host
; that makes no link runs it too.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/adapters/left_files.ahk
#Include ../../../../metrics/adapters/transfer_files.ahk

global HOME := A_Temp . "\ergopti_adapters_child_" . A_ScriptHwnd

class Windows {
	; Times in 100 ns, 0 where Windows refuses to answer; ticks in milliseconds.
	static written := 0, started := 0, now := 0, ticks := 0
}

DllCall(Name, Args*) {
	switch RegExReplace(Name, "^.*\\") {
		case "GetFileAttributesExW": return Windows.written ? NumPut("Int64", Windows.written, Args[6], 20) : 0
		case "GetSystemTimeAsFileTime": return NumPut("Int64", Windows.now, Args[2])
		case "GetTickCount64": return Windows.ticks
		case "OpenProcess": return Called("open", Args[2], Args[4], Args[6])
		case "GetProcessTimes": return Times(Args[2], Args[4], [Args[4].Ptr, Args[6], Args[8], Args[10]])
		case "CloseHandle": return Called("close", Args[2])
		case "IsWindow": return Args[2] == 5
		case "FindFirstFileW", "FindClose": return 5
	}
	return 0
}

; Four times of eight bytes, each with a place of its own inside the buffer.
Times(Process, Memory, Places) {
	Called("times", Process)
	for Place in Places {
		if Place < Memory.Ptr || Place + 8 > Memory.Ptr + Memory.Size
			throw Error("time " . A_Index . " is written outside the buffer")
		for Other in Places
			if Other != Place && Abs(Other - Place) < 8
				throw Error("two times share their bytes")
	}
	return Windows.started ? NumPut("Int64", Windows.started, Memory) : 0
}

ProcessExist(ProcessId) => ProcessId == 7 ? 7 : 0
; Windows marks a link with this letter.
InStr(Attributes, Letter) => Letter == "L" ? A_LoopFileName == "linked.toml" : 0

Reset() {
	Windows.written := 0, Windows.started := 0, Windows.now := 0, Windows.ticks := 0
	Child.answers["open"] := 9
}

; This computer started at 100000.
Case_Owner() {
	Windows.now := 130000, Windows.ticks := 3
	Same(100000, KL_LeftFiles_Boot())
	; The file's time, its process's start, whether nobody owns it
	for Row in [[99999, 99999, 0], [99999, 99998, 0], [99999, 100000, 1], [99999, 0, 1], [100000, 100001, 0], [0, 100001, 0]] {
		Windows.written := Row[1], Windows.started := Row[2]
		Same(Row[3], KL_LeftFiles_OwnerIsGone("file", 7) ? 1 : 0, "file " . A_Index)
	}
	Same(true, KL_LeftFiles_OwnerIsGone("file", 8), "no such process")
}

Case_Written() {
	Windows.written := 0x0123456789ABCDEF
	Same(0x0123456789ABCDEF, KL_LeftFiles_Written("file"))
	Windows.written := 0
	Same(0, KL_LeftFiles_Written("file"))
}

Case_Started() {
	Windows.started := 0x0123456789ABCDEF
	Same(0x0123456789ABCDEF, KL_LeftFiles_Started(7))
	Same("open 4096 0 7, times 9, close 9", Calls(), "it asks for nothing but to look, for itself alone")
	Windows.started := 0
	Same(0, KL_LeftFiles_Started(7))
	Same("open 4096 0 7, times 9, close 9", Calls())
	Child.answers["open"] := 0
	Same(0, KL_LeftFiles_Started(7))
	Same("open 4096 0 7", Calls(), "a process that is not opened is not asked")
}

Case_Writer() {
	Same("1 0 0", KL_LeftFiles_WriterIsGone(0xFFFFFFFF) . " " . KL_LeftFiles_WriterIsGone(5) . " " . KL_LeftFiles_WriterIsGone(0x100000000),
		"a number no window can have proves nothing")
}

Case_Linked() {
	DirCreate(HOME)
	try {
		FileAppend("1", HOME . "\linked.toml"), FileAppend("2", HOME . "\mine.toml")
		Names := KL_TransferFiles_Names(HOME, "F")
		Same("1 mine.toml", Names.Length . " " . Names[1])
	} finally DirDelete(HOME, true)
}

SetTimer(() => ExitApp(3), 10000)
Child_RunCases(Reset, Case_Owner, Case_Written, Case_Started, Case_Writer, Case_Linked)

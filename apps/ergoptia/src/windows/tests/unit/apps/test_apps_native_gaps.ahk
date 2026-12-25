; tests/unit/apps/test_apps_native_gaps.ahk

; ==============================================================================
; MODULE: Bundled Apps Adapters (Windows)
; DESCRIPTION:
; The operating-system calls of apps/adapters/bundled_apps_native.ahk and
; apps/adapters/launcher.ahk on real temporary files and processes: what moves
; over what, how an icon location is numbered, how an argument is quoted and
; how a launch failure is named without its target.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk

_NAG_Dir() {
	static Serial := 0
	Dir := TestLongTemp() . "\nag_" . A_TickCount . "_" . (++Serial)
	DirCreate(Dir)
	return Dir
}

TestAppsNative_BytesAndPublication() {
	One := BundledAppsNative_RandomBytes(32)
	Two := BundledAppsNative_RandomBytes(32)
	AssertEqual(32, One.Size)
	AssertFalse(_Encryptor_Matches(One.Ptr, One.Size, Two), "random bytes differ")
	Target := Buffer(4, 7)
	Source := Buffer(4, 9)
	BundledAppsNative_Copy(Target.Ptr, Source.Ptr, 0)
	AssertEqual(7, NumGet(Target, 0, "UChar"))
	BundledAppsNative_Copy(Target.Ptr, Source.Ptr, 1)
	AssertTrue(NumGet(Target, 0, "UChar") == 9 && NumGet(Target, 1, "UChar") == 7)
	Dir := _NAG_Dir()
	try {
		FileAppend("new", Dir . "\stage")
		FileAppend("old", Dir . "\target")
		AssertFalse(BundledAppsNative_PublishNew(Dir . "\stage", Dir . "\target"))
		AssertEqual("old", FileRead(Dir . "\target"))
		AssertTrue(BundledAppsNative_PublishNew(Dir . "\stage", Dir . "\fresh"))
		AssertEqual("new", FileRead(Dir . "\fresh"))
		AssertFalse(FileExist(Dir . "\stage") != "")
		AssertTrue(BundledAppsNative_ReplaceFile(Dir . "\fresh", Dir . "\target"))
		AssertEqual("new", FileRead(Dir . "\target"))
		AssertFalse(BundledAppsNative_ReplaceFile(Dir . "\absent", Dir . "\target"))
	} finally DirDelete(Dir, true)
}
Test("apps adapters: bytes are copied and files published as asked (bundled-apps)", TestAppsNative_BytesAndPublication)

TestAppsNative_IconNumbers() {
	Split(Location) {
		_BundledAppsNative_SplitIconLocation(Location, &File, &Number)
		return File . "|" . Number
	}
	AssertEqual("C:\a.dll|1", Split("C:\a.dll,0"))
	AssertEqual("C:\a,1.dll|4", Split("C:\a,1.dll,3"))
	AssertEqual("C:\a.dll|-5", Split("C:\a.dll,-5"))
	for Location in ["C:\a.dll", "C:\a.dll,", "C:\a.dll,x"] {
		Value := Location
		AssertThrows(() => Split(Value), Value)
	}
	for Pair in [["", 0], [1, 0], [3, 2], [-5, -5], [0, 0]]
		AssertEqual(Pair[2], _BundledAppsNative_IconIndex(Pair[1]), "icon number " . Pair[1])
	Dir := _NAG_Dir()
	try {
		Target := A_WinDir . "\System32\notepad.exe"
		BundledAppsNative_WriteShortcut(Dir . "\a.lnk", Map("target", Target))
		Read := BundledAppsNative_ReadShortcut(Dir . "\a.lnk")
		AssertTrue(Read["arguments"] == "" && Read["icon"] == "")
		AssertEqual(StrLower(Target), StrLower(Read["target"]))
	} finally DirDelete(Dir, true)
}
Test("apps adapters: icon locations are numbered from zero (bundled-apps)", TestAppsNative_IconNumbers)

TestAppsNative_Start() {
	Dir := _NAG_Dir()
	try {
		Script := Dir . "\echo args.ahk"
		FileAppend('out := ""`nfor a in A_Args`n`tout .= "[" a "]"`nFileAppend(out, A_ScriptDir "\out.txt", "UTF-8-RAW")`n',
			Script, "UTF-8")
		Pid := BundledAppsNative_Start(A_AhkPath, ["/ErrorStdOut", Script, "a b", "c\", 'q"r', "", 5])
		AssertTrue(Pid > 0)
		ProcessWaitClose(Pid, 20) ; host-bound: the started interpreter must exit before its file is read
		AssertEqual('[a b][c\][q"r][][5]', FileRead(Dir . "\out.txt", "UTF-8"), "each argument arrives whole")
		AssertEqual("", BundledAppsNative_CommandLine([]))
		AssertEqual('"" x', BundledAppsNative_CommandLine(["", "x"]))
	} finally DirDelete(Dir, true)
}
Test("apps adapters: a started program receives its arguments whole (bundled-apps)", TestAppsNative_Start)

TestAppsLauncher_NamesAndQuoting() {
	Names := [['"C:\a b\tool.exe"', "tool.exe"], ["mailto:me@example.com?body=private", "mailto:"],
		["ms-settings:display", "ms-settings:"], ["https://example.com/private", "https:"], ["notepad.exe", "notepad.exe"],
		["C:\folder\", "unknown"], ["", "unknown"],
		; Windows accepts forward slashes: the directory must not reach a log or a message.
		["C:/Users/someone/tool.exe", "tool.exe"], ["//server/share/tool.exe", "tool.exe"]]
	for Pair in Names
		AssertEqual(Pair[2], AL_ProgramName(Pair[1]), Pair[1])
	Quoted := [["", '""'], ["plain\", "plain\"], ["a b", '"a b"'], ["a`tb", '"a`tb"'], ["a`nb", '"a`nb"'],
		['a"b', '"a\"b"'], ['a\"b', '"a\\\"b"'], ["a b\", '"a b\\"'], ["a \ b", '"a \ b"']]
	for Pair in Quoted
		AssertEqual(Pair[2], AL_QuoteArgument(Pair[1]))
	AssertThrows(() => AL_QuoteArgument(3))
	AssertEqual("", _AL_Backslashes(0))
	AssertEqual("\\\", _AL_Backslashes(3))
	for Argv in ["x", []] {
		Value := Argv
		AssertThrows(() => AL_LaunchArgvStrict(Value))
	}
}
Test("apps adapters: a launch is named by its program only and quoted exactly (bundled-apps)",
	TestAppsLauncher_NamesAndQuoting)

TestAppsLauncher_ProcessesAndServers() {
	; ProcessExist takes an identifier as well as a name.
	AssertTrue(AL_IsRunning(DllCall("Kernel32\GetCurrentProcessId", "UInt")) == true)
	AssertTrue(AL_IsRunning("nag_no_such_process.exe") == false)
	Dictionary := AL_ComApplication("Scripting.Dictionary")
	AssertTrue(IsObject(Dictionary))
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try
		Missing := AL_ComApplication("Nag.NoSuchServer")
	finally LoggerClearTestSink()
	AssertEqual("", Missing)
	AssertTrue(Lines.Length == 1 && InStr(Lines[1], "Nag.NoSuchServer") > 0, "the refusal is logged")
}
Test("apps adapters: a running process and an automation server are told apart (bundled-apps)",
	TestAppsLauncher_ProcessesAndServers)

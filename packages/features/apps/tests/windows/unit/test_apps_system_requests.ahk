; tests/unit/apps/test_apps_system_requests.ahk

; ==============================================================================
; MODULE: Bundled Apps System Requests (Windows)
; DESCRIPTION:
; What the bundled apps' adapters ask of Windows for random bytes, a copy and a
; shortcut, how they quote each argument, which text no program can receive, the
; launcher's port names, and that a plan names the family its marker revealed.
;
; FEATURES & RATIONALE:
; 1. A generator that refuses cannot be had from a healthy Windows, so its
;    answer is given by the one call that asks for it.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk

_ASR_Error(Body) {
	try Body.Call()
	catch as Err
		return Err
	return Error("no error")
}





; ==============================
; ==============================
; ======= 1/ Bytes asked =======
; ==============================
; ==============================

; A salt from a generator that failed would be the memory's old content.
TestAppsSystem_NoRandom() {
	static DENIED := 5, NOT_FOUND := 0xC0000225, SYSTEM_GENERATOR := 2
	Asked := []
	Refuse(Args*) {
		global A_LastError
		Asked.Push(Args)
		A_LastError := DENIED
		return NOT_FOUND
	}
	Seams := _TXM_Seams()
	try {
		Seams.Stub(DllCall, Refuse)
		Failure := _ASR_Error(() => BundledAppsNative_RandomBytes(8))
	} finally Seams.Restore()
	AssertEqual("Random bytes could not be generated: " . OSError(DENIED).Message, Failure.Message)
	AssertEqual(1, Asked.Length)
	AssertEqual(8, Asked[1][7], "as many bytes as wanted")
	AssertEqual(SYSTEM_GENERATOR, Asked[1][9], "from the system's own generator, with no other option")
}
Test("apps system: no salt is made without the system's generator (bundled-apps)", TestAppsSystem_NoRandom)

TestAppsSystem_NothingToCopy() {
	Asked := []
	Seams := _TXM_Seams()
	try {
		Seams.Stub(DllCall, (Args*) => Asked.Push(Args))
		BundledAppsNative_Copy(1, 2, 0)
		Empty := Asked.Length
		BundledAppsNative_Copy(1, 2, 3)
	} finally Seams.Restore()
	AssertEqual(0, Empty, "an empty text has no address to read")
	AssertEqual(1, Asked.Length)
	AssertEqual("1|2|3", Asked[1][3] . "|" . Asked[1][5] . "|" . Asked[1][7])
}
Test("apps system: nothing to copy asks nothing of Windows (bundled-apps)", TestAppsSystem_NothingToCopy)





; ====================================
; ====================================
; ======= 2/ Texts handed over =======
; ====================================
; ====================================

; The answer of Windows' own reader is the judge of each quoted line.
_ASR_ReadBack(Line) {
	Words := DllCall("Shell32\CommandLineToArgvW", "Str", "x.exe " . Line, "Int*", &Count := 0, "Ptr")
	try {
		AssertEqual(2, Count, "one argument: " . Line)
		return StrGet(NumGet(Words, A_PtrSize, "Ptr"), "UTF-16")
	} finally DllCall("Kernel32\LocalFree", "Ptr", Words, "Ptr")
}

TestAppsSystem_Quoting() {
	for Row in [["plain", "plain"], ["C:\dir\", "C:\dir\"], ["", '""'], ["a b", '"a b"'], ["a \ b", '"a \ b"'],
		["C:\a b\", '"C:\a b\\"'], ["C:\a b\\", '"C:\a b\\\\"'], ['say "x"', '"say \"x\""'],
		['a\"b', '"a\\\"b"'], ['a\\"b', '"a\\\\\"b"'], ["a`tb", '"a`tb"']] {
		AssertEqual(Row[2], BundledAppsNative_QuoteArg(Row[1]))
		AssertEqual(Row[1], _ASR_ReadBack(Row[2]), "Windows reads the same text back")
	}
}
Test("apps system: Windows reads each quoted argument back (bundled-apps)", TestAppsSystem_Quoting)

; A native command line ends at its first NUL: the program would receive a
; shorter text than the one it was given.
TestAppsSystem_NoNul() {
	Text := "a" . Chr(0) . "b"
	AssertEqual(3, StrLen(Text), "the fixture holds its NUL")
	Failure := _ASR_Error(() => AL_QuoteArgument(Text))
	AssertTrue(Failure is ValueError)
	AssertEqual("A native launch argument cannot contain NUL.", Failure.Message)
	Failure := _ASR_Error(() => AL_QuoteArgument(["a"]))
	AssertTrue(Failure is TypeError)
	AssertEqual("AL_QuoteArgument expects a string.", Failure.Message)
}
Test("apps system: a text that would arrive cut is refused (bundled-apps)", TestAppsSystem_NoNul)

; The port's methods have one name on the three systems; each finds its own function.
TestAppsSystem_LauncherPort() {
	AssertEqual(3, ADAPTER_APP_LAUNCHER.Count)
	AssertEqual(AL_Launch, ADAPTER_APP_LAUNCHER["launch"])
	AssertEqual(AL_LaunchWithArgs, ADAPTER_APP_LAUNCHER["launchWithArgs"])
	AssertEqual(AL_IsRunning, ADAPTER_APP_LAUNCHER["isRunning"])
}
Test("apps system: the launcher answers to the names of its port (bundled-apps)", TestAppsSystem_LauncherPort)

TestAppsSystem_ShortcutIcon() {
	Dir := TestLongTemp() . "\asr_" . A_TickCount
	DirCreate(Dir)
	try {
		Icons := A_WinDir . "\System32\shell32.dll"
		for Icon in [Icons . ",0", Icons . ",3", ""] {
			Link := Dir . "\" . A_Index . ".lnk"
			BundledAppsNative_WriteShortcut(Link, Map("target", A_ComSpec, "icon", Icon))
			AssertEqual(Icon, BundledAppsNative_ReadShortcut(Link)["icon"], "the icon is read back as it was given")
		}
	} finally DirDelete(Dir, true)
}
Test("apps system: a shortcut's icon is read back with its number (bundled-apps)", TestAppsSystem_ShortcutIcon)





; ==================================
; ==================================
; ======= 3/ Plan of a clone =======
; ==================================
; ==================================

; A renamed program is recognized by a file beside it, asked through the port.
TestAppsSystem_FamilyByMarker() {
	Shell := Map("executables", ["sh"], "markers", ["res/app.asar"], "arguments", [Map("value", "--u={profile}")])
	Catalogue := Map("detection_order", ["shell"], "profile_folder", "clones", "window_class_prefix", "pre-",
		"families", Map("shell", Shell))
	Plan(HasMarker) => AppCloner_Plan(Map("program", "C:\p\renamed.exe", "name", "Mine", "catalogue", Catalogue,
		"data_home", "C:\d", "roaming", "C:\r", "home", "C:\h", "programs", "C:\s", "has_marker", HasMarker,
		"taken", (*) => false))
	Known := Plan((Program, Marker) => Program == "C:\p\renamed.exe" && Marker == "res\app.asar")
	AssertEqual("shell", Known["family"])
	AssertEqual(true, Known["isolated"])
	AssertEqual("--u=" . Known["profile"], Known["arguments"])
	Unknown := Plan((*) => false)
	AssertEqual("native", Unknown["family"])
	AssertEqual(false, Unknown["isolated"])
}
Test("apps system: a renamed program is planned by the family of its files (bundled-apps)",
	TestAppsSystem_FamilyByMarker)

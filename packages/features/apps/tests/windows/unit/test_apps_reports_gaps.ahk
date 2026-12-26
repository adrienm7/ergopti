; tests/unit/apps/test_apps_reports_gaps.ahk

; ==============================================================================
; MODULE: Bundled Apps Refusals And Requests
; DESCRIPTION:
; What the launcher, the native adapter and the string table of the bundled apps
; say when they refuse, what they write in the log, and what they ask of the
; system for a reveal, a shortcut and a folder link.
;
; FEATURES & RATIONALE:
; 1. Explorer and cmd.exe are never started: Run and RunWait are replaced for
;    one test and put back.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk

_ARG_Dir() {
	static Serial := 0
	Dir := TestLongTemp() . "\arg_" . A_TickCount . "_" . (++Serial)
	DirCreate(Dir)
	return Dir
}

_ARG_Message(Body) {
	try Body()
	catch as Err
		return Err.Message
	return ""
}





; ====================================
; ====================================
; ======= 1/ Native adapter ==========
; ====================================
; ====================================

_ARG_Reveal() {
	Seams := _TXM_Seams(), Commands := []
	try {
		Seams.Stub(Run, (Command, *) => Commands.Push(Command))
		BundledAppsNative_Reveal("C:\a b\file.enc")
	} finally Seams.Restore()
	AssertEqual(1, Commands.Length)
	AssertTrue(RegExMatch(Commands[1], 'i)^"[a-z]:\\[^"]*\\explorer\.exe" /select,"C:\\a b\\file\.enc"$'),
		"Explorer, by its full path, selects the file: " . Commands[1])
}
Test("apps adapters: a result file is shown selected in Explorer (bundled-apps)", _ARG_Reveal)

_ARG_Junction() {
	Seams := _TXM_Seams(), Calls := [], Codes := [0, 1]
	Ask(Command, Dir := "", Options := "", *) {
		Calls.Push([Command, Options])
		return Codes[Calls.Length]
	}
	try {
		Seams.Stub(RunWait, Ask)
		Made := BundledAppsNative_Junction("C:\a b\link", "C:\c d\target")
		Refused := BundledAppsNative_Junction("C:\a b\link", "C:\c d\target")
	} finally Seams.Restore()
	AssertEqual(true, Made, "a link cmd.exe created is answered as made")
	AssertEqual(false, Refused, "a refusal of cmd.exe is answered as such")
	AssertEqual(A_ComSpec . ' /c mklink /J "C:\a b\link" "C:\c d\target" >NUL', Calls[1][1])
	AssertEqual("Hide", Calls[1][2], "no console window flashes")
}
Test("apps adapters: a folder link is asked of cmd.exe and its refusal answered (bundled-apps)", _ARG_Junction)

_ARG_ShortcutText() {
	Dir := _ARG_Dir()
	try {
		BundledAppsNative_WriteShortcut(Dir . "\a.lnk",
			Map("target", A_ComSpec, "description", "What this shortcut does"))
		FileGetShortcut(Dir . "\a.lnk", , &WorkingDirectory, &Arguments, &Description)
		AssertEqual("What this shortcut does", Description)
		AssertEqual("", WorkingDirectory, "no folder is invented")
		AssertEqual("", Arguments)
		BundledAppsNative_WriteShortcut(Dir . "\b.lnk", Map("target", A_ComSpec))
		FileGetShortcut(Dir . "\b.lnk", , , , &Description)
		AssertEqual("", Description, "no description is invented")
	} finally DirDelete(Dir, true)
}
Test("apps adapters: a shortcut carries the description it was given and nothing else (bundled-apps)",
	_ARG_ShortcutText)

_ARG_BadIcon() {
	Caught := 0, Line := 0
	try {
		Line := A_LineNumber + 1
		_BundledAppsNative_SplitIconLocation("C:\a.ico", &IconFile, &IconNumber)
	} catch ValueError as Err
		Caught := Err
	AssertTrue(IsObject(Caught), "a location without an index is refused")
	AssertEqual('The shortcut icon must be an IconLocation "file,index": C:\a.ico', Caught.Message)
	AssertEqual(Line, Caught.Line, "the refusal points at the call that passed it")
}
Test("apps adapters: an icon location without index is refused in words (bundled-apps)", _ARG_BadIcon)





; ====================================
; ====================================
; ======= 2/ Launcher ================
; ====================================
; ====================================

_ARG_OpenRefused() {
	Caught := 0, Line := 0
	Target := A_Temp . "\arg_absent_" . A_TickCount . "\missing app.exe"
	try {
		Line := A_LineNumber + 1
		AL_OpenStrict(Target)
	} catch Error as Err
		Caught := Err
	AssertTrue(IsObject(Caught))
	AssertTrue(RegExMatch(Caught.Message, "^Opening 'missing app\.exe' failed \(Win32 error \d+\)\.$"), Caught.Message)
	AssertEqual(Line, Caught.Line, "the refusal points at the caller")
}
Test("launcher: a target Windows refuses to open is reported by name and code (bundled-apps)", _ARG_OpenRefused)

_ARG_LaunchRefused() {
	Caught := 0, Line := 0
	Target := A_Temp . "\arg_absent_" . A_TickCount . "\missing app.exe"
	try {
		Line := A_LineNumber + 1
		AL_LaunchArgvStrict([Target, "private words"])
	} catch Error as Err
		Caught := Err
	AssertTrue(IsObject(Caught))
	AssertTrue(RegExMatch(Caught.Message, "^Launching 'missing app\.exe' failed \(Win32 error \d+\)\.$"), Caught.Message)
	AssertEqual(Line, Caught.Line, "the refusal points at the caller")
	AssertEqual("AL_LaunchArgvStrict needs the program and its arguments.",
		_ARG_Message(() => AL_LaunchArgvStrict([])))
}
Test("launcher: a program that cannot start is reported by name and code (bundled-apps)", _ARG_LaunchRefused)

_ARG_LaunchLogged() {
	Pid := 0
	Lines := _OBLOG_Capture(() => Pid := AL_LaunchArgvStrict([A_ComSpec, "/c", "exit"]))
	SplitPath(A_ComSpec, &Name)
	AssertEqual(1, _OBLOG_Count(Lines, "Launched '" . Name . "' with 2 argument(s) (pid " . Pid . ")."),
		"the log names the program and how many arguments it got, never their text")
}
Test("launcher: a launch is logged with its program and argument count (bundled-apps)", _ARG_LaunchLogged)

_ARG_WithArgs() {
	Dir := _ARG_Dir()
	try {
		Out := Dir . "\ran.txt"
		Lines := _OBLOG_Capture(() => AL_LaunchWithArgs(A_ComSpec, '/c echo done>"' . Out . '"'))
		Started := 0
		for Line in Lines
			if RegExMatch(Line, "with arguments \(pid (\d+)\)", &Found)
				Started := Integer(Found[1])
		AssertTrue(Started > 0, "the launch is logged with its process")
		ProcessWaitClose(Started, 20) ; host-bound: cmd.exe writes its file, then exits
		AssertTrue(FileExist(Out) != "", "the program ran with its arguments")
	} finally DirDelete(Dir, true)
}
Test("launcher: a program launched with arguments receives them apart (bundled-apps)", _ARG_WithArgs)

_ARG_NotAName() {
	AssertEqual(false, AL_IsRunning(Map()), "a question Windows cannot take is answered no")
}
Test("launcher: something that is no process name is not running (bundled-apps)", _ARG_NotAName)





; ====================================
; ====================================
; ======= 3/ Strings =================
; ====================================
; ====================================

; Runs Body on a private catalogue with nothing loaded, then puts the loaded
; strings back.
_ARG_WithCatalogue(Body) {
	Saved := [BundledAppStrings.active, BundledAppStrings.english, BundledAppStrings.loaded]
	Encoding := A_FileEncoding
	Dir := _ARG_Dir()
	try {
		FileAppend('{"a":"Café"}', Dir . "\en.json", "UTF-8-RAW")
		FileAppend('{"a":"Französisch"}', Dir . "\fr.json", "UTF-8-RAW")
		BundledAppStrings.loaded := false
		Body(Dir)
	} finally {
		FileEncoding(Encoding)
		BundledAppStrings.active := Saved[1], BundledAppStrings.english := Saved[2]
		BundledAppStrings.loaded := Saved[3]
		DirDelete(Dir, true)
	}
}

_ARG_Strings(Dir) {
	AssertEqual("The bundled app strings are not loaded.", _ARG_Message(() => AppText("a")))
	FileEncoding("CP1252")
	BundledAppStrings_Load(Dir, "fr")
	AssertEqual("Französisch", AppText("a"), "the catalogue is UTF-8 whatever the script's default")
	AssertEqual("The bundled app strings are already loaded.", _ARG_Message(() => BundledAppStrings_Load(Dir, "fr")))
	AssertEqual("Missing locale key: nowhere", _ARG_Message(() => AppText("nowhere")))
	BundledAppStrings.loaded := false
	BundledAppStrings_Load(Dir, "de")
	AssertEqual("Café", AppText("a"), "a locale with no file reads English, not the one loaded before")
}
Test("app strings: refusals are worded and every load starts from English (bundled-apps)",
	_ARG_WithCatalogue.Bind(_ARG_Strings))

; tests/unit/shortcuts/engine/test_win_search_action.ahk

; ==============================================================================
; MODULE: copy_selected_path Action (Windows)
; DESCRIPTION:
; What happens between the shortcut and the shell: only the current selection is
; read, an empty one opens nothing, Explorer gets its path copied, and every
; other target is launched once or reported with its reason. The selection, the
; launch, the registry jump, the notice and the log are recorded in place.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/native_calls.ahk





; ==================================
; ==================================
; ======= 1/ Recording ports =======
; ==================================
; ==================================

; Runs Body with every log line of the action recorded instead of written.
; @returns {Array} "level|category|argument|…" without the message wording.
_WSR_Logs(Body) {
	Lines := []
	Record(Level) {
		return (Category, Message, Args*) => Lines.Push(Level . "|" . Category . _WSR_Join(Args))
	}
	UpdaterDoubles_With([
		[LoggerInfo, Record("info")], [LoggerWarn, Record("warn")], [LoggerError, Record("error")],
		[LoggerStart, Record("start")], [LoggerSuccess, Record("success")], [LoggerDebug, Record("debug")]
	], Body)
	return Lines
}

_WSR_Join(Values) {
	Text := ""
	for _, Value in Values
		Text .= "|" . Value
	return Text
}

_WSR_List(Values) {
	Text := ""
	for _, Value in Values
		Text .= Value . "`n"
	return Text
}

; Runs SearchPath with recording ports.
; @param Ports {Map} Optional "launch_error", "status", "exists", "jump", "classify".
; @returns {Map} "result", "launches", "reports", "logs", "statuses", "jumps".
_WSR_Search(Text, Ports := Map()) {
	global Features
	Saved := Features
	Seen := Map("launches", [], "reports", [], "statuses", [], "jumps", [])
	Launch(Target, WorkingDir := "none", Options := "none") {
		Seen["launches"].Push(Target . "|" . Options)
		if Ports.Has("launch_error")
			throw Error(Ports["launch_error"])
	}
	Report(Key, Target, Reason) => Seen["reports"].Push(Key . "|" . Target . "|" . Reason)
	Status(Path) {
		Seen["statuses"].Push(Path)
		if Ports.Get("status", "present") == "throws"
			throw Error("unreadable")
		return Ports.Get("status", "present")
	}
	Jump(Target, *) {
		Seen["jumps"].Push(Target)
		if Ports.Get("jump", true) == "throws"
			throw Error("jump refused")
		return Ports.Get("jump", true)
	}
	Doubles := [[RegJump, Jump]]
	if Ports.Has("exists")
		Doubles.Push([FileExist, Ports["exists"]])
	if Ports.Has("classify")
		Doubles.Push([OpenTarget_Classify, (*) => Ports["classify"]])
	Run_() => Seen["result"] := SearchPath(Text, Launch, Report, Status)
	try {
		Features := Map("shortcuts", Map("search", Map(
			"search_engine", "https://search.invalid/",
			"search_engine_url_query", "https://search.invalid/?q=")))
		Seen["logs"] := _WSR_Logs(() => UpdaterDoubles_With(Doubles, Run_))
	} finally Features := Saved
	return Seen
}

_WSR_Expect(Seen, Result, Launches, Reports, Logs) {
	AssertEqual(Result, Seen["result"], "result")
	AssertEqual(_WSR_List(Launches), _WSR_List(Seen["launches"]), "launches")
	AssertEqual(_WSR_List(Reports), _WSR_List(Seen["reports"]), "reports")
	AssertEqual(_WSR_List(Logs), _WSR_List(Seen["logs"]), "logs")
}





; ================================
; ================================
; ======= 2/ The selection =======
; ================================
; ================================

; @returns {Array} What the shortcut did with the selection it was handed.
_WSR_Shortcut(ActiveWindow, Selection) {
	Events := []
	Read(OnReady, *) {
		Events.Push("read")
		OnReady.Call(Selection)
	}
	Active(Title) {
		Events.Push("active:" . Title)
		return ActiveWindow
	}
	UpdaterDoubles_With([[WinActive, Active], [GetSelectionAsync, Read],
		[GetPath, (Path) => Events.Push("copy:" . Path)],
		[SearchPath, (Text, *) => Events.Push("open:" . Text)]
	], () => _WSR_Logs(() => Search()).Length && Events.Push("logged"))
	return Events
}

_WSR_ShortcutUsesTheSelection() {
	AssertEqual(_WSR_List(["active:ahk_exe explorer.exe", "read", "open:abc"]),
		_WSR_List(_WSR_Shortcut(0, "  abc  ")))
	AssertEqual(_WSR_List(["active:ahk_exe explorer.exe", "read", "copy:C:\x"]),
		_WSR_List(_WSR_Shortcut(4242, " C:\x ")))
	for _, Selection in ["", "   "] {
		for _, Window in [0, 4242] {
			Events := _WSR_Shortcut(Window, Selection)
			AssertEqual(_WSR_List(["active:ahk_exe explorer.exe", "read", "logged"]), _WSR_List(Events),
				"an empty selection opens and copies nothing")
		}
	}
}
Test("copy_selected_path: the shortcut acts on the current selection only", _WSR_ShortcutUsesTheSelection)

_WSR_EmptySelectionIsLogged() {
	Lines := _WSR_Logs(() => _SearchSelectionReady("  ", false))
	AssertEqual(_WSR_List(["info|Search"]), _WSR_List(Lines))
}
Test("copy_selected_path: an empty selection leaves a trace in the log", _WSR_EmptySelectionIsLogged)





; =====================================
; =====================================
; ======= 3/ Opening the target =======
; =====================================
; =====================================

_WSR_WebTargets() {
	_WSR_Expect(_WSR_Search(""), false, ["https://search.invalid/|none"], [], [])
	_WSR_Expect(_WSR_Search("", Map("launch_error", "no")), false, ["https://search.invalid/|none"], [],
		["warn|Search|no"])
	_WSR_Expect(_WSR_Search("two words"), false, ["https://search.invalid/?q=two%20words|none"], [], [])
	_WSR_Expect(_WSR_Search("two words", Map("launch_error", "no")), false,
		["https://search.invalid/?q=two%20words|none"], [], ["warn|Search|no"])
	Url := "https://example.org"
	_WSR_Expect(_WSR_Search("example.org"), true, [Url . "|none"], [],
		["start|Search|url|" . Url, "success|Search|url|" . Url])
	_WSR_Expect(_WSR_Search("example.org", Map("launch_error", "no browser")), false, [Url . "|none"],
		["open_target.open_failed|" . Url . "|no browser"], ["start|Search|url|" . Url])
}
Test("copy_selected_path: a web target is launched once and its refusal told", _WSR_WebTargets)

_WSR_PathTargets() {
	Path := "C:\ergopti\x"
	Seen := _WSR_Search(Path, Map("exists", (*) => "A"))
	_WSR_Expect(Seen, true, ['"' . Path . '"|Max'], [],
		["start|Search|path|" . Path, "success|Search|path|" . Path])
	AssertEqual(0, Seen["statuses"].Length, "an unpunctuated path needs no second reading")
	_WSR_Expect(_WSR_Search(Path, Map("exists", (*) => "")), false, [],
		["open_target.missing_path|" . Path . "|no file or folder exists at that path"],
		["start|Search|path|" . Path])
	_WSR_Expect(_WSR_Search(Path, Map("exists", (*) => "D", "launch_error", "denied")), false,
		['"' . Path . '"|Max'], ["open_target.open_failed|" . Path . "|denied"],
		["start|Search|path|" . Path])
}
Test("copy_selected_path: an existing path opens as one file, a missing one is told", _WSR_PathTargets)

_WSR_PunctuatedPath() {
	Plain := "C:\ergopti\x", Exact := Plain . ","
	Opened := Map("present", Exact, "absent", Plain)
	for Status, Path in Opened {
		Seen := _WSR_Search(Exact, Map("exists", (*) => "A", "status", Status))
		_WSR_Expect(Seen, true, ['"' . Path . '"|Max'], [],
			["start|Search|path|" . Plain, "success|Search|path|" . Path])
		AssertEqual(_WSR_List([Exact]), _WSR_List(Seen["statuses"]))
	}
	for _, Status in ["error", "throws", "maybe"]
		_WSR_Expect(_WSR_Search(Exact, Map("exists", (*) => "A", "status", Status)), false, [],
			["open_target.open_failed|" . Exact . "|exact selected path could not be inspected"],
			["start|Search|path|" . Plain])
}
Test("copy_selected_path: the exact punctuated file wins, an unreadable one refuses", _WSR_PunctuatedPath)

_WSR_RegistryTargets() {
	Key := "HKEY_CURRENT_USER\a"
	Seen := _WSR_Search("HKCU\a")
	_WSR_Expect(Seen, true, [], [], ["start|Search|registry|" . Key, "success|Search|registry|" . Key])
	AssertEqual(_WSR_List([Key]), _WSR_List(Seen["jumps"]))
	_WSR_Expect(_WSR_Search("HKCU\a", Map("jump", false)), false, [], [],
		["start|Search|registry|" . Key, "warn|Search|" . Key])
	_WSR_Expect(_WSR_Search("HKCU\a", Map("jump", "throws")), false, [],
		["open_target.open_failed|" . Key . "|jump refused"], ["start|Search|registry|" . Key])
}
Test("copy_selected_path: a registry key opens Regedit or says why it did not", _WSR_RegistryTargets)

_WSR_TargetsThatCannotOpen() {
	_WSR_Expect(_WSR_Search("notes.txt"), false, [],
		["open_target.bare_file_name|notes.txt|a file name without its folder cannot be located"],
		["start|Search|file_name|notes.txt"])
	Odd := Map("kind", "unsupported", "target", "odd", "reason", "")
	_WSR_Expect(_WSR_Search("odd", Map("classify", Odd)), false, [],
		["open_target.open_failed|odd|unexpected target kind unsupported"],
		["start|Search|unsupported|odd"])
}
Test("copy_selected_path: a target that cannot open is reported with its reason", _WSR_TargetsThatCannotOpen)

; @returns {String} The status the path reader gives when Windows answers so.
_WSR_Status(Answer) {
	Asked := []
	Attributes(Kind, Path, ReturnType) {
		Asked.Push(Kind . " " . Path . " " . ReturnType)
		return Answer.Call()
	}
	Status := NativeCalls_With([["Kernel32\GetFileAttributesW", Attributes]],
		() => _SearchPathStatus("C:\probe"))
	AssertEqual(_WSR_List(["Str C:\probe UInt"]), _WSR_List(Asked))
	return Status
}

_WSR_Answer(Value) => Value

_WSR_Fail(Code) {
	A_LastError := Code
	return 0xFFFFFFFF
}

_WSR_Throw() {
	throw OSError(5)
}

_WSR_PathStatus() {
	for _, Attributes in [0, 0x10, 0x80]
		AssertEqual("present", _WSR_Status(_WSR_Answer.Bind(Attributes)))
	for _, Code in [2, 3]
		AssertEqual("absent", _WSR_Status(_WSR_Fail.Bind(Code)))
	for _, Code in [0, 1, 4, 5]
		AssertEqual("error", _WSR_Status(_WSR_Fail.Bind(Code)))
	AssertEqual("error", _WSR_Status(_WSR_Throw))
}
Test("copy_selected_path: only a real absence allows the fallback path", _WSR_PathStatus)

_WSR_Notice() {
	Shown := []
	Notify(Message, Options) => Shown.Push(Message . "|" . Options["level"])
	Key := "open_target.missing_path"
	Report := () => _SearchReportUnopened(Key, "C:\gone", "why")
	Lines := _WSR_Logs(() => UpdaterDoubles_With([[NotifierSend, Notify]], Report))
	AssertEqual(_WSR_List([StrReplace(t(Key), "%s", "C:\gone") . "|error"]), _WSR_List(Shown))
	AssertEqual(_WSR_List(["error|Search|C:\gone|why"]), _WSR_List(Lines))
	Refuse(*) {
		throw Error("no tray")
	}
	Lines := _WSR_Logs(() => UpdaterDoubles_With([[NotifierSend, Refuse]], Report))
	AssertEqual(_WSR_List(["error|Search|C:\gone|why", "error|Search|C:\gone|no tray"]), _WSR_List(Lines))
}
Test("copy_selected_path: a refusal is logged and shown with its target", _WSR_Notice)

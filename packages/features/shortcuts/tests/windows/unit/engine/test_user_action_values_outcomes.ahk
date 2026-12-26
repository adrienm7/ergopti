; tests/unit/shortcuts/engine/test_user_action_values_outcomes.ahk

; ==============================================================================
; MODULE: User Action Values and System Ports (Windows)
; DESCRIPTION:
; Which stored command and path values are accepted at their exact bounds, how a
; value is spelled and labeled, how a long error line is cut, and what the
; default ports ask of Windows. No shell, clipboard or window is reached.
; ==============================================================================

#Requires AutoHotkey v2.0

_A4Command(Command, Mode := '"hidden"', Output := '"none"', Version := "1") {
	return '{"version":' . Version . ',"command":' . Command . ',"mode":' . Mode . ',"output":' . Output . '}'
}

_A4Quoted(Command, Mode := "hidden", Output := "none") {
	return UserActionParseCommand(UserActionSpellCommand(Command, Mode, Output))
}

_A4Repeat(Text, Count) {
	Result := ""
	loop Count
		Result .= Text
	return Result
}

; The parsers answer false itself, which a caller can test.
_A4Refused(Answer, Label) {
	AssertTrue(!IsObject(Answer) && Answer == 0, Label . " is refused")
}

_A4ValuesCommandShape() {
	Good := _A4Command('"a"', '"hidden"', '"type"')
	Parsed := UserActionParseCommand(Good)
	AssertEqual(3, Parsed.Count)
	AssertEqual("a", Parsed["command"])
	AssertEqual("hidden", Parsed["mode"])
	AssertEqual("type", Parsed["output"])
	for Label, Value in Map(
		"not a string", 7,
		"an object", Map(),
		"not JSON", "{",
		"not an object", "[1,2,3,4]",
		"an extra key", SubStr(Good, 1, -1) . ',"x":1}',
		"a missing key", '{"version":1,"command":"a","mode":"hidden"}',
		"no version", StrReplace(Good, '"version"', '"Version2"'),
		"no command", StrReplace(Good, '"command"', '"cmd"'),
		"no mode", StrReplace(Good, '"mode"', '"modes"'),
		"no output", StrReplace(Good, '"output"', '"outputs"'),
		"a newer version", _A4Command('"a"', '"hidden"', '"none"', "2"),
		"version 0", _A4Command('"a"', '"hidden"', '"none"', "0"),
		"a quoted version", _A4Command('"a"', '"hidden"', '"none"', '"1"'),
		"a fractional version", _A4Command('"a"', '"hidden"', '"none"', "1.0"),
		"a number as command", _A4Command("5"),
		"a number as mode", _A4Command('"a"', "5"),
		"a number as output", _A4Command('"a"', '"hidden"', "5"),
		"an unknown mode", _A4Command('"a"', '"shown"'),
		"an unknown output", _A4Command('"a"', '"hidden"', '"beep"'),
		"a terminal that types", _A4Command('"a"', '"terminal"', '"type"'),
		"a blank command", _A4Command('"  "'))
		_A4Refused(UserActionParseCommand(Value), Label)
	AssertTrue(_A4Quoted("a", "terminal") is Map, "a terminal command shows its own output")
	AssertTrue(_A4Quoted("a", "hidden", "copy") is Map)
}
Test("user action values: a command value is a closed shape (user-action-values)", _A4ValuesCommandShape)

_A4ValuesControls() {
	for Code in [1, 8, 11, 13, 31, 127]
		_A4Refused(_A4Quoted("a" . (Code == 13 ? "`r" : Chr(Code)) . "b"), "control " . Code)
	for Code in [9, 10, 32, 128]
		AssertTrue(_A4Quoted("a" . Chr(Code) . "b") is Map, "character " . Code)
	AssertTrue(_A4Quoted(_A4Repeat("a", 4096)) is Map, "4096 bytes fit")
	_A4Refused(_A4Quoted(_A4Repeat("a", 4097)), "one byte more")
	AssertTrue(_A4Quoted(_A4Repeat("é", 2048)) is Map, "the bound counts UTF-8 bytes")
	AssertFalse(_A4Quoted(_A4Repeat("é", 2048) . "a") is Map)
}
Test("user action values: a command's characters and size are bounded (user-action-values)", _A4ValuesControls)

_A4ValuesPaths() {
	for Path in ["C:\", "c:\a", "Z:\a\b.txt", "C:\...\.hidden", "\\server\share", "\\server\share\", "\\server\share\x"] {
		Parsed := UserActionParsePath(Path)
		AssertTrue(Parsed is Map, Path . " is a path")
		AssertEqual(Path, Parsed["path"])
		AssertEqual(1, Parsed.Count)
	}
	for Path in ["", "C:", "C:a", "a\b", "\a", "\\server", "\\server\", "C:\?a", "C:\a:b", "C:\a/b", "C:\a*b",
		'C:\a"b', "C:\a<b", "C:\a>b", "C:\a|b", "\\?x\share", "\\.\share", "\\server\..", "C:\.", "C:\a\..\b",
		"C:\a`nb", "C:\a" . Chr(127)]
		_A4Refused(UserActionParsePath(Path), Path)
	_A4Refused(UserActionParsePath(5), "a number")
	AssertTrue(UserActionParsePath("C:\" . _A4Repeat("a", 4093)) is Map, "4096 bytes fit")
	_A4Refused(UserActionParsePath("C:\" . _A4Repeat("a", 4094)), "one byte more")
}
Test("user action values: a path value is an absolute Windows path (user-action-values)", _A4ValuesPaths)

_A4ValuesSpellingAndLabel() {
	AssertEqual('{"version":1,"command":"a\\b\"c\nd\te\r","mode":"hidden","output":"copy"}',
		UserActionSpellCommand('a\b"c`nd`te`r', "hidden", "copy"))
	for Path, Label in Map("C:\", "C:\", "C:\x\y.txt", "y.txt", "C:\x\dir\", "dir", "C:\x\dir\\", "dir",
		"\\server\share", "share", "nothing", "")
		AssertEqual(Label, UserActionPathLabel(Path), Path)
}
Test("user action values: a command has one spelling and a path a short label (user-action-values)",
	_A4ValuesSpellingAndLabel)

_A4ValuesLines() {
	AssertEqual("a & b & c d", UserActionCommandLine("  a `n`n`tb`t`nc d`n"))
	AssertEqual("", UserActionCommandLine(""))
	AssertEqual("", UserActionFirstLine(false, 10), "a capture that is not text has no line")
	AssertEqual("", UserActionFirstLine("`r`n `t`n", 10))
	AssertEqual("abcd", UserActionFirstLine("`t abcd `r`nef", 4), "a line at its bound is whole")
	AssertEqual("abc…", UserActionFirstLine("abcd", 3))
	AssertEqual("éé…", UserActionFirstLine("ééééé", 5), "a character is never split")
	AssertEqual("🚀…", UserActionFirstLine("🚀🚀", 7), "half a surrogate pair is dropped")
	AssertEqual("🚀…", UserActionFirstLine("🚀abc", 4), "a whole pair stays")
	AssertEqual("…", UserActionFirstLine("abc", 0))
	AssertEqual("…", UserActionFirstLine("abc", -1))
	AssertEqual(5, UserActionCodePoints("é`n🚀`r`t"))
	AssertEqual(0, UserActionCodePoints(""))
}
Test("user action values: script lines and error lines are cut safely (user-action-values)", _A4ValuesLines)

_A4ValuesPortsBody(Records) {
	global _UserActionPorts
	Sent := [], Written := [], Typed := []
	_A4Stub(NotifierSend, (Args*) => (Sent.Push(Args), "told"))
	_A4Stub(CB_Write, (Args*) => (Written.Push(Args), true))
	_A4Stub(SendFinalResult, (Args*) => (Typed.Push(Args), true))
	_UserActionPorts := 0
	AssertEqual("told", _UserActionNotify("user_actions.command_failed_detail", 7, "boom"))
	AssertEqual(StrReplace(StrReplace(t("user_actions.command_failed_detail"), "{1}", "7"), "{2}", "boom"),
		Sent[1][1])
	AssertEqual("error", Sent[1][2]["level"])
	_UserActionPort("copy").Call("c")
	_UserActionPort("type").Call("t")
	AssertEqual("c", Written[1][1])
	AssertEqual("t", Typed[1][1])
	AssertEqual(true, Typed[1][2])
	AssertEqual(true, Typed[1][3])
	AssertTrue(_UserActionPort("open_terminal") == _UserActionOpenTerminal)
	AssertTrue(_UserActionPort("shell_open") == _UserActionShellOpen)
}

_A4ValuesCase(Body) {
	global _UserActionPorts
	Saved := _UserActionPorts
	try {
		Records := _A4Logs()
		Body.Call(Records)
	} finally {
		_A4Unstub()
		_UserActionPorts := Saved
	}
}
Test("user action values: the default ports reach Windows (user-action-values)",
	_A4ValuesCase.Bind(_A4ValuesPortsBody))

_A4ValuesTerminal(Records) {
	Launched := []
	_A4Stub(Run, (Args*) => Launched.Push(Args))
	AssertTrue(_UserActionOpenTerminal("dir & pause") == true)
	AssertEqual('"' . A_WinDir . '\System32\cmd.exe" /d /s /k "dir & pause"', Launched[1][1])
	AssertEqual(EnvGet("USERPROFILE"), Launched[1][2])
	_A4Stub(Run, (*) => _A4Raise("refused"))
	AssertTrue(_UserActionOpenTerminal("dir") == false)
}

_A4Raise(Message) {
	throw Error(Message)
}
Test("user action values: the terminal opens cmd on the line (user-action-values)",
	_A4ValuesCase.Bind(_A4ValuesTerminal))

_A4ShellAnswer(Calls, Answer, Args*) {
	Calls.Push(Args)
	return Answer
}

_A4ValuesShellOpen(Records) {
	; AutoHotkey resolves a literal DllCall name to the function's address at load.
	Shell := DllCall("GetModuleHandle", "Str", "shell32", "Ptr")
	ShellExecute := DllCall("GetProcAddress", "Ptr", Shell, "AStr", "ShellExecuteW", "Ptr")
	Calls := []
	for Answer, Opened in Map(33, true, 32, false, 2, false) {
		_A4Stub(DllCall, _A4ShellAnswer.Bind(Calls, Answer))
		Result := _UserActionShellOpen("C:\doc.txt")
		_A4Unstub()
		AssertTrue(Result == Opened, "ShellExecute answered " . Answer)
	}
	Args := Calls[1]
	AssertEqual(ShellExecute, Args[1], "shell32's ShellExecuteW")
	Expected := ["Ptr", 0, "Ptr", 0, "WStr", "C:\doc.txt", "Ptr", 0, "Ptr", 0, "Int", 1, "Ptr"]
	for Index, Value in Expected
		AssertEqual(Value, Args[Index + 1], "argument " . Index)
}
Test("user action values: a path opens through the shell (user-action-values)",
	_A4ValuesCase.Bind(_A4ValuesShellOpen))

_A4ValuesOpenPath(Records) {
	global _UserActionPorts, GestureActionParameters
	Saved := GestureActionParameters, Opened := [], Notices := [], Answer := [true]
	_UserActionPorts := Map("notify", (Text) => Notices.Push(Text),
		"shell_open", (Path) => (Opened.Push(Path), Answer[1]))
	try {
		Key := GestureActionParameterKey("a4", "open_path")
		GestureActionParameters := Map()
		AssertTrue(UserActions_OpenPath("a4") == false)
		AssertContains(_A4LogText(Records), "warn UserActions open_path ignored for binding 'a4': no valid")
		GestureActionParameters := Map(Key, A_Temp . "\a4_missing_path")
		AssertTrue(UserActions_OpenPath("a4") == false)
		AssertContains(_A4LogText(Records), "warn UserActions open_path refused for binding 'a4'")
		AssertEqual(StrReplace(t("user_actions.path_missing"), "{1}", A_Temp . "\a4_missing_path"), Notices[1])
		GestureActionParameters := Map(Key, A_Temp)
		AssertTrue(UserActions_OpenPath("a4") == true)
		AssertEqual(A_Temp, Opened[1])
		AssertEqual(1, Notices.Length)
		AssertContains(_A4LogText(Records), "start UserActions Opening the stored file or folder")
		AssertContains(_A4LogText(Records), "success UserActions The stored file or folder")
		Answer[1] := false
		AssertTrue(UserActions_OpenPath("a4") == false)
		AssertContains(_A4LogText(Records), "error UserActions The shell refused")
		AssertEqual(StrReplace(t("user_actions.path_open_failed"), "{1}", A_Temp), Notices[2])
		Answer[1] := true
		GestureActionParameters := Map(GestureActionParameterKey("", "open_path"), A_Temp)
		AssertTrue(UserActions_OpenPath() == true, "a run without a binding reads its own value")
	} finally GestureActionParameters := Saved
}
Test("user action values: open_path says why nothing opened (user-action-values)",
	_A4ValuesCase.Bind(_A4ValuesOpenPath))

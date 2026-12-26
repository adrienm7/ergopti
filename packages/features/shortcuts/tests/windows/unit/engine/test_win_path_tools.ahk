; tests/unit/shortcuts/engine/test_win_path_tools.ahk

; ==============================================================================
; MODULE: Path Copy, Registry Jump and Downloads (Windows)
; DESCRIPTION:
; The path-copy dialog stops as soon as the driver pauses or a newer selection
; replaces its own; the registry jump closes and launches only what it was asked
; to; the Downloads opener asks the Shell for the folder and says when it cannot.
; Every clipboard write, dialog, window and launch is recorded in place.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Path copy =======
; ============================
; ============================

; Runs the copy flow, revoking it during the step named by RevokeAt.
; @returns {Map} "result", "events", "rename".
_WPT_Copy(Answer, RevokeAt := "", Refused := 0) {
	global _SelectionCaptureNextId
	PreviousId := _SelectionCaptureNextId
	PreviousSuspended := A_IsSuspended
	Events := [], Writes := 0, Seen := Map("events", Events)
	Step(Name) {
		Events.Push(Name)
		if RevokeAt == StrSplit(Name, ":")[1]
			_SelectionCaptureNextId += 1
	}
	Write(Value) {
		Writes += 1
		Step("write" . Writes . ":" . Value)
		return Writes != Refused
	}
	Schedule(Callback, Delay) {
		Seen["rename"] := Callback
		Step("timer:" . Delay)
	}
	Prompt(Text, Title := "none", Options := "none") {
		Step((Options == "none" ? "told" : "ask") . ":" . Text . "|" . Title . "|" . Options)
		return Answer
	}
	Rename() {
		Events.Push("rename")
		return "renamed"
	}
	try {
		if RevokeAt == "pause"
			Suspend(true)
		Seen["result"] := _GetPathCopyFlow("C:/r", "C:\r", Write, Schedule, Prompt,
			(Ms) => Step("sleep:" . Ms), Rename)
		if Seen.Has("rename")
			Seen["renamed"] := Seen["rename"].Call()
	} finally {
		_SelectionCaptureNextId := PreviousId
		Suspend(PreviousSuspended)
	}
	return Seen
}

_WPT_Events(Values) {
	Text := ""
	for _, Value in Values
		Text .= Value . "`n"
	return Text
}

_WPT_Question() => "ask:" . StrReplace(t("dialog.path_copy.msg_with_question"), "%s", "C:/r")
	. "|" . t("dialog.path_copy.title") . "|YesNo"

_WPT_Told() => "told:" . StrReplace(t("dialog.path_copy.msg_simple"), "%s", "C:\r") . "|none|none"

_WPT_CopyFlow() {
	Seen := _WPT_Copy("Yes")
	AssertEqual(true, Seen["result"])
	AssertEqual(_WPT_Events(["write1:C:/r", "timer:-50", _WPT_Question(), "rename"]), _WPT_Events(Seen["events"]))
	AssertEqual("renamed", Seen["renamed"], "the scheduled step renames the dialog buttons")
	Seen := _WPT_Copy("No")
	AssertEqual(true, Seen["result"])
	AssertEqual(_WPT_Events(["write1:C:/r", "timer:-50", _WPT_Question(), "write2:C:\r", "sleep:200",
		_WPT_Told(), "rename"]), _WPT_Events(Seen["events"]))
}
Test("path copy: the slash form is copied first, No replaces it with the backslash form", _WPT_CopyFlow)

_WPT_CopyRevoked() {
	Full := ["write1:C:/r", "timer:-50", _WPT_Question(), "write2:C:\r", "sleep:200"]
	for RevokeAt, Count in Map("write1", 1, "timer", 2, "ask", 3, "write2", 4, "sleep", 5) {
		Seen := _WPT_Copy("No", RevokeAt)
		AssertEqual(false, Seen["result"], RevokeAt)
		Expected := []
		Loop Count
			Expected.Push(Full[A_Index])
		AssertEqual(_WPT_Events(Expected), _WPT_Events(Seen["events"]), RevokeAt . " stops the flow there")
		if Seen.Has("renamed")
			AssertEqual(false, Seen["renamed"], RevokeAt . ": a late rename does nothing")
	}
	Seen := _WPT_Copy("Yes", "pause")
	AssertEqual(false, Seen["result"])
	AssertEqual(0, Seen["events"].Length, "a paused driver copies nothing")
}
Test("path copy: a pause or a newer selection stops the copy before its next step", _WPT_CopyRevoked)

_WPT_CopyRefused() {
	_WPT_OneRefusal(1, 1)
	_WPT_OneRefusal(2, 4)
}

_WPT_OneRefusal(Refused, Steps) {
	Lines := []
	Seen := UpdaterDoubles_With([[LoggerWarn, (Category, *) => Lines.Push(Category)]],
		_WPT_Copy.Bind("No", "", Refused))
	AssertEqual(false, Seen["result"])
	AssertEqual(Steps, Seen["events"].Length - (Seen.Has("rename") ? 1 : 0))
	AssertEqual(_WPT_Events(["shortcuts"]), _WPT_Events(Lines), "a refused copy is logged")
}
Test("path copy: a refused clipboard write is logged and shows no success", _WPT_CopyRefused)

_WPT_GetPathForms() {
	Asked := []
	Flow(Args*) {
		Asked.Push(Args)
		return "flow"
	}
	UpdaterDoubles_With([[_GetPathCopyFlow, Flow]], () => AssertEqual("flow", GetPath("C:\a\b")))
	Args := Asked[1]
	AssertEqual("C:/a/b", Args[1])
	AssertEqual("C:\a\b", Args[2])
	AssertTrue(Args[3] == CB_Write && Args[4] == SetTimer && Args[5] == MsgBox && Args[6] == Sleep
		&& Args[7] == ChangeButtonNames, "the real clipboard, timer, dialog and rename are used")
}
Test("path copy: GetPath offers the selected path in both forms", _WPT_GetPathForms)

_WPT_ButtonNames() {
	Asked := []
	With(ExistsFn, ActivateFn, SetTextFn) {
		Asked.Push(ExistsFn == WMExists && ActivateFn == WMActivate && SetTextFn == ControlSetText)
		return "done"
	}
	UpdaterDoubles_With([[_ChangeButtonNamesWith, With]], () => AssertEqual("done", ChangeButtonNames()))
	AssertEqual(1, Asked.Length)
	AssertEqual(true, Asked[1])
	Events := []
	Title := t("dialog.path_copy.title")
	AssertEqual(true, _ChangeButtonNamesWith((Name) => (Events.Push("exists:" . Name), true),
		(Name) => (Events.Push("activate:" . Name), true),
		(Text, Control) => Events.Push(Control . ":" . Text)))
	AssertEqual(_WPT_Events(["exists:" . Title, "activate:" . Title,
		"Button1:" . t("dialog.path_copy.btn_quit"), "Button2:" . t("dialog.path_copy.btn_backslash")]),
		_WPT_Events(Events))
	Logged := []
	UpdaterDoubles_With([[LoggerDebug, (Category, Message, Reason) => Logged.Push(Category . "|" . Reason)]],
		() => AssertEqual(false, _ChangeButtonNamesWith((*) => true, (*) => true, _WPT_Closed)))
	AssertEqual(_WPT_Events(["shortcuts|gone"]), _WPT_Events(Logged))
}
_WPT_Closed(*) {
	throw TargetError("gone")
}
Test("path copy: the dialog's two buttons are renamed once it exists", _WPT_ButtonNames)





; ================================
; ================================
; ======= 2/ Registry jump =======
; ================================
; ================================

_WPT_JumpPorts() {
	Asked := []
	Commit(Target, WriteFn, ExistsFn, KillFn, RunFn) {
		Asked.Push(Target)
		AssertTrue(WriteFn == Reg_WriteString && ExistsFn == WMExists && KillFn == WMKill && RunFn == Run)
		return "committed"
	}
	AssertEqual("committed", RegJump("\HKLM\Software\", Commit))
	AssertEqual("HKEY_LOCAL_MACHINE\Software", Asked[1])
}
Test("registry jump: the real registry, window and launch ports receive the key", _WPT_JumpPorts)

_WPT_Normalize() {
	for Path, Expected in Map("HKCR", "HKEY_CLASSES_ROOT", "HKCU\a", "HKEY_CURRENT_USER\a",
			"HKLM", "HKEY_LOCAL_MACHINE", "HKU\a", "HKEY_USERS\a", "HKCC", "HKEY_CURRENT_CONFIG",
			"HKEY_USERS\a", "HKEY_USERS\a", "Other\a", "Other\a")
		AssertEqual(Expected, _RegJumpNormalizePath(Path), Path)
}
Test("registry jump: each short root is written out in full", _WPT_Normalize)

; @returns {Map} "events", "result" or "error".
_WPT_Commit(Spec) {
	global _SelectionCaptureNextId
	PreviousId := _SelectionCaptureNextId
	PreviousSuspended := A_IsSuspended
	Events := [], Seen := Map("events", Events)
	Write(Root, Name, Value) => (Events.Push("write|" . Root . "|" . Name . "|" . Value), Spec.Get("write", true))
	Exists(Title) => (Events.Push("exists|" . Title), Spec.Get("open", true))
	Kill(Title) {
		Events.Push("kill|" . Title)
		if Spec.Get("during", "") == "pause"
			Suspend(true)
		else if Spec.Get("during", "") == "supersede"
			_SelectionCaptureNextId += 1
		return Spec.Get("kill", true)
	}
	Launch(Command) => Events.Push("run|" . Command)
	Lines := []
	Info(Category, Message, Reason) => Lines.Push(Category . "|" . Reason)
	try {
		UpdaterDoubles_With([[LoggerInfo, Info]], () => Seen["result"] := _RegJumpCommit("HKEY_USERS",
			Write, Exists, Kill, Launch))
	} catch as Err {
		Seen["error"] := Err.Message
	} finally {
		_SelectionCaptureNextId := PreviousId
		Suspend(PreviousSuspended)
	}
	Seen["lines"] := Lines
	return Seen
}

_WPT_CommitFlow() {
	Write := "write|HKCU\Software\Microsoft\Windows\CurrentVersion\Applets\Regedit|LastKey|HKEY_USERS"
	Exists := "exists|Registry Editor", Kill := "kill|Registry Editor"
	Launch := "run|" . ShellRunner_SystemProgramCommand("regedit.exe")
	Seen := _WPT_Commit(Map())
	AssertEqual(true, Seen["result"])
	AssertEqual(_WPT_Events([Write, Exists, Kill, Launch]), _WPT_Events(Seen["events"]))
	Seen := _WPT_Commit(Map("open", false))
	AssertEqual(true, Seen["result"])
	AssertEqual(_WPT_Events([Write, Exists, Launch]), _WPT_Events(Seen["events"]), "nothing to close")
	Seen := _WPT_Commit(Map("write", false))
	AssertEqual("Regedit LastKey registry write was refused", Seen["error"])
	AssertEqual(_WPT_Events([Write]), _WPT_Events(Seen["events"]))
	Seen := _WPT_Commit(Map("kill", false))
	AssertEqual("existing Registry Editor window could not be closed", Seen["error"])
	AssertEqual(_WPT_Events([Write, Exists, Kill]), _WPT_Events(Seen["events"]))
	for During, Reason in Map("pause", "driver paused", "supersede", "selection command superseded") {
		Seen := _WPT_Commit(Map("during", During))
		AssertEqual(false, Seen["result"], During)
		AssertEqual(_WPT_Events([Write, Exists, Kill]), _WPT_Events(Seen["events"]), During)
		AssertEqual(_WPT_Events(["Search|" . Reason]), _WPT_Events(Seen["lines"]))
	}
}
Test("registry jump: the key is stored before Regedit is replaced, and a revoked jump launches nothing",
	_WPT_CommitFlow)





; ============================
; ============================
; ======= 3/ Downloads =======
; ============================
; ============================

_WPT_Downloads() {
	Asked := [], Commands := []
	With(ResolveFn, LaunchFn) {
		Asked.Push(ResolveFn == GetKnownFolderDownloads && LaunchFn == Run)
		return "opened"
	}
	UpdaterDoubles_With([[_OpenDownloadsWith, With]], () => AssertEqual("opened", OpenDownloads()))
	AssertEqual(true, Asked[1])
	AssertEqual(true, _OpenDownloadsWith(() => "D:\My Downloads", (Command) => Commands.Push(Command)))
	AssertEqual(ShellRunner_SystemProgramCommand("explorer.exe", '"D:\My Downloads"'), Commands[1])
}
Test("open_downloads: Explorer receives the folder the Shell knows, quoted", _WPT_Downloads)

_WPT_DownloadsFailure() {
	Refuse(*) {
		throw Error("no folder")
	}
	Shown := [], Lines := []
	Notify(Message, Options) => Shown.Push(Message . "|" . Options["level"])
	Doubles := [[_OpenDownloadsWith, Refuse], [NotifierSend, Notify],
		[LoggerError, (Category, Message, Reason) => Lines.Push(Category . "|" . Reason)]]
	UpdaterDoubles_With(Doubles, () => AssertEqual(false, OpenDownloads()))
	AssertEqual(_WPT_Events([t("notify.open_downloads_failed") . "|error"]), _WPT_Events(Shown))
	AssertEqual(_WPT_Events(["Shortcuts|no folder"]), _WPT_Events(Lines))
	Doubles[2] := [NotifierSend, Refuse]
	UpdaterDoubles_With(Doubles, () => AssertEqual(false, OpenDownloads()))
}
Test("open_downloads: a folder that cannot be found is told to the user", _WPT_DownloadsFailure)

; Asks for the folder with a Shell that answers Result and, unless Empty, a path.
; @returns {Map} "path" or "error", "calls", "freed".
_WPT_Known(Result, Empty := false, Create := unset) {
	static Text := 0
	if !Text {
		Text := Buffer(64, 0)
		StrPut("E:\Down", Text, "UTF-16")
	}
	Calls := [], Freed := [], Seen := Map("calls", Calls, "freed", Freed)
	Native(Name, Args*) {
		if Name == "ole32\CoTaskMemFree" {
			Freed.Push(Args[2])
			return
		}
		Id := ""
		Loop Args[2].Size
			Id .= Format("{:02X}", NumGet(Args[2], A_Index - 1, "UChar"))
		Calls.Push(Name . " " . Args[1] . " " . Id . " " . Args[3] . " " . Args[4] . " " . Args[5] . " "
			. Args[6] . " " . Args[7] . " " . Args[8].Size . " " . Args[9])
		if !Empty
			NumPut("Ptr", Text.Ptr, Args[8])
		return Result
	}
	try Seen["path"] := IsSet(Create) ? GetKnownFolderDownloads(Native, Create) : GetKnownFolderDownloads(Native)
	catch as Err
		Seen["error"] := Err.Message
	Seen["pointer"] := Text.Ptr
	return Seen
}

_WPT_KnownFolder() {
	Head := "shell32\SHGetKnownFolderPath Ptr 90E24D373F126545916439C4925E467B UInt "
	Tail := " Ptr 0 Ptr "
	Seen := _WPT_Known(0)
	AssertEqual("E:\Down", Seen["path"])
	AssertTrue(RegExMatch(Seen["calls"][1], "^\Q" . Head . "16384" . Tail . "\E.* Int$"), Seen["calls"][1])
	AssertEqual(1, Seen["freed"].Length, "the Shell's string is released")
	AssertEqual(Seen["pointer"], Seen["freed"][1])
	AssertTrue(InStr(_WPT_Known(0, false, true)["calls"][1], " UInt 32768 Ptr ") > 0, "a writer creates it")
	Seen := _WPT_Known(-2147024891)
	AssertEqual("Downloads known-folder lookup failed (HRESULT 0x80070005).", Seen["error"])
	AssertEqual(1, Seen["freed"].Length)
	Seen := _WPT_Known(0, true)
	AssertEqual("Downloads known-folder lookup returned no path.", Seen["error"])
	AssertEqual(0, Seen["freed"].Length)
}
Test("open_downloads: the Shell names the folder and its string is released", _WPT_KnownFolder)

_WPT_FileUrl() {
	AssertEqual("C:\a b\c", DOMPathToFilesystem("file:///C:/a%20b/c"))
	for _, Url in ["file://server/x", "file:/C:/x", "xfile:///C:/x", "https://x", ""]
		AssertEqual("", DOMPathToFilesystem(Url), "<" . Url . ">")
}
Test("open_downloads: only a local file address becomes a path", _WPT_FileUrl)

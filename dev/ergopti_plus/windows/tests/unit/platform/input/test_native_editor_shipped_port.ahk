; tests/unit/platform/input/test_native_editor_shipped_port.ahk

; ==============================================================================
; MODULE: Native Editor Default Port
; DESCRIPTION:
; The default port is what production uses: the real focus query and the shipped
; DLL worker. An unknown job states each refusal, and one whole TextSend replaces
; text in a separate owned process.
; ==============================================================================

#Requires AutoHotkey v2.0

; A token no worker was begun with.
global _NEP_UNKNOWN_TOKEN := 0x454360001

_NEP_UnknownJob() {
	global _NEP_UNKNOWN_TOKEN
	AssertEqual(8, _TextSenderNativeClose(_NEP_UNKNOWN_TOKEN))
	AssertTrue(_TextSenderNativeDecide(_NEP_UNKNOWN_TOKEN, 1) != 0, "an unknown job takes no decision")
	Thrown := 0
	try _TextSenderNativePollReceipt(_NEP_UNKNOWN_TOKEN)
	catch as Err
		Thrown := Err
	AssertTrue(Thrown is Error, "an unknown job has no receipt")
	AssertContains(Thrown.Message, "native editor poll failed with status ")
	Owner := {Token: _NEP_UNKNOWN_TOKEN, Text: "x", Opts: Map(),
		Focus: Map("hwnd", 0, "control", 0, "pid", 0)}
	AssertTrue(_TextSenderNativeBegin(Owner) != 0, "an absent target begins no worker")
	AssertEqual(8, _TextSenderNativeClose(_NEP_UNKNOWN_TOKEN))
}
Test("native editor port: the shipped worker refuses what it never began (native-editor-port)", _NEP_UnknownJob)

_NEP_FocusNamesTheFocusedControl() {
	Saved := _NECP_SavedFocus()
	Window := Gui()
	Field := Window.Add("Edit", "w200")
	PreviousCritical := Critical("Off")
	try {
		Window.Show()
		WinActivate("ahk_id " . Window.Hwnd)
		AssertTrue(WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000))
		Field.Focus()
		Focus := _TextSenderNativeFocus()
		AssertEqual(Window.Hwnd, Focus["hwnd"])
		AssertEqual(Field.Hwnd, Focus["control"])
		AssertEqual(DllCall("Kernel32\GetCurrentProcessId", "UInt"), Focus["pid"])
	} finally {
		Window.Destroy()
		_NECP_RestoreFocus(Saved)
		Critical(PreviousCritical)
	}
}
Test("native editor port: focus names the window, control and process (native-editor-port)", _NEP_FocusNamesTheFocusedControl)

; Starts the owned receiver and focuses its edit control.
_NEP_StartReceiver(Peer) {
	global _DriverDir
	Peer.Task := ShellRunner_SpawnTreeOwned(A_AhkPath,
		["/ErrorStdOut=UTF-8", _DriverDir . "\tests\fixtures\core\native_editor_cross_process_receiver.ahk",
			Peer.Root, "positive", Peer.EventStem, String(ProcessExist())], _NECP_Done.Bind(Peer.State))
	AssertTrue(Peer.Task.start(), "setup: the receiver starts")
	Ready := StrSplit(_NECP_AwaitReceipt(Peer.State, Peer.Root . "\ready", "SETUP"), "|")
	Window := Integer(Ready[2]), Control := Integer(Ready[3])
	WinActivate("ahk_id " . Window)
	AssertTrue(WinWaitActive("ahk_id " . Window, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000))
	ControlFocus(Control)
	return Control
}

_NEP_StopReceiver(Peer) {
	if !IsObject(Peer.Task)
		return
	DllCall("Kernel32\SetEvent", "Ptr", Peer.Events[2], "Int")
	DllCall("Kernel32\SetEvent", "Ptr", Peer.Events[3], "Int")
	Started := A_TickCount
	while Peer.State.Calls == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
		_SR_TreePoll()
		Sleep(10)
	}
	AssertEqual(1, Peer.Task.terminate(), "the receiver must retire")
}

_NEP_WholeReplacement() {
	global _TEXT_NATIVE_OWNER, _TextSenderNativeTestPort
	AssertFalse(IsObject(_TEXT_NATIVE_OWNER), "setup: idle native owner")
	SavedPort := _TextSenderNativeTestPort, SavedFocus := _NECP_SavedFocus()
	SavedCritical := Critical("Off"), SavedSuspend := A_IsSuspended
	Stem := A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	Peer := {Root: A_Temp . "\native_editor_port_" . Stem, EventStem: "Local\NativeEditorPort_" . Stem,
		State: {Calls: 0, Code: -1, Output: "", ErrorText: ""}, Task: 0, Events: []}
	Result := {Calls: 0, Ok: false, Message: ""}
	try {
		Suspend(false)
		_TextSenderNativeTestPort := 0
		FSCreateDirectoryExclusiveStrict(Peer.Root)
		for Suffix in ["entered", "release", "stop"]
			Peer.Events.Push(_NECP_Event(Peer.EventStem . "_" . Suffix))
		Control := _NEP_StartReceiver(Peer)
		Inserted := Chr(0xE9) . Chr(0x1F642)
		TextSend(Inserted, Map("mode", "native", "erase_before", 1, "deleted_text", Chr(0x1F600),
			"admission", () => true),
			(Ok, Message) => (Result.Calls += 1, Result.Ok := Ok, Result.Message := Message))
		Started := A_TickCount
		while Result.Calls == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10)
		AssertEqual(1, Result.Calls, "the default port settles the request")
		AssertTrue(Result.Ok, "the verified replacement succeeds: " . Result.Message)
		AssertEqual("1|8|8", _NECP_AwaitReceipt(Peer.State, Peer.Root . "\settled", "BUSINESS"))
		AssertEqual("left " . Inserted . " tail", ControlGetText(Control))
		AssertFalse(IsObject(_TEXT_NATIVE_OWNER))
	} finally {
		try _NEP_StopReceiver(Peer)
		finally {
			for Handle in Peer.Events
				DllCall("Kernel32\CloseHandle", "Ptr", Handle, "Int")
			_TextSenderNativeTestPort := SavedPort
			_NECP_RestoreFocus(SavedFocus)
			Suspend(SavedSuspend)
			Critical(SavedCritical)
		}
	}
	DirDelete(Peer.Root, true)
}
Test("native editor port: the default port replaces text in another process (native-editor-port)", _NEP_WholeReplacement)

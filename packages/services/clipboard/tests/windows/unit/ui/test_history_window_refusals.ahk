; clipboard/tests/windows/unit/ui/test_history_window_refusals.ahk

; ==============================================================================
; MODULE: Clipboard History Window When It Cannot Answer (Windows)
; DESCRIPTION:
; clipboard/ui/clipboard_history.ahk: the messages that are not the page's, a
; window that closed or a session that locked before a picture came, a history not
; started, and what the rows of the menu do. The desktop is that of
; test_history_window.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_CHZ_Messages() {
	Check(Service, First, Tell, Calls, Timers, Opts) {
		Host := _HPW_Host(Calls)
		Say(Message) => Opts["OnMessage"].Call(Host, Message)
		Say("no such word"), Say(3)
		AssertEqual(0, Calls.Length, "what is no message of the page says nothing")
		Service.Copied("one", _CHC_Place()), Service.Copied("two", _CHC_Place())
		Tell(Map("action", "remove", "ids", [Service.History.Clips[1].id]))
		AssertEqual(1, Service.Undo.Length)
		Calls.Length := 0
		Say(Map("action", "cancel"))
		AssertEqual("close|info", _HUI_Join(Calls), "a page without its token may close")
		Calls.Length := 0
		Opts["OnClosed"].Call()
		AssertEqual(0, Service.Undo.Length, "what was removed is gone with the window")
		Say("ready")
		AssertEqual(0, Calls.Length, "a closed window is told nothing")
	}
	_CHU_Window(Check)
}
Test("clipboard window: only its own page is answered, until it closes (clipboard-history)", _CHZ_Messages)

_CHZ_PictureTooLate() {
	Check(Service, First, Tell, Calls, Timers, Opts) {
		; More than one turn reads.
		Service.CopiedPicture("image/png", _CHC_Bytes(KL_TRANSFER_SLICE_BYTES + 77, 7), _CHC_Place())
		Id := Service.History.Clips[1].id
		Service.Ports.Pass(5), Calls.Length := 0
		Tell(Map("action", "picture", "id", Id))
		Tell(Map("action", "copy", "items", [Map("id", Id)], "join", ""))
		Tell(Map("action", "cancel"))
		Calls.Length := 0
		Service.Ports.Pass(5)
		AssertEqual(0, Calls.Length, "a picture that opens after the window closed is neither shown nor copied")
	}
	_CHU_Window(Check)
}
Test("clipboard window: a picture that comes after it closed goes nowhere (clipboard-history)", _CHZ_PictureTooLate)

_CHZ_CopyBack() {
	Text(Service, First, Tell, Calls, Timers, Opts) {
		Service.Copied("one", _CHC_Place())
		Tell(Map("action", "copy", "items", [Map("id", Service.History.Clips[1].id)], "join", ""))
		AssertEqual("clipboard:one|close|info", _HUI_Join(Calls), "a text goes back on the clipboard")
	}
	_CHU_Window(Text)
	Unread(Service, First, Tell, Calls, Timers, Opts) {
		Service.CopiedPicture("image/png", _CHC_Bytes(1200, 7), _CHC_Place())
		Tell(Map("action", "copy", "items", [Map("id", Service.History.Clips[1].id)], "join", ""))
		AssertEqual("clipboard_history.refused", _CHU_Pushed(Calls[Calls.Length])["notice"], "a picture nothing reads is refused")
		AssertFalse(InStr(_HUI_Join(Calls), "picture:"))
	}
	Refuse(*) {
		throw Error("no picture")
	}
	_CHU_Window(Unread, , [[ClipboardCodec_Dib, Refuse]])
	AssertContains(_DCL_Log(() => _ClipboardHistory_Pasted(false, "the window left")), "The chosen copy was not pasted: the window left.")
	AssertEqual("", _DCL_Log(() => _ClipboardHistory_Pasted(true)))
}
Test("clipboard window: a copy goes back on the clipboard, or is refused (clipboard-history)", _CHZ_CopyBack)

_CHZ_NotStarted() {
	Runtime := ClipboardHistoryRuntime, Saved := Runtime.Service
	Runtime.Service := 0
	try AssertContains(_DCL_Log(() => AssertFalse(ClipboardHistory_Open((*) => 0))), "The window was asked for before the history started.")
	finally Runtime.Service := Saved
}
Test("clipboard window: it stays closed until the history starts (clipboard-history)", _CHZ_NotStarted)

_CHZ_MenuRows() {
	Check(Service, Folder) {
		Built := 0, Asked := []
		_HUI_With([[MenuRenderer_Build, (Args*) => Built := Args]], () => _ClipboardHistory_FillMenu(Menu()))
		Commands := Built[6]
		_HUI_With([[ClipboardHistory_AskForget, (*) => Asked.Push("forget")], [ClipboardHistory_StoreChoice, (Path, Value) => Asked.Push(Path . "=" . Value)],
				[WebViewHost, "TryOpen", (Name, Opts) => (Asked.Push(Name), 0)], [SFD_IsInputDesktopLocked, () => false]], () => (
			Commands[MenuCommand.CLIPBOARD_HISTORY_OPEN].Call(), Commands[MenuCommand.CLIPBOARD_HISTORY_FORGET].Call(),
			Commands[MenuCommand.CLIPBOARD_MOST].Call(200)))
		AssertEqual("clipboard_history|forget|" . ConfigKey.CLIPBOARD_MOST . "=200", _HUI_Join(Asked), "each row does what it says")
	}
	_CHU_With(Check)
}
Test("clipboard history: each row of its menu does what it says (clipboard-history)", _CHZ_MenuRows)

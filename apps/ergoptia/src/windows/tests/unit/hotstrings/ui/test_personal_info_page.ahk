; tests/unit/hotstrings/ui/test_personal_info_page.ahk

; ==============================================================================
; MODULE: Personal Information Editor Page Tests
; DESCRIPTION:
; What the personal information editor shows and saves, and how its browser is
; let go: a window that closes while the browser is still answering keeps its
; page until the answer came, a failed release is tried again, and a window
; opened meanwhile is left alone.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================
; =======================
; ======= 1/ Page =======
; =======================
; =======================

_PIP_InitText() {
	global PersonalInformation, PersonalInformationLetters, ScriptInformation
	Saved := [IsSet(PersonalInformation) ? PersonalInformation : 0, IsSet(PersonalInformationLetters) ? PersonalInformationLetters : 0, ScriptInformation]
	Strings := '],strings:{"editor.personal_info.window_title":"[editor.personal_info.window_title]","common.save":"[common.save]","common.cancel":"[common.cancel]"}})'
	Field(Key, Value, Hint) => '{key:"' . Key . '",label:"' . Key . '",value:"' . Value . '",hint:"' . Hint . '"}'
	Body() {
		AssertEqual("if(window.initData)window.initData({fields:[" . Field("city", 'P\"', "") . "," . Field("name", "Ada", "(@n<x>)") . Strings,
			_PiEdWeb_InitDataJs(), "each field with the letters that type it")
		Source := Map("information", Map("mail", "m"), "letters", Map("e", "mail"))
		AssertEqual("if(window.initData)window.initData({fields:[" . Field("mail", "m", "(@e<x>)") . Strings, _PiEdWeb_InitDataJs(Source), "the window's own copy first")
		for Broken in [5, Map(), Map("information", 1, "letters", Map()), Map("information", Map(), "letters", 1)]
			AssertEqual("", _PiEdWeb_InitDataJs(Broken))
	}
	try {
		PersonalInformation := Map("city", 'P"', "name", "Ada"), PersonalInformationLetters := Map("n", "name")
		ScriptInformation := Map("MagicKey", "x")
		_HUI_With([[t, (Key) => "[" . Key . "]"], [MagicKeyShown, (Key) => "<" . Key . ">"]], Body)
	} finally {
		ScriptInformation := Saved[3]
		if IsObject(Saved[1])
			PersonalInformation := Saved[1]
		else
			PersonalInformation := unset
		if IsObject(Saved[2])
			PersonalInformationLetters := Saved[2]
		else
			PersonalInformationLetters := unset
	}
}
Test("personal information page: each field shows its value and the letters that type it (personal-info-page)", _PIP_InitText)

; A session of the editor: window, page and source, all current.
_PIP_WithSession(Body, Extra := 0) {
	Run() {
		global _PiEdWeb_Gui, _PiEdWeb_ResetDone, _PiEdWeb_SessionEpoch, _PiEdWeb_EditorSource, _PiEdWeb_SubscriptionOwner, _PiEdWeb_RetiredHosts
		Saved := [_PiEdWeb_SubscriptionOwner, _PiEdWeb_RetiredHosts]
		_PiEdWeb_SubscriptionOwner := 0, _PiEdWeb_RetiredHosts := []
		_PiEdWeb_SessionEpoch := 7, _PiEdWeb_ResetDone := false
		_PiEdWeb_EditorSource := Map("web_epoch", 7, "active", 1, "configured_key", "key")
		Fakes := [[PersonalInfoTomlPath, () => "info.toml"], [_ConfigWriteLeaseKey, (Path) => "key"]]
		if IsObject(Extra)
			Fakes.Push(Extra*)
		try _HUI_With(Fakes, Body)
		finally _PiEdWeb_SubscriptionOwner := Saved[1], _PiEdWeb_RetiredHosts := Saved[2]
	}
	_HEM_WithState(Run)
}

_PIP_Current() {
	Body() {
		global _PiEdWeb_EditorSource, _PiEdWeb_ResetDone, _PiEdWeb_SessionEpoch
		Source := _PiEdWeb_EditorSource
		AssertTrue(_PiEdWeb_EditorSourceCurrent(7, Source) == true)
		AssertTrue(_PiEdWeb_EditorSourceCurrent(6, Source) == false, "another session")
		AssertTrue(_PiEdWeb_EditorSourceCurrent(7, Source.Clone()) == false, "another copy")
		AssertTrue(_PiEdWeb_EditorSourceCurrent(7, 0) == false)
		for Change in [["web_epoch", 6], ["active", 0], ["active", "1"], ["active", 2], ["configured_key", "other"]] {
			Before := Source[Change[1]]
			Source[Change[1]] := Change[2]
			AssertTrue(_PiEdWeb_EditorSourceCurrent(7, Source) == false, Change[1] . " " . Change[2])
			Source[Change[1]] := Before
		}
		Source.Delete("web_epoch")
		AssertTrue(_PiEdWeb_EditorSourceCurrent(7, Source) == false, "of no window")
		_PiEdWeb_SessionEpoch := 1
		AssertTrue(_PiEdWeb_EditorSourceCurrent(1, Source) == false, "not of the first window either")
		_PiEdWeb_SessionEpoch := 7, Source["web_epoch"] := 7
		Source.Delete("active")
		AssertTrue(_PiEdWeb_EditorSourceCurrent(7, Source) == false, "a copy that is not marked as shown")
		Source["active"] := 1
		_PiEdWeb_ResetDone := true
		AssertTrue(_PiEdWeb_EditorSourceCurrent(7, Source) == false, "a closed window")
	}
	_PIP_WithSession(Body)
}
Test("personal information page: only the window's own copy may be saved (personal-info-page)", _PIP_Current)

_PIP_Pushed() {
	Told := [], During := 0
	Extra := [[WebView_RunScriptAsync, _HUI_Note(Told, "page")], [_PiEdWeb_InitDataJs, (Source) => (IsObject(During) ? During.Call() : 0, "fields of " . Source["web_epoch"])]]
	Body() {
		global _PiEdWeb_WebView, _PiEdWeb_SessionEpoch
		_PiEdWeb_PushInitData()
		AssertEqual(0, Told.Length, "no page yet")
		_PiEdWeb_WebView := "view"
		_PiEdWeb_PushInitData()
		AssertEqual("page:view|fields of 7|PersonalInfoEditor", _HUI_Join(Told))
		During := () => _PiEdWeb_SessionEpoch := 8
		_PiEdWeb_PushInitData()
		_PiEdWeb_PushInitData()
		AssertEqual(1, Told.Length, "a window closed since is told nothing")
	}
	_PIP_WithSession(Body, Extra)
}
Test("personal information page: the values go to the page of this window (personal-info-page)", _PIP_Pushed)

_PIP_Saved() {
	global ScriptInformation
	Calls := [], Commits := true, Reloads := true, Adapter := 0, Held := 0
	Fakes := [[PersonalInfoCommitValues, (Args*) => (Calls.Push("commit " . _HUI_Join(Args)), Held := A_IsCritical, Commits)], [LoggerError, (*) => Calls.Push("error")],
		[LoggerInfo, (*) => Calls.Push("info")], [_PersonalInfoReportSaveFailure, (Notify) => (Calls.Push("told " . Notify), false)],
		[_EditorReloadAfterCommit, (Reload) => (Calls.Push("reload " . Reload), Reloads)], [_PersonalInfoEditorAdapterSource, (Path) => Adapter]]
	Save(Args*) {
		Calls.Length := 0
		return _PiEdWeb_Save(Args*)
	}
	Body() {
		AssertTrue(Save("values", 1, 2, 3, 4, 5, 6, Map("path", "own.toml")) == true)
		AssertEqual("commit own.toml|values|1|2|3|4|<Map>;info;reload 6", _HUI_Join(Calls, ";"), "saved where this window read it, then reloaded")
		AssertTrue(Save("values") == true)
		AssertEqual("commit user.toml|values|0|0|0|0|unset;info;reload 0", _HUI_Join(Calls, ";"))
		Adapter := Map("path", "read.toml")
		Save("values")
		AssertEqual("commit read.toml|values|0|0|0|0|<Map>", Calls[1])
		Save("values", 0, 0, 0, 0, 0, 0, Map("path", "own.toml"))
		AssertEqual("commit own.toml|values|0|0|0|0|<Map>", Calls[1], "the window's own file first")
		Adapter := Map("path", 5)
		Save("values")
		AssertEqual("commit user.toml|values|0|0|0|0|<Map>", Calls[1])
		Reloads := false
		AssertTrue(Save("values") == false, "a reload that failed is no success")
		Commits := false
		AssertTrue(Save("values", 0, 0, 0, 0, "notify") == false)
		AssertEqual("error;told notify", Calls[2] . ";" . Calls[3], "the window stays open and says so")
		AssertEqual(3, Calls.Length)
		Save("values")
		AssertEqual("told 0", Calls[3])
		PreviousCritical := Critical("On")
		try {
			Commits := true, Reloads := true
			AssertTrue(Save("values") == true)
			AssertTrue(A_IsCritical, "the caller's own hold is given back")
			AssertEqual(0, Held, "no key waits while the file is written")
		} finally Critical(PreviousCritical)
	}
	Saved := ScriptInformation
	ScriptInformation := Map("PersonalInfoTomlPath", "user.toml")
	try _HUI_With(Fakes, Body)
	finally ScriptInformation := Saved
}
Test("personal information page: a save goes to the file read, and a failure keeps the window (personal-info-page)", _PIP_Saved)





; ==========================
; ==========================
; ======= 2/ Browser =======
; ==========================
; ==========================

; A session whose window and browser note what happens to them.
_PIP_WithBrowser(Body) {
	Desk := _EDO_Desk()
	Run() {
		global _PiEdWeb_Gui, _PiEdWeb_EditorSource
		Window := _EDO_Window(Desk), Controller := _EDO_Controller(Desk)
		_PiEdWeb_Gui := Window
		Body.Call(Desk, Window, Controller, () => _PiEdWeb_BeginSubscriptions(Window, Controller, Controller.View, 7, _PiEdWeb_EditorSource))
	}
	_PIP_WithSession(Run, [[LoggerWarn, (*) => Desk.Step("warned")]])
}

; The next session of the same window.
_PIP_Renew(Window) {
	global _PiEdWeb_Gui, _PiEdWeb_ResetDone, _PiEdWeb_SessionEpoch, _PiEdWeb_EditorSource
	_PiEdWeb_Gui := Window, _PiEdWeb_ResetDone := false, _PiEdWeb_SessionEpoch := 7
	_PiEdWeb_EditorSource := Map("web_epoch", 7, "active", 1, "configured_key", "key")
}

; A closed window whose browser still has to be let go; Desk notes when it is.
_PIP_Waiting(Desk, InFlight := false) => { gui: _EDO_Window(Desk), controller: _EDO_Controller(Desk), view: 0, message: 0, navigation: 0,
	in_flight: InFlight, retired: true, closing: false, closed: false, destroy: true }

_PIP_Begin() {
	_PIP_WithBrowser(Body)
	Body(Desk, Window, Controller, Begin) {
		global _PiEdWeb_Gui, _PiEdWeb_SubscriptionOwner, _PiEdWeb_ResetDone
		_PiEdWeb_Gui := 0
		AssertEqual(0, Begin.Call(), "a window already gone")
		_PiEdWeb_Gui := Window, _PiEdWeb_ResetDone := true
		AssertEqual(0, Begin.Call(), "a closed session")
		_PiEdWeb_ResetDone := false
		Host := Begin.Call()
		AssertTrue(Host.gui == Window && Host.controller == Controller && Host.view == Controller.View && Host.epoch == 7)
		AssertEqual("0000000", Host.message . Host.navigation . Host.in_flight . Host.retired . Host.closing . Host.closed . Host.destroy)
		AssertTrue(_PiEdWeb_SubscriptionOwner == Host)
		AssertEqual(0, Begin.Call(), "one browser at a time")
	}
}
Test("personal information page: one browser belongs to the window shown (personal-info-page)", _PIP_Begin)

_PIP_Subscribe() {
	_PIP_WithBrowser(Body)
	Body(Desk, Window, Controller, Begin) {
		global _PiEdWeb_SubscriptionOwner, _PiEdWeb_Gui
		Host := Begin.Call()
		AssertTrue(_PiEdWeb_Subscribe(Host, "message", "on message") == true)
		AssertTrue(_PiEdWeb_Subscribe(Host, "navigation", "on loaded") == true)
		AssertEqual("message|navigation", _HUI_Join(Desk.Steps))
		AssertEqual("on message|on loaded", Controller.View.Handlers["message"] . "|" . Controller.View.Handlers["navigation"])
		AssertEqual("message navigation", Host.message.Name . " " . Host.navigation.Name, "kept, or the page would fall silent")
		AssertTrue(Host.in_flight == false)
		Desk.Steps := []
		Host.retired := true
		AssertTrue(_PiEdWeb_Subscribe(Host, "message", 0) == false)
		Host.retired := false, _PiEdWeb_SubscriptionOwner := 0
		AssertTrue(_PiEdWeb_Subscribe(Host, "message", 0) == false)
		_PiEdWeb_SubscriptionOwner := Host, _PiEdWeb_Gui := 0
		AssertTrue(_PiEdWeb_Subscribe(Host, "message", 0) == false)
		_PiEdWeb_Gui := Window, Host.epoch := 6
		AssertTrue(_PiEdWeb_Subscribe(Host, "message", 0) == false)
		AssertEqual(0, Desk.Steps.Length, "a window that is over asks nothing of its browser")
		Host.epoch := 7
		Fails(*) {
			throw Error("no event")
		}
		Controller.View.DefineProp("NavigationCompleted", { Call: Fails })
		Refusal := ""
		try _PiEdWeb_Subscribe(Host, "navigation", 0)
		catch Error as Err
			Refusal := Err.Message
		AssertEqual("no event", Refusal)
		AssertTrue(Host.in_flight == false && _PiEdWeb_SubscriptionOwner == Host)
	}
}
Test("personal information page: the browser's events are kept as long as the window (personal-info-page)", _PIP_Subscribe)

; The user closes the window while the browser is still registering an event.
_PIP_ClosedWhileAnswering() {
	_PIP_WithBrowser(Body)
	Body(Desk, Window, Controller, Begin) {
		global _PiEdWeb_RetiredHosts, _PiEdWeb_Gui
		Host := Begin.Call()
		AssertTrue(_PiEdWeb_Subscribe(Host, "message", 0))
		Desk.Steps := [], Desk.StopAt := "navigation"
		Desk.Then := () => (_PiEdWeb_Close(), Desk.Step("answered"))
		AssertTrue(_PiEdWeb_Subscribe(Host, "navigation", 0) == false)
		AssertEqual("navigation hidden answered unsubscribed:message unsubscribed:navigation closed destroyed", _HUI_Join(Desk.Steps, " "),
			"the window hides at once, and the browser is let go once it has answered")
		AssertEqual(0, _PiEdWeb_RetiredHosts.Length)
		AssertTrue(_PiEdWeb_Gui == 0 && Host.gui == 0 && Host.controller == 0 && Host.view == 0)
	}
}
Test("personal information page: a window closed while the browser answers waits for it (personal-info-page)", _PIP_ClosedWhileAnswering)

_PIP_Retried() {
	_PIP_WithBrowser(Body)
	Body(Desk, Window, Controller, Begin) {
		global _PiEdWeb_RetiredHosts, _PiEdWeb_SubscriptionOwner
		Host := Begin.Call()
		Fails(*) {
			Desk.Step("busy")
			throw Error("busy")
		}
		Works := Controller.GetOwnPropDesc("Close")
		Controller.DefineProp("Close", { Call: Fails })
		_PiEdWeb_Close()
		AssertEqual("hidden busy warned", _HUI_Join(Desk.Steps, " "), "a window whose browser is busy is only hidden")
		AssertTrue(_PiEdWeb_RetiredHosts.Length == 1 && Host.closing == false && Host.closed == false && _PiEdWeb_SubscriptionOwner == 0)
		_PiEdWeb_Close(Window)
		AssertEqual(1, _PiEdWeb_RetiredHosts.Length, "it waits once")
		Desk.Steps := []
		for Name in ["in_flight", "closing"] {
			Host.%Name% := true
			_PiEdWeb_RetryRetiredHosts()
			Host.%Name% := false
		}
		AssertEqual(0, Desk.Steps.Length, "not while it answers or closes")
		Controller.DefineProp("Close", Works)
		Shows := Window.GetOwnPropDesc("Destroy")
		Window.DefineProp("Destroy", { Call: Fails })
		_PiEdWeb_RetryRetiredHosts()
		Window.DefineProp("Destroy", Shows)
		_PiEdWeb_RetryRetiredHosts()
		AssertEqual("closed busy warned destroyed", _HUI_Join(Desk.Steps, " "), "each part is let go once")
		AssertEqual(0, _PiEdWeb_RetiredHosts.Length)
		_PiEdWeb_Close(Window)
		_PiEdWeb_RetryRetiredHosts()
		AssertEqual("4 0", Desk.Steps.Length . " " . _PiEdWeb_RetiredHosts.Length, "nothing is left to do")
	}
}
Test("personal information page: a browser that would not close is tried again (personal-info-page)", _PIP_Retried)

_PIP_KeptWindow() {
	_PIP_WithBrowser(Body)
	Body(Desk, Window, Controller, Begin) {
		global _PiEdWeb_RetiredHosts, _PiEdWeb_Gui
		Begin.Call()
		_PiEdWeb_Reset()
		AssertEqual("closed", _HUI_Join(Desk.Steps, " "), "its window stays when only the page ends")
		_PiEdWeb_Reset()
		AssertEqual("closed", _HUI_Join(Desk.Steps, " "), "a page already ended keeps the window it kept")
		AssertTrue(_PiEdWeb_Gui == Window)
		_PIP_Renew(Window)
		Begin.Call()
		_PiEdWeb_Close()
		AssertEqual("closed hidden closed destroyed", _HUI_Join(Desk.Steps, " "))
		_PIP_Renew(Window)
		; Its closing is asked for while its page is being let go.
		Host := Begin.Call(), Reads := 0
		Host.retired := true
		Host.DefineProp("destroy", { Get: (This) => (Reads += 1) > 1 })
		_PiEdWeb_RetiredHosts.Push(Host)
		Desk.Steps := []
		_PiEdWeb_RetryRetiredHosts()
		AssertEqual("closed destroyed", _HUI_Join(Desk.Steps, " "), "a window whose end came late still goes")
		AssertEqual(0, _PiEdWeb_RetiredHosts.Length)
	}
}
Test("personal information page: only a window that ends is destroyed (personal-info-page)", _PIP_KeptWindow)

_PIP_SeveralWaiting() {
	_PIP_WithBrowser(Body)
	Body(Desk, Window, Controller, Begin) {
		global _PiEdWeb_RetiredHosts
		Busy := _EDO_Desk(), Ready := _EDO_Desk()
		Waiting := [_PIP_Waiting(Busy, true), _PIP_Waiting(Ready), _PIP_Waiting(Busy, true)]
		_PiEdWeb_RetiredHosts := Waiting.Clone()
		Host := Begin.Call()
		AssertTrue(_PiEdWeb_Subscribe(Host, "message", 0) == true)
		AssertEqual(0, Ready.Steps.Length, "a browser that opens leaves the others alone")
		_PiEdWeb_RetryRetiredHosts()
		AssertEqual("closed destroyed", _HUI_Join(Ready.Steps, " "))
		AssertTrue(_PiEdWeb_RetiredHosts.Length == 2 && _PiEdWeb_RetiredHosts[1] == Waiting[1] && _PiEdWeb_RetiredHosts[2] == Waiting[3],
			"those that still answer keep waiting")
		; The page ends, then its window: only that window is to be destroyed.
		Waiting[1].destroy := false, Host.in_flight := true
		_PiEdWeb_Reset()
		_PiEdWeb_Close(Window)
		AssertTrue(Host.destroy == true && Waiting[1].destroy == false)
		AssertEqual(0, Busy.Steps.Length)
	}
}
Test("personal information page: each closed browser waits for itself (personal-info-page)", _PIP_SeveralWaiting)

; Another thread asks for the same closing, inside the browser's own call and
; wherever Windows may switch threads.
_PIP_LetGoOnce() {
	_PIP_WithBrowser(Body)
	Body(Desk, Window, Controller, Begin) {
		global _PiEdWeb_RetiredHosts
		Desk.StopAt := "closed", Desk.Then := _PiEdWeb_RetryRetiredHosts
		_PiEdWeb_RetiredHosts := [_PIP_Waiting(Desk)]
		_PiEdWeb_RetryRetiredHosts()
		AssertEqual("closed destroyed", _HUI_Join(Desk.Steps, " "))
		Host := _PIP_Waiting(Desk), Closing := false, Interrupted := false
		Interrupt() {
			if !A_IsCritical && !Interrupted {
				Interrupted := true
				_PiEdWeb_RetryRetiredHosts()
			}
		}
		Host.DefineProp("closing", { Get: (This) => (Seen := Closing, Interrupt(), Seen), Set: (This, Value) => (Closing := Value, Interrupt()) })
		_PiEdWeb_RetiredHosts := [Host], Desk.Steps := []
		_PiEdWeb_RetryRetiredHosts()
		AssertEqual("closed destroyed", _HUI_Join(Desk.Steps, " "))
		AssertEqual(0, _PiEdWeb_RetiredHosts.Length)
	}
}
Test("personal information page: a browser is let go once, whoever asks (personal-info-page)", _PIP_LetGoOnce)

_PIP_Reset() {
	_PIP_WithBrowser(Body)
	Body(Desk, Window, Controller, Begin) {
		global _PiEdWeb_Gui, _PiEdWeb_Controller, _PiEdWeb_WebView, _PiEdWeb_EditorSource, _PiEdWeb_ResetDone, _PiEdWeb_SessionEpoch, _PiEdWeb_RetiredHosts
		Source := _PiEdWeb_EditorSource, Receipt := "unset"
		AssertEqual(0, _PiEdWeb_Reset({}, , &Receipt))
		AssertTrue(Receipt == false && _PiEdWeb_ResetDone == false && _PiEdWeb_Gui == Window, "another window's end")
		AssertEqual(0, _PiEdWeb_Reset(Window, 6, &Receipt))
		AssertTrue(Receipt == false && _PiEdWeb_SessionEpoch == 7, "another session's end")
		; Without browser events, the window is handed back to be destroyed.
		_PiEdWeb_Controller := Controller, _PiEdWeb_WebView := Controller.View
		AssertTrue(_PiEdWeb_Reset(Window, 7, &Receipt) == Window)
		AssertTrue(Receipt == true && _PiEdWeb_ResetDone == true && _PiEdWeb_SessionEpoch == 8)
		AssertTrue(_PiEdWeb_Gui == 0 && _PiEdWeb_EditorSource == 0 && Source["active"] == false, "what it showed can no longer be saved")
		AssertTrue(!IsSet(_PiEdWeb_Controller) && !IsSet(_PiEdWeb_WebView))
		AssertEqual("closed", _HUI_Join(Desk.Steps, " "))
		AssertEqual(0, _PiEdWeb_Reset(, , &Receipt))
		AssertTrue(Receipt == false && _PiEdWeb_SessionEpoch == 8, "it ends once")
		_PiEdWeb_Close()
		AssertEqual(1, Desk.Steps.Length)
	}
	; Closed before its browser started: the window goes at once.
	_PIP_WithBrowser((Desk, Window, *) => (_PiEdWeb_Close(), AssertEqual("destroyed", Desk.Text())))
	_PIP_WithBrowser(PageFirst)
	; The page ends first and keeps its window; closing the window then ends both.
	PageFirst(Desk, Window, Controller, Begin) {
		global _PiEdWeb_Gui, _PiEdWeb_RetiredHosts
		Host := Begin.Call()
		Host.in_flight := true
		AssertEqual(0, _PiEdWeb_Reset())
		AssertTrue(_PiEdWeb_Gui == Window && Host.retired == true && Host.destroy == false && _PiEdWeb_RetiredHosts.Length == 1)
		AssertEqual(0, Desk.Steps.Length)
		_PiEdWeb_Close(Window)
		AssertTrue(_PiEdWeb_Gui == 0 && Host.destroy == true)
		AssertEqual("hidden", _HUI_Join(Desk.Steps, " "))
		Host.in_flight := false
		_PiEdWeb_RetryRetiredHosts()
		AssertEqual("hidden closed destroyed", _HUI_Join(Desk.Steps, " "))
	}
}
Test("personal information page: a window ends once, whichever part ends first (personal-info-page)", _PIP_Reset)

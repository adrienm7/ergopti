; tests/unit/hotstrings/ui/test_editor_messages.ahk

; ==============================================================================
; MODULE: Hotstring Editor Page Messages Tests
; DESCRIPTION:
; What each page message of the settings window, the personal hotstrings editor
; and the personal information editor does. Work waits until the browser's own
; call has returned, a page of a closed window is ignored, and what a page may
; not ask changes nothing.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Sessions =======
; ===========================
; ===========================

; Runs Body with the editors' own state put back afterwards.
_HEM_WithState(Body) {
	global _HCWWeb_Gui, _HCWWeb_ResetDone, _HCWWeb_SessionEpoch, _HsEdWeb_Gui, _HsEdWeb_ResetDone, _HsEdWeb_SessionEpoch
	global _PiEdWeb_Gui, _PiEdWeb_ResetDone, _PiEdWeb_SessionEpoch, _PiEdWeb_EditorSource, _HsEdWeb_OpeningSource
	global _HsEdWeb_PendingIntentJs, _HsEdWeb_OpenMode, _HCW_CATEGORY_LIST
	global _HCWWeb_Controller, _HsEdWeb_Controller, _PiEdWeb_Controller, _HCWWeb_WebView, _HsEdWeb_WebView, _PiEdWeb_WebView
	Saved := [_HCWWeb_Gui, _HCWWeb_ResetDone, _HCWWeb_SessionEpoch, _HsEdWeb_Gui, _HsEdWeb_ResetDone, _HsEdWeb_SessionEpoch,
		_PiEdWeb_Gui, _PiEdWeb_ResetDone, _PiEdWeb_SessionEpoch, _PiEdWeb_EditorSource, _HsEdWeb_OpeningSource,
		_HsEdWeb_PendingIntentJs, _HsEdWeb_OpenMode, _HCW_CATEGORY_LIST]
	try return Body.Call()
	finally {
		_HCWWeb_Gui := Saved[1], _HCWWeb_ResetDone := Saved[2], _HCWWeb_SessionEpoch := Saved[3]
		_HsEdWeb_Gui := Saved[4], _HsEdWeb_ResetDone := Saved[5], _HsEdWeb_SessionEpoch := Saved[6]
		_PiEdWeb_Gui := Saved[7], _PiEdWeb_ResetDone := Saved[8], _PiEdWeb_SessionEpoch := Saved[9]
		_PiEdWeb_EditorSource := Saved[10], _HsEdWeb_OpeningSource := Saved[11], _HsEdWeb_PendingIntentJs := Saved[12]
		_HsEdWeb_OpenMode := Saved[13], _HCW_CATEGORY_LIST := Saved[14]
		_HCWWeb_Controller := unset, _HsEdWeb_Controller := unset, _PiEdWeb_Controller := unset
		_HCWWeb_WebView := unset, _HsEdWeb_WebView := unset, _PiEdWeb_WebView := unset
	}
}

_HEM_Owners() {
	Body() {
		global _HCWWeb_Gui, _HCWWeb_ResetDone, _HCWWeb_SessionEpoch, _HsEdWeb_Gui, _HsEdWeb_ResetDone, _HsEdWeb_SessionEpoch
		Window := {}, Other := {}
		_HCWWeb_SessionEpoch := 7, _HsEdWeb_SessionEpoch := 7
		; Window shown, ended, then what each question answers for this session.
		for Row in [[0, false, "100"], [Window, false, "010"], [Other, false, "000"], [0, true, "001"], [Window, true, "000"]] {
			_HCWWeb_Gui := Row[1], _HsEdWeb_Gui := Row[1], _HCWWeb_ResetDone := Row[2], _HsEdWeb_ResetDone := Row[2]
			AssertEqual(Row[3], _HCWWeb_OpeningCurrent(7) . _HCWWeb_StartupCurrent(7, Window) . _HCWWeb_RefusalCurrent(7), "state " . A_Index)
			AssertEqual(Row[3], _HsEdWeb_OpeningCurrent(7) . _HsEdWeb_StartupCurrent(7, Window) . _HsEdWeb_RefusalCurrent(7), "state " . A_Index)
			AssertEqual("000", _HCWWeb_OpeningCurrent(6) . _HCWWeb_StartupCurrent(6, Window) . _HCWWeb_RefusalCurrent(6))
			AssertEqual("000", _HsEdWeb_OpeningCurrent(6) . _HsEdWeb_StartupCurrent(6, Window) . _HsEdWeb_RefusalCurrent(6))
		}
	}
	_HEM_WithState(Body)
}
Test("editor messages: an opening, a window and a refusal each belong to their session (editor-messages)", _HEM_Owners)

_HEM_Calls() {
	Body() {
		global _HCWWeb_SessionEpoch, _HsEdWeb_SessionEpoch, _PiEdWeb_SessionEpoch
		_HCWWeb_SessionEpoch := 7, _HsEdWeb_SessionEpoch := 7, _PiEdWeb_SessionEpoch := 7
		for Call in [_HCWWeb_SessionCall, _HsEdWeb_SessionCall, _PiEdWeb_SessionCall] {
			Calls := []
			AssertTrue(Call.Call(7, _HUI_Note(Calls, "ran"), "a", 2) == true)
			AssertTrue(Call.Call(6, _HUI_Note(Calls, "stale"), "a") == false)
			AssertEqual("ran:a|2", _HUI_Join(Calls))
		}
	}
	_HEM_WithState(Body)
}
Test("editor messages: a call of a closed window is dropped (editor-messages)", _HEM_Calls)





; ===========================
; ===========================
; ======= 2/ Messages =======
; ===========================
; ===========================

; Hands Text to one editor's message handler and returns what it then ran:
; « Name(value of "x")@delay », after the browser's call returned.
_HEM_Post(Editor, Text, Epoch := 7) {
	global _HCWWeb_SessionEpoch, _HsEdWeb_SessionEpoch, _PiEdWeb_SessionEpoch
	Timers := [], Ran := "", Raised := 0
	Args := {}
	Raise() {
		throw Error("gone")
	}
	Args.DefineProp("TryGetWebMessageAsString", { Call: (This) => IsObject(Text) ? Raise() : Text })
	Fakes := [[SetTimer, (Fn, Ms) => Timers.Push([Fn, Ms])], [TimerArmNextTick, (Fn) => Timers.Push([Fn, "next"])],
		[RecordingFieldSet, (Owner, Held) => Ran .= "keys(" . Owner . " " . Held . ")"], [LoggerWarn, (*) => Ran .= "warned"]]
	Names := Map("settings", ["_HCWWeb_PushState", "_HCWWeb_Dispatch"], "personal", ["_HsEdWeb_PushInitData", "_HsEdWeb_Save", "_HsEdWeb_SavePref",
		"_HsEdWeb_Close", "_HsEdWeb_BackupNow", "_HsEdWeb_NewClipboard", "_HsEdWeb_ExportFile", "_HsEdWeb_StoreRead", "_HsEdWeb_StoreWrite"],
		"information", ["_PiEdWeb_PushInitData", "_PiEdWeb_Save", "_PiEdWeb_Close"])
	for Name in Names[Editor]
		Fakes.Push([%Name%, _HEM_Ran.Bind((Word) => Ran .= Word, StrSplit(Name, "_")[3])])
	_HCWWeb_SessionEpoch := 7, _HsEdWeb_SessionEpoch := 7, _PiEdWeb_SessionEpoch := 7
	Handler := Editor == "settings" ? _HCWWeb_OnWebMessage : Editor == "personal" ? _HsEdWeb_OnWebMessage : _PiEdWeb_OnWebMessage
	Loaded := Editor == "settings" ? _HCWWeb_OnNavigationCompleted : Editor == "personal" ? _HsEdWeb_OnNavigationCompleted
		: _PiEdWeb_OnNavigationCompleted
	_HUI_With(Fakes, Body)
	Body() {
		if (Text == "loaded")
			Loaded.Call(Epoch, 0, 0)
		else
			Handler(Epoch, 0, Args)
		for Timer in Timers {
			AssertFalse(InStr(Ran, "("), "nothing runs inside the browser's call")
			Timer[1].Call()
			Ran .= Ran == "" ? "" : "@" . Timer[2]
		}
	}
	return Ran
}

_HEM_Ran(Note, Name, Args*) {
	Text := ""
	for Value in Args
		Text .= (A_Index == 1 ? "" : ",") . (Value is Map ? "x=" . Value.Get("x", "none") : Value)
	Note.Call(Name . "(" . Text . ")")
}

_HEM_Messages() {
	global _EDO_HOSTS
	Body() {
		for Row in [["settings", '{"action":"ready"}', "PushState()@-1"], ["settings", '{"action":"close","x":3}', "Dispatch(x=3)@-1"],
				["settings", '{"x":4}', "Dispatch(x=4)@-1"], ["settings", "loaded", "PushState()@-1"],
				["personal", '{"action":"save","data":{"x":1}}', "Save(x=1)@-1"], ["personal", '{"action":"save_pref","data":{"x":2}}', "SavePref(x=2)@-1"],
				["personal", '{"action":"save"}', "Save(x=none)@-1"], ["personal", '{"action":"close"}', "Close()@-1"],
				["personal", '{"action":"metrics.backup_now"}', "BackupNow(7)@next"], ["personal", '{"action":"new_clipboard","data":{"x":3}}', "NewClipboard(x=3)@next"],
				["personal", '{"action":"export_file","data":{"x":4}}', "ExportFile(x=4)@next"], ["personal", '{"action":"store_read"}', "StoreRead()@next"],
				["personal", '{"action":"store_write","data":{"x":5}}', "StoreWrite(x=5)@next"], ["personal", "loaded", "PushInitData()@-1"],
				["personal", '{"action":"window_focus","data":{"focused":true}}', "keys(" . _EDO_HOSTS["hotstring_editor"]["vhost"] . " 1)"],
				["personal", '{"action":"window_focus","data":{"focused":false}}', "keys(" . _EDO_HOSTS["hotstring_editor"]["vhost"] . " 0)"],
				["personal", '{"action":"window_focus","data":{}}', "warned"], ["personal", '{"action":"window_focus","data":3}', "warned"],
				["personal", '{"action":"other"}', ""], ["personal", '{"data":{}}', ""], ["information", '{"action":"ready"}', "PushInitData()@-1"],
				["information", '{"action":"cancel"}', "Close()@-1"], ["information", '{"action":"other"}', ""], ["information", '{}', ""],
				["information", "loaded", "PushInitData()@-1"]] {
			AssertEqual(Row[3], _HEM_Post(Row[1], Row[2]), Row[1] . " " . Row[2])
			if InStr(Row[3], "@") || InStr(Row[3], "keys")
				AssertEqual("", _HEM_Post(Row[1], Row[2], 6), "a page of a closed " . Row[1] . " window")
		}
		for Editor in ["settings", "personal", "information"]
			for Text in ["not JSON", "[1]", '"text"', {}]
				AssertEqual("", _HEM_Post(Editor, Text), Editor . ": an unreadable message")
	}
	_HEM_WithState(Body)
}
Test("editor messages: each message runs its own work once the browser has returned (editor-messages)", _HEM_Messages)

_HEM_InformationSave() {
	Body() {
		global _PiEdWeb_EditorSource, _PiEdWeb_ResetDone
		_PiEdWeb_ResetDone := false
		_PiEdWeb_EditorSource := Map("x", "source", "active", 1, "web_epoch", 7)
		_HUI_With([[_PersonalInfoEditorPathCurrent, (Source) => true]], () => (
			AssertEqual("Save(x=9,0,0,0,0,0,0,x=source)@-1", _HEM_Post("information", '{"action":"save","values":{"x":9}}')),
			AssertEqual("Save(x=none,0,0,0,0,0,0,x=source)@-1", _HEM_Post("information", '{"action":"save","values":3}')),
			AssertEqual("Save(x=none,0,0,0,0,0,0,x=source)@-1", _HEM_Post("information", '{"action":"save"}'))))
		AssertEqual("", _HUI_With([[_PersonalInfoEditorPathCurrent, (Source) => false]],
			() => _HEM_Post("information", '{"action":"save","values":{"x":9}}')), "the file the window showed is no longer the one in use")
	}
	_HEM_WithState(Body)
}
Test("editor messages: personal information is saved from the file the window showed (editor-messages)", _HEM_InformationSave)





; ====================================
; ====================================
; ======= 3/ Windows and pages =======
; ====================================
; ====================================

_HEM_Resize() {
	Body() {
		global _HCWWeb_Controller, _HsEdWeb_Controller, _PiEdWeb_Controller
		Fitted := []
		Fails(*) {
			throw Error("gone")
		}
		_HUI_With([[WebView_FitToWindow, (Page) => Fitted.Push(Page)]], () => (
			_HCWWeb_OnResize(0, 0, 100, 100), _HsEdWeb_OnResize(0, 0, 100, 100), _PiEdWeb_OnResize(0, 0, 100, 100)))
		AssertEqual(0, Fitted.Length, "no page yet")
		_HCWWeb_Controller := "settings", _HsEdWeb_Controller := "personal", _PiEdWeb_Controller := "information"
		_HUI_With([[WebView_FitToWindow, (Page) => Fitted.Push(Page)]], () => (
			_HCWWeb_OnResize(0, 0, 100, 100), _HsEdWeb_OnResize(0, 1, 100, 100), _PiEdWeb_OnResize(0, 0, 100, 100)))
		AssertEqual("settings|personal|information", _HUI_Join(Fitted), "a page follows its window, not a minimized one")
		_HUI_With([[WebView_FitToWindow, (Page) => Fitted.Push(Page)]], () => (
			_HCWWeb_OnResize(0, -1, 0, 0), _HsEdWeb_OnResize(0, -1, 0, 0), _PiEdWeb_OnResize(0, -1, 0, 0)))
		AssertEqual(3, Fitted.Length, "minimized again")
	}
	_HEM_WithState(Body)
}
Test("editor messages: the page follows the size of its window (editor-messages)", _HEM_Resize)

_HEM_Scripts() {
	Body() {
		global _HCWWeb_WebView, _HsEdWeb_WebView
		Told := []
		Fakes := [[WebView_RunScriptAsync, _HUI_Note(Told, "page")], [_HCWWeb_BuildStateJson, () => '{"a":1}'], [t, (Key) => "[" . Key . "]"],
			[KL_Backup_Now, (Metrics, Config) => (Told.Push("copy"), "result")], [KL_Backup_ResultJson, (Result) => "{" . Result . "}"]]
		_HUI_With(Fakes, () => (_HCWWeb_Eval("a"), _HsEdWeb_Eval("b")))
		AssertEqual(0, Told.Length, "no page to tell")
		_HCWWeb_WebView := "settings page", _HsEdWeb_WebView := "personal page"
		_HUI_With(Fakes, () => (_HCWWeb_PushState(), _HsEdWeb_Eval("b"), _HsEdWeb_ShowSaveFailure(), _HCWWeb_ReconcileState(0)))
		State := 'page:settings page|if(window.setData)window.setData({"a":1})|HotstringsConfig'
		AssertEqual(State, Told[1])
		AssertEqual("page:personal page|b|HsEditor", Told[2])
		AssertEqual('page:personal page|(function(){const e=document.getElementById("save-toast");if(e){e.textContent='
			. '"[editor.hotstrings.err_write]";e.classList.add("show");}})();|HsEditor', Told[3])
		AssertEqual(State, Told[4])
		global _HsEdWeb_SessionEpoch := 7
		_HUI_With(Fakes, () => (_HsEdWeb_BackupNow(7), _HsEdWeb_BackupNow(6)))
		AssertEqual("copy", Told[5])
		AssertEqual("page:personal page|if(window.metricsBackupResult)metricsBackupResult({result})|HsEditor", Told[6])
		AssertEqual("copy", Told[7])
		AssertEqual(7, Told.Length, "a window closed during the copy hears nothing")
	}
	_HEM_WithState(Body)
}
Test("editor messages: each page is told in its own words (editor-messages)", _HEM_Scripts)

_HEM_Closing() {
	Calls := []
	_HUI_With([[_HCWWeb_Close, _HUI_Note(Calls, "settings")], [_HsEdWeb_Close, _HUI_Note(Calls, "personal", "closed")],
		[_PiEdWeb_Close, _HUI_Note(Calls, "information")]], () => (
		_HCWWeb_OnClose("window", 1), AssertEqual("closed", _HsEdWeb_OnClose("window", 1)), _PiEdWeb_OnClose("window", 1)))
	AssertEqual("settings:0|window;personal:window;information:window", _HUI_Join(Calls, ";"), "the window that closed, no other")
	Body() {
		global _HCWWeb_Gui, _HCWWeb_ResetDone, _HCWWeb_SessionEpoch, _HsEdWeb_Gui, _HsEdWeb_ResetDone, _HsEdWeb_SessionEpoch, _HsEdWeb_OpeningSource
		Desk := _EDO_Desk()
		Window := _EDO_Window(Desk), Other := _EDO_Window(Desk)
		_HCWWeb_Gui := Window, _HCWWeb_ResetDone := false, _HCWWeb_SessionEpoch := 7
		_HsEdWeb_Gui := Window, _HsEdWeb_ResetDone := false, _HsEdWeb_SessionEpoch := 7
		AssertTrue(_HCWWeb_Close(0, Other) == false && _HCWWeb_Close(6) == false, "another window's closing")
		AssertTrue(_HsEdWeb_Close(Other) == false)
		AssertTrue(_HsEdWeb_Reset(6) == false && _HsEdWeb_Reset(7, Other) == false && _HCWWeb_Reset(6, Window) == false)
		AssertTrue(_HCWWeb_Reset(7, Other) == false)
		AssertEqual("7 7", _HCWWeb_SessionEpoch . " " . _HsEdWeb_SessionEpoch, "changes nothing")
		AssertEqual("", Desk.Text())
		_HsEdWeb_OpeningSource := Map("ready", true)
		AssertTrue(_HCWWeb_Close(7, Window) == true && _HsEdWeb_Close(Window) == true)
		AssertTrue(_HsEdWeb_OpeningSource == false, "what it showed can no longer be saved")
		AssertEqual("destroyed`ndestroyed", Desk.Text())
		AssertEqual("8 8", _HCWWeb_SessionEpoch . " " . _HsEdWeb_SessionEpoch, "what was still planned for it is stale")
		AssertTrue(_HCWWeb_ResetDone == true && _HsEdWeb_ResetDone == true)
		AssertTrue(_HCWWeb_Close() == false && _HsEdWeb_Close() == false && _HCWWeb_Reset() == false && _HsEdWeb_Reset() == false, "once")
		AssertEqual("8 8", _HCWWeb_SessionEpoch . " " . _HsEdWeb_SessionEpoch)
		_HCWWeb_ResetDone := false
		AssertTrue(_HCWWeb_Reset() == true, "without a session named, the live one ends")
		AssertEqual(9, _HCWWeb_SessionEpoch)
	}
	_HEM_WithState(Body)
}
Test("editor messages: only the window that closed is closed (editor-messages)", _HEM_Closing)

; clipboard/tests/windows/unit/ui/test_history_window.ahk

; ==============================================================================
; MODULE: Clipboard History Window Tests
; DESCRIPTION:
; The page's session, the window around it, the paste into the window the user
; came from, the lock, and the menu of the settings. The desktop and the browser
; are recorded calls; the history is real, in a folder of the test.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with a started history whose ports are the test's.
_CHU_With(Body, Enabled := true) {
	Runtime := ClipboardHistoryRuntime
	Saved := [Runtime.Service, Runtime.Watcher, Runtime.Listening, Runtime.RulesJson, Runtime.Clean, Runtime.LockWatched]
	OldHost := ClipboardHistoryWindow.Host
	Check(Folder) {
		global Features
		OldFeatures := Features, OldGate := MasterGateState()["initialized"]
		Runtime.Service := 0, Runtime.Watcher := 0, Runtime.Listening := false, Runtime.LockWatched := true
		ClipboardHistoryWindow.Host := 0
		try {
			Features := ManifestBuildFeaturesMap()
			MasterGateState()["initialized"] := false
			Features["clipboard"]["history_enabled"] := Enabled
			ClipboardHistory_Start(_CHC_Store(Folder))
			Body.Call(Runtime.Service, Folder)
		} finally {
			ClipboardHistory_Stop()
			Features := OldFeatures, MasterGateState()["initialized"] := OldGate
		}
	}
	try _CHC_With(Check)
	finally {
		Runtime.Service := Saved[1], Runtime.Watcher := Saved[2], Runtime.Listening := Saved[3]
		Runtime.RulesJson := Saved[4], Runtime.Clean := Saved[5], Runtime.LockWatched := Saved[6]
		ClipboardHistoryWindow.Host := OldHost
	}
}

; The object a push of the page carries.
_CHU_Pushed(Script) {
	static HEAD := "window.receiveClipboardHistory("
	AssertEqual(HEAD, SubStr(Script, 6, StrLen(HEAD)), "the page's own entry")
	return JsonParse(SubStr(Script, 6 + StrLen(HEAD), StrLen(Script) - 6 - StrLen(HEAD)))
}

; Opens the window on the desktop of the palette's tests: window 77 in front.
_CHU_Window(Body, Overrides := 0, Extra := 0) {
	Check(Service, Folder) {
		Calls := [], Timers := [], Opened := []
		Fakes := _HPW_Desktop(Calls, Timers, Overrides)
		Fakes.Push([SFD_IsInputDesktopLocked, () => false], [TextSend, (Text, Options, *) => Calls.Push("paste:" . Text)],
			[TextSender_SendBatch, (Keys, *) => Calls.Push("keys:" . Keys)],
			[CB_WritePicture, (Png, Dib) => (Calls.Push("picture:" . Png.Size), true)], [ClipboardCodec_Dib, (Bytes) => Buffer(1)])
		if Extra is Array
			Fakes.Push(Extra*)
		Run() {
			Host := _HPW_Host(Calls)
			AssertTrue(ClipboardHistory_Open((Opts) => (Opened.Push(Opts), Host)))
			Opts := Opened[1]
			Opts["OnReady"].Call(Host)
			First := ""
			for Call in Calls {
				if InStr(Call, "eval:") == 1
					First := _CHU_Pushed(Call)
			}
			Calls.Length := 0
			Tell(Message) {
				if First is Map
					Message["session"] := Message.Get("session", First["session"])
				Opts["OnMessage"].Call(Host, Message)
			}
			Body.Call(Service, First, Tell, Calls, Timers, Opts)
		}
		_HUI_With(Fakes, Run)
	}
	_CHU_With(Check)
}

_CHU_State() {
	Check(Service, Folder) {
		Long := ""
		loop 1000
			Long .= "éàü 漢字 "
		Service.Copied(Long, _CHC_Place()), Service.Copied('quote " \ `n and tab `t', _CHC_Place())
		Service.CopiedPicture("image/png", _CHC_Bytes(900, 3), _CHC_Place())
		Ports := Map("service", Service, "rules", ClipboardHistoryRuntime.RulesJson, "partsUpTo", 5000, "clean", true,
			"locked", () => false, "paste", (*) => true, "copy", (*) => true, "send", (*) => 0, "cancel", () => 0)
		Session := ClipboardHistorySession(Ports)
		Answer := Session.Handle("ready"), State := JsonParse(Answer["reply"])
		AssertEqual(Session.Token, State["session"])
		AssertEqual(3, State["clips"].Length)
		AssertEqual(5000, StrLen(State["clips"][3]["text"]), "the page gets the beginning of a long copy")
		AssertEqual(ClipboardHistory_Length(Long), State["clips"][3]["length"], "and its whole length")
		AssertEqual('quote " \ `n and tab `t', State["clips"][2]["text"])
		AssertEqual("image/png|900", State["clips"][1]["picture"]["mime"] . "|" . State["clips"][1]["picture"]["bytes"])
		AssertEqual("ctrl", State["keys"]["modifier"])
		AssertTrue(State["rules"].Has("trackers"), "the page's rules come with the first state")
		AssertTrue(InStr(Answer["reply"], '"pinned":false') && InStr(Answer["reply"], '"clean":true')
			&& InStr(Answer["reply"], '"stored":true'), "a flag is a JSON one")
		AssertFalse(JsonParse(Session.State()).Has("rules"), "once only")
	}
	_CHU_With(Check)
}
Test("clipboard window: the state the page receives (clipboard-history)", _CHU_State)

_CHU_Actions() {
	Check(Service, First, Tell, Calls, Timers, Opts) {
		AssertTrue(Opts["RunsWhilePaused"] == true)
		Last() => _CHU_Pushed(Calls[Calls.Length])
		Service.Copied("one", _CHC_Place()), Service.Copied("two", _CHC_Place())
		Id := Service.History.Clips[1].id
		Tell(Map("action", "patch", "id", Id, "pinned", 1, "name", "my name"))
		AssertEqual("my name|1", Last()["clips"][1]["name"] . "|" . Last()["clips"][1]["pinned"])
		Tell(Map("action", "clear"))
		AssertEqual("1|1", Last()["clips"].Length . "|" . Last()["undo"], "the pinned copy stays, the other can come back")
		Tell(Map("action", "undo"))
		AssertEqual(2, Last()["clips"].Length)
		Tell(Map("action", "remove", "ids", [Id]))
		AssertEqual(1, Last()["clips"].Length)
		Before := Calls.Length
		for Message in [Map("action", "clear", "session", "clipboard_history-0"), Map("action", "no_such_action"),
				Map("action", "remove", "ids", "all"), Map("action", 5)]
			Tell(Message)
		AssertEqual(Before, Calls.Length, "another window's message and an unknown one change nothing")
		AssertEqual(1, Service.History.Clips.Length)
		Tell(Map("action", "forget"))
		AssertEqual("clipboard_history.forgotten|0", Last()["notice"] . "|" . Last()["clips"].Length)
	}
	_CHU_Window(Check)
}
Test("clipboard window: pin, name, remove, undo, clear and forget (clipboard-history)", _CHU_Actions)

_CHU_Paste() {
	Check(Service, First, Tell, Calls, Timers, Opts) {
		Service.Copied("one", _CHC_Place()), Service.Copied("two", _CHC_Place())
		Ids := [Service.History.Clips[1].id, Service.History.Clips[2].id]
		Tell(Map("action", "paste", "items", [Map("id", Ids[1]), Map("text", "part"), Map("id", Ids[2])], "join", ", "))
		AssertEqual("close", Calls[Calls.Length - 1], "the window closes")
		AssertEqual("timer:-" . _HPW_DELAY(), Calls[Calls.Length - 2], "before anything is pasted")
		AssertFalse(InStr(_HUI_Join(Calls), "paste:"))
		Calls.Length := 0, Timers[Timers.Length].Call()
		AssertEqual("activate:77|wait:", SubStr(_HUI_Join(Calls), 1, 17), "the window the user came from is active again")
		AssertEqual("paste:two, part, one", Calls[Calls.Length], "then receives the copies, joined")
	}
	_CHU_Window(Check)
}
Test("clipboard window: a paste goes to the window the user came from (clipboard-history)", _CHU_Paste)

_CHU_PasteRefused() {
	Gone(Service, First, Tell, Calls, Timers, Opts) {
		Service.Copied("one", _CHC_Place())
		Timers.Length := 0
		Tell(Map("action", "paste", "items", [Map("id", Service.History.Clips[1].id)], "join", ""))
		AssertEqual("clipboard_history.refused", _CHU_Pushed(Calls[Calls.Length])["notice"], "a refusal is said")
		AssertEqual(0, Timers.Length, "and nothing is pasted anywhere")
		AssertFalse(InStr(_HUI_Join(Calls), "close"), "the window stays")
		for Items in [[], [Map("id", 999999)], ["x"]] {
			Tell(Map("action", "copy", "items", Items, "join", ""))
			AssertEqual("clipboard_history.refused", _CHU_Pushed(Calls[Calls.Length])["notice"])
		}
	}
	_CHU_Window(Gone, Map("exists", (*) => false))
	Away(Service, First, Tell, Calls, Timers, Opts) {
		Service.Copied("one", _CHC_Place())
		Tell(Map("action", "paste", "items", [Map("id", Service.History.Clips[1].id)], "join", ""))
		Calls.Length := 0, Timers[Timers.Length].Call()
		AssertFalse(InStr(_HUI_Join(Calls), "paste:"), "nothing is pasted in a window that did not come back")
	}
	_CHU_Window(Away, Map("wait", (*) => false, "activate", (*) => false))
}
Test("clipboard window: a paste that cannot reach its window is refused (clipboard-history)", _CHU_PasteRefused)

_CHU_Pictures() {
	Check(Service, First, Tell, Calls, Timers, Opts) {
		; More than one turn reads: it comes after the message was answered.
		Bytes := _CHC_Bytes(KL_TRANSFER_SLICE_BYTES + 77, 7)
		Service.CopiedPicture("image/png", Bytes, _CHC_Place())
		Id := Service.History.Clips[1].id
		Service.Ports.Pass(5)
		AssertEqual(0, Service.Bytes.Count, "the picture is on the disk only")
		Calls.Length := 0
		Tell(Map("action", "picture", "id", Id)), Service.Ports.Pass(1)
		Shown := _CHU_Pushed(Calls[1])["picture"]
		AssertEqual(Id, Shown["id"])
		AssertEqual("data:image/png;base64," . CryptoBase64Encode(Bytes), Shown["url"])
		Tell(Map("action", "paste", "items", [Map("id", Id), Map("text", "x")], "join", ""))
		AssertEqual("clipboard_history.refused", _CHU_Pushed(Calls[Calls.Length])["notice"], "a picture is given alone")
		Calls.Length := 0
		Tell(Map("action", "paste", "items", [Map("id", Id)], "join", "")), Service.Ports.Pass(1)
		AssertTrue(InStr(_HUI_Join(Calls), "close") > 0, "a picture read late closes the window itself")
		Calls.Length := 0, Timers[Timers.Length].Call()
		AssertEqual("picture:" . Bytes.Size . "|keys:^v", Calls[Calls.Length - 1] . "|" . Calls[Calls.Length])
	}
	_CHU_Window(Check)
}
Test("clipboard window: a picture is shown and pasted (clipboard-history)", _CHU_Pictures)

_CHU_Lock() {
	Locked := false
	Check(Service, First, Tell, Calls, Timers, Opts) {
		Service.Copied("secret", _CHC_Place())
		Locked := true
		Tell(Map("action", "clear"))
		AssertEqual("close|info", _HUI_Join(Calls), "a locked session gets nothing and the window closes")
		AssertEqual(1, Service.History.Clips.Length)
		AssertFalse(ClipboardHistory_Open((*) => 0), "it does not open on a locked session")
	}
	_CHU_Window(Check, 0, [[SFD_IsInputDesktopLocked, () => Locked]])
	Told(Service, First, Tell, Calls, Timers, Opts) {
		ClipboardHistory_OnSessionChange()
		AssertEqual("close", _HUI_Join(Calls), "the lock itself closes the window")
		ClipboardHistory_OnSessionChange()
		AssertEqual(1, Calls.Length, "once")
	}
	_CHU_Window(Told)
}
Test("clipboard window: the lock of the session closes it (clipboard-history)", _CHU_Lock)

_CHU_ToggleOff() {
	Check(Service, Folder) {
		global Features
		Service.Copied("one", _CHC_Place()), Service.Ports.Pass(5)
		AssertTrue(ClipboardHistoryRuntime.Listening)
		Stored := []
		Write(Map_, Path, Value, *) {
			Stored.Push(Path . "=" . Value)
			Found := FeatureLocateV2(Map_, Path)
			Found["v2_node"][Found["key"]] := Value
			return true
		}
		Change() {
			AssertTrue(ClipboardHistory_StoreChoice(ConfigKey.CLIPBOARD_MOST, 200))
			AssertEqual(200, Service.History.Settings["most"], "a limit chosen in the menu is applied at once")
			Result := _HS_TryLiveToggleV2(ConfigKey.CLIPBOARD_HISTORY_ENABLED)
			AssertTrue(Result.handled && Result.ok, "the switch of the menu reaches the history")
			AssertFalse(ClipboardHistoryRuntime.Listening, "turned off, nothing listens")
			AssertEqual("", _CHC_Joined(_CHC_Files(Folder)), "and nothing is left")
			AssertTrue(ClipboardHistory_ToggleFeature(ConfigKey.CLIPBOARD_HISTORY_ENABLED).ok)
			AssertTrue(ClipboardHistoryRuntime.Listening && Service.Enabled, "on again")
		}
		_HUI_With([[WriteFeatureV2, Write], [RebuildTrayMenu, () => true]], Change)
		AssertEqual(ConfigKey.CLIPBOARD_MOST . "=200", Stored[1])
		_HUI_With([[WriteFeatureV2, (*) => false]], () => AssertFalse(ClipboardHistory_ToggleFeature(ConfigKey.CLIPBOARD_HISTORY_ENABLED).ok))
		AssertTrue(Service.Enabled, "a refused write changes nothing")
		; A restored or imported scope publishes Features, then follows.
		Features["clipboard"]["days"] := 7
		ClipboardHistory_Follow()
		AssertEqual(7, Service.History.Settings["days"])
	}
	_CHU_With(Check)
}
Test("clipboard history: its settings are applied without a reload (clipboard-history)", _CHU_ToggleOff)

_CHU_Menu() {
	global _ClipboardHistoryMenu
	OldMenu := _ClipboardHistoryMenu
	Check(Service, Folder) {
		Service.Copied("four", _CHC_Place())
		Drawn := ClipboardHistory_BuildMenu()
		Labels := _SMG_Labels(Drawn)
		for Text in [t("menu.clipboard_history.open"), t("menu.clipboard_history.header_texts")]
			AssertTrue(_SMG_Find(Labels, Text) >= 0, "row « " . Text . " » is drawn")
		Usage := ClipboardHistory_UsageRows()
		AssertTrue(Usage[1]["disabled"] && _SMG_Find(Labels, Usage[1]["label"]) >= 0, "the menu says what is kept")
		AssertTrue(RegExMatch(Usage[1]["label"], "1\b.*4\b") > 0, "one copy of four characters: " . Usage[1]["label"])
		; A new copy: the rows are built again at the next open.
		ClipboardHistory_MenuStale()
		AssertEqual(1, TrayMenuItemCount(Drawn), "a placeholder until then")
		Service.Copied("eight...", _CHC_Place())
		_PEB_Sampling(() => MenuDeferred_Build(Drawn.Handle))
		AssertTrue(_SMG_Find(_SMG_Labels(Drawn), ClipboardHistory_UsageRows()[1]["label"]) >= 0, "with the new count")
		Drawn.Delete()
		Asked := []
		Forget(Answer) => _HUI_With([[Ui_MsgBox, (Text, *) => (Asked.Push(Text), Answer)]], ClipboardHistory_AskForget)
		AssertFalse(Forget("No"))
		AssertEqual(2, Service.History.Clips.Length, "nothing is forgotten without a yes")
		AssertTrue(Forget("Yes"))
		AssertEqual(0, Service.History.Clips.Length)
		AssertEqual(t("clipboard_history.forget_question"), Asked[1])
	}
	try _CHU_With(Check)
	finally _ClipboardHistoryMenu := OldMenu
}
Test("clipboard history: its menu shows, counts and forgets (clipboard-history)", _CHU_Menu)

_CHU_Off() {
	Check(Service, Folder) {
		AssertFalse(ClipboardHistoryRuntime.Listening, "off at the start, nothing listens")
		AssertEqual("", _CHC_Joined(_CHC_Files(Folder)), "and nothing is written")
		AssertThrows(() => ClipboardHistory_Start(_CHC_Store(Folder)), "it starts once")
	}
	_CHU_With(Check, false)
}
Test("clipboard history: turned off, it neither listens nor writes (clipboard-history)", _CHU_Off)

_CHU_Scope() {
	Published() {
		Path := "C:\smsfixture\config.toml"
		Publish := ShortcutsScopeLiveState(Path, Map(), [{ Section: ConfigKey.CLIPBOARD, Key: "days", Value: 7 }],
			[_SMS_Image(Path, "[clipboard]`ndays = 7`n")])
		AssertEqual(30, Features["clipboard"]["days"], "nothing moves before the commit")
		Publish.Call()
		AssertEqual(7, Features["clipboard"]["days"], "the restored limit is published")
	}
	_SMS_LiveState(Published)
	Check(Service, Folder) {
		Features["clipboard"]["days"] := 7
		_SMS_Followable("[clipboard]`ndays = 7`n",
			(Rebuilds) => AssertTrue(ShortcutsScopeFollow(Map(), () => (Rebuilds.Push(1), 1)) == true))
		AssertEqual(7, Service.History.Settings["days"], "and the history follows it")
	}
	_CHU_With(Check)
}
Test("clipboard history: a restored or imported scope reaches it (clipboard-history)", _CHU_Scope)

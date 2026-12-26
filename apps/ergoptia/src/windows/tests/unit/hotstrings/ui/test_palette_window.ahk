; tests/unit/hotstrings/ui/test_palette_window.ahk

; ==============================================================================
; MODULE: Hotstring Palette Window Tests
; DESCRIPTION:
; What happens around the palette's page: the window opens on a session, its
; answers go to the page, and a chosen hotstring is typed only in the window the
; user came from, once that window is active again. The list of a trigger with
; several results and the palette of a category follow the same rule and answer
; the waiting template once. The desktop is replaced by recorded calls.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Recorded desktop =======
; ===================================
; ===================================

/**
 * Runs Body while some functions or static methods answer for the desktop, then
 * gives each its own behaviour back.
 * @param {Array} Fakes Rows of [Function, Answer] or [Class, Method name, Answer].
 * @param {Func} Body
 * @returns {Any} What Body returned.
 */
_HUI_With(Fakes, Body) {
	Saved := []
	try {
		for Row in Fakes {
			Name := Row.Length == 3 ? Row[2] : "Call"
			Answer := Row[Row.Length]
			Saved.Push([Row[1], Name, Row[1].HasOwnProp(Name) ? Row[1].GetOwnPropDesc(Name) : 0])
			TestTimersHold(Row[1], true)
			Row[1].DefineProp(Name, { Call: _HUI_Answer.Bind(Answer) })
		}
		return Body.Call()
	} finally {
		loop Saved.Length {
			Row := Saved[Saved.Length - A_Index + 1]
			if IsObject(Row[3])
				Row[1].DefineProp(Row[2], Row[3])
			else
				Row[1].DeleteProp(Row[2])
			TestTimersHold(Row[1], false)
		}
	}
}

_HUI_Answer(Answer, Self, Args*) => Answer.Call(Args*)

; A function that notes « Name:argument|argument » in Calls and answers Result.
_HUI_Note(Calls, Name, Result := "") => (Args*) => (Calls.Push(Name . ":" . _HUI_Join(Args)), Result)

_HUI_Join(Values, Separator := "|") {
	Text := ""
	for Value in Values
		Text .= (A_Index == 1 ? "" : Separator) . (!IsSet(Value) ? "unset" : IsObject(Value) ? "<" . Type(Value) . ">" : Value)
	return Text
}

; A window host that notes what it is told.
_HPW_Host(Calls) {
	Host := {}
	Host.DefineProp("Eval", { Call: (This, Script) => Calls.Push("eval:" . Script) })
	Host.DefineProp("Close", { Call: (This) => Calls.Push("close") })
	return Host
}

; The desktop the palette was opened from: window 77 is there and comes back.
_HPW_Desktop(Calls, Timers, Overrides := 0) {
	Rows := Map(
		"foreground", [WIGetForegroundHwnd, () => 77],
		"exists", [WMHandleExists, (Hwnd) => Hwnd == 77],
		"activate", [WMActivate, _HUI_Note(Calls, "activate", true)],
		"wait", [WMWaitActive, _HUI_Note(Calls, "wait", true)],
		"timer", [TimerSetCallback, (Fn, Ms) => (Timers.Push(Fn), Calls.Push("timer:" . Ms))],
		"info", [LoggerInfo, (*) => Calls.Push("info")],
		"warn", [LoggerWarn, (*) => Calls.Push("warn")],
		"send", [SendFinalResult, _HUI_Note(Calls, "send", true)],
		"editor", [HsEdWeb_OpenWithIntent, _HUI_Note(Calls, "editor", true)],
		"clipboard", [CB_Write, _HUI_Note(Calls, "clipboard", true)],
		"pause", [TimedPause_Start, _HUI_Note(Calls, "pause", true)])
	if Overrides is Map
		for Name, Answer in Overrides
			Rows[Name] := [Rows[Name][1], Answer]
	Fakes := []
	for Name, Row in Rows
		Fakes.Push(Row)
	return Fakes
}

_HPW_DELAY() => TimingsGet("ui", "hotstring_palette_insert_delay_ms")





; =====================================
; =====================================
; ======= 2/ The palette window =======
; =====================================
; =====================================

_HPW_Clipboard() {
	Saved := ClipboardAll()
	try for Row in [["secret", true, "concealed", true], ["some text", false, "text", "some text"], ["", false, "", 0]] {
		A_Clipboard := Row[1]
		Concealed := Row[2]
		Preview := _HUI_With([[_CB_IsConcealed, () => Concealed]], HSP_ClipboardPreview)
		AssertEqual(Row[3] == "" ? 0 : 1, Preview.Count, "a password manager's item is only named")
		if (Row[3] != "")
			AssertEqual(Row[4], Preview[Row[3]])
	} finally A_Clipboard := Saved
}
Test("palette window: the New form shows the clipboard, never a password (palette-window)", _HPW_Clipboard)

_HPW_Opens() {
	Calls := [], Opened := []
	Open(Opts) {
		Opened.Push(Opts)
		return {}
	}
	Body() {
		AssertTrue(HotstringPalette_Open("#rolls", Open) == true)
		AssertEqual("info", _HUI_Join(Calls), "the opening is logged")
		Opts := Opened[1], Host := _HPW_Host(Calls)
		AssertTrue(Opts["RunsWhilePaused"] == true, "a search window opens while the driver is paused")
		Opts["OnReady"].Call(Host)
		State := Calls[2]
		AssertEqual("eval:window.receiveHotstringPalette({", SubStr(State, 1, 37))
		AssertEqual(')', SubStr(State, -1))
		Page := JsonParse(SubStr(State, 37, StrLen(State) - 37))
		AssertEqual("#rolls", Page["query"], "the opening filter")
		AssertEqual("ctrl", Page["keys"]["modifier"])
		AssertEqual("Ctrl+", Page["keys"]["modifier_label"])
		Opts["OnMessage"].Call(Host, Map("action", "pause", "session", Page["session"], "minutes", 7))
		AssertEqual("pause:7|close|info", _HUI_Join([Calls[3], Calls[4], Calls[5]]), "the pause starts, then the window closes")
		AssertEqual(5, Calls.Length)
		Opts["OnMessage"].Call(Host, "ready")
		AssertEqual(5, Calls.Length, "nothing more is said to a closed page")
		AssertTrue(HotstringPalette_Open(, (Opts) => "") == false, "a refused window says so")
	}
	Fakes := _HPW_Desktop(Calls, [])
	Fakes.Push([HotstringPalette_Catalogue, () => Map("entries", [], "records", Map())])
	Fakes.Push([HSP_ClipboardPreview, () => Map()])
	_HUI_With(Fakes, Body)
}
Test("palette window: it opens on its state and closes once an action is taken (palette-window)", _HPW_Opens)

_HPW_DefaultWindow() {
	Seen := []
	Try_(AppId, Opts) => (Seen.Push(AppId, Opts), {})
	Fakes := _HPW_Desktop([], [])
	Fakes.Push([WebViewHost, "TryOpen", Try_])
	_HUI_With(Fakes, () => AssertTrue(HotstringPalette_Open()))
	AssertEqual("hotstring_palette", Seen[1], "the palette has one window of its own")
	Calls := []
	Fakes := _HPW_Desktop(Calls, [])
	Fakes.Push([HotstringPalette_Catalogue, () => Map("entries", [], "records", Map())])
	Fakes.Push([HSP_ClipboardPreview, () => Map()])
	_HUI_With(Fakes, () => Seen[2]["OnReady"].Call(_HPW_Host(Calls)))
	AssertFalse(InStr(Calls[1], '"query"'), "it opens without a filter")
}
Test("palette window: by default the shared page opens unfiltered (palette-window)", _HPW_DefaultWindow)

_HPW_Ports() {
	Calls := [], Timers := []
	Body() {
		Ports := _HSP_Ports(77, "#x")
		AssertEqual("#x", Ports["query"])
		AssertTrue(Ports["entries"] == HotstringPalette_Catalogue && Ports["clipboard"] == HSP_ClipboardPreview)
		AssertTrue(Ports["copy"].Call("text"))
		AssertTrue(Ports["share"].Call("line"))
		AssertTrue(Ports["edit"].Call('a"b'))
		AssertTrue(Ports["create"].Call("t", 'o"p'))
		AssertTrue(Ports["pause"].Call(15))
		AssertTrue(Ports["insert"].Call(Map()) == true)
		AssertEqual('clipboard:text' . "`n" . 'clipboard:line' . "`n" . 'editor:{"kind":"edit","trigger":"a\"b"}' . "`n"
			. 'editor:{"kind":"create","trigger":"t","output":"o\"p"}' . "`n" . 'pause:15' . "`n" . "timer:-" . _HPW_DELAY(),
			_HUI_Join(Calls, "`n"))
	}
	_HUI_With(_HPW_Desktop(Calls, Timers), Body)
}
Test("palette window: each action reaches the clipboard, the editor, the pause or the desktop (palette-window)", _HPW_Ports)

_HPW_Types() {
	for Row in [[true, "typed|1|1"], [false, "{Left}|0|1"]] {
		Calls := [], Timers := []
		Record := Map("output", "typed", "send", "{Left}", "only_text", Row[1])
		_HUI_With(_HPW_Desktop(Calls, Timers), () => (
			AssertTrue(_HSP_InsertLater(77, Record) == true),
			AssertEqual("timer:-" . _HPW_DELAY(), _HUI_Join(Calls), "nothing is typed before the palette closed"),
			Timers[1].Call()))
		AssertEqual("activate:77|wait:77|" . (_HPW_DELAY() / 1000) . "|info|send:" . Row[2], _HUI_Join(
			[Calls[2], Calls[3], Calls[4], Calls[5]]), "the window comes back, then the hotstring is typed")
		AssertEqual(5, Calls.Length)
	}
}
Test("palette window: the chosen hotstring is typed in the window the user came from (palette-window)", _HPW_Types)

_HPW_WindowGone() {
	Record := Map("output", "typed", "send", "keys", "only_text", true)
	for Row in [[0, Map("exists", (*) => true)], [88, 0]] {
		Calls := [], Timers := [], Previous := Row[1]
		_HUI_With(_HPW_Desktop(Calls, Timers, Row[2]), () => (
			AssertTrue(_HSP_InsertLater(Previous, Record) == false, "the insertion is refused"),
			AssertEqual("warn", _HUI_Join(Calls)),
			AssertTrue(_HSP_ActivatePrevious(Previous) == false),
			AssertEqual("warn|warn", _HUI_Join(Calls), "no other window is brought forward"),
			_HSP_Insert(Previous, Record),
			AssertEqual("warn|warn|warn", _HUI_Join(Calls), "and nothing is typed")))
	}
	Calls := []
	_HUI_With(_HPW_Desktop(Calls, [], Map("wait", (*) => false)), () => (
		AssertTrue(_HSP_ActivatePrevious(77) == false, "the window did not come back"),
		_HSP_Insert(77, Record)))
	AssertEqual("activate:77|warn|activate:77|warn", _HUI_Join(Calls), "nothing is typed in the window in front instead")
	Calls := []
	_HUI_With(_HPW_Desktop(Calls, []), () => AssertTrue(_HSP_ActivatePrevious(77) == true))
	AssertEqual(2, Calls.Length, "a window that came back is no warning")
}
Test("palette window: nothing is typed when that window is gone or does not come back (palette-window)", _HPW_WindowGone)





; ==================================
; ==================================
; ======= 3/ The choice list =======
; ==================================
; ==================================

_HPW_ChoicePage() {
	for Lines in ["text", []]
		AssertThrows(ObjBindMethod(HotstringChoiceSession, "Call", Lines, 0), "a list needs lines")
	try HotstringChoiceSession([], 0)
	catch ValueError as Err
		AssertEqual("A choice list needs its lines.", Err.Message)
	Heard := []
	Answer(Settled := false) {
		Double := { Settled: Settled }
		Double.DefineProp("Choose", { Call: (This, Index) => Heard.Push("choose " . Index) })
		Double.DefineProp("Decline", { Call: (This, *) => Heard.Push("decline") })
		return Double
	}
	Session := HotstringChoiceSession(['a"b', "c", "d"], Answer())
	AssertEqual('{"session":"' . Session.Token . '","mode":"choose","entries":[{"id":"r1","output":"a\"b"},{"id":"r2","output":"c"},'
		. '{"id":"r3","output":"d"}],"keys":{"modifier":"ctrl"}}', Session.Handle("ready")["reply"])
	AssertTrue(Session.Handle("ready")["close"] == false)
	AssertTrue(RegExMatch(Session.Token, "^hotstring-choice-(\d+)$", &First))
	AssertEqual("hotstring-choice-" . (First[1] + 1), HotstringChoiceSession(["x"], Answer()).Token, "each list has its own token")
	Insert(Id, Token := Session.Token) => Map("action", "insert", "session", Token, "id", Id)
	for Message in ["other", 7, Map(), Insert("r4"), Insert("r0"), Insert("r01"), Insert("xr1"), Insert("r1x"), Insert(1), Insert(Map()),
			Insert("r1", "other"), Insert("r1", ""), Map("action", "insert", "session", Session.Token), Map("session", Session.Token, "id", "r1"),
			Map("action", "copy", "session", Session.Token, "id", "r1"), Map("action", "cancel", "session", "other")] {
		Result := Session.Handle(Message)
		AssertTrue(Result["reply"] == "" && Result["close"] == false, "message " . A_Index . " is ignored")
	}
	AssertEqual(0, Heard.Length)
	for Message in [Insert("r3"), Map("action", "cancel", "session", Session.Token), Map("action", "cancel")] {
		Result := Session.Handle(Message)
		AssertTrue(Result["reply"] == "" && Result["close"] == true, "message " . A_Index . " closes the list")
	}
	AssertEqual("choose 3|decline|decline", _HUI_Join(Heard))
	Late := HotstringChoiceSession(["a"], Answer(true)).Handle("ready")
	AssertTrue(Late["reply"] == "" && Late["close"] == false, "a list already answered is silent")
}
Test("choice list: the page gets its lines and only an offered one is taken (palette-window)", _HPW_ChoicePage)

_HPW_Answers() {
	Run(Act, Overrides := 0) {
		Calls := [], Timers := []
		Answer := HotstringPaletteAnswer(77, _HUI_Note(Calls, "chosen"), _HUI_Note(Calls, "cancelled"))
		_HUI_With(_HPW_Desktop(Calls, Timers, Overrides), () => (Act.Call(Answer), Timers.Length ? Timers[1].Call() : 0))
		AssertTrue(Answer.Settled == true)
		AssertTrue(Timers.Length <= 1, "one answer")
		return _HUI_Join(Calls)
	}
	Timer := "timer:-" . _HPW_DELAY() . "|"
	Back := "activate:77|wait:77|" . (_HPW_DELAY() / 1000) . "|"
	AssertEqual(Timer . Back . "chosen:4", Run((Answer) => (Answer.Choose(4), Answer.Decline(), Answer.Choose(5))))
	AssertEqual(Timer . "activate:77|warn|cancelled:", Run((Answer) => Answer.Choose(4), Map("wait", (*) => false)),
		"a window that did not come back gets no text")
	AssertEqual(Timer . "cancelled:", Run((Answer) => (Answer.Decline("closed"), Answer.Decline(), Answer.Choose(1))),
		"closing leaves the focus alone")
	AssertEqual("", Run((Answer) => (AssertTrue(Answer.Settle() == true), AssertTrue(Answer.Settle() == false), Answer.Choose(1), Answer.Decline())),
		"another action took over: nobody is told")
}
Test("choice list: the template hears one answer, in its own window (palette-window)", _HPW_Answers)

_HPW_ChooseOpens() {
	Calls := [], Timers := [], Opened := []
	Body() {
		AssertTrue(HotstringPalette_Choose(["one", "two"], _HUI_Note(Calls, "chosen"), _HUI_Note(Calls, "cancelled"),
			(Opts) => (Opened.Push(Opts), {})) == true)
		AssertEqual("info", _HUI_Join(Calls))
		Opts := Opened[1], Host := _HPW_Host(Calls)
		AssertEqual("placed", Opts["Place"].Call(300, 200))
		AssertEqual("resolve:1", Calls[2], "the caret, not the mouse")
		AssertEqual("place:at the caret|300|200", Calls[3])
		Opts["OnReady"].Call(Host)
		Page := JsonParse(SubStr(Calls[4], 37, StrLen(Calls[4]) - 37))
		AssertEqual("two", Page["entries"][2]["output"])
		Opts["OnMessage"].Call(Host, Map("action", "insert", "session", Page["session"], "id", "r2"))
		Opts["OnClosed"].Call(Host)
		AssertEqual(1, Timers.Length, "the window's own closing is no second answer")
		Timers[1].Call()
		AssertEqual("chosen:2", Calls[Calls.Length])
		Opts := 0
		AssertTrue(HotstringPalette_Choose(["one"], _HUI_Note(Calls, "chosen"), _HUI_Note(Calls, "cancelled"),
			(Refused) => (Opts := Refused, "")) == false, "a refused window says so")
		Opts["OnClosed"].Call(Host)
		AssertEqual(1, Timers.Length, "and its caller hears nothing more")
	}
	Fakes := _HPW_Desktop(Calls, Timers)
	Fakes.Push([_TooltipResolvePosition, _HUI_Note(Calls, "resolve", "at the caret")])
	Fakes.Push([_TooltipPlaceOnScreen, _HUI_Note(Calls, "place", "placed")])
	_HUI_With(Fakes, Body)
}
Test("choice list: it opens at the caret and the choice comes back (palette-window)", _HPW_ChooseOpens)

_HPW_DefaultChoice() {
	Never := (*) => Assert(false, "nobody is called")
	for Already in [true, false] {
		Calls := [], IsOpen := Already
		Fakes := _HPW_Desktop(Calls, [])
		Fakes.Push([WebViewHost, "IsOpen", (AppId) => (Calls.Push("asked " . AppId), IsOpen)])
		Fakes.Push([WebViewHost, "TryOpen", (AppId, Opts) => (Calls.Push("open " . AppId), {})])
		_HUI_With(Fakes, () => AssertTrue(HotstringPalette_Choose(["one"], Never, Never) == !IsOpen))
		AssertEqual("asked hotstring_palette" . (IsOpen ? "" : "|info|open hotstring_palette"), _HUI_Join(Calls),
			"a palette already open belongs to someone else")
	}
}
Test("choice list: a palette already open is left alone (palette-window)", _HPW_DefaultChoice)

_HPW_Picks() {
	Row := Map("id", "h1", "trigger", "go", "output", "Go", "category", "x", "category_label", "X", "personal", false)
	Catalogue := Map("entries", [Row], "records", Map("h1", Map("trigger", "go", "output", "Go")))
	for Action, Expected in Map("insert", "chosen:<Map>", "cancel", "cancelled:", "edit", 'editor:{"kind":"edit","trigger":"go"}',
			"create", 'editor:{"kind":"create","trigger":"a","output":"b"}') {
		; A closure does not see the variables of a for loop.
		Calls := [], Timers := [], Opts := 0, Act := Action, Told := "", Wanted := Expected
		Body() {
			AssertTrue(HotstringPalette_Pick(Catalogue, _HUI_Note(Calls, "chosen"), _HUI_Note(Calls, "cancelled"), (Given) => (Opts := Given, {})) == true)
			AssertFalse(Opts.Has("RunsWhilePaused"))
			Host := _HPW_Host(Calls)
			Opts["OnReady"].Call(Host)
			Page := JsonParse(SubStr(Calls[2], 37, StrLen(Calls[2]) - 37))
			AssertFalse(Page.Has("query"), "the category's rows, unfiltered")
			AssertEqual("go", Page["entries"][1]["trigger"])
			Opts["OnMessage"].Call(Host, Map("action", Act, "session", Page["session"], "id", "h1", "trigger", "a", "output", "b"))
			Opts["OnClosed"].Call(Host)
			Closed := 0
			for Call in Calls
				Closed += Call == "close"
			AssertEqual(1, Closed, Act . " closes the palette")
			AssertEqual(InStr(Wanted, "editor") ? 0 : 1, Timers.Length, "the editor took over: the template hears nothing")
			for Timer in Timers
				Timer.Call()
			for Call in Calls
				if RegExMatch(Call, "^(chosen|cancelled|editor)")
					Told .= Call
			AssertEqual(Wanted, Told)
		}
		Fakes := _HPW_Desktop(Calls, Timers)
		Fakes.Push([HSP_ClipboardPreview, () => Map()])
		_HUI_With(Fakes, Body)
	}
}
Test("choice list: a category's palette types, declines or opens the editor (palette-window)", _HPW_Picks)

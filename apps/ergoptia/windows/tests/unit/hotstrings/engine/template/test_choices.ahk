; tests/unit/hotstrings/engine/template/test_choices.ahk

; ==============================================================================
; MODULE: Template Choices And Category Draws (Windows)
; DESCRIPTION:
; The runs of hotstrings/engine/template/draws.ahk over the fakes of
; test_expansion_flow.ahk and a palette that records what it was asked to show,
; and the window side of hotstrings/ui/hotstring_choice.ahk: nothing is erased
; before the choice, the choice replaces the trigger, closing the window types the
; held end key alone, a category with nothing to type says so, a draw never
; repeats, and a list settles exactly once.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ The run =======
; ==========================
; ==========================

_TCH_Record(Trigger, Output, Overrides := 0) {
	Record := Map("trigger", Trigger, "output", Output, "send", Output, "only_text", true, "section", "", "private", false)
	if Overrides is Map
		for Name, Value in Overrides
			Record[Name] := Value
	return Record
}

; The three hotstrings the fake palette lists.
_TCH_Catalogue() {
	Entries := []
	for Row in [["h1", "bjr", "personal", "Yours"], ["h2", "go", "personal", "Yours"], ["h3", "x", "other", "Other"]]
		Entries.Push(Map("id", Row[1], "trigger", Row[2], "category", Row[3], "category_label", Row[4]))
	return Map("entries", Entries, "records", Map(
		"h1", _TCH_Record("bjr", "Bonjour", Map("section", "Greetings")),
		"h2", _TCH_Record("go", "", Map("send", "a{Left 2}", "only_text", false, "private", true)),
		"h3", _TCH_Record("x", "y")))
}

; Starts a run over a palette that records its calls in Asked and opens or not.
_TCH_Start(Compiled, Log, Asked, Held := "", Opens := true) {
	Sources := Map("clipboard", (Argument, Request, Answer) => Answer.Call(Map("value", "copied")))
	Ports := _TEF_Ports(Log, Sources)
	Ask := (Shown, Chosen, Cancelled) => (Asked.Push({ Shown: Shown, Chosen: Chosen, Cancelled: Cancelled }), Opens)
	Ports["palette"] := Map("catalogue", _TCH_Catalogue, "open", Ask, "choose", Ask)
	Ports["back"] := (Capture) => Log.Same
	Expansion := HsTplChoiceRun(Compiled, Map("erase", 3, "tail", " ", "held", Held, "private", false), Ports)
	Expansion.Run()
	return Expansion
}

_TCH_Several() {
	return HsTplAdmitEntry("Hello", 1, false, , Map("alternatives", ["Hi {clipboard}", "Bye {password}"]))
}

_TCH_ChoiceReplacesTheTrigger() {
	Compiled := _TCH_Several()
	AssertTrue(HsTplAsks(Compiled), "an entry with several results asks by default")
	AssertFalse(HsTplAsks(HsTplAdmitEntry("Hello", 1, false)), "a plain template does not")
	Log := _TEF_Log(), Asked := []
	Expansion := _TCH_Start(Compiled, Log, Asked)
	AssertEqual("Hello|Hi copied|Bye ‹password›", _TEF_Join(Asked[1].Shown), "the previews, a secret by its name")
	AssertEqual("waiting", Expansion.Outcome)
	AssertFalse(InStr(_TEF_Join(Log), "burst:") > 0, "nothing is erased before the choice")
	Asked[1].Chosen.Call(2)
	AssertContains(_TEF_Join(Log), "burst:{Backspace 3}Hi copied ")
	AssertEqual("done", Expansion.Outcome)
	AssertTrue(Log.Private, "the chosen result read a desktop value")
}
Test("hotstring template choices: the list opens on the trigger and the choice replaces it (template-choices)",
	_TCH_ChoiceReplacesTheTrigger)

_TCH_NoChoice() {
	Log := _TEF_Log(), Asked := []
	Expansion := _TCH_Start(_TCH_Several(), Log, Asked, "`n")
	Asked[1].Cancelled.Call()
	AssertContains(_TEF_Join(Log), "retype:`n")
	AssertFalse(InStr(_TEF_Join(Log), "burst:") > 0, "the trigger stays")
	AssertEqual("declined", Expansion.Outcome)
	Log := _TEF_Log(), Asked := []
	_TCH_Start(_TCH_Several(), Log, Asked, "`n")
	Log.Same := false
	Asked[1].Cancelled.Call()
	AssertFalse(InStr(_TEF_Join(Log), "retype:") > 0, "a user who left for another field gets no key there")
	Log := _TEF_Log(), Asked := []
	Expansion := _TCH_Start(_TCH_Several(), Log, Asked)
	Log.Same := false
	Asked[1].Chosen.Call(1)
	AssertEqual("cancelled", Expansion.Outcome, "nor the text")
	Log := _TEF_Log(), Asked := []
	_TCH_Start(_TCH_Several(), Log, Asked, " ", false)
	AssertContains(_TEF_Join(Log), "retype: ")
}
Test("hotstring template choices: no choice leaves the trigger and types the held key alone (template-choices)", _TCH_NoChoice)

_TCH_CategoryDraw() {
	Compiled := HsTplAdmitEntry("{random:#YOURS}", 1, false)
	Outputs := ""
	Loop 3 {
		Log := _TEF_Log()
		_TCH_Start(Compiled, Log, [])
		RegExMatch(_TEF_Join(Log), "burst:\{Backspace 3\}([^|]*)", &Match)
		Outputs .= Match[1] . "/" . Log.Private . ";"
	}
	AssertEqual("Bonjour /0;a{Left 2}/1;Bonjour /0;", Outputs, "in turn, the keys of the second pressed, a private one private")
	Rows := HsTplCategoryRows(_TCH_Catalogue(), "greetings")
	AssertEqual(1, Rows.Length, "a section names its hotstrings")
	Log := _TEF_Log(), Asked := []
	_TCH_Start(HsTplAdmitEntry("{palette:#personal}", 1, false), Log, Asked)
	AssertEqual(2, Asked[1].Shown["entries"].Length, "the palette opens on the category alone")
	Asked[1].Chosen.Call(Asked[1].Shown["records"]["h1"])
	AssertContains(_TEF_Join(Log), "burst:{Backspace 3}Bonjour ")
	for From in ["random", "palette"] {
		Log := _TEF_Log(), Asked := []
		Expansion := _TCH_Start(HsTplAdmitEntry("{" . From . ":#nowhere}", 1, false), Log, Asked)
		AssertEqual("refused:empty_category", Expansion.Outcome)
		AssertContains(_TEF_Join(Log), "notice:[hotstring_template.refusal.empty_category] nowhere")
		AssertEqual(0, Asked.Length, "no empty window opens")
	}
}
Test("hotstring template choices: a category draws in turn, opens alone, or says it is empty (template-choices)", _TCH_CategoryDraw)





; =============================
; =============================
; ======= 2/ The window =======
; =============================
; =============================

_TCH_Session() {
	Settled := []
	Answer := { Settled: false }
	Answer.DefineProp("Choose", { Call: (This, Index) => (This.Settled := true, Settled.Push(Index)) })
	Answer.DefineProp("Decline", { Call: (This, *) => (This.Settled := true, Settled.Push("declined")) })
	return [HotstringChoiceSession(['a "b"', "c"], Answer), Settled]
}

_TCH_PageContract() {
	Pair := _TCH_Session()
	Session := Pair[1], Settled := Pair[2]
	State := JsonParse(Session.Handle("ready")["reply"])
	AssertEqual("choose", State["mode"])
	AssertEqual("r1", State["entries"][1]["id"])
	AssertEqual('a "b"', State["entries"][1]["output"])
	for Foreign in [Map("action", "insert", "session", "other", "id", "r1"), Map("action", "insert", "session", Session.Token, "id", "r3"),
			Map("action", "insert", "session", Session.Token, "id", "h1"), Map("action", "copy", "session", Session.Token, "id", "r1")]
		AssertFalse(Session.Handle(Foreign)["close"], "an answer it did not offer is ignored")
	AssertTrue(Session.Handle(Map("action", "insert", "session", Session.Token, "id", "r2"))["close"])
	AssertFalse(Session.Handle(Map("action", "cancel", "session", Session.Token))["close"], "it settles once")
	AssertEqual("2", _TEF_Join(Settled))
	Pair := _TCH_Session()
	AssertTrue(Pair[1].Handle(Map("action", "cancel", "session", ""))["close"], "the page may close before its rows arrived")
	AssertEqual("declined", _TEF_Join(Pair[2]))
}
Test("hotstring choice list: the page's answers settle once (template-choices)", _TCH_PageContract)

_TCH_Opening() {
	Opened := []
	Open := (Opts) => (Opened.Push(Opts), {})
	Never := (*) => 0
	AssertTrue(HotstringPalette_Choose(["a"], Never, Never, Open))
	AssertTrue(Opened[1].Has("Place"), "the list opens at the caret")
	AssertTrue(Opened[1].Has("OnClosed"), "a window closed by the system is heard")
	AssertFalse(Opened[1].Has("RunsWhilePaused"), "a window that ends in typing waits while the driver is paused")
	AssertTrue(HotstringPalette_Pick(_TCH_Catalogue(), Never, Never, Open))
	AssertFalse(Opened[2].Has("Place"), "the palette keeps its usual place")
	AssertFalse(HotstringPalette_Choose(["a"], Never, Never, (Opts) => ""), "a refused window says so")
	Heard := []
	Answer := HotstringPaletteAnswer(0, Never, () => Heard.Push("declined"))
	Answer.Decline()
	Answer.Decline()
	Answer.Choose(1)
	Sleep(TimingsGet("ui", "hotstring_palette_insert_delay_ms") + 60)
	AssertEqual(1, Heard.Length, "one answer, once the window closed")
}
Test("hotstring choice list: it opens at the caret and answers once (template-choices)", _TCH_Opening)

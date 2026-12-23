;  tests/unit/hotstrings/ui/test_hotstring_palette.ahk

; ==============================================================================
; MODULE: Hotstring Palette Tests (Windows)
; DESCRIPTION:
; The Windows host of the hotstring palette answers the page contract the
; macOS and Linux hosts share: the « Share » line replays the shared vectors,
; the catalogue lists each live hotstring once with a private output masked,
; an action is admitted only for an offered id and the session's token, once,
; a pause is bounded in minutes, a new hotstring goes to the editor, and the
; timed pause never ends a pause the user changed by hand.
; ==============================================================================

#Requires AutoHotkey v2.0

_HSPT_ShareVectors() {
	global _SharedDir
	Vectors := JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstring_palette\share_vectors.json", "UTF-8"))
	AssertTrue(Vectors["vectors"].Length > 0, "the share vectors hold cases")
	for Vector in Vectors["vectors"]
		AssertEqual(Vector["line"], HSP_ShareLine(Vector["trigger"], Vector["output"]), Vector["id"])
}
Test("hotstring palette: the Share line replays the shared vectors", _HSPT_ShareVectors)

_HSPT_Registry() {
	return Map(
		"personal.main", [
			{ Trigger: "brb", Repl: "be right back", PlainRepl: "be right back", Category: "personal", Section: "main", OnlyText: true },
			{ Trigger: "Brb", Repl: "Be right back", PlainRepl: "Be right back", Category: "personal", Section: "main", OnlyText: true },
			{ Trigger: "@iban", Repl: "FR76", PlainRepl: "FR76", Category: "personal", Section: "main", OnlyText: true, IsPrivate: true }],
		"magickey.s", [
			{ Trigger: "go", Repl: "{Left}", PlainRepl: "{Left}", PreviewOutput: "", Category: "magickey", Section: "s", OnlyText: false },
			{ Trigger: "run", Repl: "", PlainRepl: "", Category: "magickey", Section: "s", OnlyText: true, EntryAction: Map("action", "copy") },
			{ Trigger: "tpl", Repl: "{date}", PlainRepl: "{date}", Category: "magickey", Section: "s", OnlyText: true, EntryTemplate: Map("ok", true) }],
		"off.s", [{ Trigger: "x", Repl: "y", PlainRepl: "y", Category: "off", Section: "s", OnlyText: true }])
}

_HSPT_Catalogue() {
	Catalogue := HSP_BuildCatalogue(_HSPT_Registry(), Map("off.s", true))
	Triggers := ""
	for Entry in Catalogue["entries"]
		Triggers .= (Triggers == "" ? "" : ",") . Entry["trigger"]
	AssertEqual("go,brb,@iban", Triggers, "one row per hotstring, none for an action, a template or a disabled group")
	for Entry in Catalogue["entries"] {
		if Entry["trigger"] == "@iban" {
			AssertEqual(HSP_PRIVATE_MASK, Entry["output"], "a private output is masked")
			AssertEqual("FR76", Catalogue["records"][Entry["id"]]["output"], "the record keeps the text to type")
		}
		if Entry["trigger"] == "brb"
			AssertTrue(Entry["personal"], "a personal hotstring says so")
	}
}
Test("hotstring palette: the catalogue lists each live hotstring once", _HSPT_Catalogue)

_HSPT_Session(Calls, Overrides := 0) {
	Record(Name, Result) => (Args*) => (Calls.Push([Name, Args.Length ? Args[1] : ""]), Result)
	Ports := Map(
		"entries", () => HSP_BuildCatalogue(_HSPT_Registry(), Map("off.s", true)),
		"insert", Record("insert", true), "copy", Record("copy", true), "share", Record("share", true),
		"edit", Record("edit", true), "create", Record("create", true), "pause", Record("pause", true),
		"clipboard", () => Map("concealed", true),
		"keys", () => Map("modifier", "ctrl", "modifier_label", "Ctrl+"))
	if Overrides is Map
		for Name, Port in Overrides
			Ports[Name] := Port
	return HotstringPaletteSession(Ports)
}

_HSPT_Contract() {
	Calls := []
	Session := _HSPT_Session(Calls)
	Ready := Session.Handle("ready")
	AssertTrue(InStr(Ready["reply"], '"concealed":true') > 0, "a password manager's item is flagged, not sent")
	AssertTrue(InStr(Ready["reply"], '"history":[') > 0, "the first state carries the history")
	AssertFalse(Session.Handle(Map("action", "insert", "session", Session.Token, "id", "forged"))["close"], "a forged id is refused")
	AssertFalse(Session.Handle(Map("action", "insert", "session", "stale", "id", "h1"))["close"], "a stale token is refused")
	AssertEqual(0, Calls.Length)
	AssertFalse(Session.Handle(Map("action", "pause", "session", Session.Token, "minutes", 0))["close"], "zero minutes are refused")
	AssertFalse(Session.Handle(Map("action", "pause", "session", Session.Token, "minutes", TimingsGet("ui", "timed_pause_max_minutes") + 1))["close"])
	AssertFalse(Session.Handle(Map("action", "create", "session", Session.Token, "trigger", " ", "output", "x"))["close"])
	AssertEqual(0, Calls.Length, "nothing malformed reaches a port")
	for Entry in Session.Catalogue["entries"] {
		if Entry["trigger"] == "brb"
			SharedId := Entry["id"]
	}
	Result := Session.Handle(Map("action", "share", "session", Session.Token, "id", SharedId, "history", ["cv"]))
	AssertTrue(Result["close"], "a shared hotstring closes the window")
	AssertEqual('"brb" = { output = "be right back" }', Calls[1][2])
	AssertFalse(Session.Handle(Map("action", "insert", "session", Session.Token, "id", "h2"))["close"], "a closed session refuses")
	Refused := _HSPT_Session(Calls, Map("copy", (*) => false))
	Refused.Handle("ready")
	Reply := Refused.Handle(Map("action", "copy", "session", Refused.Token, "id", "h1"))
	AssertFalse(Reply["close"], "a refused copy keeps the window")
	AssertTrue(InStr(Reply["reply"], "hotstring_palette.refused") > 0, "and says so")
	Created := _HSPT_Session(Calls)
	Created.Handle("ready")
	AssertTrue(Created.Handle(Map("action", "create", "session", Created.Token, "trigger", " ty ", "output", "thank you"))["close"])
	AssertEqual("ty", Calls[Calls.Length][2], "the trigger is trimmed for the editor")
	AssertEqual("", HSP_AdmittedHistory(["a", 1]), "a malformed history is dropped")
}
Test("hotstring palette: the session admits only offered ids, once", _HSPT_Contract)

_HSPT_TimedPause() {
	State := { Suspended: false, Toggles: 0 }
	Toggle := () => (State.Suspended := !State.Suspended, State.Toggles += 1, TimedPause_Changed(State.Suspended, (*) => 0))
	Suspended := () => State.Suspended
	Scheduled := []
	Schedule := (Fn, Ms) => (Ms != 0 ? Scheduled.Push([Fn, Ms]) : 0)
	AssertFalse(TimedPause_Start(0, Toggle, Suspended, Schedule), "zero minutes are refused")
	AssertTrue(TimedPause_Start(15, Toggle, Suspended, Schedule))
	AssertTrue(State.Suspended, "the driver is paused")
	AssertEqual(-900000, Scheduled[1][2])
	Scheduled[1][1].Call()
	AssertFalse(State.Suspended, "the pause ends on time")
	TimedPause_Start(5, Toggle, Suspended, Schedule)
	Toggle.Call()
	Toggle.Call()
	Scheduled[Scheduled.Length][1].Call()
	AssertTrue(State.Suspended, "a pause the user changed by hand is not ended by the timer")
	TimedPause_Stop((*) => 0)
	AssertFalse(TimedPause_Pending())
}
Test("hotstring palette: the timed pause keeps a pause changed by hand", _HSPT_TimedPause)

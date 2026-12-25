; tests/unit/hotstrings/ui/test_palette_state.ahk

; ==============================================================================
; MODULE: Hotstring Palette State Tests
; DESCRIPTION:
; What the palette page receives and what its answers do: the exact rows, the
; exact state, the history the up arrow recalls, the hotstring each action hands
; on, and every message the window must ignore while staying open.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Catalogue =======
; ============================
; ============================

; One spec of the live registry: a plain text output unless told otherwise.
_PST_Spec(Trigger, Output, Extra := 0) {
	Spec := { Trigger: Trigger, Repl: Output, PlainRepl: Output }
	if IsObject(Extra)
		for Name, Value in Extra.OwnProps()
			Spec.%Name% := Value
	return Spec
}

; Every field of one row and of its record, on one line.
_PST_Line(Catalogue, Index) {
	Entry := Catalogue["entries"][Index]
	Record := Catalogue["records"][Entry["id"]]
	Line := ""
	for Name in ["id", "trigger", "output", "category", "category_label", "personal"]
		Line .= Entry[Name] . "|"
	for Name in ["trigger", "output", "send", "only_text", "section", "private"]
		Line .= "|" . Record[Name]
	return Line
}

_PST_Rows() {
	Registry := Map("g", [
		_PST_Spec("a", "A"),
		_PST_Spec("shown", "B", { SourceTrigger: "written", Category: "c", Section: "s", OnlyText: true, PreviewOutput: "seen", IsPrivate: false, PersonalSource: "" }),
		_PST_Spec("k", "{Left}", { SourceTrigger: "", Category: "c", OnlyText: false, PreviewOutput: "seen", PersonalSource: "mine" }),
		_PST_Spec("n", "{Up}", { Category: "personal", OnlyText: false, IsPrivate: true })])
	Expected := ["h1|a|A|g|g|0||a|A|A|1||0",
		"h2|written|B|c|c|0||written|B|B|1|s|0",
		"h3|k|seen|c|c|1||k|seen|{Left}|0||0",
		"h4|n|••••••|personal|" . I18nLookup("category.personal") . "|1||n|{Up}|{Up}|0||1"]
	Catalogue := HSP_BuildCatalogue(Registry, Map())
	AssertEqual(Expected.Length, Catalogue["entries"].Length)
	AssertEqual(Expected.Length, Catalogue["records"].Count)
	for Index, Line in Expected
		AssertEqual(Line, _PST_Line(Catalogue, Index))
	AssertTrue(I18nLookup("category.personal") != "", "a known category has a name in the user's language")
}
Test("palette state: a row shows the hotstring and its record keeps what is typed (palette-state)", _PST_Rows)

_PST_OneRowEach() {
	Triggers(Registry) {
		Text := ""
		for Entry in HSP_BuildCatalogue(Registry, Map("off", true))["entries"]
			Text .= "[" . Entry["trigger"] . "]"
		return Text
	}
	AssertEqual("[a b][a c]", Triggers(Map("g", [_PST_Spec("a b", "1"), _PST_Spec("A B", "2"),
		_PST_Spec("a" . Chr(0xA0) . "b", "3"), _PST_Spec("a" . Chr(0x202F) . "b", "4"), _PST_Spec("a c", "5")])),
		"the case and no-break space variants of one hotstring make one row")
	; The same words split otherwise between category, section and trigger.
	AssertEqual("[x][x][c x][x]", Triggers(Map("g", [
		_PST_Spec("x", "1", { Category: "a", Section: "b c" }), _PST_Spec("x", "2", { Category: "a b", Section: "c" }),
		_PST_Spec("c x", "3", { Category: "a", Section: "b" }), _PST_Spec("x", "4", { Category: "a", Section: "b" })])),
		"two sections holding the same trigger keep a row each")
	AssertEqual("[on]", Triggers(Map("off", [_PST_Spec("gone", "1")], "on", [_PST_Spec("on", "2"),
		_PST_Spec("act", "", { EntryAction: 1 }), _PST_Spec("tpl", "", { EntryTemplate: 1 })])),
		"neither a group switched off nor an entry without text has a row")
}
Test("palette state: each hotstring has one row (palette-state)", _PST_OneRowEach)

_PST_LiveCatalogue() {
	global HSE_RegistryByGroup, HSE_DisabledGroups
	Saved := [HSE_RegistryByGroup, HSE_DisabledGroups]
	try {
		HSE_RegistryByGroup := Map("on", [_PST_Spec("yes", "1")], "off", [_PST_Spec("no", "2")])
		HSE_DisabledGroups := Map("off", true)
		Entries := HotstringPalette_Catalogue()["entries"]
		AssertEqual(1, Entries.Length)
		AssertEqual("yes", Entries[1]["trigger"])
	} finally HSE_RegistryByGroup := Saved[1], HSE_DisabledGroups := Saved[2]
}
Test("palette state: the palette lists the hotstrings on now (palette-state)", _PST_LiveCatalogue)

_PST_History() {
	Most := TimingsGet("ui", "hotstring_palette_history_searches")
	Longest := TimingsGet("ui", "hotstring_palette_history_search_length")
	Full := [], Text := Format("{:0" . Longest . "}", 0)
	loop Most
		Full.Push("s" . A_Index)
	Kept := HSP_AdmittedHistory(Full)
	AssertEqual(Most, Kept.Length, "a full history is kept")
	for Index, Past in Full
		AssertEqual(Past, Kept[Index])
	AssertFalse(Kept == Full, "the host keeps its own copy")
	Full.Push("more")
	AssertEqual("", HSP_AdmittedHistory(Full), "one search too many")
	AssertEqual(Text, HSP_AdmittedHistory([Text])[1], "the longest search")
	AssertEqual(0, HSP_AdmittedHistory([]).Length)
	for Malformed in ["cv", 3, ["cv", Text . "0"], ["cv", ""], ["cv", 12], ["cv", Map()]]
		AssertEqual("", HSP_AdmittedHistory(Malformed), "malformed history " . A_Index)
}
Test("palette state: a history over its limits is dropped whole (palette-state)", _PST_History)





; ============================
; ============================
; ======= 2/ The state =======
; ============================
; ============================

; Runs Body with a history of its own.
_PST_WithHistory(History, Body) {
	global _HSP_History
	Saved := _HSP_History
	_HSP_History := History
	try Body.Call()
	finally _HSP_History := Saved
}

; A session over three hotstrings; Calls receives « port:argument|argument ».
_PST_Session(Calls, Overrides := 0) {
	Record(Name) => (Args*) => (Calls.Push(Name . ":" . _PST_Join(Args)), true)
	Entry(Id, Trigger, Category, Personal) => Map("id", Id, "trigger", Trigger, "output", "out " . Id,
		"category", Category, "category_label", "Label " . Category, "personal", Personal)
	Rows := [Entry("h1", "o1", "x", true), Entry("h2", 't"2', "y", false), Entry("h3", "o3", "x", false)]
	Records := Map()
	for Row in Rows
		Records[Row["id"]] := Map("trigger", Row["trigger"], "output", "typed " . Row["id"], "send", "keys")
	Ports := Map("entries", () => Map("entries", Rows, "records", Records),
		"clipboard", () => Map("text", 'cl"ip'), "keys", () => Map("modifier", "ctrl", "modifier_label", "Ctrl+"))
	for Name in ["insert", "copy", "share", "edit", "create", "pause"]
		Ports[Name] := Record(Name)
	if Overrides is Map
		for Name, Port in Overrides
			Ports[Name] := Port
	return HotstringPaletteSession(Ports)
}

_PST_Join(Args) {
	Text := ""
	for Value in Args
		Text .= (A_Index == 1 ? "" : "|") . (IsObject(Value) ? "record " . Value["output"] : Value)
	return Text
}

_PST_STATE_ROWS() {
	return '"entries":[{"id":"h1","trigger":"o1","output":"out h1","category":"x","category_label":"Label x","personal":true},'
		. '{"id":"h2","trigger":"t\"2","output":"out h2","category":"y","category_label":"Label y"},'
		. '{"id":"h3","trigger":"o3","output":"out h3","category":"x","category_label":"Label x"}],'
		. '"categories":[{"id":"x","label":"Label x"},{"id":"y","label":"Label y"}],'
		. '"keys":{"modifier":"ctrl","modifier_label":"Ctrl+"},'
}

_PST_FirstState() {
	_PST_WithHistory(["old", 'q"1'], Body)
	Body() {
		Session := _PST_Session([], Map("query", "#x"))
		Head := '{"session":"' . Session.Token . '",' . _PST_STATE_ROWS() . '"clipboard":{"text":"cl\"ip"}'
		AssertEqual(Head . ',"history":["old","q\"1"],"query":"#x"}', Session.Handle("ready")["reply"], "the first state")
		AssertEqual(Head . "}", Session.Handle("ready")["reply"], "a reloaded page keeps its own search")
		Bare := _PST_Session([], Map("clipboard", () => Map()))
		AssertTrue(InStr(Bare.Handle("ready")["reply"], '"clipboard":{},"history":["old","q\"1"]}'), "no opening filter")
		Unfiltered := _PST_Session([], Map("query", "", "clipboard", () => Map("concealed", true)))
		AssertTrue(InStr(Unfiltered.Handle("ready")["reply"], '"clipboard":{"concealed":true},"history":["old","q\"1"]}'),
			"an empty filter is none")
	}
}
Test("palette state: the page receives its rows, categories, keys and history (palette-state)", _PST_FirstState)

_PST_MissingPorts() {
	Refusal(Ports) {
		try HotstringPaletteSession(Ports)
		catch TypeError as Err
			return Err.Message
		return "admitted"
	}
	AssertEqual("The hotstring palette needs its entries port.", Refusal("no map"))
	for Name in ["entries", "insert", "copy", "share", "edit", "create", "pause", "clipboard", "keys"] {
		Ports := _PST_Session([]).Ports.Clone()
		Ports[Name] := "not a function"
		AssertEqual("The hotstring palette needs its " . Name . " port.", Refusal(Ports))
		Ports.Delete(Name)
		AssertEqual("The hotstring palette needs its " . Name . " port.", Refusal(Ports))
	}
	First := _PST_Session([]).Token, Second := _PST_Session([]).Token
	AssertTrue(RegExMatch(First, "^hotstring-palette-(\d+)$", &A) && RegExMatch(Second, "^hotstring-palette-(\d+)$", &B))
	AssertEqual(A[1] + 1, B[1], "each opening has a token of its own")
}
Test("palette state: a palette without one of its ports is refused by name (palette-state)", _PST_MissingPorts)





; ==============================
; ==============================
; ======= 3/ The answers =======
; ==============================
; ==============================

_PST_Send(Session, Action, Extra*) {
	return Session.Handle(Map("action", Action, "session", Session.Token, Extra*))
}

; The window stays, says nothing and hands nothing on.
_PST_AssertIgnored(Result, Calls, Message) {
	AssertEqual("", Result["reply"], Message)
	AssertTrue(Result["close"] == false, Message)
	AssertEqual(0, Calls.Length, Message)
}

_PST_Actions() {
	_PST_WithHistory([], Body)
	Body() {
		for Row in [["insert", ["id", "h2"], "insert:record typed h2"], ["copy", ["id", "h2"], "copy:typed h2"],
				["share", ["id", "h2"], 'share:"t\"2" = { output = "typed h2" }'], ["edit", ["id", "h2"], 'edit:t"2'],
				["pause", ["minutes", 15], "pause:15"],
				["create", ["trigger", " ty ", "output", " thank you `n"], "create:ty| thank you `n"]] {
			Calls := []
			Session := _PST_Session(Calls)
			Session.Handle("ready")
			Result := _PST_Send(Session, Row[1], Row[2]*)
			AssertEqual(1, Calls.Length, Row[1])
			AssertEqual(Row[3], Calls[1])
			AssertEqual("", Result["reply"], Row[1])
			AssertTrue(Result["close"] == true, Row[1] . " closes the window")
			_PST_AssertIgnored(Session.Handle("ready"), [], "a closed palette answers nothing")
		}
	}
}
Test("palette state: each action hands its hotstring on and closes (palette-state)", _PST_Actions)

_PST_Refusals() {
	_PST_WithHistory([], Body)
	Body() {
		for Row in [["insert", ["id", "h1"]], ["copy", ["id", "h1"]], ["share", ["id", "h1"]], ["edit", ["id", "h1"]],
				["pause", ["minutes", 1]], ["create", ["trigger", "a", "output", "b"]]] {
			Session := _PST_Session([], Map(Row[1], (*) => false))
			Session.Handle("ready")
			loop 2 {
				Result := _PST_Send(Session, Row[1], Row[2]*)
				AssertTrue(Result["close"] == false, Row[1] . " refused keeps the window")
				Notice := Row[1] == "create" ? "hotstring_palette.new.refused" : "hotstring_palette.refused"
				AssertTrue(InStr(Result["reply"], ',"clipboard":{"text":"cl\"ip"},"notice":"' . Notice . '"}'), Row[1] . ": " . Result["reply"])
			}
		}
	}
}
Test("palette state: a refused action keeps the window and says so (palette-state)", _PST_Refusals)

_PST_Ignored() {
	_PST_WithHistory([], Body)
	Body() {
		Calls := []
		Session := _PST_Session(Calls)
		_PST_AssertIgnored(_PST_Send(Session, "pause", "minutes", 5), Calls, "nothing before the page is ready")
		_PST_AssertIgnored(Session.Handle("other"), Calls, "an unknown word")
		_PST_AssertIgnored(Session.Handle(7), Calls, "no message")
		Session.Handle("ready")
		_PST_AssertIgnored(Session.Handle(Map()), Calls, "an empty message")
		_PST_AssertIgnored(Session.Handle(Map("action", "pause", "session", "other", "minutes", 5)), Calls, "another window's token")
		_PST_AssertIgnored(Session.Handle(Map("action", "pause", "minutes", 5)), Calls, "no token")
		_PST_AssertIgnored(Session.Handle(Map("action", "cancel", "session", "other")), Calls, "another window's close")
		_PST_AssertIgnored(_PST_Send(Session, "dance", "id", "h1", "minutes", 5, "trigger", "a", "output", "b"), Calls, "an unknown action")
		for Action in ["insert", "copy", "edit", "share"] {
			_PST_AssertIgnored(_PST_Send(Session, Action), Calls, Action . " without an id")
			_PST_AssertIgnored(_PST_Send(Session, Action, "id", "h9"), Calls, Action . " of a row never shown")
			_PST_AssertIgnored(_PST_Send(Session, Action, "id", 1), Calls, Action . " of a number")
		}
		_PST_AssertIgnored(_PST_Send(Session, "pause"), Calls, "no duration")
		_PST_AssertIgnored(_PST_Send(Session, "pause", "minutes", "5"), Calls, "a duration in letters")
		for Pair in [["", "b"], [" ", "b"], ["a", ""], ["a", " `t`r`n"], [1, "b"], ["a", 2], [1, 2]]
			_PST_AssertIgnored(_PST_Send(Session, "create", "trigger", Pair[1], "output", Pair[2]), Calls, "form " . A_Index)
		_PST_AssertIgnored(_PST_Send(Session, "create", "trigger", "a"), Calls, "no output")
		_PST_AssertIgnored(_PST_Send(Session, "create", "output", "a"), Calls, "no trigger")
		AssertTrue(_PST_Send(Session, "pause", "minutes", 5)["close"], "the window still answers")
	}
}
Test("palette state: a malformed answer changes nothing (palette-state)", _PST_Ignored)

_PST_Cancel() {
	global _HSP_History
	_PST_WithHistory(["before"], Body)
	Body() {
		global _HSP_History
		for Token in [true, false] {
			Session := _PST_Session([])
			Result := Token ? _PST_Send(Session, "cancel", "history", ["kept"]) : Session.Handle(Map("action", "cancel"))
			AssertEqual("", Result["reply"])
			AssertTrue(Result["close"] == true, "the page may close before it is ready, with or without its token")
			AssertEqual("kept", _HSP_History[1], "its searches are kept, and no search given changes nothing")
			AssertEqual("", Session.Handle("ready")["reply"], "a closed palette answers nothing")
		}
		_HSP_History := ["before"]
		Session := _PST_Session([])
		Session.Handle("ready")
		_PST_Send(Session, "insert", "id", "h9", "history", ["", "bad"])
		AssertEqual("before", _HSP_History[1], "a malformed history is not kept")
		_PST_Send(Session, "insert", "id", "h9", "history", ["new", "er"])
		AssertEqual(2, _HSP_History.Length, "any answer brings the searches")
		AssertEqual("new", _HSP_History[1])
		_PST_Send(Session, "cancel", "history", "bad")
		AssertEqual("new", _HSP_History[1])
	}
}
Test("palette state: closing keeps the searches of the window (palette-state)", _PST_Cancel)

_PST_Busy() {
	_PST_WithHistory([], Body)
	Body() {
		Inner := []
		Fails := true
		Session := 0
		Insert(Record) {
			Inner.Push(Session.Handle("ready"), _PST_Send(Session, "cancel"))
			if Fails
				throw Error("port failure")
			return true
		}
		Session := _PST_Session([], Map("insert", Insert))
		Session.Handle("ready")
		AssertThrows(() => _PST_Send(Session, "insert", "id", "h1"), "the failure is not hidden")
		for Result in Inner
			AssertTrue(Result["reply"] == "" && Result["close"] == false, "one action at a time")
		AssertEqual(2, Inner.Length)
		Fails := false
		AssertTrue(_PST_Send(Session, "insert", "id", "h1")["close"], "a failed action does not lock the window")
		Ended := _PST_Session([])
		Ended.Close()
		AssertEqual("", Ended.Handle("ready")["reply"], "an ended session answers nothing")
		AssertTrue(Session.CallPort("copy", "text") == true, "the port's own answer comes back")
	}
}
Test("palette state: an action in progress refuses the others (palette-state)", _PST_Busy)

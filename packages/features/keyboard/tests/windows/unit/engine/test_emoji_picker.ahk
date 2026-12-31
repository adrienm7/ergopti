; packages/features/keyboard/tests/windows/unit/engine/test_emoji_picker.ahk

; ==============================================================================
; MODULE: Emoji picker window
; DESCRIPTION:
; The Windows host of the emoji picker answers the page contract the macOS and
; Linux hosts share: it replays the shared vectors of what the page and the
; state file may hold, types the emoji picked once, keeps the recent ones and
; the skin tone, and says what was refused.
; ==============================================================================

#Requires AutoHotkey v2.0

_EPT_Vectors() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\emoji_picker\session_vectors.json", "UTF-8"))
}

_EPT_Join(List) {
	Text := ""
	for Item in List
		Text .= (A_Index > 1 ? "|" : "") . Item
	return Text
}

_EPT_Shapes() {
	Vectors := _EPT_Vectors()["emojis"]
	AssertTrue(Vectors.Length > 0, "the corpus holds emojis")
	for Vector in Vectors
		AssertEqual(Vector["admitted"] ? 1 : 0, EmojiPicker_IsEmoji(Vector["text"]) ? 1 : 0, Vector["id"])
	AssertFalse(EmojiPicker_IsEmoji(4))
}
Test("emoji picker: admits what has the shape of an emoji, and nothing else", _EPT_Shapes)

_EPT_States() {
	Vectors := _EPT_Vectors()["states"]
	AssertTrue(Vectors.Length > 0, "the corpus holds states")
	for Vector in Vectors {
		State := EmojiPicker_DecodeState(Vector["text"])
		AssertEqual(Vector["tone"], State["tone"], Vector["id"])
		AssertEqual(_EPT_Join(Vector["recents"]), _EPT_Join(State["recents"]), Vector["id"])
		Again := EmojiPicker_DecodeState(EmojiPicker_EncodeState(State))
		AssertEqual(State["tone"] . _EPT_Join(State["recents"]), Again["tone"] . _EPT_Join(Again["recents"]), Vector["id"] . " written then read")
	}
	AssertEqual(0, EmojiPicker_DecodeState("")["recents"].Length)
}
Test("emoji picker: reads the state file, or starts without recent emojis", _EPT_States)

; A session over a state file held in memory.
_EPT_Session(World, Overrides := 0) {
	World.File := World.HasOwnProp("File") ? World.File : ""
	World.Typed := []
	World.Written := 0
	Ports := Map(
		"read_state", () => World.File,
		"write_state", (Text) => (World.File := Text, World.Written += 1, true),
		"names", () => "the names",
		"insert", (Emoji) => (World.Typed.Push(Emoji), true))
	if Overrides is Map
		for Name, Port in Overrides
			Ports[Name] := Port
	return EmojiPickerSession(Ports)
}

_EPT_Pick(Session, Emoji, Recents, Token := "") {
	return Session.Handle(Map("action", "pick", "session", Token == "" ? Session.Token : Token, "emoji", Emoji, "recents", Recents))
}

_EPT_Contract() {
	World := { File: '{"version":1,"recents":["😀"],"tone":2}' }
	Session := _EPT_Session(World)
	AssertFalse(_EPT_Pick(Session, "🐱", [])["close"], "a pick before the state is ignored")
	Reply := JsonParse(Session.Handle("ready")["reply"])
	AssertEqual(Session.Token, Reply["session"])
	AssertEqual("😀", _EPT_Join(Reply["recents"]))
	AssertEqual(2, Reply["tone"])
	AssertEqual(TimingsGet("ui", "emoji_picker_recents"), Reply["most"])
	AssertEqual("the names", Reply["names"])
	AssertFalse(Reply.Has("notice"))
	Many := []
	loop TimingsGet("ui", "emoji_picker_recents") + 1
		Many.Push("😀")
	for Args in [["🐱", [], "stale"], ["rm", []], ["🐱", ["rm"]], ["🐱", ""], ["🐱", Many]] {
		Ignored := _EPT_Pick(Session, Args*)
		AssertEqual("", Ignored["reply"])
		AssertFalse(Ignored["close"])
	}
	AssertEqual(0, World.Typed.Length)
	AssertEqual(0, World.Written)
	for Tone in [6, -1, 1.5, "1"]
		AssertEqual("", Session.Handle(Map("action", "tone", "session", Session.Token, "tone", Tone))["reply"])
	AssertEqual(0, World.Written, "only a skin tone is kept")
	AssertFalse(Session.Handle(Map("action", "tone", "session", Session.Token, "tone", 4))["close"])
	AssertTrue(_EPT_Pick(Session, "🐱", ["🐱", "😀"])["close"])
	AssertEqual("🐱", _EPT_Join(World.Typed))
	Kept := EmojiPicker_DecodeState(World.File)
	AssertEqual("4🐱|😀", Kept["tone"] . _EPT_Join(Kept["recents"]))
	AssertFalse(_EPT_Pick(Session, "🐱", [])["close"], "a closed session refuses")
	AssertEqual(1, World.Typed.Length)
}
Test("emoji picker: the session types an emoji once and keeps the state", _EPT_Contract)

_EPT_Refusals() {
	World := {}
	Session := _EPT_Session(World, Map("insert", (*) => false))
	Session.Handle("ready")
	Answer := _EPT_Pick(Session, "🐱", ["🐱"])
	AssertFalse(Answer["close"], "the window stays")
	AssertEqual("emoji_picker.refused", JsonParse(Answer["reply"])["notice"])
	AssertEqual(0, World.Written, "an emoji that was not typed is not a recent one")
	Unwritten := _EPT_Session(World, Map("write_state", (*) => false))
	Unwritten.Handle("ready")
	Answer := Unwritten.Handle(Map("action", "tone", "session", Unwritten.Token, "tone", 3))
	AssertEqual("emoji_picker.tone_refused", JsonParse(Answer["reply"])["notice"])
	AssertEqual(0, JsonParse(Answer["reply"])["tone"], "the former skin tone comes back")
	AssertTrue(_EPT_Pick(Unwritten, "🐱", ["🐱"])["close"], "the emoji is typed all the same")
	Early := _EPT_Session(World)
	AssertFalse(Early.Handle(Map("action", "close", "session", "stale"))["close"])
	AssertTrue(Early.Handle(Map("action", "close", "session", ""))["close"], "a page may close before its state")
	AssertEqual("", Early.Handle("ready")["reply"])
	Broken := ""
	try EmojiPickerSession(Map("read_state", () => ""))
	catch TypeError as Err
		Broken := Err.Message
	AssertTrue(InStr(Broken, "write_state") > 0, "each port is needed")
}
Test("emoji picker: the session says what was refused", _EPT_Refusals)

_EPT_Window() {
	Host := { Closed: 0, Scripts: [] }
	Host.DefineProp("Close", { Call: (This) => This.Closed += 1 })
	Host.DefineProp("Eval", { Call: (This, Script) => This.Scripts.Push(Script) })
	Opened := 0
	OpenFn := (Opts) => (Opened := Opts, Host)
	AssertTrue(EmojiPicker_Open(OpenFn))
	AssertTrue(Opened["RunsWhilePaused"])
	Opened["OnMessage"].Call(Host, Map("action", "close", "session", ""))
	AssertEqual(1, Host.Closed)
	AssertEqual(0, Host.Scripts.Length)
	AssertFalse(EmojiPicker_Open((Opts) => ""), "a refused window is not open")
	AssertTrue(StrLen(_EmojiPicker_Names()) > 0, "the names of the emojis ship in the user's language")
}
Test("emoji picker: opens its window and closes it when the page asks", _EPT_Window)

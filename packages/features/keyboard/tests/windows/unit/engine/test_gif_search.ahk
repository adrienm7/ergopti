; tests/unit/keyboard/engine/test_gif_search.ahk

; ==============================================================================
; MODULE: GIF Search On Windows
; DESCRIPTION:
; The session of the page (keyboard/engine/gifs/session.ahk) answers
; common/tests/corpus/keyboard/gif_session_vectors.json, which macOS and Linux replay
; too; its window opens, keeps the choices and the sealed key in one file, follows its
; requests to their end, and copies nothing but a picture.
; ==============================================================================

#Requires AutoHotkey v2.0

; A window that keeps what it was told.
class _GIF_Host {
	Scripts := [], Closed := false

	Eval(Script) {
		this.Scripts.Push(Script)
	}

	Close() {
		this.Closed := true
	}

	; The state told last.
	Last() {
		return JsonParse(RegExReplace(this.Scripts[this.Scripts.Length], "s)^window\.receiveGifSearch\((.*)\)$", "$1"))
	}
}

_GIF_Shared(Relative) {
	return JsonParse(FileRead(A_ScriptDir . "\..\..\common\" . Relative, "UTF-8"))
}

; A computer that answers as the test says.
class _GIF_World {
	Kept := 0, Full := false, Reference := false, Key := ""

	Clear() {
		this.Asked := [], this.Pushed := [], this.Saved := "", this.Sealed := "", this.Visited := ""
	}

	__New() {
		this.Clear()
	}

	Seal(Key) {
		this.Sealed := Key
		return this.Reference
	}

	Save(Json) {
		this.Saved := Json
		return !this.Full
	}

	; What the page got: the answer itself, or the state pushed later.
	Heard(Answer) {
		if Answer["reply"] != ""
			return JsonParse(Answer["reply"])
		return this.Pushed.Length ? JsonParse(this.Pushed[1]) : 0
	}

	Open() {
		return GifSearchSession(Map("Catalog", _GIF_Shared("keyboard\data\gif_sites.json"),
			"Load", () => this.Kept, "Save", (Json) => this.Save(Json), "Seal", (Key) => this.Seal(Key),
			"Open", (Reference) => this.Key, "Language", () => "fr",
			"Search", (Address, Done) => this.Asked.Push([Address, Done]),
			"Take", (Address, Done) => this.Asked.Push([Address, Done]),
			"Visit", (Address) => this.Visited := Address, "Push", (Json) => this.Pushed.Push(Json)))
	}
}

_GIF_Ready(State) {
	Ids := ""
	for Site in State["sites"]
		if Site["ready"]
			Ids .= Site["id"] . ","
	return Ids
}

_GIF_Join(List) {
	Out := ""
	for Item in List
		Out .= Item . ","
	return Out
}

_GIF_CheckReply(Want, Got, Label) {
	for Key, Value in Want {
		if Key != "answer" {
			AssertEqual(Value, Got[Key], Label . " " . Key)
			continue
		}
		for Part, Expected in Value
			AssertEqual(Expected, Got["answer"][Part], Label . " answer " . Part)
	}
}

_GIF_CheckSaved(Want, Json, Label) {
	Got := JsonParse(Json)
	for Name in ["on", "safe", "site"]
		AssertEqual(Want[Name], Got[Name], Label . " " . Name)
	AssertEqual(Want["keys"].Count, Got["keys"].Count, Label)
	for Name, Reference in Want["keys"]
		AssertEqual(Reference, Got["keys"][Name], Label)
}

_GIF_Replay(World, Session, Step, Label) {
	World.Clear()
	World.Full := Step.Has("save"), World.Reference := Step.Get("seal", false), World.Key := "a b/c"
	Message := Step["send"]
	if Message is Map {
		if !Message.Has("session")
			Message["session"] := Session.Token
		if Message.Get("site", "") == "klipy_gif"
			World.Key := "kk"
	}
	Answer := Session.Handle(Message)
	AssertEqual(Step.Get("close", false) ? 1 : 0, Answer["close"] ? 1 : 0, Label)
	AssertEqual(Step.Has("fetch") ? 1 : 0, World.Asked.Length, Label . ": requests")
	if Step.Has("fetch") {
		AssertEqual(Step["fetch"]["address"], World.Asked[1][1], Label)
		World.Asked[1][2].Call(Step["fetch"]["status"], Step["fetch"]["body"])
	}
	Got := World.Heard(Answer)
	AssertEqual(Step["reply"] is Map ? 1 : 0, Got is Map ? 1 : 0, Label . ": an answer")
	if Step["reply"] is Map
		_GIF_CheckReply(Step["reply"], Got, Label)
	if Step.Has("ready")
		AssertEqual(_GIF_Join(Step["ready"]), _GIF_Ready(Got), Label)
	if Step.Has("saved")
		_GIF_CheckSaved(Step["saved"], World.Saved, Label)
	if Step.Has("sealed")
		AssertEqual(Step["sealed"][2], World.Sealed, Label)
	AssertEqual(Step.Get("visit", ""), World.Visited, Label)
}

TestGifSearch_Vectors() {
	World := _GIF_World(), Session := World.Open()
	for Index, Step in _GIF_Shared("tests\corpus\keyboard\gif_session_vectors.json")["steps"]
		_GIF_Replay(World, Session, Step, "step " . Index)
}
Test("GIF search: the steps every system replays", TestGifSearch_Vectors)

TestGifSearch_LostKeyAndLateAnswers() {
	World := _GIF_World()
	World.Kept := Map("on", true, "safe", "yes", "site", "giphy", "keys", Map("giphy", "stored"))
	Session := World.Open()
	State := JsonParse(Session.Handle("ready")["reply"])
	AssertTrue(State["on"]), AssertTrue(State["safe"], "a value of another kind is the default")
	Session.Handle(Map("action", "search", "session", Session.Token, "site", "giphy", "words", "", "number", 1))
	AssertEqual(0, World.Asked.Length)
	AssertTrue(JsonParse(World.Pushed[1])["answer"]["key_lost"])
	World.Clear()
	Session.Handle(Map("action", "take", "session", Session.Token, "address", "https://i.example/a.gif", "number", 7))
	World.Asked[1][2].Call(true)
	AssertEqual(7, JsonParse(World.Pushed[1])["taken"]["number"]), AssertTrue(JsonParse(World.Pushed[1])["taken"]["ok"])
	Session.Closed := true
	World.Asked[1][2].Call(false)
	AssertEqual(1, World.Pushed.Length, "nothing is told once the window is closed")
}
Test("GIF search: a key Windows lost, and an answer after the window", TestGifSearch_LostKeyAndLateAnswers)

; Runs Body(Folder) with a folder of its own.
_GIF_WithFolder(Body) {
	Folder := A_Temp . "\ergopti-gifs-" . A_ScriptHwnd . "-" . A_TickCount . "\"
	DirCreate(Folder)
	try Body(Folder)
	finally DirDelete(Folder, true)
}

_GIF_WindowKeeps(Folder) {
	Seen := { Options: 0, Host: _GIF_Host() }
	Open(Options) {
		Seen.Options := Options
		return Seen.Host
	}
	Ports(Catalog) => GifSearch_Ports(Catalog, Folder)
	AssertTrue(GifSearch_OpenWindow(Open, Ports))
	AssertTrue(Seen.Options["RunsWhilePaused"])
	Seen.Options["OnReady"].Call(Seen.Host)
	State := Seen.Host.Last()
	AssertFalse(State["on"], "off until asked")
	Say(Message) {
		Message["session"] := State["session"]
		Seen.Options["OnMessage"].Call(Seen.Host, Message)
		return Seen.Host.Last()
	}
	Say(Map("action", "turn", "on", true))
	AssertEqual("key_kept", Say(Map("action", "key", "site", "giphy", "key", "my own key"))["notice"])
	Text := FileRead(Folder . "gif_search.json", "UTF-8")
	AssertFalse(InStr(Text, "my own key"), "the key is sealed")
	AssertEqual("my own key", _GifSearch_OpenKey(JsonParse(Text)["keys"]["giphy"]))
	AssertEqual("", _GifSearch_OpenKey("dpapi:AAAA"), "a key of another account")
	AssertTrue(_GifSearch_ReadChoices(Folder . "gif_search.json")["on"])
	Say(Map("action", "cancel"))
	AssertTrue(Seen.Host.Closed)
	FileDelete(Folder . "gif_search.json")
	FileAppend("{", Folder . "gif_search.json", "UTF-8-RAW")
	AssertEqual(0, _GifSearch_ReadChoices(Folder . "gif_search.json"), "a damaged file starts off again")
}
Test("GIF search: its window keeps the choices, and the key sealed", () => _GIF_WithFolder(_GIF_WindowKeeps))

; Writes the bytes a hexadecimal text names.
_GIF_WriteBytes(Path, Hex) {
	Bytes := Buffer(StrLen(Hex) // 2)
	Loop Bytes.Size
		NumPut("UChar", Integer("0x" . SubStr(Hex, 2 * A_Index - 1, 2)), Bytes, A_Index - 1)
	File := FileOpen(Path, "w")
	File.RawWrite(Bytes), File.Close()
}

_GIF_KnowsPictures(Folder) {
	Catalog := _GIF_Shared("keyboard\data\gif_sites.json")
	for Sample in [["474946383961aabb", "gif"], ["474946383761aabb", "gif"], ["52494646010203045745425056503820", "webp"],
			["89504e470d0a1a0a00", "png"], ["ffd8ffe000", "jpeg"], ["3c21646f6374797065", ""],
			["524946460102030457415645", ""]] {
		_GIF_WriteBytes(Folder . "a", Sample[1])
		File := FileOpen(Folder . "a", "r"), Start := Buffer(File.Length)
		File.RawRead(Start), File.Close()
		AssertEqual(Sample[2], CB_PictureKind(Start, Catalog["pictures"]), Sample[1])
	}
	_GIF_WriteBytes(Folder . "a", "3c21646f6374797065")
	AssertFalse(GifSearch_Copy(Folder, "a", Catalog), "a page is no picture")
	AssertEqual("", _GIF_Pictures(Folder))
}
Test("GIF search: a picture is known by its first bytes", () => _GIF_WithFolder(_GIF_KnowsPictures))

_GIF_Pictures(Folder) {
	Names := ""
	Loop Files Folder . "ergopti-picture.*"
		Names .= A_LoopFileName . ","
	return Names
}

_GIF_Copies(Folder) {
	Catalog := _GIF_Shared("keyboard\data\gif_sites.json")
	Saved := ClipboardAll()
	try {
		_GIF_WriteBytes(Folder . "a", "474946383961aabb")
		AssertTrue(GifSearch_Copy(Folder, "a", Catalog))
		_GIF_WriteBytes(Folder . "a", "89504e470d0a1a0a00")
		AssertTrue(GifSearch_Copy(Folder, "a", Catalog))
		AssertEqual("ergopti-picture.png,", _GIF_Pictures(Folder), "one picture at most")
		; AutoHotkey reads a list of files as their paths.
		AssertEqual(Folder . "ergopti-picture.png", A_Clipboard)
	} finally A_Clipboard := Saved
}
Test("GIF search: the picture taken goes to the clipboard as a file", () => _GIF_WithFolder(_GIF_Copies))

_GIF_Takes(Folder) {
	Catalog := _GIF_Shared("keyboard\data\gif_sites.json"), Heard := []
	Saved := ClipboardAll()
	Bring(Status, Hex) {
		Answer(Address, Limits, Output, Done) {
			_GIF_WriteBytes(Output, Hex), Done(Status, "")
			return 0
		}
		GifSearch_Ports(Catalog, Folder, Answer)["Take"].Call("https://a.example/a.gif", (Ok) => Heard.Push(Ok))
	}
	try {
		Bring(404, "474946383961aabb")
		AssertEqual("", _GIF_Pictures(Folder), "a refusal is no picture, whatever its bytes")
		Bring(Catalog["answered"], "474946383961aabb")
		AssertEqual("ergopti-picture.gif,", _GIF_Pictures(Folder))
	} finally A_Clipboard := Saved
	AssertFalse(Heard[1]), AssertTrue(Heard[2])
}
Test("GIF search: a picture is taken from a whole answer only", () => _GIF_WithFolder(_GIF_Takes))

; A request that ends as the test says.
class _GIF_Request {
	Status := 0, ResponseText := "", Aborted := false, Ended := false, Accepts := true, Output := "", Most := 0

	SetManagedRouting(*) {
	}

	SetDeadline(*) {
	}

	Open(Method, Address, *) {
		this.Address := Address
	}

	SetOutputFile(Path) {
		this.Output := Path
	}

	SetMaxResponseBytes(Most) {
		this.Most := Most
	}

	Send() {
		return this.Accepts
	}

	WaitForResponse(*) {
		return this.Ended
	}

	Abort() {
		this.Aborted := true
	}
}

TestGifSearch_Requests() {
	Limits := _GIF_Shared("keyboard\data\gif_sites.json")["limits"], Heard := []
	Ask(Http, Output := "") => GifSearchRequest("https://a.example/", Limits, Output,
		(Status, Text) => Heard.Push(Status . Text), () => Http)
	Http := _GIF_Request(), Request := Ask(Http)
	AssertEqual(Limits["bytes"]["search"], Http.Most)
	Request.Look()
	AssertEqual(0, Heard.Length, "still waiting")
	Http.Ended := true, Http.Status := 200, Http.ResponseText := "ok"
	Request.Look()
	AssertEqual("200ok", Heard[1])
	Picture := _GIF_Request(), Request := Ask(Picture, "C:\picture")
	AssertEqual("C:\picture", Picture.Output), AssertEqual(Limits["bytes"]["picture"], Picture.Most)
	Request.Stop(), Request.Look()
	AssertTrue(Picture.Aborted), AssertEqual(1, Heard.Length, "nobody waits for it any more")
	Refused := _GIF_Request(), Refused.Accepts := false
	Ask(Refused).Look()
	Late := _GIF_Request(), Late.Aborted := true, Late.Status := 200
	Ask(Late).Look()
	AssertEqual("0", Heard[2], "refused, as while paused"), AssertEqual("0", Heard[3], "out of time")
}
Test("GIF search: a request is followed to its end, and only then answered", TestGifSearch_Requests)

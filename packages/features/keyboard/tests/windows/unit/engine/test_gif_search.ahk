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

; Runs Body(Seen, Say) on an open window: Seen.Options are those given to it, Say sends a message of its page.
_GIF_WithWindow(Ports, Body) {
	Seen := { Name: "", Options: 0, Host: _GIF_Host() }
	Open(Name, Options) {
		Seen.Name := Name, Seen.Options := Options
		return Seen.Host
	}
	_HUI_With([[WebViewHost, "TryOpen", Open]], () => AssertTrue(GifSearch_OpenWindow(, Ports)))
	Seen.Options["OnReady"].Call(Seen.Host)
	Token := Seen.Host.Last()["session"]
	Say(Message) {
		Message["session"] := Token
		Seen.Options["OnMessage"].Call(Seen.Host, Message)
	}
	Body.Call(Seen, Say)
}

_GIF_AsksInTurn(Folder) {
	Asked := []
	Start(Address, Limits, Output, Done) {
		Request := { Address: Address, Output: Output, Done: Done, Stopped: 0 }
		Request.Stop := (Self) => Self.Stopped += 1
		Asked.Push(Request)
		return Request
	}
	Check(Seen, Say) {
		AssertEqual(WindowApp.GIF_SEARCH, Seen.Name)
		Say(Map("action", "turn", "on", true))
		Say(Map("action", "key", "site", "giphy", "key", "my own key"))
		Search(Words, Number) => Say(Map("action", "search", "site", "giphy", "words", Words, "number", Number))
		Search("cat", 1), Search("cats", 2)
		AssertEqual(2, Asked.Length)
		AssertEqual("1 0", Asked[1].Stopped . " " . Asked[2].Stopped, "the last words asked take the place of the first")
		AssertEqual("", Asked[2].Output, "an answer is read, not kept in a file")
		Visited := ""
		_HUI_With([[ExternalUrl_OpenHttp, (Address) => Visited := Address]],
			() => GifSearch_Ports(_GIF_Shared("keyboard\data\gif_sites.json"), Folder)["Visit"].Call("https://a.example/"))
		AssertEqual("https://a.example/", Visited, "a site opens in the browser")
		Seen.Options["OnClosed"].Call()
		Told := Seen.Host.Scripts.Length
		Asked[2].Done.Call(200, "{}")
		AssertEqual(Told, Seen.Host.Scripts.Length, "a window that was closed is told nothing more")
	}
	_GIF_WithWindow((Catalog) => GifSearch_Ports(Catalog, Folder, Start), Check)
}
Test("GIF search: one search at a time, and none for a closed window", () => _GIF_WithFolder(_GIF_AsksInTurn))

_GIF_DiskRefuses(Folder) {
	Catalog := _GIF_Shared("keyboard\data\gif_sites.json"), Done := true
	DirCreate(Folder . Catalog["file"])
	Said := _DCL_Log(() => Done := GifSearch_Ports(Catalog, Folder)["Save"].Call("{}"))
	AssertFalse(Done, "a file cannot take the place of a folder")
	AssertContains(Said, "The choices of the GIF search could not be written")
	_GIF_WriteBytes(Folder . "a", "474946383961aabb")
	Copied := 0, Done := true
	Said := _DCL_Log(() => _HUI_With([[FSAtomicMoveReplace, (*) => false], [CB_WriteFile, (*) => (Copied += 1, true)]],
		() => Done := GifSearch_Copy(Folder, "a", Catalog)))
	AssertFalse(Done)
	AssertEqual(0, Copied, "a file that is not in place is not copied")
	AssertContains(Said, "A picture did not reach the clipboard (the picture could not take its name).")
}
Test("GIF search: a disk that refuses is told", () => _GIF_WithFolder(_GIF_DiskRefuses))

TestGifSearch_RequestNotSent() {
	Limits := _GIF_Shared("keyboard\data\gif_sites.json")["limits"], Heard := [], Admitted := 0
	Ask(Http) => GifSearchRequest("https://a.example/", Limits, "", (Status, Text) => Heard.Push(Status), () => Http)
	Refuse(*) {
		throw ValueError("no address")
	}
	Broken := _GIF_Request()
	Broken.DefineProp("Open", { Call: Refuse })
	Request := 0
	Said := _DCL_Log(() => Request := Ask(Broken))
	AssertContains(Said, "A request of the GIF search was not sent (ValueError).")
	Request.Look()
	AssertEqual("0,", _GIF_Join(Heard), "its asker is answered all the same")
	Http := _GIF_Request()
	Http.DefineProp("SetManagedRouting", { Call: (Self, Settings, IsAdmitted) => Admitted := IsAdmitted })
	Http.Aborts := 0
	Http.DefineProp("Abort", { Call: (Self) => Self.Aborts += 1 })
	Request := Ask(Http)
	AssertTrue(Admitted.Call(), "a request somebody waits for goes out")
	Request.Stop()
	AssertFalse(Admitted.Call(), "one that was dropped does not")
	Request.Stop()
	AssertEqual(1, Http.Aborts, "it is dropped once")
	AssertEqual(1, Heard.Length)
}
Test("GIF search: a request that cannot be sent is answered, one dropped is not", TestGifSearch_RequestNotSent)

TestGifSearch_RefusesWhatIsNotItsOwn() {
	Session := _GIF_World().Open()
	AssertEqual("", Session.Handle(3)["reply"], "a message of another shape is ignored")
	AssertTrue(Session.Handle(Map("action", "cancel", "session", ""))["close"])
	AssertEqual("", Session.Handle("ready")["reply"], "a closed page is told nothing more")
	Ports := Session.Ports.Clone()
	Ports["Visit"] := (*) => 0
	AssertTrue(GifSearchSession(Ports) is GifSearchSession, "control")
	Ports["Visit"] := "no function"
	AssertThrows(() => GifSearchSession(Ports), "a page without its ports does not open")
}
Test("GIF search: what is not a message of its page is ignored", TestGifSearch_RefusesWhatIsNotItsOwn)

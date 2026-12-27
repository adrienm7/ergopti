; tests/unit/keyboard/engine/tap_hold/test_home_row_window.ahk

; ==============================================================================
; MODULE: Home Row Window (Windows)
; DESCRIPTION:
; The session behind the window of the home row modifiers, as the shared contract
; has it (_shared/tests/lua/keyboard/home_row_editor_contract.lua), then the rows
; it writes in a real tap_hold.toml text and the decisions the driver tells.
; ==============================================================================

#Requires AutoHotkey v2.0

; A session over a tap_hold.toml text held in memory, with a recording world.
_THRW_World(Text, Overrides := 0) {
	Seen := { Text: Text, Pushed: [], Watch: 0, Restarts: 0, Refuse: false }
	Write(Sections) {
		if Seen.Refuse
			return false
		Changes := HomeRowWindowChanges(Seen.Text, Sections)
		Seen.Text := TOML_BuildConfigDocumentCandidate(Seen.Text, Changes["rows"], Changes["drops"])["content"]
		return true
	}
	Ports := Map(
		"read", () => HomeRowSections(TOML_ParseDocument(Seen.Text)),
		"write", Write,
		"board", () => ParseTomlFile(_HomeRowWindowBoardPath()),
		"layout", () => Map("layout", "Test", "levels", Map("base", Map("KeyA", "a"))),
		"push", (Message) => Seen.Pushed.Push(Message),
		"fingering", () => "",
		"reason", () => "",
		"needs_restart", () => false,
		"restart", () => Seen.Restarts += 1,
		"watch", (Fn) => Seen.Watch := Fn)
	if (Overrides is Map)
		for Name, Port in Overrides
			Ports[Name] := Port
	Seen.Session := HomeRowWindowSession(Ports)
	Seen.First := Seen.Session.Handle("ready")["reply"]
	Seen.Send := (This, Action, Message := 0) => _THRW_Send(This, Action, Message)
	return Seen
}

_THRW_Send(Seen, Action, Message) {
	Message := (Message is Map) ? Message : Map()
	Message["action"] := Action, Message["session"] := Seen.First["session"]
	return Seen.Session.Handle(Message)["reply"]
}

_THRW_State() {
	Seen := _THRW_World("[home_row]`nenabled = true`nhold_ms = 300`n")
	AssertEqual(300, Seen.First["settings"]["hold_ms"])
	AssertEqual("gacs", Seen.First["settings"]["preset"])
	AssertEqual("windows", Seen.First["platform"])
	Json := JsonParse(_LayMgrWeb_Json(Seen.First))
	AssertEqual("super", Json["settings"]["keys"]["KeyA"])
	Text := _LayMgrWeb_Json(Seen.First)
	AssertTrue(InStr(Text, '"enabled":true') && InStr(Text, '"needs_restart":false'), "the page reads real booleans")
	AssertFalse(Seen.First.Has("reason") || Seen.First.Has("fingering") || Seen.First.Has("notice"), "nothing to say is not said")
}
Test("home row window: the page gets the settings in force (home-row-window)", _THRW_State)

_THRW_Set() {
	Before := "# mine`n[tap_hold]`ninherit_defaults = true`n`n[home_row]`nhold_ms = 300 # slow`nenabled = false`n"
	Seen := _THRW_World(Before)
	State := Seen.Send("set", Map("home_row", Map("enabled", 1, "hold_ms", 300, "keys", Map("KeyA", "shift", "KeyS", ""))))
	AssertEqual("saved", State["notice"])
	AssertEqual(1, State["settings"]["keys"].Count)
	AssertEqual("shift", State["settings"]["keys"]["KeyA"])
	AssertTrue(InStr(Seen.Text, "# mine`n[tap_hold]`ninherit_defaults = true`n") > 0, Seen.Text)
	AssertTrue(InStr(Seen.Text, "enabled = true") && InStr(Seen.Text, "# slow"), "a switch is a TOML boolean, and a value kept keeps its line")
	State := Seen.Send("set", Map("home_row", Map("enabled", 1)))
	AssertEqual("gacs", State["settings"]["preset"], "no empty table of keys stays, which would mean none")
	State := Seen.Send("set", Map("home_row", Map()))
	AssertEqual("saved", State["notice"])
	AssertFalse(InStr(Seen.Text, "home_row") > 0, "the defaults leave no table: " . StrReplace(Seen.Text, "`n", "|"))
	AssertTrue(InStr(Seen.Text, "inherit_defaults = true") > 0)
}
Test("home row window: a change replaces its own table and keeps the file (home-row-window)", _THRW_Set)

_THRW_Refusals() {
	Seen := _THRW_World("")
	for Wrong in [Map("enabled", "yes"), Map("hold_ms", 5), Map("preset", "abcd"), Map("colour", 1),
		Map("keys", Map("KeyG", "ctrl")), Map("keys", Map("KeyA", "hyper")), Map("hands", Map("KeyA", "foot")),
		Map("one_shot_hand", "none"), Map("keys", "all"), Map("enabled", Map())]
		AssertEqual("write_refused", Seen.Send("set", Map("home_row", Wrong))["notice"])
	AssertEqual("", Seen.Text)
	AssertEqual("", Seen.Send("set", Map("home_row", "all")))
	Seen.Refuse := true
	State := Seen.Send("set", Map("home_row", Map("enabled", 1)))
	AssertEqual("write_refused", State["notice"])
	AssertEqual("", Seen.Send("explode"))
	AssertEqual("", Seen.Session.Handle(Map("action", "set", "session", "home-row-0", "home_row", Map()))["reply"], "another page's message")
}
Test("home row window: nothing the driver would refuse is written (home-row-window)", _THRW_Refusals)

_THRW_Watch() {
	Seen := _THRW_World("[home_row]`nenabled = true`n")
	Seen.Send("test", Map("on", 1))
	Seen.Watch.Call("KeyF", "modifier", "nested", 90.4)
	Told := Seen.Pushed[1]["decision"]
	AssertEqual("KeyF modifier nested 90 shift",
		Told["code"] . " " . Told["became"] . " " . Told["why"] . " " . Told["waited"] . " " . Told["modifier"])
	Tell := Seen.Watch
	Result := Seen.Session.Handle(Map("action", "cancel", "session", Seen.First["session"]))
	AssertTrue(Result["close"])
	AssertEqual(0, Seen.Watch, "the driver tells nobody once the window is closed")
	Tell.Call("KeyF", "letter", "typing", 0)
	AssertEqual(1, Seen.Pushed.Length)
}
Test("home row window: the test field is told what each letter became (home-row-window)", _THRW_Watch)

_THRW_DriverTells() {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	Told := []
	Body(World) {
		_HomeRowWindowWatch((Decision*) => Told.Push(Decision))
		_THR_Play(World, ["down", 0, "SC021"], ["down", 50, "SC024"], ["up", 90, "SC024"], ["up", 130, "SC021"])
		AssertEqual(0, Told.Length, "a key never waits for the window")
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while (Told.Length < 2 && A_TickCount < Deadline)
			Sleep(10)
		_HomeRowWindowWatch(0)
	}
	_THR_With("[home_row]`nenabled = true`n", Body)
	AssertEqual(2, Told.Length)
	AssertEqual("KeyF modifier nested", Told[1][1] . " " . Told[1][2] . " " . Told[1][3])
	AssertEqual("KeyJ letter shortcut", Told[2][1] . " " . Told[2][2] . " " . Told[2][3])
	AssertEqual(0, _HomeRowState()["trace"])
}
Test("home row window: the driver tells its own decisions, by the keys' names (home-row-window)", _THRW_DriverTells)

_THRW_Restart() {
	Need := { On: false }
	Seen := _THRW_World("", Map("needs_restart", () => Need.On))
	Seen.Send("restart")
	AssertEqual(0, Seen.Restarts, "a page cannot restart a driver that needs none")
	Need.On := true
	AssertTrue(Seen.Send("set", Map("home_row", Map("enabled", 1)))["needs_restart"].Value)
	Seen.Send("restart")
	AssertEqual(1, Seen.Restarts)
}
Test("home row window: a restart is asked for only when the letters have no hotkeys (home-row-window)", _THRW_Restart)

; The real writer, on the file the driver reads.
_THRW_RealFile(TargetPath) {
	SplitPath(TargetPath, , &Folder)
	DirCreate(Folder)
	Sections := HomeRowWindowSections(Map("enabled", 1, "keys", Map("KeyA", "ctrl")))
	try {
		AssertTrue(_HomeRowWindowWrite(Sections))
		Read := ParseTomlFile(TargetPath)
		AssertEqual(1, Read["home_row"]["enabled"])
		AssertEqual("ctrl", Read["home_row.keys"]["KeyA"])
		AssertTrue(HomeRowIsOn(), "the change is in force")
		AssertTrue(_HomeRowWindowWrite(HomeRowWindowSections(Map())))
		AssertFalse(HomeRowIsOn())
	} finally {
		HomeRowInstall("")
		DirDelete(Folder, true)
	}
}
Test("home row window: a change is written and in force (home-row-window)",
	() => _THHS_WithNativeFixture(_THRW_RealFile))

; A file a user wrote by hand with dotted keys: in force, and still read after the
; window changed one of its values.
_THRW_DottedFile(TargetPath) {
	SplitPath(TargetPath, , &Folder)
	DirCreate(Folder)
	FileAppend('[home_row]`nenabled = true`nkeys.KeyF = "ctrl"`n', TargetPath, "UTF-8-RAW")
	try {
		HomeRowLoad(TargetPath)
		AssertTrue(HomeRowIsOn(), "the dotted keys are in force")
		AssertTrue(_HomeRowWindowWrite(HomeRowWindowSections(Map("enabled", 1, "hold_ms", 300, "keys", Map("KeyF", "alt")))))
		Settings := HomeRowReadSettings(HomeRowReadFile(TargetPath), ParseTomlFile(_HomeRowWindowBoardPath()), "windows",
			(Path, Detail) => Assert(false, Path . ": " . Detail))
		AssertEqual(300, Settings["hold_ms"])
		AssertEqual(1, Settings["keys"].Count)
		AssertEqual("alt", Settings["keys"]["KeyF"])
		Damaged := "[home_row]`nenabled = true`nkeys..KeyF = 3 # my own words`n"
		FileOpen(TargetPath, "w").Write(Damaged)
		Scope := _MNU_Scope(), Logged := []
		Scope.Stub(LoggerError, (Tag, Text, Values*) => Logged.Push(Format(Text, Values*)))
		try {
			HomeRowLoad(TargetPath)
			AssertFalse(HomeRowIsOn(), "a file that cannot be decoded has no home row, as on the other systems")
			AssertEqual(1, Logged.Length)
			AssertTrue(InStr(Logged[1], TargetPath) && InStr(Logged[1], "line 3: "), "the log names the file and the line")
			AssertFalse(InStr(Logged[1], "KeyF") || InStr(Logged[1], "my own words"), "but not what the line holds")
			AssertFalse(_HomeRowWindowWrite(HomeRowWindowSections(Map("enabled", 1))), "the window cannot save it")
			AssertFalse(_TH_CommitTapHoldMutation("damaged", (Candidate) => 1) == 1, "nor can the tap-hold menu")
			AssertEqual(Damaged, FileRead(TargetPath), "a refused file keeps its bytes")
		} finally Scope.Restore()
	} finally {
		HomeRowInstall("")
		DirDelete(Folder, true)
	}
}
Test("home row window: a file with dotted keys is in force and stays editable (home-row-window)",
	() => _THHS_WithNativeFixture(_THRW_DottedFile))

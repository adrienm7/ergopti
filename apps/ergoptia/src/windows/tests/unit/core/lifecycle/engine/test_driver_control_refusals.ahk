; tests/unit/core/lifecycle/engine/test_driver_control_refusals.ahk

; ==============================================================================
; MODULE: Local Driver Control Refusal Tests
; DESCRIPTION:
; Which declarations, requests, results and sessions the local reload command
; refuses, the byte its size limit falls on, and what a session reports when a
; step fails. The shared corpus and the requests that succeed are in
; diagnostics/engine/control/test_driver_control.ahk, whose session these tests
; drive.
; ==============================================================================

#Requires AutoHotkey v2.0

; What Body threw, as « Type: message », "" when it returned.
_DCR_Thrown(Body) {
	try Body.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

; Runs Body(World, Lines) on a session of its own with the log captured.
_DCR_Session(Body, Result := 1, InFlight := 0) {
	global _LOGGER_DEDUP_KEY
	Lines := []
	_LOGGER_DEDUP_KEY := ""
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try _TDC_World((World) => Body.Call(World, Lines), Result, InFlight)
	finally LoggerClearTestSink()
}

_DCR_Count(Lines, Text) {
	Count := 0
	for Line in Lines
		Count += InStr(Line, Text, true) > 0
	return Count
}





; ==================================
; ==================================
; ======= 1/ The declaration =======
; ==================================
; ==================================

_DCR_EveryDeclarationIsChecked() {
	global _SharedDir
	Text := FileRead(_SharedDir . "\diagnostics\data\control\driver_control.json", "UTF-8")
	Folder := A_Temp . "\lifecycle_control_spec_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Folder)
	Shape := "Error: The driver control declaration has an unsupported shape."
	Lifetime := "Error: The driver control pending lifetime must be an integer from 10 to 3600."
	NoFolder := "Error: The driver control declaration has no Windows folder."
	try {
		for Row in [
			['"schema": 1', '"schema": 2', Shape], ['"token_hex_length": 64', '"token_hex_length": 32', Shape],
			['"max_request_bytes": 4096', '"max_request_bytes": 127', Shape], ['"max_request_bytes": 4096', '"max_request_bytes": "4096"', Shape],
			['"max_request_bytes": 4096', '"max_request_bytes": 128', ""],
			['{1,64}$"', '{1,65}$"', "Error: The driver control request identifier differs from the policy this port enforces."],
			['"session": "session.json"', '"session": "..\\session.json"', "Error: The driver control file session must be a plain name."],
			['"request": "reload.request"', '"other": "reload.request"', "Error: The driver control file request must be a plain name."],
			['"result": "reload.result"', '"result": ""', "Error: The driver control file result must be a plain name."],
			['"base": "LOCALAPPDATA"', '"base": ""', NoFolder], ['"base": "LOCALAPPDATA"', '"base": 5', NoFolder],
			['"base": "LOCALAPPDATA", "segments": ["{app}", "control"]', '"base": "LOCALAPPDATA", "segments": []', NoFolder],
			['"base": "LOCALAPPDATA", "segments": ["{app}", "control"]', '"base": "LOCALAPPDATA"', NoFolder],
			['"windows": {', '"other": {', NoFolder],
			['"windows_message": "' . _TDC_Spec()["windows_message"] . '"', '"windows_message": ""', "Error: The driver control declaration names no window message."],
			['"windows_message": "' . _TDC_Spec()["windows_message"] . '"', '"windows_message": 5', "Error: The driver control declaration names no window message."],
			['"states": ["requested"', '"states": ["claimed"', "Error: The driver control states hold an invalid or duplicate name."],
			['"states": ["requested"', '"states": ["", "requested"', "Error: The driver control states hold an invalid or duplicate name."],
			['"reasons": ["unauthenticated"', '"reasons": [5', "Error: The driver control reasons hold an invalid or duplicate name."],
			['"states": ["requested", ', '"states": [', "Error: The driver control state requested is not declared."],
			['"completed", "timeout"]', '"completed"]', "Error: The driver control state timeout is not declared."],
			['"pending_ttl_seconds": 120', '"pending_ttl_seconds": 9', Lifetime], ['"pending_ttl_seconds": 120', '"pending_ttl_seconds": 3601', Lifetime],
			['"pending_ttl_seconds": 120', '"pending_ttl_seconds": 60.5', Lifetime],
			['"pending_ttl_seconds": 120', '"pending_ttl_seconds": 10', ""], ['"pending_ttl_seconds": 120', '"pending_ttl_seconds": 3600', ""],
			['"timeout_reason": "deadline"', '"timeout_reason": "late"', "Error: The driver control timeout reason must be a declared reason."],
			['"timeout_reason": "deadline",', "", "Error: The driver control declaration lacks timeout_reason."],
			['"folders": {', '"places": {', "Error: The driver control declaration lacks folders."]
		] {
			AssertTrue(InStr(Text, Row[1], true) > 0, "the declaration holds " . Row[1])
			Path := Folder . "\" . A_Index . ".json"
			FileAppend(StrReplace(Text, Row[1], Row[2], true, , 1), Path, "UTF-8-RAW")
			AssertEqual(Row[3], _DCR_Thrown(DriverControl_LoadSpec.Bind(Path)), Row[1] . " read as " . Row[2])
		}
		FileAppend("[]", Folder . "\array.json", "UTF-8-RAW")
		AssertEqual("Error: The driver control declaration is not an object.", _DCR_Thrown(DriverControl_LoadSpec.Bind(Folder . "\array.json")))
		AssertEqual("Error: The driver control declaration could not be read: " . Folder . "\absent.json",
			_DCR_Thrown(DriverControl_LoadSpec.Bind(Folder . "\absent.json")))
	} finally DirDelete(Folder, true)
	Spec := _TDC_Spec()
	AssertEqual(5, Spec["states_set"].Count)
	AssertEqual(6, Spec["reasons_set"].Count)
}
Test("driver control: a malformed declaration stops the control (driver-control-refusals)", _DCR_EveryDeclarationIsChecked)

_DCR_TheFolder() {
	Spec := Map("folders", Map("windows", Map("base", "X", "segments", ["a", "{app}", "b"])))
	for Base in ["C:\base", "C:\base\", "C:\base\/"]
		AssertEqual("C:\base\a\" . AppDirsFolderName() . "\b", DriverControl_Folder(Spec, Base))
	for Base in ["", 5]
		AssertEqual("Error: The driver control folder has no base: X is not set.", _DCR_Thrown(DriverControl_Folder.Bind(Spec, Base)))
}
Test("driver control: the folder is the declared segments below its base (driver-control-refusals)", _DCR_TheFolder)





; ============================
; ============================
; ======= 2/ The texts =======
; ============================
; ============================

_DCR_ATokenIsComparedWhole() {
	for Row in [["abcd", "abcd", 1], ["abcd", "xbcd", 0], ["abcd", "abcx", 0], ["abcd", "abcD", 0], ["abcd", "abc", 0], ["ab", "ba", 0],
			["", "", 1], [5, "5", 0], ["5", 5, 0]]
		AssertEqual(Row[3], DriverControl_SameToken(Row[1], Row[2]), String(Row[1]) . " and " . String(Row[2]))
}
Test("driver control: a token differs by one character anywhere (driver-control-refusals)", _DCR_ATokenIsComparedWhole)

_DCR_TheLimitIsInBytes() {
	Spec := _TDC_Spec(), Token := _TDC_Corpus()["token"]
	Request := '{"schema":1,"token":"' . Token . '","request_id":"size"}'
	Pending := '{"schema":1,"request_id":"size","state":"requested","driver_pid":9,"successor_pid":7}'
	; « é » takes two bytes: the padding counts them, not the characters.
	for Extra in [0, 1] {
		Fill(Text, Size) {
			Text .= " "
			while StrPut(Text, "UTF-8") - 1 < Size
				Text .= " "
			return Text
		}
		Id := DriverControl_ParseRequest(Spec, Fill(Request, 4096 + Extra), Token, &Reason, &Echoed)
		AssertEqual(Extra ? "" : "size", Id, "a request of " . (4096 + Extra) . " bytes")
		AssertEqual(Extra ? "malformed" : "", Reason)
		AssertEqual("", Echoed, "a request too large is not even read")
		AssertEqual(Extra ? "" : "completed", DriverControl_Completion(Spec, Fill(Pending, 4096 + Extra), 7) == "" ? "" : "completed")
		DriverControl_Resolve(Spec, Fill(Pending, 4096 + Extra), 7, 100, &Kind)
		AssertEqual(Extra ? "" : "completed", Kind)
	}
	Accents := '{"schema":1,"token":"' . Token . '","request_id":"size","note":"'
	loop 2030
		Accents .= "é"
	AssertTrue(StrLen(Accents) < 4096 && StrPut(Accents, "UTF-8") > 4097)
	DriverControl_ParseRequest(Spec, Accents . '"}', Token, &Reason, &Echoed)
	AssertEqual("", Echoed, "its size is counted in bytes")
	AssertEqual("Error: The driver control session token is malformed.",
		_DCR_Thrown(() => DriverControl_ParseRequest(Spec, Request, "short", &Reason, &Echoed)))
}
Test("driver control: a text is read up to its last allowed byte (driver-control-refusals)", _DCR_TheLimitIsInBytes)

_DCR_AResultIsConsistent() {
	Spec := _TDC_Spec()
	for Row in [
		[Map("state", "lost"), "Unknown driver control result state: lost"], [Map(), "Unknown driver control result state: "],
		[Map("state", "refused", "request_id", "a b"), "Invalid driver control result request id."],
		[Map("state", "completed"), "Only a refusal may lack its request id."],
		[Map("state", "refused"), "The result needs the writing driver's process id."],
		[Map("state", "refused", "driver_pid", 0), "The result needs the writing driver's process id."],
		[Map("state", "refused", "driver_pid", "5"), "The result needs the writing driver's process id."],
		[Map("state", "claimed", "request_id", "a", "driver_pid", 5, "deadline", 0), "The deadline must be a positive integer."],
		[Map("state", "claimed", "request_id", "a", "driver_pid", 5, "deadline", "9"), "The deadline must be a positive integer."],
		[Map("state", "refused", "driver_pid", 5, "successor_pid", 6), "A refused names no successor."],
		[Map("state", "timeout", "request_id", "a", "driver_pid", 5, "deadline", 9), "A timeout carries no deadline."],
		[Map("state", "refused", "driver_pid", 5), "Unknown driver control refusal reason: "],
		[Map("state", "refused", "driver_pid", 5, "reason", "deadline"), "Reason deadline does not fit a refused."],
		[Map("state", "timeout", "request_id", "a", "driver_pid", 5, "reason", "busy"), "Reason busy does not fit a timeout."],
		[Map("state", "completed", "request_id", "a", "driver_pid", 5, "reason", "busy"), "Only a refusal carries a reason."],
		[Map("state", "requested", "request_id", "a", "driver_pid", 5), "A pending request carries its deadline."],
		[Map("state", "requested", "request_id", "a", "driver_pid", 5, "successor_pid", 0), "A requested result names its successor."],
		[Map("state", "completed", "request_id", "a", "driver_pid", 5), "A completed result names its successor."],
		[Map("state", "claimed", "request_id", "a", "driver_pid", 5, "successor_pid", 5), "A claim keeps the deadline."],
		[Map("state", "completed", "request_id", "a", "driver_pid", 5, "successor_pid", 5, "deadline", 9), "A completed result carries no deadline."],
		[Map("state", "completed", "request_id", "a", "driver_pid", 5, "successor_pid", 6), "completed is written by the successor itself."],
		[Map("state", "claimed", "request_id", "a", "driver_pid", 5, "successor_pid", 6, "deadline", 9), "claimed is written by the successor itself."]
	]
		AssertEqual("Error: " . Row[2], _DCR_Thrown(DriverControl_ResultText.Bind(Spec, Row[1])))
	for Row in [
		[Map("state", "refused", "driver_pid", 1, "reason", "busy"), '{"schema":1,"request_id":null,"state":"refused","driver_pid":1,"reason":"busy"}`n'],
		[Map("state", "requested", "request_id", "a", "driver_pid", 5, "deadline", 1), '{"schema":1,"request_id":"a","state":"requested","driver_pid":5,"successor_pid":null,"deadline":1}`n'],
		[Map("state", "requested", "request_id", "a", "driver_pid", 5, "successor_pid", 1), '{"schema":1,"request_id":"a","state":"requested","driver_pid":5,"successor_pid":1}`n']
	]
		AssertEqual(Row[2], DriverControl_ResultText(Spec, Row[1]))
	Token := _TDC_Corpus()["token"]
	for Row in [[0, Token], ["5", Token], [5, "short"]]
		AssertEqual("Error: The driver control session needs a process id and a token.", _DCR_Thrown(DriverControl_SessionText.Bind(Spec, Row*)))
}
Test("driver control: an inconsistent result is never written (driver-control-refusals)", _DCR_AResultIsConsistent)

_DCR_TheClock() {
	Before := DateDiff(A_NowUTC, "20260101000000", "Seconds") + 1767225600
	Now := DriverControl_Now()
	AssertTrue(Now is Integer && Now >= Before && Now <= Before + 2, "Unix seconds, in UTC: " . Now)
}
Test("driver control: its clock counts Unix seconds (driver-control-refusals)", _DCR_TheClock)





; ==============================
; ==============================
; ======= 3/ The session =======
; ==============================
; ==============================

_DCR_New(Args*) => DriverControlSession(Args*)
_DCR_ASessionNeedsItsPorts() {
	Spec := _TDC_Spec(), Ports := Map()
	for Name in ["token", "endpoint", "reload", "pending", "observe_refusal"]
		Ports[Name] := (*) => 0
	for Name in ["token", "endpoint", "reload", "pending", "observe_refusal"] {
		for Broken in [Ports.Clone(), Ports.Clone()] {
			if A_Index == 1
				Broken.Delete(Name)
			else
				Broken[Name] := 1
			AssertEqual("TypeError: The driver control session needs its " . Name . " port.",
				_DCR_Thrown(_DCR_New.Bind(Spec, "C:\x", 5, Broken)))
		}
	}
	AssertEqual("TypeError: The driver control session needs its token port.", _DCR_Thrown(_DCR_New.Bind(Spec, "C:\x", 5, {})))
	for Row in [["", 5], [5, 5], ["C:\x", 0], ["C:\x", "5"]]
		AssertEqual("ValueError: The driver control session needs a folder and a process id.",
			_DCR_Thrown(_DCR_New.Bind(Spec, Row[1], Row[2], Ports)))
	AssertEqual(1, DriverControlSession(Spec, "C:\x", 1, Ports).Pid, "any positive process id is one")
	Session := DriverControlSession(Spec, "C:\x", 5, Ports)
	AssertEqual("C:\x\reload.request", Session.Path("request"))
	AssertEqual(0, Session.Handle(), "a session that did not start answers nothing")
	AssertEqual(0, Session.Handled)
}
Test("driver control: a session is refused without its ports (driver-control-refusals)", _DCR_ASessionNeedsItsPorts)

_DCR_ABadRequestIsConsumed(World, Lines) {
	World.Session.Start()
	Path := World.Session.Path("request")
	Large := ""
	loop 4097
		Large .= " "
	for Text in [Large, "not json"] {
		FileAppend(Text, Path, "UTF-8-RAW")
		AssertEqual(0, World.Endpoint.Call())
		AssertFalse(FileExist(Path), "a request that is refused is consumed too")
		AssertEqual('{"schema":1,"request_id":null,"state":"refused","driver_pid":1000,"reason":"malformed"}`n', _TDC_Read(World, "result"))
	}
	AssertEqual(2, World.Session.Handled)
	AssertEqual(0, World.Calls.Length)
	AssertEqual(1, _DCR_Count(Lines, "Reload request refused: malformed."), "a repeated line is folded by the logger")
	AssertEqual(0, World.Endpoint.Call())
	AssertEqual(1, _DCR_Count(Lines, "Reload control rang without a request file."))
	FileAppend("{}", Path, "UTF-8-RAW")
	Held := FileOpen(Path, "r-d")
	try AssertEqual(0, World.Endpoint.Call())
	finally Held.Close()
	AssertEqual('{"schema":1,"request_id":null,"state":"refused","driver_pid":1000,"reason":"failed"}`n', _TDC_Read(World, "result"),
		"a request that cannot be consumed would run twice: it never runs")
	AssertEqual(1, _DCR_Count(Lines, "The reload request file could not be consumed; request refused."))
	FileDelete(Path)
}
Test("driver control: a request that is refused is consumed and reported (driver-control-refusals)",
	() => _DCR_Session(_DCR_ABadRequestIsConsumed))

_DCR_AReloadWithoutSuccessor(World, Lines) {
	World.Session.Start()
	for Pending in [false, Map(), Map("successor", Map()), Map("successor", Map("pid", 0)), Map("successor", Map("pid", "42"))] {
		World.Session.Ports["pending"] := _DCR_Answer.Bind(Pending)
		_TDC_Request(World, World.Token, "lost-" . A_Index)
		AssertEqual(0, World.Endpoint.Call())
		AssertEqual('{"schema":1,"request_id":"lost-' . A_Index . '","state":"refused","driver_pid":1000,"reason":"failed"}`n', _TDC_Read(World, "result"))
	}
	AssertEqual(1, _DCR_Count(Lines, "Reload request lost-1 started without a named successor."))
	AssertEqual(1, _DCR_Count(Lines, "Reload request lost-1 admitted; the reload owner decides."))
	World.Stage.Call("config-lease", "C:\config.toml")
	AssertEqual(1, _DCR_Count(Lines, "Reload request lost-5 refused at stage config-lease."), "the stage is logged, no notice is shown")
}
_DCR_Answer(Value, *) => Value
Test("driver control: a reload that names no successor is a failure (driver-control-refusals)",
	() => _DCR_Session(_DCR_AReloadWithoutSuccessor))

_DCR_ARefusalThatCannotBeHeard(InFlight, World, Lines) {
	World.Session.Start()
	for Observe in [_DCR_Answer.Bind(0), _DCR_Answer.Bind("1"), _DCR_Raise] {
		World.Session.Ports["observe_refusal"] := Observe
		_TDC_Request(World, World.Token, "deaf-" . A_Index)
		AssertEqual(0, World.Endpoint.Call(), "a requester that would never hear a refusal is refused now")
		AssertEqual('{"schema":1,"request_id":"deaf-' . A_Index . '","state":"refused","driver_pid":1000,"reason":"busy"}`n', _TDC_Read(World, "result"))
		AssertEqual(0, World.Session.PendingReport)
		World.Launched := false
	}
	AssertEqual(1, _DCR_Count(Lines, "Reload refusal observation failed: no owner."))
	AssertEqual(InFlight ? 0 : 3, World.Calls.Length)
}
_DCR_Raise(*) {
	throw Error("no owner")
}
for _DCR_InFlight in [0, 7777]
	Test("driver control: a refusal that cannot be observed is reported at once, in flight " . _DCR_InFlight . " (driver-control-refusals)",
		_DCR_Session.Bind(_DCR_ARefusalThatCannotBeHeard.Bind(_DCR_InFlight), 1, _DCR_InFlight))

_DCR_AStopWithdrawsWhateverFails(World, Lines) {
	World.Session.Start()
	World.Session.Endpoint.Stop := _DCR_Raise
	AssertEqual("Error: no owner", _DCR_Thrown(() => World.Session.Stop()), "the failure reaches the caller")
	AssertFalse(FileExist(World.Session.Path("session")), "after the token is withdrawn")
	AssertEqual(0, World.Session.Active)
	AssertEqual(1, World.Session.Closed)
	World.Session.Endpoint.Stop := (*) => 0
	AssertEqual(0, World.Endpoint.Call(), "a retired session answers nothing")
	AssertEqual("Error: The driver control session cannot start twice or after retirement.", _DCR_Thrown(() => World.Session.Start()))
}
Test("driver control: a stop withdraws the token even when its endpoint fails (driver-control-refusals)",
	() => _DCR_Session(_DCR_AStopWithdrawsWhateverFails))

_DCR_AMalformedTokenPublishesNothing(World, Lines) {
	World.Session.Ports["token"] := _DCR_Answer.Bind("short")
	AssertEqual("Error: The driver control token source returned a malformed token.", _DCR_Thrown(() => World.Session.Start()))
	AssertFalse(FileExist(World.Session.Path("session")))
	AssertEqual(0, World.Started)
	AssertEqual(1, World.Session.Closed)
}
Test("driver control: a token source that fails starts no session (driver-control-refusals)",
	() => _DCR_Session(_DCR_AMalformedTokenPublishesNothing))

_DCR_AStartSaysWhatItOwed(State, Deadline, Expected, Logged, World, Lines) {
	DirCreate(World.Folder)
	FileAppend('{"schema":1,"request_id":"owed","state":"' . State . '","driver_pid":900,"successor_pid":'
		. (Deadline ? 'null,"deadline":' . Deadline : 1000) . "}", World.Session.Path("result"), "UTF-8-RAW")
	World.Session.Start()
	AssertEqual(Expected, _TDC_Read(World, "result"))
	for Text in ["Reload request completed in successor pid 1000.", "A pending reload request passed its deadline before this driver was ready; reported as timeout."]
		AssertEqual(Text == Logged ? 1 : 0, _DCR_Count(Lines, Text))
}
Test("driver control: a start completes the request that names it (driver-control-refusals)",
	() => _DCR_Session(_DCR_AStartSaysWhatItOwed.Bind("requested", 0,
		'{"schema":1,"request_id":"owed","state":"completed","driver_pid":1000,"successor_pid":1000}`n', "Reload request completed in successor pid 1000.")))
Test("driver control: a start reports a request that came too late (driver-control-refusals)",
	() => _DCR_Session(_DCR_AStartSaysWhatItOwed.Bind("requested", 5,
		'{"schema":1,"request_id":"owed","state":"timeout","driver_pid":1000,"reason":"deadline"}`n',
		"A pending reload request passed its deadline before this driver was ready; reported as timeout.")))

; The whole control, in the isolated folder a startup smoke gives it.
_DCR_TheControlHasOneOwner() {
	global _DriverControl, _DriverStartupSmokeDir, _LOGGER_DEDUP_KEY
	AssertEqual(0, _DriverControl, "no other control runs here")
	Saved := IsSet(_DriverStartupSmokeDir) ? _DriverStartupSmokeDir : ""
	Folder := A_Temp . "\lifecycle_control_start_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Folder)
	Lines := []
	_LOGGER_DEDUP_KEY := ""
	LoggerSetTestSink((Line) => Lines.Push(Line))
	_DriverStartupSmokeDir := Folder
	Session := Folder . "\" . AppDirsFolderName() . "\control\session.json"
	try {
		DriverControl_Stop()
		AssertEqual(0, Lines.Length, "nothing to retire")
		DriverControl_Start()
		AssertTrue(RegExMatch(FileRead(Session, "UTF-8"), '\A\{"schema":1,"driver":"windows","pid":' . ProcessExist() . ',"token":"[0-9a-f]{64}"\}\n\z') > 0)
		AssertEqual(1, _DriverControl.Active)
		AssertEqual("Error: The driver control already has an owner.", _DCR_Thrown(DriverControl_Start))
		DriverControl_Stop()
		AssertEqual(0, _DriverControl)
		AssertFalse(FileExist(Session))
		AssertEqual(1, _DCR_Count(Lines, "Local reload control ready."))
		AssertEqual(1, _DCR_Count(Lines, "Local reload control retired."))
	} finally {
		if IsObject(_DriverControl)
			DriverControl_Stop()
		_DriverStartupSmokeDir := Saved
		LoggerClearTestSink()
		DirDelete(Folder, true)
	}
}
Test("driver control: the driver starts one control and retires it (driver-control-refusals)", _DCR_TheControlHasOneOwner)

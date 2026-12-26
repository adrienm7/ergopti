; tests/fixtures/core/lifecycle/driver_control_body.ahk

; ==============================================================================
; MODULE: Reload Asked From Outside
; DESCRIPTION:
; Reads the declaration of the control, judges requests and results, starts a
; session, answers it and retires it, over stand-ins of the files, of the window
; message and of the reload owner. Each call is refused or raises, or the session
; is retired meanwhile. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

; The stand-ins.

global Session := 0, Told := 0, _SharedDir := "S:", _DriverStartupSmokeDir := "", Bell := 0
AppDirsFolderName() => "App"
class Disk {
	static Files := Map()
}
; A file as the name after its folder.
Leaf(Path) => RegExReplace(Path, "^F:\\|^S:\\diagnostics\\data\\control\\")
FSReadUtf8Exact(Path) => Story.Ask("read", Disk.Files.Get(Leaf(Path), false), Leaf(Path))
FSReadUtf8ExactBounded(Path, Limit) => Story.Ask("read", Disk.Files.Get(Leaf(Path), false), Leaf(Path) . "," . Limit)
FSEnsureDirectoryStrict(Path) => Story.Ask("folder", 1, Path)
FSSize(Path) => Story.Ask("size", Disk.Files.Has(Leaf(Path)) ? 5 : -1, Leaf(Path))
FSDelete(Path) {
	Done := Story.Ask("delete", 1, Leaf(Path))
	if Done && Disk.Files.Has(Leaf(Path))
		Disk.Files.Delete(Leaf(Path))
	return Done
}
FSWriteReplaceOwned(Path, Text, Tag, &Detail, Rest*) {
	Given := ""
	for Item in Rest
		Given .= "," . (IsSet(Item) ? HasMethod(Item, "Call") ? Item.Name . "=" . Item() : Item : "")
	Detail := "disk full", Done := Story.Ask("write", 1, Leaf(Path) . "," . Rows(Text) . "," . RegExReplace(Tag, "\d+$", "PID") . Given)
	if Done
		Disk.Files[Leaf(Path)] := Text
	return Done
}
Rows(Text) => RegExReplace(StrReplace(StrReplace(Text, "`n", "\n"), Token, "TOKEN"), "(pid" . Chr(34) . ":)" . ProcessExist() . "\b", "$1OWN")
EnvGet(Name) => Story.Ask("environment", "F:", Name)
OnMessage(Rest*) => Story.Say("message " . Rest.Length)
; The texts of the reader of JSON are measured by Windows itself. A function of a library
; always loaded comes as its address.
DllCall.DefineProp("Call", {call: (Self, Name, Parts*) => Name ~= "BCryptGenRandom" ? Native(Name, Parts*) : Parts.Length == 3 && Parts[2] == "App.Reload" ? Native("RegisterWindowMessageW", Parts*) : (Func.Prototype.Call)(Self, Name, Parts*)})
Native(Name, Parts*) {
	Name := RegExReplace(Name, ".*\\"), Answer := Story.Ask(Name, Name == "BCryptGenRandom" ? 0 : 777, Name == "BCryptGenRandom" ? Parts[2] . "," . Parts[4].Size . "," . Parts[6] . "," . Parts[8] : Parts[2]), A_LastError := 5
	if Name == "BCryptGenRandom"
		Loop Parts[4].Size
			NumPut("UChar", Mod(A_Index * 37 - 30, 256), Parts[4], A_Index - 1)
	return Answer
}
class HealthCheckWindowControl {
	__New(Named, Listen, Timer, Handler, Ready, Hwnd, Pid, Created) => (Listen(1, 2, 3), Story.Ask("control", 1, Named() . "," . Timer . "," . Ready . "," . (Hwnd == A_ScriptHwnd) . "," . (Pid == ProcessExist()) . "," . Created), this.Handler := Handler)
	Start() => Story.Ask("listen", 1)
	Stop() => Story.Ask("deaf", 1)
}
HealthCheck_ControlTimer := "timer", _HealthCheck_WindowControlReady := "ready", ReloadPreservingSuspend := (Rest*) => Reload(Rest*), ReloadTerminalHandoffPending := () => Waiting(), ReloadTerminalHandoffObserveRefusal := (Rest*) => Observe(Rest*)
HealthCheck_ControlCreationTime() => "created"
#Include ..\..\..\..\core\text\engine\json.ahk
#Include ..\..\..\..\core\lifecycle\engine\driver_control.ahk
Story.Tidy := (Text) => StrReplace(StrReplace(Text, Token, "TOKEN"), "pid " . ProcessExist(), "pid OWN")

; What is played.

; The parts of a declaration, each replaced or left out in turn.
Parts := Map("schema", "1", "max_request_bytes", "300", "token_hex_length", "64", "request_id_pattern", '"^[A-Za-z0-9_-]{1,64}$"', "files", '{"session":"s.json","request":"r.txt","result":"o.txt"}', "folders", '{"windows":{"base":"HOME","segments":["{app}","control"]}}', "windows_message", '"App.Reload"', "states", '["requested","claimed","refused","completed","timeout"]', "reasons", '["unauthenticated","malformed","busy","refused","failed","deadline"]', "pending_ttl_seconds", "120", "timeout_reason", '"deadline"')
Declared(Name := "", Value := "") {
	Text := ""
	for Key, Kept in Parts
		if Key != Name || Value != ""
			Text .= (Text == "" ? "" : ",") . '"' . Key . '":' . (Key == Name ? Value : Kept)
	return "{" . Text . "}"
}
global Token := "", Other := ""
Loop 64
	Token .= SubStr("0123456789abcdef", Mod(A_Index, 16) + 1, 1), Other .= "a"
Disk.Files["driver_control.json"] := Declared()
Loaded(Text := Declared()) => (Disk.Files["d"] := Text, DriverControl_LoadSpec("d").Count)
Spec := DriverControl_LoadSpec("S:\diagnostics\data\control\driver_control.json"), Own := ProcessExist()
Shown(Value) => IsObject(Value) ? Type(Value) : Value == "" ? "-" : Rows(Value)
Seen() => IsObject(Session) ? " " . (Session.Active ? "active" : "idle") . (Session.Started ? " started" : "") . (Session.Closed ? " closed" : "") . " handled " . Session.Handled . (IsObject(Session.PendingReport) ? " owes " . Session.PendingReport["request_id"] : "") . (Session.Token == "" ? "" : " known") . (IsObject(Session.Endpoint) ? " heard" : "") . " files " . Kept() : ""
Kept() {
	Text := ""
	for Name in Disk.Files
		Text .= (Text == "" ? "" : ",") . Name
	return Text
}
Fresh() {
	global Session := 0, _DriverControl := 0, _DriverStartupSmokeDir := "", Bell := 0
	Disk.Files := Map("driver_control.json", Declared()), Critical("Off")
}
Run(Label, Work, Said := 0, Every := false, Except := "^$", Kinds := [0, "raise"]) {
	Before() => (Fresh(), Shown(Work()) . Seen())
	Every ? Story.Each(Label, Before, Said, Except, Kinds) : Story.One(Label, Before, Said)
}

; The declaration.
Run("declared", Loaded), Run("declared nowhere", () => DriverControl_LoadSpec("d")), Run("declared as a list", () => Loaded("[]"))
for Name in Parts
	Run("declared without " . Name, ((Lost) => Loaded(Declared(Lost))).Bind(Name))
Wrong := [["schema", "2"], ["token_hex_length", "63"], ["max_request_bytes", "127"], ["max_request_bytes", "128"], ["max_request_bytes", '"300"'], ["request_id_pattern", '"^[a-z]$"'], ["files", "[]"], ["files", '{"session":"s","request":"r"}'], ["files", '{"session":"s","request":"r/x","result":"o"}'], ["files", '{"session":"","request":"r","result":"o"}'], ["folders", "[]"], ["folders", "{}"], ["folders", '{"windows":5}'], ["folders", '{"windows":{"segments":["a"]}}'], ["folders", '{"windows":{"base":"","segments":["a"]}}'], ["folders", '{"windows":{"base":5,"segments":["a"]}}'], ["folders", '{"windows":{"base":"B"}}'], ["folders", '{"windows":{"base":"B","segments":[]}}'], ["windows_message", '""'], ["windows_message", "5"], ["states", '["requested","claimed","refused","completed"]'], ["states", '["requested","claimed","refused","completed","timeout","timeout"]'], ["reasons", '["deadline",""]'], ["reasons", '["deadline",5]'], ["reasons", '["deadline","deadline"]'], ["pending_ttl_seconds", "9"], ["pending_ttl_seconds", "10"], ["pending_ttl_seconds", "3600"], ["pending_ttl_seconds", "3601"], ["pending_ttl_seconds", '"120"'], ["timeout_reason", '"late"'], ["timeout_reason", "5"]]
for State in ["requested", "claimed", "refused", "completed"]
	Wrong.Push(["states", StrReplace('["requested","claimed","refused","completed","timeout"]', '"' . State . '",')])
for Row in Wrong
	Run("declared, " . Row[1] . " as " . Row[2], Loaded.Bind(Declared(Row*)))
Run("folder", () => DriverControl_Folder(Spec, "F:\x\/")), Run("folder without base", () => DriverControl_Folder(Spec, "")), Run("folder of a number", () => DriverControl_Folder(Spec, 5))

; Requests.
Asked(Given*) {
	Fields := Map("schema", "1", "token", '"' . Token . '"', "request_id", '"id-1"'), Text := ""
	for Name, Value in Map(Given*)
		Fields[Name] := Value
	for Name, Value in Fields
		if Value != ""
			Text .= (Text == "" ? "" : ",") . '"' . Name . '":' . Value
	return "{" . Text . "}"
}
Judge(Text, Known := Token) => (Id := DriverControl_ParseRequest(Spec, Text, Known, &Reason, &Echoed), Shown(Id) . " reason " . Shown(Reason) . " echoed " . Shown(Echoed))
Run("request", () => Judge(Asked())), Run("request without a known token", () => Judge(Asked(), "x")), Run("request of a number", () => Judge(5)), Run("request empty", () => Judge("")), Run("request broken", () => Judge("{")), Run("request as a list", () => Judge("[]")), Run("request with more", () => Judge(Asked("more", "1"))), Run("request with a name in capitals", () => Judge(Asked("TOKEN", "1")))
for Name, Values in Map("schema", ["", "2", '"1"', "1.0", "true"], "token", ["", "5", '"' . Other . '"', '"' . StrUpper(Token) . '"', '"' . SubStr(Token, 2) . '"', '"' . Token . '0"', '""'], "request_id", ["", "5", '""', '"a b"', '"' . Other . '"', '"' . Other . 'a"', '"é"'])
	for Value in Values
		Run("request, " . Name . " as " . (StrReplace(StrReplace(Value, Token, "TOKEN"), Other, "64 a") || "nothing"), Judge.Bind(Asked(Name, Value)))
Filled(Bytes, Letter := "x") => Asked() . Format("{:" . Bytes - StrPut(Asked(), "UTF-8") + 1 . "}", "")
Run("request as long as it may", () => Judge(Filled(300))), Run("request too long", () => Judge(Filled(301)))
for Name, Pair in Map("alike", ["ab", "ab"], "apart at first", ["ab", "bb"], "apart at last", ["ab", "ac"], "of other lengths", ["ab", "abc"], "of numbers", [12, 12], "of a number", ["12", 12], "empty", ["", ""], "of another case", ["ab", "AB"], "crossed", ["ab", "ba"])
	Run("tokens " . Name, DriverControl_SameToken.Bind(Pair*))
Run("session text", () => DriverControl_SessionText(Spec, 5, Token)), Run("session text of nobody", () => DriverControl_SessionText(Spec, 0, Token)), Run("session text of a word", () => DriverControl_SessionText(Spec, "5", Token)), Run("session text without token", () => DriverControl_SessionText(Spec, 5, ""))

; Results.
Written(Given*) => DriverControl_ResultText(Spec, Map(Given*))
Claimed := ["state", "claimed", "request_id", "i", "driver_pid", 5, "successor_pid", 5, "deadline", 9]
for Name, Given in Map("none", [], "unknown", ["state", "x"], "refused", ["state", "refused", "driver_pid", 5, "reason", "busy"], "refused by name", ["state", "refused", "driver_pid", 5, "reason", "busy", "request_id", "i"], "refused badly named", ["state", "refused", "driver_pid", 5, "reason", "busy", "request_id", "a b"], "requested without name", ["state", "requested", "driver_pid", 5, "successor_pid", 6], "refused by nobody", ["state", "refused", "reason", "busy"], "refused by a word", ["state", "refused", "reason", "busy", "driver_pid", "5"], "refused by one", ["state", "refused", "reason", "busy", "driver_pid", 1], "refused with a successor", ["state", "refused", "driver_pid", 5, "reason", "busy", "successor_pid", 6], "refused with a deadline", ["state", "refused", "driver_pid", 5, "reason", "busy", "deadline", 6], "refused without reason", ["state", "refused", "driver_pid", 5], "refused late", ["state", "refused", "driver_pid", 5, "reason", "deadline"], "timeout", ["state", "timeout", "driver_pid", 5, "reason", "deadline", "request_id", "i"], "timeout for another reason", ["state", "timeout", "driver_pid", 5, "reason", "busy", "request_id", "i"], "timeout without name", ["state", "timeout", "driver_pid", 5, "reason", "deadline"])
	Run("result, " . Name, Written.Bind(Given*))
for Name, Given in Map("requested", ["state", "requested", "successor_pid", 6], "requested by nobody named", ["state", "requested", "deadline", 9], "requested without deadline", ["state", "requested"], "requested with both", ["state", "requested", "successor_pid", 6, "deadline", 9], "requested with a reason", ["state", "requested", "successor_pid", 6, "reason", "busy"], "requested for a word", ["state", "requested", "successor_pid", "6"], "requested for zero", ["state", "requested", "successor_pid", 0], "requested for one", ["state", "requested", "successor_pid", 1], "claimed", ["state", "claimed", "successor_pid", 5, "deadline", 9], "claimed without deadline", ["state", "claimed", "successor_pid", 5], "claimed for another", ["state", "claimed", "successor_pid", 6, "deadline", 9], "completed", ["state", "completed", "successor_pid", 5], "completed for another", ["state", "completed", "successor_pid", 6], "completed with a deadline", ["state", "completed", "successor_pid", 5, "deadline", 9], "completed without successor", ["state", "completed"], "deadline of nothing", ["state", "requested", "deadline", 0], "deadline of one", ["state", "requested", "deadline", 1], "deadline as a word", ["state", "requested", "deadline", "9"])
	Run("result, " . Name, Written.Bind("request_id", "i", "driver_pid", 5, Given*))

; What a driver that starts owes.
Left(Given*) {
	Fields := Map("schema", "1", "request_id", '"i"', "state", '"requested"', "driver_pid", "3", "successor_pid", "5"), Text := ""
	for Name, Value in Map(Given*)
		Fields[Name] := Value
	for Name, Value in Fields
		if Value != ""
			Text .= (Text == "" ? "" : ",") . '"' . Name . '":' . Value
	return "{" . Text . "}"
}
Owed(Text, Now := 100) => (Kind := "none", Answer := DriverControl_Resolve(Spec, Text, 5, Now, &Kind), Shown(Kind) . " " . Shown(Answer) . " / " . Shown(DriverControl_Completion(Spec, Text, 5)))
Run("owed", () => Owed(Left())), Run("owed nothing", () => Owed("")), Run("owed by a number", () => Owed(5)), Run("owed broken", () => Owed("{")), Run("owed as a list", () => Owed("[]")), Run("owed too much", () => Owed(Left() . Format("{:" . 301 - StrLen(Left()) . "}", ""))), Run("owed as much as may be", () => Owed(Left() . Format("{:" . 300 - StrLen(Left()) . "}", "")))
Null := ["successor_pid", "null", "deadline", "100"], Mine := ["state", '"claimed"', "driver_pid", "5", "deadline", "100"]
for Name, Given in Map("no schema", ["schema", ""], "another schema", ["schema", "2"], "a schema in words", ["schema", '"1"'], "a true schema", ["schema", "true"], "more", ["more", "1"], "a reason", ["reason", '"busy"'], "no name", ["request_id", ""], "a bad name", ["request_id", '"a b"'], "no state", ["state", ""], "completed", ["state", '"completed"'], "a state in capitals", ["state", '"REQUESTED"'], "another successor", ["successor_pid", "6"], "a successor in words", ["successor_pid", '"5"'], "no successor", ["successor_pid", ""], "a deadline", ["deadline", "100"], "a deadline in words", ["deadline", '"100"'], "a true deadline", ["deadline", "true"], "no pid", ["driver_pid", ""])
	Run("owed, " . Name, Owed.Bind(Left(Given*)))
for Name, Given in Map("for anyone", Null, "claimed", Mine)
	for Text, Now in Map("in time", 100, "late", 101, "early", 1)
		Run("owed " . Name . ", " . Text, Owed.Bind(Left(Given*), Now))
for Name, Given in Map("without deadline", ["successor_pid", "null"], "with a deadline of nothing", ["successor_pid", "null", "deadline", "0"], "with a deadline of one", ["successor_pid", "null", "deadline", "1"], "with half a deadline", ["successor_pid", "null", "deadline", "1.5"])
	Run("owed for anyone, " . Name, Owed.Bind(Left(Given*), 1))
; The largest a result may be, in bytes and not in letters.
for Name, Row in Map("in bytes", ["é", 300], "in bytes, once", ["é", 301], "in letters", ["e", 300], "in letters, once", ["e", 301])
	Run("owed for anyone, long " . Name, Owed.Bind(Long(Row[1], Row[2]))), Run("owed by name, long " . Name, Owed.Bind(Long(Row[1], Row[2], "successor_pid", "5", "deadline", "")))
Long(Letter, Bytes, Given*) {
	Text := Left("successor_pid", "null", "deadline", "100", "reason", '"' . Letter . '"', Given*)
	return Text . Format("{:" . Bytes - StrPut(Text, "UTF-8") + 1 . "}", "")
}
Both(First, Second) => (Rest := First.Clone(), Rest.Push(Second*), Rest)
for Name, Given in Map("no schema", ["schema", ""], "another schema", ["schema", "2"], "a schema in words", ["schema", '"1"'], "a true schema", ["schema", "true"], "more", ["more", "1"], "no name", ["request_id", ""], "a bad name", ["request_id", '"a b"'])
	Run("owed for anyone, " . Name, Owed.Bind(Left(Both(Null, Given)*)))
for Name, Given in Map("another successor", ["successor_pid", "6"], "another driver", ["driver_pid", "6"], "a driver in words", ["driver_pid", '"5"'], "no driver", ["driver_pid", ""], "no deadline", ["deadline", ""], "a successor in words", ["successor_pid", '"5"'], "half a deadline", ["deadline", "100.5"])
	Run("owed claimed, " . Name, Owed.Bind(Left(Both(Mine, Given)*)))

; A session.
Door(Name, Usual) => (Rest*) => Story.Ask(Name, Usual, Rest.Length)
Reload(Rest*) => (Set("Bell", Rest), Story.Ask("reload", 1, Rest[1] . "," . Rest[2] . "," . HasMethod(Rest[3]) . "," . HasMethod(Rest[4])))
Waiting() => Story.Ask("pending", Map("successor", Map("pid", 66)))
Observe(Record, Owner, Fn) => (Set("Told", Fn), Story.Ask("observe", 1, (Owner == Session) . "," . (Record is Map)))
Endpoint(Handler) => HealthCheckWindowControl(() => "m", (*) => 0, "t", Handler, "r", A_ScriptHwnd, ProcessExist(), "c")
Ports() => Map("token", (Length) => Story.Ask("token", Token, Length), "endpoint", Endpoint, "reload", Reload, "pending", Waiting, "observe_refusal", Observe)
New(Folder := "F:", Pid := Own, Given := Ports()) {
	global Session := DriverControlSession(Spec, Folder, Pid, Given)
	return Session
}
Run("session for nobody", () => New(, 0)), Run("session for a word", () => New(, "5")), Run("session for one", () => (New(, 1), "made")), Run("session nowhere", () => New("")), Run("session in a number", () => New(5)), Run("session without doors", () => New(, , 0))
for Name in ["token", "endpoint", "reload", "pending", "observe_refusal"]
	Run("session without " . Name, ((Lost) => (Given := Ports(), Given.Delete(Lost), New(, , Given))).Bind(Name)), Run("session with a word for " . Name, ((Lost) => (Given := Ports(), Given[Lost] := "x", New(, , Given))).Bind(Name))
Start() {
	New().Start()
	return "started"
}
Failed() {
	try return Start()
	catch as Err
		return "raised " . Err.Message . (Err.HasOwnProp("ControlRetirementError") ? " then " . Err.ControlRetirementError.Message : "")
}
Retire() => (Session.Stop(), 1)
Run("start", Failed, , true), Run("start, retired meanwhile", Failed, , true, "^(deaf|delete|write|read2|deaf1)", [Retire]), Run("start twice", () => (Start(), Session.Start())), Run("start once retired", () => (New().Stop(), Session.Start())), Run("start with a bad token", Failed, Map("token1", "x")), Run("start, nothing let go", Failed, Map("listen1", Error("no ear"), "deaf1", Error("no end")))
Before(Text) => (New(), Disk.Files["o.txt"] := StrReplace(Text, '"successor_pid":5', '"successor_pid":' . Own), Session.Start(), Shown(Disk.Files["o.txt"]))
Run("start owing", () => Before(Left()), , true, "^(token|control|listen|folder)"), Run("start owing, retired meanwhile", () => Before(Left()), , true, "^(token|control|listen|folder|deaf|delete|size|read[2-9])", [Retire]), Run("start owing, retired as it reads", () => Before(Left()), Map("read1", () => (Session.Stop(), Disk.Files["o.txt"]))), Run("start owing late", () => Before(Left("successor_pid", "null", "deadline", "9"))), Run("start owing in time", () => Before(Left("successor_pid", "null", "deadline", "99999999999"))), Run("start owing nobody", () => Before(Left("successor_pid", "6")))

; Requests to a session.
Quietly(Work) {
	Fault := Story.Fault, Kind := Story.Kind, Said := Story.Said, Story.Fault := "", Story.Said := Map(), Answer := Work(), Story.Reset(Said, Fault, Kind)
	return Answer
}
Ask(Text := Asked(), Then := (Answer) => Answer) => (Quietly(Start), Text == "" ? 0 : Disk.Files["r.txt"] := Text, Answer := Session.Endpoint.Handler.Call(), Then(Answer), Shown(Answer) . " result " . Shown(Disk.Files.Get("o.txt", "none")))
Alone := Map("pending1", 0)
Run("ask", Ask, Alone, true), Run("ask during a reload", Ask, , true), Run("ask nothing", () => Ask("")), Run("ask badly", () => Ask(Asked("schema", "2"))), Run("ask without a name", () => Ask(Asked("request_id", ""))), Run("ask what cannot be read", () => Ask(), Map("read1", 0)), Run("ask an empty file", () => Ask(), Map("read1", 0, "size1", 0))
Run("ask once retired", () => (Quietly(Start), Session.Closed := true, Session.Handle())), Run("ask before the start", () => New().Handle())
Refuse(Reason := "keys held") => (Told.Call(Reason), 1)
Run("ask, refused during a reload", Ask, Map("observe1", Refuse)), Run("ask, refused while started", Ask, Map("pending1", 0, "reload1", () => (Bell[3].Call("keys held"), 1))), Run("ask, refused at a stage", Ask, Map("pending1", 0, "reload1", () => (Bell[4].Call("spawn", "p"), Bell[4].Call("write"), 0)))
Run("ask, refused later", () => Ask(, (*) => Story.Say("told " . Shown(Told.Call("late")))), Alone), Run("ask, refused later twice", () => Ask(, (*) => (Told.Call("late"), Story.Say("told " . Shown(Told.Call("later"))))), Alone), Run("ask, refused later without reason", () => Ask(, (*) => Told.Call()), Alone), Run("ask, retired then refused", () => Ask(, (*) => (Session.Stop(), Story.Say("told " . Shown(Told.Call("late"))))), Alone)
; Another request takes the report over while the refusal is written to the log.
Overtaken(*) {
	LoggerWarn.DefineProp("Call", {call: (Self, Owner, Text, Values*) => (Story.Say("W<" . Format(Text, Values*) . ">"), Session.PendingReport := Map("request_id", "id-2"))})
	try Story.Say("told " . Shown(Told.Call("late")))
	finally LoggerWarn.DeleteProp("Call")
}
Run("ask, refused later as another asks", () => Ask(, Overtaken), Alone)
for Name, Answer in Map("true as a word", "1", "two", 2)
	Run("ask, started " . Name, Ask, Map("pending1", 0, "reload1", Answer)), Run("ask, observed " . Name, Ask, Map("pending1", 0, "observe1", Answer))
for Name, Answer in Map("no successor", Map(), "a word for successor", Map("successor", 5), "a successor without pid", Map("successor", Map()), "a pid in words", Map("successor", Map("pid", "66")), "a pid of nothing", Map("successor", Map("pid", 0)), "a pid of one", Map("successor", Map("pid", 1)))
	Run("ask, " . Name, Ask, Map("pending1", 0, "pending2", Answer)), Run("ask during " . Name, Ask, Map("pending1", Answer))
Run("stop", () => (Quietly(Start), Session.Stop()), , true), Run("stop unknown", () => New().Stop()), Run("stop, another session written", () => (Quietly(Start), Disk.Files["s.json"] := StrReplace(Disk.Files["s.json"], "0", "1"), Session.Stop())), Run("stop, a session that only names the token", () => (Quietly(Start), Disk.Files["s.json"] := '{"former":"' . Token . '"}', Session.Stop())), Run("stop, a session whose token goes on", () => (Quietly(Start), Disk.Files["s.json"] := '{"token":"' . Token . '0"}', Session.Stop())), Run("stop, a session written in capitals", () => (Quietly(Start), Disk.Files["s.json"] := StrUpper(Disk.Files["s.json"]), Session.Stop())), Run("stop, its file gone", () => (Quietly(Start), Disk.Files.Delete("s.json"), Session.Stop()))
Run("path", () => New().Path("request")), Run("clock", () => DriverControl_Now() > 1700000000)

; The control of the driver.
Begin() {
	global Session
	DriverControl_Start(), Session := _DriverControl
	return "ready"
}
Began() {
	try return Begin()
	catch as Err
		return "raised " . Err.Message . (Err.HasOwnProp("ControlRetirementError") ? " then " . Err.ControlRetirementError.Message : "") . (IsObject(_DriverControl) ? " owned" : " free")
}
Run("control", Began, , true), Run("control twice", () => (Begin(), DriverControl_Start())), Run("control of a trial", () => (Set("_DriverStartupSmokeDir", "F:\trial"), Began())), Run("control, nothing let go", Began, Map("listen1", Error("no ear"), "deaf1", Error("no end"))), Run("control, the second end refused", Began, Map("listen1", Error("no ear"), "deaf2", Error("no second end"))), Run("control asked", () => (Begin(), Disk.Files["r.txt"] := StrReplace(Asked(), Token, Session.Token), Session.Endpoint.Handler.Call()), Alone)
Run("control retired", () => (Quietly(Begin), DriverControl_Stop(), IsObject(_DriverControl))), Run("control retired twice", () => (Quietly(Begin), DriverControl_Stop(), DriverControl_Stop())), Run("control that stays", () => (Quietly(Begin), Shown(DriverControl_Stop())), Map("deaf1", Error("no end")))
Set(Name, Value) {
	global
	%Name% := Value
}

; What Windows is asked for it.
Run("message", () => DriverControl_RegisterMessage("App.Reload"), , true), Run("message without name", () => DriverControl_RegisterMessage("")), Run("message of a number", () => DriverControl_RegisterMessage(5))
for Digits in [8, 2, 0, -2, 3, "8", 1.0]
	Run("digits " . (Digits is String ? "in words" : Digits), DriverControl_RandomHex.Bind(Digits))
Run("digits refused", () => DriverControl_RandomHex(8), Map("BCryptGenRandom1", 5))
ExitApp(0)

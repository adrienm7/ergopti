; tests/fixtures/core/network/http_client_fake_windows_body.ahk

; ==============================================================================
; MODULE: Request Transport Over A Fake Windows
; DESCRIPTION:
; The request transport and the system proxy reader over a stand-in of what they
; ask Windows and the rest of the driver: native calls, timers, dialogs, private
; files and worker children are recorded, and each can be made to fail. No process
; starts and no host is reached. Arguments: the report file, another live process.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\stand_ins\references.ahk

class HttpOs {
	static Trace := "", Logs := "", Later := Map(), Refused := Map(), Counts := Map(), Settings := 0, Error := 0, Texts := []
	static Timers := [], OnDelete := 0, OnDone := 0, Folder := A_Temp . "\http_fake's_windows_" . ProcessExist() . "\"
	; The types of the calls whose addresses come from Windows or go to it.
	static Types := Map("WinHttpGetIEProxyConfigForCurrentUser", "Ptr Int", "GlobalFree", "Ptr Ptr", "MultiByteToWideChar", "UInt UInt Ptr Int Ptr Int Int",
		"MoveFileW", "WStr WStr Int")
	static Reset(Refused*) {
		this.Trace := "", this.Logs := "", this.Refused := Map(), this.Counts := Map(), this.Settings := 0, this.Error := 0
		this.Texts := [], this.Timers := [], this.OnDelete := 0
		for Step in Refused
			this.Refused[Step] := true
	}
	static Note(Text) => this.Trace .= " " . Text
	static Log(Level, Source, Text, Args*) => this.Logs .= " " . Level . " [" . Source . "] " . Format(Text, Args*)
	; Whether the Nth call of a step is one the scenario refuses.
	static Refuses(Step) {
		this.Counts[Step] := this.Counts.Get(Step, 0) + 1
		return this.Refused.Has(Step . this.Counts[Step])
	}
	; One text of the settings, kept alive until the reader gives it back.
	static Address(Text) {
		if Text == ""
			return 0
		Room := Buffer(StrPut(Text, "UTF-16"))
		StrPut(Text, Room, "UTF-16"), this.Texts.Push(Room)
		return Room.Ptr
	}
	static ReadSettings(Room) {
		this.Note("read " . Room.Size)
		if !this.Settings {
			A_LastError := this.Error
			return 0
		}
		NumPut("Int", this.Settings[1], Room)
		loop 3
			NumPut("Ptr", this.Address(this.Settings[A_Index + 1]), Room, A_Index * 8)
		return 1
	}
	static Freed(Address) {
		for Room in this.Texts
			if Room.Ptr == Address
				return this.Note("free " . A_Index)
		this.Note("free of nothing")
	}
}

; Stands for the built-in function in the whole script, the adapters included.
DllCall(Target, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	Name := RegExReplace(Target, "^.*\\"), Types := ""
	loop Parts.Length
		Types .= Mod(A_Index, 2) ? Parts[A_Index] . " " : ""
	if HttpOs.Types.Has(Name) && HttpOs.Types[Name] != RTrim(Types)
		HttpOs.Note("the types " . Types . "of " . Name)
	switch Name {
		case "GetCurrentProcessId": return ProcessExist()
		case "GetTickCount64": return 5000000
		case "WinHttpGetIEProxyConfigForCurrentUser": return HttpOs.ReadSettings(Parts[2])
		case "GlobalFree":
			HttpOs.Freed(Parts[2])
			return 0
		case "MultiByteToWideChar":
			HttpOs.Note(Parts[2] . "," . Parts[4] . ",text," . Parts[8] . "," . Parts[10] . "," . Parts[12])
			return HttpOs.Refuses("decode") ? 0 : 3
		case "MoveFileW":
			if HttpOs.Refuses("move")
				return 0
			FileMove(Parts[2], Parts[4])
			return 1
		; The JSON reader sizes its text in UTF-8.
		case "WideCharToMultiByte": return 0
	}
	HttpOs.Note("unknown call " . Target)
	return 0
}
SetTimer(Work, Period) {
	Name := Work is Func && Work.Name != "" ? Work.Name : Type(Work)
	if HttpOs.Refuses("timer")
		throw Error("no timer left")
	HttpOs.Timers.Push(Work), HttpOs.Note("timer " . Name . " " . Period)
}
FileGetVersion(Path) {
	HttpOs.Note("version of " . StrReplace(Path, A_WinDir, "windows"))
	if HttpOs.Refuses("version")
		throw Error("no such file")
	return "7.55.1.0"
}
Ui_MsgBox(Text, Title, Options) => HttpOs.Note("dialog <" . StrReplace(Text, A_WinDir, "windows") . "> <" . Title . "> <" . Options . ">")
t(Key) => Key . " {1} {2} {3}"
LoggerWarn(Args*) => HttpOs.Log("warning", Args*)
LoggerError(Args*) => HttpOs.Log("error", Args*)
LoggerInfo(Args*) => HttpOs.Log("info", Args*)
LoggerStart(Args*) => HttpOs.Log("start", Args*)
LoggerSuccess(Args*) => HttpOs.Log("success", Args*)
LoggerDone(Args*) => HttpOs.Log("done", Args*)

; ---- What the transport asks the rest of the driver ----
FSWrite(Path, Text) {
	SplitPath(Path, &Name)
	HttpOs.Note("write " . Name)
	if HttpOs.Refuses("write")
		return false
	FileAppend(Text, Path, "UTF-8-RAW")
	return true
}
FSDelete(Path) {
	if IsObject(HttpOs.OnDelete)
		HttpOs.OnDelete.Call(Path)
	if HttpOs.Refuses("delete")
		throw Error("the deletion broke")
	if HttpOs.Refuses("release")
		return false
	if FileExist(Path)
		FileDelete(Path)
	return true
}
_SR_AcquireCaptureDirectory() {
	HttpOs.Note("folder")
	DirCreate(HttpOs.Folder)
	return HttpOs.Folder
}
_SR_CaptureRemove(Capture) {
	if HttpOs.Refuses("remove")
		return 32
	if HttpOs.Refuses("removal")
		throw Error("the folder broke")
	if FileExist(Capture["TmpFile"])
		FileDelete(Capture["TmpFile"])
	if DirExist(HttpOs.Folder)
		DirDelete(HttpOs.Folder)
	return 0
}
class HttpChild {
	start() => HttpOs.Refuses("start") ? false : true
	terminate() {
		HttpOs.Note("end child")
		if HttpOs.Refuses("termination")
			throw Error("no child to end")
		return HttpOs.Refuses("terminate") ? false : true
	}
}
HFW_Launch(Kind, Executable, Args, Rest*) {
	Line := Kind . " " . Executable
	for Item in Args
		; A quote of the path is doubled inside a PowerShell literal, and only there.
		Line .= " " . StrReplace(StrReplace(StrReplace(Item, HttpOs.Folder, "folder\"), StrReplace(HttpOs.Folder, "'", "''"), "quoted folder\"), " ", "_")
	for Item in Rest
		Line .= IsSet(Item) && !IsObject(Item) ? " <" . Item . ">" : " <object>"
	HttpOs.Note(Line), HttpOs.OnDone := Rest[1]
	return HttpChild()
}
ShellRunner_WinPsPath() => "powershell"
ShellRunner_WinPsModulePath() => "modules"
ShellRunner_WinPsArgs(Args*) => ["policy", Args*]
ShellRunner_WinPsArgv(Leading, Args*) {
	Leading.Push("policy", Args*)
	return Leading
}
ShellRunner_BuildEnvironment(Values) => Values
ShellRunner_SpawnTreeOwned(Executable, Args, Rest*) => HFW_Launch("tree", StrReplace(Executable, A_WinDir, "windows"), Args, Rest*)
ShellRunner_SpawnTreeOwnedPrivate(Environment, Executable, Args, Rest*) =>
	HFW_Launch("private[" . Environment["ERGOPTI_PROXY_OVERRIDE"] . "|" . Environment["PSModulePath"] . "]", Executable, Args, Rest*)

HFW_Tell(Label, Work) {
	try Answer := "<" . Work.Call() . ">"
	catch as Err
		Answer := Type(Err) . ": " . RegExReplace(Err.Message, "^\((\d+)\).*", "$1") . " what=" . Err.What . " extra=" . Err.Extra
	FileAppend(Label . ": " . Answer . " trace=" . LTrim(HttpOs.Trace) . " log=" . LTrim(HttpOs.Logs) . "`n", A_Args[1], "UTF-8-RAW")
}
HFW_With(Label, Work, Refused*) {
	global _HTTP_CURL_CLEANUP_TIMER := 0, _HTTP_CURL_ABORT_TIMER := 0
	HttpOs.Reset(Refused*)
	HFW_Tell(Label, Work)
}

#Include ..\..\..\..\core\logger\engine\tick_count.ahk
#Include ..\..\..\..\core\text\engine\json.ahk
#Include ..\..\..\..\core\network\adapters\http_client.ahk

global _VendorDir := "vendor", _SharedDir := "shared"





; ========================================
; ========================================
; ======= 1/ Settings and programs =======
; ========================================
; ========================================

HFW_Settings(Values*) {
	HttpOs.Settings := Values
	Read := SystemProxy_ReadIEConfig()
	return Read["auto_detect"] . "|" . Read["pac_url"] . "|" . Read["proxy"] . "|" . Read["bypass"]
}
HFW_NoSettings(Code) {
	HttpOs.Error := Code
	Read := SystemProxy_ReadIEConfig()
	return Read["auto_detect"] . "|" . Read["pac_url"] . "|" . Read["proxy"] . "|" . Read["bypass"]
}
HFW_With("settings whole", () => HFW_Settings(1, "http://pac/é", "relay:80", "<local>"))
HFW_With("settings proxy only", () => HFW_Settings(0, "", "relay:80", ""))
HFW_With("settings never saved", () => HFW_NoSettings(2))
HFW_With("settings refused", () => HFW_NoSettings(5))
HFW_With("strict text", () => HTTPIsValidUtf8("bytes", 7))
HFW_With("broken text", () => HTTPIsValidUtf8("bytes", 7), "decode1")
HFW_With("old curl", () => HTTP_CheckCurlAtStart())
HFW_With("missing curl", () => HTTP_CheckCurlAtStart(), "version1", "version2")
HFW_With("curl check planned", () => HTTP_ScheduleCurlCheck(true))





; ==============================
; ==============================
; ======= 2/ One request =======
; ==============================
; ==============================

HFW_Request(Left := 700) {
	Request := CurlAsyncRequest()
	Request.Open("GET", "http://nowhere.invalid/")
	Request.DefineProp("_Remaining", { Call: (*) => Left })
	return Request
}
HFW_State(Request) => "sent " . Request.SendStarted . " aborted " . Request.Aborted . " completed " . Request.Completed
	. " refused " . Request.HasOwnProp("NativeDispatchRefused")
HFW_Send(Left := 700) {
	Request := HFW_Request(Left), Request.Send()
	return HFW_State(Request)
}
; The first look of the admission timer, with the child's receipt there or not yet.
HFW_Admission(Ready, Left := 700) {
	Request := HFW_Request(Left), Request.Send("body")
	if Ready
		FileAppend('{"schema_version":1,"request_id":"' . Request.CleanupDebtId . '","state":"ready","tls_backend":"schannel","child_quiesced":true}',
			HttpOs.Folder . "admission.json")
	HttpOs.Trace := ""
	HttpOs.Timers[2].Call()
	Answer := HFW_State(Request) . " published " . Request.ManagedPayloadPublished
	Request.Abort()
	return Answer
}
; The deadline timer, before and at its end.
HFW_Deadline(First := 300) {
	Request := HFW_Request(), Left := First
	Request.Send()
	Request.DefineProp("_Remaining", { Call: (*) => Left })
	HttpOs.Trace := "", HttpOs.Timers[1].Call(), Left := 0, HttpOs.Timers[1].Call()
	return HFW_State(Request)
}
HFW_AbortedBySweep() {
	Request := HFW_Request()
	FileAppend("x", A_Temp . "\ergopti_http_2147483647_1.body")
	HttpOs.OnDelete := (Path) => InStr(Path, "ergopti_http_2147483647_") ? HFW_Stop(Request) : 0
	Answer := Request.Send()
	return Answer . " " . HFW_State(Request)
}
; An owner that gave the request up, its own cleanup still ahead.
HFW_Stop(Request) {
	HttpOs.OnDelete := 0
	Request.Aborted := true
}
HFW_Debt(Kind) {
	Request := HFW_Request()
	Request.CleanupPending := Kind == "cleanup"
	Kept := Kind == "abort" ? _HTTP_CurlRetainAbortDebt(Request) : _HTTP_CurlRetainCleanupDebt(Request)
	Again := Kind == "abort" ? _HTTP_CurlRetainAbortDebt(Request) : _HTTP_CurlRetainCleanupDebt(Request)
	HttpOs.Note("then"), HttpOs.Timers.Length && HttpOs.Timers[HttpOs.Timers.Length].Call()
	Left := _HTTP_CURL_ABORT_DEBTS.Count . _HTTP_CURL_CLEANUP_DEBTS.Count
	_HTTP_CURL_ABORT_DEBTS.Clear(), _HTTP_CURL_CLEANUP_DEBTS.Clear()
	return Kept . Again . " left " . Left . " " . HFW_State(Request)
}
HFW_BrokenDeletion() {
	Request := HFW_Request()
	First := Request._Cleanup(), Pending := Request.CleanupPending
	return First . Pending . Request._Cleanup() . Request.CleanupPending
}

; A request whose owner gives it up at one of the questions it is asked, its child ending at last.
HFW_LostAt(Step, ForGood := false) {
	Asked := 0, Request := HFW_Request()
	Request.DefineProp("_ManagedIsLive", { Call: (*) => (Asked += 1, ForGood ? Asked < Step : Asked != Step) })
	Sent := Request.Send(), Folder := DirExist(HttpOs.Folder) != ""
	if HttpOs.Timers.Length > 1 && !Request.Completed {
		HFW_Admit(Request), HttpOs.Timers[2].Call()
		if !Request.Completed
			HttpOs.OnDone.Call(1, '{"schema_version":1,"child_quiesced":true,"ok":false,"status":0,"receipt":{"stage":"done"}}', "")
	}
	; What Send answers for a request already lost before it is staged is left out.
	Answer := (Step == 1 ? "" : Sent) . " folder " . Folder . " " . HFW_State(Request) . " published " . Request.ManagedPayloadPublished . " receipt " . Request.NativeReceipt.Count
	Request.Abort(), HttpOs.Trace := ""
	return Answer
}
HFW_Admit(Request) => FileAppend('{"schema_version":1,"request_id":"' . Request.CleanupDebtId
	. '","state":"ready","tls_backend":"schannel","child_quiesced":true}', HttpOs.Folder . "admission.json")
; A child that lives past its request: neither timer asks it to end again.
HFW_LateTimers() {
	Request := HFW_Request()
	Request.Send(), Request.Abort()
	HttpOs.Trace := "", Request.DefineProp("_Remaining", { Call: (*) => 0 })
	Request._PollManagedAdmission(), Request._Deadline()
	Asked := HttpOs.Trace
	Request.Abort(), HttpOs.Trace := Asked
	return HFW_State(Request)
}
; An admission poll whose callback was released meanwhile.
HFW_Released() {
	Request := HFW_Request()
	Request.Send(), Request.ManagedAdmissionFn := 0, HttpOs.Trace := ""
	Request._PollManagedAdmission()
	Answer := HFW_State(Request)
	Request.Abort()
	return Answer
}
HFW_Cleanups(Prepare := 0) {
	Request := HFW_Request()
	Request.Send(), HttpOs.Trace := "", HttpOs.Refused := HttpOs.Later
	Request.Abort(), Request._Cleanup(), Request._Cleanup()
	return HFW_State(Request) . " pending " . Request.CleanupPending . " " . _HTTP_CURL_CLEANUP_DEBTS.Count
}
HFW_Later(Label, Steps*) {
	HttpOs.Later := Map()
	for Step in Steps
		HttpOs.Later[Step] := true
	HFW_With(Label, HFW_Cleanups)
}
; The files of a live process stay, those of an ended one go.
HFW_Sweep() {
	Kept := ""
	DirCreate(HttpOs.Folder)
	for Owner in [A_Args[2], ProcessExist(), 4294967295, 2147483647]
		FileAppend("x", HttpOs.Folder . "ergopti_http_" . Owner . "_1.body")
	_HTTP_CurlSweepOrphans(RTrim(HttpOs.Folder, "\"))
	for Owner in [A_Args[2], ProcessExist(), 4294967295, 2147483647]
		Kept .= FileExist(HttpOs.Folder . "ergopti_http_" . Owner . "_1.body") ? 1 : 0
	DirDelete(HttpOs.Folder, true)
	return Kept
}

HFW_With("request sent", () => HFW_Send())
HFW_With("request without time", () => HFW_Send(0))
HFW_With("request unstaged", () => HFW_Send(), "write1")
HFW_With("request not started", () => HFW_Send(), "start1")
HFW_With("request ended by the sweep", HFW_AbortedBySweep)
HFW_With("admission not there", () => HFW_Admission(false))
HFW_With("admission near the end", () => HFW_Admission(false, 20))
HFW_With("admission", () => HFW_Admission(true))
HFW_With("admission unstaged", () => HFW_Admission(true), "write2")
HFW_With("admission unpublished", () => HFW_Admission(true), "move1")
HFW_With("deadline", () => HFW_Deadline())
HFW_With("deadline of one millisecond", () => HFW_Deadline(1))
HFW_With("child that lives", () => HFW_Debt("abort"))
HFW_With("child that lives without a timer", () => HFW_Debt("abort"), "timer1", "timer2")
HFW_With("file in use", () => HFW_Debt("cleanup"))
HFW_With("file in use without a timer", () => HFW_Debt("cleanup"), "timer1", "timer2")
HFW_With("deletion that breaks", HFW_BrokenDeletion, "delete1")
loop 9
	HFW_With("lost at " . A_Index, HFW_LostAt.Bind(A_Index))
HFW_With("lost for good at 8", () => HFW_LostAt(8, true))
HFW_With("request with one millisecond", () => HFW_Send(1))
HFW_With("admission with one millisecond", () => HFW_Admission(false, 1))
HFW_With("child that outlives its request", HFW_LateTimers, "terminate1")
HFW_With("admission released", HFW_Released)
HFW_Later("private file kept", "release1", "release4")
HFW_Later("private folder that breaks", "removal1", "removal2")
HFW_With("sweep", HFW_Sweep)





; ==================================
; ==================================
; ======= 3/ The proxy child =======
; ==================================
; ==================================

HFW_Resolve(Strict := false, Late := 0) {
	Seen := []
	Returned := SystemProxy_ResolveAsync(["http://go.example/"], (Result) => Seen.Push(Result),
		() => Map("auto_detect", false, "pac_url", "http://pac/", "proxy", "p:80", "bypass", ""), 0, Strict)
	loop Late
		HttpOs.Timers[A_Index].Call()
	Answer := Returned . " answers " . Seen.Length
	return Seen.Length ? Answer . " resolved " . Seen[1]["_proxy_resolved"] . " " . Seen[1]["http://go.example/"] : Answer
}
; Ends the run a scenario left under way.
HFW_Settle(Work) {
	Answer := Work.Call(), Trace := HttpOs.Trace, Logs := HttpOs.Logs
	if IsObject(_SYSTEM_PROXY_PAC_PENDING)
		_SystemProxy_FinishPac(_SYSTEM_PROXY_PAC_PENDING, 1, "", "")
	HttpOs.Trace := Trace, HttpOs.Logs := Logs
	return Answer
}
HFW_With("lookup started", () => HFW_Settle(() => HFW_Resolve()))
HFW_With("lookup late", () => HFW_Settle(() => HFW_Resolve(, 1)))
HFW_With("lookup that lives", () => HFW_Settle(() => HFW_Resolve(, 2)), "terminate1")
HFW_With("lookup that lives long", () => HFW_Settle(() => HFW_Resolve(, 3)), "terminate1", "terminate2")
HFW_With("lookup whose end breaks", () => HFW_Settle(() => HFW_Resolve(, 2)), "termination1")
HFW_Shortest() {
	global SYSTEM_PROXY_RESOLVE_TIMEOUT_MS := 1
	try return HFW_Settle(() => HFW_Resolve())
	finally SYSTEM_PROXY_RESOLVE_TIMEOUT_MS := 10000
}
HFW_With("lookup of one millisecond", HFW_Shortest)
HFW_With("lookup whose folder breaks", () => HFW_Settle(() => (HFW_Resolve(), HttpOs.Timers[1].Call())), "start1", "removal1", "removal2")
HFW_With("lookup unstaged", () => HFW_Settle(() => HFW_Resolve()), "write1")
HFW_With("lookup not started", () => HFW_Settle(() => HFW_Resolve()), "start1")
HFW_With("lookup whose input is in use", () => HFW_Settle(() => HFW_Resolve()), "start1", "remove1")
; A strict run spends its budget from its first line: its timer is ten seconds or a little less.
HFW_StrictLookup() {
	Answer := HFW_Settle(() => HFW_Resolve(true))
	HttpOs.Trace := RegExReplace(HttpOs.Trace, "-(10000|9\d{3})$", "within ten seconds")
	return Answer
}
HFW_With("strict lookup", HFW_StrictLookup)
if DirExist(HttpOs.Folder)
	DirDelete(HttpOs.Folder, true)
ExitApp(0)

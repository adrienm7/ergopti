; tests/fixtures/metrics/prefetch_worker_body.ahk

; ==============================================================================
; MODULE: Prefetch Worker Child
; DESCRIPTION:
; Runs the detached metrics worker's entry in a process where the reader, the
; vault and the file writes are recorded doubles and where ending the process is
; an answer, so that one child shows every way the worker ends. Writes one line
; per case to the file named on the command line.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include child_harness.ahk
#Include ../../../metrics/engine/journal/prefetch.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

; What ending the process throws here: no Error, so that no caller takes it for one.
class Ended {
	__New(Code) {
		this.Code := Code
	}
}
; The case being run may end; the child itself really does.
global Ending := false
ExitApp(Code := 0) {
	global Ending
	if Ending
		throw Ended(Code)
	Reset()
	DllCall("ExitProcess", "UInt", Code)
}

global Written := ""
FileAppend(Text, Path, Encoding := "") {
	global Written, Ending
	if Ending
		return Written .= (Path = "*" ? "" : Path . ":") . Text
	File := FileOpen(Path, "a", "UTF-8-RAW"), File.Write(Text), File.Close()
}
; The worker's stage, a real file, is named "stage" in what a case records.
global Stage := A_Args[1] . ".stage"
Short(Path) => RegExReplace(StrReplace(Path, Stage, "stage"), "\.\d+-\d+\.tmp$", "~")
FileDelete(Path) => Called("delete", Short(Path))
FSDelete(Path) => Called("remove", Short(Path))
FSWriteDurable(Path, Text) {
	Answer := Called("write", Short(Path), Text)
	if Answer
		File := FileOpen(Path, "w", "UTF-8-RAW"), File.Write(Text), File.Close()
	return Answer
}
FSUtf8ExactMatches(Path, Text) => true
KLPF_Refuse(Name) {
	throw ValueError("secret " . Name)
}

class KLRCache {
	static disposable := false
	static defer_saves := false
	static schema_refusal := ""
	static last_sizes := Map()
	static ledger_snapshots := Map()
	static db := 5
}
class KLWConst {
	static MAX_KEYSTROKE_DELAY_MS := 0
	static THINK_PAUSE_MS := 0
	static BURST_GAP_MS := 0
	static SESSION_GAP_MS := 0
	static AUTO_REPEAT_MAX_DELAY_MS := 0
	static HOLD_THRESHOLD_MS := 0
}
class KLRRebuild {
	static observer := 0
	static index_observer := 0
}
class KLRForegroundProjection {
	static worker_snapshot := 0
}

global KLR_CACHE_FORMAT_VERSION := "1"
KLW_TimingValues() => [1]
PLC_LowerMemoryPriority() => true
AppFoldersRoot() => "local"
KL_Vault_Init(Folder, Private) => Called("vault", Folder, Private)
KL_Vault_Load(Quiet) => Called("load", Quiet)
KLR_BuildDatabase(Folder) => Called("build", Folder)
KLR_BuildStudioNgramsJson(Db, Contract) => "studio " . Db . Contract
KLR_StudioContract() => "contract"
KLR_BuildHotstringUsageJson(Db, From, To, Apps) => "usage " . Db . " " . From . " " . To . " " . Apps.Length
WidgetReading_BuildJson(Db, Asked, Today) => "widgets " . Db . " " . Asked . " " . Today
KLR_BuildRangeSplitTodayJson(Db, From, To, Apps, Day) => '{"' . Db . " " . From . " " . To . " " . Apps.Length . '":1}'
KLR_BeginPartialRead() => 0
KLR_EndPartialRead() => Child.answers.Get("refused", [])
KLR_DescribePartialRead(Refused) => "part/" . Refused.Length
KLR_CacheCommitDeferredSave() => Called("save")
KLR_CacheDropDeferredSave() => Called("drop")
KLR_ForegroundSnapshotValid(Snapshot) => Snapshot is Map && Snapshot.Has("app")
KLR_ProjectionQuery(Db, Sql, Part, Label) => []
KLR_PartialReadMissed(Refused, Part) => false
KLR_BuildManifestJson(Db, Args*) => '{"front":"' . (KLRForegroundProjection.worker_snapshot is Map ? KLRForegroundProjection.worker_snapshot["app"] : "") . '"}'
KL_AppCat_StoreDir() => ""
KL_JsonEncode(Value) => Value is Map ? "{" . (Value.Count ? '"n":' . Value.Count : "") . "}" : '"' . (IsObject(Value) ? Type(Value) : Value) . '"'
KL_JsonDecode(Text) => JsonParse(Text)
JsonParse(Text) => Text = "[]" ? [] : Text = "[2]" ? [1, 2] : InStr(Text, "{") = 1 ? Map(StrSplit(Text, '"')[2], "front.exe") : Text
LoggerLogsDir() => "logs\"
LoggerAppendBoundedDebug(Path, Line, MaxBytes := 0) => 0
DirCreate(Path) => 0
ConfigTransitionNormalizeConfigDir(Folder) => Folder
CryptoSha256(Text) => StrReplace(Format("{:064}", 0), "0", "a")
StaleTempAgeMs() => 60000





; ========================
; ========================
; ======= 2/ Cases =======
; ========================
; ========================

Reset() {
	global Written, _ConfigDir, _AhkSubDir
	Written := "", _ConfigDir := "", _AhkSubDir := ""
	KLRCache.disposable := false, KLRCache.defer_saves := false, KLRCache.schema_refusal := "", KLRRebuild.observer := 0, KLRRebuild.index_observer := 0
	Child.answers["build"] := 7
	if FileExist(Stage)
		DllCall("DeleteFileW", "Str", Stage)
}

; Runs the worker as `typing <mode>` with what follows the timings, and answers
; its exit code and what it wrote for the driver.
Work(Which, Mode, Extra*) => Run_Worker([Which, "C:\m\", Mode, Stage, "C:\config\", "1", "2", "3", "4", "5", "6", Extra*])
Run_Worker(Arguments) {
	global Ending, Written
	Report := A_Args[1], Written := ""
	A_Args.Length := 0, A_Args.Push("/other", "--keystats-prefetch-worker", Arguments*)
	Ending := true
	try {
		KLPF_WorkerMain()
		return "returned"
	} catch Ended as End
		return End.Code . " " . Written
	finally {
		Ending := false
		A_Args.Length := 0, A_Args.Push(Report)
	}
}
Refusal(Text) => "keystats-prefetch-worker: " . Text . "`n"
Line(Text) => "keystats-prefetch-worker: " . Text . ".`n"

Case_NoWorker() {
	Same("0 0 0", KLPF_WorkerMain() . " " . KLPF_IsWorkerInvocation() . " " . KLPF_WorkerFlagIndex())
	Same("", Calls())
}

Case_Refusals() {
	Same("2 " . Refusal("expected at least 11 arguments after --keystats-prefetch-worker (index 2), received 10 of 12"), Run_Worker(["typing", "C:\m\", "full", Stage, "C:\config\", "1", "2", "3", "4", "5"]))
	for Pair in [["other", "full"], ["typing", "other"], ["", "range"]]
		Same("2 " . Refusal("unsupported dashboard/mode pair"), Work(Pair*))
	Same("", Calls(), "refused before anything is read")
	for Mode in ["range", "usage"] {
		Same("2 " . Refusal(Mode . " mode expects at least 14 arguments after the flag, received 13"), Work("typing", Mode, "a", "b"))
		Same("2 " . Refusal(Mode . " mode received a non-array app filter"), Work("typing", Mode, "a", "b", "x"))
	}
	Same("2 " . Refusal("widgets mode expects at least 13 arguments after the flag, received 12"), Work("typing", "widgets", "a"))
	Same("vault C:\m\ local, load 1, vault C:\m\ local, load 1, vault C:\m\ local, load 1, vault C:\m\ local, load 1, vault C:\m\ local, load 1", Calls())
}

Case_Owner() {
	global _ConfigDir, _AhkSubDir
	Same("0 ", Work("typing", "studio"))
	Same("C:\config\ autohotkey\ 1 1", _ConfigDir . " " . _AhkSubDir . " " . KLRCache.disposable . " " . KLRCache.defer_saves)
	Same("1 2 3 4 5 6", KLWConst.MAX_KEYSTROKE_DELAY_MS . " " . KLWConst.THINK_PAUSE_MS . " " . KLWConst.BURST_GAP_MS . " " . KLWConst.SESSION_GAP_MS . " " . KLWConst.AUTO_REPEAT_MAX_DELAY_MS . " " . KLWConst.HOLD_THRESHOLD_MS)
	Calls()
	Bad := Run_Worker(["typing", "C:\m\", "full", Stage, "C:\config\", "x", "2", "3", "4", "5", "6"])
	Same(1, InStr(Bad, "1 keystats-prefetch-worker: timing decode failed (TypeError at prefetch.ahk:"), Bad)
	Same("delete stage", Calls())
	Child.answers["load"] := (*) => KLPF_Refuse("vault")
	Bad := Work("typing", "studio")
	Same(1, InStr(Bad, "1 keystats-prefetch-worker: vault failed (ValueError at prefetch_worker_body.ahk:"), Bad)
	Same(0, InStr(Bad, "secret"), "an error's text stays in the worker")
}

Case_PrivateReads() {
	Before := "vault C:\m\ local, load 1, build C:\m\, write stage~ "
	Expected := Map("studio", "studio 7contract", "usage", "usage 7 from to 2", "widgets", "widgets 7 from to")
	for Mode, Text in Expected {
		Same("0 ", Work("typing", Mode, "from", "to", "[2]"))
		Same(Before . Text . ", save", Calls())
		Child.answers["write"] := 0
		Same("1 " . Line("projection failed (failure)"), Work("typing", Mode, "from", "to", "[2]"))
		Same(Before . Text . ", delete stage", Calls())
		Child.answers["write"] := 1, Child.answers["build"] := 0
		Same("1 " . Line("projection failed (failure)"), Work("typing", Mode, "from", "to", "[2]"))
		Same("vault C:\m\ local, load 1, build C:\m\, delete stage", Calls())
		Child.answers["build"] := 7, Child.answers["save"] := (*) => KLPF_Refuse("image")
		Bad := Work("typing", Mode, "from", "to", "[2]")
		Same(1, InStr(Bad, "1 keystats-prefetch-worker: snapshot failed (ValueError at "), Bad)
		Same(Before . Text . ", save", Calls(), "the file already handed over stays")
		Child.answers["save"] := 1
	}
}

Case_Range() {
	Before := "vault C:\m\ local, load 1, build C:\m\", Json := '{"7 from to 2":1,"today_date":"' . FormatTime(, "yyyy-MM-dd") . '"'
	Same("0 ", Work("typing", "range", "from", "to", "[2]"))
	Same(Before . ", write stage~ " . Json . "}, save", Calls())
	Child.answers["refused"] := [1, 2]
	Same("4 " . Line("incomplete read (part/2)"), Work("typing", "range", "from", "to", "[2]"))
	Same(Before . ", write stage~ " . Json . ',"incomplete":true}, drop', Calls())
	Child.answers["write"] := 0
	Same("1 " . Line("range projection failed (failure)"), Work("typing", "range", "from", "to", "[2]"))
	Child.answers["build"] := 0, Calls()
	Same("1 " . Line("range projection failed (failure)"), Work("typing", "range", "from", "to", "[]"))
	Same(Before . ", delete stage", Calls())
}

Case_Dashboards() {
	Same("0 ", Work("apps", "full"))
	Said := Calls()
	Same(1, InStr(Said, 'vault C:\m\ local, load 1, build C:\m\, write stage~ {"n":2,"metrics_manifest":{"front":""}}, save'), Said)
	Same("1 1", (KLRRebuild.observer is KLPFRebuildPublisher) . " " . (KLRRebuild.observer == KLRRebuild.index_observer))
	Same("0 ", Work("apps", "manifest", "", '{"app":1}'))
	Same(1, InStr(Calls(), '"metrics_manifest":{"front":"front.exe"}}') > 0 ? 1 : 0, "the window in front is counted")
	Bad := Work("apps", "full", "", '{"other":1}')
	Same(1, InStr(Bad, "1 keystats-prefetch-worker: projection failed (ValueError at prefetch.ahk:"), Bad)
	Calls()
	Same("0 ", Work("typing", "studio", "", '{"other":1}'), "a private read has no window in front")
	Calls()
	Child.answers["write"] := 0
	Same("1 " . Line("projection failed (the snapshot could not be written atomically)"), Work("apps", "full"))
	Child.answers["write"] := 1, Child.answers["refused"] := [1], Calls()
	Same("4 " . Line("incomplete read (part/1)"), Work("apps", "full"))
	Same(1, InStr(Calls(), ", drop") > 0 ? 1 : 0)
	Child.answers["build"] := 0
	Same("1 " . Line("projection failed (the metrics database could not be built)"), Work("apps", "full"))
}

; The receipt of what the page already holds comes in a file.
Case_Request() {
	Request := Stage . ".request"
	Ask(Text) {
		File := FileOpen(Request, "w", "UTF-8-RAW"), File.Write(Text), File.Close()
		try return Work("typing", "live", Request)
		finally DllCall("DeleteFileW", "Str", Request)
	}
	Same("3 ", Ask('{"old":1}'), "a receipt that proves nothing asks for a full read")
	Same("vault C:\m\ local, load 1, build C:\m\, save", Calls())
	Long := StrReplace(Format("{:65530}", ""), " ", "x")
	Same("3 ", Ask('{"' . Long . '":1}'), "at the limit")
	Bad := Ask('{"' . Long . 'x":1}')
	Same(1, InStr(Bad, "1 keystats-prefetch-worker: projection failed (Error at prefetch.ahk:"), Bad)
	Bad := Work("typing", "live", Request)
	Same(1, InStr(Bad, "1 keystats-prefetch-worker: projection failed (OSError at prefetch.ahk:"), Bad)
}

Case_Diagnostics() {
	Failure := Error("secret")
	Same(Line("read failed (Error at prefetch_worker_body.ahk:" . Failure.Line . ")"), KLPF_WorkerFailureDiagnostic("read", Failure))
	Same(Line("read failed (reason)") . Line("read failed (failure)") . Line("read failed (failure)") . Line("read failed (Map)"),
		KLPF_WorkerFailureDiagnostic("read", "reason") . KLPF_WorkerFailureDiagnostic("read", "") . KLPF_WorkerFailureDiagnostic("read", 5) . KLPF_WorkerFailureDiagnostic("read", Map()))
	Failure.Line := 0
	Same(Line("read failed (Error)"), KLPF_WorkerFailureDiagnostic("read", Failure))
	Failure.Line := 3, Failure.File := ""
	Same(Line("read failed (Error)"), KLPF_WorkerFailureDiagnostic("read", Failure))
}

Child_RunCases(Reset, Case_NoWorker, Case_Refusals, Case_Owner, Case_PrivateReads, Case_Range, Case_Dashboards, Case_Request, Case_Diagnostics)

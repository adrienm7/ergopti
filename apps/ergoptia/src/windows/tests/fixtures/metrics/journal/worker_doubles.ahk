; tests/fixtures/metrics/journal/worker_doubles.ahk

; ==============================================================================
; MODULE: Metrics Worker Doubles
; DESCRIPTION:
; Loads the dashboards' requests and their detached worker in a process where the
; reader, the vault and the files are recorded doubles, and where ending the
; process is an answer.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ..\child_harness.ahk
#Include ../../../../metrics/engine/journal/prefetch.ahk

; What ending the process throws while a case runs; the child itself really ends.
class Worker_End {
	__New(Code) {
		this.Code := Code
	}
}
global Worker_Running := false, Worker_Printed := ""
ExitApp(Code := 0) {
	if Worker_Running
		throw Worker_End(Code)
	DllCall("ExitProcess", "UInt", Code)
}

FileAppend(Text, Path, Encoding := "") {
	global Worker_Printed
	if Worker_Running
		return Worker_Printed .= Text
	File := FileOpen(Path, "a", "UTF-8-RAW"), File.Write(Text), File.Close()
}
; The files are real ones beside the report, recorded as "stage"; the name of a
; scratch file is written "~".
global Worker_Files := A_Args[1] . "."
Short_Path(Path) => RegExReplace(RegExReplace(StrReplace(Path, Worker_Files), "^.*_"), "\.\d+-\d+\.tmp$", "~")
FileDelete(Path) => Called("delete", Short_Path(Path))
FSDelete(Path) => Called("remove", Short_Path(Path))
FSWriteDurable(Path, Text) {
	Answer := Called("write", Short_Path(Path))
	if Answer
		File := FileOpen(Path, "w", "UTF-8-RAW"), File.Write(Text), File.Close()
	return Answer
}
FSUtf8ExactMatches(Path, Text) => Called("check")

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
PLC_LowerMemoryPriority() => Called("memory")
AppFoldersRoot() => "local"
KL_Vault_Init(Folder, Private) => 0
KL_Vault_Load(Quiet) => 0
KLR_BuildDatabase(Folder) => Called("build")
KLR_BuildRangeSplitTodayJson(Db, From, To, Apps, Day) => Called("range") ? "{}" : ""
KLR_BeginPartialRead() => Called("begin")
KLR_EndPartialRead() => Called("end") ? [] : ""
KLR_CacheCommitDeferredSave() => Called("save")
KLR_CacheDropDeferredSave() => Called("drop")
KLR_ProjectionQuery(Db, Sql, Part, Label) => []
KLR_BuildManifestJson(Db, Args*) => "{}"
KL_AppCat_StoreDir() => ""
KL_JsonEncode(Value) => "{}"
KL_JsonDecode(Text) => []
JsonParse(Text) => Map("length", StrLen(Text), "end", SubStr(Text, -3))
LoggerLogsDir() => "logs\"
LoggerAppendBoundedDebug(Path, Line, MaxBytes := 0) => Child.answers["notes"] := Path
DirCreate(Path) => 0
ConfigTransitionNormalizeConfigDir(Folder) => Folder
CryptoSha256(Text) => StrReplace(Format("{:064}", 0), "0", "a")
StaleTempAgeMs() => 60000

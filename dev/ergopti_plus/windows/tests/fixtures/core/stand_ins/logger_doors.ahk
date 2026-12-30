; tests/fixtures/core/stand_ins/logger_doors.ahk

; ==============================================================================
; MODULE: The Logger And Its Stand-Ins
; DESCRIPTION:
; The real logger over stand-ins of the files, of the clock, of the privacy rules
; and of the settings, with what tells its state. Included by the bodies that play
; it.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include references.ahk
#Include story.ahk

global Now := 1000, Today := "2026-01-02", Sizes := Map(), Folders := Map(), _SharedDir := "V:\shared", _ConfigDir := "V:\conf", _LogsDir := "L:\logs\", ConfigurationFile := "c.toml"
Told(Text) => StrReplace(StrReplace(StrReplace(StrReplace(String(Text), Chr(0xFEFF), "^"), "`r`n", "¦"), "`r", "\r"), Chr(0x2191), "(again)")
class LogFile {
	__New(Path) => (this.Path := Path, this.Handle := "h", this.At := Sizes.Get(Path, 0))
	Pos {
		get => this.At
		set => (Story.Say("cut " . this.Path . " to " . Value), this.At := Value)
	}
	Close() => Story.Ask("close", 1, this.Path)
}
FileOpen(Path, Flags, Encoding) => Story.Ask("open", LogFile(Path), Path . "," . Flags . "," . Encoding)
_FSWriteUtf8Bytes(File, Text, WriteFn) => Story.Ask("write", 1, Told(Text) . "," . (HasMethod(WriteFn) ? "own" : WriteFn))
FSFlushPath(Path) => Story.Ask("sync path", 1, Path)
FSFlushFileBuffers(File) => Story.Ask("sync", 1, File.Path)
DllCall(Name, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	; The counter is called by its address.
	if Name is Integer || Name == "QueryPerformanceFrequency" {
		Place := Parts[2], %Place% := Name is Integer ? Now * 10 : 10000
		return 1
	}
	return Name ~= "^Get(Module|Proc)" ? 9 : Story.Ask(Name, 1, Parts[2] . "," . Parts[3])
}
FileExist(Path) => Story.Ask("exists", Sizes.Has(Path) ? "A" : "", Path)
FileGetSize(Path) => Story.Ask("size", Sizes.Get(Path, 0), Path)
FileDelete(Path) => (Sizes.Has(Path) ? Sizes.Delete(Path) : 0, Story.Ask("delete", 1, Path))
FileMove(Path, To, Over) => (Sizes[To] := Sizes[Path], Sizes.Delete(Path), Story.Ask("move", 1, Path . "," . To . "," . Over))
DirExist(Path) => Story.Ask("folder", Folders.Has(Path) ? "D" : "", Path)
DirCreate(Path) => Story.Ask("make", 1, Path)
FormatTime(Stamp := "", Format := "") => Format == "yyyy-MM-dd" ? Today : Stamp . Format
SetTimer(Fn, Period) => Story.Say("timer(" . (Fn is BoundFunc ? "bound" : Fn.Name) . "," . Period . ")")
OnExit(Fn) => Story.Say("on exit " . Fn.Name)
EnvGet(Name) => Story.Ask("env", Name == "BASE" ? "C:\base\" : "C:\Users\me", Name)
WallClockTimestamp() => Today . Format(" 10:{:02}:{:02}:{:03}", Mod(Now // 60000, 60), Mod(Now // 1000, 60), Mod(Now, 1000))
AppDirsWindowsLogsBaseEnv() => "BASE"
AppDirsWindowsLogsRelative() => "app\logs"
AppDirsLogUnifiedPrefix() => "all_"
AppDirsLogErrorsPrefix() => "err_"
AppDirsLogExtension() => ".log"
JsonParse(Text) => Story.Ask("parse", Map("config_name_placeholder", "<name>"), Text)
FSReadStrict(Path) => Story.Ask("read", "text of " . Path, Path)
Redact_Apply(Text, Rules, Context) => Story.Ask("redact", "~" . Text, Told(Text))
Redact_Prepare(Rules, Context) => Story.Ask("prepare", "passes", Context["user"] == A_UserName ? Context["home"] . "," . Context["config_dir"] . "," . Context["case_insensitive"] : "?")
Redact_ApplyPrepared(Text, Passes) => "~" . Text
TimingsGet(Section, Key) => Story.Ask("timing", 3, Section . "." . Key)
ConfigMigrateBoot(Path, Request) => Story.Ask("known", 1, Path . "," . Request)
ConfigTomlReadBootServedSnapshot(Path) => Story.Ask("served", {Cache: Map("level", "warning")}, Path)
ConfigTomlDecodeSnapshot(Text) => Story.Ask("decode", {Cache: Map("level", "ERROR")}, Text)
IniCacheGet(Cache, Section, Key, Default) => (Story.Say("get(" . Section . "." . Key . "," . Default . ")"), Cache.Get("level", Default))
HealthCheck_RecordWarn() => Story.Say("warned")
HealthCheck_RecordError(Line) => Story.Say("erred(" . Told(Line) . ")")
ErrorDialog_OnError(Tag, Msg, Body, Stamp) => Story.Say("dialog(" . Tag . "," . Msg . "," . Body . "," . Stamp . ")")
HotPath_StopStatistics() => Story.Say("statistics stopped")
#Include ..\..\..\..\core\logger\engine\logger.ahk

Purge := _LoggerPurgeOldLogs, Purge.DefineProp("Call", {call: (Self, Folder, Days) => Story.Say("purge(" . Folder . "," . Days . ")")})
Joined(Lines) {
	Text := ""
	for Line in Lines
		Text .= (A_Index > 1 ? "¦" : "") . Told(Line)
	return "[" . Text . "]"
}
; What waits, what is owed and what was counted.
Left() {
	Counts := ""
	for Name in LOGGER_VOLUME_FIELDS
		Counts .= _LOGGER_VOLUME[Name] ? " " . Name . "=" . _LOGGER_VOLUME[Name] : ""
	return " wait " . Joined(_LOGGER_PENDING) . " " . Joined(_LOGGER_PENDING_ERRORS) . (_LOGGER_APPEND_DEBTS.Count ? " debts " . _LOGGER_APPEND_DEBTS.Count : "") . (_LOGGER_APPEND_DEBT_REPAIRS.Count ? " repairs " . _LOGGER_APPEND_DEBT_REPAIRS.Count : "") . (_LOGGER_APPEND_OWNERS.Count ? " owners " . _LOGGER_APPEND_OWNERS.Count : "")
		. (_LOGGER_FLUSH_ACTIVE ? " flushing" : "") . (_LOGGER_FORCE_FLUSH_PENDING ? " to force" : "") . (_LOGGER_DROPPED_LINES ? " dropped " . _LOGGER_DROPPED_LINES : "") . " last " . _LOGGER_LAST_APPEND_FAILURE . Counts
}
Fresh() {
	global _LOGGER_PENDING := [], _LOGGER_PENDING_ERRORS := [], _LOGGER_APPEND_DEBTS := Map(), _LOGGER_APPEND_DEBT_REPAIRS := Map(), _LOGGER_APPEND_OWNERS := Map(), _LOGGER_FLUSH_ACTIVE := false, _LOGGER_FORCE_FLUSH_PENDING := false, _LOGGER_DROPPED_LINES := 0, _LOGGER_LAST_APPEND_FAILURE := "none", _LOGGER_STABLE_DEFERRED := false, _LOGGER_UNSTABLE_PATHS := Map()
	global LOGGER_LOG_PATH := "L:\all_2026-01-02.log", LOGGER_ERRORS_LOG_PATH := "L:\err_2026-01-02.log", _LOGGER_PATH_DATE := "2026-01-02", LOGGER_RETENTION_DAYS := 0, LOGGER_MIN_LEVEL := "DEBUG", LOGGER_PENDING_CAP := 5000, Now := 1000, Today := "2026-01-02", _LogsDir := "L:\logs\"
	global _LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_LEVEL := "", _LOGGER_DEDUP_COUNT := 0, _LastErrTime := 0, _LOGGER_CLOCK_FN := () => Now, _LOGGER_STAMP_FN := 0, _LOGGER_TEST_SINK := 0, LOGGER_RING_BUFFER := [], LOGGER_RING_CURSOR := 0, _LOGGER_FLUSH_TIMER_STARTED := False
	Sizes.Clear(), Folders.Clear(), LoggerResetVolume(), _LoggerRepeatDisable(), _LoggerRefreshFastFlags(), Critical("Off")
	Owner := _LoggerLifecycles(), Owner.Open := Map(), Owner.Closed := []
}
Shown(Value) {
	if Value is Map {
		Text := ""
		for Name, Item in Value
			Text .= (A_Index > 1 ? "," : "") . Name . "=" . Told(Item)
		return "{" . Text . "}"
	}
	return IsObject(Value) ? Type(Value) : Told(Value)
}
Run(Label, Work, Said := 0, Every := false) {
	Before() => (Fresh(), Shown(Work()) . Left())
	Every ? Story.Each(Label, Before, Said) : Story.One(Label, Before, Said)
}

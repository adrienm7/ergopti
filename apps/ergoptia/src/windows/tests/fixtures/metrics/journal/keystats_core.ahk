; tests/fixtures/metrics/journal/keystats_core.ahk

; ==============================================================================
; MODULE: Metrics Core Child
; DESCRIPTION:
; Loads the real journal owner, capture hook, privacy filters, session watchers and
; walker in a child process: the suite's own process holds doubles of that owner.
; What captures, draws or sends is a recorded double, so no hook, timer window or
; network call starts. A body file includes this one, then calls Child_Main.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off

; Read while the sources below load.
global _VendorDir := A_ScriptDir . "\..\..\..\..\vendor"

#Include ../../../../core/fs/adapters/file_system.ahk
#Include ../../../../core/fs/engine/sqlite3.ahk
#Include ../../../../core/crypto/crypto.ahk
#Include ../../../../core/text/engine/json.ahk
#Include ../../../../core/text/engine/utils.ahk
#Include ../../../../core/text/engine/toml/helpers.ahk
#Include ../../../../core/timing/engine/config.ahk
#Include ../../../../core/logger/engine/tick_count.ahk
#Include ../../../../core/events/boot_clock.ahk
#Include ../../../../core/events/timer_scheduler.ahk
#Include ../../../../metrics/engine/walker/walker.ahk
#Include ../../../../metrics/engine/keystats.ahk
#Include ../../../../metrics/engine/privacy/hotstring_family.ahk
#Include ../../../../metrics/engine/filters.ahk
#Include ../../../../metrics/engine/capture/hook.ahk
#Include ../../../../metrics/engine/system/watchers.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

class Child {
	static calls := []
	static answers := Map()
	static logs := []
	static root := ""
	; The time a case sets, "yyyy-MM-dd HH:mm:ss" and milliseconds; "" reads the clock.
	static clock := ""
	; Told each measured step, "label detail", as the capture ends it.
	static step := (*) => 0
}

; Records a call as "name arguments" and answers what the case asked for, 1 by default.
Called(Name, Args*) {
	Text := Name
	for Value in Args
		Text .= " " . (!IsSet(Value) ? "unset" : IsObject(Value) ? Type(Value) : Value)
	Child.calls.Push(Text)
	Answer := Child.answers.Get(Name, 1)
	return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
}

global _ConfigDir := ""

WallClockTimestamp(Separator := ":", CaptureFn := 0) => Child.clock != "" ? Child.clock
	: FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss") . Separator . Format("{:03d}", A_MSec)

LoggerTrace(Tag, Message, Values*) => Child.logs.Push("trace " . Format(Message, Values*))
LoggerDebug(Tag, Message, Values*) => Child.logs.Push("debug " . Format(Message, Values*))
LoggerInfo(Tag, Message, Values*) => Child.logs.Push("info " . Format(Message, Values*))
LoggerStart(Tag, Message, Values*) => Child.logs.Push("start " . Format(Message, Values*))
LoggerSuccess(Tag, Message, Values*) => Child.logs.Push("success " . Format(Message, Values*))
LoggerDone(Tag, Message, Values*) => Child.logs.Push("done " . Format(Message, Values*))
LoggerWarn(Tag, Message, Values*) => Child.logs.Push("warn " . Tag . " " . Format(Message, Values*))
LoggerError(Tag, Message, Values*) => Child.logs.Push("error " . Tag . " " . Format(Message, Values*))

HotPath_Now() => 0
HotPath_LogIfSlow(Label, Started, Detail := "") => (Child.step)(Label, Detail)
HotPath_RecordLatency(Label, Elapsed, Threshold := 0) => Child.calls.Push("latency " . Label . " " . Threshold)
HotPath_TimerSpan(Label, Fn) => (Child.calls.Push("span " . Label), Fn)

Reg_Read(Key, Name, Default := "") => "this computer"
AppFoldersRoot() => Child.root . "\app"
PersonalInfoRedactForLog(Text) => RegExReplace(Text, "s).", "*")
KL_AppCat_Get(App) => "category of " . App
KL_AppCat_StoreDir() => "store"
KL_AppCat_IsInitialized() => Called("categories-ready")
KL_AppCat_Init(Store, Folder) => Called("categories-init", Store)
KL_AppCat_PrepareShutdown() => Called("categories-stop")

KL_Roi_DiscardWord() => Child.calls.Push("roi-discard")
KL_Roi_AdmitWordContext(Snapshot) => Child.calls.Push("roi-context " . Snapshot.process_name)
KL_Roi_OnChar(Text) => Called("roi-char", Text)
KL_Roi_OnKey(Key) => Called("roi-key", Key)
KL_Ergo_OnKeystroke(Args*) => Called("ergo", Args*)
WPMWidget_Push(Args*) => Called("speed", Args*)
WPMWidget_ObserveKey(Args*) => Called("speed-key", Args*)
WPMWidget_ObserveKeyUp(Args*) => Called("speed-up", Args*)

; The held keys a case names in the answer "down".
KS_IsDown(Name) => Child.answers.Get("down", Map()).Has(Name)
KS_AltGrScanCode() => 0x138
KS_AltGrKeyName() => "RAlt"
KS_AltGrAddsFakeLCtrl() => true
KS_LayoutHasAltGr() => true
AltGrKeyIsAltGr() => true

KL_Mouse_Start() => Called("mouse-start")
KL_Mouse_Stop() => Called("mouse-stop")
KL_Sensors_Start() => Called("sensors-start")
KL_Sensors_Stop() => Called("sensors-stop")
KL_Topo_Start() => Called("topology-start")
KL_Topo_Stop() => Called("topology-stop")
KL_AV_Start() => Called("av-start")
KL_AV_Stop() => Called("av-stop")
KL_Net_Start() => Called("network-start")
KL_Net_Stop() => Called("network-stop")
KL_Clip_Start() => Called("clipboard-start")
KL_Clip_Stop() => Called("clipboard-stop")
KL_Roi_Start() => Called("roi-start")
KL_Roi_Stop() => Called("roi-stop")
KLPF_CancelAll() => Called("prefetch-stop")
KLPF_InitializeCleanup() => Called("leftovers")
global LeftCopiesOf := ""
KLPF_ReapLeftCopies(Folder) {
	global LeftCopiesOf := Folder
	if Child.answers.Has("left-copies")
		throw Error(Child.answers["left-copies"])
}
_KLPF_DropLeftWrites(Path) => true
KLPF_DeletePrivateStage(Path, DeleteFn) => DeleteFn.Call(Path)

KLWV_NotifyIngest(Args*) => Called("notify", Args*)
KLWV_RecordCommittedIngest(Args*) => Called("committed", Args*)
KLWV_WarmOnIngestCommitted(Args*) => Called("warm", Args*)
class KLWV {
	static windows := Map()
}

class HookDispatcherConst {
	static EVT_KB_CHAR := "char"
	static EVT_KB_DOWN := "down"
	static EVT_KB_UP := "up"
}
class HookDispatcher {
	static Register(Event, Fn, Name := "") => Called("register", Event, Name)
	static Unregister(Event, Fn) => Called("unregister", Event)
}





; ==========================
; ==========================
; ======= 2/ Helpers =======
; ==========================
; ==========================

Same(Expected, Actual, Label := "") {
	ChildLimit.Step()
	if !(String(Expected) == String(Actual))
		throw Error((Label == "" ? "" : Label . ": ") . "expected <" . Expected . ">, got <" . Actual . ">", -1)
}

; The recorded calls since the last look, in order.
Calls(Only := "") {
	Text := ""
	for Line in Child.calls
		if Only == "" || InStr(Line, Only) == 1
			Text .= (Text == "" ? "" : ", ") . Line
	Child.calls := []
	return Text
}

; How many logged lines hold a text, since the last look.
Logged(Text) {
	Count := 0
	for Line in Child.logs
		Count += InStr(Line, Text, true) ? 1 : 0
	Child.logs := []
	return Count
}

; Makes this window the focused one, with every filter off.
Focus(App, Title := "", ClassName := "Window") {
	MetricsFocusCache.generation += 1
	MetricsFocusCache.state := {valid: true, last_at: A_TickCount, hwnd: 7, process_name: App, title: Title,
		class: ClassName, failure_reason: "", timed_out: false}
}

; Puts every field of the owners back to what it was when the child started.
global _ChildFields := Map()
_Child_Owners() => [Keystats, KLHook, KLWatch, KLPasswordCache, MetricsFocusCache, MetricsFilters,
	KLMigration, KLBackup, KLVaultKeeper, KLW]
_Child_Remember() {
	for Index, Owner in _Child_Owners() {
		Fields := Map()
		for Name in Owner.OwnProps()
			if Owner.GetOwnPropDesc(Name).HasOwnProp("Value") && Name != "Prototype" && Name != "__Init"
				Fields[Name] := Owner.%Name%
		_ChildFields[Index] := Fields
	}
}
_Child_Restore() {
	for Index, Owner in _Child_Owners() {
		Added := []
		for Name in Owner.OwnProps()
			if Name != "Prototype" && Name != "__Init" && Owner.GetOwnPropDesc(Name).HasOwnProp("Value")
				&& !_ChildFields[Index].Has(Name)
				Added.Push(Name)
		for Name in Added
			Owner.DeleteProp(Name)
		for Name, Value in _ChildFields[Index]
			Owner.%Name% := Value is Array ? Value.Clone() : Value is Map ? Value.Clone() : Value
	}
}

; An open journal in a folder of its own, no key typed yet.
_Child_Open(Name) {
	_Child_Restore()
	Child.calls := [], Child.logs := [], Child.answers := Map(), Child.clock := "", Child.step := (*) => 0
	Child.root := A_Args[1] . "-" . Name
	DirCreate(Child.root . "\app")
	Keystats.initialized := true
	Keystats.lifecycle_generation := 5
	Keystats.device_id := "0123456789abcdef"
	Keystats._device_id_lit := "'0123456789abcdef'"
	Keystats.today_log_path := Child.root . "\today.log"
	Keystats.state_json_path := Child.root . "\state.json"
	Keystats.data_sql_path := Child.root . "\data.sql"
	Keystats.today_log_date := KL_Today()
	Keystats.next_event_id := 100
	MetricsFilters.private_browsing := false, MetricsFilters.secure_field := false, MetricsFilters.system_auth := false
	MetricsFilters.disabled_apps := Map()
	Keystats.session_app := "editor.exe", Keystats.session_title := "Letter"
	Focus("editor.exe", "Letter")
}

; What the journal does by itself some seconds after it opened is asked for by the case
; that looks at it. In a child slowed down enough it came during another case, and called
; what that child does not load.
global KL_MIG_BOOT_DELAY_MS := 86400000

; An error of a timer, or outside a case, is said and ends the child: AutoHotkey would
; open a window, which nobody closes and under which no timer runs.
Child_Unhandled(Failure, *) {
	static UNHANDLED := 4
	FileAppend("FAIL unhandled: " . (Failure is Error ? Failure.Message . " " . Failure.Extra . " [" . RegExReplace(Failure.File, ".*\\") . ":"
		. Failure.Line . "]" : String(Failure)) . "`n", A_Args[1], "UTF-8-RAW")
	ExitApp(UNHANDLED)
}
OnError(Child_Unhandled)

; Runs every case and writes one line for each to the file named on the command line.
Child_Main(Bodies) {
	TimingsLoadShared(A_ScriptDir . "\..\..\..\..\..\common")
	_Child_Remember()
	for Body in Bodies {
		_Child_Open(Body.Name)
		Result := "pass " . Body.Name
		try Body.Call()
		catch Any as Failure
			Result := "FAIL " . Body.Name . ": " . (Failure is Error ? Failure.Message . " [" . RegExReplace(Failure.File, ".*\\") . ":"
				. Failure.Line . "]" : "") . " | last log: " . (Child.logs.Length ? Child.logs[-1] : "none")
		if Keystats.HasOwnProp("_today_fh") && IsObject(Keystats._today_fh)
			Keystats._today_fh.Close()
		try DirDelete(Child.root, true)
		FileAppend(Result . "`n", A_Args[1], "UTF-8-RAW")
		ChildLimit.Step()
	}
	FileAppend("end`n", A_Args[1], "UTF-8-RAW")
}

; Ends a child that a change made endless: one that got through no check in STILL_MS of
; the time it had. That time is what it computed, and what it let pass while a core was
; free. The clock alone counts what the other programs took as well: where every core had
; other work, the two children that write whole histories were ended while they advanced.
class ChildLimit {
	static STILL_MS := 30000
	static LOOK_MS := 1000
	static had := 0
	static seen := {wall: 0, own: 0, free: 0}
	; Both are stood in for by the case that reads this clock.
	static read := ChildLimit_Read
	static end := () => ExitApp(3)

	; The system's own timer: a body may stand in for SetTimer.
	static Start() {
		this.seen := (this.read)()
		DllCall("SetTimer", "Ptr", 0, "Ptr", 0, "UInt", this.LOOK_MS, "Ptr", CallbackCreate((*) => ChildLimit.Look(), , 4))
	}
	static Step() => this.had := 0
	static Look() {
		Now := (this.read)(), Then := this.seen, this.seen := Now
		this.had += Min(Now.wall - Then.wall, Now.own - Then.own + Now.free - Then.free)
		if this.had >= this.STILL_MS
			(this.end)()
	}
}

; @returns {Object} Milliseconds: the clock, what this process computed, and what the
;   cores together were left without work.
ChildLimit_Read() {
	static TICKS_PER_MS := 10000
	if !DllCall("GetProcessTimes", "Ptr", DllCall("GetCurrentProcess", "Ptr"), "Int64*", &Born := 0, "Int64*", &Gone := 0,
		"Int64*", &Kernel := 0, "Int64*", &User := 0)
		throw OSError()
	if !DllCall("GetSystemTimes", "Int64*", &Free := 0, "Ptr", 0, "Ptr", 0)
		throw OSError()
	return {wall: DllCall("GetTickCount64", "Int64"), own: (Kernel + User) / TICKS_PER_MS, free: Free / TICKS_PER_MS}
}
ChildLimit.Start()

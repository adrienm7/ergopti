; tests/fixtures/metrics/private/filters_doubles.ahk

; ==============================================================================
; MODULE: Privacy Filter Doubles
; DESCRIPTION:
; Loads the privacy filters of the metrics with a configuration, a front window, a
; password detector and system events that are recorded doubles.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../child_watch.ahk
#Include ../../../../core/logger/engine/tick_count.ahk
#Include ../../../../metrics/engine/filters.ahk

global WI_FOCUS_TITLE_TIMEOUT_MS := 3

ManifestFindEntryByPath(Path) => Child.answers.Get("manifest", Map()).Get(Path, false)
CS_Load() => Called("load")
CS_Save(Args*) => Called("save", Args*)
AppPicker_ClaimReceipt(Receipt, List) => Called("claim", Receipt["name"], List.Length)
AppPicker_BeginDurableSave(Receipt) => Called("durable", Receipt["name"])
AppPicker_AdvanceOwner(Name) => Called("advance", Name)
KL_IsFocusedFieldPassword() => Called("password")

; Publishes the plan as the configuration does once it is written.
CS_SaveBuilt(Context, BuildFn, WriterFn := 0, NotifyFn := 0) {
	Plan := BuildFn.Call()
	if !IsObject(Plan) {
		Called("save", Context, "no plan", Plan)
		return false
	}
	Update := Plan.updates[1], Value := Update.Value
	Called("save", Context, Plan.updates.Length, Update.Section . "." . Update.Key, Value is Array ? Joined(Value) : Value, WriterFn, NotifyFn)
	Answer := Child.answers.Get("saved", 1)
	if Answer == 1 {
		Plan.publish.Call()
		if Plan.HasOwnProp("durable_outcome")
			Plan.durable_outcome["seen"] := true
	}
	return Answer
}

WIGetForegroundHwnd() => Child.answers.Get("front", 80)
WIReadWindowTitle(Hwnd) => Called("title", Hwnd)
WICaptureBoundedFocusSnapshot(TimeoutMs) => Called("capture", TimeoutMs)
WIInstallEventHook(Event, Callback) => Called("hook", Event, Callback)
WIRemoveEventHook(Hook) => Called("unhook", Hook)
_WIResetFocusProcessCache() => Called("forget")
CallbackCreate(Callback, Options := "", Count := 0) => Called("callback", Callback, Options, Count)
CallbackFree(Pointer) => Called("free", Pointer)
TimerSetCallback(Callback, Period) => Called("timer", Period)
TimerArmOneShotMs(Callback, DelayMs) => Called("once", Callback, DelayMs)
HotPath_Now() => 44
HotPath_LogIfSlow(Name, Start, Detail) => Called("timed", Name, Start, Detail)
HotPath_NoteWinEvent() => Called("event")
PerfCount(Name) => Called("count", Name)

LoggerTrace(Tag, Message, Values*) => Child_Log("trace", Tag, Message, Values*)

Refuse(*) {
	throw Error("it broke")
}

Joined(List) {
	Text := ""
	for Item in List
		Text .= (A_Index > 1 ? "+" : "") . Item
	return "[" . Text . "]"
}

; A complete answer of the system about the front window.
Front(Process := "app.exe", Title := "Title", Cls := "Class", Hwnd := 80) {
	return {ok: true, hwnd: Hwnd, process_name: Process, title: Title, class: Cls}
}

; The published window: "valid at hwnd process title class reason late".
Shown(S := MetricsFocusCache.state) {
	return S.valid . " " . S.last_at . " " . S.hwnd . " " . S.process_name . " " . S.title . " " . S.class . " " . S.failure_reason . " " . S.timed_out
}

Epochs() => MetricsFocusCache.generation . " " . MetricsFocusCache.refresh_generation . " " . MetricsFocusCache.lifecycle_generation

Reset() {
	C := MetricsFocusCache, F := MetricsFilters
	C.state := _MF_NormalizeFocusProbe(Front(), 1000)
	C.generation := 10, C.refresh_generation := 20, C.lifecycle_generation := 30, C.running := false, C.timer_fn := 0
	C.hooks := [], C.event_callback := 0, C.event_mode := false, C.event_refresh_pending := false
	C.title_checked_at := 0, C.title_read_fn := 0
	F.private_browsing := true, F.secure_field := true, F.system_auth := true, F.never_clear := false, F.disabled_apps := Map()
	Child.answers["password"] := false
}

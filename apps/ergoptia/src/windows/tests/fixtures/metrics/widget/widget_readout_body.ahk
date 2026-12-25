; tests/fixtures/metrics/widget/widget_readout_body.ahk

; ==============================================================================
; MODULE: Notification-Area Readout Child
; DESCRIPTION:
; Runs tray_readout.ahk with a native worker, timers and a configuration that are
; recorded doubles: no icon reaches the notification area.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../_generated/config_keys.ahk
#Include ../../../../metrics/ui/wpm/tray_readout.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

global NOTIFY_ICON_WORKER_OK := 1
global NOTIFY_ICON_WORKER_ALREADY_STARTED := -3
global NOTIFY_ICON_WORKER_STOP_TIMED_OUT := -5

class WPMWidgetConst {
	static MENUBAR_TICK_MS := 250
	static MENUBAR_NEUTRAL_BG := "333344"
	static MENUBAR_ALPHA := 0.5
	static MENUBAR_TEXT := "FFFFFF"
	static ICON_FONT_RATIO := 0.8
	static ICON_DIGIT_GAP_RATIO := 0.125
	static ICON_INSET_RATIO := 0.05
	static ICON_RADIUS_RATIO := 0.2
	static ICON_MIN_WIDTH_SCALE := 0.75
}

class MetricsShortcuts {
	static enabled := true
}

class Worker {
	static failures := 0
	static lastOsError := 5
}

t(Key) => "[" . Key . "]"
IniCacheGet(Cache, Section, Key) => Section . "." . Key
_WPMWidget_ConfigBoolean(Raw, Key) => (Called("boolean", Raw, Key), Child.answers[Key])
TimingsGet(Section, Key) => Section == "ui" && Key == "wpm_tray_readout_stop_timeout_ms" ? 800 : 0
TimerEvery(Seconds, Callback) => Called("every", Seconds, Callback)
TimerCancel(Id) => Called("cancel", Id)
HotPath_TimerSpan(Name, Callback) => (Called("span", Name), Callback)
OnMessage(Message, Callback, Count := 1) => Called("listen", Message, Callback, Count)
SysGet(Index) => Child.answers.Get("side", Index == 49 ? 20 : 0)

_WPMWidget_SaveBuilt(BuildFn, Operation, WriterFn := 0, NotifyFn := 0) {
	Plan := BuildFn.Call(), Update := Plan.updates[1]
	Called("save", Operation, Plan.updates.Length, Update.Section . "." . Update.Key, Update.Value, WriterFn, NotifyFn, A_IsCritical)
	if !Child.answers.Get("saved", true)
		return false
	Plan.publish.Call()
	return true
}

NotifyIcon_TaskbarCreatedMessage() => Called("taskbar")
NotifyIcon_WorkerStart(Hwnd, Id) => Called("start", Hwnd == A_ScriptHwnd, Id)
NotifyIcon_WorkerShow(HIcon, Tip) => Called("show", HIcon, Tip)
NotifyIcon_WorkerHide() => Called("hide")
NotifyIcon_WorkerReset() => Called("reset")
NotifyIcon_WorkerStop(TimeoutMs) => Called("stop", TimeoutMs)
NotifyIcon_WorkerStats() => Worker
NotifyIcon_DestroyIcon(HIcon) => Called("destroy", HIcon)
NotifyIcon_PaintNumber(Args*) => Called("paint", Args*)
WPMWidget_EnsureGdip() => Called("gdip")
_WPMWidget_Argb(Hex, Alpha) => Hex . "@" . Format("{:g}", Alpha)
WPMWidget_HexToRgbInt(Hex) => "#" . Hex
WPMWidget_Calc() => Map("wpm", Child.answers.Get("wpm", 0))
WPMWidget_ActiveSources() => Map("has_hs", Child.answers.Get("hs", 0), "has_ai", Child.answers.Get("ai", 0), "has_ac", Child.answers.Get("ac", 0))
_WPMWidget_TooltipUp() => Child.answers.Get("tooltip", false)
WPMWidget_ResolveBgColor(Idle, Hs, Ai, Ac, Colours) => "source" . Idle . Hs . Ai . Ac . Colours

Reset() {
	WPMTrayReadout.running := false, WPMTrayReadout.use_colors := false, WPMTrayReadout._timer := 0, WPMTrayReadout._worker := false
	WPMTrayReadout._shown := false, WPMTrayReadout._last_key := "", WPMTrayReadout._failures := 0, WPMTrayReadout._taskbar_message := 0
	WPMWidgetConst.MENUBAR_TICK_MS := 250, MetricsShortcuts.enabled := true, Worker.failures := 0
}





; ==============================
; ==============================
; ======= 2/ Preferences =======
; ==============================
; ==============================

Case_Load() {
	Child.answers["wpm_menubar_visible"] := true, Child.answers["wpm_menubar_colors"] := false
	WPMTrayReadout_LoadConfig(Map())
	Same("1 0", WPMTrayReadout.running . " " . WPMTrayReadout.use_colors)
	Same("boolean metrics.wpm_menubar_visible wpm_menubar_visible, boolean metrics.wpm_menubar_colors wpm_menubar_colors", Calls())
	Same("done WPMTrayReadout Config loaded — visible=1, colors=0.", Logs())
}

Case_Toggle() {
	WPMTrayReadout._timer := 9
	Same(true, WPMTrayReadout_Toggle("writer", "notify"))
	Same("save notification-area readout visibility 1 metrics.wpm_menubar_visible 1 writer notify 0", Calls())
	Same(true, WPMTrayReadout.running)
	KeepsCritical(() => WPMTrayReadout_Toggle("writer", "notify"))
	Same("save notification-area readout visibility 1 metrics.wpm_menubar_visible 0 writer notify 0, cancel 9, "
		. "save notification-area readout visibility 1 metrics.wpm_menubar_visible 1 writer notify 0", StrSplit(Calls(), ", taskbar")[1])
	Child.answers["saved"] := false, WPMTrayReadout._timer := 9
	Same(false, WPMTrayReadout_Toggle())
	Same("save notification-area readout visibility 1 metrics.wpm_menubar_visible 0 0 0 0", Calls(), "a refused choice stops nothing")
	Child.answers["saved"] := true
	WPMTrayReadout._last_key := "72"
	Same(true, WPMTrayReadout_ToggleColors("writer", "notify"))
	Same("1  save notification-area readout colours 1 metrics.wpm_menubar_colors 1 writer notify 0",
		WPMTrayReadout.use_colors . " " . WPMTrayReadout._last_key . " " . Calls(), "the next tick paints the new colour")
	KeepsCritical(() => WPMTrayReadout_ToggleColors())
	Same("save notification-area readout colours 1 metrics.wpm_menubar_colors 0 0 0 0, "
		. "save notification-area readout colours 1 metrics.wpm_menubar_colors 1 0 0 0", Calls())
	Child.answers["saved"] := false
	Same(false, WPMTrayReadout_ToggleColors())
	Same(true, WPMTrayReadout.use_colors)
}





; ============================
; ============================
; ======= 3/ Lifecycle =======
; ============================
; ============================

Case_Start() {
	Child.answers["taskbar"] := 777, Child.answers["every"] := 55, Worker.failures := 4
	Same(true, WPMTrayReadout_Start())
	Same("taskbar, listen 777 _WPMTrayReadout_OnTaskbarCreated 1, start 1 17744, span WPM.TrayReadout, every 0.25 WPMTrayReadout_Tick", Calls())
	Same("55 777 1 4", WPMTrayReadout._timer . " " . WPMTrayReadout._taskbar_message . " " . WPMTrayReadout._worker . " "
		. WPMTrayReadout._failures)
	Same("info WPMTrayReadout WPM notification-area readout started.", Logs())
	Same(true, WPMTrayReadout_Start())
	Same("", Calls() . Logs())
	WPMTrayReadout._timer := 0
	Same(true, WPMTrayReadout_Start())
	Same("span WPM.TrayReadout, every 0.25 WPMTrayReadout_Tick", Calls(), "what is there is not started twice")
}

Case_StartRefused() {
	for TickMs in [0, -1] {
		WPMWidgetConst.MENUBAR_TICK_MS := TickMs
		Same(false, WPMTrayReadout_Start())
		Same("error WPMTrayReadout The WPM canon was not loaded — the notification-area readout stays off.", Logs())
	}
	Same("", Calls())
	WPMWidgetConst.MENUBAR_TICK_MS := 1
	Child.answers["taskbar"] := 0
	Same(true, WPMTrayReadout_Start())
	Same("warn WPMTrayReadout TaskbarCreated could not be registered; an Explorer restart drops the readout until the next toggle., "
		. "info WPMTrayReadout WPM notification-area readout started.", Logs())
	Same("taskbar, start 1 17744, span WPM.TrayReadout, every 0.001 WPMTrayReadout_Tick", Calls())
	WPMTrayReadout._timer := 0, WPMTrayReadout._worker := false, Child.answers["start"] := -1
	Same(false, WPMTrayReadout_Start())
	Unheard := "warn WPMTrayReadout TaskbarCreated could not be registered; an Explorer restart drops the readout until the next toggle., "
	Same("0 0", WPMTrayReadout._timer . " " . WPMTrayReadout._worker)
	Same(Unheard . "error WPMTrayReadout The readout worker refused to start (status -1).", Logs())
	Child.answers["start"] := Refuse
	Calls()
	Same(false, WPMTrayReadout_Start())
	Same(Unheard . "error WPMTrayReadout The readout worker could not start: it broke.", Logs())
}

Refuse(*) {
	throw Error("it broke")
}

; A stop that timed out may still hold the worker.
Case_StartAgain() {
	Starts := 0
	Child.answers["start"] := (*) => ++Starts == 1 ? -3 : 1
	Same(true, _WPMTrayReadout_StartWorker())
	Same("start 1 17744, stop 800, start 1 17744", Calls())
	WPMTrayReadout._worker := false, Starts := 0, Child.answers["stop"] := -5
	Same(false, _WPMTrayReadout_StartWorker())
	Same("start 1 17744, stop 800", Calls())
	Same("error WPMTrayReadout The readout worker refused to start (status -3).", Logs())
}

Case_Boot() {
	WPMTrayReadout_BootStart()
	Same("", Calls())
	WPMTrayReadout.running := true
	WPMTrayReadout_BootStart()
	Same(true, WPMTrayReadout._worker)
}

Case_Stop() {
	Same(true, WPMTrayReadout_Stop())
	Same("info WPMTrayReadout WPM notification-area readout stopped.", Calls() . Logs())
	Run() {
		WPMTrayReadout._timer := 9, WPMTrayReadout._worker := true, WPMTrayReadout._shown := true, WPMTrayReadout._last_key := "72"
		Answer := WPMTrayReadout_Stop()
		return Answer . " " . WPMTrayReadout._timer . WPMTrayReadout._worker . WPMTrayReadout._shown . WPMTrayReadout._last_key . " " . Calls()
	}
	Same("1 000 cancel 9, stop 800", Run())
	Logs()
	Child.answers["stop"] := -5
	Same("1 000 cancel 9, stop 800", Run(), "the worker removes the icon once Explorer answers")
	Same("warn WPMTrayReadout Explorer did not answer within 800 ms; the readout icon goes once it does., "
		. "info WPMTrayReadout WPM notification-area readout stopped.", Logs())
	Child.answers["stop"] := -1
	Same("0 01172 cancel 9, stop 800", Run())
	Same("error WPMTrayReadout The readout worker refused to stop (status -1).", Logs())
	Child.answers["cancel"] := false
	Same("0 91172 cancel 9", Run())
	Same("error WPMTrayReadout The readout refresh could not be cancelled.", Logs())
}

Case_Shutdown() {
	Same(true, WPMTrayReadout_Shutdown())
	Same("", Calls())
	WPMTrayReadout._taskbar_message := 777, WPMTrayReadout._worker := true
	Same(true, WPMTrayReadout_Shutdown())
	Same("listen 777 _WPMTrayReadout_OnTaskbarCreated 0, stop 800 0", Calls() . " " . WPMTrayReadout._taskbar_message)
}

Case_Pause() {
	Same(true, WPMTrayReadout_HideForPause())
	Same("", Calls())
	WPMTrayReadout._shown := true, WPMTrayReadout._last_key := "72", Child.answers["hide"] := false
	Same(false, WPMTrayReadout_HideForPause())
	Same("1 72 hide", WPMTrayReadout._shown . " " . WPMTrayReadout._last_key . " " . Calls())
	Child.answers["hide"] := true
	Same(true, WPMTrayReadout_HideForPause())
	Same("0 ", WPMTrayReadout._shown . " " . WPMTrayReadout._last_key)
}

Case_Explorer() {
	_WPMTrayReadout_OnTaskbarCreated(1, 2, 3, 4)
	Same("", Calls() . Logs())
	WPMTrayReadout._worker := true, WPMTrayReadout._shown := true, WPMTrayReadout._last_key := "72"
	_WPMTrayReadout_OnTaskbarCreated(1, 2, 3, 4)
	Same("reset 0 ", Calls() . " " . WPMTrayReadout._shown . " " . WPMTrayReadout._last_key . Logs())
	Child.answers["reset"] := false, WPMTrayReadout._shown := true
	_WPMTrayReadout_OnTaskbarCreated()
	Same("0 error WPMTrayReadout The readout worker refused the Explorer restart.", WPMTrayReadout._shown . " " . Logs())
}





; =========================
; =========================
; ======= 4/ Frames =======
; =========================
; =========================

; The frame as "visible number fill alpha", after these answers.
Frame(Answers*) {
	for Name in ["wpm", "hs", "ai", "ac", "tooltip"]
		Child.answers[Name] := 0
	loop Answers.Length // 2
		Child.answers[Answers[A_Index * 2 - 1]] := Answers[A_Index * 2]
	Result := WPMTrayReadout_Frame()
	return (Result["visible"] ? 1 : 0) . " " . Result["number"] . " " . Result["fill"] . " " . Format("{:g}", Result["alpha"])
}

Case_Frame() {
	Same("0 0 333344 1", Frame())
	Same("1 1 333344 1", Frame("wpm", 1))
	Same("1 0 333344 1", Frame("tooltip", true))
	for Name in ["hs", "ai", "ac"]
		Same("1 0 333344 1", Frame(Name, 1), Name)
	WPMTrayReadout.use_colors := true
	Same("1 72 333344 1", Frame("wpm", 72))
	for Name, Fill in Map("hs", "source01001", "ai", "source00101", "ac", "source00011")
		Same("1 72 " . Fill . " 0.5", Frame("wpm", 72, Name, 1))
	Same("String", Type(WPMTrayReadout_Frame()["number"]))
}

Case_Tick() {
	Child.answers["wpm"] := 72, Child.answers["paint"] := 99
	WPMTrayReadout_Tick()
	WPMTrayReadout.running := true
	WPMTrayReadout_Tick()
	WPMTrayReadout.running := false, WPMTrayReadout._worker := true
	WPMTrayReadout_Tick()
	Same("", Calls(), "off, or without its worker, it does nothing")
	WPMTrayReadout.running := true
	WPMTrayReadout_Tick()
	Shown := "gdip, paint 20 72 333344@1 #FFFFFF 16 2 1 4 0.75, show 99 72 [menu.metrics.wpm_unit]"
	Same(Shown, Calls())
	Same("1 72|333344|1", WPMTrayReadout._shown . " " . WPMTrayReadout._last_key)
	WPMTrayReadout_Tick()
	Same("", Calls(), "the same frame is not painted again")
	WPMTrayReadout._shown := false
	WPMTrayReadout_Tick()
	Same(Shown, Calls(), "but one that was hidden is")
	WPMTrayReadout.use_colors := true, Child.answers["ai"] := 1
	WPMTrayReadout_Tick()
	Same("72|source00101|0.5", WPMTrayReadout._last_key)
	Same("", Logs())
}

Case_TickHides() {
	WPMTrayReadout.running := true, WPMTrayReadout._worker := true, Child.answers["wpm"] := 72
	Show() => (WPMTrayReadout._shown := true, WPMTrayReadout._last_key := "72")
	State() => Calls() . " " . WPMTrayReadout._shown . " " . WPMTrayReadout._last_key
	Show()
	Suspended(WPMTrayReadout_Tick)
	Same("hide 0 ", State())
	Show()
	MetricsShortcuts.enabled := false
	WPMTrayReadout_Tick()
	Same("hide 0 ", State())
	MetricsShortcuts.enabled := true, Child.answers["wpm"] := 0
	Show()
	Child.answers["hide"] := false
	WPMTrayReadout_Tick()
	Same("hide 1 72", State(), "a refused hide is asked again")
	Child.answers["hide"] := true
	WPMTrayReadout_Tick()
	Same("hide 0 ", State())
	WPMTrayReadout._last_key := "72"
	WPMTrayReadout_Tick()
	Same(" 0 ", State())
}

Case_TickRefused() {
	WPMTrayReadout.running := true, WPMTrayReadout._worker := true, Child.answers["wpm"] := 72, Child.answers["paint"] := 99
	WPMTrayReadout_Tick()
	Calls()
	Worker.failures := 3
	WPMTrayReadout_Tick()
	Same("warn WPMTrayReadout Explorer refused 3 readout update(s) (Win32 5); repainting. 3", Logs() . " " . WPMTrayReadout._failures)
	Same(true, InStr(Calls(), "show 99") > 0, "what Explorer refused is painted again")
	WPMTrayReadout_Tick()
	Same("", Calls() . Logs())
	Fails(Name, Answer, Expected, Log) {
		WPMTrayReadout._shown := false, WPMTrayReadout._last_key := "", Child.answers[Name] := Answer
		WPMTrayReadout_Tick()
		Same(Expected, StrReplace(Calls(), "paint 20 72 333344@1 #FFFFFF 16 2 1 4 0.75", "paint"))
		Same(Log, Logs())
		Same("0 ", WPMTrayReadout._shown . " " . WPMTrayReadout._last_key, Name)
	}
	Fails("gdip", false, "gdip", "")
	Child.answers["gdip"] := true
	Fails("show", false, "gdip, paint, show 99 72 [menu.metrics.wpm_unit], destroy 99",
		"error WPMTrayReadout The readout worker is not running; the frame is dropped.")
	Fails("destroy", false, "gdip, paint, show 99 72 [menu.metrics.wpm_unit], destroy 99",
		"error WPMTrayReadout The readout worker is not running; the frame is dropped., "
		. "warn WPMTrayReadout The dropped readout icon handle could not be released.")
	Fails("paint", Refuse, "gdip, paint", "error WPMTrayReadout The readout icon could not be painted: it broke.")
}

Child_RunCases(Reset, Case_Load, Case_Toggle, Case_Start, Case_StartRefused, Case_StartAgain, Case_Boot, Case_Stop, Case_Shutdown,
	Case_Pause, Case_Explorer, Case_Frame, Case_Tick, Case_TickHides, Case_TickRefused)

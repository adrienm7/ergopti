; metrics/ui/wpm/tray_readout.ahk

; ==============================================================================
; MODULE: WPM Notification-Area Readout (Windows)
; DESCRIPTION:
; The live typing speed in the notification area, beside the Ergopti+ icon:
; the Windows counterpart of the macOS menu bar readout and of
; linux/metrics/ui/wpm/tray_readout.lua. A second notification icon appears while the
; user types, shows the number on the source's colour, and hides when typing
; stops.
;
; FEATURES & RATIONALE:
; 1. An icon, not a label: the Windows notification area shows icons only, so
;    the number is painted into the icon, as on Linux.
; 2. The same decisions as the other two drivers, from the same canon
;    (_shared/metrics/data/wpm_widget/constants.toml [menubar]): shown while the
;    speed is above zero, a preview is up or a source still colours it; the
;    source colour at the canon's background_alpha, the neutral fill otherwise.
; 3. One icon, added once and then hidden or shown, so it keeps its place.
;    Explorer forgets it when it restarts; "TaskbarCreated" re-adds it.
; 4. The keystrokes are the floating widget's ring (display.ahk), which
;    fills while either readout is on; the readout adds no keyboard hook.
; 5. Windows decides whether a new icon sits in the visible area or in the
;    overflow; the user pins it from Settings > Personalisation > Taskbar.
; 6. Off the input path: Explorer can take a second to answer, so the native
;    worker (tray/adapters/notify_icon.ahk) makes every shell call and keeps
;    only the newest frame; a tick paints and hands over, never waits.
; ==============================================================================

#Requires AutoHotkey v2.0






; ===============================
; ===============================
; ======= 1/ Module state =======
; ===============================
; ===============================

class WPMTrayReadout {
	; The icon's id beside the script window; AutoHotkey's own icon is 1028.
	; Its geometry is the canon's [menubar] icon_* ratios of the shell's
	; small-icon side, which Windows scales with the DPI.
	static ICON_ID := 0x4550

	; The user's choices. Placeholders only: WPMTrayReadout_LoadConfig()
	; replaces them at boot with the configured value or the manifest default.
	static running := false
	static use_colors := false

	; How long stopping waits for Explorer to delete the icon.
	static STOP_TIMEOUT_MS := 1000

	; Native presentation. The worker owns the published icon handle and
	; whether Explorer has the icon; _shown is the last request handed to it.
	static _timer := 0
	static _worker := false
	static _shown := false
	static _last_key := ""
	static _failures := 0
	static _taskbar_message := 0
}





; ================================
; ================================
; ======= 2/ Configuration =======
; ================================
; ================================

; Reads the two [metrics] readout booleans. An absent key takes its manifest
; default, through the same reader as the floating widget's booleans.
; @param Cache {Map} The boot configuration cache.
WPMTrayReadout_LoadConfig(Cache) {
	WPMTrayReadout.running := _WPMWidget_ConfigBoolean(
		IniCacheGet(Cache, "metrics", ConfigLeaf.WPM_MENUBAR_VISIBLE), ConfigLeaf.WPM_MENUBAR_VISIBLE)
	WPMTrayReadout.use_colors := _WPMWidget_ConfigBoolean(
		IniCacheGet(Cache, "metrics", ConfigLeaf.WPM_MENUBAR_COLORS), ConfigLeaf.WPM_MENUBAR_COLORS)
	LoggerDone("WPMTrayReadout", "Config loaded — visible={1}, colors={2}.",
		WPMTrayReadout.running, WPMTrayReadout.use_colors)
}

_WPMTrayReadout_PublishVisible(Target) {
	WPMTrayReadout.running := Target
}

_WPMTrayReadout_PublishColors(Target) {
	WPMTrayReadout.use_colors := Target
	WPMTrayReadout._last_key := ""
}

_WPMTrayReadout_BuildToggle(Key, Current, PublishFn) {
	Target := !Current
	return { updates: [{ Section: "metrics", Key: Key, Value: Target }], publish: PublishFn.Bind(Target) }
}

; The Metrics menu row « WPM in menu bar »: persists the flipped choice, then
; starts or stops the icon.
; @param WriterFn, NotifyFn {Func|0} Configuration gateway seams.
; @returns {Boolean} True once the choice is durable and applied.
WPMTrayReadout_Toggle(WriterFn := 0, NotifyFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return WPMTrayReadout_Toggle(WriterFn, NotifyFn)
		finally Critical(InheritedCritical)
	}
	BuildFn := () => _WPMTrayReadout_BuildToggle(ConfigLeaf.WPM_MENUBAR_VISIBLE,
		WPMTrayReadout.running, _WPMTrayReadout_PublishVisible)
	if !_WPMWidget_SaveBuilt(BuildFn, "notification-area readout visibility", WriterFn, NotifyFn)
		return false
	return WPMTrayReadout.running ? WPMTrayReadout_Start() : WPMTrayReadout_Stop()
}

; The Metrics menu row « Colour by input source » under the readout.
; @returns {Boolean} True once the choice is durable.
WPMTrayReadout_ToggleColors(WriterFn := 0, NotifyFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return WPMTrayReadout_ToggleColors(WriterFn, NotifyFn)
		finally Critical(InheritedCritical)
	}
	BuildFn := () => _WPMTrayReadout_BuildToggle(ConfigLeaf.WPM_MENUBAR_COLORS,
		WPMTrayReadout.use_colors, _WPMTrayReadout_PublishColors)
	return _WPMWidget_SaveBuilt(BuildFn, "notification-area readout colours", WriterFn, NotifyFn)
}





; ============================
; ============================
; ======= 3/ Lifecycle =======
; ============================
; ============================

; Arms the refresh. Idempotent; the icon itself is added on the first frame.
; @returns {Boolean} True when the readout is running after this call.
WPMTrayReadout_Start() {
	if WPMTrayReadout._timer
		return true
	if WPMWidgetConst.MENUBAR_TICK_MS <= 0 {
		LoggerError("WPMTrayReadout", "The WPM canon was not loaded — the notification-area readout stays off.")
		return false
	}
	if !WPMTrayReadout._taskbar_message {
		WPMTrayReadout._taskbar_message := NotifyIcon_TaskbarCreatedMessage()
		if WPMTrayReadout._taskbar_message
			OnMessage(WPMTrayReadout._taskbar_message, _WPMTrayReadout_OnTaskbarCreated)
		else
			LoggerWarn("WPMTrayReadout", "TaskbarCreated could not be registered; an Explorer restart drops the readout until the next toggle.")
	}
	if !_WPMTrayReadout_StartWorker()
		return false
	WPMTrayReadout._timer := TimerEvery(WPMWidgetConst.MENUBAR_TICK_MS / 1000,
		HotPath_TimerSpan("WPM.TrayReadout", WPMTrayReadout_Tick))
	LoggerInfo("WPMTrayReadout", "WPM notification-area readout started.")
	return true
}

; Starts the native worker, once a stop that timed out on Explorer has ended.
_WPMTrayReadout_StartWorker() {
	if WPMTrayReadout._worker
		return true
	try {
		Status := NotifyIcon_WorkerStart(A_ScriptHwnd, WPMTrayReadout.ICON_ID)
		if Status = NOTIFY_ICON_WORKER_ALREADY_STARTED
				&& NotifyIcon_WorkerStop(WPMTrayReadout.STOP_TIMEOUT_MS) = NOTIFY_ICON_WORKER_OK
			Status := NotifyIcon_WorkerStart(A_ScriptHwnd, WPMTrayReadout.ICON_ID)
		Failures := Status = NOTIFY_ICON_WORKER_OK ? NotifyIcon_WorkerStats().failures : 0
	} catch as Err {
		LoggerError("WPMTrayReadout", "The readout worker could not start: {1}.", Err.Message)
		return false
	}
	if Status != NOTIFY_ICON_WORKER_OK {
		LoggerError("WPMTrayReadout", "The readout worker refused to start (status {1}).", Status)
		return false
	}
	WPMTrayReadout._worker := true
	WPMTrayReadout._failures := Failures
	return true
}

; Restores the persisted choice at boot.
WPMTrayReadout_BootStart() {
	if WPMTrayReadout.running
		WPMTrayReadout_Start()
}

; Stops the refresh and removes the icon.
; @returns {Boolean} True once the timer is cancelled and the icon is gone.
WPMTrayReadout_Stop() {
	if WPMTrayReadout._timer {
		if !TimerCancel(WPMTrayReadout._timer) {
			LoggerError("WPMTrayReadout", "The readout refresh could not be cancelled.")
			return false
		}
		WPMTrayReadout._timer := 0
	}
	if !_WPMTrayReadout_Remove()
		return false
	LoggerInfo("WPMTrayReadout", "WPM notification-area readout stopped.")
	return true
}

; Driver exit: the shell keeps a dead process's icon until the pointer crosses it.
; The TaskbarCreated handler goes too, before the variables are freed: the open
; tray menu's loop can still dispatch it (MenuPopulation_Shutdown).
WPMTrayReadout_Shutdown() {
	if WPMTrayReadout._taskbar_message {
		OnMessage(WPMTrayReadout._taskbar_message, _WPMTrayReadout_OnTaskbarCreated, 0)
		WPMTrayReadout._taskbar_message := 0
	}
	return WPMTrayReadout_Stop()
}

; The worker deletes the icon and releases its handle; a timed-out stop
; still finishes on the worker once Explorer answers.
_WPMTrayReadout_Remove() {
	if WPMTrayReadout._worker {
		Status := NotifyIcon_WorkerStop(WPMTrayReadout.STOP_TIMEOUT_MS)
		if Status = NOTIFY_ICON_WORKER_STOP_TIMEOUT
			LoggerWarn("WPMTrayReadout", "Explorer did not answer within {1} ms; the readout icon goes once it does.",
				WPMTrayReadout.STOP_TIMEOUT_MS)
		else if Status != NOTIFY_ICON_WORKER_OK {
			LoggerError("WPMTrayReadout", "The readout worker refused to stop (status {1}).", Status)
			return false
		}
		WPMTrayReadout._worker := false
	}
	WPMTrayReadout._shown := false
	WPMTrayReadout._last_key := ""
	return true
}

; The pause transition owner: the refresh does not run while paused, so the
; icon is hidden here rather than left showing the last number.
; @returns {Boolean} True once the icon is hidden or was not shown.
WPMTrayReadout_HideForPause() {
	if !WPMTrayReadout._shown
		return true
	if !NotifyIcon_WorkerHide()
		return false
	WPMTrayReadout._shown := false
	WPMTrayReadout._last_key := ""
	return true
}

; Explorer rebuilt the notification area without our icon: add it again on
; the next frame.
_WPMTrayReadout_OnTaskbarCreated(*) {
	if WPMTrayReadout._worker && !NotifyIcon_WorkerReset()
		LoggerError("WPMTrayReadout", "The readout worker refused the Explorer restart.")
	WPMTrayReadout._shown := false
	WPMTrayReadout._last_key := ""
}





; =========================
; =========================
; ======= 4/ Frames =======
; =========================
; =========================

; What the readout shows now: Model.menubar_frame and Model.menubar_visible on
; macOS and Linux, from the widget's ring and source watermarks.
; @returns {Map} visible, number, fill (hex without '#'), alpha (0..1).
WPMTrayReadout_Frame() {
	Wpm := WPMWidget_Calc()["wpm"]
	Sources := WPMWidget_ActiveSources()
	Coloured := Sources["has_hs"] || Sources["has_ai"] || Sources["has_ac"]
	Visible := Wpm > 0 || Coloured || _WPMWidget_TooltipUp()
	UseSource := WPMTrayReadout.use_colors && Coloured
	return Map("visible", Visible, "number", String(Wpm),
		"fill", UseSource ? WPMWidget_ResolveBgColor(false, Sources["has_hs"], Sources["has_ai"],
			Sources["has_ac"], true) : WPMWidgetConst.MENUBAR_NEUTRAL_BG,
		"alpha", UseSource ? WPMWidgetConst.MENUBAR_ALPHA : 1)
}

; The refresh: hides the icon while nothing is typed, the driver is paused or
; metrics are off, and repaints it only when the number or colour changed.
; Explorer's answers arrive later as worker counters: a refused frame is
; painted again on this tick.
WPMTrayReadout_Tick() {
	if !WPMTrayReadout.running || !WPMTrayReadout._worker
		return
	Stats := NotifyIcon_WorkerStats()
	if Stats.failures != WPMTrayReadout._failures {
		LoggerWarn("WPMTrayReadout", "Explorer refused {1} readout update(s) (Win32 {2}); repainting.",
			Stats.failures - WPMTrayReadout._failures, Stats.lastOsError)
		WPMTrayReadout._failures := Stats.failures
		WPMTrayReadout._last_key := ""
	}
	Frame := (A_IsSuspended || !MetricsShortcuts.enabled) ? Map("visible", false) : WPMTrayReadout_Frame()
	if !Frame["visible"] {
		if WPMTrayReadout._shown {
			if !NotifyIcon_WorkerHide()
				return
			WPMTrayReadout._shown := false
		}
		WPMTrayReadout._last_key := ""
		return
	}
	Key := Frame["number"] . "|" . Frame["fill"] . "|" . Frame["alpha"]
	if (Key == WPMTrayReadout._last_key && WPMTrayReadout._shown)
		return
	if !WPMWidget_EnsureGdip()
		return
	; SM_CXSMICON: the side the shell draws notification icons at, scaled with the DPI.
	Size := SysGet(49)
	try HIcon := NotifyIcon_PaintNumber(Size, Frame["number"],
		_WPMWidget_Argb(Frame["fill"], Frame["alpha"]), WPMWidget_HexToRgbInt(WPMWidgetConst.MENUBAR_TEXT),
		Size * WPMWidgetConst.ICON_FONT_RATIO, Size * WPMWidgetConst.ICON_FONT_RATIO * WPMWidgetConst.ICON_DIGIT_GAP_RATIO,
		Size * WPMWidgetConst.ICON_INSET_RATIO,
		Size * WPMWidgetConst.ICON_RADIUS_RATIO, WPMWidgetConst.ICON_MIN_WIDTH_SCALE)
	catch as Err {
		LoggerError("WPMTrayReadout", "The readout icon could not be painted: {1}.", Err.Message)
		return
	}
	Tip := Frame["number"] . " " . t("menu.metrics.wpm_unit")
	if !NotifyIcon_WorkerShow(HIcon, Tip) {
		LoggerError("WPMTrayReadout", "The readout worker is not running; the frame is dropped.")
		if !NotifyIcon_DestroyIcon(HIcon)
			LoggerWarn("WPMTrayReadout", "The dropped readout icon handle could not be released.")
		return
	}
	WPMTrayReadout._shown := true
	WPMTrayReadout._last_key := Key
}

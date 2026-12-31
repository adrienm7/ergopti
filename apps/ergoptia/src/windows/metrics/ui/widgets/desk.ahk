; metrics/ui/widgets/desk.ahk

; ==============================================================================
; MODULE: Desktop Widgets (Windows)
; DESCRIPTION:
; Gives the desk of the widgets (metrics/engine/widgets/widget_desk.ahk) what only the
; driver knows: its windows, its worker that reads the statistics, the speed as it is
; typed, the look of Windows, and where the widgets are kept.
;
; FEATURES & RATIONALE:
; 1. A user without a widget pays for one read of the store at the start: no timer, no
;    window and no engine until a widget exists or the page opens.
; 2. The statistics are read by the worker process of the dashboards, so the thread of
;    the keyboard never waits for them.
; 3. The widgets are kept with what belongs to this computer, not in the settings: their
;    places say nothing on another one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\adapters\widget_surface.ahk
#Include %A_LineFile%\..\..\..\engine\widgets\widget_desk.ahk

class WidgetDesk {
	static STORE_KEY := "desktop_widgets"
	static Desk := 0
	; Whether a widget shows the speed as it is typed: the speed is then counted.
	static IsLive := false
	static Period := 0
	static IsRaised := false
}

; The widgets of the last time, "" without any.
_WidgetDesk_Kept() {
	Text := ST_Get(WidgetDesk.STORE_KEY, "")
	return Text is String ? Text : ""
}

; Asks the worker for the statistics.
_WidgetDesk_Query(Needs, Today, Done) {
	if A_IsSuspended || !IsSet(KLPFWorker) {
		Done.Call("canceled")
		return
	}
	KLPF_RequestWidgets(KL_MetricsDirFor(_ConfigDir), WidgetReading_Ask(Needs), Today, _WidgetDesk_Took.Bind(Done))
}

_WidgetDesk_Took(Done, Status, Stage := "") {
	if Status == "canceled" {
		Done.Call("canceled")
		return
	}
	Answers := 0
	if Status == "ok"
		try Answers := WidgetReading_Open(FSReadStrict(Stage))
		catch as Err
			LoggerError("Widgets", "What the statistics answered could not be opened ({1}).", Type(Err))
	Done.Call(Answers)
}

; When the history last changed: nothing is counted on the way of a key.
_WidgetDesk_Typed() {
	if Keystats.data_sql_path == "" || !FileExist(Keystats.data_sql_path)
		return 0
	return Integer(FileGetTime(Keystats.data_sql_path, "M"))
}

_WidgetDesk_Appearance() {
	if A11ySystem_HighContrastOn()
		return "contrast"
	return WebView_AppsAreDark() ? "dark" : "light"
}

; A stored shortcut as the keyboard names it: « ctrl+shift+c » is « Ctrl + Maj + C ».
WidgetDesk_ShortcutLabel(Stored) {
	Out := ""
	; The key of « ctrl++ » is the sign that separates the others.
	for Part in StrSplit(RegExReplace(Stored, "\+\+$", "+plus"), ["+", " "]) {
		if Part == ""
			continue
		Label := Part == "plus" ? "+" : KeyNameCanonical(Part) != "" ? KeyNameLabel(Part) : StrUpper(Part)
		Out .= (Out == "" ? "" : " + ") . Label
	}
	return Out
}

_WidgetDesk_Today() {
	; %WDay% counts from Sunday, the engine from Monday.
	return [FormatTime(A_Now, "yyyy-MM-dd"), Mod(A_WDay + 5, 7) + 1]
}

; The desk, created at its first use.
; @returns {WidgetDeskOwner}
WidgetDesk_Desk() {
	if WidgetDesk.Desk
		return WidgetDesk.Desk
	WidgetHost_SetPorts(t, WidgetDesk_ShortcutLabel, (Stored) => RegExReplace(Stored, "i)\.exe$"))
	WidgetSurface_Follow({ Moving: (Id, X, Y) => WidgetDesk_Desk().Moving(Id, X, Y),
		Dropped: (Id, X, Y) => WidgetDesk_Desk().Dropped(Id, X, Y), Stretched: (Id, W, H) => WidgetDesk_Desk().Stretched(Id, W, H) })
	WidgetDesk.Desk := WidgetDeskOwner(Map("Read", _WidgetDesk_Kept, "Write", (Text) => ST_Set(WidgetDesk.STORE_KEY, Text),
		"Screens", WidgetSurface_Screens, "Show", WidgetSurface_Show, "Close", WidgetSurface_Close,
		"Appearance", _WidgetDesk_Appearance, "IsOn", () => MetricsShortcuts.enabled, "Query", _WidgetDesk_Query,
		"Typed", _WidgetDesk_Typed, "Live", () => WPMWidget_Calc()["wpm"], "IsShared", WidgetSurface_IsPresented,
		"Language", I18nGetLocale, "Now", () => A_TickCount, "Today", _WidgetDesk_Today),
		Map("read_ms", TimingsGet("ui", "widgets_worker_read_ms"), "watch_ms", TimingsGet("ui", "widgets_watch_ms"),
			"live_ms", TimingsGet("ui", "widgets_live_ms")), (*) => _MET_RebuildWidgetMenu(0))
	LoggerInfo("Widgets", "The desktop widgets are ready.")
	return WidgetDesk.Desk
}

; Runs the turns at the pace the widgets need, and none at all without any.
WidgetDesk_Pace() {
	Desk := WidgetDesk.Desk
	WidgetDesk.IsLive := Desk && Desk.IsLive()
	Period := !Desk || !Desk.IsNeeded() ? 0 : TimingsGet("ui", WidgetDesk.IsLive ? "widgets_live_ms" : "widgets_watch_ms")
	if Period == WidgetDesk.Period
		return
	WidgetDesk.Period := Period
	SetTimer(_WidgetDesk_Turn, Period)
}

; One turn. A failure here is said and costs the turn, nothing else.
_WidgetDesk_Turn() {
	if A_IsSuspended
		return
	try {
		WidgetDesk.Desk.Tick()
		IsRaised := GESTURE_SYS_DESKTOP_CLASSES.Has(_WidgetDesk_FrontClass())
		if IsRaised != WidgetDesk.IsRaised {
			WidgetDesk.IsRaised := IsRaised
			WidgetSurface_Raise(IsRaised)
		}
	} catch as Err
		LoggerError("Widgets", "A turn of the desktop widgets failed: {1}.", Err.Message)
	WidgetDesk_Pace()
}

; The class of the window that has the focus, "" while none has.
_WidgetDesk_FrontClass() {
	try return WinGetClass("A")
	catch TargetError
		return ""
}

; Puts the widgets back where they were; starts nothing when there is none.
; @returns {Boolean} Whether there are widgets.
WidgetDesk_BootStart() {
	; The first line is the state of the desk; each other one is a widget.
	if !RegExMatch(_WidgetDesk_Kept(), "`n.")
		return false
	WidgetDesk_Desk()
	_WidgetDesk_Turn()
	return true
}

; Whether widgets are shown, for the tick of the menu.
; @returns {Boolean}
WidgetDesk_IsVisible() {
	return WidgetDesk.Desk && WidgetDesk.Desk.IsVisible()
}

; Shows the widgets or hides them; without any, opens their page.
; @returns {Boolean} Done.
WidgetDesk_Toggle() {
	if !WidgetDesk.Desk || !WidgetDesk.Desk.HasWidgets()
		return WidgetWindow_Open()
	WidgetDesk.Desk.Toggle()
	WidgetDesk_Pace()
	return true
}

; Closes every widget: the driver stops.
WidgetDesk_Shutdown() {
	SetTimer(_WidgetDesk_Turn, 0)
	WidgetSurface_CloseAll()
}

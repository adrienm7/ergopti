; widgets/ui/desk.ahk

; ==============================================================================
; MODULE: Desktop Widgets (Windows)
; DESCRIPTION:
; Gives the desk of the widgets (widgets/engine/widget_desk.ahk) what only the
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
#Include %A_LineFile%\..\..\adapters\widget_surface.ahk
#Include %A_LineFile%\..\..\engine\widget_desk.ahk

class WidgetDesk {
	static Desk := 0
	; Whether a widget shows the speed as it is typed: the speed is then counted.
	static IsLive := false
	static PaceMs := 0
	static IsRaised := false
}

; The widgets of the last time, "" without any.
_WidgetDesk_Kept() {
	Text := ST_Get(WidgetBoard_KeptAs(), "")
	return Text is String ? Text : ""
}

; Takes the widgets away for a reset of the whole configuration: there is none at the
; installation, so there is none after it. A copy stays beside them, since nothing was asked.
; @returns {Func|Integer} What puts them back when the reset is refused, 0 without any widget.
; @throws {Error} When they cannot be copied or taken away: the reset is refused.
WidgetDesk_SetAside() {
	Name := WidgetBoard_KeptAs(), Text := _WidgetDesk_Kept()
	if Text == ""
		return 0
	if !ST_Set(Name . "_before_reset", Text) || !ST_Delete(Name)
		throw Error("The desktop widgets could not be set aside.")
	LoggerInfo("Widgets", "The desktop widgets were taken away by a reset; their copy is {1}_before_reset.", Name)
	return _WidgetDesk_PutBack.Bind(Name, Text)
}

_WidgetDesk_PutBack(Name, Text) {
	if ST_Set(Name, Text)
		return true
	LoggerError("Widgets", "The desktop widgets could not be put back after a refused reset; their copy is {1}_before_reset.", Name)
	return false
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
	Named := SubStr(Stored, -2) == "++" ? SubStr(Stored, 1, -2) . "+plus" : Stored
	for Part in StrSplit(Named, ["+", " "]) {
		if Part == ""
			continue
		Label := Part == "plus" ? "+" : KeyNameCanonical(Part) != "" ? KeyNameLabel(Part) : StrUpper(Part)
		Out .= (Out == "" ? "" : " + ") . Label
	}
	return Out
}

; The name of an application, from the program it is stored under.
_WidgetDesk_Application(Stored) {
	SplitPath(Stored, , , &Extension, &Name)
	return Extension = "exe" ? Name : Stored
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
	WidgetHost_SetPorts(t, WidgetDesk_ShortcutLabel, _WidgetDesk_Application)
	WidgetSurface_Follow({ Moving: (Id, X, Y) => WidgetDesk_Desk().Moving(Id, X, Y),
		Dropped: (Id, X, Y) => WidgetDesk_Desk().Dropped(Id, X, Y), Stretched: (Id, W, H) => WidgetDesk_Desk().Stretched(Id, W, H),
		Menu: WidgetMenu_Open })
	WidgetDesk.Desk := WidgetDeskOwner(Map("read", _WidgetDesk_Kept, "write", (Text) => ST_Set(WidgetBoard_KeptAs(), Text),
		"screens", WidgetSurface_Screens, "show", WidgetSurface_Show, "close", WidgetSurface_Close,
		"appearance", _WidgetDesk_Appearance, "is_on", () => MetricsShortcuts.enabled,
		"enable", () => MetricsShortcuts.enabled || _MetricsSetEnabledLive(true), "query", _WidgetDesk_Query,
		"typed", _WidgetDesk_Typed, "live", () => WPMWidget_Calc()["wpm"], "is_shared", WidgetSurface_IsPresented,
		"letters", () => _KeyboardMap_Levels()["base"], "language", I18nGetLocale, "now_ms", () => A_TickCount, "today", _WidgetDesk_Today),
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
	if Period == WidgetDesk.PaceMs
		return
	WidgetDesk.PaceMs := Period
	TimerSetCallback(_WidgetDesk_Turn, Period)
}

; One turn. A failure here is said and costs the turn, nothing else.
_WidgetDesk_Turn() {
	if A_IsSuspended
		return
	try {
		WidgetDesk.Desk.Tick()
		IsRaised := _WidgetDesk_IsDesktopInFront()
		if IsRaised != WidgetDesk.IsRaised {
			WidgetDesk.IsRaised := IsRaised
			WidgetSurface_Raise(IsRaised)
		}
	} catch as Err
		LoggerError("Widgets", "A turn of the desktop widgets failed: {1}.", Err.Message)
	WidgetDesk_Pace()
}

; Whether the desktop itself has the focus: « Show the desktop » put the windows away.
_WidgetDesk_IsDesktopInFront() {
	Active := SystemControl.ActiveWindow()
	return IsObject(Active) && GESTURE_SYS_DESKTOP_CLASSES.Has(Active.Class)
}

; Puts the widgets back where they were; starts nothing when there is none.
; @returns {Boolean} Whether there are widgets.
WidgetDesk_BootStart() {
	; The first line is the state of the desk; each other one is a widget.
	if StrSplit(RTrim(_WidgetDesk_Kept(), "`n"), "`n").Length < 2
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

; Whether the widgets are kept where they are, for the tick of the menu.
; @returns {Boolean}
WidgetDesk_IsLocked() {
	return WidgetDesk.Desk && WidgetDesk.Desk.IsLocked()
}

; Shows the widgets or hides them, locks them or lets them go; without any, opens the gallery.
; @param {String} Field "hidden" or "locked".
; @returns {Boolean} Done.
WidgetDesk_Toggle(Field := "hidden") {
	if !WidgetDesk.Desk || !WidgetDesk.Desk.HasWidgets()
		return WidgetWindow_Open("gallery")
	WidgetDesk.Desk.Toggle(Field)
	WidgetDesk_Pace()
	return true
}

; Closes every widget: the driver stops.
WidgetDesk_Shutdown() {
	TimerSetCallback(_WidgetDesk_Turn, 0)
	WidgetSurface_CloseAll()
}

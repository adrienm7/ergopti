; tests/fixtures/metrics/dashboard_open_body.ahk

; ==============================================================================
; MODULE: Dashboard Opening Child
; DESCRIPTION:
; Opens the dashboards' WebView window in a process where the window, the browser
; control, the screens and the timers are recorded doubles: nothing appears.
; Writes one line per case to the file named on the command line.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include child_harness.ahk
#Include ../../../metrics/engine/view/webview.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

global _SharedDir := "C:\shared", _VendorDir := "C:\vendor"

; A window without any control in it.
class Window extends Surface {
	__Enum(Count) => (&Control, *) => false
}
; The window's handle is no real one, and Windows refuses to dress it.
_WebView_SetDarkCaption.DefineProp("Call", {Call: (Self, Hwnd, Dark) => ""})
Gui_Create(Options, Title) => (Called("create", Options, Title), Window("gui", 77))
class WebView2 {
	static create(Args*) => Called("browser", Args*)
}
; What the browser control hands out.
; Not « Settings »: the driver would read it in place of a variable of its own it never set.
global Page := Surface("page"), Control := Surface("control"), PageSettings := Surface("settings")

FileExist(Path) => Child.answers.Get("exists", "A")
DirCreate(Path) => Called("folder", Path)
MouseGetPos(&X, &Y) {
	X := Child.answers.Get("x", 150), Y := 60
}
MonitorGetCount() => 2
MonitorGetPrimary() => 1
MonitorGet(Index, &Left, &Top, &Right, &Bottom) {
	Left := Index * 1000 - 1000, Top := 0, Right := Index * 1000, Bottom := 800
}
MonitorGetWorkArea(Index, &Left, &Top, &Right, &Bottom) {
	Called("screen", Index)
	Left := 100, Top := 50, Right := 100 + Child.answers["width"], Bottom := Child.answers.Get("bottom", 850)
}
WinGetPos(&X := 0, &Y := 0, &Width := 0, &Height := 0, Title := "") {
	; Only the window that was named is measured
	Width := Title == "ahk_id 77" ? 720 : 0, Height := 601
}
WinMove(X, Y, Width := "", Height := "", Title := "") => Called("move", X, Y, Title)
WMHandleExists(Hwnd) => Child.answers.Get("alive", 1)
TimerArmOneShotMs(Callback, Period) => Called("timer", Period)
SetTimer(Callback, Period) => Called("repeat", Period)
TimingsGet(Section, Key) => Section == "keystats" ? Key : Throw_("no delay " . Section . "." . Key)
BootClockWallMs() => Child.answers.Get("wall", 10)
BootClockCpuMs() => Child.answers.Get("cpu", 5)
BootProfile_MenuWaitMs() => Child.answers.Get("wait", 0)
HotPath_RecordLatency(Label, Elapsed, Slow) => Child.logs.Push("latency " . Label . " " . Format("{:g}", Elapsed) . " " . Slow)
I18nGetLocale() => "fr"
t(Key) => Key
WebView_NewProfilePath(Prefix) => Prefix . "1"
WebView_SweepStaleProfiles(Prefix) => Called("sweep", Prefix)
WebView_ConfirmProfileExit(Path) => Called("confirm", Path)
WebView_AbandonProfile(Path) => Called("abandon", Path)
WebView_RetireProfile(Path) => Called("retire", Path)
WebView_WatchProfile(Path, Core) => Called("watch", Path, Core)
WebView_ClearDocumentCache(Core) => Called("clear", Core)
JsonStringLiteral(Text) => '"' . Text . '"'





; ========================
; ========================
; ======= 2/ Cases =======
; ========================
; ========================

Reset() {
	global Page := Surface("page"), Control := Surface("control"), PageSettings := Surface("settings")
	for Name in ["windows", "warm_hosts", "opening", "close_during_open", "retiring"]
		KLWV.%Name% := Map()
	KLWV.epoch := 0, KLWV.metrics_dir := "", KLWV.available := true
	Child.answers["browser"] := Control, Child.answers["control.CoreWebView2"] := Page, Child.answers["page.Settings"] := PageSettings
	Child.answers["width"] := 1000, Child.answers["page.WebMessageReceived"] := "heard", Child.answers["page.NavigationCompleted"] := "loaded"
}
Throw_(Message) {
	throw Error(Message)
}
; Every "level text" line but the clock's, joined.
Told() {
	Text := ""
	for Line in Child.logs
		if !InStr(Line, "latency ") && !InStr(Line, "debug ") && !InStr(Line, " stage '")
			Text .= (Text = "" ? "" : ", ") . Line
	Child.logs := []
	return Text
}
State() => KLWV.windows.Count . KLWV.warm_hosts.Count . KLWV.opening.Count . KLWV.close_during_open.Count . KLWV.retiring.Count

global Shown := "gui.BackColor := " . PageBackgroundOf(WebView_AppsAreDark()) . ", gui.MarginX := 0, gui.MarginY := 0, screen 1, "

Case_Opened() {
	Same(1, KLWV_Open("typing", "C:\m\"))
	Url := KLWV.windows["typing"]["navigation_url"]
	Text := Calls()
	Expected := "create +Resize +MinSize800x600 keystats_ui.typing_metrics, " . Shown
		. "gui.OnEvent Size Bound, gui.OnEvent Close Bound, gui.Show w700 h560, move 240 149 ahk_id 77, sweep ergopti_webview2_, folder ergopti_webview2_1, "
		. "browser 77 unset 0 ergopti_webview2_1  0 C:\vendor\64bit\WebView2Loader.dll, control.IsVisible := 0, watch ergopti_webview2_1 page, "
		. "settings.AreDevToolsEnabled := 1, settings.AreDefaultContextMenusEnabled := 1, settings.IsStatusBarEnabled := 0, settings.AreBrowserAcceleratorKeysEnabled := 1, "
		. "page.WebMessageReceived , page.NavigationCompleted , page.AddScriptToExecuteOnDocumentCreated window.__i18n_base='https://ergopti.metrics/core/i18n/data/locales/';window._i18n_locale='fr';" . ReadingPrefs_SeedScript()
		. ", page.SetVirtualHostNameToFolderMapping ergopti.metrics C:\shared 1, page.Navigate " . Url . ", timer first_push_delay_ms, repeat 1000, control.Fill"
	Same(Expected, RegExReplace(Text, "gui\.OnEvent (Size|Close) ?,", "gui.OnEvent $1 Bound,"))
	Same(1, RegExMatch(Url, "^https://ergopti\.metrics/ui/metrics_typing/index\.html\?cb=\d+&epoch=1$"), Url)
	Entry := KLWV.windows["typing"]
	Same("typing C:\m\ 1 ergopti_webview2_1 heard loaded 10  0", Entry["which"] . " " . Entry["metrics_dir"] . " " . Entry["epoch"] . " " . Entry["udir"] . " " . Entry["msg_sub"] . " " . Entry["nav_sub"] . " " . Entry["open_started"] . " " . Entry["pending_ingest_mode"] . " " . Entry["ingest_drain_armed"])
	Same("1 1 1 1", (Entry["controller"] == Control) . " " . (Entry["webview"] == Page) . " " . (Entry["reuse_key"] == KLWV_ReuseKey("C:\m\")) . " " . Entry.Has("rebuild_watch"))
	Same("C:\m\ 10000 1", KLWV.metrics_dir . " " . State() . " " . _ReadingPrefsViews.Has(ObjPtr(Page)))
	Same("info Keystats Dashboard typing host shown in 0 ms (reused=0)., info Keystats Dashboard typing controller prepared in 0 ms (reused=0).", RegExReplace(Told(), "\b0\.0+ ms", "0 ms"))
	Same("1 ", KLWV_Open("typing", "C:\m\") . " " . Calls(), "it is open")
}

Case_Sizes() {
	Child.answers["width"] := 4000, Child.answers["x"] := 1200
	KLWV_Open("apps", "C:\m\")
	Text := Calls()
	for Part in ["create +Resize +MinSize800x600 metrics_apps.window_title", "screen 2", "gui.Show w1300 h560", "move 1740 149 ahk_id 77"]
		Same(1, InStr(Text, Part) ? 1 : 0, Part . " in " . Text)
	Child.answers["x"] := 9999
	Child.answers["bottom"] := 2050
	KLWV_Open("typing", "C:\m\")
	Text := Calls()
	Same(1, InStr(Text, "screen 1") ? 1 : 0, "a pointer on no screen")
	Same(1, InStr(Text, "gui.Show w1300 h800,") ? 1 : 0, "a tall screen keeps a window of a usual size: " . Text)
}

Case_Turned() {
	for Which in ["other", "Typing", ""] {
		try KLWV_Open(Which, "C:\m\")
		catch ValueError as Err
			Same("Unknown metrics dashboard", Err.Message)
		else
			throw Error("opened " . Which)
	}
	Waiting := Map(), KLWV.retiring["apps"] := Waiting
	Same("1 C:\n\ ", KLWV_Open("apps", "C:\n\") . " " . Waiting["metrics_dir"] . " " . Calls(), "it opens once the old one is hidden")
	KLWV.retiring := Map(), KLWV.opening["apps"] := true
	Same("1 ", KLWV_Open("apps", "C:\m\") . " " . Calls())
	KLWV.opening := Map(), KLWV.available := false, Told()
	Same("0  warn Keystats KLWV_Open: WebView2 is unavailable. 00000", KLWV_Open("apps", "C:\m\") . " " . Calls() . " " . Told() . " " . State())
	KLWV.available := true, Child.answers["exists"] := ""
	Same("0  error Keystats KLWV_Open: dashboard asset is missing: 'C:\shared\ui\metrics_apps\index.html'. 00000", KLWV_Open("apps", "C:\m\") . " " . Calls() . " " . Told() . " " . State())
}

Case_Dead() {
	KLWV_Open("apps", "C:\m\"), Calls()
	Child.answers["alive"] := 0
	Same(1, KLWV_Open("apps", "C:\n\"))
	Same("repeat 0, control.Close, gui.Destroy, retire ergopti_webview2_1, create", SubStr(Calls(), 1, 71), "a window that died is replaced")
	Same("C:\n\ 2", KLWV.windows["apps"]["metrics_dir"] . " " . KLWV.windows["apps"]["epoch"])
}

Case_Kept() {
	KLWV_Open("apps", "C:\m\")
	Entry := KLWV.windows["apps"]
	KLWV_Hide("apps", Entry["gui"]), Calls(), Told()
	Same(1, KLWV_Open("apps", "C:\m\"))
	Same(Shown . "gui.Show w700 h560, move 240 149 ahk_id 77, control.IsVisible := 0, clear page, settings", SubStr(Text := Calls(), 1, StrLen(Shown) + 88), "the window comes back as it was")
	for Never in ["create ", "OnEvent", "browser 77", "sweep", "AddScript", "watch"]
		Same(0, InStr(Text, Never), Never)
	Same("2 1 1", KLWV.windows["apps"]["epoch"] . " " . (KLWV.windows["apps"]["gui"] == Entry["gui"]) . " " . (KLWV.windows["apps"]["udir"] == "ergopti_webview2_1"))
	Same("info Keystats Dashboard apps host shown in 0 ms (reused=1)., info Keystats Dashboard apps controller prepared in 0 ms (reused=1).", RegExReplace(Told(), "\b0\.0+ ms", "0 ms"))
	KLWV_Hide("apps", Entry["gui"]), Calls()
	KLWV_Open("apps", "C:\other\")
	Same("control.Close, gui.Destroy, retire ergopti_webview2_1, create", SubStr(Calls(), 1, 61), "another store needs another window")
}

Case_Unwound() {
	Failing(Change, Repair) {
		Change()
		Answer := KLWV_Open("apps", "C:\m\") . " " . State() . " "
		Text := Calls(), Repair()
		return Answer . SubStr(Text, InStr(Text, "folder ")) . " / " . RegExReplace(Told(), "^info [^,]*(, )?| at [^ ]*:\d+")
	}
	Reply(Name, Value) => () => Child.answers[Name] := Value
	Forget(Name) => () => Child.answers.Delete(Name)
	Same("0 00000 folder ergopti_webview2_1, confirm ergopti_webview2_1, gui.Destroy / error Keystats KLWV_Open: cannot create WebView profile directory 'ergopti_webview2_1': full",
		Failing(Reply("folder", (*) => Throw_("full")), Forget("folder")))
	Text := Failing(Reply("browser", (*) => Throw_("no runtime")), Reply("browser", Control))
	Same("0 00000", SubStr(Text, 1, 7), "the caller opens the page in Edge")
	Same(1, InStr(Text, ", abandon ergopti_webview2_1, gui.Destroy / error Keystats KLWV_Open: WebView2 controller create failed ('no runtime')") ? 1 : 0, Text)
	Text := Failing(Reply("watch", (*) => Throw_("no watch")), Forget("watch"))
	Same(1, InStr(Text, ", control.Close, abandon ergopti_webview2_1, gui.Destroy / ") ? 1 : 0, Text)
	for Method, Line in Map("AddScriptToExecuteOnDocumentCreated", "error Keystats KLWV_Open: WebView2 i18n bridge setup failed ('AddScriptToExecuteOnDocumentCreated refused') — dashboard cannot open.",
			"SetVirtualHostNameToFolderMapping", "error Keystats KLWV_Open: virtual-host mapping failed ('SetVirtualHostNameToFolderMapping refused') — the JS bridge would be dead, aborting.") {
		Text := Failing(Refuse.Bind(Method), Refuse.Bind(""))
		Same("0 00000", SubStr(Text, 1, 7))
		Same(", control.Close, gui.Destroy, retire ergopti_webview2_1 / " . Line, SubStr(Text, InStr(Text, ", control.Close")))
	}
	Text := Failing(Refuse.Bind("Navigate"), Refuse.Bind(""))
	Same(1, RegExMatch(Text, "^0 00000 .*, control\.Close, gui\.Destroy, retire ergopti_webview2_1 / warn Keystats KLWV_Open: WebView2 navigate to 'https://.*' failed \('Navigate refused'\)\.$"), Text)
	Refuse("NavigationCompleted"), Told()
	Same("1 0", KLWV_Open("apps", "C:\m\") . " " . KLWV.windows["apps"]["nav_sub"], "a timer paints the page all the same")
	Same(1, InStr(Told(), "warn Keystats KLWV_Open: NavigationCompleted subscription failed ('NavigationCompleted refused'); first paint waits for the backstop timer.") ? 1 : 0)
}
Refuse(Method) => Page.DefineProp("Fails", {Value: Method})

Case_ClosedMeanwhile() {
	Child.answers["browser"] := (*) => (KLWV_OnGuiClose("apps", KLWV.opening["apps"]), Control)
	Same("1 01000", KLWV_Open("apps", "C:\m\") . " " . State(), "it is kept hidden")
	Same(1, InStr(Calls(), "gui.Hide") ? 1 : 0)
	Child.answers["browser"] := Control, KLWV.warm_hosts := Map()
	KLWV_Open("apps", "C:\m\")
	Entry := KLWV.windows["apps"], Calls()
	Entry["gui"].DefineProp("Hide", {Call: (*) => KLWV_Open("apps", "C:\n\")})
	KLWV_Hide("apps", Entry["gui"])
	Same("control.IsVisible := 0, timer 1 01000", RegExReplace(Calls(), "^repeat 0, ") . " " . State(), "opened again while it hid")
}

; Without a known answer the computer is asked, and the answer is kept.
Case_Available() {
	KLWV.available := ""
	Same("1 1", KLWV_IsAvailable() . " " . KLWV.available, "the browser control is there")
	KLWV.available := "", Child.answers["exists"] := ""
	Same("0 0", KLWV_IsAvailable() . " " . KLWV.available, "its loader is missing")
}

Case_Clock() {
	Child.answers["wall"] := 30.5, Child.answers["cpu"] := 7.25, Child.answers["wait"] := 4
	Timing := {Wall: 10, Cpu: 5, MenuWait: 1}
	KLWV_OpenTimingMark("apps", "host", Timing)
	Same("latency Dashboard.apps.host 20.5 5, info Keystats Dashboard apps stage 'host': wall=20.500 ms, process_cpu=2.250 ms, native_menu_wait=3.000 ms.", Logs())
	Same("30.5 7.25 4", Format("{:g} {:g} {}", Timing.Wall, Timing.Cpu, Timing.MenuWait))
	Child.answers["wait"] := 2
	for Pair in [[-1, 5], [5, -1]] {
		Child.answers["cpu"] := Pair[1], Timing.Cpu := Pair[2], Timing.MenuWait := 4
		KLWV_OpenTimingMark("apps", "host", Timing)
		Same(1, InStr(Logs(), "process_cpu=unknown ms, native_menu_wait=0.000 ms.") ? 1 : 0)
	}
	Child.answers["cpu"] := 0, Timing.Cpu := 0
	KLWV_OpenTimingMark("apps", "host", Timing)
	Same(1, InStr(Logs(), "process_cpu=0.000 ms") ? 1 : 0)
	KLWV_Open("apps", "C:\m\")
	Text := Logs()
	for Phase in ["host", "profile", "controller", "bindings", "mount", "navigate", "total"]
		Same(1, InStr(Text, "latency Dashboard.apps." . Phase . " 0 5") ? 1 : 0, Phase)
}

Child_RunCases(Reset, Case_Opened, Case_Sizes, Case_Turned, Case_Dead, Case_Kept, Case_Unwound, Case_ClosedMeanwhile, Case_Available, Case_Clock)

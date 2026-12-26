; tests/unit/metrics/engine/view/test_host_lifecycle.ahk

; ==============================================================================
; MODULE: Dashboard Host Lifecycle Tests
; DESCRIPTION:
; What becomes of a dashboard's window when it is hidden, closed, reopened or
; resized: which parts are kept for the next opening and which are let go.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

; The dashboards of each registry, "windows/hidden/opening/closing/retiring".
_DWL_State() {
	Text := ""
	for Name in ["windows", "warm_hosts", "opening", "close_during_open", "retiring"] {
		Text .= A_Index > 1 ? "/" : ""
		for Key in KLWV.%Name%
			Text .= (A_Index > 1 ? "," : "") . Key
	}
	return Text
}





; ===========================
; ===========================
; ======= 1/ Identity =======
; ===========================
; ===========================

_DWL_Current(Home) {
	AssertEqual("0 0", KLWV_IsCurrent("apps") . " " . KLWV_IsCurrent("apps", 1))
	Entry := Dashboard_Window(Home, "apps", 4)
	AssertEqual("1 1 0 0", KLWV_IsCurrent("apps") . " " . KLWV_IsCurrent("apps", 4) . " " . KLWV_IsCurrent("apps", 3) . " " . KLWV_IsCurrent("typing", 4))
	Entry.Delete("epoch")
	AssertEqual("1 0", KLWV_IsCurrent("apps") . " " . KLWV_IsCurrent("apps", 4))
	AssertEqual("1 0 0", KLWV_IsAlive(Entry) . " " . KLWV_IsAlive(0) . " " . KLWV_IsAlive(Map()))
	Entry["gui"] := {Hwnd: 0}
	AssertEqual(0, KLWV_IsAlive(Entry), "its window is gone")
	Entry["gui"] := {}
	AssertEqual(0, KLWV_IsAlive(Entry))
	AssertEqual("", KLWV_Focus("typing"))
	Entry["gui"] := {Hwnd: 0}
	KLWV_Focus("apps")
	AssertTrue(InStr(Home.Lines[Home.Lines.Length], "Window 0 no longer exists"), "the window itself is presented")
	Key := KLWV_ReuseKey(Home.Root)
	AssertEqual(_SharedDir . "`n" . I18nGetLocale() . "`n" . Home.Root . "`n" . ReadingPrefs_SeedScript(), Key)
}
Test("Dashboard host: a window is known by its opening (host-current)", Dashboard_Run.Bind(_DWL_Current))

_DWL_Assets(Home) {
	global _SharedDir
	for Which in ["typing", "apps"] {
		Path := KLWV_AssetPath(Which)
		AssertTrue(FileExist(Path) && RegExMatch(Path, "^[A-Za-z]:\\.*\\ui\\metrics_" . Which . "\\index\.html$"), Path)
		AssertTrue(RegExMatch(KLWV_AssetUrl(Which), "^https://" . KLWV_VHOST . "/ui/metrics_" . Which . "/index\.html\?cb=\d+$"))
	}
	AssertEqual("https://" . KLWV_VHOST . "/core/i18n/data/locales/", KLWV_LocalesUrl())
	Saved := _SharedDir
	try {
		_SharedDir := Home.Root . "none"
		AssertEqual(Home.Root . "none\ui\metrics_apps\index.html", KLWV_AssetPath("apps"), "a missing page is still named")
	} finally _SharedDir := Saved
	Had := KLWV.HasOwnProp("available") ? KLWV.available : ""
	try {
		KLWV.available := false
		AssertEqual(0, KLWV_IsAvailable())
		KLWV.available := true
		AssertEqual(1, KLWV_IsAvailable(), "asked once")
		KLWV.available := ""
		AssertEqual(WebView_UnavailableReason() = "" ? 1 : 0, KLWV_IsAvailable())
		AssertEqual(KLWV_IsAvailable(), KLWV.available)
	} finally KLWV.available := Had
	MonitorGet(1, &Left, &Top, &Right, &Bottom)
	Seen := KLWV_MonitorFromPoint(Left, Top) . " " . KLWV_MonitorFromPoint(Right - 1, Bottom - 1) . " " . KLWV_MonitorFromPoint(Left - 100000, Top) . " " . KLWV_MonitorFromPoint(Left, Bottom + 100000)
	AssertEqual("1 1 0 0", Seen)
	if MonitorGetCount() = 1
		AssertEqual("0 0 0 0", KLWV_MonitorFromPoint(Right, Top) . " " . KLWV_MonitorFromPoint(Left, Bottom) . " " . KLWV_MonitorFromPoint(Left - 1, Top) . " " . KLWV_MonitorFromPoint(Left, Top - 1))
}
Test("Dashboard host: its page, its strings and its screen (host-assets)", Dashboard_Run.Bind(_DWL_Assets))





; ==========================
; ==========================
; ======= 2/ Closing =======
; ==========================
; ==========================

_DWL_Close(Home) {
	AssertEqual("", KLWV_Close("apps"))
	Watch := () => 0
	Entry := Dashboard_Window(Home, "apps", 1, "msg_sub", 1, "nav_sub", 1, "rebuild_watch", Watch)
	Stage := Home.Root . "range"
	FileAppend("x", Stage), Entry["range_stage"] := Map("token", "t", "stage", Stage)
	KLWV_Close("apps")
	AssertEqual("////|controller.Close|gui.Destroy", _DWL_State() . "|" . Dashboard_Calls(Home))
	AssertEqual("0 0 0 0 0 rebuild_watch 0", Entry.Has("msg_sub") . " " . Entry.Has("nav_sub") . " " . Entry.Has("rebuild_watch") . " " . Entry.Has("range_stage") . " " . FSExists(Stage) . " " . Dashboard_Timers(Home))
	AssertTrue(Home.Last == Watch)
	Entry := Dashboard_Window(Home), Entry["controller"].Fails := "Close"
	KLWV_Close("apps")
	AssertEqual("controller.Close|gui.Destroy", Dashboard_Calls(Home), "one refusal does not keep the window")
	Entry := Dashboard_Window(Home), Entry["gui"].Fails := "Destroy"
	KLWV_Close("apps")
	AssertEqual("////", _DWL_State())
	Dashboard_Window(Home), Dashboard_Window(Home, "typing")
	KLWV_Hide("typing", KLWV.windows["typing"]["gui"])
	AssertEqual("apps/typing///", _DWL_State())
	Dashboard_Calls(Home)
	KLWV_CloseAll()
	AssertEqual("////|controller.Close|gui.Destroy|controller.Close|gui.Destroy", _DWL_State() . "|" . Dashboard_Calls(Home), "hidden ones too")
	KLWV_AbortOpen(Dashboard_Surface(Home, "gui"), Dashboard_Surface(Home, "controller"), "")
	AssertEqual("controller.Close|gui.Destroy", Dashboard_Calls(Home))
	Broken := Dashboard_Surface(Home, "controller"), Broken.Fails := "Close"
	KLWV_AbortOpen(Dashboard_Surface(Home, "gui"), Broken, "")
	AssertEqual("controller.Close|gui.Destroy", Dashboard_Calls(Home))
}
Test("Dashboard host: closing lets every part go (host-close)", Dashboard_Run.Bind(_DWL_Close))

_DWL_Hide(Home) {
	AssertEqual(1, KLWV_Hide("apps", 5), "nothing open")
	Entry := Dashboard_Window(Home, "apps", 1, "msg_sub", 1, "nav_sub", 1, "rebuild_watch", () => 0)
	Window := Entry["gui"], Entry["controller"].IsVisible := true
	AssertEqual("1 apps////", KLWV_Hide("apps", Dashboard_Surface(Home, "gui")) . " " . _DWL_State(), "another window's close")
	KLWV.retiring["apps"] := Map()
	AssertEqual("1 apps////apps", KLWV_Hide("apps", Window) . " " . _DWL_State(), "it is hiding already")
	KLWV.retiring := Map()
	AssertEqual("1 /apps///|gui.Hide|0", KLWV_Hide("apps", Window) . " " . _DWL_State() . "|" . Dashboard_Calls(Home) . "|" . Entry["controller"].IsVisible)
	AssertEqual("0 0 rebuild_watch 0", Entry.Has("msg_sub") . " " . Entry.Has("nav_sub") . " " . Dashboard_Timers(Home))
	Kept := KLWV.warm_hosts["apps"]
	AssertEqual("5 1 1 1 1 1", Kept.Count . " " . (Kept["gui"] == Window) . " " . (Kept["controller"] == Entry["controller"]) . " " . (Kept["webview"] == Entry["webview"]) . " " . (Kept["udir"] == "") . " " . (Kept["reuse_key"] == "key"))
	Other := Dashboard_Window(Home)
	AssertEqual("Error: Duplicate inactive metrics host", ReaderLedger_Refusal(() => KLWV_Hide("apps", Other["gui"])))
	KLWV.warm_hosts := Map(), Other["gui"].Fails := "Hide"
	Dashboard_Logged(Home), Dashboard_Calls(Home)
	AssertEqual("Error: Hide refused", ReaderLedger_Refusal(() => KLWV_Hide("apps", Other["gui"])))
	AssertEqual("////|gui.Hide|controller.Close|gui.Destroy|ERROR Dashboard apps host retention failed: Hide refused.", _DWL_State() . "|" . Dashboard_Calls(Home) . "|" . Dashboard_Logged(Home), "what cannot be kept is closed")
}
Test("Dashboard host: hiding keeps the window for the next opening (host-hide)", Dashboard_Run.Bind(_DWL_Hide))

_DWL_Reuse(Home) {
	AssertEqual(0, KLWV_TakeWarmHost("apps", "key"))
	Hidden() {
		Dashboard_Window(Home)
		KLWV_Hide("apps", KLWV.windows["apps"]["gui"]), Dashboard_Calls(Home)
		return KLWV.warm_hosts["apps"]
	}
	Kept := Hidden()
	AssertEqual("1 ////|", (KLWV_TakeWarmHost("apps", "key") == Kept) . " " . _DWL_State() . "|" . Dashboard_Calls(Home))
	Hidden()
	AssertEqual("0 ////|controller.Close|gui.Destroy", KLWV_TakeWarmHost("apps", "Key") . " " . _DWL_State() . "|" . Dashboard_Calls(Home), "another language or store starts anew")
	Hidden()["gui"].Hwnd := 0
	AssertEqual("0 ////", KLWV_TakeWarmHost("apps", "key") . " " . _DWL_State(), "a window that died")
}
Test("Dashboard host: a hidden window is reused when nothing changed (host-reuse)", Dashboard_Run.Bind(_DWL_Reuse))

_DWL_Window(Home) {
	KLWV_FitWebView("apps")
	Entry := Dashboard_Window(Home)
	KLWV_OnGuiSize("apps", 0, 0, 800, 600), KLWV_OnGuiSize("apps", 0, 1, 800, 600), KLWV_OnGuiSize("apps", 0, -1, 0, 0)
	AssertEqual("controller.Fill|controller.Fill", Dashboard_Calls(Home), "a minimized window has no size to fill")
	Entry["controller"].Fails := "Fill"
	KLWV_FitWebView("apps")
	AssertEqual("1 /apps///", KLWV_OnGuiClose("apps", Entry["gui"]) . " " . _DWL_State())
	KLWV_CloseAll(), Dashboard_Calls(Home)
	Early := Dashboard_Surface(Home, "gui"), KLWV.opening["apps"] := Early
	AssertEqual("1 //apps//|", KLWV_OnGuiClose("apps", Dashboard_Surface(Home, "gui")) . " " . _DWL_State() . "|" . Dashboard_Calls(Home), "not the window being opened")
	AssertEqual("1 //apps/apps/|gui.Hide|1", KLWV_OnGuiClose("apps", Early) . " " . _DWL_State() . "|" . Dashboard_Calls(Home) . "|" . KLWV.close_during_open["apps"], "closed while it opens")
	KLWV.close_during_open := Map()
	Entry := Dashboard_Window(Home), KLWV.opening["apps"] := Entry["gui"]
	AssertEqual("1 /apps/apps//", KLWV_OnGuiClose("apps", Entry["gui"]) . " " . _DWL_State())
}
Test("Dashboard host: the window's own size and close button (host-window)", Dashboard_Run.Bind(_DWL_Window))

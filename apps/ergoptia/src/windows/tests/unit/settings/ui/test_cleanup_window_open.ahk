; tests/unit/settings/ui/test_cleanup_window_open.ahk

; ==============================================================================
; MODULE: Configuration Cleanup Window Opening Tests
; DESCRIPTION:
; What the menu gets when it opens the unused-settings window: the window, the
; one already open, a refusal, or an explanation when Windows cannot create it.
;
; FEATURES & RATIONALE:
; 1. The real page host builds the window; only its native part is replaced, so
;    its own closing on a failure takes part.
; 2. Notices and log lines are recorded; nothing reaches the desktop.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

; A native window that records what is asked of it.
class _CWO_Gui {
	Hwnd := 0
	Destroyed := 0
	Hidden := 0
	Handlers := Map()
	OnEvent(Name, Handler) {
		this.Handlers[Name] := Handler
	}
	Hide() {
		this.Hidden += 1
	}
	Destroy() {
		this.Destroyed += 1
	}
}

; The native half of a build that succeeds.
_CWO_Built(Self) {
	Self.Gui := _CWO_Gui()
	return true
}

_CWO_Raise(*) {
	throw Error("no native window")
}

; Runs Body(World) with one native method of the page host replaced.
; World holds the notices, the log lines and the replaced production functions.
_CWO_With(Method, Double, Body) {
	global _NotifierDisplaySink
	Proto := WebViewHost.Prototype
	Own := Proto.GetOwnPropDesc(Method)
	Saved := { current: ConfigCleanupWindow.Current, manifest: WebViewHost._ManifestCache, sink: _NotifierDisplaySink }
	World := { notices: [], lines: [], seams: _TXM_Seams() }
	Show(Message, Title, Flag) {
		World.notices.Push({ message: Message, title: Title, flag: Flag })
		return 1
	}
	try {
		ConfigCleanupWindow.Current := 0
		World.seams.Logs(World.lines)
		World.seams.Stub(WebView_UnavailableReason, (*) => "")
		NotifierSetDisplaySink(Show)
		Proto.DefineProp(Method, { Call: Double })
		Body.Call(World)
	} finally {
		if IsObject(ConfigCleanupWindow.Current) && ConfigCleanupWindow.Current.HasOwnProp("Session")
			ConfigCleanupWindow.Current.Close()
		Proto.DefineProp(Method, Own)
		World.seams.Restore()
		NotifierSetDisplaySink(Saved.sink)
		WebViewHost._ManifestCache := Saved.manifest
		ConfigCleanupWindow.Current := Saved.current
	}
}





; ======================================
; ======================================
; ======= 2/ A window that opens =======
; ======================================
; ======================================

_CWO_OpensAndStays() {
	_CWO_With("_BuildOwned", _CWO_Built, Check)
	Check(World) {
		AssertEqual(true, ConfigCleanupWindow.Open("cwo.toml"))
		Host := ConfigCleanupWindow.Current
		AssertTrue(Host is ConfigCleanupWindow, "the open window is the one the next request finds")
		AssertFalse(Host.ResetDone, "a built window stays open")
		AssertFalse(Host.Cancelled)
		AssertEqual("cwo.toml", Host.Session.State["path"])
		AssertEqual(0, World.notices.Length)
		Window := Host.Gui
		AssertEqual(0, Window.Destroyed)
		Window.Handlers["Escape"].Call(Window)
		AssertEqual(1, Window.Destroyed, "Escape closes the window")
		AssertEqual(0, ConfigCleanupWindow.Current, "and the next request opens a new one")
	}
}
Test("cleanup opening: a built window stays open until Escape", _CWO_OpensAndStays)

_CWO_PageIsAnswered() {
	_CWO_With("_BuildOwned", _CWO_Built, Check)
	Check(World) {
		Reads := []
		World.seams.Stub(ConfigUnusedKeysFind, (Path) => (Reads.Push(Path),
			Map("status", "ok", "source", "", "keys", [])))
		ConfigCleanupWindow.Open(A_Temp . "\ergopti_cwo_absent.toml")
		Host := ConfigCleanupWindow.Current
		Host.Session.Scan := Map("status", "ok")
		Preview := "window.receiveConfigCleanup(" . Host.Session.Json() . ")"
		Host.Opts["OnReady"].Call(Host)
		AssertEqual(1, Host.Queue.Length, "a page that is ready gets the preview")
		AssertEqual(Preview, Host.Queue[1])
		Host.Opts["OnMessage"].Call(Host, "ready")
		AssertEqual(2, Host.Queue.Length, "a message of the page is answered")
		Host.Opts["OnMessage"].Call(Host, Map("action", "close", "session", Host.Session.Token))
		AssertTrue(Host.ResetDone, "the page's close button closes the window")
	}
}
Test("cleanup opening: the page's ready signal and messages reach the session", _CWO_PageIsAnswered)

_CWO_AnswersWhilePaused() {
	_CWO_With("_BuildOwned", _CWO_Built, Check)
	Check(World) {
		ConfigCleanupWindow.Open("cwo.toml")
		Host := ConfigCleanupWindow.Current
		Suspended := A_IsSuspended
		Suspend(true)
		try Host.Eval("probe")
		finally Suspend(Suspended)
		AssertEqual(1, Host.Queue.Length, "a pause stops typing, not configuration")
	}
}
Test("cleanup opening: the window still answers while the driver is paused", _CWO_AnswersWhilePaused)

; The caption comes from the shared manifest, which no earlier window loaded.
_CWO_FirstWindowOfTheRun() {
	Captions := []
	Capture(Self, Window, Options) {
		Captions.Push(Window.Title)
		Self.Close()
	}
	_CWO_With("_ShowWindow", Capture, Check)
	Check(World) {
		WebViewHost._ManifestCache := ""
		AssertEqual(false, ConfigCleanupWindow.Open("cwo.toml"))
		AssertEqual(1, Captions.Length, "the window reached the screen")
		AssertContains(Captions[1], t("dialog.unused_keys.title"))
		AssertEqual(0, World.notices.Length, "closing it while it opens is not a failure")
	}
}
Test("cleanup opening: the first window of a run has its caption", _CWO_FirstWindowOfTheRun)





; ===========================================
; ===========================================
; ======= 3/ The window already there =======
; ===========================================
; ===========================================

_CWO_Existing(Building, Cancelled, ResetDone) {
	Host := ConfigCleanupWindow()
	Host.Session := ConfigCleanupSession("first.toml")
	Host.Gui := _CWO_Gui()
	Host.Building := Building
	Host.Cancelled := Cancelled
	Host.ResetDone := ResetDone
	ConfigCleanupWindow.Current := Host
	return Host
}

; @param Shown {Boolean} Whether the open window must be brought forward.
_CWO_AlreadyThere(Building, Cancelled, Shown) {
	Builds := []
	Build(Self) {
		Builds.Push(Self)
		return _CWO_Built(Self)
	}
	_CWO_With("_BuildOwned", Build, Check)
	Check(World) {
		Presented := []
		World.seams.Stub(WMPresentWindow, (Window) => (Presented.Push(Window), "presented"))
		Host := _CWO_Existing(Building, Cancelled, false)
		AssertEqual(Shown ? "presented" : false, ConfigCleanupWindow.Open("second.toml"))
		AssertEqual(Shown ? 1 : 0, Presented.Length)
		if Shown
			AssertEqual(Host.Gui, Presented[1])
		AssertEqual(0, Builds.Length, "one window at a time")
		AssertEqual(Host, ConfigCleanupWindow.Current)
		Host.Building := false
	}
}
Test("cleanup opening: a second request brings the open window forward", _CWO_AlreadyThere.Bind(false, false, true))
Test("cleanup opening: a window still being created is left alone", _CWO_AlreadyThere.Bind(true, false, false))
Test("cleanup opening: a window being closed is not shown again", _CWO_AlreadyThere.Bind(false, true, false))

_CWO_ClosedOneIsReplaced() {
	_CWO_With("_BuildOwned", _CWO_Built, Check)
	Check(World) {
		Old := _CWO_Existing(false, false, true)
		AssertEqual(true, ConfigCleanupWindow.Open("second.toml"))
		AssertFalse(ConfigCleanupWindow.Current == Old)
		AssertEqual("second.toml", ConfigCleanupWindow.Current.Session.Path)
	}
}
Test("cleanup opening: a window already torn down is replaced", _CWO_ClosedOneIsReplaced)





; ============================================
; ============================================
; ======= 4/ A window that cannot open =======
; ============================================
; ============================================

_CWO_NoWebView() {
	Builds := []
	_CWO_With("_BuildOwned", (Self) => Builds.Push(Self), Check)
	Check(World) {
		Said := []
		World.seams.Stub(WebView_UnavailableReason, (*) => "no runtime")
		TestMsgBoxResponder((Text, *) => (Said.Push(Text), "OK"))
		try AssertEqual(false, ConfigCleanupWindow.Open("cwo.toml"))
		finally TestMsgBoxResponder("")
		AssertEqual(1, Said.Length, "the user is told how to recover, once")
		AssertEqual(0, Builds.Length)
		AssertEqual(0, ConfigCleanupWindow.Current)
		AssertEqual("WebView|The configuration cleanup window cannot open: WebView2 is required (no runtime).",
			_TXM_Errors(World.lines))
	}
}
Test("cleanup opening: without WebView2 the window refuses before it is built", _CWO_NoWebView)

; The page host closes this window itself before it raises: a closed window was
; read as one the user had closed, and the menu row did nothing at all.
_CWO_CreationFails() {
	_CWO_With("_NewWindow", _CWO_Raise, Check)
	Check(World) {
		AssertEqual(false, ConfigCleanupWindow.Open("cwo.toml"))
		AssertEqual(1, World.notices.Length, "the user is told that the window could not open")
		AssertEqual(t("healthcheck.status.failed"), World.notices[1].message)
		AssertEqual(t("dialog.unused_keys.title"), World.notices[1].title)
		AssertEqual(_NotifierKindToFlag("warning") | NOTIFIER_MUTE_FLAG, World.notices[1].flag)
		AssertEqual("ConfigCleanup|The cleanup window could not be created: no native window.",
			_TXM_Errors(World.lines))
		AssertEqual(0, ConfigCleanupWindow.Current, "the next request tries again")
	}
}
Test("cleanup opening: a window Windows cannot create is reported (cleanup-open-failure-silent)", _CWO_CreationFails)

; The refusal of the page host already explains itself.
_CWO_ControllerRefused() {
	Said := []
	_CWO_With("_CreateController", _CWO_Raise, Check)
	Check(World) {
		Shown := WebViewHost.Prototype.GetOwnPropDesc("_ShowWindow")
		WebViewHost.Prototype.DefineProp("_ShowWindow", { Call: (*) => 0 })
		TestMsgBoxResponder((Text, *) => (Said.Push(Text), "OK"))
		try AssertEqual(false, ConfigCleanupWindow.Open("cwo.toml"))
		finally {
			TestMsgBoxResponder("")
			WebViewHost.Prototype.DefineProp("_ShowWindow", Shown)
		}
		AssertEqual(1, Said.Length)
		AssertEqual(0, World.notices.Length, "one explanation, not two")
		AssertEqual(0, ConfigCleanupWindow.Current)
	}
}
Test("cleanup opening: a WebView2 that fails is explained once", _CWO_ControllerRefused)

; tests/unit/updater/windows/test_failure_window.ahk

; ==============================================================================
; MODULE: Failure Window Lifetime Tests
; DESCRIPTION:
; Opens the window that explains a failed download, over a browser double: what
; the user sees when it opens, when it is refused, and when it is closed while
; it opens.
;
; FEATURES & RATIONALE:
; 1. The window, its events and its timers are the real ones. Opening it runs
;    the message queue many times, so a closure is tried at every request the
;    window makes to its browser.
; 2. Without the window the user still learns the cause from one notice, and
;    from one only when they did not close the window themselves.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\webview_double.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_UFW_Test(Name, Body) {
	Test("failure window: " . Name, (*) => _UFW_Scope(Body))
}

; Runs one case with controlled native probes and a browser double, the message
; boxes noted in State["boxes"], and leaves no window open.
_UFW_Scope(Body) {
	_MNW_Scope((State) => UpdaterBrowser.Run((Browser) => _UFW_Case(Body, State, Browser)))
}

_UFW_Case(Body, State, Browser) {
	State["boxes"] := []
	SavedManifest := WebViewHost._ManifestCache
	try {
		TestMsgBoxResponder((Text, Title, Options) => (State["boxes"].Push(Text), ""))
		Body.Call(State, Browser)
	} finally {
		TestMsgBoxResponder("")
		WebViewHost._ManifestCache := SavedManifest
		if IsObject(ManagedDownloadFailureWindow.Current)
			ManagedDownloadFailureWindow.Current.Close()
	}
}

; Shows a failure of the current request; Args continue after its retry.
_UFW_Show(State, Receipt := _MNW_ProxyReceipt(), Args*) {
	Owner := State["owner"]
	Retry := () => (State["retries"] += 1, true)
	return ManagedDownloadFailureWindow.Show(Receipt, Owner, _MNW_Current.Bind(State, Owner), Retry, Args*)
}

; Opens the window on a proxy failure whose page has loaded.
_UFW_Open(State, Browser, Args*) {
	AssertTrue(_UFW_Show(State, , Args*))
	Browser.Page.Loaded()
	return ManagedDownloadFailureWindow.Current
}

; The page's message about the failure on screen, as JSON.
_UFW_Message(Host, Action, Id := "") {
	return '{"action":"' . Action . '","id":"' . Id . '","session":' . Host.Failure.Id
		. ',"epoch":' . Host.Failure.Epoch . ',"ok":true}'
}

_UFW_AssertGone(Host, Browser, Label := "") {
	AssertEqual(0, ManagedDownloadFailureWindow.Current, Label . " no window is current")
	AssertEqual(false, WebViewHost._Instances.Has("download_window"), Label . " no window is registered")
	AssertEqual(0, Host.Gui, Label . " its native window is gone")
	AssertTrue(Host.Failure.Closed, Label . " its failure can no longer be acted on")
	for Controller in Browser.Controllers
		AssertEqual(false, DllCall("IsWindow", "Ptr", Controller.ParentWindow, "Int"), Label . " nothing stays on screen")
}





; ==========================
; ==========================
; ======= 2/ Opening =======
; ==========================
; ==========================

_UFW_Opens(State, Browser) {
	global _SharedDir
	WebViewHost._ManifestCache := ""
	AssertTrue(_UFW_Show(State))
	Host := ManagedDownloadFailureWindow.Current
	AssertTrue(WebViewHost._Instances["download_window"] == Host)
	AssertEqual(WindowTitle(t("download_window.window_title")), Host.Gui.Title)
	Host.Gui.GetClientPos(, , &Width, &Height)
	AssertTrue(Width == 460 && Height == 420, "the window has the size of the shared manifest")
	Page := Browser.Page
	AssertEqual(_SharedDir . "|1", Page.Folders["ergopti.download.session1"], "the page has an origin of its own")
	AssertTrue(RegExMatch(Page.Address, "^https://ergopti\.download\.session1/ui/download_window/index\.html\?cb=\d+$"),
		Page.Address)
	AssertEqual(0, Browser.Controller.Focused.Length, "a failure never takes the keyboard from the user's work")
	TestTimerTurn()
	AssertEqual(0, Page.Scripts.Length, "nothing is sent to a page that has not loaded")
	AssertEqual(0, State["notices"].Length)
	Page.Loaded()
	AssertEqual(1, Page.Scripts.Length, "the loaded page receives the failure once")
	Host.Close()
	_UFW_AssertGone(Host, Browser)
	AssertEqual(false, Host.Ready, "a closed window sends nothing any more")
	AssertEqual(0, State["notices"].Length, "closing the window adds no notice")
}
_UFW_Test("it opens on the shared page without taking the keyboard", _UFW_Opens)

_UFW_NeedsItsContract(State, Browser) {
	global _ManagedNetworkWindowsContract
	_ManagedNetworkWindowsContract := 0
	AssertThrows(() => _UFW_Show(State), "a failure cannot be explained before the driver has started")
	AssertThrows(() => _UFW_Show(State, Map(), 0, true), "nor a report be judged")
	AssertEqual(0, Browser.Asked.Length)
}
_UFW_Test("it needs the shared failure sentences", _UFW_NeedsItsContract)

_UFW_NoBrowser(State, Browser) {
	global WebView2
	WebView2 := unset
	AssertEqual(false, _UFW_Show(State))
	AssertEqual(0, ManagedDownloadFailureWindow.Current)
	AssertEqual("network.failure.proxy", State["notices"][1], "the cause is told in a notice")
	AssertEqual(1, State["notices"].Length)
	AssertEqual(0, State["boxes"].Length)
	State["owner"] := Map("request", "second")
	AssertEqual(false, ManagedDownloadFailureWindow.Show(_MNW_ProxyReceipt(), State["owner"], (*) => false))
	AssertEqual(1, State["notices"].Length, "a request that is over tells nothing")
}
_UFW_Test("without a browser the cause is a notice", _UFW_NoBrowser)

_UFW_OtherOwner(State, Browser) {
	Other := Map("window", "another")
	WebViewHost._Instances["download_window"] := Other
	Built := []
	UpdaterDoubles_With([[Gui_Create, (*) => Built.Push(1)]],
		() => AssertEqual(false, _UFW_Show(State), "another download window is not replaced"))
	AssertTrue(Built.Length == 0 && Browser.Asked.Length == 0, "nothing is built beside it")
	AssertEqual(0, ManagedDownloadFailureSession.Counter, "the failure is not even taken")
	AssertEqual(0, ManagedDownloadFailureWindow.Current)
	AssertTrue(WebViewHost._Instances["download_window"] == Other)
	WebViewHost._Instances.Delete("download_window")
	Browser.Hooks["fill"] := () => WebViewHost._Instances["download_window"] := Other
	AssertEqual(false, _UFW_Show(State), "nor when it opened meanwhile")
	AssertEqual(0, ManagedDownloadFailureWindow.Current)
	AssertTrue(WebViewHost._Instances["download_window"] == Other)
	AssertEqual(0, State["notices"].Length)
}
_UFW_Test("another download window keeps its place", _UFW_OtherOwner)

_UFW_Refuse(*) {
	throw ValueError("The browser refused")
}

_UFW_BuildFailures(State, Browser) {
	for Step in ["create", "messages"]
		_UFW_BuildFailureAt(State, Browser, Step, A_Index)
	AssertEqual(1, State["boxes"].Length, "a browser that cannot start says how to repair it")
	; The controller of the refused creation never reached the window.
	Browser.Controllers[1].Close()
}
_UFW_BuildFailureAt(State, Browser, Step, Notices) {
	Browser.Hooks[Step] := _UFW_Refuse
	Closed := [], Answers := []
	Log := UpdaterLog_Of(() => Answers.Push(_UFW_Show(State, , 0, false, "download_window.window_title",
		() => Closed.Push(1))))
	AssertEqual(false, Answers[1], Step)
	AssertEqual(0, ManagedDownloadFailureWindow.Current, Step)
	AssertEqual(false, WebViewHost._Instances.Has("download_window"), Step)
	AssertEqual(Notices, State["notices"].Length, Step . ": the cause is still told, once")
	AssertEqual("network.failure.proxy", State["notices"][Notices], Step)
	AssertEqual(1, Closed.Length, Step . ": the request learns that its window is gone")
	AssertEqual(Step == "messages", InStr(Log,
		"[WARNING] [ManagedDownload] The failure window could not be built (error_type=ValueError).") > 0, Step . "`n" . Log)
}
_UFW_Test("a window that cannot be built leaves a notice", _UFW_BuildFailures)

_UFW_ClosedWhileOpening(State, Browser) {
	for Step in ["create", "page", "settings", "messages", "navigations", "folder", "seed", "navigate", "fill"]
		_UFW_ClosedAt(State, Browser, Step)
	AssertEqual(0, State["boxes"].Length)
}
_UFW_ClosedAt(State, Browser, Step) {
	Closed := []
	Browser.Asked.Length := 0
	Browser.Hooks[Step] := () => (PostMessage(0x10, 0, 0, , ManagedDownloadFailureWindow.Current.Gui), TestTimerTurn())
	AssertEqual(false, _UFW_Show(State, , 0, false, "download_window.window_title", () => Closed.Push(1)), Step)
	AssertEqual(0, ManagedDownloadFailureWindow.Current, Step)
	AssertEqual(false, WebViewHost._Instances.Has("download_window"), Step)
	AssertEqual(1, Closed.Length, Step . ": the request learns it once")
	AssertEqual(0, State["notices"].Length, Step . ": a user who closed the window gets no message box")
	AssertEqual("close", Browser.Asked[Browser.Asked.Length], Step)
	AssertEqual(Step, Browser.Asked[Browser.Asked.Length - 1], Step . ": the opening stops there")
	AssertEqual(false, DllCall("IsWindow", "Ptr", Browser.Controller.ParentWindow, "Int"), Step . ": nothing stays on screen")
}
_UFW_Test("closing it while it opens ends it silently", _UFW_ClosedWhileOpening)

_UFW_RetiredWhileOpening(State, Browser) {
	Browser.Hooks["fill"] := () => State["owner"] := Map("request", "second")
	AssertEqual(false, _UFW_Show(State), "a download that started again shows no failure")
	AssertEqual(0, ManagedDownloadFailureWindow.Current)
	AssertEqual(0, State["notices"].Length)
	Answers := []
	Browser.Hooks["create"] := () => Answers.Push(_UFW_Show(State, _MNW_UnknownReceipt()))
	AssertTrue(_UFW_Show(State))
	AssertEqual(false, Answers[1], "a window that is opening takes no other failure")
	AssertEqual("proxy", ManagedDownloadFailureWindow.Current.Failure.Report["cause"])
	AssertEqual(1, ManagedDownloadFailureWindow.Current.Failure.Epoch)
}
_UFW_Test("only the failure it opened for is shown", _UFW_RetiredWhileOpening)





; ==============================
; ==============================
; ======= 3/ Open Window =======
; ==============================
; ==============================

_UFW_Reused(State, Browser) {
	Closed := []
	Host := _UFW_Open(State, Browser, 0, false, "download_window.window_title", () => Closed.Push("first"))
	Receipt := _MNW_UnknownReceipt()
	AssertEqual(false, ManagedDownloadFailureWindow.Show(Receipt, State["owner"], (*) => false, 0, 0, false,
		"update_check.window_title", () => Closed.Push("refused")), "a request that is over replaces nothing")
	AssertEqual(0, Closed.Length)
	AssertEqual("proxy", Host.Failure.Report["cause"])
	State["owner"] := Map("request", "second")
	AssertTrue(_UFW_Show(State, Receipt, 0, false, "update_check.window_title", () => Closed.Push("second")))
	AssertTrue(ManagedDownloadFailureWindow.Current == Host, "the open window is used again")
	AssertEqual(1, Browser.Controllers.Length)
	AssertEqual("first", Closed[1], "the first request learns that its failure left the screen")
	AssertEqual(1, Closed.Length)
	TestTimerTurn()
	AssertEqual(2, Browser.Page.Scripts.Length)
	AssertContains(Browser.Page.Scripts[2], "setKind('app_update'," . JsonStringLiteral(t("update_check.window_title")) . ",")
	AssertContains(Browser.Page.Scripts[2], 'strings["network.failure.unknown"]')
	; A safe report of another part of the driver uses the same window.
	AssertTrue(_UFW_Show(State, _MTF_Report(), 0, true, , () => Closed.Push("third")))
	AssertEqual("proxy", Host.Failure.Report["cause"])
	AssertEqual("second", Closed[2])
	AssertEqual(false, _UFW_Show(State, Receipt, 0, true), "a receipt is not a report")
	Host.Close()
	AssertEqual(3, Closed.Length)
	AssertEqual("third", Closed[3])
}
_UFW_Test("the open window shows the next failure", _UFW_Reused)

_UFW_ReportWindow(State, Browser) {
	AssertTrue(_UFW_Show(State, _MTF_Report(), 0, true, "update_check.window_title"))
	Host := ManagedDownloadFailureWindow.Current
	AssertEqual(WindowTitle(t("update_check.window_title")), Host.Gui.Title)
	AssertEqual("proxy", Host.Failure.Report["cause"])
}
_UFW_Test("a safe report opens the window under its own title", _UFW_ReportWindow)

_UFW_NativeClosures(State, Browser) {
	; Escape reaches a window as the command 2, the title bar's cross as WM_CLOSE.
	for Name, Sent in Map("Escape", [0x111, 2], "cross", [0x10, 0])
		_UFW_NativeClosure(State, Browser, Name, Sent, A_Index)
	AssertEqual(0, State["notices"].Length)
}
_UFW_NativeClosure(State, Browser, Name, Sent, Windows) {
	Closed := []
	Host := _UFW_Open(State, Browser, 0, false, "download_window.window_title", () => Closed.Push(1))
	PostMessage(Sent[1], Sent[2], 0, , Host.Gui)
	TestTimerTurn()
	_UFW_AssertGone(Host, Browser, Name)
	AssertEqual(1, Closed.Length, Name)
	Host.Close()
	AssertEqual(1, Closed.Length, Name . ": a second closure is silent")
	AssertEqual(Windows, Browser.Controllers.Length, Name)
}
_UFW_Test("Escape and the cross close it", _UFW_NativeClosures)

_UFW_ForeignSurvivesClosure(State, Browser) {
	Host := _UFW_Open(State, Browser)
	Other := Map("window", "another")
	WebViewHost._Instances["download_window"] := Other
	Host.Close()
	AssertTrue(WebViewHost._Instances["download_window"] == Other, "a closure removes only its own window")
	WebViewHost._Instances.Delete("download_window")
	First := _UFW_Open(State, Browser)
	ManagedDownloadFailureWindow.Current := Other
	First.Close()
	Kept := ManagedDownloadFailureWindow.Current
	ManagedDownloadFailureWindow.Current := 0
	AssertTrue(Kept == Other)
}
_UFW_Test("closing it leaves another window alone", _UFW_ForeignSurvivesClosure)





; ===============================
; ===============================
; ======= 4/ Update Owner =======
; ===============================
; ===============================

; Runs Fn(Owner, Installs) with the updater holding one failed download, whose
; restarted installs are noted instead of run.
_UFW_WithFailedUpdate(Fn) {
	global _UpdaterManagedFailureOwner, _UpdaterSelfUpdateEpoch, _UpdaterDownloadInProgress, _UpdaterDownloadWorker
	global _UpdaterSwapOwner, _UpdaterRecoveryPublishTarget, UPDATER_REQUEST_ORIGIN_MANUAL, BUNDLE_RELEASE_ASSET
	Saved := [_UpdaterManagedFailureOwner, _UpdaterSelfUpdateEpoch, _UpdaterDownloadInProgress,
		_UpdaterDownloadWorker, _UpdaterSwapOwner, _UpdaterRecoveryPublishTarget]
	Url := "https://github.com/adrienm7/ergopti/releases/download/v1.0.0/" . BUNDLE_RELEASE_ASSET
	Digest := "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	Release := {Tag: "v1.0.0", RawJson: '{"tag_name":"v1.0.0","assets":[{"name":"' . BUNDLE_RELEASE_ASSET
		. '","browser_download_url":"' . Url . '","digest":"sha256:' . Digest . '","size":4096}]}'}
	Installs := []
	try {
		_UpdaterSelfUpdateEpoch := 51, _UpdaterDownloadInProgress := false, _UpdaterDownloadWorker := 0
		_UpdaterSwapOwner := 0, _UpdaterRecoveryPublishTarget := ""
		Asset := _Updater_FindAsset(Release.RawJson, BUNDLE_RELEASE_ASSET, Release.Tag)
		Owner := _Updater_NewManagedFailureOwner(Release, _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL),
			Asset.Url, Asset.Digest, 51)
		Owner["terminal"] := true
		_UpdaterManagedFailureOwner := Owner
		_Updater_StartObservedInstall.DefineProp("Call", {Call: (Self, Args*) => (Installs.Push(Args), true)})
		Fn.Call(Owner, Installs)
	} finally {
		if _Updater_StartObservedInstall.HasOwnProp("Call")
			_Updater_StartObservedInstall.DeleteProp("Call")
		_UpdaterManagedFailureOwner := Saved[1], _UpdaterSelfUpdateEpoch := Saved[2]
		_UpdaterDownloadInProgress := Saved[3], _UpdaterDownloadWorker := Saved[4]
		_UpdaterSwapOwner := Saved[5], _UpdaterRecoveryPublishTarget := Saved[6]
	}
}

_UFW_Failure(Reason, Valid := true) {
	return Map("valid", Valid, "reason", Reason, "receipt", _MNW_ProxyReceipt())
}

_UFW_FailedUpdate(State, Browser) {
	_UFW_WithFailedUpdate((Owner, Installs) => _UFW_FailedUpdateCase(State, Browser, Owner, Installs))
}
_UFW_FailedUpdateCase(State, Browser, Owner, Installs) {
	AssertEqual(false, _Updater_ShowManagedDownloadFailure(_UFW_Failure("verify"), Owner),
		"a refused file is not a network failure")
	AssertEqual(false, _Updater_ShowManagedDownloadFailure(_UFW_Failure("download"), Owner.Clone()),
		"a download that is not the updater's shows nothing")
	AssertEqual(0, Browser.Asked.Length)
	for Reason in ["download", "deadline"] {
		AssertTrue(_Updater_ShowManagedDownloadFailure(_UFW_Failure(Reason), Owner), Reason)
		Host := ManagedDownloadFailureWindow.Current
		AssertEqual("proxy", Host.Failure.Report["cause"], Reason)
		Host.Close()
	}
	AssertTrue(_Updater_ShowManagedDownloadFailure(_UFW_Failure("download", false), Owner))
	Host := ManagedDownloadFailureWindow.Current
	AssertEqual("unknown", Host.Failure.Report["cause"], "a receipt that was refused proves nothing")
	Browser.Page.Loaded()
	Browser.Page.Post(_UFW_Message(Host, "failure_action", "retry"))
	AssertEqual(1, Installs.Length, "the retry installs the same release again")
	AssertEqual("v1.0.0", Installs[1][1].Tag)
	AssertTrue(Installs[1][4] == Owner)
	_UFW_AssertGone(Host, Browser)
}
_UFW_Test("a failed update shows its cause and starts again from there", _UFW_FailedUpdate)

_UFW_RetiredUpdate(State, Browser) {
	_Updater_RetireManagedDownloadFailure(State["owner"])
	Host := _UFW_Open(State, Browser)
	_Updater_RetireManagedDownloadFailure(Map("request", "first"))
	AssertTrue(ManagedDownloadFailureWindow.Current == Host, "another request leaves the window open")
	_Updater_RetireManagedDownloadFailure(State["owner"])
	_UFW_AssertGone(Host, Browser)
}
_UFW_Test("the window closes with the request it shows", _UFW_RetiredUpdate)

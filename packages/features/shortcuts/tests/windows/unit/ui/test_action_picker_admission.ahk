; tests/unit/shortcuts/ui/test_action_picker_admission.ahk

; ==============================================================================
; MODULE: Action Picker Admission Tests
; DESCRIPTION:
; A picker whose session is revoked while its window or browser is being built
; is never shown, published or reported as a failure; the newer request wins.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Act once when a window titled for this test receives Message, and records
; every show and child control of that window while the picker opens.
_TAPMA_OpenRevokedAt(F, Message, Act) {
	static WM_SHOWWINDOW := 0x18, WM_PARENTNOTIFY := 0x210
	Title := "Admission " . Message . " " . A_TickCount
	Story := {Hwnd: 0, Shows: 0, Children: 0, Result: 0}
	Watch(wParam, lParam, Msg, Hwnd) {
		if Story.Hwnd == 0 {
			if Msg != Message || WinGetTitle("ahk_id " . Hwnd) != WindowTitle(Title)
				return
			Story.Hwnd := Hwnd
			Act.Call()
		}
		if Hwnd != Story.Hwnd
			return
		if Msg == WM_SHOWWINDOW && wParam
			Story.Shows += 1
		if Msg == WM_PARENTNOTIFY
			Story.Children += 1
	}
	DetectHidden := A_DetectHiddenWindows
	DetectHiddenWindows(true)
	Messages := [WM_SHOWWINDOW, WM_PARENTNOTIFY]
	if Message != WM_SHOWWINDOW && Message != WM_PARENTNOTIFY
		Messages.Push(Message)
	for Msg in Messages
		OnMessage(Msg, Watch)
	try Story.Result := F.Open(Map("title", Title))
	finally {
		for Msg in Messages
			OnMessage(Msg, Watch, 0)
		DetectHiddenWindows(DetectHidden)
	}
	AssertTrue(Story.Hwnd != 0, "the revocation arrived while the picker was opening")
	return Story
}

_TAPMA_Nothing(F, Story) {
	AssertEqual(true, Story.Result, "a revoked request is consumed, not refused")
	AssertFalse(DllCall("IsWindow", "Ptr", Story.Hwnd), "no window is left behind")
	AssertEqual(0, F.Creations.Length, "no browser is built")
}

_TAPMA_Supersede() {
	global _ActPickWeb_SessionEpoch
	_ActPickWeb_SessionEpoch += 1
}

_TAPMA_InConstructor(F) {
	global _ActPickWeb_Gui
	Story := _TAPMA_OpenRevokedAt(F, 0x1, _TAPMA_Supersede)
	_TAPMA_Nothing(F, Story)
	AssertEqual(0, _ActPickWeb_Gui)
	AssertEqual(0, Story.Children, "nothing is built into a window another request replaced")
}
Test("action picker admission: replaced while the window is created (action-picker-ui-admission)",
	(*) => TAPW_With(TAPW_Host(), _TAPMA_InConstructor))

_TAPMA_WhileBuilding(Act, F) {
	global _ActPickWeb_Gui
	Story := _TAPMA_OpenRevokedAt(F, 0x210, Act)
	_TAPMA_Nothing(F, Story)
	AssertEqual(0, Story.Shows, "the revoked window never appears")
	AssertEqual(0, _ActPickWeb_Gui, "and never becomes the picker")
}
Test("action picker admission: closed while the window is built (action-picker-ui-admission)",
	(*) => TAPW_With(TAPW_Host(), _TAPMA_WhileBuilding.Bind(() => _ActPickWeb_Close())))
Test("action picker admission: replaced while the window is built (action-picker-ui-admission)",
	(*) => TAPW_With(TAPW_Host(), _TAPMA_WhileBuilding.Bind(_TAPMA_Supersede)))

_TAPMA_ResetInShow(F) {
	global _ActPickWeb_Gui
	Story := _TAPMA_OpenRevokedAt(F, 0x18, () => _ActPickWeb_Reset())
	_ActPickWeb_Gui := 0
	_TAPMA_Nothing(F, Story)
}
Test("action picker admission: reset while showing destroys the window (action-picker-ui-admission)",
	(*) => TAPW_With(TAPW_Host(), _TAPMA_ResetInShow))

; A newer request arrives, then is closed, while the older one retires discovery.
_TAPMA_ClosedSuccessor(Body) {
	Saved := ProgramProviderSession.Prototype.GetOwnPropDesc("Invalidate")
	State := {Fixture: 0, Armed: false}
	Invalidate(Self) {
		if State.Armed {
			State.Armed := false
			State.Fixture.CreateHook := 0
			AssertTrue(State.Fixture.Open())
			_ActPickWeb_Close()
		}
		return true
	}
	ProgramProviderSession.Prototype.DefineProp("Invalidate", {Call: Invalidate})
	try TAPW_With(TAPW_Host(), (F) => Body.Call(F, State))
	finally ProgramProviderSession.Prototype.DefineProp("Invalidate", Saved)
}

_TAPMA_Replacement(F, State) {
	global _ActPickWeb_Gui
	State.Fixture := F
	AssertTrue(F.Open())
	State.Armed := true
	AssertTrue(F.Open(), "the older replacement is consumed")
	AssertEqual(2, F.Creations.Length, "it builds no picker over a newer request the user closed")
	AssertEqual(0, _ActPickWeb_Gui)
}
Test("action picker admission: a closed successor is not reopened over (action-picker-ui-admission)",
	(*) => _TAPMA_ClosedSuccessor(_TAPMA_Replacement))

_TAPMA_FailedThenClosed(F, State) {
	State.Fixture := F
	Fail() {
		State.Armed := true
		throw Error("first opening")
	}
	F.CreateHook := Fail
	Shown := []
	TestMsgBoxResponder((Text, Title, Options) => (Shown.Push(Text), ""))
	try AssertTrue(F.Open())
	finally TestMsgBoxResponder("")
	AssertEqual(0, Shown.Length, "a newer request the user closed hides the older failure")
}
Test("action picker admission: no refusal after a successor was closed (action-picker-ui-admission)",
	(*) => _TAPMA_ClosedSuccessor(_TAPMA_FailedThenClosed))

_TAPMA_CreateError(F) {
	Explode() {
		throw Error("boom")
	}
	F.CreateHook := Explode
	TestMsgBoxResponder((Text, Title, Options) => "")
	try AssertFalse(F.Open())
	finally TestMsgBoxResponder("")
	AssertEqual(0, F.Logged("ERROR", "Retired browser cleanup failed"), "there is no browser to clean up")
}
Test("action picker admission: a browser never built is not cleaned up (action-picker-ui-admission)",
	(*) => TAPW_With(TAPW_Host(), _TAPMA_CreateError))

; The shared environment is not warm yet: the picker boots it from the driver's
; own loader library.
_TAPMA_Loader(F) {
	global _WebView_SharedEnv, _WebView_SharedEnvCreating, _WebView_SharedEnvBootPromise, WebView2
	SavedCreating := _WebView_SharedEnvCreating, SavedPromise := _WebView_SharedEnvBootPromise
	_WebView_SharedEnv := 0, _WebView_SharedEnvCreating := false, _WebView_SharedEnvBootPromise := 0
	Loaders := [], Environment := F.Environment
	Promise := {}
	Promise.DefineProp("onSettled", {Call: (Self, *) => 0})
	Promise.DefineProp("await", {Call: (Self, *) => Environment})
	WebView2.DefineProp("CreateEnvironmentAsync",
		{Call: (Self, Options, Profile, Browser, Loader) => (Loaders.Push(Loader), Promise)})
	try {
		AssertTrue(F.Open())
		AssertEqual(1, Loaders.Length)
		AssertEqual(F.Vendor . "\64bit\WebView2Loader.dll", Loaders[1])
		AssertEqual(Environment, F.Creations[1].Environment)
	} finally {
		_WebView_SharedEnvCreating := SavedCreating, _WebView_SharedEnvBootPromise := SavedPromise
	}
}
Test("action picker admission: a cold browser boots from the vendor loader (action-picker-ui-admission)",
	(*) => TAPW_With(TAPW_Host(), _TAPMA_Loader))

_TAPMA_Dressed(F) {
	global _ActPickWeb_Gui
	AssertTrue(F.Open())
	Reference := Gui()
	try {
		Reference.BackColor := PageBackgroundOf(WebView_AppsAreDark())
		AssertEqual(Reference.BackColor, _ActPickWeb_Gui.BackColor,
			"the window carries the page's background before the page paints")
	} finally Reference.Destroy()
}
Test("action picker admission: the window wears the page colors (action-picker-ui-admission)",
	(*) => TAPW_With(TAPW_Host(), _TAPMA_Dressed))

_TAPMA_SecondOwner(F) {
	global _ActPickWeb_SubscriptionOwner
	F.Browser.Hooks["core"] := () => (_ActPickWeb_SubscriptionOwner := {})
	try {
		AssertEqual(true, F.Open(), "another record owns the subscriptions: consumed")
		AssertEqual(0, F.Browser.Count("settings"), "that browser is not configured")
		AssertEqual(1, F.Browser.Count("close controller"))
	} finally _ActPickWeb_SubscriptionOwner := 0
}
Test("action picker admission: a browser without subscriptions is closed (action-picker-ui-admission)",
	(*) => TAPW_With(TAPW_Host(), _TAPMA_SecondOwner))

; The session is revoked while its browser is being published: the publication
; is uninterruptible, and the revoked page is never loaded.
_TAPMA_Publication(F) {
	global _ActPickWeb_SubscriptionOwner
	Critical_ := []
	Watch() {
		global _ActPickWeb_SubscriptionOwner
		Record := _ActPickWeb_SubscriptionOwner
		Held := Map("handle", Record.navigation)
		Read(Self) {
			Critical_.Push(A_IsCritical != 0)
			_TAPMA_Supersede()
			return Held["handle"]
		}
		Record.DefineProp("navigation", {Get: Read, Set: (Self, Value) => Held["handle"] := Value})
	}
	F.Browser.Hooks["seed"] := Watch
	AssertTrue(F.Open())
	AssertEqual(1, Critical_.Length)
	AssertTrue(Critical_[1], "no message can interrupt the publication")
	AssertEqual(0, F.Browser.Count("navigate"), "a revoked session loads no page")
}
Test("action picker admission: publication is atomic and then checked (action-picker-ui-admission)",
	(*) => TAPW_With(TAPW_Host(), _TAPMA_Publication))

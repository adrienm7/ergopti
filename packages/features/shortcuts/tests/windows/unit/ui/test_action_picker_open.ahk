; tests/unit/shortcuts/ui/test_action_picker_open.ahk

; ==============================================================================
; MODULE: Action Picker Opening Tests
; DESCRIPTION:
; What opening the picker shows and asks of WebView2, how it refuses, and that a
; picker closed or replaced while it was being built leaves nothing behind.
; ==============================================================================

#Requires AutoHotkey v2.0

_TAPO_Window(F) {
	global _ActPickWeb_Gui
	global _ActPickWeb_Controller, _ActPickWeb_WebView, _ActPickWeb_MsgSub, _ActPickWeb_NavSub
	global _ActPickWeb_OnConfirm, _ActPickWeb_ResetDone, _ActPickWeb_InitJs, _ActPickWeb_SessionEpoch
	global _ActPickWeb_AfterClose, _ActPickWeb_ProgramPacket, _SharedDir, _I18nLocale
	Confirm := (Id) => 1
	After := (Id) => 0
	Epoch := _ActPickWeb_SessionEpoch
	AssertTrue(F.Open(Map("confirm", Confirm, "after", After, "title", "Pick for the test")))
	AssertEqual(Epoch + 1, _ActPickWeb_SessionEpoch, "one opening is one session")
	AssertFalse(_ActPickWeb_ResetDone)
	AssertEqual(Confirm, _ActPickWeb_OnConfirm)
	AssertEqual(After, _ActPickWeb_AfterClose)
	AssertEqual(F.Browser, _ActPickWeb_Controller)
	AssertEqual(F.Browser, _ActPickWeb_WebView)
	AssertEqual("message", _ActPickWeb_MsgSub.Name)
	AssertEqual("navigation", _ActPickWeb_NavSub.Name)
	AssertEqual(false, _ActPickWeb_ProgramPacket.Get("unavailable", false), "the programs were discovered")
	AssertEqual("Pick for the test", TAPW_InitData(_ActPickWeb_InitJs)["title"])

	Hwnd := _ActPickWeb_Gui.Hwnd
	AssertEqual(WindowTitle("Pick for the test"), WinGetTitle("ahk_id " . Hwnd))
	AssertTrue(DllCall("IsWindowVisible", "Ptr", Hwnd))
	AssertTrue(WinGetStyle("ahk_id " . Hwnd) & 0x40000, "the window can be resized")
	_ActPickWeb_Gui.GetClientPos(, , &Width, &Height)
	AssertEqual(460, Width)
	AssertEqual(560, Height)
	AssertEqual(0, _ActPickWeb_Gui.MarginX)
	AssertEqual(0, _ActPickWeb_Gui.MarginY)
	_ActPickWeb_Gui.GetPos(&X, &Y, &OuterWidth, &OuterHeight)
	MonitorGetWorkArea(MonitorGetPrimary(), &Left, &Top, &Right, &Bottom)
	AssertTrue(Abs((X + OuterWidth / 2) - (Left + Right) / 2) <= 8, "centred across: " . X)
	AssertTrue(Abs((Y + OuterHeight / 2) - (Top + Bottom) / 2) <= 24, "centred down: " . Y)

	Placeholder := 0, Controls := 0
	for _, Control in _ActPickWeb_Gui
		Placeholder := Control, Controls += 1
	AssertEqual(1, Controls)
	Placeholder.GetPos(&CX, &CY, &CW, &CH)
	AssertEqual("0,0,460,560", CX . "," . CY . "," . CW . "," . CH, "the page covers the window")
	AssertEqual("", Placeholder.Text)
	AssertEqual(1, F.Creations.Length)
	AssertEqual(Placeholder.Hwnd, F.Creations[1].Parent)
	AssertEqual(F.Environment, F.Creations[1].Environment, "the shared environment is reused")
}
Test("action picker open: the window and the state it publishes (action-picker-ui-open)",
	(*) => TAPW_With(TAPW_Host(), _TAPO_Window))

_TAPO_Browser(F) {
	global _SharedDir, _I18nLocale
	AssertTrue(F.Open(Map("items", [{Type: "heading", Level: 1, Text: "A"}, {Type: "heading", Level: 2, Text: "B"}])))
	Expected := "core,settings,set AreDevToolsEnabled,set AreDefaultContextMenusEnabled,set IsStatusBarEnabled,"
		. "set AreBrowserAcceleratorKeysEnabled,set IsSwipeNavigationEnabled,subscribe message,subscribe navigation,"
		. "map,seed,navigate,fill,focus 0"
	Seen := ""
	for Entry in F.Browser.Log
		Seen .= (Seen = "" ? "" : ",") . Entry
	AssertEqual(Expected, Seen, "the browser is locked down and wired before the page loads")
	for Name, Value in F.Browser.Preferences.Values
		AssertFalse(Value, "the page must not offer " . Name)
	AssertEqual("ergopti.actionpicker", F.Browser.Mapping[1])
	AssertEqual(_SharedDir, F.Browser.Mapping[2])
	AssertEqual(1, F.Browser.Mapping[3])
	Prefix := "https://ergopti.actionpicker/ui/action_picker/index.html?cb="
	AssertEqual(Prefix, SubStr(F.Browser.Url, 1, StrLen(Prefix)))
	AssertTrue(IsInteger(SubStr(F.Browser.Url, StrLen(Prefix) + 1)), "a fresh document each launch")
	Seed := "window.__i18n_base='https://ergopti.actionpicker/core/i18n/data/locales/';window._i18n_locale='"
		. _I18nLocale . "';window.__ergopti_reading="
	AssertEqual(Seed, SubStr(F.Browser.Seed, 1, StrLen(Seed)))
	AssertEqual(1, F.Logged("SUCCESS", "Action picker shown via WebView2 (2 item(s))."))
	AssertTrue(_ReadingPrefsViews.Has(ObjPtr(F.Browser)), "a later reading choice reaches the open page")
}
Test("action picker open: the browser settings, mapping, seed and page (action-picker-ui-open)",
	(*) => TAPW_With(TAPW_Host(), _TAPO_Browser))

_TAPO_Unavailable(F) {
	global _VendorDir, _ActPickWeb_Gui, _ActPickWeb_SessionEpoch
	_VendorDir := F.Vendor . "\missing"
	Shown := [], Epoch := _ActPickWeb_SessionEpoch
	TestMsgBoxResponder((Text, Title, Options) => (Shown.Push(Text), ""))
	try AssertFalse(F.Open())
	finally TestMsgBoxResponder("")
	AssertEqual(1, Shown.Length)
	AssertEqual(1, F.Logged("ERROR", "The action picker cannot open"))
	AssertEqual(0, F.Creations.Length)
	AssertEqual(0, _ActPickWeb_Gui)
	AssertEqual(Epoch, _ActPickWeb_SessionEpoch)
}
Test("action picker open: without WebView2 it refuses and opens nothing (action-picker-ui-open)",
	(*) => TAPW_With(TAPW_Host(), _TAPO_Unavailable))

_TAPO_CreateFails(F) {
	global _ActPickWeb_Gui, _ActPickWeb_ResetDone, _ActPickWeb_OnConfirm, _ActPickWeb_SessionEpoch
	Hwnds := [], Shown := []
	Explode() {
		global _ActPickWeb_Gui
		Hwnds.Push(_ActPickWeb_Gui.Hwnd)
		throw Error("boom")
	}
	F.CreateHook := Explode
	Epoch := _ActPickWeb_SessionEpoch
	TestMsgBoxResponder((Text, Title, Options) => (Shown.Push(Text), ""))
	try AssertFalse(F.Open())
	finally TestMsgBoxResponder("")
	AssertEqual(1, F.Logged("ERROR", "WebView2 create failed: boom."))
	AssertEqual(1, F.Logged("ERROR", "The action picker cannot open: WebView2 is required (boom)."))
	AssertEqual(1, Shown.Length, "the user is told once")
	AssertFalse(DllCall("IsWindow", "Ptr", Hwnds[1]), "no empty window stays")
	AssertEqual(0, _ActPickWeb_Gui)
	AssertEqual(0, _ActPickWeb_OnConfirm)
	AssertTrue(_ActPickWeb_ResetDone)
	AssertEqual(Epoch + 2, _ActPickWeb_SessionEpoch)
}
Test("action picker open: a browser that cannot be created is refused in words (action-picker-ui-open)",
	(*) => TAPW_With(TAPW_Host(), _TAPO_CreateFails))

_TAPO_ClosedThenFails(F) {
	global _ActPickWeb_Gui
	Shown := []
	Explode() {
		_ActPickWeb_Close()
		throw Error("late")
	}
	F.CreateHook := Explode
	TestMsgBoxResponder((Text, Title, Options) => (Shown.Push(Text), ""))
	try AssertTrue(F.Open(), "the user closed it: nothing was refused")
	finally TestMsgBoxResponder("")
	AssertEqual(0, Shown.Length)
	AssertEqual(0, F.Logged("ERROR", "late"))
	AssertEqual(0, _ActPickWeb_Gui)
}
Test("action picker open: a failure after the user closed stays silent (action-picker-ui-open)",
	(*) => TAPW_With(TAPW_Host(), _TAPO_ClosedThenFails))

; A close while the browser answers one call: nothing later is asked of it and
; the browser is closed again.
_TAPO_ClosedAt(Step, Forbidden, F) {
	global _ActPickWeb_Gui, _ActPickWeb_Controller, _ActPickWeb_MsgSub, _ActPickWeb_NavSub
	Hwnds := []
	Cancel() {
		global _ActPickWeb_Gui
		Hwnds.Push(_ActPickWeb_Gui.Hwnd)
		_ActPickWeb_Close()
	}
	if Step == "create"
		F.CreateHook := Cancel
	else
		F.Browser.Hooks[Step] := Cancel
	AssertTrue(F.Open(), "closing during " . Step . " consumes the request")
	AssertEqual(1, Hwnds.Length, "the step was reached: " . Step)
	for Name in Forbidden
		AssertEqual(0, F.Browser.Count(Name), "after " . Step . " the host must not " . Name)
	AssertEqual(1, F.Browser.Count("close controller"), "the browser built for it is closed at " . Step)
	AssertEqual(0, _ActPickWeb_Gui)
	AssertFalse(IsSet(_ActPickWeb_Controller), "nothing is published after " . Step)
	AssertFalse(IsSet(_ActPickWeb_MsgSub))
	AssertFalse(IsSet(_ActPickWeb_NavSub))
	AssertFalse(DllCall("IsWindow", "Ptr", Hwnds[1]), "the window is destroyed at " . Step)
	AssertEqual(0, F.Logged("SUCCESS", "Action picker shown"))
}
for _TAPO_Case in [["create", ["core"]], ["core", ["settings", "subscribe message"]],
		["settings", ["set AreDevToolsEnabled"]], ["set AreDevToolsEnabled", ["set AreDefaultContextMenusEnabled"]],
		["set AreDefaultContextMenusEnabled", ["set IsStatusBarEnabled"]],
		["set IsStatusBarEnabled", ["set AreBrowserAcceleratorKeysEnabled"]],
		["set AreBrowserAcceleratorKeysEnabled", ["set IsSwipeNavigationEnabled"]],
		["set IsSwipeNavigationEnabled", ["subscribe message"]], ["subscribe message", ["subscribe navigation"]],
		["subscribe navigation", ["map"]], ["map", ["seed"]], ["seed", ["navigate"]]]
	Test("action picker open: closed during " . _TAPO_Case[1] . " leaves nothing (action-picker-ui-open)",
		((Step, Forbidden) => (*) => TAPW_With(TAPW_Host(), _TAPO_ClosedAt.Bind(Step, Forbidden)))(_TAPO_Case*))

; A close after the references are published: the reset owns them.
_TAPO_ClosedAfterPublication(Step, Forbidden, F) {
	global _ActPickWeb_Gui
	F.Browser.Hooks[Step] := () => _ActPickWeb_Close()
	AssertTrue(F.Open())
	for Name in Forbidden
		AssertEqual(0, F.Browser.Count(Name), "after " . Step . " the host must not " . Name)
	AssertEqual(1, F.Browser.Count("close controller"), "closed once")
	AssertEqual(0, _ActPickWeb_Gui)
	AssertEqual(0, F.Logged("SUCCESS", "Action picker shown"))
}
for _TAPO_Case in [["navigate", ["fill"]], ["fill", ["focus 0"]], ["focus 0", []]]
	Test("action picker open: closed during " . _TAPO_Case[1] . " is not reported shown (action-picker-ui-open)",
		((Step, Forbidden) => (*) => TAPW_With(TAPW_Host(), _TAPO_ClosedAfterPublication.Bind(Step, Forbidden)))(_TAPO_Case*))

; A browser that refuses one cosmetic or navigation call still opens the picker.
_TAPO_Tolerated(Step, F) {
	global _ActPickWeb_Gui
	F.Browser.Fail[Step] := Error("refused " . Step)
	AssertTrue(F.Open())
	AssertTrue(IsObject(_ActPickWeb_Gui), "the picker stays open when " . Step . " is refused")
	AssertEqual(1, F.Browser.Count("fill"), "the page is still laid out after " . Step)
}
for _TAPO_Step in ["settings", "set AreDevToolsEnabled", "map", "seed", "navigate"]
	Test("action picker open: a refused " . _TAPO_Step . " is tolerated (action-picker-ui-open)",
		((Step) => (*) => TAPW_With(TAPW_Host(), _TAPO_Tolerated.Bind(Step)))(_TAPO_Step))

_TAPO_SubscriptionRefused(Step, F) {
	global _ActPickWeb_Gui, _ActPickWeb_SubscriptionOwner, _ActPickWeb_RetiredHosts, _ActPickWeb_ResetDone
	Failure := Error("no " . Step)
	Hwnds := []
	Note() {
		global _ActPickWeb_Gui
		Hwnds.Push(_ActPickWeb_Gui.Hwnd)
	}
	F.Browser.Hooks[Step] := Note
	F.Browser.Fail[Step] := Failure
	Caught := 0
	try F.Open()
	catch Error as Seen
		Caught := Seen
	AssertEqual(Failure, Caught, "the browser's own error reaches the caller")
	AssertEqual(0, _ActPickWeb_Gui)
	AssertEqual(0, _ActPickWeb_SubscriptionOwner)
	AssertEqual(0, _ActPickWeb_RetiredHosts.Length, "the failed browser is fully retired")
	AssertTrue(_ActPickWeb_ResetDone)
	AssertEqual(1, F.Browser.Count("close controller"))
	AssertFalse(DllCall("IsWindow", "Ptr", Hwnds[1]), "the window of a failed opening is destroyed")
}
for _TAPO_Step in ["subscribe message", "subscribe navigation"]
	Test("action picker open: a refused " . _TAPO_Step . " closes the half-built picker (action-picker-ui-open)",
		((Step) => (*) => TAPW_With(TAPW_Host(), _TAPO_SubscriptionRefused.Bind(Step)))(_TAPO_Step))

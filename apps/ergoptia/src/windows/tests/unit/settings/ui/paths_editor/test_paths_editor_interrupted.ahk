; tests/unit/settings/ui/paths_editor/test_paths_editor_interrupted.ahk

; ==============================================================================
; MODULE: Folders Editor Interrupted Opening Tests
; DESCRIPTION:
; What an opening leaves when the window closes, is replaced or is retired at
; each step of it, and what a request does with the debts of an earlier one.
;
; FEATURES & RATIONALE:
; 1. Every call the opening makes to the browser is one recorded step, and the
;    interruption happens inside the step, as a message pumped there does.
; 2. The harness is that of test_paths_editor_opening.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

; The steps of a whole opening, in order, each named by how it starts.
global _PEI_Order := ["create", "view", "settings", "AreDevToolsEnabled", "AreDefaultContextMenusEnabled",
	"IsStatusBarEnabled", "AreBrowserAcceleratorKeysEnabled", "IsSwipeNavigationEnabled", "message",
	"navigation", "map ", "seed ", "go ", "fill", "focus"]

; A browser that also records its own creation and what is read from it.
_PEI_Browser(World) {
	World.steps.Push("create")
	Controller := _PEO_Controller(World.steps, World.HasOwnProp("closeFails"))
	View := Controller.CoreWebView2, Settings := View.Settings
	Controller.DefineProp("CoreWebView2", { Get: (*) => (World.steps.Push("view"), View) })
	View.DefineProp("Settings", { Get: (*) => (World.steps.Push("settings"), Settings) })
	View.Source := "https://page.test"
	World.view := View
	return Controller
}

; Runs Act once, inside the first step that starts with At.
_PEI_At(World, At, Act) {
	Fired := false
	Record(Self, Step) {
		Array.Prototype.Push.Call(Self, Step)
		if !Fired && InStr(Step, At) == 1 {
			Fired := true
			Act.Call()
		}
	}
	World.steps.DefineProp("Push", { Call: Record })
}

; The opening went as far as the step Last, then only closed its browser.
_PEI_AssertStopped(World, Last) {
	global _PEI_Order
	for Index, Name in _PEI_Order {
		AssertTrue(World.steps.Length >= Index && InStr(World.steps[Index], Name) == 1,
			"step " . Index . " is " . Name . ": " . _PEO_Join(World.steps))
		if Name == Last {
			AssertEqual(Index + 1, World.steps.Length, "nothing follows « " . Last . " »: " . _PEO_Join(World.steps))
			AssertEqual("close", World.steps[Index + 1])
			return
		}
	}
}

_PEI_Alive(World) => DllCall("IsWindow", "Ptr", World.placeholder)

; What an earlier opening still owes: a browser to close and a window to destroy.
_PEI_Debt(Controller, Window := _PEB_Window()) => { gui: Window, controller: Controller, view: 0, epoch: 0,
	message: 0, navigation: 0, in_flight: false, retired: true, closing: false, closed: false, destroy: true }

; Makes the next editor window with some of its own methods replaced.
_PEI_Window(World, Methods) {
	Make(Options, Title) {
		Window := Gui(Options, WindowTitle(Title))
		for Name, Method in Methods
			Window.DefineProp(Name, { Call: Method })
		return World.window := Window
	}
	World.seams.Stub(Gui_Create, Make)
}





; What the driver holds of the editor as it starts, read while it loads.
global _PEI_Boot := [_PathsEdWeb_Gui, _PathsEdWeb_ResetDone, _PathsEdWeb_SessionEpoch,
	_PathsEdWeb_SubscriptionOwner, _PathsEdWeb_RetiredHosts.Length]

_PEI_FreshDriver() {
	global _PEI_Boot
	for Value in _PEI_Boot
		AssertEqual(0, Value, "no editor is open, retired or owed: value " . A_Index)
}
Test("paths interruption: a driver that starts has no editor", _PEI_FreshDriver)





; ================================
; ================================
; ======= 2/ Closed inside =======
; ================================
; ================================

_PEI_ClosedAt(Last, World) {
	global _PathsEdWeb_Gui, _PathsEdWeb_Controller, _PathsEdWeb_WebView, _PathsEdWeb_RetiredHosts
	_PEI_At(World, Last, () => _PathsEdWeb_Close())
	AssertEqual(true, _PathsEdWeb_TryOpen(), "a closed window is no refusal")
	_PEI_AssertStopped(World, Last)
	AssertFalse(_PEI_Alive(World), "the window is gone")
	AssertEqual(0, _PathsEdWeb_Gui)
	AssertFalse(IsSet(_PathsEdWeb_Controller) || IsSet(_PathsEdWeb_WebView))
	AssertEqual(0, _PathsEdWeb_RetiredHosts.Length)
	AssertEqual("", _PEO_Join(World.lines), "the opening is not told as a success")
	AssertEqual(0, World.said.Length)
}
for _PEI_Last in _PEI_Order
	Test("paths interruption: a window closed during « " . Trim(_PEI_Last) . " » stops there",
		_PEO_With.Bind(_PEI_Browser, _PEI_ClosedAt.Bind(_PEI_Last)))

; A reload retires the session but leaves the window to its opener.
_PEI_RetiredWhileShown(World) {
	Shown := [], Asked := [], Handle := 0
	Show(Self, Options) {
		Shown.Push(Options), Handle := Self.Hwnd
		Gui.Prototype.Show.Call(Self, Options)
		_PathsEdWeb_Reset()
	}
	_PEI_Window(World, Map("Show", Show))
	World.seams.Stub(WebView_SharedEnvironment, (Loader) => Asked.Push(Loader))
	AssertEqual(true, _PathsEdWeb_TryOpen())
	AssertEqual(1, Shown.Length)
	AssertEqual("w720 h440 Center", Shown[1])
	AssertEqual(0, Asked.Length, "no browser is asked for")
	AssertFalse(DllCall("IsWindow", "Ptr", Handle), "the retained window is destroyed by its opener")
}
Test("paths interruption: a session retired while its window appears leaves no window",
	_PEO_With.Bind(_PEI_Browser, _PEI_RetiredWhileShown))

; @param Fails {Boolean} Whether the environment is refused after the session ended.
_PEI_RetiredByEnvironment(Fails, World) {
	Answer(Loader) {
		_PathsEdWeb_Reset()
		if Fails
			throw Error("too late")
		return "environment"
	}
	World.seams.Stub(WebView_SharedEnvironment, Answer)
	AssertEqual(true, _PathsEdWeb_TryOpen())
	AssertEqual(0, World.placeholder, "no browser is created for a retired session")
	AssertEqual("", _PEO_Join(World.lines), "and there is none to clean up")
	AssertEqual(0, World.said.Length)
}
for _PEI_Fails in [false, true]
	Test("paths interruption: a session retired during the environment, " . (_PEI_Fails ? "refused" : "ready"),
		_PEO_With.Bind(_PEI_Browser, _PEI_RetiredByEnvironment.Bind(_PEI_Fails)))

_PEI_ClosedWhileLogged(World) {
	World.seams.Stub(LoggerError, (Tag, *) => (World.lines.Push(Tag), _PathsEdWeb_Close()))
	AssertEqual(true, _PathsEdWeb_TryOpen())
	AssertEqual("PathsEditor`n", _PEO_Join(World.lines))
	AssertEqual(0, World.said.Length, "a window already closed needs no explanation")
}
Test("paths interruption: a window closed while its failure is logged is not explained",
	_PEO_With.Bind(_PEO_NoBrowser, _PEI_ClosedWhileLogged))





; ========================================
; ========================================
; ======= 3/ Another owner's place =======
; ========================================
; ========================================

; Another opening holds the browser's place: this one takes nothing from it.
_PEI_PlaceTaken(World) {
	global _PathsEdWeb_SubscriptionOwner
	Other := { name: "other" }
	Take() {
		global _PathsEdWeb_SubscriptionOwner
		_PathsEdWeb_SubscriptionOwner := Other
	}
	_PEI_At(World, "IsSwipeNavigationEnabled", Take)
	try {
		AssertEqual(true, _PathsEdWeb_TryOpen())
		_PEI_AssertStopped(World, "IsSwipeNavigationEnabled")
		AssertTrue(_PathsEdWeb_SubscriptionOwner == Other)
	} finally _PathsEdWeb_SubscriptionOwner := 0
}
Test("paths interruption: a place already taken is left to its owner",
	_PEO_With.Bind(_PEI_Browser, _PEI_PlaceTaken))

_PEI_FailureWithoutPlace(World) {
	global _PathsEdWeb_SubscriptionOwner
	Other := { name: "other" }
	_PathsEdWeb_SubscriptionOwner := Other
	try {
		AssertEqual(true, _PathsEdWeb_TryOpen())
		AssertTrue(_PathsEdWeb_SubscriptionOwner == Other)
		AssertEqual(0, World.said.Length, "the owner speaks for itself")
	} finally _PathsEdWeb_SubscriptionOwner := 0
}
Test("paths interruption: a failed browser takes no place from its owner",
	_PEO_With.Bind(_PEO_NoBrowser, _PEI_FailureWithoutPlace))

; @param Lost {String} What the opening no longer has when it would publish.
_PEI_LostBeforePublishing(Lost, World) {
	Lose() {
		global _PathsEdWeb_SubscriptionOwner, _PathsEdWeb_Gui
		if Lost == "place"
			_PathsEdWeb_SubscriptionOwner := 0
		else
			_PathsEdWeb_Gui := 0
	}
	_PEI_At(World, "map ", Lose)
	AssertEqual(true, _PathsEdWeb_TryOpen())
	_PEI_AssertStopped(World, "map ")
	AssertFalse(_PEI_Alive(World), "its own window does not stay on the screen")
}
for _PEI_Lost in ["place", "window"]
	Test("paths interruption: an opening that lost its " . _PEI_Lost . " publishes nothing",
		_PEO_With.Bind(_PEI_Browser, _PEI_LostBeforePublishing.Bind(_PEI_Lost)))





; =====================================
; =====================================
; ======= 4/ Refused retirement =======
; =====================================
; =====================================

; Windows refuses to destroy the failed window: it stays owed, tried once per
; request, and the user is not told of a failure that still shows a window.
_PEI_WindowStays(World) {
	global _PathsEdWeb_RetiredHosts
	Tries := []
	_PEI_Window(World, Map("Destroy", (*) => Tries.Push(1)))
	AssertEqual(true, _PathsEdWeb_TryOpen())
	AssertEqual(1, Tries.Length)
	AssertEqual(0, World.said.Length)
	AssertEqual("ERROR|PathsEditor|WebView2 create failed: no browser process.`n"
		. "WARNING|PathsEditor|Browser retirement remains pending (error_type=Error).`n", _PEO_Join(World.lines))
	AssertEqual(1, _PathsEdWeb_RetiredHosts.Length, "a window still there stays owed")
	World.window.DeleteProp("Destroy")
	_PathsEdWeb_RetryRetiredHosts()
	AssertEqual(0, _PathsEdWeb_RetiredHosts.Length)
}
Test("paths interruption: a failed window that will not go stays owed",
	_PEO_With.Bind(_PEO_NoBrowser, _PEI_WindowStays))

; The place of the failed window is lost before its reset: the opener retires it.
_PEI_FailedWindowReplaced(World) {
	Lose(*) {
		global _PathsEdWeb_Gui
		_PathsEdWeb_Gui := 0
		return 0
	}
	Destroyed := []
	Destroy(Self) {
		Destroyed.Push(1)
		Gui.Prototype.Destroy.Call(Self)
	}
	_PEI_Window(World, Map("Destroy", Destroy))
	World.seams.Stub(_PathsEdWeb_Reset, Lose)
	AssertEqual(true, _PathsEdWeb_TryOpen())
	AssertEqual(1, Destroyed.Length)
	AssertEqual(0, World.said.Length)
}
Test("paths interruption: a failed window that was replaced is still destroyed",
	_PEO_With.Bind(_PEO_NoBrowser, _PEI_FailedWindowReplaced))

; The user's close ends the failed session just before the opener would: only
; the one that ended it may explain the failure.
_PEI_FailedWindowClosed(World) {
	Native := Func.Prototype.GetMethod("Call")
	World.seams.Stub(_PathsEdWeb_Reset, (Window, *) => Native(_PathsEdWeb_Reset, Window))
	AssertEqual(true, _PathsEdWeb_TryOpen())
	AssertEqual(0, World.said.Length)
}
Test("paths interruption: a failed window the user closed first is not explained",
	_PEO_With.Bind(_PEO_NoBrowser, _PEI_FailedWindowClosed))

; A reload retires the host between the opener's own look at it and its reset:
; the reload keeps the window, and the opener must not take it away.
_PEI_ReloadKeepsWindow(World) {
	global _PathsEdWeb_RetiredHosts
	World.closeFails := true
	Refuse(*) {
		throw Error("no messages")
	}
	_PEI_At(World, "IsSwipeNavigationEnabled",
		() => World.view.DefineProp("WebMessageReceived", { Call: Refuse }))
	Native := Func.Prototype.GetMethod("Call")
	World.seams.Stub(_PathsEdWeb_Reset, (*) => (Native(_PathsEdWeb_Reset), 0))
	AssertThrows(() => _PathsEdWeb_TryOpen())
	AssertEqual(1, _PathsEdWeb_RetiredHosts.Length)
	AssertFalse(_PathsEdWeb_RetiredHosts[1].destroy)
	AssertTrue(DllCall("IsWindowVisible", "Ptr", _PathsEdWeb_RetiredHosts[1].gui.Hwnd))
	World.controller.CloseFails := false
	World.seams.Restore()
	_PathsEdWeb_Close()
	AssertFalse(_PEI_Alive(World))
	AssertEqual(0, _PathsEdWeb_RetiredHosts.Length)
}
Test("paths interruption: a reload during a failed opening keeps the window",
	_PEO_With.Bind(_PEI_Browser, _PEI_ReloadKeepsWindow))





; ====================================
; ====================================
; ======= 5/ A request's debts =======
; ====================================
; ====================================

_PEI_DebtSettledFirst(World) {
	global _PathsEdWeb_RetiredHosts
	Owed := _PET_Controller()
	_PathsEdWeb_RetiredHosts.Push(_PEI_Debt(Owed))
	World.seams.Stub(WebView_UnavailableReason, (*) => "no runtime")
	AssertEqual(false, _PathsEdWeb_TryOpen())
	AssertEqual(1, Owed.Closed, "a browser still owed is closed by the next request, even a refused one")
	AssertEqual(0, _PathsEdWeb_RetiredHosts.Length)
}
Test("paths interruption: the next request settles what is owed",
	_PEO_With.Bind(_PEI_Browser, _PEI_DebtSettledFirst))

_PEI_OvertakenByDebt(World) {
	global _PathsEdWeb_RetiredHosts, _PathsEdWeb_Gui
	Owed := _PET_Controller()
	Overtake(*) {
		global _PathsEdWeb_SessionEpoch
		_PathsEdWeb_SessionEpoch += 1
	}
	Owed.DefineProp("Close", { Call: Overtake })
	_PathsEdWeb_RetiredHosts.Push(_PEI_Debt(Owed))
	AssertEqual(true, _PathsEdWeb_TryOpen(), "a newer request consumed this one")
	AssertEqual(0, World.placeholder, "this one opens no second window")
	AssertEqual(0, _PathsEdWeb_Gui)
}
Test("paths interruption: a request overtaken while it settles opens nothing",
	_PEO_With.Bind(_PEI_Browser, _PEI_OvertakenByDebt))

; An editor closed earlier in the session opens again, whole.
_PEI_OpensAgain(World) {
	global _PathsEdWeb_ResetDone, _PathsEdWeb_SessionEpoch, _PathsEdWeb_Gui
	_PathsEdWeb_ResetDone := true
	Before := _PathsEdWeb_SessionEpoch
	Dressed := []
	World.seams.Stub(WebView_DressWindow, (Window) => Dressed.Push([Window, DllCall("IsWindowVisible", "Ptr", Window.Hwnd)]))
	AssertEqual(true, _PathsEdWeb_TryOpen())
	AssertEqual("SUCCESS|PathsEditor|Config-folder editor shown via WebView2.`n", _PEO_Join(World.lines))
	AssertEqual(Before + 1, _PathsEdWeb_SessionEpoch, "a new session")
	AssertEqual(1, Dressed.Length)
	AssertTrue(Dressed[1][1] == _PathsEdWeb_Gui && !Dressed[1][2], "it has its colors before it appears")
	AssertEqual(0, _PathsEdWeb_Gui.MarginX)
	AssertEqual(0, _PathsEdWeb_Gui.MarginY)
	AssertEqual("", ControlGetText(World.placeholder), "nothing is written under the page")
	World.steps.Length := 0
	ReadingPrefs_PushToOpen()
	AssertEqual(1, World.steps.Length, "a new reading choice reaches the open editor")
	AssertEqual(1, InStr(World.steps[1], "run "))
}
Test("paths interruption: an editor closed before opens again whole",
	_PEO_With.Bind(_PEI_Browser, _PEI_OpensAgain))

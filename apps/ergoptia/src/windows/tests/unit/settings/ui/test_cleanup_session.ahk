; tests/unit/settings/ui/test_cleanup_session.ahk

; ==============================================================================
; MODULE: Configuration Cleanup Session Tests
; DESCRIPTION:
; What the cleanup page is told after each scan, which of its messages act, the
; exact payload it receives and what the window does with a message or a close.
;
; FEATURES & RATIONALE:
; 1. The scan and the file reads are passive answers; no file is rewritten.
; 2. The window's page and native window are recording objects.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Harness =================
; ====================================
; ====================================

_CUS_Scan(Status, Source, Count) {
	Keys := []
	loop Count
		Keys.Push(Map("section", "s", "key", "k" . A_Index, "value", "v"))
	return Map("status", Status, "source", Source, "keys", Keys)
}

_CUS_Read(Images, Path) => Images.RemoveAt(1)

; A session whose last scan is ready with Count keys.
_CUS_Ready(Count := 1) {
	Session := ConfigCleanupSession("cus.toml")
	Session.Refresh(_CUS_Read.Bind(["img", "img"]), (*) => _CUS_Scan("ok", "img", Count))
	return Session
}





; ====================================
; ====================================
; ======= 2/ Scan states =============
; ====================================
; ====================================

_CUS_State(Before, After, Status, Source, Count, Expected) {
	Session := ConfigCleanupSession("cus.toml")
	State := Session.Refresh(_CUS_Read.Bind([Before, After]), (*) => _CUS_Scan(Status, Source, Count))
	AssertEqual(Expected, State["status"])
	AssertEqual(Count, State["keys"].Length)
	AssertEqual("dialog.unused_keys.reason.unreadable", State["reason_key"])
	AssertEqual(Expected == "ready" || Expected == "empty" ? Source : "", Session.Source,
		"only an accepted image can be cleaned")
}
Test("cleanup state: a stable scan with keys is ready", _CUS_State.Bind("a", "a", "ok", "a", 2, "ready"))
Test("cleanup state: a stable scan without keys is empty", _CUS_State.Bind("a", "a", "ok", "a", 0, "empty"))
Test("cleanup state: an edit during the scan is changed", _CUS_State.Bind("a", "b", "ok", "b", 1, "changed"))
Test("cleanup state: a scan of another image is changed", _CUS_State.Bind("a", "a", "ok", "b", 1, "changed"))
Test("cleanup state: a failed scan is failed", _CUS_State.Bind("a", "a", "unreadable", "a", 0, "failed"))

_CUS_CloseDuring(Step) {
	Session := ConfigCleanupSession("cus.toml")
	Calls := []
	Visit(Name, Answer) {
		Calls.Push(Name)
		if Calls.Length == Step
			Session.Close()
		return Answer
	}
	AssertEqual(0, Session.Refresh((Path) => Visit("read", "a"), (Path) => Visit("find", _CUS_Scan("ok", "a", 1))))
	AssertEqual(Step, Calls.Length, "a closed window stops reading")
	AssertEqual("empty", Session.State["status"])
	AssertEqual(0, Session.Scan)
	AssertEqual(0, Session.Refresh((Path) => Visit("read", "a")))
	AssertEqual(Step, Calls.Length)
}
for _CUS_Step in [1, 2, 3]
	Test("cleanup state: a close during I/O step " . _CUS_Step . " publishes nothing",
		_CUS_CloseDuring.Bind(_CUS_Step))





; ====================================
; ====================================
; ======= 3/ Page messages ===========
; ====================================
; ====================================

_CUS_Ignored(Message) {
	Session := _CUS_Ready()
	if Message is Map && Message.Get("session", "") == "{token}"
		Message := Map("action", Message["action"], "session", Session.Token)
	AssertEqual(0, Session.Handle(Message))
	AssertFalse(Session.Closed)
	AssertEqual("ready", Session.State["status"])
	AssertEqual(1, Session.State["keys"].Length)
}
Test("cleanup message: an unknown string is ignored", _CUS_Ignored.Bind("refresh"))
Test("cleanup message: a number is ignored", _CUS_Ignored.Bind(1))
Test("cleanup message: a clean without a token is ignored", _CUS_Ignored.Bind(Map("action", "clean")))
Test("cleanup message: a clean with a number token is ignored",
	_CUS_Ignored.Bind(Map("action", "clean", "session", 0)))
Test("cleanup message: a close of another session is ignored",
	_CUS_Ignored.Bind(Map("action", "close", "session", "stale")))
Test("cleanup message: an unknown action is ignored",
	_CUS_Ignored.Bind(Map("action", "delete", "session", "{token}")))
Test("cleanup message: a missing action is ignored", _CUS_Ignored.Bind(Map("action", "", "session", "{token}")))

_CUS_Closes(UseToken) {
	Session := _CUS_Ready()
	AssertEqual(0, Session.Handle(Map("action", "close", "session", UseToken ? Session.Token : "")))
	AssertTrue(Session.Closed)
	AssertEqual(0, Session.Scan)
}
Test("cleanup message: the page's close closes its session", _CUS_Closes.Bind(true))
Test("cleanup message: a close sent before the page learned its token closes too", _CUS_Closes.Bind(false))

_CUS_ReadyAndBusy() {
	Session := _CUS_Ready()
	AssertEqual(Session.State, Session.Handle("ready"), "a reloaded page gets the held preview")
	Session.Busy := true
	AssertEqual(0, Session.Handle("ready"))
	AssertEqual(0, Session.Handle(Map("action", "close", "session", Session.Token)))
	AssertFalse(Session.Closed)
}
Test("cleanup message: ready replays the preview, and nothing acts while a cleanup runs", _CUS_ReadyAndBusy)

_CUS_Tokens() {
	First := ConfigCleanupSession("a"), Second := ConfigCleanupSession("b")
	AssertEqual(First.Token + 1, Integer(Second.Token), "each window has its own token")
	AssertEqual(Second.Token, Second.State["session"])
	AssertEqual("b", Second.State["path"])
	AssertEqual("empty", Second.State["status"])
}
Test("cleanup message: every session is numbered apart", _CUS_Tokens)

_CUS_Json() {
	Session := ConfigCleanupSession('C:\a "b".toml')
	Head := '{"session":' . JsonStringLiteral(Session.Token) . ',"path":' . JsonStringLiteral('C:\a "b".toml')
	AssertEqual(Head . ',"status":"empty","keys":[],"removed":0}', Session.Json())
	Session.State["status"] := "removed", Session.State["backup"] := "B"
	Session.State["reason_key"] := "R", Session.State["removed"] := 3
	Session.State["keys"] := [Map("section", "s1", "key", "k1", "value", "v1", "private", "x"),
		Map("section", "s2", "key", "k2", "value", "v2")]
	AssertEqual(Head . ',"status":"removed","backup":"B","reason_key":"R","keys":['
		. '{"section":"s1","key":"k1","value":"v1"},{"section":"s2","key":"k2","value":"v2"}],"removed":3}',
		Session.Json())
}
Test("cleanup payload: the page receives exactly the contract fields", _CUS_Json)





; ====================================
; ====================================
; ======= 4/ Window ==================
; ====================================
; ====================================

class _CUS_Gui {
	__New() {
		this.Hidden := 0
	}
	Hide() {
		this.Hidden += 1
	}
}

_CUS_Host(Scripts) {
	Host := ConfigCleanupWindow()
	Host.Session := _CUS_Ready()
	Host.DefineProp("Eval", { Call: (Self, Js) => Scripts.Push(Js) })
	return Host
}

_CUS_DeliverSends() {
	Scripts := []
	Host := _CUS_Host(Scripts)
	Host.Deliver("ready")
	AssertEqual(1, Scripts.Length)
	AssertEqual("window.receiveConfigCleanup(" . Host.Session.Json() . ")", Scripts[1])
	Host.Deliver("unknown")
	AssertEqual(1, Scripts.Length, "an ignored message sends nothing")
	Host.Deliver(Map("action", "close", "session", Host.Session.Token))
	AssertEqual(1, Scripts.Length)
	AssertTrue(Host.Cancelled, "a closed session closes its window")
	Host.Deliver("ready")
	Host._DeliverNow("ready")
	AssertEqual(1, Scripts.Length, "a closing window takes no more messages")
}
Test("cleanup window: an accepted message is answered and a close retires the window", _CUS_DeliverSends)

_CUS_ResetIgnores() {
	Scripts := []
	Host := _CUS_Host(Scripts)
	Host.ResetDone := true
	Host.Deliver("ready")
	Host._DeliverNow("ready")
	AssertEqual(0, Scripts.Length)
}
Test("cleanup window: a torn down window answers nothing", _CUS_ResetIgnores)

_CUS_CloseWhileBuilding() {
	Previous := ConfigCleanupWindow.Current
	Host := _CUS_Host([])
	Window := _CUS_Gui()
	try {
		ConfigCleanupWindow.Current := Host
		Host.Building := true
		Host.Gui := Window
		Host.Close()
		AssertEqual(1, Window.Hidden, "the window disappears at once")
		AssertTrue(Host.Session.Closed)
		AssertTrue(Host.Cancelled)
		AssertEqual(Host, ConfigCleanupWindow.Current, "it stays owned until the build returns")
		AssertFalse(ConfigCleanupWindow.Open("cus.toml"))
		Host.Cancelled := false
		AssertFalse(ConfigCleanupWindow.Open("cus.toml"), "a window still building is not presented")
	} finally {
		Host.Gui := 0
		ConfigCleanupWindow.Current := Previous
	}
}
Test("cleanup window: a close during the native build hides and keeps the owner", _CUS_CloseWhileBuilding)

class _CUS_StuckGui {
	Hide() {
		throw Error("the window is gone")
	}
}

_CUS_CloseWhileStuck() {
	Previous := ConfigCleanupWindow.Current
	Host := _CUS_Host([])
	try {
		ConfigCleanupWindow.Current := Host
		Host.Building := true
		Host.Gui := _CUS_StuckGui()
		Lines := CoreCapturedLog(() => Host.Close())
		AssertEqual(1, CoreCapturedLogCount(Lines, "WARNING", "could not be hidden: the window is gone."),
			"the refusal is told once, with its reason")
		AssertTrue(Host.Session.Closed, "and the session still ends")
		AssertEqual(Host, ConfigCleanupWindow.Current, "the build still has to release it")
	} finally {
		Host.Gui := 0
		ConfigCleanupWindow.Current := Previous
	}
}
Test("cleanup window: a window that cannot be hidden is logged and still closes", _CUS_CloseWhileStuck)

_CUS_CloseOtherOwner() {
	Previous := ConfigCleanupWindow.Current
	Host := _CUS_Host([]), Successor := _CUS_Host([])
	try {
		ConfigCleanupWindow.Current := Successor
		Host.Close()
		AssertEqual(Successor, ConfigCleanupWindow.Current, "an old window never releases its successor")
		Successor.Close()
		AssertEqual(0, ConfigCleanupWindow.Current)
	} finally ConfigCleanupWindow.Current := Previous
}
Test("cleanup window: closing releases only its own place", _CUS_CloseOtherOwner)

_CUS_FakeBuild(Built, Cancel, Self) {
	Self.Gui := _CUS_Gui()
	Self.Gui.DefineProp("OnEvent", { Call: (*) => 0 })
	if Cancel
		Self.Cancelled := true
	return Built
}

; Opens the window with a browser that answers Built, or closes during creation.
_CUS_Open(Built, Cancel) {
	Seams := _TXM_Seams()
	Proto := ConfigCleanupWindow.Prototype
	Own := Proto.GetOwnPropDesc("_Build")
	Saved := ConfigCleanupWindow.Current
	Opened := ""
	try {
		ConfigCleanupWindow.Current := 0
		Seams.Stub(WebView_RequireAvailable, (*) => true)
		Proto.DefineProp("_Build", { Call: _CUS_FakeBuild.Bind(Built, Cancel) })
		Opened := ConfigCleanupWindow.Open("cus.toml")
	} finally {
		Seams.Restore()
		Proto.DefineProp("_Build", Own)
		ConfigCleanupWindow.Current := Saved
	}
	return Opened
}

_CUS_Opens() {
	AssertEqual(true, _CUS_Open(true, false), "a built window is reported as opened")
	AssertEqual(false, _CUS_Open(true, true), "a window closed while it was built is not")
}
Test("cleanup window: opening answers whether the window is there", _CUS_Opens)

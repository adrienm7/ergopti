; tests/unit/settings/ui/test_cleanup_confirmation.ahk

; ==============================================================================
; MODULE: Configuration Cleanup Confirmation Tests
; DESCRIPTION:
; What the page is told after the user confirms the cleanup, for each answer of
; the transaction, and when a confirmation runs, waits or is dropped.
;
; FEATURES & RATIONALE:
; 1. The transaction is replaced by its documented answers: no file is written.
;    test_unused_keys.ahk runs the real one.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

_CCF_Session() {
	Session := ConfigCleanupSession("ccf.toml")
	Session.Refresh((*) => "img", (*) => Map("status", "ok", "source", "img",
		"keys", [Map("section", "s", "key", "k", "value", "v")]))
	return Session
}

_CCF_Clean(Session) => Map("action", "clean", "session", Session.Token)

; The transaction's answer: it names the backup path whatever happened.
_CCF_Answer(Status) => Map("status", Status, "backup", "ccf.bak", "removed", Status == "removed" ? 1 : 0)

; Runs Body() with the cleanup transaction replaced by Remove(Path, Keys, Source).
_CCF_With(Remove, Body) {
	Seams := _TXM_Seams()
	Double(Path, Keys, Stamp?, BackupFn?, WriterFn?, Source?) => Remove(Path, Keys, Source)
	try {
		Seams.Stub(ConfigUnusedKeysRemove, Double)
		Body.Call(Seams)
	} finally Seams.Restore()
}





; ========================================
; ========================================
; ======= 2/ What the page is told =======
; ========================================
; ========================================

_CCF_Told(Status, Shown, Reason, Kept) {
	Session := _CCF_Session()
	Asked := []
	_CCF_With((Path, Keys, Source) => (Asked.Push([Path, Keys.Length, Source]), _CCF_Answer(Status)), Check)
	Check(Seams) {
		State := Session.Handle(_CCF_Clean(Session))
		AssertEqual(1, Asked.Length)
		AssertEqual("ccf.toml", Asked[1][1])
		AssertEqual(1, Asked[1][2])
		AssertEqual("img", Asked[1][3], "only the previewed image may be cleaned")
		AssertEqual(Shown, State["status"])
		AssertEqual(Kept, State["keys"].Length, "the rows still in the file stay listed")
		AssertEqual("dialog.unused_keys.reason." . Reason, State["reason_key"])
		AssertEqual(Shown == "removed", State.Has("backup"), "a backup is named only when it was used")
		AssertEqual(Shown == "removed" ? 1 : 0, State.Get("removed", 0))
		AssertFalse(Session.Busy, "the page can ask again")
	}
}
for _CCF_Row in [
	["removed", "removed", "unreadable", 0],
	["changed", "changed", "unreadable", 1],
	["unreadable", "failed", "unreadable", 1],
	["backup_failed", "failed", "backup", 1],
	["write_failed", "failed", "write", 1]
]
	Test("cleanup confirmation: an answer « " . _CCF_Row[1] . " » is shown as it is",
		_CCF_Told.Bind(_CCF_Row*))

; Every reason the page can be given has a sentence.
_CCF_ReasonIsWritten(Status) {
	Session := _CCF_Session()
	_CCF_With((*) => _CCF_Answer(Status), (Seams) => Session.Handle(_CCF_Clean(Session)))
	Key := Session.State["reason_key"]
	AssertFalse(t(Key) == Key, "no sentence for " . Key)
}
for _CCF_Refusal in ["unreadable", "backup_failed", "write_failed"]
	Test("cleanup confirmation: the reason of « " . _CCF_Refusal . " » has a sentence",
		_CCF_ReasonIsWritten.Bind(_CCF_Refusal))






; =============================================
; =============================================
; ======= 3/ One confirmation at a time =======
; =============================================
; =============================================

; The transaction pumps messages: the page can speak while it runs.
_CCF_SecondClick() {
	Session := _CCF_Session()
	Calls := [], Nested := []
	Remove(*) {
		Calls.Push(1)
		if Calls.Length == 1
			for Message in [_CCF_Clean(Session), "ready", Map("action", "refresh", "session", Session.Token)]
				Nested.Push(Session.Handle(Message))
		return _CCF_Answer("removed")
	}
	_CCF_With(Remove, Check)
	Check(Seams) {
		AssertEqual("removed", Session.Handle(_CCF_Clean(Session))["status"])
		AssertEqual(1, Calls.Length, "a second click removes nothing twice")
		AssertEqual(3, Nested.Length)
		for Answer in Nested
			AssertEqual(0, Answer)
	}
}
Test("cleanup confirmation: nothing acts while a cleanup runs", _CCF_SecondClick)

_CCF_ClosedDuring() {
	Session := _CCF_Session()
	Remove(*) {
		Session.Close()
		return _CCF_Answer("removed")
	}
	_CCF_With(Remove, (Seams) => AssertEqual(0, Session.Handle(_CCF_Clean(Session)),
		"a page closed during the cleanup is told nothing"))
}
Test("cleanup confirmation: a window closed during the cleanup gets no answer", _CCF_ClosedDuring)

_CCF_CloseWithoutSession() {
	Session := _CCF_Session()
	AssertEqual(0, Session.Handle(Map("action", "close")))
	AssertTrue(Session.Closed, "a page that never learned its session can still close")
}
Test("cleanup confirmation: a close that names no session closes", _CCF_CloseWithoutSession)





; ===========================================================
; ===========================================================
; ======= 4/ While the configuration is being written =======
; ===========================================================
; ===========================================================

_CCF_Host(Scripts) {
	Host := ConfigCleanupWindow()
	Host.Session := _CCF_Session()
	Host.DefineProp("Eval", { Call: (Self, Js) => Scripts.Push(Js) })
	return Host
}

; Busy answers come from Busy, one per question; retries are kept, not timed.
_CCF_Waits() {
	Removed := [], Lines := [], Retries := []
	Scripts := []
	Host := _CCF_Host(Scripts)
	Busy := true
	Deliver(Message) => Host.Deliver(Message, () => Busy, (Callback, Period) => Retries.Push(Callback))
	_CCF_With((*) => (Removed.Push(1), _CCF_Answer("removed")), Check)
	Check(Seams) {
		Seams.Logs(Lines)
		Deliver("ready")
		AssertEqual(1, Scripts.Length, "the preview does not wait for the write")
		AssertEqual(0, Retries.Length)
		Deliver(_CCF_Clean(Host.Session))
		AssertEqual(0, Removed.Length)
		AssertEqual(1, Retries.Length)
		AssertEqual(1, Lines.Length, "the wait is logged when it starts")
		AssertContains(Lines[1], "Menu command deferred")
		Busy := false
		Retries[1].Call()
		AssertEqual(1, Removed.Length, "the cleanup runs once the write has ended")
		AssertEqual(2, Scripts.Length)
	}
}
Test("cleanup confirmation: only the cleanup waits for a configuration write", _CCF_Waits)

_CCF_NoWait() {
	Lines := []
	Host := _CCF_Host([])
	_CCF_With((*) => _CCF_Answer("removed"), Check)
	Check(Seams) {
		Seams.Logs(Lines)
		Host.Deliver(_CCF_Clean(Host.Session), () => false)
		AssertEqual("removed", Host.Session.State["status"])
		AssertEqual(0, Lines.Length, "a cleanup that did not wait is not logged as deferred")
	}
}
Test("cleanup confirmation: without a write in progress the cleanup runs at once", _CCF_NoWait)

_CCF_GoneWindow(Property) {
	Retries := []
	Host := _CCF_Host([])
	Host.%Property% := true
	Host.Deliver(_CCF_Clean(Host.Session), () => true, (Callback, Period) => Retries.Push(Callback))
	AssertEqual(0, Retries.Length, "a window that is gone schedules nothing")
	AssertEqual("ready", Host.Session.State["status"])
}
Test("cleanup confirmation: a torn down window schedules no cleanup", _CCF_GoneWindow.Bind("ResetDone"))
Test("cleanup confirmation: a canceled window schedules no cleanup", _CCF_GoneWindow.Bind("Cancelled"))

_CCF_ClosedBeforeItsWindow() {
	Lines := []
	Seams := _TXM_Seams()
	Host := _CCF_Host([])
	Host.Building := true
	try {
		Seams.Logs(Lines)
		Host.Close()
	} finally Seams.Restore()
	AssertTrue(Host.Cancelled)
	AssertTrue(Host.Session.Closed)
	AssertEqual(0, Lines.Length, "there is no window to hide yet, and nothing failed")
}
Test("cleanup confirmation: a close before the native window exists is quiet", _CCF_ClosedBeforeItsWindow)

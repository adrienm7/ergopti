; tests/unit/core/lifecycle/engine/shutdown/test_quit_repeated_clicks.ahk

; ==============================================================================
; MODULE: Repeated Quit Clicks During One Wait
; DESCRIPTION:
; The first Quit that waits for a configuration write owns the exit until the wait
; ends. Every later click is answered with the notice and starts nothing: the
; second click used to release the first one's claim, so a third click armed a
; second wait and the write's end asked for two exits.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

_TQRC_Facts(WriterActive) => Map("owner_available", 1, "exit_pending", 0, "reload_pending", 0,
	"writer_active", WriterActive, "publication_pending", 0)

_TQRC_Fixture() {
	F := { Clock: 0, Queue: [], Exits: 0, Notices: 0, Warns: [], Writing: 1 }
	F.Ports := Map("facts", () => _TQRC_Facts(F.Writing), "now", () => F.Clock, "timeout", 10, "poll", 1,
		"schedule", (Ms, Callback) => (F.Queue.Push(Callback), true),
		"warn", (Text) => F.Warns.Push(Text),
		"exit", () => (F.Exits += 1),
		"retry_owned", () => false,
		"notify", () => (F.Notices += 1))
	return F
}

; Runs a body on a request state of its own and puts the driver's back.
_TQRC_Isolated(Body) {
	global _QuitRequestWaiting, _QuitRequestExitOwed
	Waiting := _QuitRequestWaiting, Owed := _QuitRequestExitOwed
	_QuitRequestWaiting := false, _QuitRequestExitOwed := false
	try Body.Call(_TQRC_Fixture())
	finally _QuitRequestWaiting := Waiting, _QuitRequestExitOwed := Owed
}

; Fires every poll armed so far, once each.
_TQRC_FirePolls(F) {
	Polls := F.Queue, F.Queue := []
	F.Clock += 1
	for Poll in Polls
		Poll.Call()
}





; =====================================
; =====================================
; ======= 2/ One Wait, One Exit =======
; =====================================
; =====================================

_TQRC_ThreeClicks(F) {
	loop 3
		AssertTrue(QuitRequest_Run(F.Ports), "click " . A_Index . ": the quit is waiting")
	AssertEqual(1, F.Queue.Length, "three clicks arm one wait")
	AssertEqual(2, F.Notices, "each later click is told")
	AssertEqual(3, F.Warns.Length, "the wait once, then each refused click")
	F.Writing := 0
	_TQRC_FirePolls(F)
	AssertEqual(1, F.Exits, "the write's end asks for one exit")
	AssertEqual(0, F.Queue.Length)
}
Test("quit admission: three clicks during a write start one exit (quit-repeated-clicks)",
	() => _TQRC_Isolated(_TQRC_ThreeClicks))

; A wait that ends gives the claim back, so Quit works again after it.
_TQRC_ExpiredWaitFreesQuit(F) {
	QuitRequest_Run(F.Ports)
	QuitRequest_Run(F.Ports)
	F.Clock := 10
	_TQRC_FirePolls(F)
	AssertEqual(2, F.Notices, "the second click, then the expired wait")
	AssertEqual(0, F.Exits)
	AssertTrue(QuitRequest_Run(F.Ports), "a click after the expired wait starts a new one")
	AssertEqual(1, F.Queue.Length)
	AssertEqual(2, F.Notices, "and is not refused")
}
Test("quit admission: a click after an expired wait starts again (quit-repeated-clicks)",
	() => _TQRC_Isolated(_TQRC_ExpiredWaitFreesQuit))

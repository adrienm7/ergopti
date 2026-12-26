; tests/unit/keyboard/engine/tap_hold/test_home_row_window_session.ahk

; ==============================================================================
; MODULE: The session of the home row window
; DESCRIPTION:
; What the page is sent, field by field, and which of its messages are heard: those
; of its own session, once it is ready, one at a time, until it closes. The session
; runs over the world of test_home_row_window.ahk (_THRW_World).
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ What it is given =======
; ===================================
; ===================================

; Read while the files load, before any test has opened a session.
global _THHI_SESSIONS_AT_START := HomeRowWindowSession.Sequence

_THHI_Tokens() {
	global _THHI_SESSIONS_AT_START
	AssertEqual(0, _THHI_SESSIONS_AT_START, "no window was opened before the driver started")
	AssertTrue(RegExMatch(_THRW_World("").First["session"], "^home-row-(\d+)$", &First) > 0)
	AssertEqual("home-row-" . (First[1] + 1), _THRW_World("").First["session"], "each window has a session of its own")
}
Test("home row window: each window has its own session (home-row-window)", _THHI_Tokens)

_THHI_PortsAreAllNeeded() {
	Names := ["read", "write", "board", "layout", "push", "fingering", "needs_restart", "restart", "watch", "reason"]
	Whole() {
		Ports := Map()
		for Name in Names
			Ports[Name] := (*) => 0
		return Ports
	}
	Told(Ports) {
		try HomeRowWindowSession(Ports)
		catch TypeError as Err
			return Err.Message
		return "accepted"
	}
	AssertEqual("accepted", Told(Whole()))
	AssertEqual("The home row window needs its read port.", Told("no ports"))
	for Name in Names {
		Without := Whole(), Wrong := Whole()
		Without.Delete(Name), Wrong[Name] := 1
		AssertEqual("The home row window needs its " . Name . " port.", Told(Without))
		AssertEqual("The home row window needs its " . Name . " port.", Told(Wrong), "a port is a function")
	}
}
Test("home row window: a missing port is named (home-row-window)", _THHI_PortsAreAllNeeded)

_THHI_WhatThePageDraws() {
	Board := ParseTomlFile(_HomeRowWindowBoardPath()).Clone()
	Board["defaults"] := Board["defaults"].Clone()
	Profile := '{"hands":2}'
	Seen := _THRW_World("", Map("board", () => Board, "fingering", () => Profile, "reason", () => "home_row.off_reason"))
	State := Seen.First
	AssertEqual("Test", State["layout"])
	AssertEqual("a", State["levels"]["base"]["KeyA"])
	AssertEqual(Profile, State["fingering"])
	AssertEqual("home_row.off_reason", State["reason"])
	AssertTrue(State["board"].Has("presets"), "the page has the board to draw")
	for Name in ["enabled", "layer_one_shots", "opposite_hand"] {
		AssertTrue(State["board"]["defaults"][Name] is LayMgrJsonBool, Name . " is a switch among the defaults too")
		AssertTrue(Board["defaults"][Name] is Integer, "and the board every driver part reads keeps its own")
	}
	AssertFalse(State["board"]["defaults"]["enabled"].Value)
	AssertTrue(State["board"]["defaults"]["opposite_hand"].Value)
}
Test("home row window: the page gets the board, the layout and the reasons (home-row-window)", _THHI_WhatThePageDraws)





; =====================================
; =====================================
; ======= 2/ What it answers to =======
; =====================================
; =====================================

; What a message gets back, as one text: the reply and whether the window closes.
_THHI_Answer(Session, Message) {
	Result := Session.Handle(Message)
	return (Result["reply"] is Map ? "state" : "<" . Result["reply"] . ">") . (Result["close"] ? " close" : " stays")
}

_THHI_MessagesOfItsPage() {
	Need := { On: false }
	Seen := _THRW_World("", Map("needs_restart", () => Need.On))
	Token := Seen.First["session"], Session := Seen.Session
	for Step in [
		["ready again", "ready", "state stays"],
		["another word", "refresh", "<> stays"],
		["no message at all", 3, "<> stays"],
		["a set without a table", Map("action", "set", "session", Token), "<> stays"],
		["a set", Map("action", "set", "session", Token, "home_row", Map()), "state stays"],
		["the test field", Map("action", "test", "session", Token, "on", 1), "<> stays"],
		["a restart", Map("action", "restart", "session", Token), "<> stays"],
		["an action that is no word", Map("action", Map(), "session", Token), "<> stays"],
		["an unknown action", Map("action", "explode", "session", Token), "<> stays"],
		["no action", Map("session", Token), "<> stays"],
		["another page's close", Map("action", "cancel", "session", "home-row-0"), "<> stays"],
		["its own close", Map("action", "cancel", "session", Token), "<> close"],
		["ready after its close", "ready", "<> stays"],
		["a set after its close", Map("action", "set", "session", Token, "home_row", Map()), "<> stays"]]
		AssertEqual(Step[3], _THHI_Answer(Session, Step[2]), Step[1])
}
Test("home row window: only its own page is answered (home-row-window)", _THHI_MessagesOfItsPage)

_THHI_BeforeItIsReady() {
	Writes := 0
	Ports := _THRW_World("").Session.Ports.Clone()
	Ports["write"] := (Sections) => (Writes += 1, true)
	Session := HomeRowWindowSession(Ports)
	AssertEqual("<> stays", _THHI_Answer(Session, Map("action", "set", "session", Session.Token, "home_row", Map("enabled", 1))))
	AssertEqual(0, Writes, "a page that has not drawn the settings cannot replace them")
	AssertEqual("<> close", _THHI_Answer(Session, Map("action", "cancel")), "it can be closed, though it has no session yet")
}
Test("home row window: before its state, a page can only close (home-row-window)", _THHI_BeforeItIsReady)

; Writing waits for the disk, and the page may speak meanwhile.
_THHI_OneChangeAtATime() {
	During := [], Holder := { Seen: 0 }
	Write(Sections) {
		Session := Holder.Seen.Session
		During.Push(_THHI_Answer(Session, "ready"))
		During.Push(_THHI_Answer(Session, Map("action", "cancel", "session", Session.Token)))
		return true
	}
	Holder.Seen := _THRW_World("", Map("write", Write))
	AssertEqual("saved", Holder.Seen.Send("set", Map("home_row", Map("enabled", 1)))["notice"])
	AssertEqual("<> stays, <> stays", During[1] . ", " . During[2], "a message during the write is not heard")
	AssertEqual("state stays", _THHI_Answer(Holder.Seen.Session, "ready"), "and the next one is")
}
Test("home row window: one change at a time (home-row-window)", _THHI_OneChangeAtATime)





; =================================
; =================================
; ======= 3/ The test field =======
; =================================
; =================================

_THHI_TestField() {
	Told := []
	Seen := _THRW_World("[home_row]`nenabled = true`n", Map("watch", (Fn) => Told.Push(Fn)))
	Seen.Send("test", Map("on", 1))
	AssertTrue(HasMethod(Told[1], "Call"), "the driver tells the page")
	Told[1].Call("KeyG", "letter", "same_hand", 12.6)
	Push := Seen.Pushed[1]
	AssertEqual(Seen.First["session"], Push["session"], "the page knows whose decision it is")
	AssertEqual("KeyG letter same_hand 13", Push["decision"]["code"] . " " . Push["decision"]["became"] . " "
		. Push["decision"]["why"] . " " . Push["decision"]["waited"])
	AssertFalse(Push["decision"].Has("modifier"), "a key that holds nothing names no modifier")
	Seen.Send("test", Map("on", 0))
	AssertEqual(0, Told[2], "the field lost the focus: the driver tells nobody")
	Seen.Send("test")
	AssertEqual(0, Told[3], "nor for a page that does not say")
	Seen.Session.Close()
	Seen.Session.Close()
	AssertEqual(4, Told.Length, "a window closed twice does not cut the next window's test field")
	AssertEqual(0, Told[4])
}
Test("home row window: the test field follows the focus and the window (home-row-window)", _THHI_TestField)

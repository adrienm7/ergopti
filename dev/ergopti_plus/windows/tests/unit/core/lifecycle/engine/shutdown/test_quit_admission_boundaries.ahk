; tests/unit/core/lifecycle/engine/shutdown/test_quit_admission_boundaries.ahk

; ==============================================================================
; MODULE: Quit Admission Boundary Tests (Windows)
; DESCRIPTION:
; The exact answers of the Quit decision, the ports a wait requires, the instant
; its bound falls and what the user and the log are told. The cases shared with
; the Lua drivers are in test_quit_admission.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; The facts of a driver nothing holds back, with one replaced.
_QAB_Facts(Name := "", Value := 0) {
	Facts := Map("owner_available", 1, "exit_pending", 0, "reload_pending", 0,
		"writer_active", 0, "publication_pending", 0)
	if Name != ""
		Facts[Name] := Value
	return Facts
}

; What Body threw, as « Type: message », "" when it returned.
_QAB_Thrown(Body) {
	try Body.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

; Runs Body with no Quit under way, then puts the runner's own state back.
_QAB_With(Body) {
	global _QuitRequestWaiting, _QuitRequestExitOwed
	SavedWaiting := _QuitRequestWaiting, SavedOwed := _QuitRequestExitOwed
	_QuitRequestWaiting := false, _QuitRequestExitOwed := false
	try Body.Call()
	finally _QuitRequestWaiting := SavedWaiting, _QuitRequestExitOwed := SavedOwed
}

; Ports over a clock the test moves; every call is recorded in order.
_QAB_Ports(Facts) {
	World := {Facts: Facts, Now: 5000, Armed: [], Said: [], Told: 0, Exits: 0, Retry: false, Schedule: true}
	World.Ports := Map("facts", () => World.Facts, "now", () => World.Now, "timeout", 100, "poll", 7,
		"schedule", (Ms, Callback) => (World.Armed.Push({Ms: Ms, Run: Callback}), World.Schedule),
		"warn", (Text) => World.Said.Push(Text), "exit", () => World.Exits += 1,
		"retry_owned", () => World.Retry, "notify", () => World.Told += 1)
	return World
}





; ===============================
; ===============================
; ======= 1/ The Decision =======
; ===============================
; ===============================

_QAB_EveryAnswerIsComplete() {
	for Row in [
		["", 0, 1, 0, 0, "", ""],
		["reload_pending", 1, 1, 1, 0, "", ""],
		["owner_available", 0, 0, 0, 0, "owner_unavailable", "Quit refused: the global action owner is unavailable."],
		["exit_pending", 1, 0, 0, 0, "exit_pending", "Quit refused: an exit already owns the process."],
		["writer_active", 1, 0, 0, 1, "writer_active", "Quit waits: a global configuration writer is still active."],
		["publication_pending", 1, 0, 0, 1, "publication_pending", "Quit waits: a hotstring publication is still pending."]
	] {
		Answer := QuitAdmission_Decide(_QAB_Facts(Row[1], Row[2]))
		AssertEqual(5, Answer.Count, "an answer has five fields")
		for Index, Field in ["admitted", "abandon_reload", "deferred", "cause", "message"]
			AssertEqual(Row[Index + 2], Answer[Field], (Row[1] == "" ? "nothing pending" : Row[1]) . " " . Field)
	}
}
Test("quit admission: each cause answers its own complete decision (quit-admission-boundaries)", _QAB_EveryAnswerIsComplete)

_QAB_DecideWith(Value) {
	return QuitAdmission_Decide(_QAB_Facts("writer_active", Value))
}
_QAB_AFactIsZeroOrOne() {
	for Value in [2, -1, 1.0, "1", ""]
		AssertEqual("ValueError: Quit admission fact 'writer_active' must be a boolean.",
			_QAB_Thrown(_QAB_DecideWith.Bind(Value)), "a fact read as " . String(Value))
	AssertEqual("TypeError: Quit admission needs its facts.", _QAB_Thrown(() => QuitAdmission_Decide({})))
}
Test("quit admission: a fact is 0 or 1 and nothing near it (quit-admission-boundaries)", _QAB_AFactIsZeroOrOne)





; ===================================
; ===================================
; ======= 2/ The Bounded Wait =======
; ===================================
; ===================================

_QAB_AWaitNeedsEveryPort() {
	for Name in ["facts", "schedule", "now", "on_admitted", "on_refused", "warn"] {
		AssertEqual("ValueError: Quit admission needs the " . Name . " port.", _QAB_Thrown(_QAB_AwaitWith.Bind(Name, 0)))
		AssertEqual("ValueError: Quit admission needs the " . Name . " port.", _QAB_Thrown(_QAB_AwaitWith.Bind(Name)), Name . " missing")
	}
	for Name in ["timeout", "poll"] {
		for Value in [0, -1, 5.0, "5"]
			AssertEqual("ValueError: Quit admission needs a positive " . Name . ".", _QAB_Thrown(_QAB_AwaitWith.Bind(Name, Value)),
				Name . " of " . String(Value))
		AssertEqual("", _QAB_Thrown(_QAB_AwaitWith.Bind(Name, 1)), "one millisecond is a wait")
	}
	AssertEqual("TypeError: Quit admission needs its ports.", _QAB_Thrown(() => QuitAdmission_Await({})))
}
_QAB_AwaitWith(Name, Value?) {
	Ports := _QAB_Ports(_QAB_Facts()).Ports
	Ports["on_admitted"] := (*) => 0, Ports["on_refused"] := (*) => 0
	if IsSet(Value)
		Ports[Name] := Value
	else
		Ports.Delete(Name)
	return QuitAdmission_Await(Ports)
}
Test("quit admission: a wait names the port or the bound it lacks (quit-admission-boundaries)", _QAB_AWaitNeedsEveryPort)

_QAB_TheAwaitAnswersOnce() {
	for Row in [["", 0, "admitted", 1, 0, ""], ["exit_pending", 1, "refused", 0, 1, "exit_pending"]] {
		World := _QAB_Ports(_QAB_Facts(Row[1], Row[2]))
		Admitted := [], Refused := []
		World.Ports["on_admitted"] := (Decision) => Admitted.Push(Decision)
		World.Ports["on_refused"] := (Decision) => Refused.Push(Decision)
		AssertEqual(Row[3], QuitAdmission_Await(World.Ports))
		AssertEqual(Row[4], Admitted.Length, Row[3] . ": admitted answers")
		AssertEqual(Row[5], Refused.Length, Row[3] . ": refused answers")
		if Refused.Length {
			AssertEqual(Row[6], Refused[1]["cause"])
			AssertFalse(Refused[1].Has("timed_out"), "a refusal at once is no expired wait")
		}
		AssertEqual(0, World.Armed.Length, "nothing polls after an answer")
		AssertEqual(0, World.Said.Length, "the caller says the refusal, not the wait")
	}
}
Test("quit admission: an answer that needs no wait arms nothing (quit-admission-boundaries)", _QAB_TheAwaitAnswersOnce)

_QAB_TheBoundFallsOnItsMillisecond() {
	World := _QAB_Ports(_QAB_Facts("writer_active", 1))
	Refused := []
	World.Ports["on_admitted"] := (*) => 0
	World.Ports["on_refused"] := (Decision) => Refused.Push(Decision)
	AssertEqual("waiting", QuitAdmission_Await(World.Ports))
	AssertEqual(7, World.Armed[1].Ms, "the poll is the caller's")
	World.Now := 5099
	AssertEqual("waiting", World.Armed[1].Run.Call(), "one millisecond before the bound it still waits")
	AssertEqual(0, Refused.Length)
	World.Now := 5100
	AssertEqual("refused", World.Armed[2].Run.Call(), "the bound itself ends the wait")
	AssertEqual(2, World.Armed.Length, "no poll outlives the wait")
	AssertEqual(1, Refused.Length)
	AssertEqual(1, Refused[1]["timed_out"])
	AssertEqual("writer_active", Refused[1]["cause"])
	AssertEqual(2, World.Said.Length, "the wait is said once, its end once")
	AssertEqual("Quit waits: a global configuration writer is still active.", World.Said[1])
	AssertEqual("Quit gave up waiting after 100 ms: Quit waits: a global configuration writer is still active.", World.Said[2])
}
Test("quit admission: the wait ends on its bound and not before (quit-admission-boundaries)", _QAB_TheBoundFallsOnItsMillisecond)

_QAB_AnUnarmedPollRefuses() {
	for Answer in [false, "", 2] {
		World := _QAB_Ports(_QAB_Facts("publication_pending", 1))
		World.Schedule := Answer
		Refused := []
		World.Ports["on_admitted"] := (*) => 0
		World.Ports["on_refused"] := (Decision) => Refused.Push(Decision)
		AssertEqual("refused", QuitAdmission_Await(World.Ports), "a timer that answered " . String(Answer))
		AssertEqual(1, Refused.Length)
		AssertEqual(1, Refused[1]["timed_out"], "the reason was already logged")
		AssertEqual("Quit cannot wait: its poll timer was not armed.", World.Said[2])
		AssertEqual(2, World.Said.Length)
	}
}
Test("quit admission: a poll that was not armed ends the wait at once (quit-admission-boundaries)", _QAB_AnUnarmedPollRefuses)





; =====================================
; =====================================
; ======= 3/ The Tray's Request =======
; =====================================
; =====================================

_QAB_ARequestIsSaidOnce() {
	Refused := _QAB_Ports(_QAB_Facts("owner_available", 0))
	AssertEqual(0, QuitRequest_Run(Refused.Ports), "nothing quits without the action owner")
	AssertEqual(1, Refused.Said.Length)
	AssertEqual("Quit refused: the global action owner is unavailable.", Refused.Said[1])
	AssertEqual(1, Refused.Told)
	AssertFalse(Refused.Ports.Has("on_admitted") || Refused.Ports.Has("on_refused"), "the caller's ports stay its own")

	Expired := _QAB_Ports(_QAB_Facts("writer_active", 1))
	AssertEqual(1, QuitRequest_Run(Expired.Ports))
	Expired.Now += 100
	Expired.Armed[1].Run.Call()
	AssertEqual(2, Expired.Said.Length, "an expired wait was logged with its bound: it is not logged again")
	AssertEqual(1, Expired.Told, "and the user is told")
}
Test("quit admission: a refusal is logged once and told once (quit-admission-boundaries)", () => _QAB_With(_QAB_ARequestIsSaidOnce))

_QAB_AReloadIsAbandonedAloud() {
	global _QuitRequestExitOwed
	Reloading := _QAB_Ports(_QAB_Facts("reload_pending", 1))
	Reloading.Retry := true
	AssertEqual(1, QuitRequest_Run(Reloading.Ports))
	AssertEqual(1, Reloading.Exits)
	AssertEqual(1, Reloading.Said.Length)
	AssertEqual("Quit supersedes the reload in flight.", Reloading.Said[1])
	AssertEqual(1, _QuitRequestExitOwed, "a retry of this exit still owes the user an answer")

	Plain := _QAB_Ports(_QAB_Facts())
	Plain.Retry := true
	QuitRequest_Run(Plain.Ports)
	AssertEqual(0, Plain.Said.Length, "without a reload nothing is superseded")
}
Test("quit admission: only a reload in flight is said to be superseded (quit-admission-boundaries)",
	() => _QAB_With(_QAB_AReloadIsAbandonedAloud))

_QAB_TheWaitOwnsTheNextClick() {
	global _QuitRequestWaiting, _QuitRequestExitOwed
	World := _QAB_Ports(_QAB_Facts("writer_active", 1))
	QuitRequest_Run(World.Ports)
	AssertEqual(1, _QuitRequestWaiting)
	AssertEqual(0, _QuitRequestExitOwed, "no exit was asked yet")
	Second := _QAB_Ports(_QAB_Facts())
	AssertEqual(1, QuitRequest_Run(Second.Ports), "the first click's quit is still on its way")
	AssertEqual(0, Second.Exits, "the second click starts no exit, even with nothing left to wait for")
	AssertEqual("Quit refused: an exit already owns the process.", Second.Said[1])
	AssertEqual(1, Second.Said.Length)
	World.Facts := _QAB_Facts()
	AssertEqual("admitted", World.Armed[1].Run.Call())
	AssertEqual(1, World.Exits)
	AssertEqual(0, _QuitRequestWaiting, "a started exit waits no more")
	AssertEqual(0, _QuitRequestExitOwed, "the veto that came back was told")
	AssertEqual(1, World.Told)
}
Test("quit admission: a click during the wait starts no exit of its own (quit-admission-boundaries)",
	() => _QAB_With(_QAB_TheWaitOwnsTheNextClick))

_QAB_AVetoIsAnsweredOnlyWhenOwed() {
	global _QuitRequestExitOwed
	Asked := 0, Told := 0
	AssertEqual(0, QuitRequest_ExitReturned(() => (Asked += 1, true), () => Told += 1),
		"a retry of an exit the user did not ask for is not a quit on its way")
	AssertEqual(0, Asked + Told)
	_QuitRequestExitOwed := true
	AssertEqual(1, QuitRequest_ExitReturned(() => true, () => Told += 1))
	AssertEqual(0, Told)
	AssertEqual(1, _QuitRequestExitOwed)
	AssertEqual(0, QuitRequest_ExitReturned(() => false, () => Told += 1))
	AssertEqual(1, Told)
	AssertEqual(0, _QuitRequestExitOwed)
	_QuitRequestExitOwed := true
	QuitRequest_RetryAbandoned(() => Told += 1)
	AssertEqual(2, Told)
	AssertEqual(0, _QuitRequestExitOwed)
}
Test("quit admission: a vetoed exit answers only the user's own Quit (quit-admission-boundaries)",
	() => _QAB_With(_QAB_AVetoIsAnsweredOnlyWhenOwed))

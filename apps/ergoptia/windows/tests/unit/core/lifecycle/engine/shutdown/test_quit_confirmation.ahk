; tests/unit/core/lifecycle/engine/shutdown/test_quit_confirmation.ahk

; ==============================================================================
; MODULE: Quit Confirmation Tests
; DESCRIPTION:
; `script.confirm_quit`: off unless the user turns it on, asked by the tray's
; Quit row alone, one question at a time. The Lua twin is
; _shared/tests/lua/core_lifecycle/quit_confirmation_contract.lua, and
; test-ahk-startup-contract.cjs holds who calls it and when it is read.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with the choice set, then puts the runner's own back.
; @param Enabled {Boolean|String} "" for a click before boot published a choice.
_TQC_With(Enabled, Body) {
	global _QuitConfirmationReady, _QuitConfirmationEnabled
	SavedReady := _QuitConfirmationReady, Saved := _QuitConfirmationEnabled
	_QuitConfirmationReady := Enabled != "", _QuitConfirmationEnabled := Enabled == true
	try Body.Call()
	finally _QuitConfirmationReady := SavedReady, _QuitConfirmationEnabled := Saved
}

_TQC_Count(Counts, Name, Answer) {
	Counts[Name] += 1
	return Answer
}

_TQC_Off() {
	Counts := Map("quit", 0, "ask", 0)
	AssertFalse(QuitConfirmation_Default(), "a row that names its action is the decision")
	_TQC_With("", () => QuitConfirmation_Run(_TQC_Count.Bind(Counts, "quit", true), _TQC_Count.Bind(Counts, "ask", false)))
	AssertEqual(1, Counts["quit"])
	AssertEqual(0, Counts["ask"], "nothing is asked by default")
}
Test("quit confirmation: the tray quits at once by default (quit-confirmation-default)", _TQC_Off)

_TQC_On() {
	for Vector in [[true, 1], [false, 0]] {
		Counts := Map("quit", 0, "ask", 0)
		_TQC_With(true, QuitConfirmation_Run.Bind(_TQC_Count.Bind(Counts, "quit", true),
			_TQC_Count.Bind(Counts, "ask", Vector[1])))
		AssertEqual(1, Counts["ask"], "the question is asked once")
		AssertEqual(Vector[2], Counts["quit"], "only a yes quits")
	}
}
Test("quit confirmation: only a yes quits (quit-confirmation-answer)", _TQC_On)

_TQC_AskAgain(Counts) {
	Counts["ask"] += 1
	QuitConfirmation_Run(_TQC_Count.Bind(Counts, "quit", true), _TQC_AskAgain.Bind(Counts))
	return false
}

_TQC_OneQuestion() {
	Counts := Map("quit", 0, "ask", 0)
	_TQC_With(true, () => QuitConfirmation_Run(_TQC_Count.Bind(Counts, "quit", true), _TQC_AskAgain.Bind(Counts)))
	AssertEqual(1, Counts["ask"], "a click while the question is open opens no second one")
	AssertEqual(0, Counts["quit"])
	_TQC_With(true, () => QuitConfirmation_Run(_TQC_Count.Bind(Counts, "quit", true), _TQC_Count.Bind(Counts, "ask", true)))
	AssertEqual(1, Counts["quit"], "the next click asks again")
}
Test("quit confirmation: one question at a time (quit-confirmation-single)", _TQC_OneQuestion)

_TQC_BootReadsTheSetting() {
	for Vector in [["_", false], [1, true], [0, false], ["yes", false]]
		_TQC_With("", _TQC_BootVector.Bind(Vector*))
}

_TQC_BootVector(Raw, Expected) {
	QuitConfirmation_Init(Map("script", Map("confirm_quit", Raw)))
	AssertEqual(Expected, QuitConfirmation_IsEnabled(), "config.toml holds " . String(Raw))
}
Test("quit confirmation: the boot reads config.toml (quit-confirmation-boot)", _TQC_BootReadsTheSetting)

_TQC_RefusedSave() {
	Counts := Map("notify", 0, "rebuild", 0)
	_TQC_With(false, _TQC_RefusedSaveBody.Bind(Counts))
	AssertEqual(1, Counts["notify"], "the user is told")
	AssertEqual(0, Counts["rebuild"], "the menu keeps the tick it had")
}

_TQC_RefusedSaveBody(Counts) {
	Refuse(*) => false
	AssertFalse(QuitConfirmation_SetEnabled(true, Refuse, _TQC_Notified.Bind(Counts, "notify"),
		_TQC_Notified.Bind(Counts, "rebuild")))
	AssertFalse(QuitConfirmation_IsEnabled(), "a choice config.toml refused is not published")
}

_TQC_Notified(Counts, Name, *) {
	Counts[Name] += 1
	return true
}
Test("quit confirmation: a refused save changes nothing (quit-confirmation-refused)", _TQC_RefusedSave)

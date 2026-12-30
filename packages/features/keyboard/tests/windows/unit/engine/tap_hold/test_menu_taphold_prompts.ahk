; tests/unit/keyboard/engine/tap_hold/test_menu_taphold_prompts.ahk

; ==============================================================================
; MODULE: The delays asked by the tap-hold menu (Windows)
; DESCRIPTION:
; The boxes that ask for the global delay, a key's own delay and the one-shot
; Shift timeout, and the lone tap window's choices: what the box shows, what a
; canceled, wrong or refused answer leaves alone, and what is followed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_THME_Typed(Value) => { Result: "OK", Value: Value }

; The answers that are no answer: nothing may be written after one.
_THME_NoAnswers() => [0, { Result: "Cancel", Value: "250" }, { Result: "OK", Value: 250 }]

; The refusals shown to the user while Body runs, one key per line.
_THME_Refused(Body) {
	global _ValueCheckTest_Refusals
	Before := _ValueCheckTest_Refusals.Length
	Body.Call()
	Text := ""
	Loop _ValueCheckTest_Refusals.Length - Before
		Text .= _ValueCheckTest_Refusals[Before + A_Index]["key"] . "`n"
	return Text
}

_THME_AssertFalse(Run, Answer) {
	AssertEqual(false, Run.Call(Answer), "nothing is committed")
}

; Pins a prompt command on its three steps, whatever delay it is about.
; @param Command {Func} Command(Prompt, Setter, Reload).
; @param Key {String} The declaration of the typed value.
; @param Asked, Saved, Followed {String} The call each step receives.
; @param Lines {Array} The log.
; @param Errors {Array} The log line of a prompt, a write and a follow-up that throw.
; @param Unsaved {String} What the user is told was not saved.
_THME_AssertPromptSteps(Command, Key, Asked, Saved, Followed, Lines, Errors, Unsaved) {
	global _THME_Unsaved
	Calls := []
	Run(Answer, Setter := 1, Reload := 1) {
		Calls.Length := 0
		return Command.Call(_THME_Noted.Bind(Calls, "ask", Answer), _THME_Noted.Bind(Calls, "save", Setter),
			_THME_Noted.Bind(Calls, "follow", Reload))
	}
	All := Asked . "; " . Saved . "; " . Followed
	AssertEqual(1, Run(_THME_Typed("250")))
	AssertEqual(All, _THME_Joined(Calls))
	AssertEqual(1, _THME_Held(Run.Bind(_THME_Typed("250"))))
	AssertEqual(All, _THME_Joined(Calls), "no box and no file while critical")
	for Answer in _THME_NoAnswers() {
		AssertEqual("", _THME_Refused(_THME_AssertFalse.Bind(Run, Answer)), "a closed box is no wrong value")
		AssertEqual(Asked, _THME_Joined(Calls))
	}
	AssertEqual(Key . "`n", _THME_Refused(_THME_AssertFalse.Bind(Run, _THME_Typed("-5"))), "a wrong value is told")
	AssertEqual(Asked, _THME_Joined(Calls), "and writes nothing")
	AssertEqual(0, _THME_Unsaved.Length, "nothing asked, or a written change, says nothing")
	for Setter in [0, "1", 2] {
		AssertEqual(false, Run(_THME_Typed("250"), Setter))
		AssertEqual("the tap-hold " . Unsaved, _THME_Unsaved.Pop(), "a refused write is told")
		AssertEqual(Asked . "; " . Saved, _THME_Joined(Calls), "a refused write follows nothing")
	}
	for Reload in [0, "1", 2]
		AssertEqual(false, Run(_THME_Typed("250"), 1, Reload), "a refused follow-up is told")
	Boom := Error("boom")
	for Index, Ports in [[Boom, 1, 1], [_THME_Typed("250"), Boom, 1], [_THME_Typed("250"), 1, Boom]] {
		AssertEqual(false, Run(Ports*))
		AssertEqual("ERROR|TapHoldMenu|" . Errors[Index], Lines[-1])
	}
	AssertEqual("the tap-hold " . Unsaved, _THME_Joined(_THME_Unsaved), "a write that throws is told, once")
}

; Fails unless Command refuses 1 in place of each of its Count adapters.
_THME_AssertAdapters(Command, Count) {
	Loop Count {
		Ports := []
		Loop Count
			Ports.Push(0)
		Ports[A_Index] := 1
		AssertEqual(false, Command.Call(Ports*), "adapter " . A_Index)
	}
}





; ===============================================
; ===============================================
; ======= 2/ The global delay and a reset =======
; ===============================================
; ===============================================

_THME_GlobalPromptBody(Seams, Lines, TargetPath) {
	global TapHold, TAPHOLD_DEFAULT_ACTIVATION_SECONDS
	Default := TAPHOLD_DEFAULT_ACTIVATION_SECONDS
	try {
		TAPHOLD_DEFAULT_ACTIVATION_SECONDS := 0.7
		TapHold["time_activation_seconds"] := 0.9
		Prompt := StrReplace(_THME_Text("menu.tapholds.tap_hold_dialog_prompt"), "%d", 700)
		AssertContains(Prompt, "700", "the box names the default a blank answer gives")
		Asked := "ask(" . Prompt . ", " . _THME_Text("menu.tapholds.tap_hold_dialog_title") . ", w340 h160, 900)"
		_THME_AssertPromptSteps(_TH_PromptGlobalDelay, "tap_hold.time_activation_seconds", Asked, "save(0.25)",
			"follow(global_delay_set, )", Lines, ["The global delay prompt was refused: boom.",
			"The global delay could not be saved: boom.", "Reload after the global delay failed: boom."], "global delay")
		Calls := []
		_THME_Record(Seams, Ui_InputBox, Calls, "ask", _THME_Typed("250"))
		_THME_Record(Seams, WriteTapHoldGlobalDuration, Calls, "save")
		_THME_Record(Seams, _TH_FollowTapHoldMenu, Calls, "follow")
		_THME_AssertAdapters(_TH_PromptGlobalDelay, 3)
		Kept := TapHold, TapHold := 0
		AssertEqual(false, _TH_PromptGlobalDelay(), "nothing is loaded yet")
		TapHold := Kept
		AssertEqual(0, Calls.Length, "no box opens for a refused command")
		AssertEqual(1, _TH_PromptGlobalDelay())
		AssertEqual(Asked . "; save(0.25); follow(global_delay_set, )", _THME_Joined(Calls), "the driver's own steps")
	} finally TAPHOLD_DEFAULT_ACTIVATION_SECONDS := Default
}
Test("tap-hold prompts: the global delay is asked, written, then followed", () => _THME_In(_THME_GlobalPromptBody))

_THME_ResetDelayBody(Seams, Lines, TargetPath) {
	Calls := []
	Run(Setter := 1, Reload := 1, KeyId := "tab") {
		Calls.Length := 0
		return _TH_ResetKeyDelay(KeyId, _THME_Noted.Bind(Calls, "reset", Setter), _THME_Noted.Bind(Calls, "follow", Reload))
	}
	All := "reset(tab); follow(delay_reset, tab)"
	AssertEqual(1, Run())
	AssertEqual(All, _THME_Joined(Calls))
	AssertEqual(1, _THME_Held(Run))
	AssertEqual(All, _THME_Joined(Calls), "no file is written while critical")
	for KeyId in ["no_such_key", 3] {
		AssertEqual(false, Run(1, 1, KeyId))
		AssertEqual(0, Calls.Length, "an unknown key has no delay to remove")
	}
	for Setter in [0, "1", 2] {
		AssertEqual(false, Run(Setter))
		AssertEqual("reset(tab)", _THME_Joined(Calls))
		AssertEqual("the tap-hold delay reset of key 'tab'", _THME_Unsaved.Pop(), "a refused reset is told")
	}
	for Reload in [0, "1", 2]
		AssertEqual(false, Run(1, Reload))
	AssertEqual(false, Run(Error("boom")))
	AssertEqual("ERROR|TapHoldMenu|The per-key delay could not be reset: boom.", Lines[-1])
	AssertEqual(false, Run(1, Error("boom")))
	AssertEqual("ERROR|TapHoldMenu|Reload after the per-key delay reset failed: boom.", Lines[-1])
	Calls.Length := 0
	_THME_Record(Seams, WriteTapHoldDurationReset, Calls, "reset")
	_THME_Record(Seams, _TH_FollowTapHoldMenu, Calls, "follow")
	_THME_AssertAdapters(_TH_ResetKeyDelay.Bind("tab"), 2)
	AssertEqual(0, Calls.Length)
	AssertEqual(1, _TH_ResetKeyDelay("tab"))
	AssertEqual(All, _THME_Joined(Calls), "the driver's own steps")
}
Test("tap-hold prompts: a key's own delay is removed, then followed", () => _THME_In(_THME_ResetDelayBody))





; ====================================
; ====================================
; ======= 3/ A key's own delay =======
; ====================================
; ====================================

_THME_KeyPromptBody(Seams, Lines, TargetPath) {
	global TapHold
	TapHold["time_activation_seconds"] := 0.8
	TapHold["keys"]["caps_lock"]["time_activation_seconds"] := 0.9
	; The source checks of the writer have their own suite: here they agree.
	Seams.Stub(_TH_DurationReceiptMatches, _THME_Answer.Bind(true))
	Prompt := StrReplace(_THME_Text("menu.tapholds.key_tap_delay_dialog_prompt"), "%d", 800)
	Asked := "ask(" . Prompt . ", " . _THME_Text("menu.tapholds.key_tap_delay_dialog_title") . ", w340 h160, 900)"
	Followed := "follow(delay_set, caps_lock)"
	_THME_AssertPromptSteps(_TH_PromptKeyDelay.Bind("caps_lock"), "tap_hold.keys.*.time_activation_seconds", Asked,
		"save(caps_lock, 0.25, Map)", Followed, Lines, ["The per-key delay prompt was refused: boom.",
		"The per-key delay could not be saved: boom.", "Reload after the per-key delay failed: boom."], "delay of key 'caps_lock'")
	Calls := []
	_THME_Record(Seams, Ui_InputBox, Calls, "ask", _THME_Typed("250"))
	_THME_Record(Seams, WriteTapHoldDuration, Calls, "save")
	_THME_Record(Seams, _TH_FollowTapHoldMenu, Calls, "follow")
	_THME_AssertAdapters(_TH_PromptKeyDelay.Bind("caps_lock"), 4)
	for KeyId in ["no_such_key", 3]
		AssertEqual(false, _TH_PromptKeyDelay(KeyId))
	Kept := TapHold, TapHold := 0
	AssertEqual(false, _TH_PromptKeyDelay("caps_lock"), "nothing is loaded yet")
	TapHold := Kept
	AssertEqual(0, Calls.Length, "no box opens for a refused command")
	AssertEqual(1, _TH_PromptKeyDelay("caps_lock"))
	AssertEqual(Asked . "; save(caps_lock, 0.25, 0, 0, 0, 0, Map); " . Followed, _THME_Joined(Calls),
		"the driver's own steps")
	Calls.Length := 0
	_THME_Record(Seams, Ui_InputBox, Calls, "ask", _THME_Typed(""))
	_THME_Record(Seams, _TH_ResetKeyDelay, Calls, "reset", "removed")
	AssertEqual("removed", _TH_PromptKeyDelay("caps_lock"))
	AssertEqual(Asked . "; reset(caps_lock, 0, 0)", _THME_Joined(Calls), "a blank answer removes the key's delay")
}
Test("tap-hold prompts: a key's delay is asked, written, then followed", () => _THME_In(_THME_KeyPromptBody))

; The box opens only on a file that can still be written when it closes.
_THME_KeyPromptSourceBody(Seams, Lines, TargetPath) {
	Calls := []
	_THME_Record(Seams, Ui_InputBox, Calls, "ask", _THME_Typed("250"))
	_THME_Record(Seams, WriteTapHoldDuration, Calls, "save")
	for Row in [[_TH_TapHoldConfigPath, false], [_TH_TapHoldConfigPath, ""], [_TH_CaptureDurationContext, false],
			[_TH_CaptureDurationSource, false], [_TH_DurationSourceMatches, false]] {
		Seams.Stub(Row[1], _THME_Answer.Bind(Row[2]))
		AssertEqual(false, _THME_Outcome(_TH_PromptKeyDelay.Bind("caps_lock")), Row[1].Name)
		AssertEqual(0, Calls.Length, Row[1].Name . ": no box opens")
		Entry := Seams.Replaced.Pop()
		Entry.target.DeleteProp("Call")
	}
	Asked := 0
	Seams.Stub(_TH_DurationSourceMatches, (*) => ++Asked == 1)
	AssertEqual(false, _TH_PromptKeyDelay("caps_lock"))
	AssertEqual(1, Calls.Length, "the box opened, and nothing was written after it")
	AssertEqual("WARNING|TapHoldMenu|The per-key delay source changed while its prompt was open.", Lines[-1])
	AssertEqual("the tap-hold delay of key 'caps_lock'", _THME_Joined(_THME_Unsaved), "the typed delay is not dropped without a word")
}
; What Body answers, or the message of what it throws.
_THME_Outcome(Body) {
	try return Body.Call()
	catch as Err
		return Err.Message
}
Test("tap-hold prompts: no box opens on a file that cannot be followed", () => _THME_In(_THME_KeyPromptSourceBody))





; ===========================================
; ===========================================
; ======= 4/ One-shot Shift, lone tap =======
; ===========================================
; ===========================================

_THME_OneShotPromptBody(Seams, Lines, TargetPath) {
	Calls := []
	CurrentMs := TapHoldOneShotTimeoutMs()
	Asked := "ask(" . _THME_Text("menu.tapholds.sticky_dialog_prompt") . ", " . _THME_Text("menu.tapholds.sticky_dialog_title")
		. ", w340 h160, " . CurrentMs . ")"
	_THME_Record(Seams, _TH_CommitOneShotTimeoutMs, Calls, "commit", "done")
	Run(Answer) {
		Calls.Length := 0
		return _TH_PromptOneShotDelay(_THME_Noted.Bind(Calls, "ask", Answer), "path", "reload")
	}
	Commit := "commit(1500, path, reload)"
	AssertEqual("done", Run(_THME_Typed("1500")))
	AssertEqual(Asked . "; " . Commit, _THME_Joined(Calls))
	AssertEqual("done", _THME_Held(Run.Bind(_THME_Typed("1500"))))
	AssertEqual(Asked . "; " . Commit, _THME_Joined(Calls), "no box and no file while critical")
	for Answer in _THME_NoAnswers() {
		AssertEqual("", _THME_Refused(_THME_AssertFalse.Bind(Run, Answer)))
		AssertEqual(Asked, _THME_Joined(Calls))
	}
	AssertEqual(ConfigKey.TAP_HOLDS_STICKY_TIMEOUT_MS . "`n",
		_THME_Refused(_THME_AssertFalse.Bind(Run, _THME_Typed("soon"))), "a wrong value is told")
	AssertEqual(Asked, _THME_Joined(Calls))
	AssertEqual(false, Run(Error("boom")))
	AssertEqual("ERROR|TapHoldMenu|The one-shot Shift timeout prompt was refused: boom.", Lines[-1])
	Calls.Length := 0
	_THME_Record(Seams, Ui_InputBox, Calls, "ask", _THME_Typed("1500"))
	AssertEqual("done", _TH_PromptOneShotDelay())
	AssertEqual(Asked . "; commit(1500, , 0)", _THME_Joined(Calls), "the driver's own box and file")
}
Test("tap-hold prompts: the one-shot Shift timeout is asked, then committed", () => _THME_In(_THME_OneShotPromptBody))

; Pins a commit to config.toml: the file, the name of the change, the value put
; in force and the follow-up.
_THME_AssertCommit(Seams, Lines, Commit, Setter, Row) {
	global ConfigurationFile
	Calls := []
	_THME_Record(Seams, Setter, Calls, "live")
	_THME_Record(Seams, _TH_FollowTapHoldMenu, Calls, "follow", "followed")
	_THME_Record(Seams, ConfigCommitUpdates, Calls, "write", true)
	Steps := "write({1}, Array, " . Row["name"] . "); live(1500)"
	AssertEqual("followed", Commit.Call(1500))
	AssertEqual(Format(Steps, ConfigurationFile) . "; follow(" . Row["reason"] . ")", _THME_Joined(Calls))
	AssertEqual("INFO|TapHoldMenu|" . Row["done"] . " set to 1500 ms (pid=" . DriverPid . ").", Lines[-1])
	Calls.Length := 0
	AssertEqual("reloaded", Commit.Call(1500, "C:\other.toml", (*) => "reloaded"))
	AssertEqual(Format(Steps, "C:\other.toml"), _THME_Joined(Calls))
	Calls.Length := 0
	AssertEqual(false, Commit.Call(-1), "a value out of bounds is refused")
	AssertEqual(1, InStr(Lines[-1], "ERROR|TapHoldMenu|" . Row["refused"] . " is refused: "))
	AssertEqual(0, Calls.Length)
	_THME_Record(Seams, ConfigCommitUpdates, Calls, "write", false)
	AssertEqual(false, Commit.Call(1500))
	AssertEqual(1, Calls.Length, "a refused write puts nothing in force")
}

_THME_CommitsBody(Seams, Lines, TargetPath) {
	_THME_AssertCommit(Seams, Lines, _TH_CommitOneShotTimeoutMs, TapHoldSetOneShotTimeoutMs,
		Map("name", "the one-shot Shift timeout", "reason", "one_shot_timeout", "done", "One-shot Shift timeout",
			"refused", "The one-shot Shift timeout"))
	_THME_AssertCommit(Seams, Lines, _TH_CommitLoneTapMaxMs, TapHoldSetLoneTapMaxMs,
		Map("name", "the lone modifier tap window", "reason", "lone_tap_window", "done", "Lone modifier tap window",
			"refused", "The lone modifier tap window"))
	Calls := []
	_THME_Record(Seams, ConfigCommitUpdates, Calls, "write", true)
	_THME_Record(Seams, _TH_FollowTapHoldMenu, Calls, "follow", "followed")
	AssertEqual("followed", _THME_Held(_TH_CommitLoneTapMaxMs.Bind(1500)))
	AssertFalse(InStr(_THME_Joined(Calls), "while critical"), "no file is written while critical")
}
Test("tap-hold prompts: a window or timeout is written, put in force, then followed", () => _THME_In(_THME_CommitsBody))

_THME_LoneTapChoicesBody(Seams, Lines, TargetPath) {
	Missing := "tap_holds.lone_modifier_tap_max_ms declares no preset_values in the manifest."
	for Entry in [0, Map(), Map("preset_values", 3), Map("preset_values", [0])] {
		Seams.Stub(ManifestFindEntryByPath, _THME_Answer.Bind(Entry))
		AssertEqual(Missing, _THMG_Refusal(_TH_LoneTapChoicesMs))
	}
	Seams.Stub(ManifestFindEntryByPath, _THME_Answer.Bind(Map("preset_values", [0, 500])))
	AssertEqual(2, _TH_LoneTapChoicesMs().Length, "two choices are a list")
	Seams.Stub(ManifestFindEntryByPath, _THME_Answer.Bind(Map("preset_values", [0, -1])))
	Refusal := _THMG_Refusal(_TH_LoneTapChoicesMs)
	Assert(Refusal != "<accepted>" && Refusal != Missing, "a choice no window can have is refused: " . Refusal)
}
Test("tap-hold prompts: the lone tap choices come whole from the manifest", () => _THME_In(_THME_LoneTapChoicesBody))

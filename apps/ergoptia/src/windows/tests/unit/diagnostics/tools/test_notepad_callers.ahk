; tests/unit/diagnostics/tools/test_notepad_callers.ahk

; ==============================================================================
; MODULE: Notepad Receiving Diagnostic Behavior
; DESCRIPTION:
; Runs tools/diagnostics/notepad-callers.ahk in a child process the way its
; supervisor does, in front of a fake editor, driver and native worker, and
; states what it accepts, what it prints and above all what it refuses: a proof
; tool must never report a success it has not observed.
; ==============================================================================

#Requires AutoHotkey v2.0

_NPC_Script() => DiagnosticChild_Tool("notepad-callers.ahk")
_NPC_Worker() => RepoPaths.Abs("ergoptia.windows") . "\vendor\ergopti_nav_owner.dll"

; Writes the wrapper a supervisor would generate and runs it. Admitted is the
; line that declares the owned runner; Body reads the result.
_NPC_Run(Arguments, Body, TimeoutMs := TEST_NATIVE_SETTLE_TIMEOUT_MS, Admitted := "global _OWNED_NOTEPAD_DIAGNOSTIC_RUNNER := true") {
	Folder := DiagnosticChild_Folder("notepad_callers")
	try {
		Wrapper := Folder . "\probe.ahk"
		FileAppend("#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n" . Admitted . "`n"
			. "#Include " . A_ScriptDir . "\fixtures\diagnostics\notepad_harness.ahk`n"
			. "#Include " . _NPC_Script() . "`n", Wrapper, "UTF-8")
		Resolved := []
		for Argument in Arguments
			Resolved.Push(Argument == "<folder>" ? Folder : Argument)
		Result := DiagnosticChild_Run(Wrapper, Resolved, Folder, TimeoutMs)
		Result.Output := StrReplace(Result.Output, "`r")
		if InStr(Result.Output, "no-foreground")
			TestNotExecuted("This host does not let a child process take the foreground.")
		Body(Result)
	} finally try DirDelete(Folder, true)
}

; The lines of a transcript, in order, compared as one text.
_NPC_Lines(Lines*) {
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}

_NPC_Count(Text, Needle) => (StrLen(Text) - StrLen(StrReplace(Text, Needle))) // StrLen(Needle)

; Window handles and process ids differ on every run.
_NPC_Stable(Text) => RegExReplace(Text, "(begin \d+) \d+ \d+ \d+", "$1")

_NPC_DirectRunRefused() {
	Refusal := "Use notepad-callers.ps1 -Interactive; direct execution is refused.`n"
	Folder := DiagnosticChild_Folder("notepad_callers")
	try {
		Result := DiagnosticChild_Run(_NPC_Script(), [], Folder)
		AssertTrue(Result.Ended, "a refusal ends at once")
		AssertEqual(2, Result.Exit, Result.Output)
		AssertEqual(Refusal, StrReplace(Result.Output, "`r"), "run by hand, it says to use the supervisor")
	} finally DirDelete(Folder, true)
	for Admitted in ["", "global _OWNED_NOTEPAD_DIAGNOSTIC_RUNNER := false"] {
		Declared := Admitted
		Body(Result) {
			AssertEqual(2, Result.Exit, Result.Output)
			AssertEqual(Refusal, Result.Output, "a runner that does not admit itself is refused: " . Declared)
		}
		_NPC_Run(["none"], Body, TEST_NATIVE_SETTLE_TIMEOUT_MS, Admitted)
	}
}
Test("Notepad caller diagnostic: refuses to run outside its supervisor (notepad-callers-direct)", _NPC_DirectRunRefused)

_NPC_Probe() {
	Body(Result) {
		AssertTrue(Result.Ended, Result.Output)
		AssertEqual(0, Result.Exit, Result.Output)
		AssertEqual(_NPC_ProbeTranscript(), Result.Output, "every guard answers as stated")
	}
	_NPC_Run(["probe", "<folder>"], Body)
}
Test("Notepad caller diagnostic: admits only its own window, editor, selection and document (notepad-callers-probe)",
	_NPC_Probe)

_NPC_ProbeTranscript() {
	Identity := "Owned window/control identity changed."
	Document := "The exclusive synthetic document is no longer selected."
	Selection := "Requested selection was not observed."
	Bound := "Owned synthetic document exceeded read bound."
	Changed := "Owned document changed or read was truncated."
	Outside := "Characterization document is outside its synthetic bound."
	Count := "Characterization WM_GETTEXT count is invalid."
	Whole := "Synthetic whole-document selection was refused."
	Extent := "Synthetic native extent was refused."
	return _NPC_Lines("owner: ok ", "dead-process: Owned process is not live.", "other-pid: " . Identity,
		"control-not-child: " . Identity, "wrong-class: Unexpected owned control class.",
		"foreign-control: " . Identity, "foreign-window: " . Identity, "seed-unset: " . Document,
		"seed-empty: " . Document, "seed-elsewhere: " . Document, "send-dead: Owned process is not live.",
		"send-dead-messages: 0", "send: ok 6", "select: ok 2,4", "select-first: " . Selection,
		"select-last: " . Selection, "replace: ok abΩ😀ef", "replace-messages: |194 1",
		"read: ok déjà 😀 ok", "read-bound: ok 4095", "read-over: " . Bound, "read-negative: " . Bound,
		"read-short: " . Changed, "read-changed: " . Changed, "read-nul: Owned Unicode read length mismatch.",
		"snapshot: ok 7 7 7 déjà 😀", "snapshot-bound: ok 70000 70000 70000 aaaaaaaaaaaaaaaaaaaa",
		"snapshot-over: " . Outside, "snapshot-changed: Characterization length changed during read.",
		"snapshot-count-capacity: " . Count,
		"snapshot-count-last: Characterization read count does not match UTF-16.",
		"snapshot-count-negative: " . Count, "snapshot-negative: " . Outside, "snapshot-short: ok 3 2 2 ab",
		"reset: ok 6 graine", "reset-messages: |177 0 -1|176 |194 1|177 0 -1|176 ",
		"reset-after-bound: ok 70000", "reset-after-over: " . Extent, "reset-after-start: " . Extent,
		"reset-first-bound: ok 6", "reset-first-over: " . Whole, "reset-first-start: " . Whole,
		"focus: ok 1", "focus-refused: Owned editor focus was not observed.",
		"focus-activation: Owned Notepad activation was refused.", "focus-activation-waited: 1",
		"host: 41 42 notepad.exe Notepad 1 owned synthetic 0", "seed: ok déjà |3,3", "assert: ok ",
		"assert-first: the actual receiving caret starts at the exact DWORD",
		"assert-last: the actual receiving caret is collapsed at the exact DWORD",
		"assert-text: the actual receiving document must match the literal oracle")
}

_NPC_Port() {
	Body(Result) {
		AssertEqual(0, Result.Exit, Result.Output)
		AssertEqual(_NPC_Lines("begin: 0 active=1 token=77 closed=0 phase=0|begin 77 11 22 33 [dél] [neuf]",
			"begin-refused: 5 active=0 token=77 closed=0 phase=0|begin 77 11 22 33 [] [neuf]",
			"poll: 4 9 active=0 token=77 closed=0 phase=4|poll 78",
			"poll-silent: 0 0 active=0 token=77 closed=0 phase=0|poll 79",
			"poll-refused: Actual caller native poll refused: 3",
			"close-refused: 2 active=1 token=77 closed=0 phase=0|close 81",
			"close: 0 active=0 token=77 closed=1 phase=0|close 82",
			"close-again: 0 active=0 token=77 closed=2 phase=0|close 83", "wait: ok ", "wait-calls: 3 critical=000",
			"wait-unretired: AHK caller completed before actual native retirement."), Result.Output,
			"the worker is owned until its own close succeeds, and a refusal is never swallowed")
	}
	_NPC_Run(["port"], Body)
}
Test("Notepad caller diagnostic: keeps native ownership until the worker retires (notepad-callers-port)", _NPC_Port)

_NPC_WaitDebt() {
	Body(Result) {
		AssertFalse(Result.Ended, "an owner that never settles keeps the diagnostic alive: " . Result.Output)
		AssertEqual("DEBT actual caller native owner did not settle`n", Result.Output,
			"it says once what it still owns and never reports a completion")
	}
	_NPC_Run(["wait-debt"], Body, 9000)
}
Test("Notepad caller diagnostic: an unsettled native owner is a debt, never a pass (notepad-callers-wait-debt)",
	_NPC_WaitDebt)

_NPC_Caller() {
	Body(Result) {
		AssertEqual(0, Result.Exit, Result.Output)
		AssertEqual(_NPC_CallerTranscript(), _NPC_Stable(Result.Output), "each false observation is refused")
	}
	_NPC_Run(["caller"], Body)
}
Test("Notepad caller diagnostic: refuses every unobserved LLM or hotstring outcome (notepad-callers-caller)",
	_NPC_Caller)

_NPC_CallerTranscript() {
	Caret := "the actual receiving caret starts at the exact DWORD"
	Collapsed := "the actual receiving caret is collapsed at the exact DWORD"
	Oracle := "the actual receiving document must match the literal oracle"
	Text := _NPC_Lines("llm-none: ok ",
		"llm-log: |llm snapshot=snapshot sendlevel=2 buffer=[Avant. Je sui😀] document=[Avant. Je sui😀] caret=15"
		. " rewrite=[is là.][i😀][Avant. Je sui😀][2]|begin 101 [i😀] [is là.]|poll 101|decide 101 1|close 101",
		"llm-dispatch: actual LLM acceptance dispatches",
		"llm-no-owner: actual LLM dispatch publishes its native owner",
		"llm-early-mirror: dispatch must not publish the replacement mirror",
		"llm-early-outcome: dispatch is not completion",
		"llm-phase: the actual native receiver verifies the LLM edit",
		"llm-double-close: the actual worker retires once",
		"llm-keyboard: the actual caller must not send keyboard or clipboard paste",
		"llm-mirror: actual LLM completion commits its exact mirror",
		"llm-outcome: actual LLM completion accepts the offer", "llm-text: " . Oracle, "llm-caret: " . Caret,
		"llm-selection: " . Collapsed, "hse-none: ok ", "hse-none-consumed: [-.]",
		"hse-log: |hse trigger=[ct★] length=3 replacement=[c’est] star=0 sensitive=0 conform=1 end=[ ] consumed=[ ]"
		. " window=0 buffers=[CT★ ][CT★ ][CT★ ] control=1 document=[CT★ ] caret=4|begin 114 [CT★ ] [C’EST]"
		. "|poll 114|decide 114 1|close 114")
	for Pair in [["not-map", "actual HSE dispatch transfers a pending native owner"],
		["not-pending", "actual HSE dispatch transfers a pending native owner"],
		["early-buffer", "HSE dispatch cannot publish the replacement mirror"],
		["phase", "the actual native receiver verifies the HSE edit"],
		["double-close", "HSE retires the actual native worker once"],
		["not-final", "actual HSE completion commits the fire"],
		["buffer", "actual HSE completion commits its exact mirror"],
		["mirror", "the canonical LLM mirror follows the HSE replacement"],
		["ring", "the ring follows the visible replacement"],
		["queue", "only verified HSE completion queues one fire"],
		["text", Oracle], ["caret", Caret], ["selection", Collapsed]]
		Text .= _NPC_Lines("hse-" . Pair[1] . ": " . Pair[2], "hse-" . Pair[1] . "-consumed: [-.]")
	return Text . _NPC_Lines("hse-star: ok ",
		"hse-star-log: |hse trigger=[ct★] length=3 replacement=[c’est] star=1 sensitive=0 conform=1 end=[]"
		. " consumed=[-.] window=0 buffers=[ct★][ct★][ct★] control=1 document=[ct★] caret=3"
		. "|begin 127 [ct★] [c’est]|poll 127|decide 127 1|close 127")
}

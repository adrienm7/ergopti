; apps/ergoptia/src/windows/tests/unit/ai/actions/test_tone_steps_and_answers.ahk

; ==============================================================================
; MODULE: Tone Steps and Answers (Windows)
; DESCRIPTION:
; The edges of the tone ladder (ai/engine/prediction/tone.ahk): each end of it
; in each direction, the four actions, what a remembered rewrite must hold to
; count, and how the model's answer is unwrapped before it replaces the
; selection.
;
; ROOT CAUSE ENCODED:
; The shared corpus covers ordinary answers. An answer unwrapped one character
; short, or a memory matched by a value that is no text, replaces the user's
; selection with something they never saw. The expected answers here are those
; the shared Lua module gives.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ The Ladder =======
; =============================
; =============================

; @returns {String} The message of the ValueError Callback raises.
_LTSA_Refusal(Callback) {
	Refusal := ""
	try
		Callback()
	catch ValueError as Err
		Refusal := Err.Message
	return Refusal
}

; Level, direction, cycle, the next level.
_LTSA_Steps() {
	for Row in [
		[1, 1, false, 2], [2, 1, false, 3], [3, 1, false, 4], [4, 1, false, 0],
		[4, -1, false, 3], [3, -1, false, 2], [2, -1, false, 1], [1, -1, false, 0],
		[4, 1, true, 1], [1, -1, true, 4], [1, 1, true, 2], [4, -1, true, 3],
	]
		AssertEqual(Row[4], LLM_Tone_Step(Row[1], Row[2], Row[3]),
			"level " . Row[1] . ", direction " . Row[2] . ", cycle " . Row[3])
}
Test("LLM tone: every level steps both ways, stopping or wrapping at each end", _LTSA_Steps)

_LTSA_RefusedSteps() {
	Direction := "LLM_Tone_Step: direction must be MORE_FORMAL or MORE_FAMILIAR."
	for Value in [0, 2, -2, 1.0, "", "up"]
		AssertEqual(Direction, _LTSA_Refusal(LLM_Tone_Step.Bind(2, Value, false)),
			"<" . Value . "> is no direction")
	for Value in [0, 5, 2.0, "two"]
		AssertEqual("LLM_Tone_Step: level out of range: " . Value . ".",
			_LTSA_Refusal(LLM_Tone_Step.Bind(Value, 1, false)), "<" . Value . "> is no level")
}
Test("LLM tone: a direction or a level outside the ladder is refused by name", _LTSA_RefusedSteps)

; Action id, direction, cycle.
_LTSA_Actions() {
	Actions := LLM_ToneActions()
	AssertEqual(4, Actions.Count, "one action per direction and end")
	for Row in [
		["llm_tone_more_formal", 1, false], ["llm_tone_more_familiar", -1, false],
		["llm_tone_more_formal_cycle", 1, true], ["llm_tone_more_familiar_cycle", -1, true],
	] {
		AssertEqual(Row[2], Actions[Row[1]].Direction, Row[1] . ": direction")
		AssertEqual(Row[3], Actions[Row[1]].Cycle, Row[1] . ": cycle")
	}
}
Test("LLM tone: the four actions step one way and stop or wrap", _LTSA_Actions)





; =============================
; =============================
; ======= 2/ The Memory =======
; =============================
; =============================

_LTSA_AssertPlan(Selection, Memory, Source, Level, ProfileId, Message) {
	Plan := LLM_Tone_Plan(Selection, Memory, 1, false, &Reason)
	AssertTrue(Plan is Map, Message . ": a step is planned")
	AssertEqual(Source, Plan["source"], Message . ": source")
	AssertEqual(Level, Plan["level"], Message . ": level")
	AssertEqual(ProfileId, Plan["profile_id"], Message . ": profile")
	AssertEqual("", Reason, Message . ": no reason")
}

_LTSA_MemoryMatch() {
	Memory := LLM_Tone_Remember(Map("source", "salut", "level", 1), "Bonjour")
	AssertEqual(3, Memory.Count, "a memory holds a source, an output and a level")
	AssertEqual("salut", Memory["source"], "the original text")
	AssertEqual("Bonjour", Memory["output"], "the rewrite")
	AssertEqual(1, Memory["level"], "its level")
	_LTSA_AssertPlan("Bonjour", Memory, "salut", 2, "tone_neutral", "the rewrite still selected")
	_LTSA_AssertPlan("bonjour", Memory, "bonjour", 3, "tone_formal", "another case is another text")
	_LTSA_AssertPlan("Bonjour ", Memory, "Bonjour ", 3, "tone_formal", "a longer selection is another text")
	; The text "5" and the number 5 compare equal in AutoHotkey
	_LTSA_AssertPlan("5", Map("source", "cinq", "output", 5, "level", 1), "5", 3, "tone_formal",
		"a memory whose output is no text")
	_LTSA_AssertPlan("Bonjour", Map("source", "salut", "level", 1), "Bonjour", 3, "tone_formal",
		"a memory without an output")
	_LTSA_AssertPlan("Bonjour", "Bonjour", "Bonjour", 3, "tone_formal", "a memory that is no record")
}
Test("LLM tone: only the exact rewrite still selected counts as remembered", _LTSA_MemoryMatch)

_LTSA_BlankSelections() {
	for Selection in ["", " ", "`t", "`n", "`v", "`f", "`r", " `t`r`n", 0, Map()] {
		Reason := "unset"
		AssertEqual("", LLM_Tone_Plan(Selection, "", 1, false, &Reason), "case " . A_Index . ": no plan")
		AssertEqual("empty_selection", Reason, "case " . A_Index . ": reason")
	}
	; A no-break space is text for the shared %s class
	_LTSA_AssertPlan(Chr(0x00A0), "", Chr(0x00A0), 3, "tone_formal", "a no-break space")
	_LTSA_AssertPlan(" a", "", " a", 3, "tone_formal", "one letter")
}
Test("LLM tone: a selection of whitespace alone plans nothing", _LTSA_BlankSelections)





; =============================
; =============================
; ======= 3/ The Answer =======
; =============================
; =============================

; Raw answer, the rewrite, and what the pair shows.
_LTSA_AnswerTable() {
	OpenCurly := Chr(0x201C)
	CloseCurly := Chr(0x201D)
	OpenAngle := Chr(0x00AB)
	CloseAngle := Chr(0x00BB)
	return [
		['REWRITE: "x"', "x", "straight quotes around one letter"],
		["REWRITE: " . OpenCurly . "x" . CloseCurly, "x", "curly quotes around one letter"],
		["REWRITE: " . OpenAngle . " x " . CloseAngle, "x", "guillemets and their spaces"],
		['REWRITE: ""', '""', "an empty pair is the text itself"],
		['REWRITE: "', '"', "one quote is the text itself"],
		['REWRITE: "a', '"a', "an opening quote alone stays"],
		['REWRITE: a"', 'a"', "a closing quote alone stays"],
		["REWRITE: " . OpenCurly . 'a"', OpenCurly . 'a"', "an unmatched pair stays"],
		['REWRITE: "' . OpenCurly . "a" . CloseCurly . '"', OpenCurly . "a" . CloseCurly,
			"only the outer pair is the model's"],
		["REWRITE:`n`n  foo `nbar", "foo", "the first line after the tag"],
		["REWRITE: a`rb", "a", "a carriage return ends the line"],
		["rewrite `v: `fa b`f`v", "a b", "form feeds and vertical tabs are whitespace"],
		["REWRITE:a", "a", "no space after the colon"],
		["REWRITE: **a** b", "a b", "bold marks are removed"],
		["REWRITE: ** a **", "a", "and the spaces they leave"],
		["note REWRITE: a REWRITE: b", "a REWRITE: b", "the first tag opens the rewrite"],
		["REWRITE:", "", "a tag alone"],
		["REWRITE a", "", "a tag without its colon"],
		["", "", "an empty answer"],
	]
}

_LTSA_Answers() {
	for Row in _LTSA_AnswerTable()
		AssertEqual(Row[2], LLM_Tone_Extract(Row[1]), Row[3])
	AssertEqual("", LLM_Tone_Extract(Map()), "an answer that is no text holds no rewrite")
}
Test("LLM tone: the answer is unwrapped to the rewrite alone", _LTSA_Answers)

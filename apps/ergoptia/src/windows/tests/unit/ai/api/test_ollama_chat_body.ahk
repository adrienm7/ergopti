; tests/unit/ai/api/test_ollama_chat_body.ahk

; ==============================================================================
; MODULE: Ollama Chat Body Tests
; DESCRIPTION:
; The body a prediction posts to /api/chat is the only thing Ollama sees of it.
; Each case compares the complete body or the complete turn list with a literal,
; so a missing separator, a wrong role, a stop list of the other mode or an
; output budget of zero all show, whatever part of the body they reach.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ JSON escape =======
; ==============================
; ==============================

; Every character sits between two letters, so an escape that dropped what came
; before it would lose the first letter.
_OCBD_EscapesEachCharacter() {
	Vectors := [
		["\", "\\"], ['"', '\"'], ["`n", "\n"], ["`r", "\r"], ["`t", "\t"],
		[Chr(1), "\u0001"], [Chr(8), "\u0008"], [Chr(0x1F), "\u001F"],
		[" ", " "], ["!", "!"], ["/", "/"], [Chr(0x7F), Chr(0x7F)],
		[Chr(0xE9), Chr(0xE9)], [Chr(0x1F642), Chr(0x1F642)]
	]
	for Vector in Vectors
		AssertEqual("a" . Vector[2] . "b", _LLM_Ollama_EscapeJSON("a" . Vector[1] . "b"),
			"character " . Ord(Vector[1]) . " between two letters")
	AssertEqual("", _LLM_Ollama_EscapeJSON(""), "an empty text stays empty")
	AssertEqual("\\\n\t\\", _LLM_Ollama_EscapeJSON("\`n`t\"), "adjacent escapes keep their order")
}
Test("Ollama chat body: every character is escaped as JSON asks", _OCBD_EscapesEachCharacter)





; =============================
; =============================
; ======= 2/ Stop lists =======
; =============================
; =============================

; The two lists of inference.json, as the body carries them.
global _OCBD_BATCH_STOPS := '"<|eot_id|>","<|im_end|>","[/INST]","PREFIX:","TAIL:"'
global _OCBD_LINE_STOPS := _OCBD_BATCH_STOPS . ',"\n\n","===","\n","\r","</","Suite finale","SUITE","NEXT_WORDS:"'

_OCBD_Join(Items) {
	Text := ""
	for Index, Item in Items
		Text .= (Index == 1 ? "" : ",") . '"' . StrReplace(StrReplace(Item, "`n", "\n"), "`r", "\r") . '"'
	return Text
}

_OCBD_LineModeFollowsThePrompt() {
	AssertTrue(_LLM_Ollama_IsLineMode("Continue the sentence.", false), "a plain prompt answers on one line")
	AssertFalse(_LLM_Ollama_IsLineMode("Continue the sentence.", true), "a batch answers on several lines")
	AssertFalse(_LLM_Ollama_IsLineMode("Answer with TAIL_CORRECTED: text", false), "a labelled answer is not one line")
	AssertFalse(_LLM_Ollama_IsLineMode("Answer with NEXT_WORDS: text", false), "either label is enough")
	AssertFalse(_LLM_Ollama_IsLineMode("TAIL_CORRECTED then NEXT_WORDS", false), "both labels too")
	AssertTrue(_LLM_Ollama_IsLineMode("", false), "no instruction answers on one line")
}
Test("Ollama chat body: only a plain single request answers on one line", _OCBD_LineModeFollowsThePrompt)

_OCBD_StopListFollowsTheMode() {
	global _OCBD_BATCH_STOPS, _OCBD_LINE_STOPS
	AssertEqual(_OCBD_LINE_STOPS, _OCBD_Join(_LLM_Ollama_StopsArray("", true, false)), "one line")
	AssertEqual(_OCBD_BATCH_STOPS, _OCBD_Join(_LLM_Ollama_StopsArray("", false, false)), "several lines")
	AssertEqual(_OCBD_BATCH_STOPS, _OCBD_Join(_LLM_Ollama_StopsArray("", true, true)), "a batch wins over the line mode")
	AssertEqual(_OCBD_BATCH_STOPS, _OCBD_Join(_LLM_Ollama_StopsArray("", false, true)), "a batch")
	AssertEqual(_OCBD_LINE_STOPS, _OCBD_Join(_LLM_Ollama_StopsArray([], true, false)), "an empty list means the default")
	AssertEqual(_OCBD_LINE_STOPS, _OCBD_Join(_LLM_Ollama_StopsArray("END", true, false)), "a text is not a list")
	AssertEqual('"END"', _OCBD_Join(_LLM_Ollama_StopsArray(["END"], true, false)), "one caller stop replaces the default")
	AssertEqual('"A","B"', _OCBD_Join(_LLM_Ollama_StopsArray(["A", "B"], false, true)), "caller stops win over the batch")
}
Test("Ollama chat body: the stop list is the caller's, else the one of the mode", _OCBD_StopListFollowsTheMode)

_OCBD_StopListIsSerialised() {
	AssertEqual('"A"', _LLM_Ollama_StopsJson(["A"], true, false), "one stop has no separator")
	AssertEqual('"A","\n","\"q\""', _LLM_Ollama_StopsJson(["A", "`n", '"q"'], true, false), "three stops, escaped")
	AssertEqual('"A","B"', _LLM_Ollama_StopsJson(["", "A", "", "B", ""], true, false), "an empty stop is skipped wherever it is")
	AssertEqual("", _LLM_Ollama_StopsJson([""], true, false), "nothing is left of one empty stop")
}
Test("Ollama chat body: stops are escaped, separated and never empty", _OCBD_StopListIsSerialised)





; ========================
; ========================
; ======= 3/ Turns =======
; ========================
; ========================

; @returns {String} The turns as role=content, separated by a bar.
_OCBD_Turns(SystemPrompt, FullText, TailText) {
	Text := ""
	for Index, Turn in _LLM_Ollama_BuildMessages(SystemPrompt, FullText, TailText) {
		AssertEqual(2, Turn.Count, "a turn carries its role and its content only")
		Text .= (Index == 1 ? "" : " | ") . Turn["role"] . "=" . Turn["content"]
	}
	return Text
}

_OCBD_TurnsFollowTheTemplate() {
	AssertEqual("system=Continue. | user=typed text", _OCBD_Turns("Continue.", "typed text", "text"),
		"instructions first, the typed text last")
	AssertEqual("system=Before  after. | user=typed text", _OCBD_Turns("Before {context} after.", "typed text", "text"),
		"the context leaves the instructions, so their tokens stay cached")
	AssertEqual("user=typed text", _OCBD_Turns("", "typed text", "text"), "no instructions, no system turn")
	AssertEqual("user=typed text", _OCBD_Turns("{context}", "typed text", "text"), "nothing left, no system turn")
	AssertEqual("user=typed text", _OCBD_Turns(" `t`r`n {context} `n", "typed text", "text"), "blank instructions are none")
	AssertEqual("system= Keep the margins. `n | user=typed text", _OCBD_Turns(" Keep the margins. `n", "typed text", "text"),
		"instructions that say something keep their own blanks")
	AssertEqual('system=Use PREFIX and TAIL. | user=PREFIX: "typed text"`nTAIL: "text"',
		_OCBD_Turns("Use PREFIX and TAIL.", "typed text", "text"), "a prefix and tail template quotes both")
	AssertEqual("system=Use PREFIX only. | user=typed text", _OCBD_Turns("Use PREFIX only.", "typed text", "text"),
		"PREFIX alone is an ordinary word")
	AssertEqual("system=Use TAIL only. | user=typed text", _OCBD_Turns("Use TAIL only.", "typed text", "text"),
		"TAIL alone is an ordinary word")
}
Test("Ollama chat body: the turns follow the prompt template", _OCBD_TurnsFollowTheTemplate)





; ================================
; ================================
; ======= 4/ Complete body =======
; ================================
; ================================

; Runs one case with a known keep-alive, whatever the tests before it loaded.
_OCBD_WithKeepAlive(KeepAlive, Body) {
	global LLM_OLLAMA_KEEP_ALIVE
	Saved := LLM_OLLAMA_KEEP_ALIVE
	try {
		LLM_OLLAMA_KEEP_ALIVE := KeepAlive
		return Body.Call()
	} finally LLM_OLLAMA_KEEP_ALIVE := Saved
}

_OCBD_CompleteBody() {
	global _OCBD_BATCH_STOPS, _OCBD_LINE_STOPS
	Expected := '{"model":"m\"1\"","messages":[{"role":"system","content":"Say \"it\""},'
		. '{"role":"user","content":"a\nb"}],"stream":false,"think":false,"keep_alive":"7m",'
		. '"options":{"temperature":0.5,"num_predict":42,"thinking_budget":0,"stop":[' . _OCBD_LINE_STOPS . ']}}'
	AssertEqual(Expected, _OCBD_WithKeepAlive("7m", () => LLM_BuildOllamaPayload('m"1"', 'Say "it"', "a`nb", 0.5,
		false, "", 42)), "a line request")
	Expected := '{"model":"m","messages":[{"role":"user","content":"PREFIX: \"full\"\nTAIL: \"end\""}],'
		. '"stream":true,"think":false,"keep_alive":"30m",'
		. '"options":{"temperature":0,"num_predict":150,"thinking_budget":0,"stop":["X"]}}'
	Body := _OCBD_WithKeepAlive("", () => LLM_BuildOllamaPayload("m", "PREFIX TAIL", "full", 0, true, ["X"], "", true, "end"))
	AssertEqual(Expected, StrReplace(Body, '{"role":"system","content":"PREFIX TAIL"},', "", true, &Removed),
		"a streamed request with the caller's stops, the default budget and the default keep-alive")
	AssertEqual(1, Removed, "the instructions are the first turn")
	AssertContains(_OCBD_WithKeepAlive("7m", () => LLM_BuildOllamaPayload("m", "Continue.", "t", 0, false, "", 5, true)),
		'"stop":[' . _OCBD_BATCH_STOPS . ']}}', "a batch request stops on the batch list")
}
Test("Ollama chat body: the complete body is the one Ollama expects", _OCBD_CompleteBody)

_OCBD_OutputBudget() {
	for Vector in [[42, 42], [1, 1], [12.9, 12], [0, 150], [-3, 150], ["", 150], ["many", 150]]
		AssertContains(LLM_BuildOllamaPayload("m", "s", "u", 0, false, "", Vector[1]),
			',"num_predict":' . Vector[2] . ',"thinking_budget"', "budget <" . Vector[1] . ">")
}
Test("Ollama chat body: an unusable output budget takes the shared default", _OCBD_OutputBudget)

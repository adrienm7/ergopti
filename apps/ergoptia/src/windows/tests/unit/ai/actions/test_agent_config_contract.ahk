; tests/unit/ai/actions/test_agent_config_contract.ahk

; ==============================================================================
; MODULE: AI Agent Configuration Contract (Windows)
; DESCRIPTION:
; A malformed agent.json fails loudly before a half-configured request is sent.
; A minimal valid configuration, written here field by field, is damaged one
; field at a time; the refusal must name that very field.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared fixture =======
; =================================
; =================================

; The smallest configuration the agent accepts: every count at 1, every list
; with one entry, the four field types and equal learning bounds.
global LAKC_VALID := '{"intents":["mail"],"default_models":{"local":"tiny"},'
	. '"system1":{"pause_ms":1,"min_chars":1,"max_tokens":1,"threshold":0.5,"prompt":"p",'
	. '"jev":{"question_id":"q","instructions":"i","criteria":{"mail":"m"}}},'
	. '"system2":{"max_actions":1,"max_tokens":1,"tag":"T:","user_prefix":"U:","prompt":"p"},'
	. '"actions":{"mail":{"at":{"type":"datetime"},"body":{"type":"text","max":1},'
	. '"to":{"type":"emails","max":1},"via":{"type":"tool"}}},'
	. '"source_kinds":{"selection":"s","command":"c","typing":"t"},'
	. '"default_duration_minutes":1,"max_tools":1,'
	. '"learning":{"step":0.05,"min_threshold":0.5,"max_threshold":0.5},"ics":{"prodid":"x"}}'

; The valid configuration with the field at a dotted path replaced by a JSON
; value, or taken out when the value is "absent".
_LAKC_Damaged(Path, Json) {
	global LAKC_VALID
	Config := JsonParse(LAKC_VALID)
	Keys := StrSplit(Path, ".")
	Field := Keys.Pop()
	Owner := Config
	for Key in Keys
		Owner := Owner[Key]
	if (Json == "absent")
		Owner.Delete(Field)
	else
		Owner[Field] := JsonParse(Json)
	return Config
}

; @returns {String} The validator's refusal, "accepted" when there is none.
_LAKC_Verdict(Config) {
	try _LLM_Agent_ValidateConfig(Config, "cfg")
	catch ValueError as Refusal
		return Refusal.Message
	return "accepted"
}

; Asserts one refusal per damaged value of a field.
_LAKC_Refuse(Path, Values, Expected) {
	for Json in Values
		AssertEqual("cfg" . Expected, _LAKC_Verdict(_LAKC_Damaged(Path, Json)), Path . " = " . Json)
}





; ==========================================
; ==========================================
; ======= 2/ What the file must hold =======
; ==========================================
; ==========================================

_LAKC_AcceptsTheMinimum() {
	global LAKC_VALID
	AssertEqual("accepted", _LAKC_Verdict(JsonParse(LAKC_VALID)), "the smallest valid configuration")
	for Edge in [["system1.threshold", "0"], ["system1.threshold", "1"], ["learning.step", "0"],
		["learning.step", "1"], ["learning.min_threshold", "0"], ["learning.max_threshold", "1"],
		["intents", '["mail","mail"]'], ["system1.pause_ms", "2"]]
		AssertEqual("accepted", _LAKC_Verdict(_LAKC_Damaged(Edge[1], Edge[2])), Edge[1] . " = " . Edge[2])
}
Test("LLM agent config: the smallest complete file is accepted, bounds included", _LAKC_AcceptsTheMinimum)

_LAKC_NamesEveryBrokenBlock() {
	AssertEqual("cfg: the root must be an object.", _LAKC_Verdict([]), "a list is no configuration")
	Blocks := ["system1", "system1.jev", "system1.jev.criteria", "system2", "source_kinds", "learning", "ics"]
	for Block in Blocks
		_LAKC_Refuse(Block, ["absent", "5", '"text"', "[]"], ": " . Block . " must be an object.")
	_LAKC_Refuse("actions", ["absent", "5", "[]", "{}"], ": actions must be a non-empty object.")
	_LAKC_Refuse("actions.mail", ["5", '"text"', "[]"], ": the schema of mail must be an object.")
	_LAKC_Refuse("intents", ["absent", "5", "{}", "[]"], ": intents must be a non-empty array.")
	_LAKC_Refuse("intents", ["[5]", '[""]', '["mail",""]', '["mail",7]'], ": every intent must be a non-empty string.")
}
Test("LLM agent config: a missing, mistyped or empty block is refused by its name", _LAKC_NamesEveryBrokenBlock)

_LAKC_NamesEveryBrokenText() {
	for Field in ["system1.prompt", "system1.jev.question_id", "system1.jev.instructions",
		"system1.jev.criteria.mail", "system2.tag", "system2.user_prefix", "system2.prompt",
		"source_kinds.selection", "source_kinds.command", "source_kinds.typing", "ics.prodid"]
		_LAKC_Refuse(Field, ["absent", "5", '""', "[]"], ": " . Field . " must be a non-empty string.")
	_LAKC_Refuse("default_models", ["absent", "5", "[]"], ": default_models.local must be a non-empty string.")
	_LAKC_Refuse("default_models.local", ["5", '""', "[]"], ": default_models.local must be a non-empty string.")
	AssertThrows(() => _LLM_Agent_ValidateConfig(_LAKC_Damaged("default_models.local", "absent"), "cfg"),
		"a missing local default is refused")
}
Test("LLM agent config: a missing, mistyped or empty text is refused by its name", _LAKC_NamesEveryBrokenText)

_LAKC_NamesEveryBrokenNumber() {
	for Field in ["system1.pause_ms", "system1.min_chars", "system1.max_tokens", "system2.max_actions",
		"system2.max_tokens"]
		_LAKC_Refuse(Field, ["absent", "0", "-1", "1.5", '"3"'], ": " . Field . " must be a positive integer.")
	for Field in ["default_duration_minutes", "max_tools"]
		_LAKC_Refuse(Field, ["absent", "0", "-1", "1.5", '"3"'], "." . Field . " must be a positive integer.")
	for Field in ["system1.threshold", "learning.step", "learning.min_threshold", "learning.max_threshold"]
		_LAKC_Refuse(Field, ["absent", "-0.01", "1.01", "2", "-1", '"0.5"'],
			": " . Field . " must be a number from 0 to 1.")
	_LAKC_Refuse("learning.min_threshold", ["0.51"], ": learning.min_threshold must not exceed max_threshold.")
}
Test("LLM agent config: a count below 1 or a probability outside 0 to 1 is refused", _LAKC_NamesEveryBrokenNumber)

_LAKC_ChecksEveryFieldRule() {
	for Field in ["at", "body", "to", "via"]
		_LAKC_Refuse("actions.mail." . Field, ["5", '{"type":"colour"}', '{"type":5}', '{"type":""}'],
			": mail." . Field . " must name a known field type.")
	AssertThrows(() => _LLM_Agent_ValidateConfig(_LAKC_Damaged("actions.mail.at.type", "absent"), "cfg"),
		"a rule without a type is refused")
	for Field in ["body", "to"]
		_LAKC_Refuse("actions.mail." . Field . ".max", ["absent", "0", '"9"'],
			": mail." . Field . ".max must be a positive integer.")
}
Test("LLM agent config: a field rule names a known type, a text or address list its limit",
	_LAKC_ChecksEveryFieldRule)

_LAKC_ReadsTheFileOnce() {
	Config := LLM_Agent_Config()
	AssertEqual("accepted", _LAKC_Verdict(Config), "the shipped file holds the contract")
	AssertEqual(ObjPtr(Config), ObjPtr(LLM_Agent_Config()), "every reader shares the file read first")
}
Test("LLM agent config: the shipped file is valid and read once", _LAKC_ReadsTheFileOnce)

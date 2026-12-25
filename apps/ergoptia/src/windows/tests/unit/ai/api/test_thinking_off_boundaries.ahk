; apps/ergoptia/src/windows/tests/unit/ai/api/test_thinking_off_boundaries.ahk

; ==============================================================================
; MODULE: Thinking Off Boundaries
; DESCRIPTION:
; The edges of _shared/ai/data/thinking_off.ahk the shared corpus does not
; reach: every refusal of a malformed table or dialect with its reason, glob
; and control selection at their limits, the exact text a merge, a strip and a
; resolve write, and the refusal store at its expiry and size bounds.
;
; ROOT CAUSE ENCODED:
; These rules decide what a provider receives: a table half accepted or a body
; spliced one character off comes back as an HTTP 400 on every request.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Helpers ================
; ===================================
; ===================================

; A families table with one part replaced; every default is valid.
_LTOB_Table(Families := "", Days := "30", Levels := '["low","high"]', Capability := "") {
	if (Families == "")
		Families := '[{"models":["m*"],"controls":[{"kind":"toggle","intent":"off"}]}]'
	if (Capability == "")
		Capability := '{"ttl_hours":1,"providers":{"openrouter":"openrouter"},"page_query":{}}'
	return '{"refusal_expiry_days":' . Days . ',"ollama_think_levels":' . Levels
		. ',"capability_listing":' . Capability . ',"families":' . Families . '}'
}

; A table holding one family written as given.
_LTOB_Family(Family) {
	return _LTOB_Table("[" . Family . "]")
}

; A table holding one family with one control written as given.
_LTOB_Control(Control) {
	return _LTOB_Family('{"models":["m*"],"controls":[' . Control . ']}')
}

; Fails unless Callback throws a ValueError whose message is exactly Reason.
_LTOB_Refused(Callback, Reason, Label) {
	Message := "(accepted)"
	try Callback.Call()
	catch ValueError as Refusal
		Message := Refusal.Message
	AssertEqual(Reason, Message, Label)
}





; ===================================
; ===================================
; ======= 2/ Table validation =======
; ===================================
; ===================================

_LTOB_AcceptedTableKeepsItsValues() {
	Table := _LTOB_Table('[{"models":["A.b_c:d/e@f+g*-1"],"controls":[{"kind":"toggle","intent":"off"},'
		. '{"kind":"effort","intent":"lowest","level":"low"},{"kind":"anthropic_thinking","intent":"off","level":"disabled"},'
		. '{"kind":"anthropic_effort","intent":"lowest","level":"low"},{"kind":"gemini_budget","intent":"off","level":0},'
		. '{"kind":"gemini_level","intent":"lowest","level":"minimal"}],"default_sampling_only":true,"_source":"s"},'
		. '{"models":["n","o"],"controls":[]}]', "1", '["low"]')
	Families := LLM_ThinkingOffParseFamilies(Table)
	AssertEqual(2, Families.Length)
	AssertEqual(86400, Families.ExpirySec, "one day in seconds")
	AssertEqual(1, Families.OllamaLevels.Count)
	AssertTrue(Families.OllamaLevels.Has("low"))
	AssertEqual(3600, Families.Capability["ttl_sec"], "the capability listing is read from the same table")
	AssertEqual("A.b_c:d/e@f+g*-1", Families[1]["models"][1], "every glob character is accepted")
	AssertEqual(6, Families[1]["controls"].Length, "every control kind is accepted")
	AssertEqual("toggle", Families[1]["controls"][1]["kind"])
	AssertEqual(1, Families[1]["default_sampling_only"])
	AssertEqual(0, Families[2]["default_sampling_only"], "absent means the model takes a temperature")
	AssertEqual(2, Families[2]["models"].Length)
	AssertEqual(2592000, LLM_ThinkingOffParseFamilies(_LTOB_Table()).ExpirySec, "thirty days in seconds")
}
Test("LLM thinking off bounds: a valid table is read whole", _LTOB_AcceptedTableKeepsItsValues)

_LTOB_TableRefusals() {
	NoFamilies := "thinking_off.json holds no families array."
	Days := "thinking_off.json refusal_expiry_days must be a positive integer."
	Levels := "thinking_off.json ollama_think_levels must be a non-empty array."
	Level := "thinking_off.json ollama_think_levels holds an invalid level."
	Cases := [
		["[1]", NoFamilies],
		['{"refusal_expiry_days":30}', NoFamilies],
		['{"families":{}}', NoFamilies],
		['{"families":[]}', NoFamilies],
		['{"families":[{}]}', Days],
		[_LTOB_Table(, "0"), Days],
		[_LTOB_Table(, "-1"), Days],
		[_LTOB_Table(, "1.5"), Days],
		[_LTOB_Table(, '"30"'), Days],
		[_LTOB_Table(, , "[]"), Levels],
		[_LTOB_Table(, , '"low"'), Levels],
		['{"families":[{}],"refusal_expiry_days":1}', Levels],
		[_LTOB_Table(, , '["low",1]'), Level],
		[_LTOB_Table(, , '["Low"]'), Level],
		[_LTOB_Table(, , '["low "]'), Level],
		[_LTOB_Table(, , '["a1"]'), Level],
		[_LTOB_Table(, , , "7"), "capability_listing must be an object."],
	]
	for Row in Cases
		_LTOB_Refused(LLM_ThinkingOffParseFamilies.Bind(Row[1]), Row[2], Row[1])
}
Test("LLM thinking off bounds: a malformed table header is refused with its reason", _LTOB_TableRefusals)

_LTOB_FamilyRefusals() {
	Cases := [
		["1", "family 1 is not an object."],
		['{"models":["m"],"controls":[],"extra":1}', "family 1 has an unknown key extra."],
		['{"controls":[]}', "family 1 names no model."],
		['{"models":"m","controls":[]}', "family 1 names no model."],
		['{"models":[],"controls":[]}', "family 1 names no model."],
		['{"models":["m",1],"controls":[]}', "family 1 has an invalid glob."],
		['{"models":["m n"],"controls":[]}', "family 1 has an invalid glob."],
		['{"models":[""],"controls":[]}', "family 1 has an invalid glob."],
		['{"models":["m?"],"controls":[]}', "family 1 has an invalid glob."],
		['{"models":[" m"],"controls":[]}', "family 1 has an invalid glob."],
		['{"models":["m "],"controls":[]}', "family 1 has an invalid glob."],
		['{"models":["m"]}', "family 1 has no controls array."],
		['{"models":["m"],"controls":{}}', "family 1 has no controls array."],
		['{"models":["m"],"controls":[1]}', "family 1 has an invalid control."],
		['{"models":["m"],"controls":[{"intent":"off"}]}', "family 1 has an invalid control."],
		['{"models":["m"],"controls":[{"kind":"other","intent":"off","level":1}]}', "family 1 has an invalid control."],
		['{"models":["m"],"controls":[{"kind":"effort","level":"low"}]}', "family 1 has an invalid control."],
		['{"models":["m"],"controls":[{"kind":"effort","intent":"high","level":"low"}]}', "family 1 has an invalid control."],
		['{"models":["m"],"controls":[{"kind":"toggle","intent":"off","level":"x"}]}', "family 1: a toggle only turns off."],
		['{"models":["m"],"controls":[{"kind":"toggle","intent":"lowest"}]}', "family 1: a toggle only turns off."],
		['{"models":["m"],"controls":[{"kind":"effort","intent":"off"}]}', "family 1: a effort control needs a level."],
		['{"models":["m"],"controls":[{"kind":"effort","intent":"off","level":[1]}]}', "family 1: a effort control needs a level."],
	]
	for Row in Cases
		_LTOB_Refused(LLM_ThinkingOffParseFamilies.Bind(_LTOB_Family(Row[1])), Row[2], Row[1])
	_LTOB_Refused(LLM_ThinkingOffParseFamilies.Bind(_LTOB_Table('[{"models":["m"],"controls":[]},2]')),
		"family 2 is not an object.", "the faulty family is named")
	for Level in ["0", "1.5", '"low"']
		AssertEqual(1, LLM_ThinkingOffParseFamilies(_LTOB_Control(
			'{"kind":"gemini_budget","intent":"off","level":' . Level . '}')).Length, "level " . Level)
}
Test("LLM thinking off bounds: a malformed family is refused with its reason", _LTOB_FamilyRefusals)





; =======================================
; =======================================
; ======= 3/ Dialect validation =========
; =======================================
; =======================================

_LTOB_DialectIsReadAsItsSource() {
	AssertEqual(0, LLM_ThinkingOffParseDialect("").Count, "a provider without a dialect")
	AssertEqual(0, LLM_ThinkingOffParseDialectSpan("").Count, "a provider document without a dialect")
	Text := '{"_note":"x","toggle":{"enable_thinking":false,"_A9":1,"n":{"s":"v","t":true,"f":1.5}},'
		. '"effort":{"reasoning_effort":"$level"}}'
	Span := JsonObjectMemberSpanTree('{"thinking_dialect":' . Text . '}')["thinking_dialect"]
	for Dialect in [LLM_ThinkingOffParseDialect(Text), LLM_ThinkingOffParseDialectSpan(Span)] {
		AssertEqual(2, Dialect.Count, "the comment key is not a kind")
		AssertEqual('{"enable_thinking":false,"_A9":1,"n":{"s":"v","t":true,"f":1.5}}', Dialect["toggle"])
		AssertEqual('{"reasoning_effort":"$level"}', Dialect["effort"])
	}
	Every := LLM_ThinkingOffParseDialect('{"anthropic_thinking":{"a":"$level"},"anthropic_effort":{"b":"$level"},'
		. '"gemini_budget":{"c":"$level"},"gemini_level":{"d":"$level"}}')
	AssertEqual(4, Every.Count)
	AssertThrows(LLM_ThinkingOffParseDialectSpan.Bind("toggle"), "a span that is neither a tree nor absent")
}
Test("LLM thinking off bounds: a dialect keeps the exact source of each template", _LTOB_DialectIsReadAsItsSource)

_LTOB_DialectRefusals() {
	Cases := [
		['{"other":{"a":1}}', "thinking_dialect has an unknown kind other."],
		['{"toggle":1}', "thinking_dialect.toggle has invalid fields."],
		['{"toggle":["a"]}', "thinking_dialect.toggle has invalid fields."],
		['{"toggle":{}}', "thinking_dialect.toggle has invalid fields."],
		['{"toggle":{"1a":1}}', "thinking_dialect.toggle has invalid fields."],
		['{"toggle":{"a-b":1}}', "thinking_dialect.toggle has invalid fields."],
		['{"toggle":{"a b":1}}', "thinking_dialect.toggle has invalid fields."],
		['{"toggle":{"a":null}}', "thinking_dialect.toggle has invalid fields."],
		['{"toggle":{"a":[1]}}', "thinking_dialect.toggle has invalid fields."],
		['{"toggle":{"a":{}}}', "thinking_dialect.toggle has invalid fields."],
		['{"toggle":{"a":{"b":null}}}', "thinking_dialect.toggle has invalid fields."],
		['{"toggle":{"a":{"b c":1}}}', "thinking_dialect.toggle has invalid fields."],
		['{"toggle":{"a":1,"b":null}}', "thinking_dialect.toggle has invalid fields."],
		['{"toggle":{"a":"$level"}}', "thinking_dialect.toggle cannot hold a level."],
		['{"effort":{"a":"low"}}', "thinking_dialect.effort needs a level."],
		['{"effort":{"a":"$LEVEL"}}', "thinking_dialect.effort needs a level."],
	]
	for Row in Cases
		_LTOB_Refused(LLM_ThinkingOffParseDialect.Bind(Row[1]), Row[2], Row[1])
}
Test("LLM thinking off bounds: a malformed dialect is refused with its reason", _LTOB_DialectRefusals)





; =================================
; =================================
; ======= 4/ Matching =============
; =================================
; =================================

_LTOB_Globs() {
	Cases := [
		["abc", "ABC", 1], ["abc", "abd", 0], ["ab*", "ab", 1], ["ab*", "a", 0], ["ab*", "xab", 0],
		["*ab", "ab", 1], ["*ab", "abx", 0], ["*ab", "b", 0], ["a**b", "ab", 1], ["a**b", "axb", 1],
		["a*bc*d", "abcd", 1], ["a*bc*d", "abd", 0], ["a*b*", "ab", 1], ["a*b*", "a", 0],
		["ab*b*", "ab", 0], ["abc*c*", "abc", 0], ["ab*c*", "abc", 1], ["*ab*ab*", "abab", 1],
		["*ab*ab*", "ab", 0], ["ab*b", "ab", 0], ["ab*cd", "abcd", 1], ["a*b", "axxb", 1],
		["a*b", "axxc", 0], ["A*B", "axb", 1],
	]
	for Row in Cases
		AssertEqual(Row[3], LLM_ThinkingOffMatches(Row[1], Row[2]) ? 1 : 0, Row[1] . " / " . Row[2])
	AssertEqual(0, LLM_ThinkingOffMatches(5, "5") ? 1 : 0, "a glob that is no string matches nothing")
	AssertEqual(0, LLM_ThinkingOffMatches("5", 5) ? 1 : 0, "a model that is no string matches nothing")
}
Test("LLM thinking off bounds: a glob matches at its exact limits", _LTOB_Globs)





; ========================================
; ========================================
; ======= 5/ Resolve and Ollama ==========
; ========================================
; ========================================

_LTOB_Families() {
	return LLM_ThinkingOffParseFamilies(_LTOB_Table('['
		. '{"models":["zz","multi*"],"controls":[{"kind":"toggle","intent":"off"},'
		. '{"kind":"effort","intent":"lowest","level":"low"},{"kind":"gemini_budget","intent":"off","level":128}]},'
		. '{"models":["multi*","none*"],"controls":[],"default_sampling_only":true}]'))
}

_LTOB_Dialect() {
	return LLM_ThinkingOffParseDialect('{"toggle":{"b":false,"a":{"x":1}},"effort":{"e":"$level"},'
		. '"gemini_budget":{"g":"$level"}}')
}

; Records what the listing was asked and says the toggle is lacking.
_LTOB_LacksToggle(Asked, Kind, Level, Template) {
	Asked.Push(Kind . "|" . Level . "|" . Template)
	return Kind == "toggle"
}

_LTOB_ResolveSelectsAndWrites() {
	Families := _LTOB_Families(), Dialect := _LTOB_Dialect()
	Kind := "stale"
	R := LLM_ThinkingOffResolve(Families, Dialect, "other", , &Kind)
	AssertEqual(0, R["family"])
	AssertEqual("", R["fields"])
	AssertEqual("", Kind, "no family, no kind")

	R := LLM_ThinkingOffResolve(Families, Dialect, "multi-1", , &Kind)
	AssertEqual(1, R["family"], "the first matching family wins")
	AssertEqual("toggle", Kind)
	AssertEqual('{"a":{"x":1},"b":false}', R["fields"])

	R := LLM_ThinkingOffResolve(Families, Dialect, "multi-1", Map("a", 1), &Kind)
	AssertEqual('{"b":false}', R["fields"], "a refused field is left out")
	R := LLM_ThinkingOffResolve(Families, Dialect, "multi-1", Map("a", 1, "b", 1), &Kind)
	AssertEqual("", R["fields"], "nothing left to send")
	AssertEqual(1, R["family"])
	AssertEqual("toggle", Kind)

	Asked := []
	R := LLM_ThinkingOffResolve(Families, Dialect, "multi-1", , &Kind, _LTOB_LacksToggle.Bind(Asked))
	AssertEqual("effort", Kind, "a control the listing lacks is skipped")
	AssertEqual('{"e":"low"}', R["fields"], "a text level is quoted")
	AssertEqual(2, Asked.Length)
	AssertEqual('toggle||{"b":false,"a":{"x":1}}', Asked[1])
	AssertEqual('effort|low|{"e":"$level"}', Asked[2])

	R := LLM_ThinkingOffResolve(Families, Map("gemini_budget", '{"g":"$level"}'), "multi-1", , &Kind)
	AssertEqual("gemini_budget", Kind, "a kind the dialect lacks is skipped")
	AssertEqual('{"g":128}', R["fields"], "a number level is bare")

	R := LLM_ThinkingOffResolve(Families, Map(), "multi-1", , &Kind)
	AssertEqual(1, R["family"], "a family with no usable control still matches")
	AssertEqual("", R["fields"])
	AssertEqual("", Kind)

	R := LLM_ThinkingOffResolve(Families, Dialect, "none", , &Kind)
	AssertEqual(2, R["family"])
	AssertEqual("", R["fields"])
}
Test("LLM thinking off bounds: the first usable control writes the fields", _LTOB_ResolveSelectsAndWrites)

_LTOB_ApplyReportsItsOutcome() {
	Families := _LTOB_Families(), Dialect := _LTOB_Dialect()
	Body := '{"model":"x"}'
	Family := 9, Kind := "stale", Added := "stale"
	AssertEqual(Body, LLM_ThinkingOffApply(Families, Dialect, "other", Body, , &Family, &Kind, &Added))
	AssertEqual(0, Family)
	AssertEqual("", Kind)
	AssertEqual(0, Added.Length)
	AssertEqual('{"model":"x","a":{"x":1},"b":false}',
		LLM_ThinkingOffApply(Families, Dialect, "multi", Body, , &Family, &Kind, &Added))
	AssertEqual(1, Family)
	AssertEqual("toggle", Kind)
	AssertEqual(2, Added.Length)
	AssertEqual("a", Added[1][1])
	AssertEqual("b", Added[2][1])
}
Test("LLM thinking off bounds: applying reports the family, kind and added paths", _LTOB_ApplyReportsItsOutcome)

_LTOB_DefaultSampling() {
	Families := _LTOB_Families()
	AssertEqual(0, LLM_ThinkingOffDefaultSamplingOnly(Families, "other"), "an unknown model takes a temperature")
	AssertEqual(0, LLM_ThinkingOffDefaultSamplingOnly(Families, "multi"))
	AssertEqual(1, LLM_ThinkingOffDefaultSamplingOnly(Families, "none"))
}
Test("LLM thinking off bounds: only a family that says so refuses a temperature", _LTOB_DefaultSampling)

; The think value of one family made of the given controls.
_LTOB_Think(Controls, Levels := '["low","high"]', Model := "m") {
	Table := _LTOB_Table('[{"models":["m"],"controls":[' . Controls . ']}]', , Levels)
	return LLM_ThinkingOffOllamaThink(LLM_ThinkingOffParseFamilies(Table), Model)
}

_LTOB_OllamaThink() {
	Low := '{"kind":"effort","intent":"lowest","level":"low"}'
	High := '{"kind":"effort","intent":"lowest","level":"high"}'
	Toggle := '{"kind":"toggle","intent":"off"}'
	AssertEqual("false", _LTOB_Think(Low, , "other"), "no family")
	AssertEqual("false", _LTOB_Think(""), "no control")
	AssertEqual('"low"', _LTOB_Think(Low))
	AssertEqual('"high"', _LTOB_Think(High . "," . Toggle), "the first control Ollama carries decides")
	AssertEqual("false", _LTOB_Think(Toggle . "," . Low))
	AssertEqual("false", _LTOB_Think('{"kind":"effort","intent":"off","level":"low"},' . High), "an off intent is false")
	AssertEqual('"low"', _LTOB_Think('{"kind":"effort","intent":"lowest","level":"minimal"},' . Low),
		"a level Ollama does not take is passed over")
	AssertEqual('"low"', _LTOB_Think('{"kind":"effort","intent":"lowest","level":5},' . Low), "a number is no level")
	AssertEqual('"low"', _LTOB_Think('{"kind":"anthropic_effort","intent":"off","level":"high"},' . Low),
		"another kind is not Ollama's")
	AssertEqual("false", _LTOB_Think('{"kind":"anthropic_effort","intent":"lowest","level":"high"}'))
	Bare := [Map("models", ["m"], "controls", [Map("kind", "effort", "intent", "lowest", "level", "low")])]
	AssertEqual("false", LLM_ThinkingOffOllamaThink(Bare, "m"), "a table without levels takes none")
}
Test("LLM thinking off bounds: the Ollama think value follows the first control Ollama carries", _LTOB_OllamaThink)





; =======================================
; =======================================
; ======= 6/ Refusal store ==============
; =======================================
; =======================================

_LTOB_StoreExpiryBounds() {
	Dropped := 7
	Stored := Map("p|m", Map("old", 900, "edge", 901, "now", 1000, "future", 1001, "1bad", 999, "a-b", 999,
		"text", "999"), "nopipe", Map("a", 999), "q|n", "x", "r|o", Map("a", 1))
	Stored[5] := Map("a", 999)
	Refused := LLM_ThinkingOffRefusalsParse(Stored, 1000, 100, &Dropped)
	AssertEqual(1, Refused.Count)
	AssertEqual(2, Refused["p|m"].Count)
	AssertEqual(901, Refused["p|m"]["edge"], "one second before the expiry is kept")
	AssertEqual(1000, Refused["p|m"]["now"])
	AssertEqual(4, Dropped, "every entry left empty or malformed is counted")
	Dropped := 7
	AssertEqual(0, LLM_ThinkingOffRefusalsParse(Map(), 1000, 100, &Dropped).Count)
	AssertEqual(0, Dropped)
	for Row in [["", 0], ["x", 1], [0, 1], [[], 1]] {
		Dropped := 7
		AssertEqual(0, LLM_ThinkingOffRefusalsParse(Row[1], 1000, 100, &Dropped).Count)
		AssertEqual(Row[2], Dropped, "an unreadable store is counted once")
	}
}
Test("LLM thinking off bounds: a stored refusal expires at its exact age", _LTOB_StoreExpiryBounds)

_LTOB_StoreSizeBound() {
	Stored := Map()
	loop 201
		Stored["p|m" . A_Index] := Map("thinking", 1)
	Refused := LLM_ThinkingOffRefusalsParse(Stored, 1, 100, &Dropped)
	AssertEqual(200, Refused.Count)
	AssertEqual(1, Dropped)
	Full := Map()
	loop 200
		AssertEqual(1, LLM_ThinkingOffRecordRefusal(Full, "p", "m" . A_Index, "thinking", 5), "pair " . A_Index)
	AssertEqual(0, LLM_ThinkingOffRecordRefusal(Full, "p", "more", "thinking", 5))
	AssertEqual(200, Full.Count, "a refused record changes nothing")
	AssertEqual(1, LLM_ThinkingOffRecordRefusal(Full, "p", "m1", "other", 9))
	AssertEqual(5, Full["p|m1"]["thinking"])
	AssertEqual(9, Full["p|m1"]["other"])
}
Test("LLM thinking off bounds: the refusal store holds two hundred pairs", _LTOB_StoreSizeBound)





; ========================================
; ========================================
; ======= 7/ Merge, refusal, strip =======
; ========================================
; ========================================

_LTOB_MergeWritesExactText() {
	Added := ["stale"]
	Out := LLM_ThinkingOffMerge('{"b":{"y":2},"a":{"x":1}}', '{"a":{"p":true},"b":{"q":"s"},"n":3,"m":null}', &Added)
	AssertEqual('{"b":{"y":2,"q":"s"},"a":{"x":1,"p":true},"m":null,"n":3}', Out)
	AssertEqual(4, Added.Length)
	AssertEqual("a.p", Added[1][1] . "." . Added[1][2])
	AssertEqual("b.q", Added[2][1] . "." . Added[2][2])
	AssertEqual("m", Added[3][1])
	AssertEqual("n", Added[4][1])
	AssertEqual('{"a":{"x":1,"p":true},"b":{"y":2,"q":"s"}}',
		LLM_ThinkingOffMerge('{"a":{"x":1},"b":{"y":2}}', '{"a":{"p":true},"b":{"q":"s"}}'))
	AssertEqual('{"k":1,"l":2}', LLM_ThinkingOffMerge("{}", '{"k":1,"l":2}'), "no comma in an empty body")
	AssertEqual('{"a":{"k":1}}', LLM_ThinkingOffMerge('{"a":{}}', '{"a":{"k":1}}', &Added))
	AssertEqual(2, Added[1].Length)
	AssertEqual('{"a":{"x":{}},"z":1}', LLM_ThinkingOffMerge('{"a":{"x":{}}}', '{"z":1}'))
	AssertEqual('{"a":1}', LLM_ThinkingOffMerge('{"a":1}', '{"a":{"k":1}}', &Added), "the body's value wins")
	AssertEqual(0, Added.Length)
	AssertEqual('{"a":{"z":1}}', LLM_ThinkingOffMerge('{"a":{"z":1}}', '{"a":5}'))
	AssertEqual('{"a":1}', LLM_ThinkingOffMerge('{"a":1}', "{}"))
}
Test("LLM thinking off bounds: a merge writes the body with only what it adds", _LTOB_MergeWritesExactText)

_LTOB_RefusedFieldNames() {
	Effort := [["output_config", "effort"]]
	Type := [["thinking", "type"]]
	Budget := [["generationConfig", "thinkingConfig", "thinkingBudget"]]
	Cases := [
		[400, "unknown thinking.type", Type, "thinking"],
		[400, "the type is wrong", Type, ""],
		[400, "OUTPUT_CONFIG.EFFORT refused", Effort, "output_config"],
		[400, "no such effort", Effort, ""],
		[400, "a.enabled refused", [["a", "enabled"]], "a"],
		[400, "enabled refused", [["a", "enabled"]], ""],
		[400, "bad type", [["type"]], "type"],
		[400, "unknown enable_thinking", [["chat_template_kwargs", "enable_thinking"]], "chat_template_kwargs"],
		[400, "thinking_budget is refused", Budget, "generationConfig"],
		[400, "THINKINGBUDGET is refused", Budget, "generationConfig"],
		[400, "budget is refused", Budget, ""],
		[400, "no b here: c", [["a"], ["b"]], "b"],
		[401, "unknown thinking.type", Type, ""],
		[500, "unknown thinking.type", Type, ""],
		["400", "unknown thinking.type", Type, ""],
		["", "unknown thinking.type", Type, ""],
		[400, 0, Type, ""],
		[400, "unknown thinking.type", "", ""],
	]
	for Row in Cases
		AssertEqual(Row[4], LLM_ThinkingOffRefusedField(Row[1], Row[2], Row[3]),
			"case " . A_Index)
}
Test("LLM thinking off bounds: a refusal names its field only on a 400 naming an added key", _LTOB_RefusedFieldNames)

_LTOB_StripRemovesOnlyAddedPaths() {
	AssertEqual('{"a":{"c":2},"d":3}',
		LLM_ThinkingOffStrip('{"a":{"b":1,"c":2},"d":3}', [["a", "b"]], "a"))
	AssertEqual('{"a":1}', LLM_ThinkingOffStrip('{"d":3,"a":1}', [["d"]], "d"))
	AssertEqual('{"a":2,"c":1}', LLM_ThinkingOffStrip('{"c":1,"a":2,"x":3}', [["x"]], "x"))
	AssertEqual("{}", LLM_ThinkingOffStrip('{"d":3}', [["d"]], "d"))
	Body := '{"a":"text","k":1}'
	AssertEqual(Body, LLM_ThinkingOffStrip(Body, [["a", "b"]], "a"), "a value that is no object holds no path")
	AssertEqual(Body, LLM_ThinkingOffStrip(Body, [["z"]], "z"), "a path the body lacks changes nothing")
	AssertEqual('{ "k" : 1 }', LLM_ThinkingOffStrip('{ "k" : 1 }', [["z"]], "z"), "not even its spaces")
	AssertEqual(Body, LLM_ThinkingOffStrip(Body, [["k"]], "other"), "only the refused field's paths go")
	AssertEqual(Body, LLM_ThinkingOffStrip(Body, [["k"]], "K"))
	AssertEqual('{"k":1}', LLM_ThinkingOffStrip(Body, [["k", "x"], ["a"]], "a"))
}
Test("LLM thinking off bounds: stripping removes exactly the refused paths", _LTOB_StripRemovesOnlyAddedPaths)

; tests/unit/ai/settings/test_inference_constants.ahk

; ==============================================================================
; MODULE: Inference Constants File (Windows)
; DESCRIPTION:
; How ai/engine/api/common.ahk reads inference.json: the file that is missing,
; unreadable or empty, the sections with their numbers, booleans and texts, and
; the lists of stop sequences. The files are small ones written for each case, so
; an edge of the reader is seen without touching the shipped values.
;
; ROOT CAUSE ENCODED:
; The reader walks the text brace by brace. One step too far takes the next
; section's values, one too short cuts a number, and neither raises an error.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Body with a shared folder that holds only these data files, then removes it.
; @param {Map} Files File name to its text.
_LCMN_WithShared(Files, Body) {
	global _SharedDir
	; The shipped constants are read before the folder changes.
	_LLM_Common_GetInference()
	Saved := _SharedDir
	Root := A_Temp . "\shared_data_test_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Root . "\ai\data")
	try {
		for Name, Text in Files
			FileAppend(Text, Root . "\ai\data\" . Name, "UTF-8-RAW")
		_SharedDir := Root
		Body.Call()
	} finally {
		_SharedDir := Saved
		DirDelete(Root, true)
	}
}

; Runs Body as if the constants were these, or not read yet when they are absent.
_LCMN_WithConstants(Body, Parsed := unset, Raw := unset) {
	global _LLM_COMMON_INFERENCE, _LLM_COMMON_INFERENCE_RAW
	_LLM_Common_GetInference()
	SavedParsed := _LLM_COMMON_INFERENCE, SavedRaw := _LLM_COMMON_INFERENCE_RAW
	try {
		_LLM_COMMON_INFERENCE := unset, _LLM_COMMON_INFERENCE_RAW := unset
		if IsSet(Parsed)
			_LLM_COMMON_INFERENCE := Parsed
		if IsSet(Raw)
			_LLM_COMMON_INFERENCE_RAW := Raw
		Body.Call()
	} finally {
		_LLM_COMMON_INFERENCE := SavedParsed
		_LLM_COMMON_INFERENCE_RAW := SavedRaw
	}
}

; A record as "name=type:value" pairs in name order.
_LCMN_Text(Record) {
	Text := ""
	for Name, Value in Record
		Text .= (A_Index == 1 ? "" : " ") . Name . "=" . (Value is Map ? "{" . _LCMN_Text(Value) . "}" : Type(Value) . ":" . Value)
	return Text
}

_LCMN_Joined(List) {
	Text := ""
	for Item in List
		Text .= "<" . Item . ">"
	return Text
}





; ===========================
; ===========================
; ======= 2/ The file =======
; ===========================
; ===========================

_LCMN_Refusals() {
	for Row in [
		[Map(), "inference.json is required but was not found"],
		[Map("inference.json", "{}"), "inference.json is present but parsed empty"],
		[Map("inference.json", ""), "inference.json is present but parsed empty"],
		[Map("inference.json", "[1, 2]"), "inference.json is present but parsed empty"],
	]
		_LCMN_WithShared(Row[1], _LCMN_WithConstants.Bind(Refused.Bind(Row[2])))
	_LCMN_WithShared(Map("inference.json", '{"a":{"x":1}}'), _LCMN_WithConstants.Bind(Unreadable))
	Refused(Reason) {
		AssertContains(_LNQF_Refusal(_LLM_Common_GetInference), Reason)
	}
	Unreadable() {
		_AAG_WithFn(FSRead, (Self, Path) => false, Both)
		Both() {
			AssertContains(_LNQF_Refusal(_LLM_Common_GetInference), "inference.json could not be read")
			AssertContains(_LNQF_Refusal(_LLM_Common_GetStringArray.Bind("a", "x")), "inference.json unavailable for array extraction")
		}
	}
}
Test("inference constants: a missing, unreadable or empty file is refused", _LCMN_Refusals)

_LCMN_ReadOnce() {
	_LCMN_WithShared(Map("inference.json", '{"a":{"x":1}}'), _LCMN_WithConstants.Bind(Body))
	Body() {
		First := _LLM_Common_GetInference()
		AssertEqual("a={x=Integer:1}", _LCMN_Text(First), "one section is enough")
		AssertEqual(ObjPtr(First), ObjPtr(_LLM_Common_GetInference()), "read once and kept")
	}
}
Test("inference constants: the file is read once", _LCMN_ReadOnce)





; ======================================
; ======================================
; ======= 3/ Sections and values =======
; ======================================
; ======================================

_LCMN_Sections() {
	for Row in [
		['"a":{"x":12}', "a={x=Integer:12}", "the first character to the last"],
		['{"a":{"x":12},"b":{"y":34}}', "a={x=Integer:12} b={y=Integer:34}", "two sections"],
		['{"a": {"x":12}, "a_b" : { "y":34 }}', "a={x=Integer:12} a_b={y=Integer:34}", "spaces, and a name with an underscore"],
		['{"_note":{"x":1},"b":{"y":2}}', "b={y=Integer:2}", "a commented section"],
		['{"a":{"in":{"x":1},"y":2},"b":{"z":3}}', "a={x=Integer:1 y=Integer:2} b={z=Integer:3}", "a nested table stays in its section"],
		['{"a":{"in":{"x":1}},"b":{"z":3}}', "a={x=Integer:1} b={z=Integer:3}", "two braces closed in a row"],
		['{"a":{},"b":{"z":3}}', "a={} b={z=Integer:3}", "an empty section"],
		['{"n":5,"b":{"z":3}}', "b={z=Integer:3}", "a value outside any section"],
		["", "", "no text"],
	]
		AssertEqual(Row[2], _LCMN_Text(_LLM_Common_ParseInferenceJson(Row[1])), Row[3])
}
Test("inference constants: each section holds its own values", _LCMN_Sections)

; A file cut while it was written would give 1 for 12: it is refused whole.
_LCMN_Cut() {
	for Text in ['{"a":{"x":12', '{"b":{"y":34}, "a":{"x":12', '{"a":{"in":{"x":1}']
		AssertContains(_LNQF_Refusal(_LLM_Common_ParseInferenceJson.Bind(Text)), "inference.json is cut inside its section a", Text)
	for Row in [['{"a":{"x":["un"]', "section a"], ['{"a":{"x":["un","de"}}', "list a.x"]]
		_LCMN_WithConstants(_LCMN_CutList.Bind(Row[2]), Map(), Row[1])
}
_LCMN_CutList(Place) {
	AssertContains(_LNQF_Refusal(_LLM_Common_GetStringArray.Bind("a", "x")), "inference.json is cut inside its " . Place)
}
Test("inference constants: an unclosed section or list is refused", _LCMN_Cut)

_LCMN_Values() {
	for Row in [
		['"x":12', "x=Integer:12", "a number"],
		['"x":-1.5,"y":0.25', "x=Float:-1.5 y=Float:0.25", "decimals and signs"],
		['"x":-0.0', "x=Float:0.0", "a zero has no sign"],
		['"x": true, "y": false,"z" : 3', "x=Integer:1 y=Integer:0 z=Integer:3", "booleans"],
		['"x":"true","y":"12"', "x=String:true y=String:12", "a quoted value stays a text"],
		['"s":"_v","t":""', "s=String:_v t=String:", "a text may start with an underscore or be empty"],
		['"_s":"v","_n":1,"_b":true,"k":2', "k=Integer:2", "commented values"],
		['"a_s":"v","a_n":1', "a_n=Integer:1 a_s=String:v", "a name may hold an underscore"],
		['"x1":7,"y2":"v"', "x1=Integer:7 y2=String:v", "or a digit"],
	]
		AssertEqual(Row[2], _LCMN_Text(_LLM_Common_ParseSectionBody(Row[1])), Row[3])
}
Test("inference constants: numbers, booleans and texts keep their type", _LCMN_Values)

_LCMN_Constants() {
	Values := Map("a", Map("x", 0, "y", "v"), "b", Map("z", 1),
		"dedup", Map("enabled_by_default", 1),
		"retry", Map("max_multiplier", 7, "retry_temperature_step", 0.5, "retry_extra_tokens", 9))
	_LCMN_WithConstants(Body, Values)
	Body() {
		AssertEqual(0, _LLM_Common_Cfg("a", "x"), "a zero is a value")
		AssertEqual("v", _LLM_Common_Cfg("a", "y"))
		AssertContains(_LNQF_Refusal(_LLM_Common_Cfg.Bind("a", "z")), "inference.json missing tunable a.z")
		AssertContains(_LNQF_Refusal(_LLM_Common_Cfg.Bind("c", "x")), "inference.json missing tunable c.x")
		AssertEqual("<7><0.5><9>", _LCMN_Joined(LLM_ApiCommon_GetRetryPolicy()), "the retry policy, in order")
		for Row in [[1, true], [0, false], ["yes", false]] {
			Values["dedup"]["enabled_by_default"] := Row[1]
			AssertEqual(Row[2], LLM_ApiCommon_DefaultDedupEnabled(), "deduplication, case " . A_Index)
		}
	}
}
Test("inference constants: a missing one is named, a zero is not missing", _LCMN_Constants)





; =================================
; =================================
; ======= 4/ Lists of texts =======
; =================================
; =================================

_LCMN_Lists() {
	Raw := '{"my_stop":{"line":["decoy"]},"stop_more":{"line":["decoy"]},'
		. '"stop":{"in":{"x":1},"my_line":["decoy"],"line_more":["decoy"],"line":["a","b\n","\"c\""],"nested":[["d"],"e"],"tail":["f"]},'
		. '"later":{"other":["g"],"none":[]}}'
	_LCMN_WithConstants(Body, Map(), Raw)
	Body() {
		for Row in [["stop", "line", '<a><b`n><"c">'], ["stop", "nested", "<d><e>"], ["stop", "tail", "<f>"],
				["later", "other", "<g>"], ["later", "none", ""]]
			AssertEqual(Row[3], _LCMN_Joined(_LLM_Common_GetStringArray(Row[1], Row[2])), Row[1] . "." . Row[2])
		AssertContains(_LNQF_Refusal(_LLM_Common_GetStringArray.Bind("absent", "line")), "inference.json missing section absent")
		AssertContains(_LNQF_Refusal(_LLM_Common_GetStringArray.Bind("stop", "other")), "inference.json missing array stop.other",
			"a list of the next section is not this one's")
	}
}
Test("inference constants: a list is read from its own section only", _LCMN_Lists)

; The last list of a text that ends with it, without a final line break.
_LCMN_ListAtTheEnd() {
	_LCMN_WithConstants(() =>
		AssertEqual("<x><yz>", _LCMN_Joined(_LLM_Common_GetStringArray("s", "k"))), Map(), '"s":{"k":["x","yz"]}')
}
Test("inference constants: a list that ends the file is whole", _LCMN_ListAtTheEnd)

_LCMN_ListWithoutAFirstRead() {
	_LCMN_WithShared(Map("inference.json", '{"stop_sequences":{"batch":["from file"],"line":["l"]}}'),
		_LCMN_WithConstants.Bind(Body))
	Body() {
		global _LLM_COMMON_INFERENCE_RAW
		AssertEqual("<from file>", _LCMN_Joined(LLM_ApiCommon_GetStopSequences("batch")), "the file is read when nothing was")
		AssertEqual("<l>", _LCMN_Joined(LLM_ApiCommon_GetStopSequences("line")))
		_LLM_COMMON_INFERENCE_RAW := '{"stop_sequences":{"batch":["kept"]}}'
		AssertEqual("<kept>", _LCMN_Joined(LLM_ApiCommon_GetStopSequences("batch")), "and not again")
	}
}
Test("inference constants: the stop sequences read the file once", _LCMN_ListWithoutAFirstRead)

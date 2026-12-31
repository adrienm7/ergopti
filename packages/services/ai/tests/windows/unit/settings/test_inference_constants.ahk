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
; The reader once walked the text brace by brace: a brace inside a quoted text ended
; the section there, and its last values were lost without an error.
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
_LCMN_WithConstants(Body, Parsed := unset) {
	global _LLM_COMMON_INFERENCE
	_LLM_Common_GetInference()
	SavedParsed := _LLM_COMMON_INFERENCE
	try {
		_LLM_COMMON_INFERENCE := unset
		if IsSet(Parsed)
			_LLM_COMMON_INFERENCE := Parsed
		Body.Call()
	} finally {
		_LLM_COMMON_INFERENCE := SavedParsed
	}
}

; Runs Body once a file of this text is the shared one, read by nobody yet.
_LCMN_WithFile(Text, Body) {
	_LCMN_WithShared(Map("inference.json", Text), _LCMN_WithConstants.Bind(Body))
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
		[Map("inference.json", "{}"), "inference.json is present but holds no tunable"],
		[Map("inference.json", "[1, 2]"), "inference.json is present but holds no tunable"],
		[Map("inference.json", ""), "inference.json is no valid JSON"],
		[Map("inference.json", '{"a":{"x":12'), "inference.json is no valid JSON"],
		[Map("inference.json", '{"a":{"x":["un","de"}}'), "inference.json is no valid JSON"],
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
			AssertContains(_LNQF_Refusal(_LLM_Common_GetStringArray.Bind("a", "x")), "inference.json could not be read")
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
		['{"a":{"x":12},"b_c":{"y":-1.5}}', "a={x=Integer:12} b_c={y=Float:-1.5}", "two sections"],
		['{"a":{"note":"a } b","x":1},"b":{"y":2}}', "a={note=String:a } b x=Integer:1} b={y=Integer:2}", "a brace closed inside a text"],
		['{"a":{"note":"a { b","x":1},"b":{"y":2}}', "a={note=String:a { b x=Integer:1} b={y=Integer:2}", "a brace opened inside a text"],
		['{"a":{"note":"x \"y\": 3","x":1}}', 'a={note=String:x "y": 3 x=Integer:1}', "a text that looks like a value"],
		['{"a":{"x":true,"y":false,"z":"true","n":"12"}}', "a={n=String:12 x=Integer:1 y=Integer:0 z=String:true}", "booleans, and texts that look like them"],
		['{"a":{"in":{"x":1},"y":2}}', "a={in={x=Integer:1} y=Integer:2}", "a nested table stays its own"],
	]
		_LCMN_WithFile(Row[1], Read.Bind(Row[2], Row[3]))
	Read(Expected, Label) {
		AssertEqual(Expected, _LCMN_Text(_LLM_Common_GetInference()), Label)
	}
}
Test("inference constants: each section holds its own values, whatever their texts", _LCMN_Sections)

_LCMN_Constants() {
	Values := Map("a", Map("x", 0, "y", "v"), "b", Map("z", 1), "n", 5,
		"dedup", Map("enabled_by_default", 1),
		"retry", Map("max_multiplier", 7, "retry_temperature_step", 0.5, "retry_extra_tokens", 9))
	_LCMN_WithConstants(Body, Values)
	Body() {
		AssertEqual(0, _LLM_Common_Cfg("a", "x"), "a zero is a value")
		AssertEqual("v", _LLM_Common_Cfg("a", "y"))
		AssertContains(_LNQF_Refusal(_LLM_Common_Cfg.Bind("a", "z")), "inference.json missing tunable a.z")
		AssertContains(_LNQF_Refusal(_LLM_Common_Cfg.Bind("c", "x")), "inference.json missing tunable c.x")
		AssertContains(_LNQF_Refusal(_LLM_Common_Cfg.Bind("n", "x")), "inference.json missing tunable n.x", "a value is no section")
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
	_LCMN_WithFile('{"n":5,"stop":{"x":1,"line":["a","b\n","\"c\"","]","}"]},"later":{"other":["g"],"none":[]}}', Body)
	Body() {
		for Row in [["stop", "line", '<a><b`n><"c"><]><}>'], ["later", "other", "<g>"], ["later", "none", ""]]
			AssertEqual(Row[3], _LCMN_Joined(_LLM_Common_GetStringArray(Row[1], Row[2])), Row[1] . "." . Row[2])
		for Section in ["absent", "n"]
			AssertContains(_LNQF_Refusal(_LLM_Common_GetStringArray.Bind(Section, "line")), "inference.json missing section " . Section)
		for Key in ["other", "x"]
			AssertContains(_LNQF_Refusal(_LLM_Common_GetStringArray.Bind("stop", Key)), "inference.json missing array stop." . Key)
		_LLM_Common_GetStringArray("later", "other").Push("added")
		AssertEqual("<g>", _LCMN_Joined(_LLM_Common_GetStringArray("later", "other")), "a caller changes its own copy")
	}
}
Test("inference constants: a list is read from its own section only", _LCMN_Lists)

_LCMN_ListWithoutAFirstRead() {
	_LCMN_WithFile('{"stop_sequences":{"batch":["from file"],"line":["l"]}}', Body)
	Body() {
		global _LLM_COMMON_INFERENCE
		AssertEqual("<from file>", _LCMN_Joined(LLM_ApiCommon_GetStopSequences("batch")), "the file is read when nothing was")
		AssertEqual("<l>", _LCMN_Joined(LLM_ApiCommon_GetStopSequences("line")))
		_LLM_COMMON_INFERENCE := Map("stop_sequences", Map("batch", ["kept"]))
		AssertEqual("<kept>", _LCMN_Joined(LLM_ApiCommon_GetStopSequences("batch")), "and not again")
	}
}
Test("inference constants: the stop sequences read the file once", _LCMN_ListWithoutAFirstRead)

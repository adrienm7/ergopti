; tests/unit/ai/actions/test_agent_prompt_and_triage_edges.ahk

; ==============================================================================
; MODULE: AI Agent Prompt and Triage Edges (Windows)
; DESCRIPTION:
; What the shared corpus does not reach in the prompts, the model a setting
; runs and the two triage readers: absent values, values that look like
; placeholders, malformed numbers and labels, and the probability bounds.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Prompts and models =======
; =====================================
; =====================================

; A configuration whose prompts only show the values they are given.
_LAPM_Config() {
	return JsonParse('{"system1":{"prompt":"<{app}|{tools}|{other}>"},'
		. '"system2":{"max_actions":4,"prompt":"<{source_kind}|{app}|{window}|{max_actions}|{tools}|'
		. '{now}|{weekday}|{timezone}|{language}>"},'
		. '"source_kinds":{"typing":"is typing"},"default_models":{"local":"tiny"}}')
}

; @returns {String} The message of the refusal Fn throws, "none" without one.
_LAPM_Refusal(Fn) {
	try Fn.Call()
	catch ValueError as Refusal
		return Refusal.Message
	return "none"
}

_LAPM_Prompts() {
	Config := _LAPM_Config()
	AssertEqual("<|(none)|{other}>", LLM_Agent_System1Prompt(Config, Map()),
		"an absent application is empty, absent tools are none, an unknown name stays")
	AssertEqual("<{tools}|Mode focus|{other}>",
		LLM_Agent_System1Prompt(Config, Map("app", "{tools}", "tools", ["Mode focus"])),
		"a value that holds braces is no placeholder, and one tool is listed alone")
	AssertEqual("<is typing|||4|(none)|{now}|{weekday}|{timezone}|{language}>",
		LLM_Agent_System2Prompt(Config, Map("source", "typing")), "an absent date or language stays named")
	AssertEqual("<is typing|A|W|4|x, y, z|N|D|Z|L>", LLM_Agent_System2Prompt(Config, Map("source", "typing",
		"app", "A", "window", "W", "tools", ["x", "y", "z"], "now", "N", "weekday", "D", "timezone", "Z",
		"language", "L")), "every given value takes its own place")
	Refused := "LLM_Agent_System2Prompt: unknown source "
	for Row in [[Map(), "."], [Map("source", "dream"), "dream."], [Map("source", 3), "3."]]
		AssertEqual(Refused . Row[2], _LAPM_Refusal(LLM_Agent_System2Prompt.Bind(Config, Row[1])),
			"the refusal names the source")
}
Test("LLM agent prompts: absent values, literal braces and unknown sources", _LAPM_Prompts)

_LAPM_Models() {
	global LLM_VISION_LOCAL_BACKEND
	Config := _LAPM_Config()
	Providers := Map("acme", Map("DefaultModel", "acme-1"), "bare", Map(), "odd", Map("DefaultModel", 7),
		"broken", "text")
	for Row in [[Map("backend", "acme"), "acme-1"], [Map("backend", "acme", "model", "acme-2"), "acme-2"],
		[Map("backend", LLM_VISION_LOCAL_BACKEND), "tiny"], [Map("backend", "bare"), ""],
		[Map("backend", "odd"), ""], [Map("backend", "broken"), ""], [Map("backend", "nobody"), ""], ["", ""]]
		AssertEqual(Row[2], LLM_Agent_ResolveModel(Row[1], Config, Providers), "case " . A_Index)
	AssertEqual("", LLM_Agent_ResolveModel(Map("backend", "acme"), Config, ""), "no provider was loaded")
}
Test("LLM agent models: the named model, the local default, the provider's, or none", _LAPM_Models)





; ======================================
; ======================================
; ======= 2/ The triage in words =======
; ======================================
; ======================================

; Asserts what a raw chat answer reads as; Intent "" means unreadable.
_LAPM_Reads(Raw, Intent, Probability := "") {
	Triage := LLM_Agent_ParseSystem1(LLM_Agent_Config(), Raw)
	if (Intent == "") {
		AssertEqual("", Triage, Raw)
		return
	}
	AssertTrue(Triage is Map, Raw)
	AssertEqual(Intent, Triage["intent"], Raw)
	AssertEqual(Probability, Triage["probability"], Raw)
}

_LAPM_ChatTriage() {
	; The value written after the probability label, then the number it reads as
	for Row in [["0", 0], ["1", 1], ["0.5", 0.5], ["1.0", 1], ["1.", 1], [".5", 0.5]]
		_LAPM_Reads("INTENT: mail`nPROBABILITY: " . Row[1], "mail", Row[2])
	for Written in ["1.01", "1.5", "2", "1.2.3", ".", "..5", "high"]
		_LAPM_Reads("INTENT: mail`nPROBABILITY: " . Written, "")
	_LAPM_Reads("intent`t:`n  MAIL and probability  :`t0.25", "mail", 0.25)
	_LAPM_Reads("TOPIC: calendar`nINTENT: mail`nSCORE: 0.2`nPROBABILITY: 0.9", "mail", 0.9)
	_LAPM_Reads("INTENT mail`nPROBABILITY: 0.9", "")
	_LAPM_Reads("INTENT: mail`nPROBABILITY 0.9", "")
	_LAPM_Reads("INTENT: 5`nPROBABILITY: 0.9", "")
	_LAPM_Reads("INTENT: weather`nPROBABILITY: 0", "")
	_LAPM_Reads("PROBABILITY: 0.9", "")
	_LAPM_Reads("INTENT: mail", "")
	_LAPM_Reads("", "")
	AssertEqual("", LLM_Agent_ParseSystem1(LLM_Agent_Config(), Map()), "an answer that is no text")
}
Test("LLM agent triage: a chat answer reads only with both labels and a probability from 0 to 1",
	_LAPM_ChatTriage)





; =============================================
; =============================================
; ======= 3/ The triage in Jev's answer =======
; =============================================
; =============================================

; Asserts what a Jev answer to the intent question reads as; "" is unreadable.
_LAPM_Decides(Json, Intent, Probability := "") {
	Triage := LLM_Agent_ParseJevAnswers(LLM_Agent_Config(), Map("intent", JsonParse(Json)))
	if (Intent == "") {
		AssertEqual("", Triage, Json)
		return
	}
	AssertTrue(Triage is Map, Json)
	AssertEqual(Intent, Triage["intent"], Json)
	AssertEqual(Probability, Triage["probability"], Json)
}

_LAPM_JevTriage() {
	_LAPM_Decides('{"choice":"mail","probabilities":{"mail":0}}', "mail", 0)
	_LAPM_Decides('{"choice":"mail","probabilities":{"mail":1}}', "mail", 1)
	_LAPM_Decides('{"choice":"mail","probabilities":{"mail":0.2,"calendar":0.8}}', "mail", 0.2)
	_LAPM_Decides('{"probabilities":{"reminder":0.4,"mail":0.4}}', "reminder", 0.4)
	_LAPM_Decides('{"probabilities":{"shortcut":0}}', "shortcut", 0)
	_LAPM_Decides('{"probabilities":{"mail":1,"reminder":"0.9","calendar":0.3}}', "mail", 1)
	_LAPM_Decides('{"probabilities":{"weather":0.9}}', "")
	_LAPM_Decides('{"probabilities":{}}', "")
	_LAPM_Decides('{"choice":"mail","probabilities":{"mail":1.2}}', "")
	_LAPM_Decides('{"choice":"mail","probabilities":{"mail":-0.1}}', "")
	_LAPM_Decides('{"choice":"mail","probabilities":{"mail":"0.9"}}', "")
	_LAPM_Decides('{"choice":"mail","probabilities":{"calendar":0.9}}', "")
	_LAPM_Decides('{"choice":5,"probabilities":{"5":0.9}}', "")
	_LAPM_Decides('{"choice":"mail","probabilities":[0.9]}', "")
	_LAPM_Decides('{"type":5,"choice":"mail","probabilities":{"mail":0.9}}', "")
	_LAPM_Decides('{"type":"choice","choice":"mail","probabilities":{"mail":0.9}}', "mail", 0.9)
	_LAPM_Decides('"mail"', "")
	Config := LLM_Agent_Config()
	for Broken in ["", 5, [], Map()] {
		AssertEqual("", LLM_Agent_ParseJevAnswers(Config, Broken), "no answers " . A_Index)
		AssertEqual("", LLM_Agent_ParseJev(Config, Broken), "no response " . A_Index)
	}
}
Test("LLM agent triage: a Jev answer reads only with a known choice and its probability", _LAPM_JevTriage)

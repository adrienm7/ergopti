; tests/unit/ai/api/test_remote_request_shapes.ahk

; ==============================================================================
; MODULE: Remote Request Shapes
; DESCRIPTION:
; What leaves for each provider format: the two chat turns, the address, the
; key's header and the JSON body, each compared whole with the text the
; provider's documentation asks for. The edge values of the output budget, the
; temperature and the catalogue's extra fields are written out literally.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The turns =======
; ============================
; ============================

_LRSH_Turns() {
	; [profile prompt, system turn, user turn]
	Rows := [
		["Complete the text.", "Complete the text.", "full text"],
		["", "", "full text"],
		[" `t`r`n", "", "full text"],
		["{context}", "", "full text"],
		["Rules.`n{context}", "Rules.`n", "full text"],
		["Read PREFIX then TAIL.", "Read PREFIX then TAIL.", 'PREFIX: "full text"`nTAIL: "tail"'],
		["Read PREFIX only.", "Read PREFIX only.", "full text"],
		["Read TAIL only.", "Read TAIL only.", "full text"]
	]
	for Row in Rows {
		Turns := _LLMRemote_BuildRequestContext(Row[1], "full text", "tail")
		AssertEqual(2, Turns.Count, "two turns and nothing else")
		AssertEqual(Row[2], Turns["system"], "the system turn of: " . Row[1])
		AssertEqual(Row[3], Turns["user"], "the user turn of: " . Row[1])
	}
}
Test("remote request: the profile decides the system and user turns", _LRSH_Turns)

_LRSH_EntryFields() {
	AssertEqual("v", _LLMRemoteEntryGet(Map("K", "v"), "K", "d"), "a stored entry's field")
	AssertEqual("d", _LLMRemoteEntryGet(Map(), "K", "d"), "a stored entry without the field")
	AssertEqual("v", _LLMRemoteEntryGet({ K: "v" }, "K", "d"), "an entry object's field")
	AssertEqual("d", _LLMRemoteEntryGet({}, "K", "d"), "an entry object without the field")
	AssertEqual("", _LLMRemoteEntryGet(Map(), "K"), "no default means an empty one")
}
Test("remote request: an entry is read as a map or as an object", _LRSH_EntryFields)





; ==================================
; ==================================
; ======= 2/ Address and key =======
; ==================================
; ==================================

_LRSH_Addresses() {
	global LLM_AGENT_FORMAT
	Base := "https://x.invalid/v1/"
	Rows := [
		["openai", "https://x.invalid/v1/chat/completions"],
		["anthropic", "https://x.invalid/v1/messages"],
		["gemini", "https://x.invalid/v1/models/m-1:generateContent?key=k"],
		[LLM_AGENT_FORMAT, "https://x.invalid/v1/agent"],
		["backboard", "https://x.invalid/v1"],
		["decisions", "https://x.invalid/v1/"]
	]
	for Row in Rows
		AssertEqual(Row[2], _LLMRemoteBuildUrl(Base, Row[1], "k", "m-1"), "the address of a " . Row[1] . " request")
}
Test("remote request: each format has its own address", _LRSH_Addresses)

class _LRSH_HeaderHttp {
	Sent := []
	SetRequestHeader(Name, Value) => this.Sent.Push(Name . ": " . Value)
}

_LRSH_Headers() {
	global LLM_AGENT_FORMAT
	; [format, headers with a key, headers without one]
	Rows := [
		["openai", ["Authorization: Bearer k"], []],
		[LLM_AGENT_FORMAT, ["Authorization: Bearer k"], []],
		["anthropic", ["x-api-key: k", "anthropic-version: 2023-06-01"], ["anthropic-version: 2023-06-01"]],
		["gemini", [], []],
		["backboard", ["X-API-Key: k"], []],
		["decisions", ["Authorization: Bearer k"], []]
	]
	for Row in Rows {
		for Index, Token in ["k", ""] {
			Http := _LRSH_HeaderHttp()
			_LLMRemoteSetAuthHeaders(Http, Row[1], Token)
			Label := Row[1] . (Token == "" ? " without a key" : " with a key")
			AssertEqual(Row[Index + 1].Length, Http.Sent.Length, "headers of " . Label)
			for Position, Expected in Row[Index + 1]
				AssertEqual(Expected, Http.Sent[Position], Label)
		}
	}
}
Test("remote request: each format carries its key once, in its own header", _LRSH_Headers)





; ===========================
; ===========================
; ======= 3/ The body =======
; ===========================
; ===========================

_LRSH_Bodies() {
	global LLM_AGENT_FORMAT
	; [format, body with a system turn, body without one]
	Rows := [
		["openai",
			'{"model":"m\"1","messages":[{"role":"system","content":"s\"1"},{"role":"user","content":"u\"1"}],"temperature":0.30,"max_tokens":40,"stream":false}',
			'{"model":"m\"1","messages":[{"role":"user","content":"u\"1"}],"temperature":0.30,"max_tokens":40,"stream":false}'],
		["anthropic",
			'{"model":"m\"1","system":"s\"1","messages":[{"role":"user","content":"u\"1"}],"max_tokens":40,"temperature":0.30}',
			'{"model":"m\"1","messages":[{"role":"user","content":"u\"1"}],"max_tokens":40,"temperature":0.30}'],
		["gemini",
			'{"systemInstruction":{"parts":[{"text":"s\"1"}]},"contents":[{"role":"user","parts":[{"text":"u\"1"}]}],"generationConfig":{"temperature":0.30,"maxOutputTokens":40}}',
			'{"contents":[{"role":"user","parts":[{"text":"u\"1"}]}],"generationConfig":{"temperature":0.30,"maxOutputTokens":40}}'],
		[LLM_AGENT_FORMAT,
			'{"model":"m\"1","instructions":"s\"1","input":"u\"1","max_output_tokens":40,"temperature":0.30,"stream":false}',
			'{"model":"m\"1","input":"u\"1","max_output_tokens":40,"temperature":0.30,"stream":false}']
	]
	for Row in Rows {
		AssertEqual(Row[2], _LLMRemoteBuildPayload(Row[1], 'm"1', 's"1', 'u"1', 0.3, 40), Row[1] . " with instructions")
		AssertEqual(Row[3], _LLMRemoteBuildPayload(Row[1], 'm"1', "", 'u"1', 0.3, 40), Row[1] . " without instructions")
	}
}
Test("remote request: each format's body is exactly the documented one", _LRSH_Bodies)

_LRSH_OutputBudget() {
	for Row in [[1, 1], [2.9, 2], [150, 150], [0, 150], [-5, 150], ["", 150], ["25", 150]]
		AssertEqual(Row[2], JsonParse(_LLMRemoteBuildPayload("openai", "m", "", "u", 0, Row[1]))["max_tokens"],
			"the budget sent for " . String(Row[1]) . " (" . Type(Row[1]) . ")")
	AssertEqual(150, JsonParse(_LLMRemoteBuildPayload("openai", "m", "", "u", 0))["max_tokens"], "no budget given")
}
Test("remote request: only a positive number replaces the shared output budget", _LRSH_OutputBudget)

_LRSH_Temperatures() {
	; [asked, sent to Anthropic, sent to the others]
	for Row in [[-0.5, "0.00", "-0.50"], [0, "0.00", "0.00"], [0.5, "0.50", "0.50"], [1, "1.00", "1.00"], [1.5, "1.00", "1.50"]] {
		AssertContains(_LLMRemoteBuildPayload("anthropic", "m", "", "u", Row[1], 5), '"temperature":' . Row[2] . "}",
			"Anthropic takes 0 to 1: " . Row[1])
		for Fmt in ["openai", "gemini"]
			AssertContains(_LLMRemoteBuildPayload(Fmt, "m", "", "u", Row[1], 5), '"temperature":' . Row[3] . ",",
				Fmt . " takes the asked value: " . Row[1])
	}
}
Test("remote request: only Anthropic's temperature is bounded to one", _LRSH_Temperatures)

; The fields an openai body carries after "stream".
_LRSH_Tail(Extras, RequestFields) {
	Body := _LLMRemoteBuildPayload("openai", "m", "", "u", 0, 5, Extras, RequestFields)
	Head := '{"model":"m","messages":[{"role":"user","content":"u"}],"temperature":0.00,"max_tokens":5,"stream":false'
	AssertEqual(Head, SubStr(Body, 1, StrLen(Head)), "the documented fields come first, unchanged")
	return SubStr(Body, StrLen(Head) + 1)
}

_LRSH_ExtraFields() {
	AssertEqual("}", _LRSH_Tail(Map(), Map()), "nothing extra")
	AssertEqual("}", _LRSH_Tail("", 0), "neither section declared")
	AssertEqual(',"_a":"x\"y","b2":1,"c":1.5}', _LRSH_Tail(Map("_a", 'x"y', "b2", 1, "c", 1.5), Map()),
		"strings are escaped and numbers sent as numbers")
	AssertEqual(',"ok":1}', _LRSH_Tail(Map("ok", 1, "2bad", 1, "a-b", 1, 7, 1, "list", [1]), Map()),
		"a field that would break the body is left out")
	AssertEqual(',"kwargs":{"think":false},"n":2}', _LRSH_Tail(Map(), Map("n", "2", "kwargs", '{"think":false}')),
		"a local server's fields keep their exact source")
	AssertEqual(',"n":2}', _LRSH_Tail("", Map("n", "2")), "with no model extras declared")
	AssertEqual(',"n":1,"z":3}', _LRSH_Tail(Map("n", 1), Map("n", "2", "z", "3")), "a model extra wins over a server field")
	for Fixed in ["model", "messages", "temperature", "max_tokens", "stream"]
		AssertEqual(',"z":3}', _LRSH_Tail(Map(), Map(Fixed, "9", "z", "3")), "a server field never replaces " . Fixed)
}
Test("remote request: extra fields join the body without replacing one", _LRSH_ExtraFields)

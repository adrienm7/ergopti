; tests/unit/ai/api/test_remote_answer_reading.ahk

; ==============================================================================
; MODULE: Remote Answer Reading
; DESCRIPTION:
; What one provider answer means: a completion with its text, a verdict of the
; provider, an answer that holds nothing, or no answer at all. Each format's
; shapes are read whole, with every malformed container beside the sound one,
; so a reasoning or metadata text is never taken for the assistant's.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Reads each row [body, reason, text] of one format. "completion" is the only
; successful reason; Recognized tells whether the format's container was found.
_LRAR_AssertRows(Fmt, Recognized, Rows) {
	for Row in Rows {
		Label := Fmt . " " . SubStr(Row[1], 1, 90)
		Result := _LLMRemoteClassifyResponse(Fmt, Row[1])
		AssertEqual(7, Result.Count, "the record of " . Label)
		AssertEqual(Row[2], Result["reason"], "the verdict on " . Label)
		AssertEqual(Row[3], Result["text"], "the text of " . Label)
		AssertEqual(Row[2] == "completion", Result["ok"], "the success of " . Label)
		AssertEqual(true, Result["valid_json"], "the JSON of " . Label)
		AssertEqual(Recognized, Result["recognized"], "the container of " . Label)
		AssertEqual(0, Result["usage"]["total_tokens"], "the usage of " . Label)
		AssertEqual(Row[3], _LLMRemoteParseResponse(Fmt, Row[1]), "the text alone of " . Label)
	}
}





; ============================
; ============================
; ======= 2/ Envelopes =======
; ============================
; ============================

_LRAR_NoAnswer() {
	; [body, valid JSON, reason]
	for Row in [["", false, "empty_body"], ["{", false, "malformed_json"], ["<html>", false, "malformed_json"],
			["[]", true, "unsupported_json_root"], ['"text"', true, "unsupported_json_root"]] {
		Result := _LLMRemoteClassifyResponse("openai", Row[1])
		AssertEqual(7, Result.Count, "the record of: " . Row[1])
		AssertEqual(false, Result["ok"], "the success of: " . Row[1])
		AssertEqual(Row[2], Result["valid_json"], "the JSON of: " . Row[1])
		AssertEqual(false, Result["recognized"])
		AssertEqual("", Result["text"])
		AssertEqual(Row[3], Result["reason"], "the verdict on: " . Row[1])
		AssertEqual("", Result["server_message"])
		AssertEqual(0, Result["usage"]["total_tokens"])
	}
}
Test("remote answer: an empty, broken or shapeless body is no answer", _LRAR_NoAnswer)

_LRAR_ServerMessages() {
	; [format, body, message for the user]
	Rows := [
		["openai", '{"error":{"message":"bad key"},"message":"top"}', "bad key"],
		["openai", '{"error":{"message":5},"message":"top"}', "top"],
		["openai", '{"error":{"code":1},"message":"top"}', "top"],
		["openai", '{"error":"text","message":"top"}', "top"],
		["openai", '{"error":"text"}', ""],
		["openai", '{"message":5}', ""],
		["openai", '{"detail":"field"}', ""],
		["backboard", '{"detail":"field"}', "field"],
		["decisions", '{"detail":"field","message":"top"}', "top"],
		["backboard", '{"detail":5}', ""],
		["backboard", '{}', ""]
	]
	for Row in Rows
		AssertEqual(Row[3], _LLMRemoteClassifyResponse(Row[1], Row[2])["server_message"], "the message of " . Row[1] . " " . Row[2])
	Full := ""
	loop 200
		Full .= "x"
	AssertEqual(Full, _LLMRemoteClassifyResponse("openai", '{"message":"' . Full . '"}')["server_message"], "200 characters are shown whole")
	AssertEqual(Full . "...", _LLMRemoteClassifyResponse("openai", '{"message":"' . Full . 'yz"}')["server_message"], "a longer one is cut")
	AssertEqual(Full . "...", _LLMRemoteClassifyResponse("openai", '{"message":"' . Full . 'y"}')["server_message"], "from the 201st on")
}
Test("remote answer: the provider's own message is found and kept short", _LRAR_ServerMessages)

_LRAR_ProviderVerdicts() {
	; [format, body, recognized]
	for Row in [
		["openai", '{"error":{"message":"m"}}', true],
		["openai", '{"error":null,"choices":[{"message":{"content":"x"}}]}', true],
		["anthropic", '{"error":{"message":"m"},"content":[{"type":"text","text":"x"}]}', true],
		["gemini", '{"error":{"message":"m"}}', true],
		["backboard", '{"error":{"message":"m"},"content":"x"}', true],
		["decisions", '{"error":"m"}', true],
		["openai", '{"message":"no such model"}', false]
	] {
		Result := _LLMRemoteClassifyResponse(Row[1], Row[2])
		AssertEqual("provider_error", Result["reason"], "the verdict on " . Row[1] . " " . Row[2])
		AssertEqual(false, Result["ok"])
		AssertEqual("", Result["text"], "an error carries no text: " . Row[2])
		AssertEqual(Row[3], Result["recognized"], "the envelope of " . Row[2])
	}
	; A note beside a good answer is no verdict
	Noted := _LLMRemoteClassifyResponse("openai", '{"choices":[{"message":{"content":"hi"}}],"message":"note"}')
	AssertEqual("completion", Noted["reason"])
	AssertEqual("note", Noted["server_message"])
	; Nor is one beside a recognized but empty answer
	Empty := _LLMRemoteClassifyResponse("openai", '{"choices":[],"message":"note"}')
	AssertEqual("canonical_empty", Empty["reason"])
}
Test("remote answer: an error envelope or a lone message is the provider's verdict", _LRAR_ProviderVerdicts)

_LRAR_RawFormats() {
	for Fmt in ["backboard", "decisions"]
		_LRAR_AssertRows(Fmt, true, [['{"content":"x"}', "completion", '{"content":"x"}'], ['{}', "completion", '{}']])
}
Test("remote answer: a raw format hands its whole object on", _LRAR_RawFormats)

_LRAR_Usage() {
	; [format, body with a usage]
	for Row in [
		["openai", '{"choices":[{"message":{"content":"x"}}],"usage":{"prompt_tokens":2,"completion_tokens":3}}'],
		["openai", '{"usage":{"prompt_tokens":2,"completion_tokens":3}}'],
		["openai", '{"error":{},"usage":{"prompt_tokens":2,"completion_tokens":3}}'],
		["anthropic", '{"content":[],"usage":{"input_tokens":2,"output_tokens":3}}'],
		["gemini", '{"candidates":[],"usageMetadata":{"promptTokenCount":2,"candidatesTokenCount":3}}'],
		["perplexity_agent", '{"output":[],"usage":{"input_tokens":2,"output_tokens":3}}']
	] {
		Usage := _LLMRemoteClassifyResponse(Row[1], Row[2])["usage"]
		AssertEqual(2, Usage["prompt_tokens"], "the prompt of " . Row[2])
		AssertEqual(3, Usage["completion_tokens"], "the completion of " . Row[2])
		AssertEqual(5, Usage["total_tokens"], "the total of " . Row[2])
	}
}
Test("remote answer: the tokens spent are counted whatever the verdict", _LRAR_Usage)





; =====================================
; =====================================
; ======= 3/ Each format's text =======
; =====================================
; =====================================

_LRAR_OpenAi() {
	Wrap(Content) => '{"choices":[{"message":{"content":' . Content . '}}]}'
	_LRAR_AssertRows("openai", true, [
		[Wrap('"hi"'), "completion", "hi"],
		['{"choices":[{"message":{"content":"first"}},{"message":{"content":"second"}}]}', "completion", "first"],
		[Wrap('""'), "canonical_empty", ""],
		[Wrap("null"), "canonical_empty", ""],
		[Wrap("5"), "canonical_empty", ""],
		[Wrap('{"text":"x"}'), "canonical_empty", ""],
		['{"choices":[{"message":{"reasoning":"why"}}]}', "canonical_empty", ""],
		['{"choices":[{"message":"content"}]}', "canonical_empty", ""],
		['{"choices":[{"text":"content"}]}', "canonical_empty", ""],
		['{"choices":["content"]}', "canonical_empty", ""],
		['{"choices":[]}', "canonical_empty", ""],
		['{"choices":"content"}', "canonical_empty", ""],
		; Mistral's sequence of chunks
		[Wrap('[{"type":"text","text":"a"},{"type":"thinking","text":"t"},{"text":"untyped"},{"type":5,"text":"n"},{"type":"Text","text":"T"},{"type":"text","text":"b"}]'), "completion", "ab"],
		[Wrap("[]"), "canonical_empty", ""],
		[Wrap('[{"type":"text","text":"a"},"loose"]'), "canonical_empty", ""],
		[Wrap('[{"type":"text","text":"a"},{"type":"text","text":5}]'), "canonical_empty", ""],
		[Wrap('[{"type":"text","text":"a"},{"type":"text"}]'), "canonical_empty", ""]
	])
}
Test("remote answer: an openai answer is its first choice's text", _LRAR_OpenAi)

_LRAR_Anthropic() {
	_LRAR_AssertRows("anthropic", true, [
		['{"content":[{"type":"thinking","text":"t"},{"text":"untyped"},{"type":5,"text":"n"},{"type":"Text","text":"T"},{"type":"text","text":"a"},{"type":"text","text":"b"}]}', "completion", "ab"],
		['{"content":[]}', "canonical_empty", ""],
		['{"content":"text"}', "canonical_empty", ""],
		['{"content":[{"type":"text","text":"a"},"loose"]}', "canonical_empty", ""],
		['{"content":[{"type":"text","text":"a"},{"type":"text","text":5}]}', "canonical_empty", ""],
		['{"content":[{"type":"text","text":"a"},{"type":"text"}]}', "canonical_empty", ""]
	])
}
Test("remote answer: an anthropic answer joins its text blocks", _LRAR_Anthropic)

_LRAR_Gemini() {
	Wrap(Parts) => '{"candidates":[{"content":{"parts":' . Parts . '}}]}'
	_LRAR_AssertRows("gemini", true, [
		[Wrap('[{"text":"t","thought":true},{"text":"a","thought":false},{"inlineData":1},{"text":"b"}]'), "completion", "ab"],
		['{"candidates":[{"content":{"parts":[{"text":"first"}]}},{"content":{"parts":[{"text":"second"}]}}]}', "completion", "first"],
		[Wrap("[]"), "canonical_empty", ""],
		[Wrap('"text"'), "canonical_empty", ""],
		[Wrap('[{"text":"a"},"loose"]'), "canonical_empty", ""],
		[Wrap('[{"text":"a"},{"text":5}]'), "canonical_empty", ""],
		['{"candidates":[{"content":{}}]}', "canonical_empty", ""],
		['{"candidates":[{"content":"text"}]}', "canonical_empty", ""],
		['{"candidates":[{"finishReason":"SAFETY"}]}', "canonical_empty", ""],
		['{"candidates":["text"]}', "canonical_empty", ""],
		['{"candidates":[]}', "canonical_empty", ""],
		['{"candidates":"text"}', "canonical_empty", ""]
	])
}
Test("remote answer: a gemini answer joins its first candidate's parts, thoughts left out", _LRAR_Gemini)

_LRAR_Agent() {
	global LLM_AGENT_FORMAT
	Item := '{"type":"message","content":[{"type":"output_text","text":"hi"}]}'
	_LRAR_AssertRows(LLM_AGENT_FORMAT, true, [
		['{"output":[' . Item . ']}', "completion", "hi"],
		['{"error":null,"output":[' . Item . ']}', "completion", "hi"],
		['{"output":[]}', "canonical_empty", ""],
		['{"error":{"message":"m"},"output":[' . Item . ']}', "provider_error", ""],
		['{"status":"failed","output":[' . Item . ']}', "provider_error", ""]
	])
	; An answer without its output array holds no answer anywhere
	_LRAR_AssertRows(LLM_AGENT_FORMAT, false, [['{"content":"x","text":"y"}', "unsupported_shape", ""]])
}
Test("remote answer: an agent answer is its output texts, or none", _LRAR_Agent)

_LRAR_Compatible() {
	; A valid object without the format's container may still name its text
	_LRAR_AssertRows("openai", false, [
		['{"content" : "a\n\"b\""}', "completion", 'a`n"b"'],
		['{"text":"x"}', "unsupported_shape", ""],
		['{}', "unsupported_shape", ""]
	])
	for Fmt in ["anthropic", "gemini"]
		_LRAR_AssertRows(Fmt, false, [
			['{"text" : "a\n\"b\""}', "completion", 'a`n"b"'],
			['{"body":"x"}', "unsupported_shape", ""],
			['{}', "unsupported_shape", ""]
		])
}
Test("remote answer: an object without its container is read by its text field", _LRAR_Compatible)

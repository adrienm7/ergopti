; tests/unit/ai/api/test_ollama_reply_verdicts.ahk

; ==============================================================================
; MODULE: Ollama Reply Verdict Tests
; DESCRIPTION:
; A stream line and a whole reply each become one verdict: a token, a text, or a
; refusal that says why. The cases compare the complete verdict, so a refusal
; that kept a token, lost its reason or named another one shows.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Stream verdict =======
; =================================
; =================================

_ORVD_AssertVerdict(Line, Ok, Token, Done, Failure) {
	Verdict := _LLM_Ollama_ParseStreamLine(Line)
	AssertEqual(4, Verdict.Count, "a verdict has four fields: " . Line)
	AssertEqual(Ok, Verdict["ok"], "admitted: " . Line)
	AssertEqual(Token, Verdict["token"], "token: " . Line)
	AssertEqual(Done, Verdict["done"], "done: " . Line)
	AssertEqual(Failure, Verdict["error"], "reason: " . Line)
}

_ORVD_StreamLineIsAdmitted() {
	_ORVD_AssertVerdict('{"message":{"content":" two"},"done":false}', true, " two", false, "")
	_ORVD_AssertVerdict('{"message":{"content":" two"}}', true, " two", false, "")
	_ORVD_AssertVerdict('{"message":{"content":"end"},"done":true}', true, "end", true, "")
	_ORVD_AssertVerdict('{"message":{"content":""},"done":true}', true, "", true, "")
	_ORVD_AssertVerdict('{"message":{"content":"l1\nl2 \u00e9 \"q\""}}', true, "l1`nl2 " . Chr(0xE9) . ' "q"', false, "")
}
Test("Ollama stream line: a complete record gives its token and its end mark", _ORVD_StreamLineIsAdmitted)

_ORVD_StreamLineIsRefused() {
	Long := ""
	loop 25
		Long .= "0123456789"
	Vectors := [
		["", "Empty stream envelope."],
		["[1]", "Stream envelope is not a JSON object."],
		["42", "Stream envelope is not a JSON object."],
		['{"error":"model stopped"}', "Ollama stream error: model stopped"],
		['{"error":"model stopped","message":{"content":"x"},"done":true}', "Ollama stream error: model stopped"],
		['{"error":"' . Long . '"}', "Ollama stream error: " . SubStr(Long, 1, 200)],
		['{"error":""}', "Ollama reported a stream error."],
		['{"error":42}', "Ollama reported a stream error."],
		['{"done":true}', "Stream envelope is missing message."],
		['{"message":"text"}', "Stream envelope is missing message."],
		['{"message":{"role":"assistant"}}', "Stream message is missing string content."],
		['{"message":{"content":42}}', "Stream message is missing string content."],
		['{"message":{"content":"x"},"done":1}', "Stream envelope has a non-Boolean done marker."],
		['{"message":{"content":"x"},"done":"true"}', "Stream envelope has a non-Boolean done marker."],
		['{"message":{"content":"x"},"done":null}', "Stream envelope has a non-Boolean done marker."]
	]
	for Vector in Vectors
		_ORVD_AssertVerdict(Vector[1], false, "", false, Vector[2])
	Prefix := "Malformed stream JSON: "
	for Line in ['{"message":{"content":"cu', "data: {}", '{"message":{"content":"x"}}}'] {
		Verdict := _LLM_Ollama_ParseStreamLine(Line)
		AssertFalse(Verdict["ok"], "broken JSON is refused: " . Line)
		AssertEqual(Prefix, SubStr(Verdict["error"], 1, StrLen(Prefix)), "the refusal names broken JSON: " . Line)
		AssertTrue(StrLen(Verdict["error"]) > StrLen(Prefix), "and keeps the parser's reason: " . Line)
	}
}
Test("Ollama stream line: a refused record says why and gives no token", _ORVD_StreamLineIsRefused)





; ==============================
; ==============================
; ======= 2/ Whole reply =======
; ==============================
; ==============================

; Runs Body while the errors the driver logs go to an array.
_ORVD_LoggedErrors(Body) {
	Lines := []
	HadCall := LoggerError.HasOwnProp("Call")
	Saved := HadCall ? LoggerError.GetOwnPropDesc("Call") : 0
	LoggerError.DefineProp("Call", {Call: (Self, Tag, Text, Values*) => Lines.Push(Tag . "|" . Format(Text, Values*))})
	try Body.Call()
	finally {
		if HadCall
			LoggerError.DefineProp("Call", Saved)
		else
			LoggerError.DeleteProp("Call")
	}
	return Lines
}

_ORVD_AssertRefusal(Reply, Message, Note) {
	AssertTrue(Reply is Map, Note . ": a refusal is typed")
	AssertEqual(2, Reply.Count, Note . ": the refusal has two fields")
	AssertEqual(true, Reply["error"], Note)
	AssertEqual(Message, Reply["message"], Note)
}

_ORVD_WholeReplyGivesItsText() {
	Vectors := [
		["", ""],
		['{"message":{"content":"  answer  "}}', "answer"],
		['{"message":{"content":""},"response":"other"}', ""],
		['{"message":{},"response":"other"}', ""],
		['{"message":{"content":42},"response":"other"}', ""],
		['{"message":"text","response":"other"}', ""],
		['{"response":" kept "}', " kept "],
		['{"response":42}', ""],
		['{"done":true}', ""],
		["[1]", ""],
		["42", ""]
	]
	for Vector in Vectors {
		Reply := LLM_ParseOllamaChatResponse(Vector[1])
		AssertTrue(Reply is String, "a readable reply is a text: " . Vector[1])
		AssertEqual(Vector[2], Reply, "reply " . Vector[1])
	}
}
Test("Ollama reply: only the assistant's own text is returned", _ORVD_WholeReplyGivesItsText)

_ORVD_ProviderErrorIsTyped() {
	Long := ""
	loop 25
		Long .= "0123456789"
	Named := '{"error":"model failed","message":{"content":"x"}}'
	_ORVD_AssertRefusal(LLM_ParseOllamaChatResponse(Named), "Ollama error: model failed", "named")
	_ORVD_AssertRefusal(LLM_ParseOllamaChatResponse(Named, true), "Ollama reported an error.", "named but private")
	_ORVD_AssertRefusal(LLM_ParseOllamaChatResponse('{"error":"' . Long . '"}'), "Ollama error: " . SubStr(Long, 1, 200), "long")
	_ORVD_AssertRefusal(LLM_ParseOllamaChatResponse('{"error":""}'), "Ollama reported an error.", "unnamed")
	_ORVD_AssertRefusal(LLM_ParseOllamaChatResponse('{"error":42}'), "Ollama reported an error.", "not a text")
	_ORVD_AssertRefusal(LLM_ParseOllamaChatResponse('{"error":42}', true), "Ollama reported an error.", "not a text, private")
}
Test("Ollama reply: a provider error is typed, bounded and private when asked", _ORVD_ProviderErrorIsTyped)

_ORVD_BrokenReplyIsTyped() {
	Broken := '{"message":{"content":"secret '
	loop 25
		Broken .= "0123456789"
	Open := Map()
	Lines := _ORVD_LoggedErrors(() => Open["reply"] := LLM_ParseOllamaChatResponse(Broken))
	Prefix := "JSON parse failed: "
	AssertEqual(true, Open["reply"]["error"], "a broken reply is a failure")
	Message := Open["reply"]["message"]
	AssertEqual(Prefix, SubStr(Message, 1, StrLen(Prefix)), "the failure names the parse")
	AssertTrue(StrLen(Message) > StrLen(Prefix), "and keeps the parser's reason")
	AssertEqual(1, Lines.Length, "one line is logged")
	AssertEqual("LLM.ollama|JSON parse failed in ChatResponse: " . SubStr(Message, StrLen(Prefix) + 1)
		. ". Raw (200c): " . SubStr(Broken, 1, 200), Lines[1], "the log quotes 200 characters of the reply")
	Lines := _ORVD_LoggedErrors(() => Open["private"] := LLM_ParseOllamaChatResponse(Broken, true))
	_ORVD_AssertRefusal(Open["private"], "JSON parse failed.", "private")
	AssertEqual(1, Lines.Length, "a private failure is logged too")
	AssertEqual("LLM.ollama|JSON parse failed in ChatResponse (280 chars).", Lines[1], "by its size only")
}
Test("Ollama reply: broken JSON is typed, and a private reply is never quoted", _ORVD_BrokenReplyIsTyped)

_ORVD_LegacyGenerateReply() {
	AssertEqual('a "b" \ c' . "`n", LLM_ParseOllamaResponse('{"model":"m", "response" : "a \"b\" \\ c\n","done":true}'),
		"the legacy field is found and decoded")
	AssertEqual("", LLM_ParseOllamaResponse('{"done":true}'), "no field, no text")
	AssertEqual("", LLM_ParseOllamaResponse('{"response":42}'), "a number is no text")
	AssertEqual("", LLM_ParseOllamaResponse('{"response":"cut'), "a cut text is no text")
}
Test("Ollama reply: the legacy generate field is decoded or empty", _ORVD_LegacyGenerateReply)

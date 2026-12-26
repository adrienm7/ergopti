; tests/unit/ai/vision/test_request_bodies.ahk

; ==============================================================================
; MODULE: Screen Reading Request Bodies (Windows)
; DESCRIPTION:
; The exact bytes of each dialect's request, with and without an image, each
; malformed request that must not be written, and the text read from a tagged
; answer. The bodies are JSON source text written from each provider's contract,
; so a wrong comma or a missing field is seen as the server would see it.
;
; ROOT CAUSE ENCODED:
; The body is assembled as text. A piece lost there is a request the provider
; answers with an error the user reads as "the screen could not be read".
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ The written bodies =======
; =====================================
; =====================================

_LVRB_Spec(Changes*) {
	Spec := Map("model", "m", "system", 'Say "hi".', "text", "T`n2", "max_tokens", 1)
	loop Changes.Length // 2
		Spec[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return Spec
}

_LVRB_TextBodies() {
	for Fmt, Expected in Map(
		"openai", '{"model":"m","max_tokens":1,"stream":false,"messages":[{"role":"system","content":"Say \"hi\"."},'
			. '{"role":"user","content":"T\n2"}]}',
		"anthropic", '{"model":"m","max_tokens":1,"system":"Say \"hi\".",'
			. '"messages":[{"role":"user","content":[{"type":"text","text":"T\n2"}]}]}',
		"gemini", '{"system_instruction":{"parts":[{"text":"Say \"hi\"."}]},'
			. '"contents":[{"role":"user","parts":[{"text":"T\n2"}]}],"generationConfig":{"maxOutputTokens":1}}',
		"perplexity_agent", '{"model":"m","instructions":"Say \"hi\".","input":"T\n2","max_output_tokens":1,"stream":false}',
		"ollama", '{"model":"m","stream":false,"think":false,"messages":[{"role":"system","content":"Say \"hi\"."},'
			. '{"role":"user","content":"T\n2"}],"options":{"num_predict":1}}',
	)
		AssertEqual(Expected, LLM_Vision_BuildRequest(Fmt, _LVRB_Spec("think", "false")), Fmt)
	NoModel := _LVRB_Spec()
	NoModel.Delete("model")
	AssertContains(LLM_Vision_BuildRequest("openai", NoModel), '{"model":"",', "a missing model is written empty")
}
Test("vision request: a text request, byte for byte, in every dialect", _LVRB_TextBodies)

_LVRB_ImageBodies() {
	for Fmt, Expected in Map(
		"openai", '{"model":"m","max_tokens":1,"stream":false,"messages":[{"role":"system","content":"Say \"hi\"."},'
			. '{"role":"user","content":[{"type":"text","text":"T\n2"},'
			. '{"type":"image_url","image_url":{"url":"data:image/png;base64,QUJD"}}]}]}',
		"anthropic", '{"model":"m","max_tokens":1,"system":"Say \"hi\".","messages":[{"role":"user","content":['
			. '{"type":"image","source":{"type":"base64","media_type":"image/png","data":"QUJD"}},'
			. '{"type":"text","text":"T\n2"}]}]}',
		"gemini", '{"system_instruction":{"parts":[{"text":"Say \"hi\"."}]},"contents":[{"role":"user","parts":['
			. '{"inline_data":{"mime_type":"image/png","data":"QUJD"}},{"text":"T\n2"}]}],'
			. '"generationConfig":{"maxOutputTokens":1}}',
		"ollama", '{"model":"m","stream":false,"think":"low","messages":[{"role":"system","content":"Say \"hi\"."},'
			. '{"role":"user","content":"T\n2","images":["QUJD"]}],"options":{"num_predict":1}}',
	)
		AssertEqual(Expected, LLM_Vision_BuildRequest(Fmt,
			_LVRB_Spec("think", '"low"', "image", "QUJD", "mime", "image/png")), Fmt)
}
Test("vision request: an image request, byte for byte, in every dialect that reads one", _LVRB_ImageBodies)





; =======================================
; =======================================
; ======= 2/ The refused requests =======
; =======================================
; =======================================

_LVRB_Refuses(Expected, Fmt, Spec, Why) {
	AssertEqual("LLM_Vision_BuildRequest: " . Expected, _LNQF_Refusal(LLM_Vision_BuildRequest.Bind(Fmt, Spec)), Why)
}

_LVRB_RefusedShapes() {
	_LVRB_Refuses("unknown format xml.", "xml", _LVRB_Spec("think", "false"), "an unknown dialect")
	_LVRB_Refuses("unknown format .", "", _LVRB_Spec("think", "false"), "an empty one")
	_LVRB_Refuses("unknown format 12.", 12, _LVRB_Spec("think", "false"), "a number")
	_LVRB_Refuses("the spec must be a Map.", "openai", "m", "a spec that is a text")
	_LVRB_Refuses("the spec must be a Map.", "openai", 0, "no spec")
	for Row in [[0, "zero"], [-1, "a negative budget"], ["64", "a text"], [1.5, "a decimal"], ["", "none"]]
		_LVRB_Refuses("max_tokens must be a positive integer.", "openai", _LVRB_Spec("max_tokens", Row[1]), Row[2])
	NoBudget := _LVRB_Spec()
	NoBudget.Delete("max_tokens")
	_LVRB_Refuses("max_tokens must be a positive integer.", "openai", NoBudget, "a missing budget")
	for Key in ["model", "system", "text"]
		_LVRB_Refuses(Key . " must be a string.", "openai", _LVRB_Spec(Key, 12), Key . " as a number")
}
Test("vision request: a malformed request names what is wrong", _LVRB_RefusedShapes)

_LVRB_RefusedImages() {
	Reason := "an image needs base64 data and a mime type."
	for Row in [["", "image/png", "no data"], [12, "image/png", "data that is no text"], ["QUJD", 12, "a type that is no text"]]
		for Fmt in ["openai", "anthropic", "gemini", "ollama"]
			_LVRB_Refuses(Reason, Fmt, _LVRB_Spec("think", "false", "image", Row[1], "mime", Row[2]), Fmt . ": " . Row[3])
	_LVRB_Refuses(Reason, "openai", _LVRB_Spec("image", "QUJD"), "no type")
	_LVRB_Refuses("a perplexity_agent request carries no image.", "perplexity_agent",
		_LVRB_Spec("image", "QUJD", "mime", "image/png"), "a dialect that takes no image data")
}
Test("vision request: an image without its data or type is not sent", _LVRB_RefusedImages)

_LVRB_ThinkValue() {
	Reason := "an ollama request needs its think value (false or a level)."
	for Think in ["false", '"low"', '"high"']
		AssertContains(LLM_Vision_BuildRequest("ollama", _LVRB_Spec("think", Think)), '"think":' . Think . ",")
	for Think in ["true", "0", "", "low", '"low', 'low"', '"Low"', '"a1"', '""', 'x"low"', '"low"x', 0, 1, Map()]
		_LVRB_Refuses(Reason, "ollama", _LVRB_Spec("think", Think), "think value " . A_Index)
	_LVRB_Refuses(Reason, "ollama", _LVRB_Spec(), "no think value")
	AssertContains(LLM_Vision_BuildRequest("openai", _LVRB_Spec("think", "nonsense")), '"model":"m"',
		"the other dialects do not read it")
}
Test("vision request: the local server is told whether to think", _LVRB_ThinkValue)





; ====================================
; ====================================
; ======= 3/ The tagged answer =======
; ====================================
; ====================================

_LVRB_Extraction() {
	Nbsp := Chr(0x00A0)
	for Row in [
		["SCREEN: hello", "SCREEN:", "hello", "the text after the tag"],
		["screen: hello", "SCREEN:", "hello", "whatever its case"],
		["Sure!`n**SCREEN:** hello **you**", "SCREEN:", "hello you", "without the emphasis marks"],
		["SCREEN: a  b`n`nc", "SCREEN:", "a  b`n`nc", "its inner spaces and lines kept"],
		["SCREEN:`t`r`n`v`f a `t`r`n`v`f", "SCREEN:", "a", "every space around it dropped"],
		["SCREEN:" . Nbsp . "a", "SCREEN:", Nbsp . "a", "a no-break space is text"],
		["SCREEN: a SCREEN: b", "SCREEN:", "a SCREEN: b", "from the first tag"],
		["xSCREEN:y", "SCREEN:", "y", "one character, no space"],
		["SCREEN:", "SCREEN:", "", "nothing after the tag"],
		["SCREEN:  `n ", "SCREEN:", "", "only spaces after it"],
		["hello", "SCREEN:", "", "no tag"],
		["", "SCREEN:", "", "no answer"],
		["hello", "", "", "an empty tag"],
		[12, "1", "", "an answer that is no text"],
		["1 a", 1, "", "a tag that is no text"],
	]
		AssertEqual(Row[3], LLM_Vision_Extract(Row[1], Row[2]), Row[4])
}
Test("vision answer: the text after the tag, trimmed", _LVRB_Extraction)

_LVRB_Turns() {
	AssertEqual("SCREEN:`nhello", LLM_Vision_AnswerUserText("hello"))
	AssertEqual("in nl, nl", LLM_Vision_FillLanguage("in {language}, {language}", "nl"))
	AssertEqual("no language", LLM_Vision_FillLanguage("no language", "nl"))
}
Test("vision answer: the user turn and the language of an answer request", _LVRB_Turns)

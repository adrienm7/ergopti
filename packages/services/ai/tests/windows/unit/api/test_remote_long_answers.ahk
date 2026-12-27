; packages/services/ai/tests/windows/unit/api/test_remote_long_answers.ahk

; ==============================================================================
; MODULE: Long Answers of a Compatible Server
; DESCRIPTION:
; A server that wraps its answer in a shape of its own is read by a pattern. A
; long answer once made it raise « PCRE execution error », and the user got no
; text at all from a request that had worked.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Any length =======
; =============================
; =============================

_RLA_Repeated(Text, Count) => StrReplace(Format("{:" . Count . "}", ""), " ", Text)

_RLA_Long() {
	for Row in [["openai", '{"answer":{"content":"{}"}}'], ["anthropic", '{"answer":{"text":"{}"}}'], ["gemini", '{"answer":{"text":"{}"}}']]
		for Count in [2000, 3000, 10000, 200000]
			for Written, Typed in Map("x", "x", "\n", "`n", '\"', '"', "é", "é") {
				Result := _LLMRemoteClassifyResponse(Row[1], StrReplace(Row[2], "{}", _RLA_Repeated(Written, Count) . " end"))
				AssertTrue(Result["text"] == _RLA_Repeated(Typed, Count) . " end", Row[1] . ": " . Count . " times " . Written)
			}
}
Test("remote answers: a long answer in another shape is read whole (remote-long-answers)", _RLA_Long)

; The end of a text is its own quote, never one a backslash writes.
_RLA_Ends() {
	Text(Body) => _LLMRemoteClassifyResponse("openai", Body)["text"]
	AssertExact('a"b', Text('{"answer":{"content":"a\"b","other":"c"}}'))
	AssertExact("a\", Text('{"answer":{"content":"a\\","other":"c"}}'))
	AssertExact("", Text('{"answer":{"content":"","other":"c"}}'))
	AssertExact("", Text('{"answer":{"content":12}}'))
}
Test("remote answers: an answer ends at its own quote (remote-long-answers)", _RLA_Ends)

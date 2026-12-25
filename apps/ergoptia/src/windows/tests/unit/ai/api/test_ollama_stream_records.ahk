; tests/unit/ai/api/test_ollama_stream_records.ahk

; ==============================================================================
; MODULE: Ollama Stream Record Tests
; DESCRIPTION:
; A stream arrives in pieces cut anywhere: inside a character, a line or the HTTP
; headers. The cases feed exact bytes to the readers and the line parser, at the
; edges of their limits, and check the text, the position and the refusal.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Growing file =======
; ===============================
; ===============================

; Reads a file of these bytes from Position and describes what was read.
_OSRE_Read(S, Text, Position := 0, Final := false, Limit := 0) {
	static Files := 0
	Files += 1
	Path := S.File("stream_" . Files . ".out", "")
	Target := FileOpen(Path, "w", "UTF-8-RAW")
	if Text is String
		Target.Write(Text)
	else
		for Byte in Text
			Target.WriteUChar(Byte)
	Target.Close()
	State := Map("last_pos", Position)
	try Chunk := _LLM_Ollama_ReadStreamText(Path, State, Final, Limit)
	catch as Err
		return Type(Err) . ": " . Err.Message . " at " . State["last_pos"]
	return "<" . StrReplace(Chunk, "`n", "/") . "> at " . State["last_pos"] . (State["stream_bytes_pending"] ? " more" : "")
}

_OSRE_OnlyCompleteLinesAreRead(S) {
	E := Chr(0xE9)
	for Vector in [
		["a/b/", 0, false, "<a/b/> at 4"], ["a/b/c", 0, false, "<a/b/> at 4 more"], ["abc", 0, false, "<> at 0"],
		["", 0, false, "<> at 0"], ["/", 0, false, "</> at 1"], ["/ab", 0, false, "</> at 1 more"],
		["a/b/", 2, false, "<b/> at 4"], ["a/b/cd", 2, false, "<b/> at 4 more"], ["a/b", 4, false, "<> at 4"],
		["a/", 2, false, "<> at 2"], ["x", 0, true, "<x> at 1"], ["a/bc", 0, true, "<a/bc> at 4"], ["a/bc", 2, true, "<bc> at 4"],
		["", 0, true, "<> at 0"], [E . "/" . E, 0, false, "<" . E . "/> at 3 more"], [E . "/" . E, 3, true, "<" . E . "> at 5"]
	]
		AssertEqual(Vector[4], _OSRE_Read(S, StrReplace(Vector[1], "/", "`n"), Vector[2], Vector[3]),
			"<" . Vector[1] . "> from " . Vector[2] . (Vector[3] ? ", final" : ""))
}
Test("Ollama stream file: only complete lines are read, but the last one", _OAAD_In.Bind(_OSRE_OnlyCompleteLinesAreRead))

_OSRE_EachReadIsBounded(S) {
	global LLM_OLLAMA_STREAM_MAX_READ_BYTES
	for Vector in [
		["ab/cd/", 0, false, 4, "<ab/> at 3 more"], ["abc/", 0, false, 4, "<abc/> at 4"], ["abc", 0, false, 4, "<> at 0"],
		["abcd", 0, false, 4, "Error: Ollama stream record exceeds 4 bytes. at 0"],
		["abcde/", 0, false, 4, "Error: Ollama stream record exceeds 4 bytes. at 0"],
		["abcd", 0, true, 4, "<abcd> at 4"], ["abcde", 0, true, 4, "Error: Ollama stream record exceeds 4 bytes. at 0"],
		["a/bcd", 0, true, 4, "<a/> at 2 more"], ["ab", 0, false, 1, "Error: Ollama stream record exceeds 1 bytes. at 0"],
		["/", 0, false, 1, "</> at 1"]
	]
		AssertEqual(Vector[5], _OSRE_Read(S, StrReplace(Vector[1], "/", "`n"), Vector[2], Vector[3], Vector[4]),
			"<" . Vector[1] . "> by " . Vector[4] . (Vector[3] ? ", final" : ""))
	LLM_OLLAMA_STREAM_MAX_READ_BYTES := 3
	AssertEqual("Error: Ollama stream record exceeds 3 bytes. at 0", _OSRE_Read(S, "abcd"), "the shared limit is the default")
	Refusal := "ValueError: Ollama stream read limit must be a positive integer. at 0"
	for Limit in [-1, "many", 1.5]
		AssertEqual(Refusal, _OSRE_Read(S, "a`n", 0, false, Limit), "limit " . Limit)
}
Test("Ollama stream file: each read is bounded at its exact limit", _OAAD_In.Bind(_OSRE_EachReadIsBounded))

_OSRE_WrongBytesAreRefused(S) {
	AssertEqual("Error: Ollama stream output contains invalid UTF-8. at 0", _OSRE_Read(S, [0x61, 0xC3, 0x0A]), "a cut character")
	AssertEqual("Error: Ollama stream output contains a raw NUL byte. at 0", _OSRE_Read(S, [0x61, 0x00, 0x62, 0x0A]), "a NUL")
	AssertEqual("Error: Ollama stream output contains invalid UTF-8. at 0", _OSRE_Read(S, [0x61, 0xFF], 0, true), "the last line too")
	AssertEqual("<> at 0", _OSRE_Read(S, [0x61, 0xC3]), "a character still arriving is not wrong yet")
}
Test("Ollama stream file: bytes that are not text are refused in words", _OAAD_In.Bind(_OSRE_WrongBytesAreRefused))

; A file handle left open would keep curl's answer from being deleted.
_OSRE_FileIsAlwaysClosed(S) {
	State := Map("last_pos", 0)
	for Vector in [[0, "read nothing"], [1, "raises"]] {
		Handle := _OSRE_FakeFile(Vector[1])
		S.Replace(FileOpen, (Self, Path, Mode) => (S.Events.Push("open " . Path . " " . Mode), Handle))
		Outcome := _OAAD_Refusal(_LLM_Ollama_ReadStreamText, "stream.out", State)
		AssertEqual(Vector[1] ? "Error: no read" : "accepted", Outcome, Vector[2])
		S.Happened("open stream.out r", Vector[2])
		AssertEqual(1, Handle.Closed, Vector[2] . ": closed once")
		AssertEqual(0, State["last_pos"], Vector[2] . ": the position stays")
	}
}
Test("Ollama stream file: the file is closed whatever happens", _OAAD_In.Bind(_OSRE_FileIsAlwaysClosed))

; A file of five bytes that gives none of them.
class _OSRE_FakeFile {
	__New(Raises) {
		this.Raises := Raises, this.Closed := 0, this.Length := 5, this.Pos := 0
	}

	RawRead(Target) {
		if this.Raises
			throw Error("no read")
		return 0
	}

	Close() {
		this.Closed += 1
	}
}





; ==============================
; ==============================
; ======= 2/ HTTP status =======
; ==============================
; ==============================

; Reads the status of these headers and describes it, with what is remembered of it.
_OSRE_Status(S, Text) {
	static Files := 0
	Files += 1
	State := Map()
	Handle := {TmpHeaders: S.File("headers_" . Files, Text)}
	try Status := _LLM_Ollama_ReadStreamHttpStatus(Handle, State)
	catch as Err
		return Err.Message . (State.Has("http_status") ? " kept" : "")
	return Status . (State.Has("http_status") ? " kept " . State["http_status"] : "")
}

_OSRE_OnlyAFinalSuccessIsKept(S) {
	End := "`r`n`r`n"
	for Vector in [["200", "200 kept 200"], ["201", "201 kept 201"], ["299", "299 kept 299"],
		["100", "0"], ["102", "0"], ["199", "0"], ["101", "Streaming HTTP upgrade responses are unsupported."],
		["099", "Streaming HTTP response was refused (status=99)."], ["300", "Streaming HTTP response was refused (status=300)."],
		["404", "Streaming HTTP response was refused (status=404)."]]
		AssertEqual(Vector[2], _OSRE_Status(S, "HTTP/1.1 " . Vector[1] . " Text" . End), "status " . Vector[1])
	AssertEqual("Streaming HTTP response was refused (status=0).", _OSRE_Status(S, "nonsense" . End), "no status at all")
	AssertEqual("200 kept 200", _OSRE_Status(S, "HTTP/1.1 200 OK`nA: b`n`n"), "bare line feeds")
	for Text in ["", "H", "HTTP/1.1 200 OK`r`n", "HTTP/1.1 200 OK" . End . "A"]
		AssertEqual("0", _OSRE_Status(S, Text), "unfinished headers of " . StrLen(Text) . " characters")
	State := Map("http_status", 204)
	AssertEqual(204, _LLM_Ollama_ReadStreamHttpStatus({TmpHeaders: S.Dir . "\absent"}, State), "a known status is not read again")
	AssertEqual(0, _LLM_Ollama_ReadStreamHttpStatus({TmpHeaders: S.Dir . "\absent"}, Map()), "no file yet")
}
Test("Ollama stream status: only a final success is kept", _OAAD_In.Bind(_OSRE_OnlyAFinalSuccessIsKept))

_OSRE_HeadersAreBounded(S) {
	global HTTP_CURL_MAX_HEADER_BYTES
	Text := "HTTP/1.1 200 " . Chr(0xE9) . "`r`n`r`n"
	HTTP_CURL_MAX_HEADER_BYTES := 19
	AssertEqual("200 kept 200", _OSRE_Status(S, Text), "exactly the limit, in bytes")
	HTTP_CURL_MAX_HEADER_BYTES := 18
	AssertEqual("Streaming HTTP headers exceeded the response-header ceiling.", _OSRE_Status(S, Text), "one byte more")
}
Test("Ollama stream status: headers are bounded at their exact limit", _OAAD_In.Bind(_OSRE_HeadersAreBounded))

_OSRE_HeadersWithANulAreRefused(S) {
	Path := S.File("zero_byte.headers", "")
	Target := FileOpen(Path, "w", "UTF-8-RAW")
	Target.Write("HTTP/1.1 200 OK`r`nA: "), Target.WriteUChar(0), Target.Write("`r`n`r`n")
	Target.Close()
	State := Map()
	AssertEqual("Error: Streaming HTTP headers contain a raw NUL byte.",
		_OAAD_Refusal(_LLM_Ollama_ReadStreamHttpStatus, {TmpHeaders: Path}, State))
	AssertFalse(State.Has("http_status"))
}
Test("Ollama stream status: headers with a NUL are refused", _OAAD_In.Bind(_OSRE_HeadersWithANulAreRefused))





; ========================
; ========================
; ======= 3/ Lines =======
; ========================
; ========================

_OSRE_Line(Text, Tail := "") {
	return '{"message":{"content":"' . Text . '"}' . Tail . "}"
}

; Feeds the chunks and describes the state they leave.
_OSRE_Feed(S, State, Chunks*) {
	for Chunk in Chunks
		_LLM_Ollama_ConsumeStreamChunk(Chunk, State, S.Cb("part"))
	return State["acc"] . "|" . State.Get("leftover", "none") . "|" . State.Get("done", "none") . "|"
		. State.Get("failed", "none") . "|" . State.Get("stream_error", "none")
}

_OSRE_LinesAreJoinedAcrossChunks(S) {
	Two := _OSRE_Line("one") . "`r`n" . _OSRE_Line(" two") . "`n"
	AssertEqual("one two||none|none|none", _OSRE_Feed(S, Map("acc", ""), Two), "two lines in one chunk")
	S.Happened("part(one two) | named on_partial", "one chunk is one partial")
	; The same two lines, cut at each place.
	loop StrLen(Two) - 1 {
		State := Map("acc", "")
		AssertEqual("one two||none|none|none", _OSRE_Feed(S, State, SubStr(Two, 1, A_Index), SubStr(Two, A_Index + 1)),
			"cut after character " . A_Index)
		AssertTrue(S.Events.Length == 2 || S.Events.Length == 4, "one partial per new text, cut after " . A_Index)
		S.Events := []
	}
	Half := SubStr(_OSRE_Line("one"), 1, 9)
	AssertEqual("|" . Half . "|none|none|none", _OSRE_Feed(S, Map("acc", ""), Half), "a started line waits")
	AssertEqual("one|" . Half . "|none|none|none", _OSRE_Feed(S, Map("acc", ""), _OSRE_Line("one") . "`n" . Half), "after a complete one")
	S.Happened("part(one) | named on_partial")
	AssertEqual("start one||none|none|none", _OSRE_Feed(S, Map("acc", "start"), "`n`n" . _OSRE_Line(" one") . "`n`r`n"),
		"empty lines carry nothing")
	S.Happened("part(start one) | named on_partial")
	AssertEqual("a mutant gene||none|none|none", _OSRE_Feed(S, Map("acc", ""),
		_OSRE_Line("a ") . "`n" . _OSRE_Line("mutant") . "`n" . _OSRE_Line(" gene") . "`n"), "every token counts")
	S.Events := []
	AssertEqual("kept||none|none|none", _OSRE_Feed(S, Map("acc", "kept"), _OSRE_Line("") . "`n"), "an empty token")
	S.Happened("", "no new text, no partial")
}
Test("Ollama stream lines: a line cut anywhere is read once", _OAAD_In.Bind(_OSRE_LinesAreJoinedAcrossChunks))

_OSRE_TheEndMarkClosesTheStream(S) {
	Done := _OSRE_Line("end", ',"done":true') . "`n"
	AssertEqual("end||1|none|none", _OSRE_Feed(S, Map("acc", ""), Done), "the end mark is remembered")
	S.Happened("part(end) | named on_partial")
	AssertEqual("end||1|none|none", _OSRE_Feed(S, Map("acc", ""), Done, "`n"), "an empty line may follow")
	S.Events := []
	AssertEqual("end||1|1|Ollama returned a record after its terminal marker.",
		_OSRE_Feed(S, Map("acc", ""), Done, _OSRE_Line("late") . "`n" . _OSRE_Line("later") . "`n"), "a record may not")
	S.Happened("part(end) | named on_partial", "late text is not shown")
	AssertEqual("end||1|1|Ollama returned a record after its terminal marker.",
		_OSRE_Feed(S, Map("acc", ""), Done . _OSRE_Line("late") . "`n"), "nor in the same chunk")
	S.Happened("", "a refused chunk shows nothing")
	AssertEqual("one||none|1|Stream envelope is missing message.",
		_OSRE_Feed(S, Map("acc", ""), _OSRE_Line("one") . "`n{}`n" . _OSRE_Line("two") . "`n"), "a wrong record stops the stream")
	S.Happened("", "a refused chunk shows nothing")
}
Test("Ollama stream lines: nothing is read after the end or a wrong record", _OAAD_In.Bind(_OSRE_TheEndMarkClosesTheStream))





; ==========================
; ==========================
; ======= 4/ Verdict =======
; ==========================
; ==========================

_OSRE_StreamVerdict(S) {
	for Vector in [
		[["done", true], "error=,ok=1,text=one"],
		[[], "error=Stream ended before Ollama's done marker.,ok=0,text="],
		[["done", false], "error=Stream ended before Ollama's done marker.,ok=0,text="],
		[["done", true, "acc", ""], "error=Streaming finished with empty response.,ok=0,text="],
		[["done", true, "failed", true], "error=Streaming failed.,ok=0,text="],
		[["done", true, "failed", true, "stream_error", "why"], "error=why,ok=0,text="],
		[["done", true, "failed", false, "stream_error", "why"], "error=,ok=1,text=one"]
	]
		AssertEqual("{" . Vector[2] . "}", S.Describe(_LLM_Ollama_StreamTerminalResult(_OAAD_With(Map("acc", "one"), Vector[1]))),
			"state " . A_Index)
}
Test("Ollama stream verdict: a text needs an end mark and no failure", _OAAD_In.Bind(_OSRE_StreamVerdict))

_OSRE_EmptyStreamIsExplained(S) {
	static Files := 0
	Hint(Text) {
		Files += 1
		return _LLM_Ollama_StreamFailHint(S.File("hint_" . Files, Text))
	}
	AssertEqual("No stdout file.", _LLM_Ollama_StreamFailHint(""))
	AssertEqual("No stdout file.", _LLM_Ollama_StreamFailHint(S.Dir . "\absent"))
	AssertEqual("", _LLM_Ollama_StreamFailHint(S.Dir), "a folder explains nothing")
	AssertEqual("Stdout empty.", Hint(""))
	Long := Chr(0xE9)
	while StrLen(Long) < 300
		Long .= "0123456789"
	AssertEqual('Ollama error: {"error":"' . SubStr(Long, 1, 190), Hint('{"error":"' . Long), "200 characters of an error")
	AssertEqual("Stdout snippet: " . SubStr(Long, 1, 120), Hint(Long), "120 characters of anything else")
	Thinking := "Model returned thinking-only tokens (enable think:false)."
	AssertEqual(Thinking, Hint('{"thinking":"x"}'))
	AssertEqual('Stdout snippet: {"thinking":"x","response":"y"}', Hint('{"thinking":"x","response":"y"}'), "an answer beside it")
	AssertEqual('Stdout snippet: {"response":"y"}', Hint('{"response":"y"}'))
	AssertEqual("Stdout snippet: thinking", Hint("thinking"), "the word alone is not the field")
}
Test("Ollama stream verdict: an empty stream is explained from its file", _OAAD_In.Bind(_OSRE_EmptyStreamIsExplained))

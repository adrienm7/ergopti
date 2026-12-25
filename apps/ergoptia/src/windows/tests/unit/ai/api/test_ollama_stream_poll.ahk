; tests/unit/ai/api/test_ollama_stream_poll.ahk

; ==============================================================================
; MODULE: Ollama Stream Poll Tests
; DESCRIPTION:
; A live stream is polled until its process exits, then its file is flushed. The
; cases write the answer file in steps, end the process, withdraw the request or
; refuse a read at each point, and check the partials, the single end, the timers
; and that the process, the files and the registration go with it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Recorded stream =======
; ==================================
; ==================================

global _OSPO_HEADERS := "HTTP/1.1 200 OK`r`n`r`n"
global _OSPO_STALE := "info|LLM.ollama|Streaming retired after cancellation or origin withdrawal."

_OSPO_Line(Text, Done := false) {
	return '{"message":{"content":"' . Text . '"}' . (Done ? ',"done":true' : "") . "}`n"
}

; One registered stream beside another one. Headers or Reply "" leave that file absent.
class _OSPO_Stream {
	__New(S, Reply := "", Exit := "", Headers := unset) {
		global _LLM_Ollama_ActiveStreams, _OSPO_HEADERS
		static Files := 0
		Files += 1
		Base := S.Dir . "\live_" . Files
		this.S := S, this.Served := true
		this.Handle := {Pid: 4242, ProcessOwner: S.Owner(Exit), Cancelled: false, OriginGeneration: 41, Origin: "http://a",
			OriginOwned: false, OriginCustody: (*) => this.Served,
			TmpPayload: Base . ".json", TmpStdout: Base . ".out", TmpHeaders: Base . ".out.headers"}
		this.State := Map("acc", "", "last_pos", 0)
		this.Other := {Pid: 4242, ProcessOwner: 0, Cancelled: false}
		FileAppend("sent", this.Handle.TmpPayload, "UTF-8-RAW")
		Text := IsSet(Headers) ? Headers : _OSPO_HEADERS
		if Text != ""
			FileAppend(Text, this.Handle.TmpHeaders, "UTF-8-RAW")
		this.Append(Reply)
		_LLM_Ollama_ActiveStreams := [this.Other, this.Handle]
	}

	Append(Text) {
		if Text != ""
			FileAppend(Text, this.Handle.TmpStdout, "UTF-8-RAW")
	}

	Cancel() {
		this.Handle.Cancelled := true
	}

	Poll(OnPartial := 0) {
		_LLM_Ollama_StreamPoll(this.Handle, this.State, this.S.Cb("part", OnPartial), this.S.Cb("end"), this.S.Cb("fail"))
	}

	Flush(ReadFn := 0, OnPartial := 0) {
		_LLM_Ollama_StreamFinalFlush(this.Handle, this.State, this.S.Cb("part", OnPartial), this.S.Cb("end"), this.S.Cb("fail"), ReadFn)
	}

	; Compares the events and checks that the stream is over.
	Over(Expected, Note) {
		global _LLM_Ollama_ActiveStreams
		this.S.Happened(Expected, Note)
		for Key in ["TmpPayload", "TmpStdout", "TmpHeaders"]
			AssertFalse(FileExist(this.Handle.%Key%), Note . ": " . Key . " is removed")
		AssertEqual(1, _LLM_Ollama_ActiveStreams.Length, Note . ": the stream is not registered any more")
		AssertEqual(this.Other, _LLM_Ollama_ActiveStreams[1], Note . ": the other stream stays")
		this.S.Armed("", Note . ", over")
	}
}





; ============================
; ============================
; ======= 2/ Live poll =======
; ============================
; ============================

_OSPO_LiveStreamIsReadInSteps(S) {
	Live := _OSPO_Stream(S, _OSPO_Line("one") . _OSPO_Line(" two") . '{"mess')
	Live.Poll()
	S.Happened("part(one two) | named on_partial", "the complete lines")
	S.Armed("-37", "one poll later")
	AssertTrue(FileExist(Live.Handle.TmpStdout), "a live stream keeps its files")
	Live.Append(SubStr(_OSPO_Line(" three", true), 7))
	Live.Handle.ProcessOwner["terminal"] := Map("exit", 0)
	S.Fire()
	Live.Over("part(one two three) | named on_partial | end(one two three) | named on_success", "the rest")
	AssertEqual(true, Live.Handle.ProcessOwner["released"], "a finished process is released, not killed")
	S.Logged("info|LLM.ollama|Model ready — first successful prediction.")
}
Test("Ollama live stream: lines are shown as they arrive, then the text", _OAAD_In.Bind(_OSPO_LiveStreamIsReadInSteps))

_OSPO_NothingIsReadBeforeTheStatus(S) {
	Live := _OSPO_Stream(S, _OSPO_Line("one"), , "HTTP/1.1 200 OK`r`n")
	Live.Poll()
	S.Happened("", "text without a complete status")
	S.Armed("-37", "wait for the status")
	AssertEqual(0, Live.State["last_pos"])
	S.Timers := []
	Live := _OSPO_Stream(S)
	Live.Poll()
	S.Happened("", "a status without text")
	S.Armed("-37", "wait for the text")
	AssertFalse(Live.State.Has("failed"))
	S.Logged()
}
Test("Ollama live stream: nothing is shown before a successful status", _OAAD_In.Bind(_OSPO_NothingIsReadBeforeTheStatus))

_OSPO_StoppedStreamIsRetired(S) {
	global _OSPO_STALE
	Killed := "terminate | fail() | named on_fail"
	Live := _OSPO_Stream(S, _OSPO_Line("one"))
	Live.Cancel(), Live.Poll()
	Live.Over(Killed, "cancelled")
	S.Logged(_OSPO_STALE)
	Live := _OSPO_Stream(S, _OSPO_Line("one"))
	Live.Served := false
	Live.Poll()
	Live.Over("terminate", "another server")
	S.Logged(_OSPO_STALE)
	Live := _OSPO_Stream(S, _OSPO_Line("one"))
	Live.Poll((*) => Live.Cancel())
	Live.Over("part(one) | named on_partial | " . Killed, "cancelled by its partial")
	; The stream is cancelled while its status, then its text, is read.
	Live := _OSPO_Stream(S, _OSPO_Line("one"))
	S.Replace(_LLM_Ollama_ReadStreamHttpStatus, (*) => (Live.Cancel(), 200))
	S.Replace(_LLM_Ollama_ReadStreamText, (*) => (S.Events.Push("text"), ""))
	Live.Poll()
	Live.Over(Killed, "cancelled during the status")
	Next := _OSPO_Stream(S)
	S.Replace(_LLM_Ollama_ReadStreamHttpStatus, (*) => 200)
	S.Replace(_LLM_Ollama_ReadStreamText, (*) => (Next.Cancel(), _OSPO_Line("one")))
	Next.Poll()
	Next.Over(Killed, "cancelled during the text")
	AssertEqual("", Next.State["acc"], "what was read is not taken")
}
Test("Ollama live stream: a stopped stream is killed and told once", _OAAD_In.Bind(_OSPO_StoppedStreamIsRetired))

_OSPO_LateStreamIsRetired(S) {
	Live := _OSPO_Stream(S, _OSPO_Line("one"))
	Live.State["start_tick"] := A_TickCount - 100000, Live.State["timeout_ms"] := 1
	Live.Poll()
	Live.Over("terminate | fail() | named on_fail", "past its deadline")
	AssertEqual(1, S.Logs.Length)
	AssertTrue(RegExMatch(S.Logs[1], "^warn\|LLM\.ollama\|Streaming timed out after 1\d{5} ms\.$") > 0, "logged: " . S.Logs[1])
	S.Logs := []
	for Vector in [["start_tick", A_TickCount, "timeout_ms", 180000], ["start_tick", A_TickCount - 100000], ["timeout_ms", 1]] {
		Live := _OSPO_Stream(S, _OSPO_Line("one"))
		_OAAD_With(Live.State, Vector)
		Live.Poll()
		S.Happened("part(one) | named on_partial", "deadline " . A_Index . " is not over")
		S.Armed("-37", "deadline " . A_Index)
		S.Timers := []
	}
}
Test("Ollama live stream: a stream past its deadline is killed and logged", _OAAD_In.Bind(_OSPO_LateStreamIsRetired))

_OSPO_FailedReadIsRetired(S) {
	Live := _OSPO_Stream(S, _OSPO_Line("one"))
	S.Replace(_LLM_Ollama_ReadStreamText, Refuse)
	Live.Poll()
	Live.Over("terminate | fail() | named on_fail", "a refused read")
	S.Logged("error|LLM.ollama|Stream output read failed: no read")
	S.Replace(_LLM_Ollama_ReadStreamText, (*) => _OSPO_Line("one") . '{"error":"model stopped"}' . "`n")
	Live := _OSPO_Stream(S)
	Live.Poll()
	Live.Over("terminate | fail() | named on_fail", "a provider error")
	S.Logged("error|LLM.ollama|Ollama stream error: model stopped")
	Refuse(*) {
		throw Error("no read")
	}
}
Test("Ollama live stream: a failed read or record ends the stream", _OAAD_In.Bind(_OSPO_FailedReadIsRetired))

; What the poll knows of the exit when it hands over to the final flush.
_OSPO_ExitIsJudged(S) {
	global _OSPO_HEADERS
	Handed := []
	S.Replace(_LLM_Ollama_StreamFinalFlush, (Self, Values*) => Handed.Push(Values))
	for Vector in [
		[0, _OSPO_HEADERS, "none"], [7, _OSPO_HEADERS, "Streaming curl exited with code 7."],
		[1, _OSPO_HEADERS, "Streaming curl exited with code 1."],
		[0, "", "Streaming HTTP response ended without a complete final status."],
		["x", _OSPO_HEADERS, "Streaming process exit receipt failed: The curl process tree returned an invalid exit receipt."]
	] {
		Live := _OSPO_Stream(S, "", Vector[1], Vector[2])
		Live.Poll()
		AssertEqual(A_Index, Handed.Length, "exit " . Vector[1] . " is handed over")
		AssertEqual(Live.Handle, Handed[A_Index][1])
		AssertEqual(Vector[3], Live.State.Get("stream_error", "none"), "exit " . Vector[1])
		AssertEqual(Vector[3] == "none" ? "none" : true, Live.State.Get("failed", "none"), "exit " . Vector[1])
		S.Happened("", "a finished process is not killed")
		AssertEqual(true, Live.Handle.ProcessOwner["released"], "it is released")
		S.Armed("", "nothing is polled again")
	}
}
Test("Ollama live stream: the exit of curl is judged before the flush", _OAAD_In.Bind(_OSPO_ExitIsJudged))





; ==============================
; ==============================
; ======= 3/ Final flush =======
; ==============================
; ==============================

; A reader that gives Text once; Pending says that more bytes wait.
_OSPO_Reader(S, Text, Pending := false, Then := 0) {
	return Read
	Read(Path, State, Final) {
		S.Events.Push("read " . Final)
		State["stream_bytes_pending"] := Pending
		if Then
			Then.Call()
		return Text
	}
}

_OSPO_FlushDrainsInSlices(S) {
	Live := _OSPO_Stream(S, "x")
	Slices := [_OSPO_Line("one"), _OSPO_Line(" two", true)]
	Live.Flush(Read)
	S.Happened("read 1 | part(one) | named on_partial", "the first slice")
	S.Armed("-1", "the next slice follows at once")
	S.Fire()
	Live.Over("read 1 | part(one two) | named on_partial | end(one two) | named on_success", "the last slice")
	Read(Path, State, Final) {
		S.Events.Push("read " . Final)
		AssertEqual(Live.Handle.TmpStdout, Path)
		Text := Slices.RemoveAt(1)
		State["stream_bytes_pending"] := Slices.Length > 0
		return Text
	}
}
Test("Ollama stream flush: a long rest is read in slices", _OAAD_In.Bind(_OSPO_FlushDrainsInSlices))

_OSPO_FlushAcceptsAnOpenLastLine(S) {
	Live := _OSPO_Stream(S, RTrim(_OSPO_Line("all", true), "`n"))
	Live.Flush()
	Live.Over("part(all) | named on_partial | end(all) | named on_success", "a last line without a line feed")
	; A reader that says nothing of the bytes left has none.
	Live := _OSPO_Stream(S, "x")
	Live.Flush((*) => _OSPO_Line("all", true))
	Live.Over("part(all) | named on_partial | end(all) | named on_success", "a silent reader")
	; Everything was read while the process lived.
	Live := _OSPO_Stream(S)
	Live.State["acc"] := "all", Live.State["done"] := true
	Live.Flush()
	Live.Over("end(all) | named on_success", "nothing left to read")
}
Test("Ollama stream flush: the last line needs no line feed", _OAAD_In.Bind(_OSPO_FlushAcceptsAnOpenLastLine))

_OSPO_EmptyFileIsRetried(S) {
	End := "warn|LLM.ollama|Stream ended before Ollama's done marker."
	for Reply in ["absent", "empty"] {
		Live := _OSPO_Stream(S)
		if Reply == "empty"
			FileAppend("", Live.Handle.TmpStdout, "UTF-8-RAW")
		Live.Flush()
		loop 2 {
			S.Armed("-41", Reply . ", retry " . A_Index)
			AssertEqual(A_Index, Live.State["flush_retries"])
			S.Fire()
		}
		Live.Over("fail() | named on_fail", Reply . " after two retries")
		S.Logged(End)
	}
	; The answer reaches the file between two tries.
	Live := _OSPO_Stream(S)
	Live.Flush()
	Live.Append(_OSPO_Line("late", true))
	S.Fire()
	Live.Over("part(late) | named on_partial | end(late) | named on_success", "a late file")
	S.Logs := []
	; A file with bytes in it is not waited for.
	Live := _OSPO_Stream(S, _OSPO_Line("", true))
	Live.Flush()
	Live.Over("fail() | named on_fail", "an empty answer")
	S.Logged("warn|LLM.ollama|Streaming finished with empty response. Stdout snippet: " . _OSPO_Line("", true))
}
Test("Ollama stream flush: only an empty file is retried, twice", _OAAD_In.Bind(_OSPO_EmptyFileIsRetried))

_OSPO_FlushFailsInWords(S) {
	Told := "fail() | named on_fail", Head := "warn|LLM.ollama|"
	Live := _OSPO_Stream(S, "x", , "")
	Live.Flush(_OSPO_Reader(S, _OSPO_Line("one", true)))
	Live.Over(Told, "no status")
	S.Logged(Head . "Final stream output read failed: Streaming HTTP response ended without a complete final status.")
	Live := _OSPO_Stream(S, "x")
	Live.Flush(Refuse)
	Live.Over(Told, "a refused read")
	S.Logged(Head . "Final stream output read failed: no read")
	Live := _OSPO_Stream(S, "x")
	Live.State.Delete("acc")
	Live.Flush(_OSPO_Reader(S, _OSPO_Line("one", true)))
	Live.Over("read 1 | " . Told, "a broken state")
	AssertEqual(Head . "Final stream output read failed: ", SubStr(S.Logs[1], 1, StrLen(Head) + 33), "logged: " . S.Logs[1])
	S.Logs := []
	Live := _OSPO_Stream(S)
	S.Replace(FileGetSize, Refuse)
	FileAppend("", Live.Handle.TmpStdout, "UTF-8-RAW")
	Live.Flush(_OSPO_Reader(S, ""))
	Live.Over("read 1 | " . Told, "an unknown size")
	S.Logged(Head . "Final stream size check failed: no read")
	Refuse(*) {
		throw Error("no read")
	}
}
Test("Ollama stream flush: every failure is logged in words", _OAAD_In.Bind(_OSPO_FlushFailsInWords))

; A transfer that failed keeps its own reason, whatever its file still holds.
_OSPO_FailedTransferTakesNoText(S) {
	Told := "read 1 | fail() | named on_fail"
	for Vector in [[_OSPO_Line("one", true), false, "x"], [_OSPO_Line("one", true), true, "x"], ["", false, ""]] {
		Live := _OSPO_Stream(S, Vector[3])
		Live.State["failed"] := true, Live.State["stream_error"] := "why", Live.State["leftover"] := RTrim(_OSPO_Line("rest"), "`n")
		Live.Flush(_OSPO_Reader(S, Vector[1], Vector[2]))
		Live.Over(Told, "failed transfer " . A_Index)
		AssertEqual("", Live.State["acc"], "failed transfer " . A_Index . " takes no text")
		S.Logged("warn|LLM.ollama|why")
	}
}
Test("Ollama stream flush: a failed transfer gives no text", _OAAD_In.Bind(_OSPO_FailedTransferTakesNoText))

_OSPO_StoppedFlushIsSilentAfterwards(S) {
	global _OSPO_STALE
	Killed := "terminate | fail() | named on_fail", Text := _OSPO_Line("one", true)
	Live := _OSPO_Stream(S, "x")
	Live.Cancel(), Live.Flush(_OSPO_Reader(S, Text))
	Live.Over(Killed, "cancelled before")
	Live := _OSPO_Stream(S, "x")
	Live.Flush(_OSPO_Reader(S, Text, false, (*) => Live.Cancel()))
	Live.Over("read 1 | " . Killed, "cancelled during the read")
	AssertEqual("", Live.State["acc"], "what was read is not taken")
	Live := _OSPO_Stream(S, "x")
	Live.Flush(_OSPO_Reader(S, Text, true), (*) => Live.Cancel())
	Live.Over("read 1 | part(one) | named on_partial | " . Killed, "cancelled by its partial, more bytes waiting")
	S.Logs := []
	Live := _OSPO_Stream(S, "x")
	Live.Flush(_OSPO_Reader(S, RTrim(Text, "`n")), (*) => Live.Cancel())
	Live.Over("read 1 | part(one) | named on_partial | " . Killed, "cancelled by its last partial")
	S.Logged(_OSPO_STALE)
	Live := _OSPO_Stream(S)
	FileAppend("", Live.Handle.TmpStdout, "UTF-8-RAW")
	S.Replace(FileGetSize, (*) => (Live.Cancel(), 0))
	Live.Flush(_OSPO_Reader(S, ""))
	Live.Over("read 1 | " . Killed, "cancelled during the size check")
	Last := _OSPO_Stream(S, "x")
	S.Replace(_LLM_Ollama_ReadStreamHttpStatus, (*) => (Last.Cancel(), 200))
	Last.Flush(_OSPO_Reader(S, Text))
	Last.Over(Killed, "cancelled during the status")
}
Test("Ollama stream flush: a stop at any step ends it once", _OAAD_In.Bind(_OSPO_StoppedFlushIsSilentAfterwards))

; The text is complete, but the request ends while its files are removed or the model is marked ready.
_OSPO_StopAfterTheText(S) {
	global _LLM_Ollama_IsReady
	Good := (*) => _OSPO_Line("one", true), Bad := (*) => _OSPO_Line("one")
	Shown := "part(one) | named on_partial", Told := " | fail() | named on_fail"
	State := {Live: 0, Act: 0}
	S.Replace(_LLM_Ollama_CleanupStreamFiles, (Self, Handle) => State.Act.Call(State.Live))
	for Vector in [
		[Cancel, Good, Told, "cancelled during the cleanup"], [Cancel, Bad, Told, "cancelled during the cleanup of a failure"],
		[Withdraw, Good, "", "withdrawn during the cleanup"], [Withdraw, Bad, "", "withdrawn during the cleanup of a failure"]
	] {
		State.Live := _OSPO_Stream(S, "x"), State.Act := Vector[1]
		State.Live.Flush(Vector[2])
		S.Happened(Shown . Vector[3], Vector[4])
		AssertEqual(false, _LLM_Ollama_IsReady, Vector[4] . ": the model is not marked ready")
		S.Logged()
	}
	State.Act := (*) => 0
	for Vector in [[Cancel, Told], [Withdraw, ""], [(*) => 0, " | end(one) | named on_success"]] {
		State.Live := _OSPO_Stream(S, "x")
		Act := Vector[1]
		S.Replace(LLM_OllamaNoteInferenceSuccess, (*) => Act(State.Live))
		State.Live.Flush(Good)
		S.Happened(Shown . Vector[2], "end " . A_Index . " while the model is marked ready")
	}
	Cancel(Live) {
		Live.Cancel()
	}
	Withdraw(Live) {
		Live.Served := false
	}
}
Test("Ollama stream flush: a stop after the text still wins", _OAAD_In.Bind(_OSPO_StopAfterTheText))





; ==========================
; ==========================
; ======= 4/ Handles =======
; ==========================
; ==========================

_OSPO_HandleCurrency(S) {
	global _LLM_AuxGeneration
	Asked := []
	Custody := (Action, Origin) => (Asked.Push(Action . " " . Origin), true)
	Current := (Handle) => _LLM_Ollama_StreamOriginCurrent(Handle) ? true : false
	AssertEqual(true, Current({OriginCustody: Custody, Origin: "http://a", OriginGeneration: 41}))
	AssertEqual("current http://a", Asked[1])
	AssertEqual(false, Current({OriginCustody: Custody, Origin: "http://a", OriginGeneration: 40}), "an older epoch")
	AssertEqual(false, Current({OriginCustody: (*) => false, Origin: "http://a", OriginGeneration: 41}), "a lost server")
	AssertEqual(true, Current({}), "a handle without an origin")
	AssertEqual(true, Current({Origin: "http://a", OriginOwned: false}))
	AssertEqual(false, Current({Origin: "http://a", OriginOwned: true}), "an owned server needs its receipt")
	S.Replace(LLM_OllamaManagedOriginRequired, (*) => true)
	AssertEqual(false, Current({}), "a managed server needs its receipt")
	AssertEqual(false, Current({Origin: "http://a", OriginOwned: false}))
	AssertEqual(true, Current({OriginCustody: Custody, Origin: "http://a", OriginGeneration: 41}), "a receipt is enough")
}
Test("Ollama stream handle: it follows its server and epoch", _OAAD_In.Bind(_OSPO_HandleCurrency))

_OSPO_PartialNeedsACurrentHandle(S) {
	AssertEqual(true, _LLM_Ollama_StreamPartial({Cancelled: false}, S.Cb("part"), "one"))
	S.Happened("part(one) | named on_partial")
	AssertEqual(false, _LLM_Ollama_StreamPartial({Cancelled: true}, S.Cb("part"), "one"))
	AssertEqual(false, _LLM_Ollama_StreamPartial({Cancelled: false, Origin: "a", OriginOwned: true}, S.Cb("part"), "one"))
	S.Happened("", "a stopped stream shows nothing")
	Live := _OSPO_Stream(S)
	AssertEqual(false, _LLM_Ollama_StopStaleStream(Live.Handle, S.Cb("fail")), "a current stream goes on")
	S.Happened("", "and is left alone")
	Live.Cancel()
	AssertEqual(true, _LLM_Ollama_StopStaleStream(Live.Handle, S.Cb("fail")), "a stopped one does not")
	Live.Over("terminate | fail() | named on_fail", "a stopped stream")
}
Test("Ollama stream handle: a stopped stream shows nothing more", _OAAD_In.Bind(_OSPO_PartialNeedsACurrentHandle))

_OSPO_HandlesAreRemovedByIdentity(S) {
	global _LLM_Ollama_ActiveStreams
	First := {Pid: 5}, Second := {Pid: 5}, Bare := {}
	_LLM_Ollama_ActiveStreams := [First, Second, Bare]
	for Handle in [Bare, "", 5]
		_LLM_Ollama_RemoveStreamHandle(Handle)
	AssertEqual(3, _LLM_Ollama_ActiveStreams.Length, "what is not a stream handle removes nothing")
	_LLM_Ollama_RemoveStreamHandle(First)
	AssertEqual(2, _LLM_Ollama_ActiveStreams.Length, "one handle goes")
	AssertEqual(Second, _LLM_Ollama_ActiveStreams[1], "not the one with the same process number")
}
Test("Ollama stream handle: it is removed by identity", _OAAD_In.Bind(_OSPO_HandlesAreRemovedByIdentity))

_OSPO_CancelDefersTheKill(S) {
	for Handle in ["", 5, 0] {
		LLM_OllamaCancelStream(Handle)
		_LLM_Ollama_CleanupStreamFiles(Handle)
	}
	Bare := {}, Idle := {ProcessOwner: 0}, Live := _OSPO_Stream(S)
	LLM_OllamaCancelStream(Bare), LLM_OllamaCancelStream(Idle)
	AssertTrue(Bare.Cancelled && Idle.Cancelled, "every handle is flagged")
	S.Armed("", "nothing to kill")
	LLM_OllamaCancelStream(Live.Handle)
	AssertEqual(true, Live.Handle.Cancelled)
	S.Happened("", "nothing is killed on the caller's thread")
	S.Armed("-1", "the kill is deferred")
	S.Fire()
	S.Happened("terminate", "then the process ends")
	AssertTrue(FileExist(Live.Handle.TmpPayload), "the poll removes the files")
	Live.Append("x")
	_LLM_Ollama_CleanupStreamFiles(Live.Handle)
	for Key in ["TmpPayload", "TmpStdout", "TmpHeaders"]
		AssertFalse(FileExist(Live.Handle.%Key%), Key . " is removed")
}
Test("Ollama stream handle: a cancel flags now and kills later", _OAAD_In.Bind(_OSPO_CancelDefersTheKill))

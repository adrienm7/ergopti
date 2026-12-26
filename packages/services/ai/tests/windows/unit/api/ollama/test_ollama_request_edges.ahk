; tests/unit/ai/api/ollama/test_ollama_request_edges.ahk

; ==============================================================================
; MODULE: Ollama Request Edges (Windows)
; DESCRIPTION:
; What a prediction request sends when its options are left out, and what a
; stream or a warmup that ended meanwhile still does. The fixtures are those of
; test_ollama_async_admission.ahk, test_ollama_stream_poll.ahk and
; test_ollama_async_poll.ahk.
;
; ROOT CAUSE ENCODED:
; An option left out that turns into a text of its own is sent to the model, and
; shows in the prediction as words nobody typed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Options Left Out =======
; ===================================
; ===================================

_LQE_Payload() {
	Prompt := "Use PREFIX and TAIL."
	AssertEqual(LLM_BuildOllamaPayload("m", Prompt, "t", 0, false, "", "", false, ""), LLM_BuildOllamaPayload("m", Prompt, "t", 0),
		"an option left out is an empty one")
	AssertContains(LLM_BuildOllamaPayload("m", Prompt, "t", 0), 'TAIL: \"\"')
}
Test("Ollama request edges: a body without options adds nothing of its own", _LQE_Payload)

_LQE_Defaults(S) {
	global _LLM_Ollama_Pending
	S.Entry(6000)
	LLM_OllamaGenerate_Async("m", "s", "t", 0, S.Cb("on_success"), S.Cb("on_fail"))
	Job := _LLM_Ollama_Pending
	for Key, Value in Map("stop_sequences", "", "max_tokens", "", "is_batch", false, "tail_text", "", "payload", "", "requester_current", 0)
		AssertEqual(Value, Job[Key], "default " . Key)
	Built := []
	S.Replace(LLM_BuildOllamaPayload, (Self, Values*) => (Built.Push(Values), "{}"))
	S.Replace(_HTTP_CurlRuntimeLimitSupported, (*) => false)
	Handle := LLM_OllamaGenerate_Streaming("m", "s", "t", 0, 0, 0, 0)
	AssertTrue(IsObject(Handle), "a refused stream still gives its handle")
	AssertEqual(9, Built[1].Length)
	for Index, Value in ["m", "s", "t", 0, true, "", "", false, ""]
		AssertEqual(Value, Built[1][Index], "stream option " . Index)
}
Test("Ollama request edges: a request without options sends the defaults", _OAAD_In.Bind(_LQE_Defaults))

_LQE_WarmupWithoutGeneration(S) {
	global _LLM_Ollama_IsReady, _LLM_Ollama_WarmupGeneration := 5
	_LLM_Ollama_OnWarmupPollFailed("why")
	S.Logged("info|LLM.ollama|Warmup poll ended (why) — grace inference may proceed.")
	_LLM_Ollama_OnWarmupDone(200)
	AssertEqual(true, _LLM_Ollama_IsReady, "an answer that names no warmup belongs to the current one")
}
Test("Ollama request edges: a warmup end without a number is the current one", _OAAD_In.Bind(_LQE_WarmupWithoutGeneration))





; ==================================
; ==================================
; ======= 2/ Stopped Streams =======
; ==================================
; ==================================

_LQE_StreamHandles(S) {
	; Each early end gives the caller the handle it may already hold.
	for Stage in ["folder", "launch"] {
		Launch := _OSLA_Launch(S)
		Refuse(*) => _NFS_Throw("refused")
		if Stage == "folder"
			Launch.OnFolder := Refuse
		else
			Launch.OnLaunch := Refuse
		Handle := Launch.Go()
		AssertTrue(IsObject(Handle), "a stream refused at its " . Stage)
		AssertTrue(Handle.HasOwnProp("Cancelled"))
		S.Events := []
	}
}
Test("Ollama request edges: a refused stream gives its handle", _OAAD_In.Bind(_LQE_StreamHandles))

_LQE_StreamCallbacksAreBound(S) {
	; What a stream says once another server was chosen reaches nobody.
	global LLM_OLLAMA_BASE_URL
	Seen := 0
	S.Replace(_LLM_Ollama_StreamPoll, (Self, Handle, State, Partial, Success, Fail) => Seen := [Partial, Success, Fail])
	_OSLA_Launch(S).Go()
	S.Events := []
	Seen[1].Call("part"), Seen[2].Call("end")
	S.Happened("on_partial(part) | named on_partial | on_success(end) | named on_success", "the chosen server")
	LLM_OLLAMA_BASE_URL := "http://127.0.0.1:12"
	for Callback in Seen
		Callback.Call("late")
	S.Happened("", "another server")
}
Test("Ollama request edges: a stream speaks for its own server alone", _OAAD_In.Bind(_LQE_StreamCallbacksAreBound))

_LQE_StaleStreamFirst(S) {
	global _OSPO_STALE
	Reads := 0
	Live := _OSPO_Stream(S, "x")
	Live.State["start_tick"] := A_TickCount - 100000, Live.State["timeout_ms"] := 1
	Live.Cancel(), Live.Poll()
	S.Logged(_OSPO_STALE)
	Live := _OSPO_Stream(S, "x")
	S.Replace(_LLM_Ollama_ReadStreamHttpStatus, (*) => (Reads += 1, 200))
	Live.Cancel(), Live.Flush()
	AssertEqual(0, Reads, "a cancelled stream is not read again")
}
Test("Ollama request edges: a cancelled stream is cancelled, not late", _OAAD_In.Bind(_LQE_StaleStreamFirst))





; ================================
; ================================
; ======= 3/ Lost Requests =======
; ================================
; ================================

_LQE_LostSlot(S) {
	Run := _OASP_Run(S)
	Run.OnWrite := (*) => (_OASP_Lose(), true)
	Run.Go()
	S.Logged()
	S.Happened("write {} | delete", "a slot lost during the write is no failed launch")
}
Test("Ollama request edges: a request replaced while it writes is no failure", _OAAD_In.Bind(_LQE_LostSlot))

_LQE_ForeignModel(S) {
	Removed := _OAPO_Terminal('{"error":"model ' . "'M:2B'" . ' not found"}', 404)
	Poll := _OAPO_Poll(S, Removed, "presence_admitted", true, "presence_model", "other")
	Poll.Go()
	S.Logged("warn|LLM.ollama|curl terminal failure (exit=0, status=404, body_chars=" . StrLen(Removed["body"]) . ").",
		"warn|LLM.ollama|Rejected an Ollama missing-model response for an unrequested model (request=7001).")
}
Test("Ollama request edges: an answer about another model is logged", _OAAD_In.Bind(_LQE_ForeignModel))

_LQE_EmptyChunk() {
	Partials := []
	State := Map("acc", "", "leftover", "")
	_LLM_Ollama_ConsumeStreamChunk("", State, (Text) => Partials.Push(Text))
	AssertEqual("", State["leftover"], "nothing read, nothing kept")
	_LLM_Ollama_ConsumeStreamChunk('{"message":{"content":"a"}}' . "`r`n" . '{"mess', State, (Text) => Partials.Push(Text))
	AssertEqual('{"mess', State["leftover"], "the line still being written waits")
	_LLM_Ollama_ConsumeStreamChunk('age":{"content":"b"}}' . "`n", State, (Text) => Partials.Push(Text))
	AssertEqual("", State["leftover"])
	AssertEqual("a,ab", _LQE_Joined(Partials, ","))
}
_LQE_Joined(Items, Mark) {
	Text := ""
	for Item in Items
		Text .= (A_Index > 1 ? Mark : "") . Item
	return Text
}
Test("Ollama request edges: a line cut in two is read once", _LQE_EmptyChunk)

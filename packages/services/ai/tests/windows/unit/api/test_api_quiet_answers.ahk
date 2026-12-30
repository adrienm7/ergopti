; packages/services/ai/tests/windows/unit/api/test_api_quiet_answers.ahk

; ==============================================================================
; MODULE: AI Answers That End Quietly (Windows)
; DESCRIPTION:
; What a request says once it is over: the steps of a network worker that ran out of
; time, the sentence of a refusing token service, the end of a stream that is no
; record. Then the option and the model nobody declared.
;
; ROOT CAUSE ENCODED:
; The steps of a worker are the only trace of a request that never answered, and a
; stream with text after its last record is damaged: its answer cannot be trusted.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ What A Request Says =======
; ======================================
; ======================================

_LQU_WorkerSteps() {
	for Steps in ["resolve 12 ms, connect 40 ms", ""]
		_LRL_Run(_Body.Bind(Steps))
	_Body(Steps, Fx) {
		Entry := _LRP_Http(Fx)
		Entry["http"].ManagedSteps := Steps
		Entry["start_tick"] := A_TickCount - 5000, Entry["timeout_ms"] := 1
		_LLMRemote_PollRequest(301)
		_LRL_AssertFailed(Fx, "timeout", "steps <" . Steps . ">")
		AssertEqual(Steps == "" ? 0 : 1, _LRL_Logged(Fx, "WARNING", "The network worker of req_id=301 went through: "),
			"a worker that noted nothing is not quoted, steps <" . Steps . ">")
		if Steps != ""
			AssertEqual(1, _LRL_Logged(Fx, "WARNING", "went through: " . Steps . "."), "its steps are told as it noted them")
	}
}
Test("Remote poll: a request out of time tells the steps its worker noted", _LQU_WorkerSteps)

; This key is exchanged as it is, so no signed assertion was sent: nothing but the key
; is a secret, and no word standing for the missing assertion may be masked.
_LQU_ServiceSentences() {
	for Sentence in ["Token has been expired or revoked.", "The consent was mutated by an administrator.",
			"assertion missing", "none"]
		_LTE_Run(_Body.Bind(Sentence))
	_Body(Sentence, Posts, Lines) {
		Results := []
		LLM_TokenExchange_Prepare(LTE_PROVIDER, LLM_API_PROVIDERS[LTE_PROVIDER]["Auth"], _LTE_Key(),
			(Ok, Failure) => Results.Push(Failure))
		_LTE_Pump()
		AssertEqual(1, Posts.Length)
		AssertFalse(Posts[1]["request"].Has("assertion"), "this key is not signed")
		Posts[1]["answer"].Call(Map("status", 400, "body", '{"error_description":"' . Sentence . '"}'))
		AssertEqual(1, Results.Length)
		AssertEqual("the token exchange answered HTTP 400: " . Sentence, Results[1]["refusal"])
	}
}
Test("Token exchange: a refusing service's sentence is kept whole when nothing was signed", _LQU_ServiceSentences)





; ===================================
; ===================================
; ======= 2/ A Damaged Stream =======
; ===================================
; ===================================

_LQU_TextAfterTheEnd(Tail) {
	global _LLM_Ollama_ActiveStreams, _LLM_Ollama_IsReady, _LLM_ManagedBootstrap
	Saved := [_LLM_Ollama_ActiveStreams, _LLM_Ollama_IsReady, _LLM_ManagedBootstrap]
	Heard := []
	Path := A_Temp . "\ergopti_stream_tail_" . A_TickCount . "_" . Random(1, 1000000)
	Handle := { Pid: 0, ProcessOwner: 0, Cancelled: false,
		TmpPayload: Path . ".json", TmpStdout: Path . ".out", TmpHeaders: "" }
	try {
		_LLM_ManagedBootstrap := 0, _LLM_Ollama_IsReady := true, _LLM_Ollama_ActiveStreams := [Handle]
		Record := '{"message":{"content":"Bonjour"},"done":true}' . "`n"
		FileAppend(Record . Tail, Handle.TmpStdout, "UTF-8-RAW")
		_OllamaStream_FixtureHttpResponse(Handle)
		; A live poll already read the last record; the process then ended.
		_LLM_Ollama_StreamFinalFlush(Handle, Map("acc", "Bonjour", "done", true, "last_pos", StrLen(Record)),
			(*) => Heard.Push("partial"), (Text) => Heard.Push("success " . Text), (*) => Heard.Push("failure"))
		AssertEqual(1, Heard.Length, "tail <" . Tail . ">: told once")
		AssertEqual(Tail == "" ? "success Bonjour" : "failure", Heard[1], "tail <" . Tail . ">")
	} finally {
		for File in [Handle.TmpStdout, Handle.TmpHeaders]
			if File != "" && FileExist(File)
				FileDelete(File)
		_LLM_Ollama_ActiveStreams := Saved[1], _LLM_Ollama_IsReady := Saved[2], _LLM_ManagedBootstrap := Saved[3]
	}
}
_LQU_TextsAfterTheEnd() {
	for Tail in ["", "mutated", "}", "Internal Server Error", '{"message":{"content":"!"},"done":true}']
		_LQU_TextAfterTheEnd(Tail)
}
Test("Ollama final flush: text after the last record refuses the answer", _LQU_TextsAfterTheEnd)





; =====================================
; =====================================
; ======= 3/ Nobody Declared It =======
; =====================================
; =====================================

_LQU_UnknownOption() {
	Rules := Map("slack.exe", "raw")
	AssertEqual("Map:", _LOVB_Try(ConfigLeaf.APP_PROFILE_OVERRIDES, Rules), "the rules of the applications are a table")
	for Value in [Rules, Map(), ["raw"], "raw", 1]
		AssertEqual("refused", _LOVB_Try("colour", Value), "an unknown option, value " . A_Index)
}
Test("AI options: an unknown option is refused whatever it holds", _LQU_UnknownOption)

_LQU_DefaultModel() {
	global _LLM_LOCAL_DEFAULTS
	Models := LLM_GetModelIndex(), Name := _LLM_LOCAL_DEFAULTS["llm_model"]
	AssertTrue(Models.Has(Name), "the shipped catalogue holds the default model <" . Name . ">")
	AssertTrue(Models[Name]["ollama"] != "", "and Ollama can download it")
}
Test("AI defaults: the first model proposed is one the catalogue can download", _LQU_DefaultModel)

; A private file whose deletion raises stays owed, even after one that went.
_LQU_CleanupRaises() {
	Refusing(Path) {
		if (Path == "kept")
			throw OSError("sharing violation")
		return true
	}
	Owed := _LLM_CurlTryCleanupPaths(["gone", "kept", "gone too"], Refusing)
	AssertEqual(1, Owed.Length)
	AssertEqual("kept", Owed[1])
}
Test("AI private files: one that could not be deleted is tried again later", _LQU_CleanupRaises)

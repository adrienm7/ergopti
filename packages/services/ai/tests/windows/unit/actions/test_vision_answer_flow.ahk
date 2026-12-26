; tests/unit/ai/actions/test_vision_answer_flow.ahk

; ==============================================================================
; MODULE: Screen Reading Answers (Windows)
; DESCRIPTION:
; From the screenshot sent to the answers offered: the exact image request, the
; transcription, one answer request after the other, and the candidates shown as
; they come. The late, empty, failed and withdrawn answer is played at each step,
; and what the user sees or is told is checked. No request leaves.
;
; ROOT CAUSE ENCODED:
; The answers arrive seconds after the screenshot, in a window the user may have
; left. A stale one shown, or a failure kept quiet, is worse than no answer.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Body(Flow, Calls, Lines, Fx) on a flow whose image was just sent.
_LVAN_Run(Body, Changes*) {
	_LVCP_Run((Calls, Lines, Fx) => Body.Call(_LVCP_Flow(Changes*), Calls, Lines, Fx))
}

; The candidates of each paint, as text.
_LVAN_Painted() {
	global _Stub_LlmTooltipCalls
	Text := ""
	for Paint in _Stub_LlmTooltipCalls {
		Slots := ""
		for Slot in Paint.slots
			Slots .= (A_Index == 1 ? "" : "+") . Slot
		Text .= (A_Index == 1 ? "" : " | ") . Slots . (Paint.is_final ? " (final)" : "")
	}
	return Text
}

; Moves the driver to a newer reading.
_LVAN_Newer() {
	global _LLM_Vision_Generation
	_LLM_Vision_Generation += 1
}





; ====================================
; ====================================
; ======= 2/ The image request =======
; ====================================
; ====================================

_LVAN_ImageRequest() {
	_LVAN_Run(Body, "target", Map("format", "ollama"), "backend", "local", "model", "qwen2.5vl:3b")
	Body(Flow, Calls, Lines, Fx) {
		global _LLM_Engine
		_LVRQ_ArmEngine()
		_LVCP_Write(Flow["path"], "ABC")
		_LLM_Vision_OnCaptured(Flow, true, "saved")
		_LVRQ_AssertEngine(true, "the reading the user asked for")
		Payload := JsonParse(Fx.Ollama[1]["body"])
		AssertEqual("qwen2.5vl:3b", Payload["model"], "the reading's model")
		AssertEqual(LLM_Vision_Config()["read_prompt"], Payload["messages"][1]["content"], "the reading prompt")
		AssertEqual("Transcribe this screenshot.", Payload["messages"][2]["content"])
		AssertEqual("QUJD", Payload["messages"][2]["images"][1], "the image")
		AssertEqual(1200, Payload["options"]["num_predict"], "within the reading budget")
		AssertEqual(ObjPtr(Flow["requester_current"]), ObjPtr(Fx.Ollama[1]["requester_current"]))
	}
}
Test("screen answers: the image request holds the prompt, the image and its budget", _LVAN_ImageRequest)

_LVAN_ImageSizeIsLogged() {
	_LVAN_Run(Body, "target", _LLM_Vision_TryResolveTarget("local", "m"), "backend", "local")
	Body(Flow, Calls, Lines, Fx) {
		Filler := "0123456789ABCDEF"
		loop 10
			Filler .= Filler
		_LVCP_Write(Flow["path"], StrReplace(Format("{:38}", ""), " ", Filler))
		_LLM_Vision_OnCaptured(Flow, true, "saved")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", ": 608 KB of image sent to 'local'."), "38 times 16 KB")
		AssertEqual(1, Fx.Ollama.Length)
	}
}
Test("screen answers: the size of the image is logged in kilobytes", _LVAN_ImageSizeIsLogged)

_LVAN_NewerWhileTheRequestIsWritten() {
	_LVAN_Run(Body, "target", Map("format", "ollama"))
	Body(Flow, Calls, Lines, Fx) {
		_LVCP_Write(Flow["path"], "ABC")
		_AAG_WithFn(LLM_OllamaThink, (Self, Model) => (_LVAN_Newer(), "false"), () =>
			_LLM_Vision_OnCaptured(Flow, true, "saved"))
		AssertEqual(0, Fx.Ollama.Length, "the image of the older reading stays here")
		AssertEqual("", FileExist(Flow["path"]))
	}
}
Test("screen answers: a newer reading keeps the older image from leaving", _LVAN_NewerWhileTheRequestIsWritten)





; ====================================
; ====================================
; ======= 3/ The transcription =======
; ====================================
; ====================================

_LVAN_Transcription() {
	_LVAN_Run(Body)
	Body(Flow, Calls, Lines, Fx) {
		global _LLM_Engine
		_LLM_Engine["language"] := "nl"
		_LLM_Vision_OnRead(Flow, "SCREEN: See you at 2 pm?")
		AssertEqual(1, Calls.Length, "the first answer is asked")
		AssertEqual("SCREEN:`nSee you at 2 pm?", Calls[1]["ctx"], "about the transcription")
		AssertEqual(600, Calls[1]["max_tokens"], "within the answer budget")
		AssertEqual(ObjPtr(Flow["requester_current"]), ObjPtr(Calls[1]["requester_current"]))
		Calls[1]["on_success"].Call("ANSWER: Yes")
		AssertContains(Calls[2]["system"], "into nl;", "in the interface language")
	}
}
Test("screen answers: the answers are asked about the transcription", _LVAN_Transcription)

_LVAN_TranscriptionRefusals() {
	for Row in [["no tag here", 11], [12, 0], ["SCREEN:   ", 10]]
		_LVAN_Run(Body.Bind(Row))
	Body(Row, Flow, Calls, Lines, Fx) {
		_LLM_Vision_OnRead(Flow, Row[1])
		AssertEqual(0, Calls.Length, "case " . Row[2] . ": no answer is asked")
		AssertEqual(t("llm.vision.read_failed"), _LPP_PendingNotice(), "case " . Row[2] . ": the user is told")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", " the vision answer holds no transcription (" . Row[2] . " character(s))."))
	}
}
Test("screen answers: an answer without a transcription is told", _LVAN_TranscriptionRefusals)

_LVAN_LateTranscription() {
	_LVAN_Run(Body)
	Body(Flow, Calls, Lines, Fx) {
		_LVCP_Paused(() => _LLM_Vision_OnRead(Flow, "SCREEN: hello"))
		AssertEqual(0, Calls.Length, "a paused driver asks nothing")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", " dropped: the driver is paused."))
		_LVAN_Newer()
		_LLM_Vision_OnRead(Flow, "SCREEN: hello")
		_LLM_Vision_OnRead(Flow, "nothing")
		_LLM_Vision_OnReadFail(Flow, Map("reason", "timeout"))
		AssertEqual(0, Calls.Length, "nor does an older reading")
		AssertEqual("", _LPP_PendingNotice(), "which tells nothing either")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", ": transcription ignored, a newer reading superseded it."),
			"logged once, its repeat merged")
		AssertEqual(0, _LPP_LinesWith(Lines, "WARNING", "failed"), "and its failure is not logged as one")
	}
}
Test("screen answers: a late transcription asks nothing", _LVAN_LateTranscription)

_LVAN_ReadFailure() {
	_LVAN_Run(Body)
	Body(Flow, Calls, Lines, Fx) {
		_LLM_Vision_OnReadFail(Flow, Map("reason", "timeout"))
		AssertEqual(t("llm.vision.read_failed"), _LPP_PendingNotice(), "the user is told")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", ": the vision request to 'openai' failed (timeout)."))
		AssertEqual(0, Calls.Length)
	}
}
Test("screen answers: a failed reading is told with its reason in the log", _LVAN_ReadFailure)

_LVAN_MissingLocalModel() {
	global LLM_OLLAMA_BASE_URL
	for Step in ["read", "answer"]
		_LVAN_Run(Body.Bind(Step), "backend", "local")
	Body(Step, Flow, Calls, Lines, Fx) {
		Missing := LLM_LocalModelFailure("qwen2.5:3b", LLM_OLLAMA_BASE_URL)
		Offers := _LATR_Record(LLM_LocalModelOffer, () =>
			Step == "read" ? _LLM_Vision_OnReadFail(Flow, Missing) : _LLM_Vision_OnAnswerFail(Flow, 1, Missing))
		AssertEqual(1, Offers.Length, Step . ": the model is offered")
		AssertEqual(ObjPtr(Missing), ObjPtr(Offers[1][1]))
		AssertEqual(false, Offers[1][2], Step . ": as an answer to the user's own request")
		AssertEqual(ObjPtr(Flow["requester_current"]), ObjPtr(Offers[1][3]))
		AssertEqual("", _LPP_PendingNotice(), Step . ": instead of the failure notice")
		AssertEqual(0, Calls.Length, Step . ": and nothing more is asked")
		Offers := _LATR_Record(LLM_LocalModelOffer, () =>
			Step == "read" ? _LLM_Vision_OnReadFail(Flow, Map("reason", "timeout"))
				: _LLM_Vision_OnAnswerFail(Flow, 1, Map("reason", "timeout")))
		AssertEqual(0, Offers.Length, Step . ": another failure offers no model")
	}
}
Test("screen answers: a missing local model is offered", _LVAN_MissingLocalModel)





; ==============================
; ==============================
; ======= 4/ The answers =======
; ==============================
; ==============================

_LVAN_ShownAsTheyCome() {
	_LVAN_Run(Body, "screen", "hello")
	Body(Flow, Calls, Lines, Fx) {
		global _Stub_LlmTooltipCalls
		_LLM_Vision_NextAnswer(Flow)
		Calls[1]["on_success"].Call("ANSWER: one")
		AssertEqual("one", _LVAN_Painted(), "the first answer is shown at once")
		Calls[2]["on_success"].Call("ANSWER: two")
		Calls[3]["on_success"].Call("ANSWER: three")
		AssertEqual("one | one+two | one+two+three (final)", _LVAN_Painted(), "each paint, the last one once")
		AssertEqual(3, Calls.Length)
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", ": 'translate' answer ready (3 character(s))."))
		AssertEqual(1, _LVS_LinesMentioning(Lines, ": 3 answer(s) offered."))
		for Paint in _Stub_LlmTooltipCalls {
			AssertEqual(1, Paint.active, "the first candidate is the selected one")
			AssertEqual(A_Index == 3, Paint.meta["is_final"], "paint " . A_Index)
			AssertEqual("vision_" . Flow["generation"], Paint.meta["offer_id"], "one offer for the whole reading")
			AssertEqual(ObjPtr(Flow["requester_current"]), ObjPtr(Paint.meta["render_guard"]))
		}
	}
}
Test("screen answers: the candidates are shown as they come", _LVAN_ShownAsTheyCome)

_LVAN_EmptyAndFailedAnswers() {
	_LVAN_Run(Body, "screen", "hello")
	Body(Flow, Calls, Lines, Fx) {
		_LLM_Vision_NextAnswer(Flow)
		Calls[1]["on_success"].Call("no tag")
		Calls[2]["on_success"].Call(12)
		AssertEqual("", _LVAN_Painted(), "an empty answer paints nothing")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", ": the 'reply' answer holds no text (6 character(s))."))
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", ": the 'translate' answer holds no text (0 character(s))."))
		Calls[3]["on_fail"].Call(Map("reason", "timeout"))
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", ": the 'explain' answer request failed (timeout)."))
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", ": no answer could be drafted."))
		AssertEqual("", _LVAN_Painted())
		AssertEqual(t("llm.vision.read_failed"), _LPP_PendingNotice(), "no answer at all is told")
	}
}
Test("screen answers: a reading without any answer is told", _LVAN_EmptyAndFailedAnswers)

_LVAN_OneAnswerIsEnough() {
	_LVAN_Run(Body, "screen", "hello")
	Body(Flow, Calls, Lines, Fx) {
		_LLM_Vision_NextAnswer(Flow)
		Calls[1]["on_fail"].Call()
		Calls[2]["on_success"].Call("nothing")
		Calls[3]["on_success"].Call("ANSWER: alone")
		AssertEqual("alone (final)", _LVAN_Painted(), "the only answer is offered")
		AssertEqual("", _LPP_PendingNotice(), "and no failure is told")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", ": the 'reply' answer request failed (unknown)."))
	}
}
Test("screen answers: one answer is enough", _LVAN_OneAnswerIsEnough)

_LVAN_BackendGoneMidway() {
	_LVAN_Run(Body, "screen", "hello")
	Body(Flow, Calls, Lines, Fx) {
		global _LLM_Engine
		_LLM_Vision_NextAnswer(Flow)
		_LLM_Engine["api_entries"] := []
		Calls[1]["on_success"].Call("ANSWER: one")
		AssertEqual("one | one (final)", _LVAN_Painted(), "what came is kept")
		AssertEqual(1, Calls.Length, "no request goes without an entry")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", ": the API backend has no entry configured."))
	}
}
Test("screen answers: a backend removed midway keeps the answers that came", _LVAN_BackendGoneMidway)

_LVAN_LateAnswers() {
	_LVAN_Run(Body, "screen", "hello")
	Body(Flow, Calls, Lines, Fx) {
		_LLM_Vision_NextAnswer(Flow)
		_LVAN_Newer()
		Calls[1]["on_success"].Call("ANSWER: late")
		Calls[1]["on_fail"].Call(Map("reason", "timeout"))
		_LLM_Vision_NextAnswer(Flow)
		AssertEqual(1, Calls.Length, "an older reading asks nothing more")
		AssertEqual("", _LVAN_Painted(), "and paints nothing")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", ": answer ignored, a newer reading superseded it."))
		AssertEqual(0, _LPP_LinesWith(Lines, "WARNING", "answer request failed"))
		AssertEqual("", _LPP_PendingNotice())
	}
}
Test("screen answers: a late answer is dropped", _LVAN_LateAnswers)





; ================================================
; ================================================
; ======= 5/ The control an accept targets =======
; ================================================
; ================================================

_LVAN_FocusWhenFirstShown() {
	_LVAN_Run(Body, "answers", ["one"])
	Body(Flow, Calls, Lines, Fx) {
		global _LLM_Vision_SourceProbe, _Stub_LlmTooltipCalls
		Hwnd := 21, Probes := 0
		_LLM_Vision_SourceProbe := () => (Probes += 1, Map("hwnd", Hwnd, "control", 9))
		Named := []
		_AAG_WithFn(_LLM_Engine_AppNameForAcceptSource, (Self, Source) => (Named.Push(Source["hwnd"]), "editor.exe"), Both)
		AssertEqual(1, Probes, "the focus is read once")
		for Paint in _Stub_LlmTooltipCalls {
			AssertEqual(21, Paint.meta["accept_source"]["hwnd"], "paint " . A_Index . ": the window of the first one")
			AssertEqual("editor.exe", Paint.meta["app_name"], "paint " . A_Index . ": the application of that window")
			AssertEqual(21, Named[A_Index])
		}
		AssertEqual("one | one (final)", _LVAN_Painted())
		Both() {
			_LLM_Vision_Show(Flow, false)
			Hwnd := 22
			_LLM_Vision_Show(Flow, true)
		}
	}
}
Test("screen answers: an accept targets the control focused when the first answer was shown", _LVAN_FocusWhenFirstShown)

_LVAN_NativeFocus() {
	_LVAN_Run(Body, "answers", ["one"])
	Body(Flow, Calls, Lines, Fx) {
		global _LLM_Vision_SourceProbe, _Stub_LlmTooltipCalls
		_LLM_Vision_SourceProbe := 0
		_AAG_WithFn(_LLM_Engine_CaptureAcceptSource, (Self) => Map("hwnd", 0, "control", 77), () =>
			_LLM_Vision_Show(Flow, true))
		AssertEqual(77, _Stub_LlmTooltipCalls[1].meta["accept_source"]["control"], "the engine's own probe")
	}
}
Test("screen answers: the accept target comes from the engine's focus probe", _LVAN_NativeFocus)

_LVAN_NotShown() {
	_LVAN_Run(Body, "answers", ["one"])
	Body(Flow, Calls, Lines, Fx) {
		global _LLM_Vision_SourceProbe
		Probes := 0
		_LLM_Vision_SourceProbe := () => (Probes += 1, Map("hwnd", 7, "control", 9))
		_LVCP_Paused(() => _LLM_Vision_Show(Flow, true))
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", ": answers not shown, the driver is paused."))
		AssertEqual(0, Probes, "a paused driver does not look at the focus")
		_LLM_Vision_SourceProbe := () => (_LVAN_Newer(), Map("hwnd", 7, "control", 9))
		_LLM_Vision_Show(Flow, true)
		AssertEqual("", _LVAN_Painted(), "a reading superseded by the probe is not painted")
		_LLM_Vision_SourceProbe := () => (Probes += 1, Map("hwnd", 7, "control", 9))
		Flow["source"] := ""
		_LLM_Vision_Show(Flow, true)
		AssertEqual(0, Probes, "nor does an older reading look at the focus")
		AssertEqual("", _LVAN_Painted())
	}
}
Test("screen answers: a paused or superseded reading paints nothing", _LVAN_NotShown)

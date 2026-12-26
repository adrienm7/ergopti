; tests/unit/ai/ui_mutation/test_settings_predict.ahk

; ==============================================================================
; MODULE: AI Settings Manual Prediction Mutation Tests
; DESCRIPTION:
; Manual, prompt, live and test predictions of ai/ui/menu/settings.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0


; Runs Body(Fx) with the menu, the typed buffer, the engine and every outward
; call replaced by a recorder.
_SET_WithRequests(Body) {
	_SET_WithMenu(_Run)
	_Run(Menu_) {
		global _LLM_Engine, _LLM_Bridge_Buffer, _LLM_Menu_TestPredictionGeneration
		SavedEngine := _LLM_Engine
		SavedBuffer := _LLM_Bridge_Buffer
		SavedGeneration := _LLM_Menu_TestPredictionGeneration
		Fx := { Menu: Menu_, Notices: [], Events: [], Ready: true, Active: false, Stopped: true, Visible: false }
		try {
			_LLM_Engine := Map("request_id", 41)
			_LLM_Bridge_Buffer := "one two three"
			_SET_Stubs([_LLM_Menu_BackendIsReadyForUse, (*) => Fx.Ready,
				TooltipShow, (Self, Row, Duration) => Fx.Notices.Push({ Text: Row.Text, Row: Row.DurationSec, Duration: Duration }),
				NotifyPausedRefusal, (Self, What) => Fx.Events.Push("paused " . What),
				LLM_Menu_RequestBuild, (Self, Reason) => Fx.Events.Push("build " . Reason),
				LLM_Engine_CancelTimer, (*) => Fx.Events.Push("cancel"),
				LLM_Engine_FirePrediction, (Self, Context, Extra := unset, Override := unset) =>
					Fx.Events.Push({ Context: Context, Override: IsSet(Override) ? Override : 0 }),
				LLM_Engine_LiveIsActive, (*) => Fx.Active,
				LLM_Engine_LiveStart, (Self, Args*) => Fx.Events.Push(Args),
				LLM_Engine_LiveStop, (Self, Reason) => (Fx.Events.Push("stop " . Reason), Fx.Stopped),
				LLM_Tooltip_IsVisible, (*) => Fx.Visible,
				LLM_Tooltip_Hide, (*) => Fx.Events.Push("hide")],
				() => _SET_WithLog((Lines) => Body.Call(Fx, Lines)))
		} finally {
			_LLM_Engine := SavedEngine
			_LLM_Bridge_Buffer := SavedBuffer
			_LLM_Menu_TestPredictionGeneration := SavedGeneration
		}
	}
}

_SET_LastNotice(Fx) {
	return Fx.Notices[Fx.Notices.Length].Text
}

_SET_RefusalOrder() {
	for Vector in [[true, false, false, "", "paused"], [false, false, false, "", "disabled"],
		[false, true, false, "", "backend_not_ready"], [false, true, true, "", "empty_context"],
		[false, true, true, "a", ""]]
		AssertEqual(Vector[5], LLM_Menu_ManualPredictionRefusal(Vector[1], Vector[2], Vector[3], Vector[4]), Vector[5])
}
Test("settings predict: a pause outranks the switch, the backend and the context", _SET_RefusalOrder)

_SET_Refusals() {
	_SET_WithRequests(_Body)
	_Body(Fx, Lines) {
		global UI_HOTSTRING_TIMEOUT_SEC
		for Reason, Key in Map("disabled", "llm.manual_prediction.disabled",
			"backend_not_ready", "llm.manual_prediction.backend_not_ready",
			"empty_context", "llm.manual_prediction.empty_context") {
			Assert(t(Key) != Key)
			_LLM_Menu_ShowManualPredictionRefusal(Reason, 12)
			AssertEqual(t(Key), _SET_LastNotice(Fx))
			AssertEqual(1, _SET_Lines(Lines, "Manual prediction refused (" . Reason . "): backend 'ollama', 12 context"))
		}
		Last := Fx.Notices[3]
		AssertEqual(UI_HOTSTRING_TIMEOUT_SEC, Last.Duration)
		AssertEqual(UI_HOTSTRING_TIMEOUT_SEC, Last.Row)
		_LLM_Menu_ShowManualPredictionRefusal("paused", 0)
		AssertEqual(3, Fx.Notices.Length, "a pause paints no tooltip")
		AssertEqual("paused A manual prediction", Fx.Events[1])
	}
}
Test("settings predict: each refusal is logged and told", _SET_Refusals)

_SET_Trigger() {
	_SET_WithRequests(_Body)
	_Body(Fx, Lines) {
		global _LLM_Bridge_Buffer, _LLM_Engine
		Fired := []
		Fire := (Context) => Fired.Push(Context)
		Fx.Menu["ctx_chars"] := 5
		AssertEqual(true, LLM_Menu_TriggerPrediction(Fire))
		AssertEqual("three", Fired[1], "only the context window leaves")
		AssertEqual(41, _LLM_Engine["explicit_request_id"])
		AssertEqual(1, _SET_Lines(Lines, "Manual prediction requested (5 context character(s))."))
		AssertEqual(true, LLM_Menu_TriggerPrediction())
		AssertEqual("three", Fx.Events[1].Context, "the engine when no seam is given")
		_LLM_Engine := Map()
		AssertEqual(true, LLM_Menu_TriggerPrediction(Fire))
		AssertEqual(0, _LLM_Engine["explicit_request_id"])
		_LLM_Engine := Map("request_id", 41)
		_LLM_Bridge_Buffer := ""
		AssertEqual(false, LLM_Menu_TriggerPrediction(Fire))
		AssertEqual(t("llm.manual_prediction.empty_context"), _SET_LastNotice(Fx))
		_LLM_Bridge_Buffer := "abc"
		Fx.Ready := false
		AssertEqual(false, LLM_Menu_TriggerPrediction(Fire))
		AssertEqual(t("llm.manual_prediction.backend_not_ready"), _SET_LastNotice(Fx))
		Fx.Ready := true
		Fx.Menu["enabled"] := false
		AssertEqual(false, LLM_Menu_TriggerPrediction(Fire))
		AssertEqual(t("llm.manual_prediction.disabled"), _SET_LastNotice(Fx))
		Fx.Menu.Delete("enabled")
		AssertEqual(false, LLM_Menu_TriggerPrediction(Fire))
		Fx.Menu["enabled"] := true
		Suspend(true)
		AssertEqual(false, LLM_Menu_TriggerPrediction(Fire))
		Suspend(false)
		AssertEqual("paused A manual prediction", Fx.Events[Fx.Events.Length])
		AssertEqual(2, Fired.Length, "a refusal sends nothing")
		AssertFalse(_LLM_Engine.Has("explicit_request_id"), "and marks nothing")
	}
}
Test("settings predict: a manual request sends the context window or is refused", _SET_Trigger)

_SET_With() {
	_SET_WithRequests(_Body)
	_Body(Fx, Lines) {
		global _LLM_Bridge_Buffer, _LLM_Engine
		Fired := []
		Fire := (Context, Override) => Fired.Push({ Context: Context, Override: Override })
		Fx.Menu["ctx_chars"] := 5
		AssertEqual(true, LLM_Menu_TriggerPredictionWith("mine", 2, Fire))
		AssertEqual("three", Fired[1].Context)
		AssertEqual("mine", Fired[1].Override["profile_id"])
		AssertEqual(2, Fired[1].Override["num_predictions"])
		AssertFalse(Fired[1].Override.Has("translation_target"))
		AssertEqual(41, _LLM_Engine["explicit_request_id"])
		AssertEqual(1, _SET_Lines(Lines, "'mine' (2 prediction(s), 5 context character(s))"))
		_LLM_Engine.Delete("explicit_request_id")
		AssertEqual(true, LLM_Menu_TriggerPredictionWith("mine"))
		AssertEqual("cancel", Fx.Events[1], "the pending debounce is retired first")
		AssertEqual("three", Fx.Events[2].Context)
		AssertEqual("mine", Fx.Events[2].Override["profile_id"])
		AssertEqual(0, Fx.Events[2].Override["num_predictions"])
		AssertEqual(41, _LLM_Engine["explicit_request_id"])
		AssertEqual(1, _SET_Lines(Lines, "'mine' (3 prediction(s)"), "the menu's count")
		AssertEqual(false, LLM_Menu_TriggerPredictionWith("gone", 0, Fire))
		AssertEqual(t("llm.prompt_prediction.unknown_prompt"), _SET_LastNotice(Fx))
		AssertEqual(1, _SET_Lines(Lines, "the prompt 'gone' no longer exists"))
		_LLM_Bridge_Buffer := ""
		AssertEqual(false, LLM_Menu_TriggerPredictionWith("mine", 0, Fire))
		AssertEqual(t("llm.manual_prediction.empty_context"), _SET_LastNotice(Fx))
		AssertEqual(1, Fired.Length)
		_LLM_Bridge_Buffer := "abc"
		Fx.Menu["enabled"] := false
		AssertEqual(false, LLM_Menu_TriggerPredictionWith("mine", 0, Fire))
		AssertEqual(t("llm.manual_prediction.disabled"), _SET_LastNotice(Fx))
		Fx.Menu["enabled"] := true
		Fx.Ready := false
		AssertEqual(false, LLM_Menu_TriggerPredictionWith("mine", 0, Fire))
		AssertEqual(t("llm.manual_prediction.backend_not_ready"), _SET_LastNotice(Fx))
		Fx.Ready := true
		Suspend(true)
		AssertEqual(false, LLM_Menu_TriggerPredictionWith("mine", 0, Fire))
		Suspend(false)
		AssertEqual(1, Fired.Length)
	}
}
Test("settings predict: a prompt request carries its own prompt and count", _SET_With)

_SET_Translation() {
	_SET_WithRequests(_Body)
	_Body(Fx, Lines) {
		Fired := []
		Fire := (Context, Override) => Fired.Push(Override)
		Profile := Map("id", "translate", "label", "Deutsch", "system_single", "x", "batch", false)
		_SET_Stubs([LLM_Translate_PredictionProfile, (Self, Target) => Target == "de" ? Profile : 0], _Check)
		_Check() {
			AssertEqual(true, LLM_Menu_TriggerPredictionWith("translate", 0, Fire, "de"))
			AssertEqual("de", Fired[1]["translation_target"])
			AssertEqual(false, LLM_Menu_TriggerPredictionWith("mine", 0, Fire, "de"), "only the translate prompt translates")
			AssertEqual(false, LLM_Menu_TriggerPredictionWith("translate", 0, Fire, "xx"))
			AssertEqual(1, Fired.Length)
			AssertEqual(true, LLM_Menu_StartLiveMode("translate", 2, "de"))
			AssertEqual(StrReplace(t("llm.live.on"), "{1}", "Deutsch"), _SET_LastNotice(Fx))
			Started := Fx.Events[1]
			AssertEqual("translate", Started[1])
			AssertEqual(2, Started[2])
			AssertEqual("de", Started[3])
			AssertEqual(false, LLM_Menu_StartLiveMode("mine", 0, "de"))
			AssertEqual(false, LLM_Menu_StartLiveMode("translate", 0, "xx"))
			AssertEqual(2, Fx.Events.Length)
		}
	}
}
Test("settings predict: a translation target belongs to the translate prompt", _SET_Translation)

_SET_Rewrite() {
	_SET_WithRequests(_Body)
	_Body(Fx, Lines) {
		global _LLM_Bridge_Buffer
		Fired := []
		Fire := (Context, Override) => Fired.Push(Context)
		Fx.Menu["ctx_chars"] := 2
		_SET_Stubs([LLM_Rewrite_IsRewriteProfile, (*) => true], _Check)
		_Check() {
			global _LLM_Bridge_Buffer
			AssertEqual(true, LLM_Menu_TriggerPredictionWith("mine", 0, Fire))
			AssertEqual("one two three", Fired[1], "a rewrite receives the whole buffer")
			_LLM_Bridge_Buffer := "   "
			AssertEqual(false, LLM_Menu_TriggerPredictionWith("mine", 0, Fire), "no sentence to rewrite")
			AssertEqual(t("llm.manual_prediction.empty_context"), _SET_LastNotice(Fx))
			AssertEqual(1, Fired.Length)
		}
	}
}
Test("settings predict: a rewrite prompt reads the whole sentence", _SET_Rewrite)

_SET_Live() {
	_SET_WithRequests(_Body)
	_Body(Fx, Lines) {
		global _LLM_Bridge_Buffer
		AssertEqual(true, LLM_Menu_ToggleLiveMode("mine", 4))
		AssertEqual("mine", Fx.Events[1][1])
		AssertEqual(4, Fx.Events[1][2])
		AssertEqual("", Fx.Events[1][3])
		AssertEqual("build live_mode", Fx.Events[2])
		AssertEqual(StrReplace(t("llm.live.on"), "{1}", "Mine"), _SET_LastNotice(Fx))
		_LLM_Bridge_Buffer := ""
		AssertEqual(true, LLM_Menu_StartLiveMode("mine"), "live mode waits for typing")
		Fx.Ready := false
		AssertEqual(false, LLM_Menu_StartLiveMode("mine"))
		AssertEqual(t("llm.manual_prediction.backend_not_ready"), _SET_LastNotice(Fx))
		Fx.Ready := true
		Fx.Menu["enabled"] := false
		AssertEqual(false, LLM_Menu_StartLiveMode("mine"))
		AssertEqual(t("llm.manual_prediction.disabled"), _SET_LastNotice(Fx))
		Fx.Menu.Delete("enabled")
		AssertEqual(false, LLM_Menu_StartLiveMode("mine"))
		Fx.Menu["enabled"] := true
		Suspend(true)
		AssertEqual(false, LLM_Menu_StartLiveMode("mine"))
		Suspend(false)
		Count := Fx.Events.Length
		AssertEqual(false, LLM_Menu_StartLiveMode("gone"))
		AssertEqual(t("llm.prompt_prediction.unknown_prompt"), _SET_LastNotice(Fx))
		AssertEqual(Count, Fx.Events.Length, "a refusal starts nothing")
		AssertEqual(1, _SET_Lines(Lines, "Live mode refused: the prompt 'gone' no longer exists."))
	}
}
Test("settings predict: live mode starts with its prompt or is refused", _SET_Live)

_SET_LiveStop() {
	_SET_WithRequests(_Body)
	_Body(Fx, Lines) {
		Fx.Active := true
		AssertEqual(true, LLM_Menu_ToggleLiveMode("mine"), "an active live mode is turned off")
		AssertEqual("stop turned off by the user", Fx.Events[1])
		AssertEqual("build live_mode", Fx.Events[2], "a hidden tooltip is not hidden again")
		AssertEqual(2, Fx.Events.Length)
		AssertEqual(t("llm.live.off"), _SET_LastNotice(Fx))
		Fx.Visible := true
		AssertEqual(true, LLM_Menu_StopLiveMode())
		AssertEqual("hide", Fx.Events[4])
		Fx.Stopped := false
		Notices := Fx.Notices.Length
		AssertEqual(false, LLM_Menu_StopLiveMode())
		AssertEqual(Notices, Fx.Notices.Length)
		AssertEqual(6, Fx.Events.Length, "nothing but the stop request")
	}
}
Test("settings predict: stopping live mode dismisses it once", _SET_LiveStop)

_SET_TestPredictionFlow() {
	_SET_WithRequests(_Body)
	_Body(Fx, Lines) {
		global _LLM_Menu_TestPredictionGeneration, LLM_TEST_PREDICTION_EXCERPT_CHARS
		Sent := []
		Send := (Sample, OnSuccess, OnFail, Current) => Sent.Push({ Sample: Sample, Ok: OnSuccess, Fail: OnFail, Current: Current })
		_LLM_Menu_TestPredictionGeneration := 8
		AssertEqual(true, LLM_Menu_TestPrediction(Send))
		AssertEqual(9, _LLM_Menu_TestPredictionGeneration)
		AssertEqual(1, _SET_Lines(Lines, "Test prediction #9 sent"))
		AssertTrue(Sent[1].Current.Call())
		Suspend(true)
		AssertFalse(Sent[1].Current.Call())
		Suspend(false)
		Fx.Menu["enabled"] := false
		AssertFalse(Sent[1].Current.Call())
		Fx.Menu["enabled"] := true
		Full := ""
		Loop LLM_TEST_PREDICTION_EXCERPT_CHARS
			Full .= "y"
		Frozen := [0]
		_SET_Stubs([TickElapsed, (*) => 250, LLM_Menu_TestPredictionDuration, (Self, Ms) => "<" . Ms . ">"], _Answer)
		_Answer() {
			Sent[1].Ok.Call("`r`n`t " . Full . " ", "usage")
		}
		AssertEqual(StrReplace(StrReplace(t("llm.test_prediction.result"), "{2}", "<250>"), "{1}", Full),
			_SET_LastNotice(Fx), "an answer of exactly the excerpt length is not cut")
		AssertEqual(1, _SET_Lines(Lines, "Test prediction #9 answered (200 character(s), 250 ms)."))
		Sent[1].Fail.Call(Map("reason", "quota"))
		AssertEqual(t("llm.test_prediction.failed"), _SET_LastNotice(Fx))
		AssertEqual(1, _SET_Lines(Lines, "Test prediction #9 failed: quota."))
		Sent[1].Fail.Call()
		AssertEqual(1, _SET_Lines(Lines, "Test prediction #9 failed: unknown."))
		Sent[1].Ok.Call(17)
		AssertEqual(t("llm.test_prediction.empty"), _SET_LastNotice(Fx), "a non-text answer is empty")
		AssertEqual(true, LLM_Menu_TestPrediction(Send))
		Count := Fx.Notices.Length
		Sent[1].Fail.Call(Map("reason", "late"))
		Sent[1].Ok.Call("late")
		AssertEqual(Count, Fx.Notices.Length, "a superseded test says nothing")
		AssertEqual(0, _SET_Lines(Lines, "late"))
		AssertFalse(Sent[1].Current.Call())
		AssertTrue(Sent[2].Current.Call())
		AssertEqual(false, LLM_Menu_TestPrediction((*) => _SET_Throw()))
		AssertEqual(1, _SET_Lines(Lines, "failed: transport broke."))
	}
}
_SET_Throw() {
	throw Error("transport broke")
}
Test("settings predict: a test prediction shows only its newest answer", _SET_TestPredictionFlow)

_SET_TestPredictionTransport() {
	_SET_WithRequests(_Body)
	_Body(Fx, Lines) {
		global _LLM_Engine
		Fx.Menu["backend"] := "api"
		_LLM_Engine := Map("min_words", 4, "max_words", 20, "language", "fr")
		Posts := [], Sends := [], Entry := [Map("Id", "e")]
		Ok := (*) => 0, Fail := (*) => 1, Current := (*) => 2
		Port := { Post: (Self, Args*) => Posts.Push(Args) }
		_SET_Stubs([_LLM_Engine_GetActiveApiEntry, (*) => Entry[1],
			_LLM_Engine_Port, (Self, Name) => (AssertEqual("http", Name), Port),
			LLM_OllamaGenerate_Async, (Self, Args*) => Sends.Push(Args),
			LLM_ResolveOllamaTag, (Self, Model) => "tag:" . Model], _Check)
		_Check() {
			System := LLM_ResolveSystemPrompt(LLM_FindProfile("mine", Fx.Menu["user_profiles"]), 1, 4, 20, "fr")
			_LLM_Menu_TestPredictionSend("sample", Ok, Fail, Current)
			AssertEqual(1, Posts.Length)
			AssertEqual(0, Sends.Length)
			P := Posts[1]
			AssertTrue(P[1] == Entry[1])
			AssertEqual(System, P[2])
			AssertEqual("sample", P[3])
			AssertEqual(0.9, P[4])
			AssertTrue(P[5] == Ok)
			AssertTrue(P[6] == Fail)
			AssertEqual("", P[7] . P[8] . P[9])
			AssertEqual(0, P[10])
			AssertTrue(P[11] == Current)
			Entry[1] := ""
			Threw := ""
			try _LLM_Menu_TestPredictionSend("sample", Ok, Fail, Current)
			catch Error as Err
				Threw := Err.Message
			AssertEqual("no API entry is selected", Threw)
			AssertEqual(1, Posts.Length)
			Fx.Menu["backend"] := "ollama"
			_LLM_Menu_TestPredictionSend("sample", Ok, Fail, Current)
			L := Sends[1]
			AssertEqual("tag:local-a", L[1])
			AssertEqual(System, L[2])
			AssertEqual("sample", L[3])
			AssertEqual(0.9, L[4])
			AssertTrue(L[5] == Ok)
			AssertTrue(L[6] == Fail)
			AssertEqual("", L[7] . L[8])
			AssertEqual(false, L[9])
			AssertEqual("", L[10] . L[11])
			AssertTrue(L[12] == Current)
		}
	}
}
Test("settings predict: a test prediction sends the active prompt to the active backend", _SET_TestPredictionTransport)

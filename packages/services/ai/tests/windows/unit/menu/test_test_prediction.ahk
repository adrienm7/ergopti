; tests/unit/ai/menu/test_test_prediction.ahk

; ==============================================================================
; MODULE: AI Menu Test Prediction
; DESCRIPTION:
; The AI menu's "Test a prediction" runs one prediction on a sample context with
; the active backend and shows the result or why it could not run. No model is
; involved: the requests stop at the backend seams.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Fx, Lines, Sent) with the AI on, its API backend ready.
_LTP_Run(Body) {
	_LAG_Run(_LAG_Menu("action", "", ""), _LTN_Screen(""), Body)
}

_LTP_Refusals() {
	_LTP_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu
		Calls := []
		Send := (Args*) => Calls.Push(Args)
		_LLM_Menu["enabled"] := false
		AssertFalse(LLM_Menu_TestPrediction(Send), "the AI off refuses")
		AssertEqual(t("llm.manual_prediction.disabled"), _LPP_PendingNotice(), "and says why")
		_LLM_Menu["enabled"] := true
		_LLM_Menu["api_entry_id"] := "missing"
		AssertFalse(LLM_Menu_TestPrediction(Send), "a backend not ready refuses")
		AssertEqual(t("llm.manual_prediction.backend_not_ready"), _LPP_PendingNotice(), "and says why")
		_LLM_Menu["api_entry_id"] := "remote-a"
		Suspend(true)
		try AssertFalse(LLM_Menu_TestPrediction(Send), "a pause refuses")
		finally Suspend(false)
		AssertEqual(0, Calls.Length, "nothing was sent")
	}
}
Test("AI menu test prediction: a refusal says why and sends nothing (ai-test-prediction)", _LTP_Refusals)

_LTP_Result() {
	_LTP_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global LLM_TEST_PREDICTION_EXCERPT_CHARS, _LLM_Bridge_Buffer
		Calls := []
		Typed := _LLM_Bridge_Buffer
		AssertTrue(LLM_Menu_TestPrediction((Args*) => Calls.Push(Args)), "the request leaves")
		AssertEqual(t("llm.test_prediction.running"), _LPP_PendingNotice(), "at once visible")
		AssertEqual(1, Calls.Length, "one request")
		AssertEqual(t("llm.test_prediction.sample"), Calls[1][1], "on the sample, never on what was typed")
		AssertEqual(Typed, _LLM_Bridge_Buffer, "the typed context is untouched")
		Calls[1][2].Call("  mardi à 14 h`n", "usage")
		Prefix := SubStr(t("llm.test_prediction.result"), 1, InStr(t("llm.test_prediction.result"), "{") - 1)
		AssertEqual(1, InStr(_LPP_PendingNotice(), Prefix), "the result's own wording is shown")
		AssertContains(_LPP_PendingNotice(), "mardi à 14 h", "the trimmed answer is shown")
		AssertFalse(InStr(_LPP_PendingNotice(), "{"), "with no placeholder left")
		AssertFalse(InStr(_LPP_PendingNotice(), "  mardi"), "and trimmed")
		AssertEqual(0, Sent.Length, "nothing is typed")
		AssertEqual(0, _LVS_LinesMentioning(Lines, "mardi"), "and the answer is not logged")
		; A long answer is cut, a new test supersedes the old one's late answer.
		LLM_Menu_TestPrediction((Args*) => Calls.Push(Args))
		LLM_Menu_TestPrediction((Args*) => Calls.Push(Args))
		Before := _LPP_PendingNotice()
		Calls[2][2].Call("late")
		AssertEqual(Before, _LPP_PendingNotice(), "a superseded answer is dropped")
		Long := ""
		Loop LLM_TEST_PREDICTION_EXCERPT_CHARS + 5
			Long .= "x"
		Calls[3][2].Call(Long)
		AssertContains(_LPP_PendingNotice(), SubStr(Long, 1, LLM_TEST_PREDICTION_EXCERPT_CHARS) . "…", "cut with a mark")
	}
}
Test("AI menu test prediction: the answer is shown, cut, and only the newest one (ai-test-prediction)", _LTP_Result)

_LTP_Failure() {
	_LTP_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu
		Calls := []
		Send := (Args*) => Calls.Push(Args)
		; The backend's reason is English detail: it goes to the log, never into
		; the localized notice (i18n-raw-reason-2026-12-16).
		Failed := t("llm.test_prediction.failed")
		AssertFalse(InStr(Failed, "{1}"), "the failure sentence takes no reason")
		LLM_Menu_TestPrediction(Send)
		Calls[1][3].Call(Map("reason", "quota exceeded"))
		AssertEqual(Failed, _LPP_PendingNotice(), "the failure is told in the user's language")
		LLM_Menu_TestPrediction(Send)
		Calls[2][2].Call("   ")
		AssertEqual(t("llm.test_prediction.empty"), _LPP_PendingNotice(), "a blank answer is its own sentence")
		AssertFalse(LLM_Menu_TestPrediction((*) => _AAG_Throw()), "a refused dispatch reports")
		AssertEqual(Failed, _LPP_PendingNotice(), "a refused dispatch too")
		; The switch-off withdraws a test in flight.
		LLM_Menu_TestPrediction(Send)
		Before := _LPP_PendingNotice()
		_LLM_Menu["enabled"] := false
		Calls[3][2].Call("late")
		AssertEqual(Before, _LPP_PendingNotice(), "no result after the switch-off")
	}
}
Test("AI menu test prediction: a failure is told in the user's language, the switch-off withdraws it (ai-test-prediction)", _LTP_Failure)

; The active backend's own seams receive the request.
_LTP_ActiveBackend() {
	_LTP_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu, _LLM_Engine, LLM_Defaults
		LLM_Defaults_Load()
		_LLM_Engine["temperature"] := 0.1
		Remote := [], OnDevice := []
		SavedHttp := LLM_Engine_SetPort("http", _LPP_RecordingHttp((Args*) => Remote.Push(Args)))
		try {
			AssertTrue(LLM_Menu_TestPrediction())
			AssertEqual(1, Remote.Length, "the API backend's transport is asked")
			AssertEqual(LLM_Defaults["llm_test_prediction_temperature"] + 0.0, Remote[1][4], "at the test's own temperature")
			AssertEqual("remote-a", Remote[1][1]["Id"], "with the active entry")
			AssertEqual(t("llm.test_prediction.sample"), Remote[1][3], "on the sample")
			_LLM_Menu["backend"] := "ollama"
			_LLM_Menu["model"] := "local-a"
			_AAG_WithFn(LLM_OllamaGenerate_Async, (Self, Args*) => OnDevice.Push(Args), _SendLocal)
			AssertEqual(1, Remote.Length, "and the API one is not")
			AssertEqual(1, OnDevice.Length, "the local backend is asked")
			AssertEqual(LLM_Defaults["llm_test_prediction_temperature"] + 0.0, OnDevice[1][4], "at the test's own temperature")
			AssertEqual(t("llm.test_prediction.sample"), OnDevice[1][3], "on the sample")
		} finally LLM_Engine_SetPort("http", SavedHttp)
		_SendLocal() {
			; Only the local readiness differs: the seam stands in for its probe.
			_AAG_WithFn(_LLM_Menu_BackendIsReadyForUse, (*) => true, () => AssertTrue(LLM_Menu_TestPrediction()))
		}
	}
}
Test("AI menu test prediction: the request reaches the active backend (ai-test-prediction)", _LTP_ActiveBackend)

; The time is localized in both forms and never reads a raw placeholder.
_LTP_Duration() {
	Seconds(Whole, Tenth) => StrReplace(StrReplace(t("llm.test_prediction.duration_s"), "{1}", Whole), "{2}", Tenth)
	AssertEqual(StrReplace(t("llm.test_prediction.duration_ms"), "{1}", 0), LLM_Menu_TestPredictionDuration(0))
	AssertEqual(StrReplace(t("llm.test_prediction.duration_ms"), "{1}", 999), LLM_Menu_TestPredictionDuration(999))
	AssertEqual(Seconds(1, 0), LLM_Menu_TestPredictionDuration(1000))
	AssertEqual(Seconds(1, 9), LLM_Menu_TestPredictionDuration(1949))
	AssertEqual(Seconds(2, 0), LLM_Menu_TestPredictionDuration(1950))
	AssertEqual(Seconds(12, 3), LLM_Menu_TestPredictionDuration(12340))
}
Test("AI menu test prediction: the duration reads ms, then tenths of a second (ai-test-prediction)", _LTP_Duration)

_LTP_MenuRow() {
	Row := 0
	for _, Entry in _MR_GetMenuDef("llm_menu") {
		if (Entry is Map && _MR_Get(Entry, "id", "") == "llm_test_prediction")
			Row := Entry
	}
	AssertTrue(Row is Map, "the AI menu declares the row")
	AssertTrue(_MR_IsForAhk(Row), "on Windows")
	Assert(t("menu.llm.test_prediction") != "menu.llm.test_prediction", "with its text")
	Body := _DriverFuncBody("LLM_Menu_BuildSubmenu")
	Assert(Body != "", "the builder must exist")
	AssertContains(Body, 'Commands["llm_test_prediction"] := (*) => LLM_Menu_TestPrediction()', "wired to the action")
}
Test("AI menu test prediction: the menu declares and wires the row (ai-test-prediction)", _LTP_MenuRow)

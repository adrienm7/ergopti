; tests/unit/ai/ui_mutation/api_entries/test_apisurv_page.ahk

; ==============================================================================
; MODULE: API Entries Mutation Tests: the selector page's choices
; DESCRIPTION:
; A choice made on the model selector page switches the backend only when another
; one is active, a saved model is logged, and a stale row's action is logged as
; refused. The choices are saved on the private files of the source fixture.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Backend Switch ==========
; ====================================
; ====================================

; Runs Body(Recorder, Switched) with the backend switch and the log recorded.
; The API backend is reached first through the production switch, so that the
; private files and the menu agree on it.
_APISURV_WithBackend(Backend, Body) {
	_LSP_WithWorld(Wired)
	Wired(World) {
		global _LLM_Menu, _LLM_Engine
		SavedEngine := _LLM_Engine
		Recorder := AP2_World(), Switched := []
		try {
			if Backend == "api" {
				AssertTrue(_LLM_Menu_ApiPageSelect(_LLM_Menu["api_entries"][1]))
				TestTimerTurn()
			}
			AssertEqual(Backend, _LLM_Menu["backend"])
			Recorder.Stub(LLM_Menu_SetBackend, (Id) => (Switched.Push(Id), "switched"))
			Recorder.Stub(LoggerInfo, ObjBindMethod(Recorder, "Log", "INFO"))
			Body.Call(Recorder, Switched)
			TestTimerTurn()
		} finally {
			Recorder.UnstubAll()
			_LLM_Engine := SavedEngine
		}
	}
}

_APISURV_SavedModelLines(Recorder) {
	Count := 0
	for Line in Recorder.Lines
		Count += Line == "INFO API entry 'native-first' model set from the selector page: next-model."
	return Count
}

_APISURV_ModelKeepsBackend() {
	_APISURV_WithBackend("api", Body)
	Body(Recorder, Switched) {
		global _LLM_Menu
		AssertEqual(true, _LLM_Menu_SetApiEntryModel("native-first", "next-model"))
		AssertEqual(0, Switched.Length, "the API backend is already the active one")
		AssertEqual("next-model", _LLM_Menu["api_entries"][1]["Model"])
		AssertEqual(1, _APISURV_SavedModelLines(Recorder), "the saved model is logged")
	}
}
Test("apisurv page: a model chosen on the API backend leaves the backend alone", _APISURV_ModelKeepsBackend)

_APISURV_ModelSwitchesBackend() {
	_APISURV_WithBackend("ollama", Body)
	Body(Recorder, Switched) {
		AssertEqual("switched", _LLM_Menu_SetApiEntryModel("native-first", "next-model"), "the switch's answer comes back")
		AssertEqual(1, Switched.Length)
		AssertEqual("api", Switched[1])
		AssertEqual(1, _APISURV_SavedModelLines(Recorder))
	}
}
Test("apisurv page: a model chosen on another backend switches to the API one", _APISURV_ModelSwitchesBackend)

_APISURV_SelectKeepsBackend() {
	_APISURV_WithBackend("api", Body)
	Body(Recorder, Switched) {
		global _LLM_Menu
		AssertEqual(true, _LLM_Menu_ApiPageSelect(_LLM_Menu["api_entries"][1]))
		AssertEqual(0, Switched.Length, "the API backend is already the active one")
		AssertEqual("native-first", _LLM_Menu["api_entry_id"])
	}
}
Test("apisurv page: an entry chosen on the API backend leaves the backend alone", _APISURV_SelectKeepsBackend)

_APISURV_SelectSwitchesBackend() {
	_APISURV_WithBackend("ollama", Body)
	Body(Recorder, Switched) {
		global _LLM_Menu
		AssertEqual("switched", _LLM_Menu_ApiPageSelect(_LLM_Menu["api_entries"][1]))
		AssertEqual(1, Switched.Length)
		AssertEqual("api", Switched[1])
	}
}
Test("apisurv page: an entry chosen on another backend switches to the API one", _APISURV_SelectSwitchesBackend)





; =====================================
; =====================================
; ======= 2/ Stale Row Action =========
; =====================================
; =====================================

_APISURV_StaleActionLogged() {
	AP2_Run(Body)
	Body(World) {
		Calls := []
		AssertEqual(false, _LLM_Menu_ApiActiveEntryAction("gone", (*) => Calls.Push(1)))
		AssertEqual(0, Calls.Length)
		AP2_AssertList(["WARNING Refused an action on API entry 'gone': it is no longer active."], World.Lines, "the log")
	}
}
Test("apisurv page: a refused action of a stale row is logged", _APISURV_StaleActionLogged)

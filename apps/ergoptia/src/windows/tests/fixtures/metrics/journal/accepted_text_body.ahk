; tests/fixtures/metrics/journal/accepted_text_body.ahk

; ==============================================================================
; MODULE: Accepted Text Cases
; DESCRIPTION:
; The rows of an accepted suggestion, prepared before its text is typed and written
; only if nothing changed since; the keep-awake sessions; the counters shown.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk

Failure(Body) {
	try Body.Call()
	catch Any as Err
		return Type(Err) . " " . Err.Message
	return "no failure"
}

; What an accepted suggestion prepared: its rows without their time.
Shown(Token) {
	Text := ""
	for Row in Token["entries"] {
		for Key, Value in Row
			if Key != "timestamp"
				Text .= Key . "=" . (IsObject(Value) ? "[" . Value.Length . "]" : Value) . "|"
		Text .= " "
	}
	return RTrim(Text)
}

Descriptor(Pairs*) {
	Made := Map("source_hwnd", 7, "prediction", "héllo " . Chr(0x1F600))
	Made.Set(Pairs*)
	return Made
}

; Writes prepared rows as the text sender does.
Commit(Token) {
	Critical(40)
	try return KL_CommitPreparedLlmOutputJournal(Token)
	finally Critical("Off")
}





; ==========================
; ==========================
; ======= 1/ Prepare =======
; ==========================
; ==========================

Case_Prepared() {
	Token := KL_PrepareLlmOutputJournal(Descriptor("all_predictions", ["a", "b", "c"], "chosen_index", 2, "deletes", 3,
		"deleted_text", "old", "include_suggested", true))
	Same("app=editor.exe|count=3|title=Letter|type=llm_suggested| all_predictions=[3]|app=editor.exe|chosen_index=2|context="
		. KLWConst.LLM_ACCEPTED_METRICS_SOURCE . "|deleted_text=old|deletes=3|net_saved_chars=4|prediction=héllo " . Chr(0x1F600)
		. "|title=Letter|type=llm_accepted|", Shown(Token), "a face is one character")
	Same(Token["entries"][1]["timestamp"], Token["entries"][2]["timestamp"])
	Same(23, StrLen(Token["entries"][2]["timestamp"]))
	Same(5, Token["lifecycle_generation"])
	Same(0, Keystats._pending_entries.Length, "nothing is written yet")
	Token := KL_PrepareLlmOutputJournal(Descriptor())
	Same("all_predictions=[1]|app=editor.exe|chosen_index=1|context=" . KLWConst.LLM_ACCEPTED_METRICS_SOURCE
		. "|deleted_text=|deletes=0|net_saved_chars=7|prediction=héllo " . Chr(0x1F600) . "|title=Letter|type=llm_accepted|", Shown(Token))
	Same("héllo " . Chr(0x1F600), Token["entries"][1]["all_predictions"][1])
	Token := KL_PrepareLlmOutputJournal(Descriptor("all_predictions", "a", "chosen_index", "2", "deletes", "3"))
	Same("[1] 1 0", "[" . Token["entries"][1]["all_predictions"].Length . "] " . Token["entries"][1]["chosen_index"] . " "
		. Token["entries"][1]["deletes"], "what is no number is not used")
	Same(0, KL_PrepareLlmOutputJournal(Descriptor("deletes", -4))["entries"][1]["deletes"])
	Bare := Descriptor(), Bare.Delete("prediction")
	Same("", KL_PrepareLlmOutputJournal(Bare)["entries"][1]["prediction"], "a suggestion without a text has none")
	MetricsFocusCache.state.hwnd := 1
	Same(1, KL_PrepareLlmOutputJournal(Descriptor("source_hwnd", 1))["entries"].Length, "the smallest window number")
	MetricsFocusCache.state.hwnd := 7
	Shared := ["a"]
	Token := KL_PrepareLlmOutputJournal(Descriptor("all_predictions", Shared))
	Shared.Push("b")
	Same(1, Token["entries"][1]["all_predictions"].Length, "the caller's list may change later")
}

Case_NotPrepared() {
	Same("TypeError LLM output journal descriptor must be a Map.", Failure(() => KL_PrepareLlmOutputJournal(0)))
	for Pairs in [["source_hwnd", 0], ["source_hwnd", -1], ["source_hwnd", "7"], ["prediction", 5]]
		Same("ValueError LLM output journal requires a target HWND and string prediction.",
			Failure(KL_PrepareLlmOutputJournal.Bind(Descriptor(Pairs*))), "descriptor " . A_Index)
	Same("ValueError LLM output journal requires a target HWND and string prediction.", Failure(() => KL_PrepareLlmOutputJournal(Map())))
	Empty := (Label) => Same("", Shown(KL_PrepareLlmOutputJournal(Descriptor())), Label)
	Keystats.initialized := false, Empty("closed"), Keystats.initialized := true
	Keystats._shutting_down := true, Empty("closing"), Keystats._shutting_down := false
	Suspend(true)
	try Empty("paused")
	finally Suspend(false)
	Same("", Shown(KL_PrepareLlmOutputJournal(Descriptor("source_hwnd", 8))), "another window")
	MetricsFocusCache.state.hwnd := "7", Empty("a window of no number"), MetricsFocusCache.state.hwnd := 7
	MetricsFilters.disabled_apps := Map("editor.exe", true), Empty("a private window"), MetricsFilters.disabled_apps := Map()
	MetricsFocusCache.state.process_name := []
	Same(1, InStr(Failure(() => KL_PrepareLlmOutputJournal(Descriptor())), "Error LLM output privacy classification failed: "))
}

; The text typed before is written first; what changes meanwhile cancels the rest.
Case_AfterTheTyped() {
	Type_ := () => (Keystats.buffer_events := [["a", 100, Map()]], Keystats.buffer_text := "a")
	Type_()
	Same(1, KL_PrepareLlmOutputJournal(Descriptor())["entries"].Length)
	Same("typing 1", Keystats._pending_entries[1]["type"] . " " . Keystats._pending_entries.Length)
	Type_()
	Same(1, KL_PrepareLlmOutputJournal(Descriptor(), () => false)["entries"].Length)
	Same("a 1", Keystats.buffer_text . " " . Keystats._pending_entries.Length, "a revoked caller writes no typed text")
	Later := (Change, *) => (Change.Call(), true)
	Same("", Shown(KL_PrepareLlmOutputJournal(Descriptor(), Later.Bind(() => MetricsFocusCache.state := {hwnd: 8}))), "another window came")
	Focus("editor.exe", "Letter")
	Same("", Shown(KL_PrepareLlmOutputJournal(Descriptor(), Later.Bind(() => (MetricsFilters.disabled_apps := Map("editor.exe", true))))),
		"it became private")
	MetricsFilters.disabled_apps := Map(), Type_()
	; Another ordinary window, then a sign-in dialog, told by its class alone
	Other := () => (Focus("editor.exe", "Another letter"), MetricsFocusCache.state.hwnd := 8)
	SignIn := () => (MetricsFilters.system_auth := true, MetricsFocusCache.state.class := "Credential Dialog Xaml Host")
	for Change in [Other, SignIn] {
		_Child_Open("AfterTheTyped"), Type_()
		Same("", Shown(KL_PrepareLlmOutputJournal(Descriptor(), Later.Bind(Change))), "it came meanwhile " . A_Index)
		_Child_Open("AfterTheTyped"), Type_(), Change.Call()
		Same("", Shown(KL_PrepareLlmOutputJournal(Descriptor())), "it was there " . A_Index)
		Same("a 0", Keystats.buffer_text . " " . Keystats._pending_entries.Length, "and nothing was written for it")
	}
	_Child_Open("AfterTheTyped"), Type_()
	Broken := Later.Bind(() => (MetricsFocusCache.state := {valid: true, hwnd: 7, process_name: [], title: ""}))
	Same(1, InStr(Failure(() => KL_PrepareLlmOutputJournal(Descriptor(), Broken)), "Error LLM output privacy reclassification failed: "))
}





; ==========================
; ==========================
; ======= 2/ Written =======
; ==========================
; ==========================

Case_Written() {
	Token := KL_PrepareLlmOutputJournal(Descriptor("include_suggested", true))
	Same("Error LLM output journal commit requires a Critical transaction.", Failure(() => KL_CommitPreparedLlmOutputJournal(Token)))
	Same(true, Commit(Token))
	Same("llm_suggested 100 llm_accepted 101 102", Keystats._pending_entries[1]["type"] . " " . Keystats._pending_entries[1]["_event_id"]
		. " " . Keystats._pending_entries[2]["type"] . " " . Keystats._pending_entries[2]["_event_id"] . " " . Keystats.next_event_id)
	Same(false, Commit(0))
	for Nothing in [Map("entries", []), Map(), Map("entries", "text")]
		Same(true, Commit(Nothing), "nothing to write is done")
	Same(2, Keystats._pending_entries.Length)
}

Case_NotWritten() {
	Changes := Map("closed", () => (Keystats.initialized := false), "closing", () => (Keystats._shutting_down := true),
		"journal", () => (Keystats.lifecycle_generation += 1), "focus", () => (MetricsFocusCache.generation += 1),
		"applications", () => (MetricsFilters.disabled_apps := Map()), "browsing", () => (MetricsFilters.private_browsing := true),
		"field", () => (MetricsFilters.secure_field := true), "system", () => (MetricsFilters.system_auth := true),
		"password", () => (KLPasswordCache.generation += 1), "paused", () => Suspend(true))
	for Name, Change in Changes {
		_Child_Open("NotWritten")
		Token := KL_PrepareLlmOutputJournal(Descriptor())
		Change.Call()
		try Same("0 0", Commit(Token) . " " . Keystats._pending_entries.Length, Name)
		finally Suspend(false)
	}
	Token := KL_PrepareLlmOutputJournal(Descriptor())
	for Key in ["lifecycle_generation", "privacy"] {
		Part := Token.Clone(), Part.Delete(Key)
		Same(false, Commit(Part), Key)
	}
	for Key in Token["privacy"] {
		Part := Token.Clone(), Part["privacy"] := Token["privacy"].Clone(), Part["privacy"].Delete(Key)
		Same(false, Commit(Part), Key)
	}
	Same(true, Commit(Token))
	; One is a number a journal and a password check can have, not the sign of a missing one
	Keystats.lifecycle_generation := 1, KLPasswordCache.generation := 1
	Token := KL_PrepareLlmOutputJournal(Descriptor())
	Part := Token.Clone(), Part.Delete("lifecycle_generation")
	Same(false, Commit(Part))
	Token["privacy"].Delete("password_generation")
	Same(false, Commit(Token))
}





; =================================
; =================================
; ======= 3/ Other counters =======
; =================================
; =================================

Case_Awake() {
	for Bad in [-1, "5", 1.5]
		Same("ValueError A keep-awake session needs a non-negative integer duration.", Failure(KL_RecordAwakeSession.Bind(Bad)))
	Same(false, KL_RecordAwakeSession(5))
	Same(1, Logged("error Keystats System event delivery remains incomplete: owner-uninitialized."))
	Same(true, _KL_Watchers_SystemStart())
	Same(true, KL_RecordAwakeSession(0))
	Same(true, KL_RecordAwakeSession(5))
	Row := Keystats._pending_entries[-1]
	Same("system_event passive_period awake 5", Row["type"] . " " . Row["action"] . " " . Row["kind"] . " " . Row["duration_ms"])
	Written := Keystats._pending_entries.Length
	Suspend(true)
	try Same(true, KL_RecordAwakeSession(6), "a pause ends it: it waits for the resume")
	finally Suspend(false)
	Same(Written . " 0", Keystats._pending_entries.Length . " " . Logged("System event delivery"))
	Keystats.initialized := false
	Same(true, KL_RecordAwakeSession(7))
	KLWatch.system_events := {}
	Keystats.initialized := true
	Same(false, KL_RecordAwakeSession(7))
	Same(1, Logged("error Keystats System event delivery remains incomplete: record-exception."))
}

Case_Health() {
	Keystats.health_events_session := 3, Keystats.health_privacy_hits := 4
	Text(Snapshot) {
		Made := ""
		for Key, Value in Snapshot
			Made .= Key . "=" . Value . "|"
		return Made
	}
	Common := "enabled=1|events_session=3|privacy_hits=4|today_log=" . Keystats.today_log_path
	Same(Common . "|wpm=n/a|", Text(KL_HealthSnapshot()))
	Same(Common . "|wpm=61|", Text(KL_HealthSnapshot(() => Map("wpm", 61))))
	for Answer in [0, Map()]
		Same(Common . "|wpm=n/a|", Text(KL_HealthSnapshot(Said.Bind(Answer))))
	; The widget's own speed, unless the caller measures another.
	global WPMWidget_Calc := () => Map("wpm", 55)
	Same(Common . "|wpm=55|", Text(KL_HealthSnapshot()))
	Same(Common . "|wpm=61|", Text(KL_HealthSnapshot(() => Map("wpm", 61))))
	Keystats.initialized := false
	Critical(33)
	Same(0, KL_HealthSnapshot()["enabled"])
	KL_RecordPrivacyHit()
	Same("33 5", A_IsCritical . " " . Keystats.health_privacy_hits)
	Critical("Off")
}
Said(Value) => Value

Child_Main([Case_Prepared, Case_NotPrepared, Case_AfterTheTyped, Case_Written, Case_NotWritten, Case_Awake, Case_Health])
ExitApp(0)

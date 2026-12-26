; tests/unit/ai/ui_mutation/test_transactions_helpers.ahk

; ==============================================================================
; MODULE: Menu Transactions Mutation Tests: detached state helpers
; DESCRIPTION:
; Exercises the clone, the engine options projection, the candidate setters, the
; live publication, the ordinary post-commit tail and the stage observations.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Clone and Options =======
; ====================================
; ====================================

_TXM_DeepClone() {
	Source := Map("list", [Map("id", "a"), ["x", 2]], "text", "kept", "number", 7)
	Copy := LLM_Menu_DeepClone(Source)
	AssertTrue(Copy is Map)
	AssertEqual(3, Copy.Count)
	AssertFalse(Copy == Source, "the root must be a new Map")
	AssertEqual("kept", Copy["text"])
	AssertEqual(7, Copy["number"])
	AssertEqual(2, Copy["list"].Length)
	AssertFalse(Copy["list"] == Source["list"], "an Array must be a new Array")
	AssertFalse(Copy["list"][1] == Source["list"][1], "a Map in an Array must be a new Map")
	AssertFalse(Copy["list"][2] == Source["list"][2], "an Array in an Array must be a new Array")
	Copy["list"][1]["id"] := "changed"
	Copy["list"][2].Push("added")
	AssertEqual("a", Source["list"][1]["id"], "a nested edit must not reach the source")
	AssertEqual(2, Source["list"][2].Length)
	AssertEqual("x", Copy["list"][2][1], "array order must survive")
	AssertEqual(2, Copy["list"][2][2])
	Leaf := { kind: "leaf" }
	AssertTrue(LLM_Menu_DeepClone(Leaf) == Leaf, "any other object is a leaf")
}
Test("transactions helpers: a clone shares no nested Map or Array", _TXM_DeepClone)

_TXM_BuildOpts() {
	_TXM_WithSeams(_TXM_BuildOptsBody)
}
_TXM_BuildOptsBody(Seams, Lines) {
	global _LLM_Menu
	; Literal names on purpose: the engine reads these exact option keys.
	FromMenu := ["model", "profile_id", "user_profiles", "n_predictions", "min_words", "max_words",
		"debounce_ms", "min_request_interval_ms", "ctx_chars", "temperature", "instant_on_word_end",
		"after_hotstring", "while_hotstring_tooltip", "reset_on_nav", "disable_url_bars",
		"disable_password_fields", "disabled_apps", "show_info_bar", "streaming", "show_all_at_once",
		"pred_indent", "auto_raise_temp", "nav_modifiers", "val_modifiers", "backend", "ollama_port",
		"api_entries", "api_entry_id", "inline_autotype", "app_profile_overrides"]
	Saved := _LLM_Menu
	try {
		_LLM_Menu := Map()
		for Key in FromMenu
			_LLM_Menu[Key] := "value of " . Key
		Seams.Stub(I18nGetLocale, (*) => "xx")
		Opts := LLM_Menu_BuildOpts()
		AssertEqual(FromMenu.Length + 1, Opts.Count, "no option may be lost or invented")
		for Key in FromMenu
			AssertEqual("value of " . Key, Opts.Get(Key, "missing"), Key)
		AssertEqual("xx", Opts["language"])
	} finally _LLM_Menu := Saved
}
Test("transactions helpers: the engine options carry every menu value under its own key", _TXM_BuildOpts)

_TXM_WhileTooltip() {
	_TXM_WithSeams(_TXM_WhileTooltipBody)
}
_TXM_WhileTooltipBody(Seams, Lines) {
	global _LLM_Menu
	Rows := []
	Seams.Stub(ManifestDefaultFor, _TXM_Spy(Rows, "default", "from-manifest"))
	Saved := _LLM_Menu
	try {
		_LLM_Menu := Map("while_hotstring_tooltip", "both")
		AssertEqual("both", LLM_Menu_WhileHotstringTooltip())
		AssertEqual(0, Rows.Length, "a stored choice must not read the manifest")
		_LLM_Menu := Map()
		AssertEqual("from-manifest", LLM_Menu_WhileHotstringTooltip())
		AssertEqual("llm.trigger.while_hotstring_tooltip", Rows[1].args[1])
		_LLM_Menu := 0
		AssertEqual("from-manifest", LLM_Menu_WhileHotstringTooltip(), "a state that is no Map has no choice")
		_LLM_Menu := unset
		AssertEqual("from-manifest", LLM_Menu_WhileHotstringTooltip(), "an unset state has no choice")
	} finally _LLM_Menu := Saved
}
Test("transactions helpers: the hotstring tooltip choice falls back to the manifest", _TXM_WhileTooltip)





; ====================================
; ====================================
; ======= 2/ Candidate Setters =======
; ====================================
; ====================================

_TXM_CandidateSetters() {
	Candidate := Map()
	AssertEqual(1, _LLM_Menu_SetCandidateWhileHotstringTooltip("both", Candidate))
	AssertEqual("both", Candidate["while_hotstring_tooltip"], "an absent key must be created")
	AssertEqual(0, _LLM_Menu_SetCandidateWhileHotstringTooltip("both", 0))

	Candidate := Map("model", "old", 5, "integer key")
	AssertEqual(1, _LLM_Menu_SetCandidateValue(Candidate, "model", "new"))
	AssertEqual("new", Candidate["model"])
	AssertEqual(0, _LLM_Menu_SetCandidateValue(0, "model", "new"))
	AssertEqual(0, _LLM_Menu_SetCandidateValue(Candidate, 5, "new"), "a key must be a String")
	AssertEqual("integer key", Candidate[5])
	AssertEqual(0, _LLM_Menu_SetCandidateValue(Candidate, "absent", "new"))
	AssertFalse(Candidate.Has("absent"), "a refused key must not be created")

	Candidate := Map("enabled", 0, 5, 1)
	AssertEqual(1, _LLM_Menu_ToggleCandidateBool(Candidate, "enabled"))
	AssertEqual(1, Candidate["enabled"])
	AssertEqual(1, _LLM_Menu_ToggleCandidateBool(Candidate, "enabled"))
	AssertEqual(0, Candidate["enabled"])
	AssertEqual(0, _LLM_Menu_ToggleCandidateBool(0, "enabled"))
	AssertEqual(0, _LLM_Menu_ToggleCandidateBool(Candidate, 5))
	AssertEqual(1, Candidate[5])
	AssertEqual(0, _LLM_Menu_ToggleCandidateBool(Candidate, "absent"))
	AssertFalse(Candidate.Has("absent"))
}
Test("transactions helpers: candidate setters change only a known key of a Map", _TXM_CandidateSetters)

_TXM_AppPickerSelection() {
	_TXM_WithSeams(_TXM_AppPickerSelectionBody)
}
_TXM_AppPickerSelectionBody(Seams, Lines) {
	Rows := []
	Verdict := { value: 1 }
	Seams.Stub(AppPicker_ClaimReceipt, _TXM_Spy(Rows, "claim", (*) => Verdict.value))
	Selected := [Map("exe", "new.exe")]
	Old := ["old.exe"]
	Receipt := Map("owner", "llm")
	AssertEqual(0, _LLM_Menu_ApplyAppPickerSelection(0, Selected, Receipt))
	AssertEqual(0, _LLM_Menu_ApplyAppPickerSelection(Map("disabled_apps", Old), "new.exe", Receipt))
	AssertEqual(0, _LLM_Menu_ApplyAppPickerSelection(Map(), Selected, Receipt))
	AssertEqual(0, Rows.Length, "a malformed request must not consume the receipt")
	Candidate := Map("disabled_apps", Old)
	Verdict.value := 0
	AssertEqual(0, _LLM_Menu_ApplyAppPickerSelection(Candidate, Selected, Receipt))
	AssertTrue(Candidate["disabled_apps"] == Old, "a refused receipt must keep the selection")
	AssertTrue(Rows[1].args[1] == Receipt)
	AssertTrue(Rows[1].args[2] == Old, "the receipt is claimed against the candidate's selection")
	Verdict.value := 1
	AssertEqual(1, _LLM_Menu_ApplyAppPickerSelection(Candidate, Selected, Receipt))
	AssertEqual("new.exe", Candidate["disabled_apps"][1]["exe"])
	AssertFalse(Candidate["disabled_apps"][1] == Selected[1], "the selection must be detached")
}
Test("transactions helpers: a picked selection needs a valid request and its receipt", _TXM_AppPickerSelection)





; ===========================================
; ===========================================
; ======= 3/ Publication and Its Tail =======
; ===========================================
; ===========================================

; Publishes once from a given live and candidate selection ("" for no key).
_TXM_PublishOnce(LiveApps, CandidateApps, Advances, Name) {
	global Features, _LLM_Menu, _LLM_Menu_ApiPrivateAuthorityGeneration
	Seams := _TXM_Seams()
	Saved := [Features, _LLM_Menu, _LLM_Menu_ApiPrivateAuthorityGeneration]
	Rows := []
	NewFeatures := Map("llm", Map()), NewMenu := Map()
	if LiveApps is Array
		_LLM_Menu := Map("disabled_apps", LiveApps)
	else
		_LLM_Menu := Map()
	if CandidateApps is Array
		NewMenu["disabled_apps"] := CandidateApps
	ObservePublished(*) {
		AssertTrue(Features == NewFeatures, Name . ": Features must be live before the picker owner advances")
		AssertTrue(_LLM_Menu == NewMenu, Name . ": the menu must be live before the picker owner advances")
		return 1
	}
	try {
		Seams.Stub(AppPicker_AdvanceOwner, _TXM_Spy(Rows, "advance", ObservePublished))
		Seams.Stub(AiOffVariant_ScheduleRefresh, _TXM_Spy(Rows, "refresh"))
		Critical(37)
		Result := _LLM_Menu_PublishCandidate(NewFeatures, NewMenu)
		Restored := A_IsCritical
		Critical("Off")
		AssertEqual(1, Result, Name)
		AssertEqual(37, Restored, Name . ": the caller's Critical state must come back")
		AssertTrue(Features == NewFeatures, Name)
		AssertTrue(_LLM_Menu == NewMenu, Name)
		AssertEqual(Saved[3] + 1, _LLM_Menu_ApiPrivateAuthorityGeneration, Name . ": one new authority")
		AssertEqual(Advances ? "advance refresh" : "refresh", _TXM_Names(Rows), Name)
		AssertEqual(37, Rows[Rows.Length].critical, Name . ": the refresh runs after the critical section")
		if Advances {
			AssertEqual("llm:disabled_apps", Rows[1].args[1])
			AssertEqual(16, Rows[1].critical, Name . ": the swap must own Critical")
		}
	} finally {
		Critical("Off")
		Seams.Restore()
		Features := Saved[1], _LLM_Menu := Saved[2], _LLM_Menu_ApiPrivateAuthorityGeneration := Saved[3]
	}
}
_TXM_PublishCandidate() {
	_TXM_PublishOnce(["a.exe"], ["b.exe"], true, "a changed selection")
	_TXM_PublishOnce(["a.exe"], ["a.exe"], false, "the same selection")
	_TXM_PublishOnce(0, ["b.exe"], false, "no live selection")
	_TXM_PublishOnce(["a.exe"], 0, false, "no candidate selection")
}
Test("transactions helpers: publication swaps both states and advances only a changed picker", _TXM_PublishCandidate)

_TXM_PublishRefusesMalformed() {
	_TXM_WithSeams(_TXM_PublishRefusesMalformedBody)
}
_TXM_PublishRefusesMalformedBody(Seams, Lines) {
	global Features, _LLM_Menu, _LLM_Menu_ApiPrivateAuthorityGeneration
	Saved := [Features, _LLM_Menu, _LLM_Menu_ApiPrivateAuthorityGeneration]
	Rows := []
	Seams.Stub(AiOffVariant_ScheduleRefresh, _TXM_Spy(Rows, "refresh"))
	try {
		AssertEqual(0, _LLM_Menu_PublishCandidate(0, Map()))
		AssertEqual(0, _LLM_Menu_PublishCandidate(Map(), 0))
		AssertTrue(Features == Saved[1])
		AssertTrue(_LLM_Menu == Saved[2])
		AssertEqual(Saved[3], _LLM_Menu_ApiPrivateAuthorityGeneration)
		AssertEqual(0, Rows.Length)
	} finally
		Features := Saved[1], _LLM_Menu := Saved[2], _LLM_Menu_ApiPrivateAuthorityGeneration := Saved[3]
}
Test("transactions helpers: publication refuses a candidate that is no Map", _TXM_PublishRefusesMalformed)

_TXM_StandardTail() {
	_TXM_WithSeams(_TXM_StandardTailBody)
}
_TXM_StandardTailBody(Seams, Lines) {
	Rows := [], Opts := Map("model", "m"), Live := { active: 1 }
	Seams.Stub(LLM_Menu_BuildOpts, (*) => Opts)
	Seams.Stub(LLM_Engine_Init, _TXM_Spy(Rows, "init"))
	Seams.Stub(LLM_Menu_RequestBuild, _TXM_Spy(Rows, "build", 0))
	Seams.Stub(LLM_Engine_LiveStop, _TXM_Spy(Rows, "live-stop"))
	Seams.Stub(LLM_Engine_LiveIsActive, _TXM_Spy(Rows, "live-active", (*) => Live.active))
	AssertEqual(1, _LLM_Menu_ApplyStandardCommitted("ignored candidate"), "the tail does not depend on the repaint")
	AssertEqual("init build", _TXM_Names(Rows))
	AssertTrue(Rows[1].args[1] == Opts, "the engine must receive the menu projection")
	AssertEqual("standard_committed", Rows[2].args[1])
	Rows.Length := 0
	AssertEqual(0, _LLM_Menu_ApplyManualProfileCommitted("ignored candidate"))
	AssertEqual("live-stop live-active", _TXM_Names(Rows), "a live mode that stays on must stop the change")
	AssertEqual("the active profile was selected", Rows[1].args[1])
	Rows.Length := 0
	Live.active := 0
	AssertEqual(1, _LLM_Menu_ApplyManualProfileCommitted())
	AssertEqual("live-stop live-active init build", _TXM_Names(Rows))
}
Test("transactions helpers: the committed tail restarts the engine, then repaints", _TXM_StandardTail)





; ===============================
; ===============================
; ======= 4/ Observations =======
; ===============================
; ===============================

_TXM_Observations() {
	_TXM_WithSeams(_TXM_ObservationsBody)
}
_TXM_ObservationsBody(Seams, Lines) {
	Rows := []
	Seams.Stub(TickElapsed, _TXM_Spy(Rows, "elapsed", 77))
	Before := A_TickCount
	Started := _LLM_Menu_ObservationBegin("txm-stage")
	AssertTrue(Started >= Before && Started <= A_TickCount, "the stage must start now")
	AssertEqual(1, Lines.Length)
	AssertEqual("INFO|LLMObservation.txm-stage.enter|LLM stage entered.", Lines[1])
	Cases := [[1, "confirmed"], [0, "refused"], [2, "not-confirmed"], [-1, "not-confirmed"],
		[1.0, "not-confirmed"], ["1", "not-confirmed"], ["0", "not-confirmed"], [Map(), "not-confirmed"],
		["reentrant-refusal", "reentrant-refusal"], ["REENTRANT-REFUSAL", "not-confirmed"], ["", "not-confirmed"]]
	for Case_ in Cases {
		Lines.Length := 0
		_LLM_Menu_ObservationEnd("txm-stage", 4200 + A_Index, Case_[1])
		AssertEqual(1, Lines.Length)
		AssertEqual("INFO|LLMObservation.txm-stage.returned|LLM stage returned (status=" . Case_[2]
			. ", elapsed_ms=77).", Lines[1])
		AssertEqual(4200 + A_Index, Rows[A_Index].args[1], "the elapsed time starts at the stage's own tick")
	}
}
Test("transactions helpers: a stage reports its closed status and elapsed time", _TXM_Observations)

_TXM_ObservationSurvivesLogger() {
	Seams := _TXM_Seams()
	try {
		Seams.Stub(LoggerInfo, _TXM_Thrower("logger down"))
		AssertTrue(_LLM_Menu_ObservationBegin("txm-stage") > 0)
		AssertEqual("", _LLM_Menu_ObservationEnd("txm-stage", A_TickCount, 1))
	} finally Seams.Restore()
}
Test("transactions helpers: a failing logger never interrupts a stage", _TXM_ObservationSurvivesLogger)

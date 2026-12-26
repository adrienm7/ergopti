; tests/unit/ai/ui_mutation/test_api3_failure.ahk

; ==============================================================================
; MODULE: API Entries Mutation Tests: JSON Helpers and Test Failures
; DESCRIPTION:
; The JSON text helpers, and the owner that decides whether a finished API test
; may still tell its network failure and offer a retry.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ JSON Helpers =======
; ===============================
; ===============================

_API3_JoinSeparators() {
	AssertEqual("", _LLM_MenuJoin([], ","), "nothing joins to nothing")
	AssertEqual("a", _LLM_MenuJoin(["a"], ","), "one item takes no separator")
	AssertEqual("a, b, c", _LLM_MenuJoin(["a", "b", "c"], ", "), "a separator stands between items only")
	AssertEqual(",x,", _LLM_MenuJoin(["", "x", ""], ","), "empty items keep their place")
}
Test("api3 helpers: join puts the separator between items only", _API3_JoinSeparators)

_API3_EscapeContents() {
	AssertEqual('a\"b\\c\nd', _LLM_MenuApiJsonEscape('a"b\c`nd'), "the text is escaped without its own quotes")
	AssertEqual("plain", _LLM_MenuApiJsonEscape("plain"))
}
Test("api3 helpers: JSON contents are escaped without surrounding quotes", _API3_EscapeContents)





; =======================================
; =======================================
; ======= 2/ API Failure Currency =======
; =======================================
; =======================================

_API3_FailureEntry(Id := "tested") {
	return Map("Id", Id, "Name", "Entry", "Provider", "openai", "BaseUrl", "https://private.invalid/v1",
		"Token", "Secret", "Model", "model-a")
}

; Runs Body(Owner, Entry) with one entry whose finished test is still current.
_API3_WithFailure(Body) {
	global _LLM_Menu, _LLM_Menu_ApiFailureEpoch, _LLM_Menu_ApiPrivateAuthorityGeneration, _LLM_AuxGeneration
	Saved := [_LLM_Menu, _LLM_Menu_ApiFailureEpoch, _LLM_Menu_ApiPrivateAuthorityGeneration, _LLM_AuxGeneration]
	try {
		_LLM_Menu_ApiFailureEpoch := 7
		_LLM_Menu_ApiPrivateAuthorityGeneration := 11
		_LLM_AuxGeneration := 13
		Entry := _API3_FailureEntry()
		_LLM_Menu := Map("api_entries", [_API3_FailureEntry("other"), Entry], "api_entry_id", "other")
		Owner := Map("api_failure_epoch", 7, "api_failure_authority", 11, "backend_generation", 13,
			"endpoint_generation", 13, "lifecycle_generation", 13, "api_failure_snapshot", Entry.Clone())
		AssertEqual(true, _LLM_Menu_ApiFailureCurrent(Owner), "the fixture starts from a current failure")
		Body.Call(Owner, Entry)
	} finally {
		_LLM_Menu := Saved[1], _LLM_Menu_ApiFailureEpoch := Saved[2]
		_LLM_Menu_ApiPrivateAuthorityGeneration := Saved[3], _LLM_AuxGeneration := Saved[4]
	}
}

_API3_FailureStamp(Owner, Entry) {
	AssertEqual(false, _LLM_Menu_ApiFailureCurrent(0), "no owner is never current")
	for Field in ["api_failure_epoch", "api_failure_authority", "backend_generation", "endpoint_generation", "lifecycle_generation"] {
		Kept := Owner[Field]
		for Other in [Kept - 1, Kept + 1] {
			Owner[Field] := Other
			AssertEqual(false, _LLM_Menu_ApiFailureCurrent(Owner), Field . " of another test: " . Other)
		}
		Owner[Field] := Kept
		AssertEqual(true, _LLM_Menu_ApiFailureCurrent(Owner), Field . " restored")
	}
	Snapshot := Owner["api_failure_snapshot"]
	Owner["api_failure_snapshot"] := "text"
	AssertEqual(false, _LLM_Menu_ApiFailureCurrent(Owner), "a snapshot is a Map")
	Owner.Delete("api_failure_snapshot")
	AssertEqual(false, _LLM_Menu_ApiFailureCurrent(Owner), "an owner without snapshot is not current")
	Owner["api_failure_snapshot"] := Snapshot
	AssertEqual(true, _LLM_Menu_ApiFailureCurrent(Owner))
}
Test("api3 failure: every generation of the test must still be the live one",
	_API3_WithFailure.Bind(_API3_FailureStamp))

; A missing stamp never equals the live counter, wherever that counter stands.
_API3_FailureMissingStamp(Owner, Entry) {
	global _LLM_Menu_ApiFailureEpoch, _LLM_Menu_ApiPrivateAuthorityGeneration, _LLM_AuxGeneration
	for Live in [0, 1] {
		_LLM_Menu_ApiPrivateAuthorityGeneration := Live, _LLM_AuxGeneration := Live, _LLM_Menu_ApiFailureEpoch := 1
		for Field in ["api_failure_epoch", "api_failure_authority", "backend_generation", "endpoint_generation", "lifecycle_generation"] {
			Stamped := Owner.Clone()
			Stamped["api_failure_epoch"] := 1, Stamped["api_failure_authority"] := Live
			for Generation in ["backend_generation", "endpoint_generation", "lifecycle_generation"]
				Stamped[Generation] := Live
			AssertEqual(true, _LLM_Menu_ApiFailureCurrent(Stamped), "a complete stamp at " . Live)
			Stamped.Delete(Field)
			AssertEqual(false, _LLM_Menu_ApiFailureCurrent(Stamped), Field . " missing while the counter is " . Live)
		}
	}
}
Test("api3 failure: a missing stamp is never read as the live counter",
	_API3_WithFailure.Bind(_API3_FailureMissingStamp))

_API3_FailureEntryIdentity(Owner, Entry) {
	global _LLM_Menu
	for Field in ["Name", "Provider", "BaseUrl", "Token", "Model"] {
		Kept := Entry[Field]
		for Changed in [Kept . "x", StrUpper(Kept)] {
			Entry[Field] := Changed
			AssertEqual(false, _LLM_Menu_ApiFailureCurrent(Owner), Field . " edited to " . Changed)
		}
		Entry[Field] := Kept
	}
	AssertEqual(true, _LLM_Menu_ApiFailureCurrent(Owner), "the entry is back as it was tested")
	_LLM_Menu["api_entries"][1]["Token"] := "edited"
	AssertEqual(true, _LLM_Menu_ApiFailureCurrent(Owner), "another entry's edit does not matter")
	_LLM_Menu["api_entries"].Push(Entry.Clone())
	AssertEqual(false, _LLM_Menu_ApiFailureCurrent(Owner), "two entries of one id are ambiguous")
	_LLM_Menu["api_entries"].Pop()
	Entry["Id"] := "TESTED"
	AssertEqual(false, _LLM_Menu_ApiFailureCurrent(Owner), "an id of another case is another entry")
	Entry["Id"] := "tested"
	_LLM_Menu["api_entries"].Pop()
	AssertEqual(false, _LLM_Menu_ApiFailureCurrent(Owner), "a removed entry has no failure to tell")
	_LLM_Menu["api_entries"] := "none"
	AssertEqual(false, _LLM_Menu_ApiFailureCurrent(Owner), "a list that is no Array holds no entry")
	_LLM_Menu.Delete("api_entries")
	AssertEqual(false, _LLM_Menu_ApiFailureCurrent(Owner), "a menu without entries holds no entry")
	_LLM_Menu := 0
	AssertEqual(false, _LLM_Menu_ApiFailureCurrent(Owner), "a menu not loaded holds no entry")
}
Test("api3 failure: only the one unedited tested entry keeps its failure",
	_API3_WithFailure.Bind(_API3_FailureEntryIdentity))

; The test records an absent field as empty, so the entry still equals its record.
_API3_FailureAbsentFields(Owner, Entry) {
	Entry.Delete("Name")
	Owner["api_failure_snapshot"]["Name"] := ""
	AssertEqual(true, _LLM_Menu_ApiFailureCurrent(Owner), "an absent field equals its empty record")
	Entry.Delete("Id")
	AssertEqual(false, _LLM_Menu_ApiFailureCurrent(Owner), "an entry that lost its id is not the tested one")
	Owner["api_failure_snapshot"]["Id"] := ""
	AssertEqual(true, _LLM_Menu_ApiFailureCurrent(Owner), "an absent id equals its empty record")
}
Test("api3 failure: absent entry fields compare as empty",
	_API3_WithFailure.Bind(_API3_FailureAbsentFields))

_API3_FailurePaused(Owner, Entry) {
	Paused := A_IsSuspended
	try {
		Suspend(true)
		AssertEqual(false, _LLM_Menu_ApiFailureCurrent(Owner), "a pause holds back the failure")
		Suspend(false)
		AssertEqual(true, _LLM_Menu_ApiFailureCurrent(Owner), "the resume gives it back")
	} finally Suspend(Paused)
}
Test("api3 failure: a paused driver tells no failure", _API3_WithFailure.Bind(_API3_FailurePaused))





; =================================
; =================================
; ======= 3/ Failure Notice =======
; =================================
; =================================

_API3_PresentFailure(Seen, Report, Owner, CurrentFn, RetryFn, ClosedFn) {
	Seen["report"] := Report, Seen["owner"] := Owner, Seen["current"] := CurrentFn, Seen["retry"] := RetryFn
	return true
}

_API3_ShownFailure(State, Owner, Entry) {
	global LLM_REMOTE_TEST_REQUEST
	Seen := Map(), Present := _API3_PresentFailure.Bind(Seen)
	Notices := []
	Notify := (Ok, Detail) => Notices.Push([Ok, Detail["body"]])
	Report := _MTF_Report()
	AssertEqual(false, _LLM_Menu_ShowApiManagedFailure(Owner, "text", Notify, Present), "a failure without details is not shown")
	AssertEqual(false, _LLM_Menu_ShowApiManagedFailure(Owner, Map(), Notify, Present), "a failure that is not the network's is not shown")
	Owner["api_failure_epoch"] += 1
	AssertEqual(false, _LLM_Menu_ShowApiManagedFailure(Owner, Map("network_report", Report), Notify, Present), "a replaced test shows nothing")
	Owner["api_failure_epoch"] -= 1
	AssertEqual(0, Seen.Count, "nothing reached the presenter")
	AssertFalse(ManagedNetworkTerminalFailure.Owners.Has("api_test"), "nothing was published")

	AssertEqual(true, _LLM_Menu_ShowApiManagedFailure(Owner, Map("network_report", Report), Notify, Present))
	AssertEqual(Report["message_key"], Seen["report"]["message_key"], "the presenter receives the network's cause")
	AssertEqual("menu.llm.api_unreachable_title", Seen["owner"].TitleKey)
	AssertTrue(ManagedNetworkTerminalFailure.Owners["api_test"] == Seen["owner"], "the API test owns the shown failure")
	Entry["Model"] := "edited"
	AssertFalse(Seen["current"].Call(), "the shown failure follows the entry")
	Entry["Model"] := "model-a"
	AssertTrue(Seen["current"].Call())

	; The retry tests the entry that failed, not the active one: the active id
	; names none here, so a lost id would answer that no entry is selected.
	_LLM_Menu["api_entry_id"] := ""
	SavedRequest := LLM_REMOTE_TEST_REQUEST
	try {
		LLM_REMOTE_TEST_REQUEST := Map()
		Seen["retry"].Call()
	} finally LLM_REMOTE_TEST_REQUEST := SavedRequest
	AssertEqual(1, Notices.Length, "the retry reaches the test once, with its own notice")
	AssertEqual(false, Notices[1][1])
	AssertEqual(t("menu.llm.api_providers_unavailable"), Notices[1][2], "the failed entry was found again")
}
Test("api3 failure: a network cause is shown once and its retry tests the same entry",
	(*) => _MTF_Scope((State) => _API3_WithFailure(_API3_ShownFailure.Bind(State))))

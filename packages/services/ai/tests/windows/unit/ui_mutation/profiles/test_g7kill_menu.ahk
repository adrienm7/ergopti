; tests/unit/ai/ui_mutation/profiles/test_g7kill_menu.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: profile menu survivors
; DESCRIPTION:
; Refusals and edge values of the profile commands, codecs and configuration
; receipt that the first mutation pass left unobserved.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Menu and commands =======
; ====================================
; ====================================

_G7K_LabelOrdinal() {
	Seen := Map()
	AssertEqual("A", _LLM_Menu_UniqueMenuLabel(Seen, "A"))
	AssertEqual(1, Seen["A"], "the first use is recorded as one")
	AssertEqual("A #2", _LLM_Menu_UniqueMenuLabel(Seen, "A"))
	AssertEqual(2, Seen["A"])
}
Test("profiles g7kill: a menu label records how often it was used", _G7K_LabelOrdinal)

; WinGetProcessName throws when no window is active.
_G7K_NoActiveWindow() {
	_PRF_Stub(WinGetProcessName, (*) => _PRF_Raise("no active window"))
	Commits := []
	_PRF_Stub(LLM_Menu_CommitMutation, (Args*) => (Commits.Push(1), 1))
	AssertEqual(0, _LLM_Menu_AddOverrideForActiveApp(), "no window, no override")
	AssertEqual(0, Commits.Length)
}
Test("profiles g7kill: an override without an active window is refused", _PRF_With.Bind(_G7K_NoActiveWindow))

_G7K_AutoToggleOff() {
	Applied := []
	_PRF_Stub(LLM_Menu_AutoApplyProfileForModel, (State) => Applied.Push(State))
	Candidate := Map("auto_profile_for_model", true, "profile_id", "raw")
	AssertTrue(_LLM_Menu_ToggleAutoProfileCandidate(Candidate))
	AssertEqual(0, Applied.Length, "turning detection off applies nothing")
	AssertTrue(_LLM_Menu_ToggleAutoProfileCandidate(Candidate))
	AssertEqual(1, Applied.Length)
}
Test("profiles g7kill: only turning auto detection on applies a profile", _PRF_With.Bind(_G7K_AutoToggleOff))

_G7K_PortsMessage() {
	Raised := 0
	try _LLM_Menu_ProfilePorts(5)
	catch TypeError as Failure
		Raised := Failure
	AssertEqual("Profile dialogs require an optional native port Map.", Raised.Message)
}
Test("profiles g7kill: a bad dialog port names the contract", _G7K_PortsMessage)

_G7K_EditUnderCritical() {
	Opened := []
	_PRF_Stub(_PromptEdWeb_TryOpen, (Existing, Source := 0) => (Opened.Push(A_IsCritical), "opened"))
	Source := _PRF_Capture()
	Critical(37)
	try AssertEqual("opened", LLM_Menu_PromptEditProfile(Map("id", "u1"), 0, Source),
		"the edit runs outside Critical and returns its answer")
	finally Critical("Off")
	AssertEqual(1, Opened.Length)
	AssertEqual(0, Opened[1])
}
Test("profiles g7kill: an edit asked under Critical still opens the editor", _PRF_World.Bind(_G7K_EditUnderCritical))

_G7K_RemovalNotifyPort() {
	Commits := [], Told := [], Fallback := []
	_PRF_Stub(LLM_Menu_CommitMutation, (Context, Mutate, Apply, Writer, Notify, *) => (Commits.Push(Notify), 1))
	_PRF_Stub(NotifierSend, (Message, *) => Fallback.Push(Message))
	Answers := ["Cancel", "Yes"]
	Port := Map("confirm", (*) => Answers.RemoveAt(1), "notify", (Message, Options) => Told.Push(Message))
	LLM_Menu_OnUserProfileClick(Map("id", "u1", "label", "One"), Port)
	AssertEqual(1, Commits.Length)
	Commits[1].Call("refused", Map("title", "t", "level", "error"))
	AssertEqual(1, Told.Length, "the dialog's notice port hears a refused removal")
	AssertEqual("refused", Told[1])
	AssertEqual(0, Fallback.Length)
}
Test("profiles g7kill: a refused removal is told through the dialog's port", _PRF_World.Bind(_G7K_RemovalNotifyPort))

_G7K_DeleteRefusals() {
	State := Map("user_profiles", [Map("id", "5")], "profile_id", "5")
	AssertEqual(0, _LLM_Menu_DeleteProfileCandidate(State, 5), "a number is not a profile id")
	AssertEqual(1, State["user_profiles"].Length)
	AssertEqual(0, _LLM_Menu_DeleteProfileCandidate(0, "u1"), "a candidate that is no Map is refused, not read")
}
Test("profiles g7kill: removal refuses a non-string id and a non-Map state", _G7K_DeleteRefusals)

_G7K_EmptyRecommendation() {
	_PRF_Stub(LLM_RecommendProfileForModel, (Model) => "")
	State := Map("auto_profile_for_model", true, "model", "m", "profile_id", "basic")
	AssertEqual("basic", LLM_Menu_AutoApplyProfileForModel(State))
	AssertEqual("basic", State["profile_id"], "an empty recommendation changes nothing")
}
Test("profiles g7kill: an empty recommendation keeps the profile", _PRF_With.Bind(_G7K_EmptyRecommendation))





; =========================
; =========================
; ======= 2/ Codecs =======
; =========================
; =========================

_G7K_Codecs() {
	AssertEqual(0, _LLM_Menu_ProfileOverrideEnvelope([]), "a non-string payload")
	AssertEqual(0, _LLM_Menu_ProfileOverrideEnvelope("v2:" . CryptoBase64EncodeUtf8("[]")), "another version")
	Rows := _LLM_Menu_ProfileOverrideEnvelope("v1:" . CryptoBase64EncodeUtf8('[{"app":"é€","profile":"raw"}]'))
	AssertEqual("é€", Rows[1]["app"], "the envelope is read as UTF-8")
	AssertEqual(0, _LLM_Menu_DeserializeAppProfileOverrides([]), "a non-string stored map")
}
Test("profiles g7kill: the envelopes refuse other types and versions", _G7K_Codecs)

_G7K_DecodeFault() {
	_PRF_Stub(CryptoBase64Decode, (*) => _PRF_Raise("decoder failed"))
	AssertEqual(0, _LLM_Menu_DeserializeUserProfiles("v1:AAAA"), "profiles are refused, never accepted")
	AssertEqual(0, _LLM_Menu_DeserializeAppProfileOverrides("v1:AAAA"), "overrides are refused too")
}
Test("profiles g7kill: a failing decoder refuses both stored lists", _PRF_With.Bind(_G7K_DecodeFault))

_G7K_BothBroken() {
	AssertFalse(_LLM_Menu_ProfileProjectionValueMatches("llm.user_profiles", "bad", "bad", Map(), Map()),
		"two unreadable profile lists are not equal")
	AssertTrue(_LLM_Menu_ProfileProjectionValueMatches("llm.trigger.disabled_apps", ["code"], ["Code"], Map(), Map()),
		"the live list ignores case like the stored one")
}
Test("profiles g7kill: comparison rules on unreadable and mixed-case values", _G7K_BothBroken)

_G7K_DefaultEntryOwner() {
	_PRF_Stub(_LLM_Menu_DefaultApiEntryId, () => "neutral-entry")
	AssertEqual("neutral-entry", _LLM_Menu_ProfileProjectionDefault("llm.api_entry_id"))
}
Test("profiles g7kill: the absent API entry takes its owner's default", _PRF_With.Bind(_G7K_DefaultEntryOwner))





; =================================
; =================================
; ======= 3/ Source receipt =======
; =================================
; =================================

_G7K_CapturePath() {
	global ConfigurationFile
	Asked := []
	_PRF_Stub(ConfigFullStateCanPersist, () => (Asked.Push(1), true))
	Path := ConfigurationFile
	try {
		for Bad in ["", 7] {
			ConfigurationFile := Bad
			AssertEqual(0, _LLM_Menu_CaptureProfileSource())
		}
	} finally ConfigurationFile := Path
	AssertEqual(0, Asked.Length, "an unusable path is refused before anything is asked")
}
Test("profiles g7kill: capture rejects an unusable path at once", _PRF_World.Bind(_G7K_CapturePath))

_G7K_CaptureExistFault() {
	; The admission check reads the file system too, so it is answered first.
	_PRF_Stub(ConfigFullStateCanPersist, () => true)
	_PRF_Stub(FSStrictExists, (*) => _PRF_Raise("unreadable folder"))
	AssertEqual(0, _LLM_Menu_CaptureProfileSource())
}
Test("profiles g7kill: capture refuses when the file cannot be checked", _PRF_World.Bind(_G7K_CaptureExistFault))

_G7K_ClaimRefusals() {
	Source := _PRF_Capture()
	Foreign := Source.Clone(), Foreign["path"] := Source["path"] . "x"
	AssertEqual(0, _LLM_Menu_ProfileClaimSnapshot(Foreign), "a source for another file claims nothing")
	_PRF_Stub(_LLM_Menu_PersistedFieldGroups, () => _PRF_Raise("no groups"))
	Critical(29)
	try {
		AssertEqual(0, _LLM_Menu_ProfileClaimSnapshot(Source), "a failed snapshot is a refusal")
		AssertEqual(29, A_IsCritical)
	} finally Critical("Off")
}
Test("profiles g7kill: a claim refuses a foreign or unreadable source", _PRF_World.Bind(_G7K_ClaimRefusals))

_G7K_UnboundIsNotParsed() {
	Source := _PRF_Capture()
	Source.Delete("snapshot_ready")
	Parsed := []
	_PRF_Stub(ConfigTomlDecodeSnapshot, (*) => (Parsed.Push(1), _PRF_Raise("not expected")))
	AssertEqual(0, _LLM_Menu_ProfileSourceProjectionMatches(Source))
	AssertEqual(0, Parsed.Length, "an unbound receipt is refused before its content is read")
}
Test("profiles g7kill: an unbound receipt is never parsed", _PRF_World.Bind(_G7K_UnboundIsNotParsed))

_G7K_BlockedDefaultLeaf() {
	Source := _PRF_Capture()
	Lookup := _TOML_DocumentLookup
	_PRF_Stub(_TOML_DocumentLookup, (Document, Parts) =>
		Parts[Parts.Length] == "nav_modifiers" ? Map("blocked", true, "found", false)
			: (Func.Prototype.Call)(Lookup, Document, Parts))
	AssertEqual(0, _LLM_Menu_ProfileSourceProjectionMatches(Source),
		"a leaf the file cannot hold is not its default")
}
Test("profiles g7kill: a blocked leaf refuses the file", _PRF_World.Bind(_G7K_BlockedDefaultLeaf))

_G7K_WriterRefusals() {
	global ConfigurationFile
	Source := _PRF_Capture()
	Row := [{Section: "llm.profiles", Key: "num_predictions", Value: 7}]
	Original := FSConfigReadUtf8Exact(ConfigurationFile)
	Twin := ConfigurationFile . ".twin"
	FileCopy(ConfigurationFile, Twin)
	try {
		AssertEqual(0, _LLM_Menu_WriteProfileSource(Source, Twin, Row), "only the captured file is written")
		AssertEqual(Original, FSConfigReadUtf8Exact(Twin))
	} finally FileDelete(Twin)

	AssertTrue(TOML_ConfigBatchWrite(ConfigurationFile,
		[{Section: "llm.profiles", Key: "active", Value: "u2"}]))
	Edited := Source.Clone(), Edited["content"] := FSConfigReadUtf8Exact(ConfigurationFile)
	AssertEqual(0, _LLM_Menu_WriteProfileSource(Edited, ConfigurationFile, Row),
		"a file that no longer says what the menu says is not written")
	AssertEqual(Edited["content"], FSConfigReadUtf8Exact(ConfigurationFile))
}
Test("profiles g7kill: the writer refuses a twin path and a diverged file", _PRF_World.Bind(_G7K_WriterRefusals))

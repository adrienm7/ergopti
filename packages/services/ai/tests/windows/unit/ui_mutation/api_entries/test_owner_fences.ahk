; tests/unit/ai/ui_mutation/api_entries/test_owner_fences.ahk

; ==============================================================================
; MODULE: Private API Source Fences
; DESCRIPTION:
; What the private source of the API entries refuses, how it says so without the
; private text, and what it never asks once the answer is known.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Warnings =======
; ===========================
; ===========================

; The warnings Action wrote; Action must answer false.
_AOF_Warnings(Action, Why) {
	Warnings := []
	for Line in _APIENT_Lines(() => AssertEqual(false, Action.Call(), Why))
		if InStr(Line, "[WARNING]", true)
			Warnings.Push(Line)
	return Warnings
}

_AOF_WarnsOnce(Action, Text) {
	Lines := _AOF_Warnings(Action, Text)
	AssertEqual(1, Lines.Length, "one warning: " . Text)
	AssertTrue(InStr(Lines[1], Text, true) > 0, Lines[1])
	AssertFalse(InStr(Lines[1], "private-error-sentinel") > 0, "the private error text stays out of the log")
}

_AOF_Quiet(Action, Why) {
	AssertEqual(0, _AOF_Warnings(Action, Why).Length, Why . " is an answer, not a failure")
}

_AOF_Raise(*) => _LSP_RaisePrivateError()

_AOF_SourceWarnings(World) {
	Owner := World.Owner, Receipt := World.Capture()
	_AOF_Quiet(() => Owner.Current(LLM_Menu_ApiPrivateSourceReceipt()), "a receipt never issued")
	Owner.DefineProp("_ImagesCurrent", { Call: _AOF_Raise })
	_AOF_WarnsOnce(() => Owner.Capture(), "Private API source acquisition was refused.")
	_AOF_WarnsOnce(() => Owner.Current(Receipt), "Private API source revalidation was refused.")
}
Test("api fences: a source that cannot be read is refused with one warning", (*) => _LSP_WithWorld(_AOF_SourceWarnings))

_AOF_CandidateWarnings(World, Durable) {
	Owner := World.Owner, Capability := _API3_IssueCandidate(World, Durable)
	_AOF_WarnsOnce(() => Owner.CandidateAdmitted(Capability, _AOF_Raise), "Private durable API view admission was refused.")
	Records := _LLM_Menu_ApiPrivateSourceReceipts()
	Held := Records.Delete(ObjPtr(Durable["receipt"]))
	try _AOF_Quiet(() => Owner.CandidateCurrent(Capability), "a candidate without its source")
	finally Records[ObjPtr(Durable["receipt"])] := Held
	Owner.DefineProp("_ImagesCurrent", { Call: _AOF_Raise })
	_AOF_WarnsOnce(() => Owner.CandidateCurrent(Capability), "Private durable API candidate revalidation was refused.")
	_AOF_WarnsOnce(() => _API3_IssueCandidate(World, Durable), "Private durable API candidate validation was refused.")
}
Test("api fences: a candidate that cannot be read is refused with one warning",
	(*) => _LSP_WithWorld(_API3_WithDurable.Bind(_AOF_CandidateWarnings)))

; The hash of one new image cannot be computed.
_AOF_HashUnavailable(World, Durable) {
	for Missing in [1, 2] {
		Calls := Map("count", 0)
		Images := [Map("present", 1, "hash", CryptoSha256(Durable["config"])), Map("present", 1, "hash", CryptoSha256(Durable["api"]))]
		Images[Missing] := false
		ConfigTransitionExpectedOld.DefineProp("Call", { Call: (Self, Args*) => Images[Calls["count"] += 1] })
		try _AOF_Quiet(() => _API3_IssueCandidate(World, Durable), "no hash for image " . Missing)
		finally ConfigTransitionExpectedOld.DeleteProp("Call")
		AssertEqual(2, Calls["count"])
	}
}
Test("api fences: a new image without hash refuses the candidate",
	(*) => _LSP_WithWorld(_API3_WithDurable.Bind(_AOF_HashUnavailable)))





; =================================
; =================================
; ======= 2/ Changing State =======
; =================================
; =================================

; Answers true but at call number Refused of the fence Name.
_AOF_FenceFailsAt(Owner, Name, Refused) {
	Looks := Map("count", 0)
	Owner.DefineProp(Name, { Call: (This, Args*) => (Looks["count"] += 1) != Refused })
	return Looks
}

_AOF_EveryLookCounts(World) {
	Owner := World.Owner, Held := Owner._Held(World.Capture())
	Looks := _AOF_FenceFailsAt(Owner, "_NativeContextCurrent", 0)
	AssertEqual(true, Owner._ImagesCurrent(Held), "nothing changed")
	Total := Looks["count"]
	AssertTrue(Total > 2, "the state is looked at around each read")
	loop Total {
		_AOF_FenceFailsAt(Owner, "_NativeContextCurrent", A_Index)
		AssertEqual(false, Owner._ImagesCurrent(Held), "a change seen at look " . A_Index . " alone refuses the images")
	}
}
Test("api fences: a change seen at any look refuses the images", (*) => _LSP_WithWorld(_AOF_EveryLookCounts))

; The state is another one, and comes back while the new images are hashed.
_AOF_ChangeBeforeTheHashes(World, Durable) {
	global _LLM_Menu
	Menu := _LLM_Menu, Hashed := []
	_LLM_Menu := Menu.Clone()
	ConfigTransitionExpectedOld.DefineProp("Call", { Call: (Self, Present, Content, *) =>
		(_LLM_Menu := Menu, Hashed.Push(Content), Map("present", 1, "hash", CryptoSha256(Content))) })
	try AssertEqual(false, _API3_IssueCandidate(World, Durable), "a state that had changed has no candidate")
	finally {
		ConfigTransitionExpectedOld.DeleteProp("Call")
		_LLM_Menu := Menu
	}
	AssertEqual(0, Hashed.Length, "it is refused before the images are hashed")
}
Test("api fences: a state changed before the new images are hashed has no candidate",
	(*) => _LSP_WithWorld(_API3_WithDurable.Bind(_AOF_ChangeBeforeTheHashes)))

_AOF_UnreadableImage(World) {
	Owner := World.Owner, Held := Owner._Held(World.Capture())
	Owner.DefineProp("_Snapshot", { Call: (This, Path) => false })
	AssertEqual(false, Owner._ImagesCurrent(Held), "a file that cannot be read is an answer, not an error")
}
Test("api fences: an unreadable file refuses the images", (*) => _LSP_WithWorld(_AOF_UnreadableImage))

; The registry comparison takes about 25 ms: a tree that already refuses skips it.
_AOF_BrokenTreeSkipsTheRegistry(World) {
	global Features
	Owner := World.Owner, Held := Owner._Held(World.Capture()), Asked := []
	Owner.DefineProp("Admit", { Call: (This) => (Asked.Push(1), true) })
	AssertEqual(true, Owner._NativeCurrent(Held))
	AssertEqual(1, Asked.Length)
	Features["llm"]["models"]["selected"] := "another"
	AssertEqual(false, Owner._NativeCurrent(Held))
	AssertEqual(1, Asked.Length, "the answer was known without the registry")
}
Test("api fences: another selected backend refuses without comparing the registry",
	(*) => _LSP_WithWorld(_AOF_BrokenTreeSkipsTheRegistry))

_AOF_NoConfigurationPath(World) {
	global ConfigurationFile
	Owner := World.Owner, Path := ConfigurationFile, Reads := []
	Owner.DefineProp("Admit", { Call: (This) => true })
	Owner.DefineProp("_AdmitContextNonCritical", { Call: (This) => true })
	Owner.DefineProp("_Snapshot", { Call: (This, Wanted) => (Reads.Push(Wanted), false) })
	try {
		ConfigurationFile := ""
		AssertEqual(false, Owner.Capture())
	} finally ConfigurationFile := Path
	AssertEqual(0, Reads.Length, "without a path there is no file to read")
}
Test("api fences: an empty configuration path is refused before any read", (*) => _LSP_WithWorld(_AOF_NoConfigurationPath))

; The entry « 1 » is active, then the menu loses its active entry.
_AOF_ActiveEntryGone(World, Durable) {
	global _LLM_Menu
	Owner := World.Owner, Held := Owner._Held(Durable["receipt"])
	Candidate := _LLM_Menu_ApiPrivateSourceReceipts()[ObjPtr(Kept := _API3_IssueCandidate(World, Durable))]
	Held["active_id"] := "1", _LLM_Menu["api_entry_id"] := "1"
	Stamp := Owner._CaptureNativeClaim(Held, Candidate)
	AssertTrue(Stamp is Map)
	AssertEqual(true, Owner._NativeClaimCurrent(Stamp))
	AssertEqual(true, Owner._NativeContextCurrent(Held))
	_LLM_Menu.Delete("api_entry_id")
	AssertEqual(false, Owner._NativeClaimCurrent(Stamp), "no active entry is not the entry « 1 »")
	AssertEqual(false, Owner._NativeContextCurrent(Held), "no active entry is not the entry « 1 »")
}
Test("api fences: a menu that lost its active entry is another state",
	(*) => _LSP_WithWorld(_API3_WithDurable.Bind(_AOF_ActiveEntryGone)))

_AOF_ViewIsNotClaimedLate(World, Durable) {
	global Features, _LLM_Menu
	Owner := World.Owner, Capability := _API3_IssueCandidate(World, Durable), Phases := []
	Admission := (Phase, Held) => (Phases.Push(Phase),
		_LLM_Menu[ConfigLeaf.DISABLED_APPS] := _LLM_Menu[ConfigLeaf.DISABLED_APPS].Clone(), 1)
	AssertEqual(false, Owner.PublishCandidate(LLM_Menu_DeepClone(Features), LLM_Menu_DeepClone(_LLM_Menu), Capability, Admission))
	AssertEqual(1, Phases.Length, "a state that moved is not claimed")
	AssertEqual("committed", Phases[1])
}
Test("api fences: a state changed by the admission is never claimed",
	(*) => _LSP_WithWorld(_API3_WithDurable.Bind(_AOF_ViewIsNotClaimedLate)))


; The same lease now serves a later receipt of the same owner.
_AOF_CandidateOfAnEarlierSource(World) {
	global Features, _LLM_Menu, _PathsFile
	Owner := World.Owner, Earlier := World.Capture(), Later := World.Capture(), Asked := []
	Bundle := _ConfigWriteTerminalTryAcquire([World.ConfigPath, World.ApiPath, _PathsFile])
	AssertTrue(Bundle is Object)
	try {
		AssertEqual(true, Owner.BindBundle(Earlier, Bundle))
		Capability := Owner.CaptureCandidate(Earlier, Bundle, World.ConfigImage, World.ApiImage)
		AssertTrue(Capability is LLM_Menu_ApiPrivateCandidateReceipt)
		Owner.UnbindBundle(Bundle)
		AssertEqual(true, Owner.BindBundle(Later, Bundle))
		Owner.DefineProp("Admit", { Call: (This) => (Asked.Push(1), true) })
		AssertEqual(false, Owner.PublishCandidate(LLM_Menu_DeepClone(Features), LLM_Menu_DeepClone(_LLM_Menu),
			Capability, (*) => 1), "a candidate belongs to the source it was made from")
		AssertEqual(0, Asked.Length, "the answer was known without the registry")
	} finally {
		Owner.UnbindBundle(Bundle)
		_ConfigWriteTerminalRelease(Bundle)
	}
}
Test("api fences: a candidate of an earlier source is refused without comparing the registry",
	(*) => _LSP_WithWorld(_AOF_CandidateOfAnEarlierSource))





; ===================================
; ===================================
; ======= 3/ Written Settings =======
; ===================================
; ===================================

_AOF_Authority(World, Text, Entries, Active) {
	Held := World.Owner._Held(World.Receipt).Clone()
	Held["entries"] := Entries, Held["active_id"] := Active
	return World.Owner._ConfigAuthorityMatches(Map("content", _LSP_CurrentConfigSource(Text)), Held)
}

_AOF_WrittenActiveEntry(World) {
	World.Capture()
	Models := '[llm.models]`nselected = "ollama"`n'
	First := AP2_Entry("first"), Second := AP2_Entry("mutated")
	AssertEqual(true, _AOF_Authority(World, Models, [First, Second], "first"),
		"without a written choice the first entry is the active one")
	AssertEqual(true, _AOF_Authority(World, '[llm]`napi_entry_id = "mutated"`n' . Models, [First], "first"),
		"a written choice that names no entry leaves the first one active")
	AssertEqual(false, _AOF_Authority(World, '[llm]`napi_entry_id = "mutated"`n' . Models, [First, Second], "first"))
	AssertEqual(false, _AOF_Authority(World, '[llm]`nmodels = 5`n', [First], "first"), "models that are no table")
}
Test("api fences: the written active entry counts only when it exists", (*) => _LSP_WithWorld(_AOF_WrittenActiveEntry))





; =========================
; =========================
; ======= 4/ Saving =======
; =========================
; =========================

; The view asks for a second save while the first one is under way.
_AOF_SaveInsideSave(World) {
	Owner := World.Owner, Receipt := World.Capture(), Inner := []
	Admission := (Args*) => (Inner.Length ? 0
		: (Inner.Push("asked"), Inner[1] := Owner.Apply("lmstudio", World.Fields(), Receipt, (*) => 1, true)),
		World.Admission(Args*))
	Saved := Owner.Apply("lmstudio", World.Fields(), Receipt, Admission, true)
	AssertEqual(1, Inner.Length)
	AssertEqual(false, Inner[1], "a save never starts inside another one")
	AssertTrue(Saved is Map, "the first save ends well")
}
Test("api fences: a save asked during a save is refused", (*) => _LSP_WithWorld(_AOF_SaveInsideSave))

_AOF_SaveWithoutPausePort(World) {
	Receipt := World.Capture()
	World.Owner.Options.Delete("pause")
	AssertTrue(World.Owner.Apply("lmstudio", World.Fields(), Receipt, ObjBindMethod(World, "Admission"), true) is Map,
		"a save needs no pause port")
}
Test("api fences: a save without pause port goes through", (*) => _LSP_WithWorld(_AOF_SaveWithoutPausePort))

; The form asked for by a thread that cannot be interrupted.
_AOF_FormUnderCritical(Form) {
	Critical(17)
	try {
		AssertEqual(true, Form.Open())
		AssertEqual(17, A_IsCritical, "the caller finds its Critical back")
	} finally Critical("Off")
	AssertEqual(4, Form.Inputs.Length)
	for Level in Form.InputCritical
		AssertEqual(0, Level, "each question lets the keyboard work")
}
Test("api fences: the form of an uninterruptible caller stays interruptible",
	(*) => _APIENT_WithForm("openai", _AOF_FormUnderCritical))

; Editing an entry written by hand under any id starts from its own values.
_AOF_EditAnyId(Form) {
	global _LLM_Menu
	World := Form.World
	Content := StrReplace(World.ApiImage, "native-first", "mutated")
	AssertTrue(FSWriteDurable(World.ApiPath, Content))
	_LLM_Menu["api_entries"][1]["Id"] := "mutated"
	Form.CancelAt := 4
	AssertEqual(false, Form.Open("mutated"))
	AssertEqual("private-first-sentinel", Form.Inputs[3]["default"], "the key of the edited entry is proposed")
	AssertEqual("independent-first", Form.Inputs[4]["default"], "and so is its model")
}
Test("api fences: an entry of any id is edited from its own values",
	(*) => _APIENT_WithForm("lmstudio", _AOF_EditAnyId))

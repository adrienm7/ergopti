; tests/unit/ai/ui_mutation/test_api3_candidate.ahk

; ==============================================================================
; MODULE: API Entries Mutation Tests: Durable Candidate
; DESCRIPTION:
; The capability issued once both new files are on disk: which write lease and
; files it is bound to, which answers admit it, and each change that keeps it
; from replacing the loaded state.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Lease Binding =======
; ================================
; ================================

_API3_BindLease(World) {
	global _PathsFile
	Receipt := World.Capture(), Owner := World.Owner
	for Row in [[[World.ConfigPath], "the configuration only"], [[World.ApiPath], "the API entries only"]] {
		Bundle := _ConfigWriteTerminalTryAcquire(Row[1])
		try AssertEqual(false, Owner.BindBundle(Receipt, Bundle), "a lease over " . Row[2] . " is not enough")
		finally _ConfigWriteTerminalRelease(Bundle)
		AssertEqual(0, Owner.Bundle)
	}
	Bundle := _ConfigWriteTerminalTryAcquire([World.ConfigPath, World.ApiPath])
	try {
		AssertEqual(false, Owner.BindBundle(LLM_Menu_ApiPrivateSourceReceipt(), Bundle), "an unknown receipt binds nothing")
		for Wrong in [0, "text", {}]
			AssertEqual(false, Owner.BindBundle(Receipt, Wrong), "only the live lease is bound")
		AssertEqual(0, Owner.Bundle)
		AssertEqual(0, Owner.BoundReceipt)
		AssertEqual(true, Owner.BindBundle(Receipt, Bundle))
		AssertTrue(Owner.Bundle == Bundle)
		AssertTrue(Owner.BoundReceipt == Receipt)
		AssertEqual(false, Owner.BindBundle(Receipt, Bundle), "a bound owner is not bound twice")
		Owner.UnbindBundle({})
		AssertTrue(Owner.Bundle == Bundle && Owner.BoundReceipt == Receipt, "another lease's end changes nothing")
		Owner.UnbindBundle(Bundle)
		AssertEqual(0, Owner.Bundle)
		AssertEqual(0, Owner.BoundReceipt)
	} finally {
		Owner.UnbindBundle(Bundle)
		_ConfigWriteTerminalRelease(Bundle)
	}
	AssertEqual(false, Owner.BindBundle(Receipt, Bundle), "a released lease is not bound")
}
Test("api3 candidate: an owner binds one live lease over both files", (*) => _LSP_WithWorld(_API3_BindLease))





; ======================================
; ======================================
; ======= 2/ Issuing A Candidate =======
; ======================================
; ======================================

; Runs Body(World, Durable) with the lease bound and both new files on disk.
; Durable holds the receipt, the bundle and the new images.
_API3_WithDurable(Body, World) {
	global _PathsFile
	Receipt := World.Capture(), Owner := World.Owner
	Bundle := _ConfigWriteTerminalTryAcquire([World.ConfigPath, World.ApiPath, _PathsFile])
	AssertTrue(Bundle is Object)
	try {
		AssertEqual(true, Owner.BindBundle(Receipt, Bundle))
		Durable := Map("receipt", Receipt, "bundle", Bundle,
			"config", StrReplace(World.ConfigImage, 'selected = "ollama"', 'selected = "api"'),
			"api", StrReplace(World.ApiImage, "independent-active", "independent-next"))
		AssertTrue(FSWriteDurable(World.ConfigPath, Durable["config"]))
		AssertTrue(FSWriteDurable(World.ApiPath, Durable["api"]))
		Body.Call(World, Durable)
	} finally {
		Owner.UnbindBundle(Bundle)
		_ConfigWriteTerminalRelease(Bundle)
	}
}

_API3_IssueCandidate(World, Durable) {
	return World.Owner.CaptureCandidate(Durable["receipt"], Durable["bundle"], Durable["config"], Durable["api"])
}

_API3_CandidateIssue(World, Durable) {
	global _LLM_Menu
	Owner := World.Owner, Receipt := Durable["receipt"], Bundle := Durable["bundle"]
	Capability := _API3_IssueCandidate(World, Durable)
	AssertTrue(Capability is LLM_Menu_ApiPrivateCandidateReceipt)
	Record := _LLM_Menu_ApiPrivateSourceReceipts()[ObjPtr(Capability)]
	AssertEqual(5, Record.Count)
	AssertTrue(Record["owner"] == Owner && Record["source"] == Receipt && Record["bundle"] == Bundle)
	AssertEqual(1, Record["config"]["present"])
	AssertEqual(CryptoSha256(Durable["config"]), Record["config"]["hash"])
	AssertEqual(1, Record["api"]["present"])
	AssertEqual(CryptoSha256(Durable["api"]), Record["api"]["hash"])
	AssertEqual(false, Owner.Current(Receipt), "the old receipt does not cover the new files")

	Other := LLM_Menu_ApiPrivateSourceReceipt()
	Records := _LLM_Menu_ApiPrivateSourceReceipts()
	Records[ObjPtr(Other)] := Records[ObjPtr(Receipt)]
	AssertEqual(false, Owner.CaptureCandidate(Other, Bundle, Durable["config"], Durable["api"]), "only the bound receipt has a candidate")
	AssertEqual(false, Owner.CaptureCandidate(LLM_Menu_ApiPrivateSourceReceipt(), Bundle, Durable["config"], Durable["api"]))
	AssertEqual(false, Owner.CaptureCandidate(Receipt, {}, Durable["config"], Durable["api"]), "only the bound lease has a candidate")
	AssertEqual(false, Owner.CaptureCandidate(Receipt, Bundle, World.ConfigImage, Durable["api"]), "the configuration on disk is another")
	AssertEqual(false, Owner.CaptureCandidate(Receipt, Bundle, Durable["config"], World.ApiImage), "the API entries on disk are others")
	Entry := _LLM_Menu["api_entries"][1], Kept := Entry["Model"]
	Entry["Model"] := "edited"
	AssertEqual(false, _API3_IssueCandidate(World, Durable), "an entry edited in memory refuses the candidate")
	Entry["Model"] := Kept
	Owner.DefineProp("_ImagesCurrent", { Call: (This, Args*) => _LSP_RaisePrivateError() })
	AssertEqual(false, _API3_IssueCandidate(World, Durable), "an error while reading back refuses the candidate")
	Owner.DeleteProp("_ImagesCurrent")
	Checks := Map("count", 0)
	Owner.DefineProp("_NativeCurrent", { Call: (This, Args*) => (Checks["count"] += 1) == 1 })
	AssertEqual(false, _API3_IssueCandidate(World, Durable), "a state changed while the images are prepared refuses the candidate")
	Owner.DeleteProp("_NativeCurrent")
	AssertTrue(_API3_IssueCandidate(World, Durable) is LLM_Menu_ApiPrivateCandidateReceipt, "all is back")
}
Test("api3 candidate: issued for the bound receipt, lease and exact new files",
	(*) => _LSP_WithWorld(_API3_WithDurable.Bind(_API3_CandidateIssue)))

_API3_CandidateCurrency(World, Durable) {
	Owner := World.Owner, Receipt := Durable["receipt"], Bundle := Durable["bundle"]
	Capability := _API3_IssueCandidate(World, Durable)
	Records := _LLM_Menu_ApiPrivateSourceReceipts(), Record := Records[ObjPtr(Capability)]
	AssertEqual(true, Owner.CandidateCurrent(Capability))
	for Wrong in [0, "text", Receipt, LLM_Menu_ApiPrivateCandidateReceipt()]
		AssertEqual(false, Owner.CandidateCurrent(Wrong), "only an issued candidate is current")
	Masquerade := LLM_Menu_ApiPrivateSourceReceipt()
	Records[ObjPtr(Masquerade)] := Record
	AssertEqual(false, Owner.CandidateCurrent(Masquerade), "a source receipt is no candidate, whatever its record")
	for Field, Wrong in Map("owner", LLM_Menu_ApiPrivateSourceOwner(), "bundle", {}, "source", LLM_Menu_ApiPrivateSourceReceipt()) {
		Kept := Record[Field]
		Record[Field] := Wrong
		AssertEqual(false, Owner.CandidateCurrent(Capability), "a candidate of another " . Field)
		Record[Field] := Kept
	}
	Held := Records.Delete(ObjPtr(Receipt))
	AssertEqual(false, Owner.CandidateCurrent(Capability), "a candidate ends with its source record")
	Records[ObjPtr(Receipt)] := Held
	for Path, Content in Map(World.ConfigPath, Durable["config"], World.ApiPath, Durable["api"]) {
		AssertTrue(FSWriteDurable(Path, Content . "`n"))
		AssertEqual(false, Owner.CandidateCurrent(Capability), "a changed file retires the candidate")
		AssertTrue(FSWriteDurable(Path, Content))
	}
	Owner.DefineProp("_ImagesCurrent", { Call: (This, Args*) => _LSP_RaisePrivateError() })
	AssertEqual(false, Owner.CandidateCurrent(Capability), "an error while reading retires the candidate")
	Owner.DeleteProp("_ImagesCurrent")
	AssertEqual(true, Owner.CandidateCurrent(Capability))
	Owner.UnbindBundle(Bundle)
	AssertEqual(false, Owner.CandidateCurrent(Capability), "a candidate ends with its lease")
}
Test("api3 candidate: current only with its own lease, source and files",
	(*) => _LSP_WithWorld(_API3_WithDurable.Bind(_API3_CandidateCurrency)))

; An admission answering Committed, then Claimed; bound, because a closure does
; not keep the variable of a for loop.
_API3_AdmitWith(Committed, Claimed, Phase, Held) {
	return Phase == "claim" ? Claimed : Committed
}

_API3_CandidateAdmission(World, Durable) {
	Owner := World.Owner, Capability := _API3_IssueCandidate(World, Durable)
	Calls := []
	Admission := (Phase, Held) => (Calls.Push([Phase, Held]), 1)
	AssertEqual(true, Owner.CandidateAdmitted(Capability, Admission))
	AssertEqual(1, Calls.Length)
	AssertEqual("committed", Calls[1][1])
	AssertTrue(Calls[1][2] == Capability)
	AssertEqual(false, Owner.CandidateAdmitted(Capability, "text"), "an admission can be called")
	AssertEqual(false, Owner.CandidateAdmitted(LLM_Menu_ApiPrivateCandidateReceipt(), Admission))
	AssertEqual(1, Calls.Length, "a candidate that is not current is not asked about")
	for Answer in [0, 2, "1", 1.0, "", Map()]
		AssertEqual(false, Owner.CandidateAdmitted(Capability, _API3_AdmitWith.Bind(Answer, Answer)), "only 1 admits")
	AssertEqual(false, Owner.CandidateAdmitted(Capability, (Args*) => _LSP_RaisePrivateError()), "an error does not admit")
	AssertEqual(false, Owner.CandidateAdmitted(Capability, (Args*) => FSWriteDurable(World.ApiPath, World.ApiImage) ? 1 : 0),
		"a file changed by the answer refuses the candidate")
}
Test("api3 candidate: the view admits it with exactly 1, and the files still hold",
	(*) => _LSP_WithWorld(_API3_WithDurable.Bind(_API3_CandidateAdmission)))





; ==============================
; ==============================
; ======= 3/ Publication =======
; ==============================
; ==============================

_API3_PublishCandidate(World, Durable) {
	global Features, _LLM_Menu, _LLM_Menu_ApiPrivateAuthorityGeneration
	Owner := World.Owner, Capability := _API3_IssueCandidate(World, Durable)
	Records := _LLM_Menu_ApiPrivateSourceReceipts(), Record := Records[ObjPtr(Capability)]
	Tree := Features, Menu := _LLM_Menu, Authority := _LLM_Menu_ApiPrivateAuthorityGeneration
	NewTree := LLM_Menu_DeepClone(Tree), NewMenu := LLM_Menu_DeepClone(Menu)
	Calls := []
	Admission := (Phase, Held) => (Calls.Push([Phase, Held, A_IsCritical]), 1)
	Refuse := (Why, Answer) => (
		AssertEqual(false, Answer, Why),
		AssertTrue(Features == Tree && _LLM_Menu == Menu, Why . " keeps the loaded state"),
		AssertEqual(Authority, _LLM_Menu_ApiPrivateAuthorityGeneration, Why . " keeps the authority"))
	try {
		Refuse("features that are no Map", Owner.PublishCandidate("text", NewMenu, Capability, Admission))
		Refuse("a menu that is no Map", Owner.PublishCandidate(NewTree, "text", Capability, Admission))
		Refuse("a source receipt", Owner.PublishCandidate(NewTree, NewMenu, Durable["receipt"], Admission))
		Refuse("a candidate never issued", Owner.PublishCandidate(NewTree, NewMenu, LLM_Menu_ApiPrivateCandidateReceipt(), Admission))
		for Field, Wrong in Map("owner", LLM_Menu_ApiPrivateSourceOwner(), "bundle", {}, "source", LLM_Menu_ApiPrivateSourceReceipt()) {
			Kept := Record[Field]
			Record[Field] := Wrong
			Refuse("a candidate of another " . Field, Owner.PublishCandidate(NewTree, NewMenu, Capability, Admission))
			Record[Field] := Kept
		}
		Held := Records.Delete(ObjPtr(Durable["receipt"]))
		Refuse("a source without record", Owner.PublishCandidate(NewTree, NewMenu, Capability, Admission))
		Records[ObjPtr(Durable["receipt"])] := Held
		OtherApps := LLM_Menu_DeepClone(Menu)
		OtherApps[ConfigLeaf.DISABLED_APPS] := ["other.exe"]
		Refuse("other disabled applications", Owner.PublishCandidate(NewTree, OtherApps, Capability, Admission))
		AssertEqual(0, Calls.Length, "none of these asked the view")

		Refuse("a view that no longer holds", Owner.PublishCandidate(NewTree, NewMenu, Capability,
			(Phase, Held) => (Calls.Push([Phase, Held, A_IsCritical]), Phase == "claim" ? 1 : 0)))
		AssertEqual(1, Calls.Length, "a refused view is not claimed")
		for Answer in [0, 2, "1", 1.0, ""]
			Refuse("a claim that answers <" . Answer . ">", Owner.PublishCandidate(NewTree, NewMenu, Capability,
				_API3_AdmitWith.Bind(1, Answer)))
		Refuse("a claim that fails", Owner.PublishCandidate(NewTree, NewMenu, Capability,
			(Phase, Held) => Phase == "claim" ? _LSP_RaisePrivateError() : 1))
		Refuse("a state changed by the view", Owner.PublishCandidate(NewTree, NewMenu, Capability,
			(Phase, Held) => (Phase == "committed" ? _LLM_Menu["api_entries"] := _LLM_Menu["api_entries"].Clone() : 0, 1)))
		Refuse("a state changed by the claim", Owner.PublishCandidate(NewTree, NewMenu, Capability,
			(Phase, Held) => (Phase == "claim" ? _LLM_Menu["api_entries"] := _LLM_Menu["api_entries"].Clone() : 0, 1)))

		Calls := []
		AssertEqual(true, Owner.PublishCandidate(NewTree, NewMenu, Capability, Admission))
		AssertTrue(Features == NewTree, "the new features are live")
		AssertTrue(_LLM_Menu == NewMenu, "the new menu is live")
		AssertEqual(Authority + 1, _LLM_Menu_ApiPrivateAuthorityGeneration, "earlier views lose their authority")
		AssertEqual(2, Calls.Length)
		AssertEqual("committed", Calls[1][1])
		AssertEqual(0, Calls[1][3], "the view reads outside Critical")
		AssertEqual("claim", Calls[2][1])
		AssertTrue(Calls[2][2] == Capability)
		AssertTrue(Calls[2][3] > 0, "the claim shares the Critical of the swap")
		AssertEqual(0, A_IsCritical)
	} finally {
		Features := Tree, _LLM_Menu := Menu
		_LLM_Menu_ApiPrivateAuthorityGeneration := Authority
	}
}
Test("api3 candidate: publication swaps the state once, or not at all",
	(*) => _LSP_WithWorld(_API3_WithDurable.Bind(_API3_PublishCandidate)))

; A menu without a list of disabled applications counts as an empty one.
_API3_PublishWithoutApps(World, Durable) {
	global Features, _LLM_Menu
	_LLM_Menu.Delete(ConfigLeaf.DISABLED_APPS)
	Owner := World.Owner, Capability := _API3_IssueCandidate(World, Durable)
	Menu := LLM_Menu_DeepClone(_LLM_Menu)
	AssertEqual(true, Owner.PublishCandidate(LLM_Menu_DeepClone(Features), Menu, Capability, (Args*) => 1))
	AssertTrue(_LLM_Menu == Menu)
}
Test("api3 candidate: absent disabled applications publish as none",
	(*) => _LSP_WithWorld(_API3_WithDurable.Bind(_API3_PublishWithoutApps)))





; ==============================
; ==============================
; ======= 4/ Final Claim =======
; ==============================
; ==============================

; Every change the last look before the swap must see, beside those that
; already retire an ordinary receipt. A row is [name, change, restore].
_API3_ClaimChanges(World, Stamp) {
	global Features, _LLM_Menu, _LLM_Menu_Loaded, _ConfigBootReadFailed, _ConfigBootRejectedOverrides
	global _LifecycleLatestTransition, _ReloadTerminalHandoff, _LLM_Menu_ApiPrivateAuthorityGeneration
	Owner := World.Owner, Lease := Stamp["lease_state"], Owners := Lease.owners, Bundle := Owner.Bundle, Bound := Owner.BoundReceipt
	Tree := Features, Menu := _LLM_Menu, Llm := Tree["llm"], Models := Llm["models"]
	Refusals := Stamp["refusals"], Key := Stamp["refusal_key"]
	Entries := Menu["api_entries"], Apps := Menu[ConfigLeaf.DISABLED_APPS]
	Failed := _ConfigBootReadFailed, Rejected := _ConfigBootRejectedOverrides, Paused := A_IsSuspended
	Transition := _LifecycleLatestTransition, Handoff := _ReloadTerminalHandoff
	Rows := [
		["menu not loaded", (*) => _LLM_Menu_Loaded := false, (*) => _LLM_Menu_Loaded := true],
		["boot read failed", (*) => _ConfigBootReadFailed := true, (*) => _ConfigBootReadFailed := Failed],
		["boot rejected values", (*) => _ConfigBootRejectedOverrides := 1, (*) => _ConfigBootRejectedOverrides := Rejected],
		["pause", (*) => Suspend(!Paused), (*) => Suspend(Paused)],
		["another transition", (*) => _LifecycleLatestTransition := { finished: true }, (*) => _LifecycleLatestTransition := Transition],
		["transition running again", (*) => Transition.finished := false, (*) => Transition.finished := true],
		["another reload", (*) => _ReloadTerminalHandoff := Map("state", "cancel_failed"), (*) => _ReloadTerminalHandoff := Handoff],
		["reload running again", (*) => Handoff["state"] := "armed", (*) => Handoff["state"] := "cancel_failed"],
		["refused writes", (*) => Refusals[Key] := "newer schema", (*) => Refusals.Delete(Key)],
		["another publication", (*) => _LLM_Menu_ApiPrivateAuthorityGeneration += 1, (*) => _LLM_Menu_ApiPrivateAuthorityGeneration -= 1],
		["another bound lease", (*) => Owner.Bundle := {}, (*) => Owner.Bundle := Bundle],
		["another bound receipt", (*) => Owner.BoundReceipt := {}, (*) => Owner.BoundReceipt := Bound],
		["another live lease", (*) => Lease.terminal := {}, (*) => Lease.terminal := Bundle],
		["another lease table", (*) => Lease.owners := Owners.Clone(), (*) => Lease.owners := Owners],
		["another language model tree", (*) => Tree["llm"] := Llm.Clone(), (*) => Tree["llm"] := Llm],
		["no language model tree", (*) => Tree.Delete("llm"), (*) => Tree["llm"] := Llm],
		["another model tree", (*) => Llm["models"] := Models.Clone(), (*) => Llm["models"] := Models],
		["no selected backend", (*) => Models.Delete("selected"), (*) => Models["selected"] := "ollama"],
		["another entry list", (*) => Menu["api_entries"] := Entries.Clone(), (*) => Menu["api_entries"] := Entries],
		["no entry list", (*) => Menu.Delete("api_entries"), (*) => Menu["api_entries"] := Entries],
		["another application list", (*) => Menu[ConfigLeaf.DISABLED_APPS] := Apps.Clone(), (*) => Menu[ConfigLeaf.DISABLED_APPS] := Apps],
		["no application list", (*) => Menu.Delete(ConfigLeaf.DISABLED_APPS), (*) => Menu[ConfigLeaf.DISABLED_APPS] := Apps]]
	for Name in ["config_token", "api_token", "locator_token"] {
		Rows.Push(_API3_TokenChange(Name . " gone", Owners, Stamp[Name], false))
		Rows.Push(_API3_TokenChange(Name . " replaced", Owners, Stamp[Name], true))
	}
	return Rows
}

_API3_TokenChange(Name, Owners, Token, Replace) {
	return [Name, (*) => Replace ? Owners[Token.key] := {} : Owners.Delete(Token.key), (*) => Owners[Token.key] := Token]
}

_API3_FinalClaim(World, Durable) {
	global _LifecycleLatestTransition, _ReloadTerminalHandoff, Features, _LLM_Menu
	SavedHandoff := _ReloadTerminalHandoff
	try {
		; Both ended before the stamp, so that each can start again under it.
		_LifecycleLatestTransition := { finished: true }
		_ReloadTerminalHandoff := Map("state", "cancel_failed")
		Owner := World.Owner, Receipt := Durable["receipt"], Record := Owner._Held(Receipt)
		Candidate := _LLM_Menu_ApiPrivateSourceReceipts()[ObjPtr(Kept := _API3_IssueCandidate(World, Durable))]
		Stamp := Owner._CaptureNativeClaim(Record, Candidate)
		AssertTrue(Stamp is Map)
		AssertEqual(true, Owner._NativeClaimCurrent(Stamp))
		Changes := _API3_ContextChanges(World, Record)
		Changes.Push(_API3_ClaimChanges(World, Stamp)*)
		for Change in Changes {
			Change[2].Call()
			try AssertEqual(false, Owner._NativeClaimCurrent(Stamp), Change[1] . " refuses the claim")
			finally Change[3].Call()
			AssertEqual(true, Owner._NativeClaimCurrent(Stamp), Change[1] . " undone")
		}

		Tree := Features["llm"], Models := Tree["models"]
		for Broken in [(*) => Features.Delete("llm"), (*) => Features["llm"] := "text", (*) => Tree.Delete("models"), (*) => Tree["models"] := "text"] {
			Broken.Call()
			try AssertEqual(false, Owner._CaptureNativeClaim(Record, Candidate), "no claim without the language model tree")
			finally Features["llm"] := Tree, Tree["models"] := Models
		}
		Entry := _LLM_Menu["api_entries"][1], Model := Entry["Model"]
		Entry["Model"] := "edited"
		AssertEqual(true, Owner._NativeClaimCurrent(Stamp), "the last look does not compare entries again")
		AssertEqual(false, Owner._CaptureNativeClaim(Record, Candidate), "taking the claim does")
		Entry["Model"] := Model
		Owner.BoundReceipt := 0
		AssertEqual(false, Owner._CaptureNativeClaim(Record, Candidate), "a claim needs its bound receipt")
		Owner.BoundReceipt := Receipt
		AssertTrue(Owner._CaptureNativeClaim(Record, Candidate) is Map)
	} finally {
		_LifecycleLatestTransition := 0
		_ReloadTerminalHandoff := SavedHandoff
	}
}
Test("api3 candidate: each late change alone refuses the final claim",
	(*) => _LSP_WithWorld(_API3_WithDurable.Bind(_API3_FinalClaim)))

; The claim needs the lease of all three files: the paths file locates the
; other two.
_API3_ClaimLeases(World) {
	global _PathsFile
	Receipt := World.Capture(), Owner := World.Owner, Record := Owner._Held(Receipt)
	All := [World.ConfigPath, World.ApiPath, _PathsFile]
	for Missing in [1, 2, 3] {
		Paths := All.Clone()
		Paths.RemoveAt(Missing)
		Bundle := _ConfigWriteTerminalTryAcquire(Paths)
		AssertTrue(Bundle is Object)
		try {
			Owner.Bundle := Bundle, Owner.BoundReceipt := Receipt
			AssertEqual(false, Owner._CaptureNativeClaim(Record, Map("bundle", Bundle, "source", Receipt)), "no lease of file " . Missing)
		} finally {
			Owner.Bundle := 0, Owner.BoundReceipt := 0
			_ConfigWriteTerminalRelease(Bundle)
		}
	}
}
Test("api3 candidate: the final claim needs the lease of all three files", (*) => _LSP_WithWorld(_API3_ClaimLeases))

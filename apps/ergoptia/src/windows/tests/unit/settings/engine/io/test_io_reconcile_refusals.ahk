; tests/unit/settings/engine/io/test_io_reconcile_refusals.ahk

; ==============================================================================
; MODULE: When a retained durable write may be settled
; DESCRIPTION:
; A write that reached disk while its publication was withdrawn is settled only
; by the driver's own full save, over an unchanged file, for the very request
; that is owed. Every other situation keeps the debt, one case per reason.
;
; FEATURES & RATIONALE:
; 1. Every case starts from a debt the driver could settle, checks that one
;    change alone keeps it, then that undoing the change settles it: a fixture
;    that could never succeed would make each refusal pass for nothing.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; A pending mandatory save of Path with a retained durable write, and the lease
; a reconciliation needs. World.collected counts the default collector's runs.
_TIRR_With(Body, Path) {
	State := _ConfigFullSaveCoordinator(_TIOQ_Fresh())
	Generation := _ConfigFullSaveRequest(true, Path)
	_TICA_Debt(Path)
	World := { path: Path, state: State, generation: Generation, collected: 0,
		owner: _ConfigWriteLeaseTryAcquire(Path, "io-reconcile") }
	AssertTrue(World.owner is Object)
	try Body.Call(World)
	finally {
		_ConfigWriteLeaseRelease(World.owner)
		_ConfigFullSaveCoordinator(State)
	}
}
_TIRR_Case(Name, Body) => Test("io reconcile: " . Name,
	_CFGFS_DurableDebtFixture.Bind(_TIRR_With.Bind(Body)))

; One reconciliation; During runs inside the default collection.
_TIRR_Attempt(World, During := 0) {
	World.collected := 0
	Collecting(*) {
		World.collected += 1
		if During
			During.Call()
	}
	return _TICA_Watch(_ConfigCollectFullSaveUpdates, Collecting,
		() => _ConfigPublicationReconcileFullSave(World.path, World.owner))
}

_TIRR_AssertKept(World, Reason, During := 0, Collected := 0) {
	AssertEqual(0, _TIRR_Attempt(World, During), Reason)
	AssertEqual(Collected, World.collected, "collections with " . Reason)
	AssertTrue(_ConfigPublicationHasRecoveryDebt(World.path), "the debt outlives " . Reason)
	AssertTrue(World.state.committed_generation < World.generation, "nothing is acknowledged with " . Reason)
}

_TIRR_AssertSettles(World) {
	AssertEqual(1, _TIRR_Attempt(World), "the same debt settles once nothing stands in the way")
	AssertFalse(_ConfigPublicationHasRecoveryDebt(World.path))
	AssertEqual(World.generation, World.state.committed_generation)
}





; ====================================
; ====================================
; ======= 2/ Before collecting =======
; ====================================
; ====================================

; Each global of the driver that forbids a reconciliation, alone.
_TIRR_DriverState(World) {
	global _DriverReady, _ConfigBootReadFailed, _ConfigBootRejectedOverrides, ConfigurationFile
	_DriverReady := false
	_TIRR_AssertKept(World, "a driver that is not ready")
	_DriverReady := unset
	_TIRR_AssertKept(World, "a driver that never started")
	_DriverReady := true
	_ConfigBootReadFailed := true
	_TIRR_AssertKept(World, "a boot that could not read the file")
	_ConfigBootReadFailed := false, _ConfigBootRejectedOverrides := 1
	_TIRR_AssertKept(World, "a boot that rejected settings")
	_ConfigBootRejectedOverrides := 0
	Asked := []
	for Path in [unset, World.path . ".other"] {
		ConfigurationFile := IsSet(Path) ? Path : unset
		_TICA_Watch(_ConfigFullSaveCoordinator, (*) => Asked.Push(1),
			() => AssertEqual(0, _ConfigPublicationReconcileFullSave(World.path, World.owner)))
	}
	ConfigurationFile := World.path
	AssertEqual(0, Asked.Length, "a file the driver does not use is refused before any request is read")
	_TIRR_AssertSettles(World)
}
_TIRR_Case("a driver whose memory does not describe the file settles nothing", _TIRR_DriverState)

_TIRR_Ownership(World) {
	Owner := World.owner
	World.owner := 0
	_TIRR_AssertKept(World, "no lease")
	World.owner := Owner
	_TIRR_AssertSettles(World)
}
_TIRR_Case("only the lease of the file settles it", _TIRR_Ownership)

; The public coordinator is not a proof: the accepted request is.
_TIRR_PublicState(World) {
	State := World.state
	State.reload_required := 5
	_TIRR_AssertKept(World, "a damaged coordinator")
	State.reload_required := false
	Lookalike := State.Clone()
	_ConfigFullSaveCoordinator(Lookalike)
	_TIRR_AssertKept(World, "a coordinator that never accepted the request")
	_ConfigFullSaveCoordinator(State)
	Key := State.bound_path_key, State.bound_path_key := "elsewhere"
	_TIRR_AssertKept(World, "a request bound to another file")
	State.bound_path_key := Key
	_TIRR_AssertSettles(World)
}
_TIRR_Case("only the accepted request settles the write it owes", _TIRR_PublicState)

; Another thread may settle the debt between two checks of this one.
_TIRR_SettledMeanwhile(World) {
	Inner := 0
	Settle(Count, *) {
		if Count != 1
			return
		Inner := _ConfigPublicationReconcileFullSave(World.path, World.owner)
		; A newer request keeps a save pending: only the missing debt can refuse.
		AssertEqual(World.generation + 1, _ConfigFullSaveRequest(true, World.path))
	}
	AssertEqual(0, _TICA_Watch(_ConfigFullSaveHasPending, Settle,
		() => _ConfigPublicationReconcileFullSave(World.path, World.owner)),
		"a debt settled meanwhile is not settled twice")
	AssertEqual(1, Inner)
	AssertFalse(_ConfigPublicationHasRecoveryDebt(World.path))
}
_TIRR_Case("a debt settled by an interrupting thread is over", _TIRR_SettledMeanwhile)

_TIRR_SourceAnswers(World) {
	for Answer in [0, Map(), Map("status", "ok"), Map("status", "ok", "kind", "refused", "source_content", ""),
			Map("status", "error", "kind", "rendered", "source_content", "")] {
		Given := Answer, Index := A_Index
		_TICA_Watch(TOML_BuildConfigUpdatedContent, (*) => { answer: Given },
			() => _TIRR_AssertKept(World, "source image " . Index))
	}
	_TICA_Watch(ConfigMigrateBoot, (Count, Path, Request := "", *) =>
		Request == "capture_reconcile_noop" ? { answer: 0 } : "",
		() => _TIRR_AssertKept(World, "no admission of the file"))
	_TIRR_AssertSettles(World)
}
_TIRR_Case("a file that cannot be read whole is not compared", _TIRR_SourceAnswers)





; ===================================
; ===================================
; ======= 3/ While collecting =======
; ===================================
; ===================================

_TIRR_Collections(World) {
	Preserved := []
	AssertEqual(0, _TICA_Watch(ConfigFullSnapshotPreserveObsoleteSource, (*) => Preserved.Push(1),
		() => _TICA_Watch(_ConfigCollectFullSaveUpdates, (*) => { answer: 0 },
			() => _ConfigPublicationReconcileFullSave(World.path, World.owner))))
	AssertEqual(0, Preserved.Length, "a collection that is no batch is not carried further")
	_TIRR_AssertKept(World, "a collection that raised", _TIOC_Raise.Bind("no metrics"), 1)
	_TIRR_AssertSettles(World)
}
_TIRR_Case("a failed collection settles nothing", _TIRR_Collections)

; Runs Attempt with the second rendering, the one compared with the file, passed
; through Change first.
_TIRR_Altered(Change, Attempt) {
	static Native := Func.Prototype.GetOwnPropDesc("Call").Call
	Altered := 0
	Alter(Count, Path, Updates, *) {
		if Count != 2
			return ""
		Image := Native(TOML_BuildConfigUpdatedContent, Path, Updates).Clone()
		Change.Call(Image)
		Altered += 1
		return { answer: Image }
	}
	_TICA_Watch(TOML_BuildConfigUpdatedContent, Alter, Attempt)
	AssertEqual(1, Altered)
}

_TIRR_Candidates(World) {
	Set(Key, Value, Image) => Image[Key] := Value
	Keeps(Reason, Change) => _TIRR_Altered(Change, () => _TIRR_AssertKept(World, Reason, 0, 1))
	Keeps("a candidate of another kind", Set.Bind("kind", "refused"))
	Keeps("a candidate that would rewrite the file", Set.Bind("preserve_source", 0))
	Keeps("a candidate that does not say so", (Image) => Image.Delete("preserve_source"))
	Keeps("a file that disappeared", Set.Bind("source_present", 0))
	Keeps("a file with other bytes", (Image) => Image["source_content"] .= "# edited`n")
	Keeps("a file whose case changed",
		(Image) => Image["source_content"] := StrUpper(Image["source_content"]))
	; The same passage settles an unaltered candidate, so each refusal is the change's own.
	_TIRR_Altered((*) => 0, () => _TIRR_AssertSettles(World))
}
_TIRR_Case("only a rendering that keeps the file settles it", _TIRR_Candidates)





; ========================================
; ========================================
; ======= 4/ At the acknowledgment =======
; ========================================
; ========================================

; What an interrupting thread may do between the comparison and the proof.
_TIRR_AtProof(World, Reason, Event) {
	_TICA_Watch(ConfigSchemaAcknowledgeNoop, (*) => Event.Call(),
		() => _TIRR_AssertKept(World, Reason, 0, 1))
}

_TIRR_LateState(World) {
	State := World.state, Key := State.bound_path_key
	_TIRR_AtProof(World, "a replaced coordinator", () => _ConfigFullSaveCoordinator(State.Clone()))
	_ConfigFullSaveCoordinator(State)
	Set(Name, Value) => (*) => State.%Name% := Value
	_TIRR_AtProof(World, "a request that is no longer the accepted one",
		Set("requested_generation", World.generation + 1))
	State.requested_generation := World.generation
	_TIRR_AtProof(World, "a request bound elsewhere", Set("bound_path_key", "elsewhere"))
	State.bound_path_key := Key
	_TIRR_AssertSettles(World)
}
_TIRR_Case("a request that changed during the comparison stays owed", _TIRR_LateState)

_TIRR_LateLease(World) {
	_TIRR_AtProof(World, "a released lease", () => _ConfigWriteLeaseRelease(World.owner))
	World.owner := _ConfigWriteLeaseTryAcquire(World.path, "io-reconcile")
	Source := FSReadUtf8Exact(World.path)
	_TIRR_AtProof(World, "an edited file", () => FSWriteDurable(World.path, Source . "# edited`n"))
	AssertTrue(FSWriteDurable(World.path, Source))
	_TIRR_AssertSettles(World)
}
_TIRR_Case("a lost lease or a late edit keeps the debt", _TIRR_LateLease)

; Another thread may settle this debt and leave a new one for a new request:
; the proof was gathered for the first only.
_TIRR_LateDebt(World) {
	Live := { yes: 1 }
	Again(Count, *) {
		if Count != 1
			return
		AssertEqual(1, _ConfigPublicationReconcileFullSave(World.path, World.owner))
		AssertEqual(World.generation + 1, _ConfigFullSaveRequest(true, World.path))
		Plan := { updates: [], admission: () => Live.yes, finalize: () => (Live.yes := 0, 1) }
		AssertFalse(ConfigCommitBuilt(World.path, "the second commit", () => Plan, 0, (*) => 1, World.owner))
		AssertTrue(_ConfigPublicationHasRecoveryDebt(World.path))
	}
	AssertEqual(0, _TICA_Watch(ConfigSchemaAcknowledgeNoop, Again,
		() => _ConfigPublicationReconcileFullSave(World.path, World.owner)))
	AssertEqual(0, Live.yes, "the second commit was withdrawn after its write")
	AssertTrue(_ConfigPublicationHasRecoveryDebt(World.path), "the new debt waits for its own proof")
	World.generation += 1
	_TIRR_AssertSettles(World)
}
_TIRR_Case("a proof settles only the debt it was gathered for", _TIRR_LateDebt)





; ========================================
; ========================================
; ======= 5/ What a shutdown keeps =======
; ========================================
; ========================================

; A rebuilt coordinator owns no accepted request: what it says of itself then
; decides whether the exit must wait for the retained write.
_TIRR_Retention(Path) {
	global ConfigurationFile
	_ConfigFullSaveCoordinator(_TIOQ_Fresh())
	_TICA_Debt(Path)
	Held(Changes) {
		State := _TIOQ_Fresh()
		State.requested_generation := 1, State.terminal_required_generation := 1
		State.bound_path := Path, State.bound_path_key := _ConfigWriteLeaseKey(Path)
		_ConfigFullSaveCoordinator(State)
		for Name, Value in Changes
			State.%Name% := Value
		return _ConfigFullSavePublicationDebtNeedsRetention()
	}
	AssertEqual(1, Held(Map()), "a mandatory save bound to the retained file waits")
	for Row in [["a save the exit may drop", Map("terminal_required_generation", 0)],
			["a settled save", Map("settled_generation", 1)],
			["nothing requested", Map("requested_generation", 0)],
			["no file", Map("bound_path", "")],
			["another file", Map("bound_path", Path . ".other")],
			["a damaged state", Map("reload_required", 5)]]
		AssertEqual(0, Held(Row[2]), Row[1])
	ConfigurationFile := Path . ".other"
	AssertEqual(0, Held(Map()), "a file the driver no longer uses")
	AssertEqual(0, Held(Map("bound_path", Path . ".other")), "a selected file without a retained write")
	ConfigurationFile := Path
	AssertEqual(1, Held(Map()))
}
Test("io reconcile: an exit waits only for a mandatory save of the retained file",
	_CFGFS_DurableDebtFixture.Bind(_TIRR_Retention))

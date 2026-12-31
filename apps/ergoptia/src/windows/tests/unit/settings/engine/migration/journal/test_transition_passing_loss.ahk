; tests/unit/settings/engine/migration/journal/test_transition_passing_loss.ahk

; ==============================================================================
; MODULE: Configuration Transition Passing Losses
; DESCRIPTION:
; A lease or a producer that is missing for one step only, then back: each step
; checks for itself, so none may count on the check of the step after it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

; Runs Body() while State.lost decides what is missing: the producer Owner, or
; the ownership of Path. Back(Asked) sees every producer question and may heal.
_TPL_Producer(Owner, State, Body, Back := (*) => 0) {
	Answer(This, Asked, Name) {
		if Name = "Call"
			Back(Asked)
		return State.lost && Name = "Call" && Asked == Owner ? 1 : ObjHasOwnProp(Asked, Name)
	}
	return _TRS_While(Object.Prototype.HasOwnProp, Answer, Body)
}

_TPL_Lease(Path, State, Body) {
	Answer(This, Bundle, Asked) {
		return State.lost && Asked = Path ? false : _TRS_Real(This, Bundle, Asked)
	}
	return _TRS_While(_ConfigWriteLeaseSelectOwner, Answer, Body)
}





; =============================
; =============================
; ======= 2/ Settlement =======
; =============================
; =============================

; The steps of one settlement, each named by the event that opens it. A step
; ends at the next event. Healed is the event that closes the loss, if any.
_TPL_Settling(Fix, State, From, Healed, Body) {
	Event(Name) {
		if Name == From && !State.done
			State.lost := true, State.done := true
		else if Name == Healed
			State.lost := false
	}
	Probe(This, Port, Path, &Exists, &Detail) {
		if State.settling
			return _TRS_Real(This, Port, Path, &Exists, &Detail)
		Journal := Path = ConfigTransitionWalPath(Fix.locator)
		State.probes += Journal
		if !Journal
			Event("file probe")
		Found := _TRS_Real(This, Port, Path, &Exists, &Detail)
		if Journal
			Event("journal probe " . State.probes)
		return Found
	}
	Read(This, Port, Path, &Content, &Detail) {
		Found := _TRS_Real(This, Port, Path, &Content, &Detail)
		State.reads += 1
		Event("file read " . State.reads)
		return Found
	}
	Settle(This, Args*) {
		State.settling := true
		try return _TRS_Real(This, Args*)
		finally {
			State.settling := false
			Event("settled")
		}
	}
	; The second journal probe closes the step that follows the settlement.
	Path(This, Locator) {
		if !State.settling && State.reads
			Event("journal path")
		return _TRS_Real(This, Locator)
	}
	return _TRS_While(_ConfigTransitionPortExists, Probe, () => _TRS_While(_ConfigTransitionPortRead, Read,
		() => _TRS_While(ConfigSchemaSettleOwnedSource, Settle, () => _TRS_While(ConfigTransitionWalPath, Path, Body))))
}

_TPL_EachSettlementStepChecksForItself() {
	_TRS_InFolder(Body)
	Body(Fix) {
		_TRS_Owe(Fix, Fix.first)
		Lose := Map("producer", (State, Fn) => _TPL_Producer(ConfigTransitionRecover, State, Fn),
			"locator", (State, Fn) => _TPL_Lease(Fix.locator, State, Fn),
			"file", (State, Fn) => _TPL_Lease(Fix.first, State, Fn))
		Try_(What, From, Healed) {
			State := { lost: false, done: false, settling: false, probes: 0, reads: 0 }
			Result := Lose[What](State, () => _TPL_Settling(Fix, State, From, Healed, () => _TRS_Recover(Fix)))
			AssertTrue(State.done, From . " happens")
			AssertEqual("retry/source_schema_settlement_refused", _TRS_Why(Result), What . " lost after " . From)
		}
		for What in ["producer", "locator", "file"] {
			Try_(What, "journal probe 1", "file probe")
			Try_(What, "journal probe 2", "file probe")
			Try_(What, "file read 2", "")
		}
		for What in ["producer", "locator"]
			Try_(What, "settled", "journal path")
		AssertEqual("bounded new " . Fix.first, _TRS_Settled(Fix))
	}
}
Test("transition passing loss: each settlement step checks for itself (transition-loss-settlement)",
	_TPL_EachSettlementStepChecksForItself)

_TPL_ARenewedPortStillSettles() {
	_TRS_InFolder(Body)
	Body(Fix) {
		_TRS_Owe(Fix, Fix.first)
		AssertEqual("ok/absent", _TRS_Why(_TRO_RetiringAt(ConfigSchemaSettleOwnedSource, () => _TRS_Recover(Fix))),
			"the second reading asks for its own port")
		_TRS_Commit(Fix, Fix.first)
		Calls := []
		AssertEqual("ok/recovered_old", _TRS_Why(_TRS_Settling(Calls, false,
			() => ConfigTransitionRollbackOwned(Fix.locator, Fix.bundle))))
		AssertEqual("bounded old " . Fix.first, Calls[1], "a file put back is settled on its old side")
		Calls := []
		AssertEqual("ok/absent", _TRS_Why(_TRS_Settling(Calls, false,
			() => ConfigTransitionRecoverOwned(Fix.locator, Fix.bundle, _CTT_Port(_CTT_NewStore())))))
		AssertEqual(0, Calls.Length, "an in-memory port settles nothing on disk")
		_TRS_Owe(Fix, Fix.first)
		Twin := { kind: Fix.bundle.kind, id: Fix.bundle.id, tokens: Fix.bundle.tokens,
			authorized: Fix.bundle.authorized, shutdown_claimed: Fix.bundle.shutdown_claimed }
		AssertEqual("fatal/locator_owner_missing", _TRS_Why(ConfigTransitionRecoverOwned(Fix.locator, Twin)))
		AssertEqual("bounded new " . Fix.first, _TRS_Settled(Fix), "a copied bundle erases no debt")
	}
}
Test("transition passing loss: a renewed port and a copied owner change no debt (transition-loss-debt)",
	_TPL_ARenewedPortStillSettles)

_TPL_APaidDebtHoldsNoOwner() {
	_TRS_InFolder(Body)
	Body(Fix) {
		_TRS_Owe(Fix, Fix.first)
		_TRS_Settled(Fix)
		AssertEqual(1, _ConfigWriteTerminalRelease(Fix.bundle))
		Before := _TRS_References(ObjPtr(Fix.bundle))
		ConfigTransitionRecoverOwned("relative", 0)
		AssertEqual(Before, _TRS_References(ObjPtr(Fix.bundle)), "the payment itself already forgot the owner")
	}
}
Test("transition passing loss: a paid debt is forgotten at once (transition-loss-paid)", _TPL_APaidDebtHoldsNoOwner)





; ===============================
; ===============================
; ======= 3/ Guarded port =======
; ===============================
; ===============================

_TPL_EachEffectChecksBeforeItStarts() {
	_TGP_Over(Body)
	Body(Rig) {
		Native := _TGP_Guard(Rig), Port := Native.port
		Stage := Rig.dir . "\stage.tmp", Free := Rig.dir . "\free.txt"
		AssertTrue(FSWriteDurable(Stage, "free"))
		; The producer is back when the native call starts asking about its own parts.
		Late(Fn) {
			State := { lost: true }
			return _TPL_Producer(FSConfigDeleteStrict, State, Fn,
				(Asked) => Asked == _FSNativeAdmissionAccepted ? State.lost := false : 0)
		}
		AssertEqual(0, Late(() => Port["move_create"].Call(Stage, Free)))
		AssertEqual("free", FSReadUtf8Exact(Stage), "nothing was moved")
		AssertEqual(0, Late(() => Port["delete"].Call(Stage)))
		AssertEqual("free", FSReadUtf8Exact(Stage), "nothing was deleted")
		; Or back when the settings schema starts being compared.
		State := { lost: true }
		Compare(This, Args*) {
			State.lost := false
			return _TRS_Real(This, Args*)
		}
		AssertEqual(0, _TRS_While(ConfigMigrateWithRegistryProof, Compare, () => _TPL_Producer(FSConfigDeleteStrict,
			State, () => Native.noop.Call(Rig.path, Rig.old, 1))))
	}
}
Test("transition passing loss: an effect never starts without its producers (transition-loss-effects)",
	_TPL_EachEffectChecksBeforeItStarts)

_TPL_TheCommitWritesThroughItsGuard() {
	global _ConfigTransitionRetainedBarrier
	Prior := _ConfigTransitionRetainedBarrier
	_TGP_Over(Body)
	Body(Rig) {
		Commit(Content, PauseFn := 0) => ConfigTransitionCommitOwned(Rig.locator,
			[ConfigTransitionPresentTarget(Rig.path, Content)], Rig.bundle, , PauseFn)
		Result := _TRO_ChangedAt(_ConfigTransitionVerifySide, () => Commit(Rig.planned))
		AssertEqual("retry", Result["status"], "a schema changed before the end stops the commit")
		AssertEqual(1, Result["barrier_retained"])
		AssertEqual("ok/recovered_old", _TRS_Why(ConfigTransitionRecoverOwned(Rig.locator, Rig.bundle)))
		AssertEqual(Rig.old, FSReadUtf8Exact(Rig.path))
		Points := ""
		AssertEqual("ok/committed_new", _TRS_Why(Commit(Rig.old, (Point) => Points .= Point . "|")))
		AssertContains(Points, "noop:new:1", "an unchanged settings file is acknowledged by its guard")
		AssertEqual("ok/recovered_new", _TRS_Why(ConfigTransitionRecoverOwned(Rig.locator, Rig.bundle)))
		Retired := ConfigTransitionProductionPort()
		_TRO_Retire()
		AssertContains(_TRR_Message(() => ConfigTransitionCommitOwned("relative", [], Rig.bundle, Retired)),
			"revoked genuine native transition port", "a retired port is named before anything else")
	}
	_ConfigTransitionRetainedBarrier := Prior
}
Test("transition passing loss: a commit writes only through its guard (transition-loss-commit)",
	_TPL_TheCommitWritesThroughItsGuard)





; ==================================
; ==================================
; ======= 4/ Recovery images =======
; ==================================
; ==================================

_TPL_TheReadingChecksBeforeItStarts() {
	_TRM_Committed(Body)
	Body(Fix) {
		Read() => _TRM_Told(_TRM_Images(Fix, Fix.first))
		State := { lost: true }
		AssertEqual("no images: 0", _TPL_Producer(_ConfigTransitionArtifactPaths, State, Read,
			(Asked) => Asked == FSStrictExists ? State.lost := false : 0), "back once the port is asked for")
		State := { lost: true }
		Back(This, Args*) {
			State.lost := false
			return _TRS_Real(This, Args*)
		}
		AssertEqual("no images: 0", _TRS_While(_ConfigWriteLeaseSelectOwner, Back,
			() => _TPL_Producer(_ConfigTransitionArtifactPaths, State, Read)), "back once the lease is asked for")
		loop 8 {
			Fault := _TRS_Fault(A_Index)
			AssertEqual("no images: 0", _TPL_Broken(Fault, Read), "broken port check " . A_Index)
			AssertTrue(Fault.struck)
		}
		AssertEqual("1:old first|1:new first", Read())
	}
}
Test("transition passing loss: images are read only after every check (transition-loss-images)",
	_TPL_TheReadingChecksBeforeItStarts)

; The check of the port's own methods throws once.
_TPL_Broken(Fault, Body) {
	Answer(This, Asked, Name) {
		if Asked == FSStrictExists && _TRS_Strikes(Fault)
			throw Error("injected check failure")
		return ObjHasOwnProp(Asked, Name)
	}
	return _TRS_While(Object.Prototype.HasOwnProp, Answer, Body)
}

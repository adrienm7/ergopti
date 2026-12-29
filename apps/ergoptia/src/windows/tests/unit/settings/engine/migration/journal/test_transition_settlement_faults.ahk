; tests/unit/settings/engine/migration/journal/test_transition_settlement_faults.ahk

; ==============================================================================
; MODULE: Configuration Transition Settlement Faults
; DESCRIPTION:
; Breaks one check at a time while a native recovery settles its files: one
; ownership question, one producer check, one file read. Each single fault must
; ask for a retry, keep the observation, and let the next attempt finish.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

; Calls Fn itself, whatever its Call property currently holds.
_TRS_Real(Fn, Args*) {
	static Raw := Func.Prototype.Call
	return Raw(Fn, Args*)
}

; Runs Body() while Owner answers through Answer(Owner, Args*).
_TRS_While(Owner, Answer, Body) {
	Owner.DefineProp("Call", { Call: Answer })
	try return Body()
	finally Owner.DeleteProp("Call")
}

; A fault that strikes once, at the Nth question: strikes tells whether it did.
_TRS_Fault(Nth) {
	return { nth: Nth, asked: 0, struck: false }
}

_TRS_Strikes(Fault) {
	Fault.asked += 1
	if Fault.asked != Fault.nth
		return false
	Fault.struck := true
	return true
}

; The check "was this producer replaced?" answers yes once.
_TRS_ProducerFault(Owner, Fault, Body) {
	Answer(This, Asked, Name) {
		if Name = "Call" && Asked == Owner && _TRS_Strikes(Fault)
			return 1
		return ObjHasOwnProp(Asked, Name)
	}
	return _TRS_While(Object.Prototype.HasOwnProp, Answer, Body)
}

; The question "is this path owned?" answers no once.
_TRS_OwnerFault(Path, Fault, Body) {
	Answer(This, Bundle, Asked) {
		if Asked = Path && _TRS_Strikes(Fault)
			return false
		return _TRS_Real(This, Bundle, Asked)
	}
	return _TRS_While(_ConfigWriteLeaseSelectOwner, Answer, Body)
}

; One existence probe of Path is refused.
_TRS_ProbeFault(Path, Fault, Body) {
	Answer(This, Port, Asked, &Exists, &Detail) {
		if Asked = Path && _TRS_Strikes(Fault) {
			Detail := "injected probe refusal"
			return false
		}
		return _TRS_Real(This, Port, Asked, &Exists, &Detail)
	}
	return _TRS_While(_ConfigTransitionPortExists, Answer, Body)
}

; One read of Path returns bytes nobody planned.
_TRS_ReadFault(Path, Fault, Body) {
	Answer(This, Port, Asked, &Content, &Detail) {
		Read := _TRS_Real(This, Port, Asked, &Content, &Detail)
		if Read && Asked = Path && _TRS_Strikes(Fault)
			Content .= " foreign"
		return Read
	}
	return _TRS_While(_ConfigTransitionPortRead, Answer, Body)
}

; Records each settlement asked, and refuses the bounded ones when Refuse is set.
_TRS_Settling(Calls, Refuse, Body) {
	Answer(This, Path, Locator, Bundle, Side, Bounds := 0) {
		Calls.Push((Bounds is Map ? "bounded " : "open ") . Side . " " . Path)
		if Refuse && Bounds is Map
			return false
		return _TRS_Real(This, Path, Locator, Bundle, Side, Bounds)
	}
	return _TRS_While(ConfigSchemaSettleOwnedSource, Answer, Body)
}

_TRS_Why(Result) {
	return Result["status"] . "/" . Result["kind"]
}

; Two unmanaged files and two locators owned by one bundle, in a new folder.
_TRS_InFolder(Body) {
	static Sequence := 0
	Sequence += 1
	Dir := TestLongTemp() . "\ergopti-settlement-" . A_ScriptHwnd . "-" . A_TickCount . "-" . Sequence
	DirCreate(Dir)
	Fix := { dir: Dir, first: Dir . "\first.txt", second: Dir . "\second.txt",
		locator: Dir . "\paths.toml", other: Dir . "\other.toml" }
	try {
		AssertEqual(1, FSWriteCreateDurable(Fix.first, "old first"))
		AssertEqual(1, FSWriteCreateDurable(Fix.second, "old second"))
		Fix.bundle := _TRS_Own(Fix)
		Body(Fix)
	} finally {
		_ConfigWriteTerminalRelease(Fix.bundle)
		DirDelete(Dir, true)
	}
}

_TRS_Own(Fix) {
	Bundle := _ConfigWriteTerminalTryAcquire([Fix.first, Fix.second, Fix.locator, Fix.other])
	AssertTrue(Bundle is Object)
	return Bundle
}

_TRS_Commit(Fix, Path, Locator := "") {
	Result := ConfigTransitionCommitOwned(Locator || Fix.locator,
		[ConfigTransitionPresentTarget(Path, "new content")], Fix.bundle)
	AssertEqual("ok/committed_new", _TRS_Why(Result))
}

; A finished recovery whose settlement is still owed.
_TRS_Owe(Fix, Path, Locator := "") {
	_TRS_Commit(Fix, Path, Locator)
	Result := _TRS_Settling([], true, () => _TRS_Recover(Fix, Locator))
	AssertEqual("retry/source_schema_settlement_refused", _TRS_Why(Result))
	AssertEqual("", Result["detail"])
	AssertTrue(Result["record"] is Map, "the refusal names the recovered journal")
}

_TRS_Recover(Fix, Locator := "") {
	return ConfigTransitionRecoverOwned(Locator || Fix.locator, Fix.bundle)
}

; The settlements one more recovery asks, once it succeeded.
_TRS_Settled(Fix, Locator := "") {
	Calls := []
	Result := _TRS_Settling(Calls, false, () => _TRS_Recover(Fix, Locator))
	AssertEqual("ok/absent", _TRS_Why(Result))
	AssertTrue(Calls.Length > 0)
	return Calls[1]
}





; ======================================
; ======================================
; ======= 2/ One fault at a time =======
; ======================================
; ======================================

_TRS_EverySettlementCheckCounts() {
	for Name, Hurt in Map(
		"producer", (Fix, Fault, Body) => _TRS_ProducerFault(ConfigTransitionRecover, Fault, Body),
		"locator owner", (Fix, Fault, Body) => _TRS_OwnerFault(Fix.locator, Fault, Body),
		"file owner", (Fix, Fault, Body) => _TRS_OwnerFault(Fix.first, Fault, Body),
		"file probe", (Fix, Fault, Body) => _TRS_ProbeFault(Fix.first, Fault, Body),
		"journal probe", (Fix, Fault, Body) => _TRS_ProbeFault(ConfigTransitionWalPath(Fix.locator), Fault, Body),
		"file bytes", (Fix, Fault, Body) => _TRS_ReadFault(Fix.first, Fault, Body))
		_TRS_InFolder(_TRS_SweepSettlement.Bind(Name, Hurt))
}

; Refuses each question in turn: the observation survives every refusal.
_TRS_SweepSettlement(Name, Hurt, Fix) {
	static MOST := 60
	_TRS_Owe(Fix, Fix.first)
	loop MOST {
		Fault := _TRS_Fault(A_Index)
		Result := Hurt(Fix, Fault, () => _TRS_Recover(Fix))
		if !Fault.struck {
			AssertTrue(A_Index > 2, Name . " is asked more than once")
			AssertEqual("ok/absent", _TRS_Why(Result), Name . ": the last attempt finishes")
			return
		}
		AssertTrue(Result["status"] != "ok", Name . " question " . A_Index . " was ignored: " . _TRS_Why(Result))
	}
	throw Error(Name . " is asked more than " . MOST . " times")
}
Test("transition settlement: any single failed check asks for a retry (transition-settlement-each-check)",
	_TRS_EverySettlementCheckCounts)

_TRS_BytesChangedBetweenTheTwoReadsAreRefused() {
	_TRS_InFolder(Body)
	Body(Fix) {
		_TRS_Owe(Fix, Fix.first)
		Change(This, Path, Args*) {
			FileDelete(Path)
			AssertEqual(1, FSWriteCreateDurable(Path, "changed after the first read"))
			return 1
		}
		AssertEqual("retry/source_schema_settlement_refused",
			_TRS_Why(_TRS_While(ConfigSchemaSettleOwnedSource, Change, () => _TRS_Recover(Fix))))
		Calls := [], Heal := (This, Path, Args*) => (Calls.Push(Path), FileDelete(Path),
			FSWriteCreateDurable(Path, "new content"))
		AssertEqual("retry/source_schema_settlement_refused",
			_TRS_Why(_TRS_While(ConfigSchemaSettleOwnedSource, Heal, () => _TRS_Recover(Fix))))
		AssertEqual(0, Calls.Length, "a file with foreign bytes is never offered for settlement")
	}
}
Test("transition settlement: bytes changed around the settlement are refused (transition-settlement-bytes)",
	_TRS_BytesChangedBetweenTheTwoReadsAreRefused)

_TRS_APortRetiredDuringTheReadIsRefused() {
	_TRS_InFolder(Body)
	Body(Fix) {
		_TRS_Owe(Fix, Fix.first)
		Retired := { count: 0 }
		Answer(This, Port, Path, &Exists, &Detail) {
			if Path = Fix.first && !Retired.count
				Retired.count += ConfigTransitionProductionPort(Port, "retire")
			return _TRS_Real(This, Port, Path, &Exists, &Detail)
		}
		AssertEqual("retry/source_schema_settlement_refused",
			_TRS_Why(_TRS_While(_ConfigTransitionPortExists, Answer, () => _TRS_Recover(Fix))))
		AssertEqual(1, Retired.count)
		AssertEqual("ok/absent", _TRS_Why(_TRS_Recover(Fix)))
	}
}
Test("transition settlement: a port retired during a read is refused (transition-settlement-port)",
	_TRS_APortRetiredDuringTheReadIsRefused)

_TRS_AReplacedLeaseOwnerIsRefused() {
	_TRS_InFolder(Body)
	Body(Fix) {
		_TRS_Owe(Fix, Fix.first)
		for Owner in [_ConfigWriteTerminalTryAcquire, _ConfigWriteLeaseState, _ConfigWriteLeaseDataObject,
			_ConfigWriteLeasePlainContainer, _ConfigWriteLeaseStateIsData]
			AssertEqual("retry/source_schema_settlement_refused",
				_TRS_Why(_TRS_While(Owner, _TRS_Real, () => _TRS_Recover(Fix))), Owner.Name)
		; An issuer that denies every lease must not make the debt look retired.
		AssertEqual("fatal/locator_owner_missing",
			_TRS_Why(_TRS_While(_ConfigWriteTerminalTryAcquire, (*) => false, () => _TRS_Recover(Fix))))
		AssertEqual("bounded new " . Fix.first, _TRS_Settled(Fix))
	}
}
Test("transition settlement: a replaced lease owner is refused and loses nothing (transition-settlement-lease)",
	_TRS_AReplacedLeaseOwnerIsRefused)





; ==================================
; ==================================
; ======= 3/ The observation =======
; ==================================
; ==================================

_TRS_EachLocatorKeepsItsOwnDebt() {
	_TRS_InFolder(Body)
	Body(Fix) {
		_TRS_Owe(Fix, Fix.first)
		_TRS_Owe(Fix, Fix.second, Fix.other)
		AssertEqual("bounded new " . Fix.first, _TRS_Settled(Fix, StrUpper(Fix.locator)),
			"a locator is found whatever its letter case")
		AssertEqual("bounded new " . Fix.second, _TRS_Settled(Fix, Fix.other),
			"settling one locator keeps the debt of the other")
		FileDelete(Fix.first)
		AssertEqual("open old " . StrLower(Fix.first), _TRS_Settled(Fix),
			"a paid debt is forgotten, the file may change again")
	}
}
Test("transition settlement: each locator keeps its own debt until paid (transition-settlement-debts)",
	_TRS_EachLocatorKeepsItsOwnDebt)

; Recovers once more from inside the first settlement, as a timer could.
_TRS_Reentered(Fix, Nested) {
	Entered := { count: 0 }
	Answer(This, Args*) {
		Entered.count += 1
		if Entered.count == 1
			Nested()
		return _TRS_Real(This, Args*)
	}
	return _TRS_While(ConfigSchemaSettleOwnedSource, Answer, () => _TRS_Recover(Fix))
}

_TRS_AnObservationIsPaidOnce() {
	Refused := "retry/source_schema_settlement_refused"
	_TRS_InFolder(Alone)
	Alone(Fix) {
		_TRS_Owe(Fix, Fix.first)
		AssertEqual(Refused, _TRS_Why(_TRS_Reentered(Fix, () => _TRS_Recover(Fix))),
			"the nested recovery already paid the only debt")
		_TRS_Owe(Fix, Fix.first)
		_TRS_Owe(Fix, Fix.second, Fix.other)
		AssertEqual(Refused, _TRS_Why(_TRS_Reentered(Fix, () => _TRS_Recover(Fix))),
			"the nested recovery already paid this locator")
		AssertEqual("bounded new " . Fix.second, _TRS_Settled(Fix, Fix.other))
	}
	_TRS_InFolder(Replaced)
	Replaced(Fix) {
		_TRS_Owe(Fix, Fix.first)
		Asked := { count: 0 }
		Answer(This, Path, Locator, Bundle, Side, Bounds := 0) {
			Asked.count += 1
			if Asked.count == 1 {
				_TRS_Commit(Fix, Fix.first)
				Asked.last := Asked.count + 1
				AssertEqual(Refused, _TRS_Why(_TRS_Recover(Fix)))
			} else if Asked.HasOwnProp("last") && Asked.count == Asked.last
				return false
			return _TRS_Real(This, Path, Locator, Bundle, Side, Bounds)
		}
		AssertEqual(Refused, _TRS_Why(_TRS_While(ConfigSchemaSettleOwnedSource, Answer, () => _TRS_Recover(Fix))),
			"an older observation never pays for a newer one")
		AssertEqual("bounded new " . Fix.first, _TRS_Settled(Fix))
	}
}
Test("transition settlement: a debt is paid once, by its own observation (transition-settlement-once)",
	_TRS_AnObservationIsPaidOnce)

; How many references the script holds to the object at Pointer.
_TRS_References(Pointer) {
	ObjAddRef(Pointer)
	return ObjRelease(Pointer)
}

_TRS_ARetiredOwnerIsForgotten() {
	_TRS_InFolder(Body)
	Body(Fix) {
		for Successor in [false, true] {
			_TRS_Owe(Fix, Fix.first)
			Retired := Fix.bundle, Pointer := ObjPtr(Retired)
			AssertEqual(1, _ConfigWriteTerminalRelease(Retired))
			if Successor
				Fix.bundle := _TRS_Own(Fix)
			Before := _TRS_References(Pointer)
			ConfigTransitionRecoverOwned("relative", Successor ? Fix.bundle : 0)
			AssertEqual(Before - 1, _TRS_References(Pointer),
				"the debt of a released owner leaves memory, successor " . Successor)
			if !Successor
				Fix.bundle := _TRS_Own(Fix)
		}
	}
}
Test("transition settlement: a released owner is forgotten at the next recovery (transition-settlement-retired)",
	_TRS_ARetiredOwnerIsForgotten)





; =======================================
; =======================================
; ======= 4/ Right after recovery =======
; =======================================
; =======================================

_TRS_EachCheckAroundTheRecoveryIsNamed() {
	Native := "retry/recovery_native_owner_refused/"
	for Nth, Want in [Native, Native, Native, Native, "retry/source_schema_settlement_refused/"]
		_TRS_InFolder(Producer.Bind(Nth, Want))
	Producer(Nth, Want, Fix) {
		_TRS_Commit(Fix, Fix.first)
		Told(_TRS_ProducerFault(ConfigTransitionRecover, _TRS_Fault(Nth), () => _TRS_Recover(Fix)), Want, Nth)
	}
	for Nth, Want in ["fatal/target_owner_missing/The terminal bundle does not own recorded target '",
		"retry/target_owner_missing/", "retry/source_schema_settlement_refused/"]
		_TRS_InFolder(Owner.Bind(Nth, Want))
	Owner(Nth, Want, Fix) {
		_TRS_Commit(Fix, Fix.first)
		Told(_TRS_OwnerFault(Fix.first, _TRS_Fault(Nth), () => _TRS_Recover(Fix)),
			Want . (Nth == 1 ? Fix.first . "'." : ""), Nth)
	}
	Told(Result, Want, Nth) {
		AssertEqual(Want, _TRS_Why(Result) . "/" . Result["detail"], "check " . Nth)
		AssertTrue(Result["record"] is Map, "the journal is named, check " . Nth)
	}
}
Test("transition settlement: each check around the recovery names its refusal (transition-settlement-named)",
	_TRS_EachCheckAroundTheRecoveryIsNamed)

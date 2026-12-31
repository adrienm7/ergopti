; tests/unit/settings/engine/migration/journal/test_transition_recovery_images.ahk

; ==============================================================================
; MODULE: Transition Recovery Images
; DESCRIPTION:
; Which old and new contents of a file the interrupted journal on disk proves,
; which side may be missing, and that any single failed check while they are
; read gives no contents at all.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

; Two files changed by one committed journal: Fix.first and Fix.second.
_TRM_Committed(Body) {
	_TRS_InFolder(Prepared)
	Prepared(Fix) {
		Result := ConfigTransitionCommitOwned(Fix.locator, [ConfigTransitionPresentTarget(Fix.first, "new first"),
			ConfigTransitionPresentTarget(Fix.second, "new second")], Fix.bundle)
		AssertEqual("ok/committed_new", _TRS_Why(Result))
		Fix.tx := Result["record"]["tx_id"]
		Body(Fix)
	}
}

_TRM_Images(Fix, Path) {
	return _ConfigTransitionNativeRecoveryImages(Fix.locator, Path, Fix.bundle)
}

; Both sides as "present:source", "none" for a side the disk does not prove.
_TRM_Told(Images) {
	if !(Images is Object)
		return "no images: " . Images
	Text := ""
	for Side in [Images.old, Images.new]
		Text .= (A_Index > 1 ? "|" : "") . (Side is Object ? Side.present . ":" . Side.source : "none " . Side)
	return Text
}

_TRM_Forget(Fix, Path, Side) {
	AssertEqual(1, FSDeleteStrict(_ConfigTransitionArtifactPaths(Path, Fix.tx)[Side]))
}





; ===================================
; ===================================
; ======= 2/ What disk proves =======
; ===================================
; ===================================

_TRM_EachFileHasItsOwnImages() {
	_TRM_Committed(Body)
	Body(Fix) {
		AssertEqual("1:old first|1:new first", _TRM_Told(_TRM_Images(Fix, Fix.first)))
		AssertEqual("1:old second|1:new second", _TRM_Told(_TRM_Images(Fix, StrUpper(Fix.second))))
		AssertEqual("no images: 0", _TRM_Told(_TRM_Images(Fix, Fix.other)), "the journal does not name this file")
	}
}
Test("recovery images: each file of a journal has its own two contents (recovery-images-each)",
	_TRM_EachFileHasItsOwnImages)

_TRM_AMissingSideIsNone() {
	_TRM_Committed(Body)
	Body(Fix) {
		_TRM_Forget(Fix, Fix.first, "old")
		AssertEqual("none 0|1:new first", _TRM_Told(_TRM_Images(Fix, Fix.first)),
			"a committed journal only needs its new side")
		_TRM_Forget(Fix, Fix.first, "new")
		AssertEqual("none 0|1:new first", _TRM_Told(_TRM_Images(Fix, Fix.first)), "the file itself proves the new side")
		_TRM_Forget(Fix, Fix.second, "new")
		AssertTrue(FSWriteDurable(Fix.second, "old second"))
		AssertEqual("no images: 0", _TRM_Told(_TRM_Images(Fix, Fix.second)),
			"nothing proves the new side a committed journal must finish")
	}
	_TRS_InFolder(Interrupted)
	Interrupted(Fix) {
		Fix.born := Fix.other
		Prepared := ConfigTransitionPrepare(Fix.locator, [ConfigTransitionPresentTarget(Fix.first, "new first"),
			ConfigTransitionPresentTarget(Fix.born, "born")], ConfigTransitionProductionPort())
		AssertEqual("ok/prepared", _TRS_Why(Prepared))
		Fix.tx := Prepared["record"]["tx_id"]
		AssertEqual("0:|1:born", _TRM_Told(_TRM_Images(Fix, Fix.born)))
		_TRM_Forget(Fix, Fix.first, "new")
		AssertEqual("1:old first|none 0", _TRM_Told(_TRM_Images(Fix, Fix.first)),
			"an unfinished journal only needs its old side")
	}
}
Test("recovery images: only the side the journal ends on is required (recovery-images-side)", _TRM_AMissingSideIsNone)

_TRM_ABrokenReadGivesNothing() {
	_TRM_Committed(Body)
	Body(Fix) {
		Refuse(This, Port, Path, &Exists, &Detail) {
			if Path != Fix.first
				return _TRS_Real(This, Port, Path, &Exists, &Detail)
			Detail := "injected probe refusal"
			return false
		}
		AssertEqual("no images: 0",
			_TRM_Told(_TRS_While(_ConfigTransitionPortExists, Refuse, () => _TRM_Images(Fix, Fix.first))))
		Retire(This, Port, Path, &Exists, &Detail) {
			ConfigTransitionProductionPort(ConfigTransitionProductionPort(), "retire")
			return _TRS_Real(This, Port, Path, &Exists, &Detail)
		}
		AssertEqual("no images: 0",
			_TRM_Told(_TRS_While(_ConfigTransitionPortExists, Retire, () => _TRM_Images(Fix, Fix.first))),
			"a port retired during the reading proves nothing")
		AssertEqual("no images: 0",
			_TRM_Told(_TRS_While(FSStrictExists, (*) => 1, () => _TRM_Images(Fix, Fix.first))))
		AssertEqual("1:old first|1:new first", _TRM_Told(_TRM_Images(Fix, Fix.first)))
	}
}
Test("recovery images: a refused read or a lost port gives no contents (recovery-images-broken)",
	_TRM_ABrokenReadGivesNothing)





; ===================================
; ===================================
; ======= 3/ One failed check =======
; ===================================
; ===================================

; Runs Body() while Inside.calls counts the port calls being served.
_TRM_WatchingCalls(Inside, Body) {
	Counted(This, Port, Subject, &Value, &Detail) {
		Inside.calls += 1
		try return _TRS_Real(This, Port, Subject, &Value, &Detail)
		finally Inside.calls -= 1
	}
	for Reader in [_ConfigTransitionPortExists, _ConfigTransitionPortRead, _ConfigTransitionPortReadBounded,
		_ConfigTransitionPortHash]
		Body := _TRS_While.Bind(Reader, Counted, Body)
	return Body()
}

; A port call checks the ownership around itself, and the reading checks it again
; between those calls: only the latter are refused here, one at a time.
_TRM_EachCheckBetweenTheCallsCounts() {
	static MOST := 60
	_TRM_Committed(Body)
	Body(Fix) {
		Unproven := 0
		loop MOST {
			Fault := _TRS_Fault(A_Index), Inside := { calls: 0 }
			Answer(This, Bundle, Asked) {
				if Asked = Fix.locator && !Inside.calls && _TRS_Strikes(Fault)
					return false
				return _TRS_Real(This, Bundle, Asked)
			}
			Told := _TRM_Told(_TRM_WatchingCalls(Inside,
				() => _TRS_While(_ConfigWriteLeaseSelectOwner, Answer, () => _TRM_Images(Fix, Fix.first))))
			if !Fault.struck {
				AssertTrue(A_Index > 10, "the ownership is asked between the calls")
				AssertEqual("1:old first|1:new first", Told)
				AssertTrue(Unproven <= 2, "only the two checks of that copy leave it out")
				return
			}
			; The old side is optional here: a doubt about its stored copy leaves it out.
			if Told == "none 0|1:new first"
				Unproven += 1
			else
				AssertEqual("no images: 0", Told, "ownership question " . A_Index)
		}
		throw Error("more than " . MOST . " ownership questions between the calls")
	}
}
Test("recovery images: an ownership lost between two reads gives no contents (recovery-images-ownership)",
	_TRM_EachCheckBetweenTheCallsCounts)

; The reasons one failed check gives while the first files are probed.
_TRM_EachCheckAroundACallCounts() {
	static FIRST := 24
	_TRM_Committed(Body)
	Body(Fix) {
		Reasons := ""
		Note(This, Status, Kind, Detail := "", Record := false) {
			Reasons .= Detail . "`n"
			return _TRS_Real(This, Status, Kind, Detail, Record)
		}
		Ask(Name, Hurt) {
			loop FIRST {
				Fault := _TRS_Fault(A_Index)
				Told := _TRS_While(_ConfigTransitionResult, Note,
					() => _TRM_Told(Hurt(Fault, () => _TRM_Images(Fix, Fix.first))))
				AssertTrue(Fault.struck, Name . " question " . A_Index . " is asked")
				AssertEqual("no images: 0", Told, Name . " question " . A_Index)
			}
		}
		Ask("producer", (Fault, Fn) => _TRS_ProducerFault(_ConfigTransitionArtifactPaths, Fault, Fn))
		Ask("file owner", (Fault, Fn) => _TRS_OwnerFault(Fix.first, Fault, Fn))
		for Moment in ["before", "during"]
			AssertContains(Reasons, "The actual recovery native owner was withdrawn " . Moment . " callback dispatch")
	}
}
Test("recovery images: any failed check around a read gives no contents (recovery-images-checks)",
	_TRM_EachCheckAroundACallCounts)

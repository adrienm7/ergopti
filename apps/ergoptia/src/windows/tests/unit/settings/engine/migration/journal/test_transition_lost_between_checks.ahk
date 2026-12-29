; tests/unit/settings/engine/migration/journal/test_transition_lost_between_checks.ahk

; ==============================================================================
; MODULE: Recovery Images Lost Between Two Checks
; DESCRIPTION:
; A producer or a lease that goes missing right after one check of the reading:
; the next check refuses before the replaced producer is ever called, and no
; answer of a helper makes the reading raise.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

; Runs Body() and calls Act once, right after the Nth ownership check made
; between two port calls. The first check asks each producer three times; once
; the port is taken, each check asks six times.
_TLB_AfterCheck(Nth, Act, Body) {
	static FIRST := 3, EACH := 6
	Asked := { count: 0 }, Inside := { calls: 0 }
	Answer(This, Producer, Name) {
		Own := ObjHasOwnProp(Producer, Name)
		; The last producer of the list closes one question about them all.
		if Name = "Call" && Producer == ConfigTransitionResultIs && !Inside.calls {
			Asked.count += 1
			if Asked.count == FIRST + EACH * (Nth - 1)
				Act()
		}
		return Own
	}
	return _TRM_WatchingCalls(Inside, () => _TRS_While(Object.Prototype.HasOwnProp, Answer, Body))
}

; What the reading answers when Producer is replaced for good after check Nth,
; and how often the replacement was called.
_TLB_Replaced(Fix, Producer, Nth) {
	Hits := { count: 0, replaced: false }
	Replace() {
		Hits.replaced := true
		Producer.DefineProp("Call", { Call: (*) => (Hits.count += 1, 1) })
	}
	try Told := _TLB_AfterCheck(Nth, Replace, () => _TRM_Told(_TRM_Images(Fix, Fix.first)))
	finally {
		if ObjHasOwnProp(Producer, "Call")
			Producer.DeleteProp("Call")
	}
	AssertTrue(Hits.replaced, "check " . Nth . " is reached")
	return { told: Told, hits: Hits.count }
}





; =================================
; =================================
; ======= 2/ Lost producers =======
; =================================
; =================================

_TLB_AReplacedProducerIsNeverCalled() {
	_TRM_Committed(Body)
	Body(Fix) {
		for Row in [
			["the inspection", ConfigTransitionInspect, 2],
			["the verdict on the inspection", ConfigTransitionResultIs, 3],
			["the name check", _ConfigTransitionPreflightOwnedNamespace, 5],
			["the key of the asked file", _ConfigWriteLeaseKey, 8],
			["the key of a recorded file", _ConfigWriteLeaseKey, 10],
			["the names of the copies", _ConfigTransitionArtifactPaths, 15],
			["the reading of a copy", _ConfigTransitionReadArtifact, 17]] {
			Seen := _TLB_Replaced(Fix, Row[2], Row[3])
			AssertEqual("no images: 0", Seen.told, Row[1])
			AssertEqual(0, Seen.hits, Row[1] . ": a replaced producer is refused before it runs")
		}
		AssertEqual("no images: 0", _TLB_Replaced(Fix, ConfigTransitionProductionPort, 1).told,
			"what a replaced port producer gives is refused, not used")
		AssertEqual("1:old first|1:new first", _TRM_Told(_TRM_Images(Fix, Fix.first)))
	}
}
Test("recovery images: a producer replaced between two checks is never called (recovery-images-replaced)",
	_TLB_AReplacedProducerIsNeverCalled)





; =================================
; =================================
; ======= 3/ Lease and keys =======
; =================================
; =================================

_TLB_ALeaseLostWithACopyIsRefused() {
	_TRM_Committed(Body)
	Body(Fix) {
		; The last comparison of a full reading verifies the stored old copy.
		Compared := { count: 0, last: 0 }, State := { lost: false }
		Compare(This, Args*) {
			Compared.count += 1
			if Compared.count == Compared.last
				State.lost := true
			return _TRS_Real(This, Args*)
		}
		Owned(This, Bundle, Asked) {
			if !State.lost
				return _TRS_Real(This, Bundle, Asked)
			State.lost := false
			return false
		}
		Read() => _TRM_Told(_TRM_Images(Fix, Fix.first))
		AssertEqual("1:old first|1:new first", _TRS_While(_ConfigTransitionSnapshotMatches, Compare, Read))
		Compared.last := Compared.count, Compared.count := 0
		AssertEqual("no images: 0", _TRS_While(_ConfigTransitionSnapshotMatches, Compare,
			() => _TRS_While(_ConfigWriteLeaseSelectOwner, Owned, Read)), "the lease is asked as soon as the copy is read")
		AssertFalse(State.lost, "the loss was seen")
	}
}
Test("recovery images: a lease lost while a copy is read refuses both sides (recovery-images-copy-lease)",
	_TLB_ALeaseLostWithACopyIsRefused)

_TLB_AKeyThatIsNoTextIsRefused() {
	; Asked for the second file: its own key, then the key of each recorded file.
	static KEYS := 3
	_TRM_Committed(Body)
	Body(Fix) {
		loop KEYS {
			Fault := _TRS_Fault(A_Index), Inside := { calls: 0 }
			AssertEqual("no images: 0", _TLB_WithOddKey(Fault, Inside,
				() => _TRM_Told(_TRM_Images(Fix, Fix.second))), "key " . A_Index)
			AssertTrue(Fault.struck, "key " . A_Index . " is made")
		}
	}
}
Test("recovery images: a key that is no text is refused, not raised (recovery-images-odd-key)",
	_TLB_AKeyThatIsNoTextIsRefused)

; One key made by the reading itself, not by a lease or a port call, is an object.
_TLB_WithOddKey(Fault, Inside, Body) {
	Key(This, Path) {
		return !Inside.calls && _TRS_Strikes(Fault) ? {} : _TRS_Real(This, Path)
	}
	Owned(This, Bundle, Asked) {
		Inside.calls += 1
		try return _TRS_Real(This, Bundle, Asked)
		finally Inside.calls -= 1
	}
	return _TRM_WatchingCalls(Inside, () => _TRS_While(_ConfigWriteLeaseSelectOwner, Owned,
		() => _TRS_While(FileReadActivityKey, Key, Body)))
}

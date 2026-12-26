; tests/unit/layouts/engine/keylayout/test_custody_acquisition_behaviour.ahk

; ==============================================================================
; MODULE: Download Acquisition Behavior
; DESCRIPTION:
; What a download owner holds while it is created, when its creation breaks at
; one of its native steps, and how one of its handle slots is closed.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include custody_behaviour_support.ahk





; ===========================
; ===========================
; ======= 1/ Creation =======
; ===========================
; ===========================

_RGC_Paths() {
	Err := _CRB_Caught(() => _LayoutRegistryDownload(""))
	AssertEqual("ValueError", Type(Err), "an empty stage path")
	AssertContains(Err.Message, "A registry download")
	Dir := _CRB_TempDir(), Previous := A_WorkingDir
	try {
		SetWorkingDir(Dir)
		Owner := _LayoutRegistryDownload("bare.download")
		AssertEqual(FSResolveDirectoryPath(RTrim(Dir, "\")) . "\bare.download", Owner.Path)
		Owner.Retired := true
		AssertTrue(Owner.Remove())
	} finally {
		SetWorkingDir(Previous)
		DirDelete(Dir, true)
	}
}
Test("layout registry acquisition: a stage path is required and resolved from the working folder", _RGC_Paths)

_RGC_OccupiedReentry() {
	Dir := _CRB_TempDir(), Seen := []
	Stand(Real, Token) {
		if !Seen.Length {
			Seen.Push("")
			Seen[1] := LayoutRegistry_RetireDownloads()
		}
		return Real(Token)
	}
	try {
		_CRB_Write(Dir . "x.download", "foreign")
		_RGC_Hooked(FileReadActivityLeave, Stand, () => _CRB_AssertRefused("Cannot acquire",
			() => _LayoutRegistryDownload(Dir . "x.download"), "an occupied stage"))
		AssertEqual(1, Seen.Length)
		AssertFalse(Seen[1], "a failed acquisition is debt until its pin is released")
		AssertTrue(LayoutRegistry_PrepareShutdown())
	} finally DirDelete(Dir, true)
}
Test("layout registry acquisition: a cleanup reentering a refused creation waits for it", _RGC_OccupiedReentry)

; Creates a stage whose pin opens and whose read activity then refuses it once;
; Discard, when given, stands around the removal. Returns the log lines.
_RGC_BrokenCreation(Stage, Discard := 0) {
	Broken := false
	Bind(Real, Token, Handle) {
		if Broken
			return Real(Token, Handle)
		Broken := true
		throw Error("expected bind failure")
	}
	Create() => _RGC_Hooked(FileReadActivityBind, Bind, () => _CRB_AssertRefused("expected bind failure",
		() => _LayoutRegistryDownload(Stage), "the first failure is the one raised"))
	if !Discard
		return _CRB_Logged(Create)
	return _CRB_Logged(() => _RGC_Hooked(_LayoutRegistryDownloadDiscardNative, Discard, Create))
}

_RGC_BrokenRemoved() {
	Dir := _CRB_TempDir(), Before := _LayoutRegistryDownloadOwners().Count
	try {
		Lines := _RGC_BrokenCreation(Dir . "x.download")
		AssertFalse(FileExist(Dir . "x.download"), "the stage it created is removed")
		AssertEqual(Before, _LayoutRegistryDownloadOwners().Count)
		AssertFalse(FileReadActivityBusy(FSResolveDirectoryPath(RTrim(Dir, "\")) . "\x.download"))
		AssertFalse(_CRB_HasLine(Lines, "Stage acquisition"), "a complete cleanup reports nothing")
	} finally DirDelete(Dir, true)
}
Test("layout registry acquisition: a creation that breaks after opening removes its stage", _RGC_BrokenRemoved)

_RGC_BrokenRetained() {
	Dir := _CRB_TempDir()
	try {
		Lines := _RGC_BrokenCreation(Dir . "x.download", (Real, Owner) => false)
		AssertTrue(_CRB_HasLine(Lines, "Stage acquisition retained native cleanup", "x.download"))
		AssertFalse(_CRB_HasLine(Lines, "Stage acquisition cleanup failed"))
		AssertTrue(LayoutRegistry_RetireDownloads(), "the retained stage is retired later")
		AssertFalse(FileExist(Dir . "x.download"))
		Breaks(Real, Owner) {
			throw Error("expected discard failure")
		}
		Lines := _RGC_BrokenCreation(Dir . "y.download", Breaks)
		AssertTrue(_CRB_HasLine(Lines, "Stage acquisition cleanup failed: expected discard failure."))
		AssertTrue(LayoutRegistry_RetireDownloads())
		AssertFalse(FileExist(Dir . "y.download"))
	} finally DirDelete(Dir, true)
}
Test("layout registry acquisition: a creation that cannot clean up says what it kept", _RGC_BrokenRetained)

_RGC_NothingOpened() {
	Dir := _CRB_TempDir(), Owners := _LayoutRegistryDownloadOwners(), Known := Map()
	for Owner in Owners
		Known[Owner] := true
	Stand(Real, Path) {
		throw Error("expected activity failure")
	}
	Create() => _RGC_Hooked(FileReadActivityEnter, Stand, () => _CRB_AssertRefused("expected activity failure",
		() => _LayoutRegistryDownload(Dir . "x.download"), "no reader, no stage"))
	try {
		Lines := _CRB_Logged(Create)
		AssertFalse(_CRB_HasLine(Lines, "Stage acquisition cleanup failed"), "cleanup copes with a missing pin")
		AssertFalse(FileExist(Dir . "x.download"))
	} finally {
		Added := []
		for Owner in Owners
			if !Known.Has(Owner)
				Added.Push(Owner)
		for Owner in Added
			Owners.Delete(Owner)
		DirDelete(Dir, true)
	}
}
Test("layout registry acquisition: a creation that never opened cleans up without failing", _RGC_NothingOpened)





; ===============================
; ===============================
; ======= 2/ Handle slots =======
; ===============================
; ===============================

_RGC_Published(Owner, Dir) {
	AssertEqual(Owner.Pin.Handle, _RGC_ActivityHandle(Owner.Pin), "the pin is named to its read activity")
	Owner.ReadText(16)
	AssertEqual(Owner.Claim.Handle, _RGC_ActivityHandle(Owner.Claim), "and so is the claim")
}
Test("layout registry acquisition: each live handle is bound to its read activity",
	() => _RGC_WithOwner(_RGC_Published))

_RGC_Interrupted(Owner, Dir) {
	Pin := Owner.Pin
	; A non-numeric access right stops the opening between its publication and its return.
	AssertTrue(IsObject(_CRB_Caught(() => Owner._Open("unreadable", 3, 3))))
	AssertTrue(Owner.Pin == Pin, "only the creation opening is the pin")
	AssertEqual(-1, Owner.Claim.Handle, "an interrupted opening holds no handle")
	AssertFalse(Owner._Close(Owner.Claim), "and stays debt until the opening returns")
	Owner.Claim.OpeningReturned := true
}
Test("layout registry acquisition: an interrupted opening is recorded as debt",
	() => _RGC_WithOwner(_RGC_Interrupted))

_RGC_NoIdleGap(Owner, Dir) {
	Busy := []
	Stand(Real, Path) {
		Busy.Push(FileReadActivityBusy(Path))
		return Real(Path)
	}
	_RGC_Hooked(FileReadActivityEnter, Stand, () => Owner.ReadText(16))
	AssertEqual(1, Busy.Length)
	AssertTrue(Busy[1], "the claim is announced while the pin is still announced")
}
Test("layout registry acquisition: a file is never announced idle between pin and claim",
	() => _RGC_WithOwner(_RGC_NoIdleGap))

_RGC_CloseRules(Owner, Dir) {
	Calls := 0
	Count(Real, Slot) {
		Calls += 1
		return true
	}
	AssertTrue(Owner._Close(0), "no slot, nothing to close")
	_RGC_Hooked(_LayoutRegistryDownloadCloseNative, Count,
		() => AssertTrue(Owner._Close({Handle: -1, OpeningReturned: true, Activity: 0})))
	AssertEqual(0, Calls, "a closed handle is not closed again")
	_RGC_Hooked(_LayoutRegistryDownloadCloseNative, Count,
		() => AssertFalse(Owner._Close({Handle: 4321, OpeningReturned: true, Activity: 0}),
			"an answer that left the handle open is not a close"))
	Refused := {Handle: _RGC_BogusHandle(), OpeningReturned: true, Activity: 0}
	AssertFalse(_LayoutRegistryDownloadCloseNative(Refused), "the system refuses a foreign value")
	AssertEqual(_RGC_BogusHandle(), Refused.Handle)
	AssertFalse(Owner._Close(Refused))
	Pending := {Handle: -1, OpeningReturned: false, Activity: FileReadActivityEnter(Dir . "pending")}
	AssertFalse(Owner._Close(Pending), "an opening that has not returned")
	AssertTrue(FileReadActivityBusy(Dir . "pending"))
	Pending.OpeningReturned := true
	AssertTrue(Owner._Close(Pending))
	AssertEqual(0, Pending.Activity, "a released slot keeps no activity")
	AssertFalse(FileReadActivityBusy(Dir . "pending"))
}
Test("layout registry acquisition: a slot closes only on a real acknowledgment",
	() => _RGC_WithOwner(_RGC_CloseRules))

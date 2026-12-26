; tests/unit/layouts/engine/keylayout/test_custody_claim_behaviour.ahk

; ==============================================================================
; MODULE: Download Claim Behavior
; DESCRIPTION:
; The exclusive handle a retired download is read, published and removed by:
; when it is kept, reopened or refused, and what a refused step leaves owned.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include custody_behaviour_support.ahk





; ============================
; ============================
; ======= 1/ The claim =======
; ============================
; ============================

_RGC_Kept(Owner, Dir) {
	Owner.ReadText(16)
	First := Owner.Claim, Handle := First.Handle
	Owner.ReadText(16)
	AssertTrue(Owner.Claim == First, "a verified claim is reused")
	AssertEqual(Handle, Owner.Claim.Handle)
	Foreign := _RGC_OpenForeign(Owner.Path, 0x80000000, 7)
	AssertEqual(-1, Foreign, "nobody else can read a claimed file")
	AssertTrue(Owner._Close(Owner.Claim))
	AssertEqual("", Owner.ReadText(16), "a closed claim is opened again")
	AssertTrue(Owner.Claim.Handle != -1)
}
Test("layout registry claim: one exclusive handle serves every read", () => _RGC_WithOwner(_RGC_Kept))

_RGC_Contended(Owner, Dir) {
	Foreign := _RGC_OpenForeign(Owner.Path, 0x80000000, 7)
	AssertTrue(Foreign != -1)
	try AssertFalse(Owner._Claim(), "a file another reader holds cannot be claimed")
	finally _RGC_CloseForeign(Foreign)
	AssertEqual("", Owner.ReadText(16), "and can be once it lets go")
}
Test("layout registry claim: a shared reader defers the claim", () => _RGC_WithOwner(_RGC_Contended))

_RGC_Vanished(Owner, Dir) {
	Pin := Owner.Pin
	Stand(Real, Slot) {
		Ack := Real(Slot)
		if Slot == Pin
			FileDelete(Dir . "x.download")
		return Ack
	}
	_RGC_Hooked(_LayoutRegistryDownloadCloseNative, Stand, () => AssertFalse(Owner.ReadText(16)))
	AssertFalse(FileExist(Dir . "x.download"), "claiming opens, it never creates")
	; The staged object is gone: nothing is left for the disposition.
	Owner.DispositionCommitted := true
}
Test("layout registry claim: a vanished stage is not recreated", () => _RGC_WithOwner(_RGC_Vanished))

_RGC_Unpinned(Owner, Dir) {
	AssertTrue(Owner._Close(Owner.Pin))
	Calls := 0
	Stand(Real, Handle) {
		Calls += 1
		return Real(Handle)
	}
	_RGC_Hooked(FSHandleSnapshot, Stand, () => AssertFalse(Owner.ReadText(16)))
	AssertEqual(0, Calls, "a closed pin has no identity to read")
	AssertFalse(Owner.Publish(Dir . "out"), "and nothing to publish")
	AssertFalse(FileExist(Dir . "out"))
	Owner.DispositionCommitted := true
}
Test("layout registry claim: without its pin a download proves no identity", () => _RGC_WithOwner(_RGC_Unpinned))

_RGC_SilentSnapshot(Owner, Dir) {
	Deaf(Real, Handle) => Map()
	_RGC_Hooked(FSHandleSnapshot, Deaf, () => AssertFalse(Owner._Claim(), "no identity for the pin"))
	AssertFalse(IsObject(Owner.Expected))
	DeafClaim(Real, Handle) => IsObject(Owner.Claim) && Handle == Owner.Claim.Handle ? Map() : Real(Handle)
	_RGC_Hooked(FSHandleSnapshot, DeafClaim, () => AssertFalse(Owner._Claim(), "no identity for the claim"))
	AssertTrue(Owner._Claim())
}
Test("layout registry claim: an unstated identity is refused", () => _RGC_WithOwner(_RGC_SilentSnapshot))

_RGC_OtherIdentity(Owner, Dir) {
	Real := FSHandleSnapshot(Owner.Pin.Handle)
	Owner.Expected := Real.Clone()
	Owner.Expected["size"] += 1
	AssertFalse(Owner._Claim(), "a file that is not the staged one")
	AssertEqual(-1, Owner.Claim.Handle, "its handle is released")
	Owner.Expected := Real
}
Test("layout registry claim: a different file is released unread", () => _RGC_WithOwner(_RGC_OtherIdentity))

_RGC_RefusedRelease(Owner, Dir) {
	Owner.Expected := FSHandleSnapshot(Owner.Pin.Handle)
	Stale := {Handle: _RGC_BogusHandle(), Validated: false, OpeningReturned: true, Activity: 0}
	Owner.Claim := Stale
	AssertFalse(Owner._Claim(), "a claim that will not close is not replaced")
	AssertTrue(Owner.Claim == Stale)
	Owner.Claim := 0
	Pin := Owner.Pin
	Stand(Real, Slot) => Slot == Pin ? false : Real(Slot)
	_RGC_Hooked(_LayoutRegistryDownloadCloseNative, Stand,
		() => AssertFalse(Owner._Claim(), "a pin that will not close blocks the claim"))
	AssertEqual(-1, Owner.Claim.Handle, "the announced claim holds no handle yet")
}
Test("layout registry claim: a refused close blocks the next opening", () => _RGC_WithOwner(_RGC_RefusedRelease))

_RGC_BrokenOpening(Owner, Dir) {
	Stage := Owner.Path, Reads := 0
	ReadPath(Self) {
		Reads += 1
		; The second read is the native opening: a non-string stops it midway.
		return Reads == 2 ? {} : Stage
	}
	Owner.DefineProp("Path", {Get: ReadPath})
	try AssertTrue(IsObject(_CRB_Caught(() => Owner._Claim())))
	finally {
		Owner.DeleteProp("Path")
		Owner.Path := Stage
	}
	AssertFalse(Owner._Close(Owner.Claim), "an opening that never returned stays owned")
	Owner.Claim.OpeningReturned := true
}
Test("layout registry claim: an interrupted claim stays debt", () => _RGC_WithOwner(_RGC_BrokenOpening))





; ===========================================
; ===========================================
; ======= 2/ Read, publish and remove =======
; ===========================================
; ===========================================

_RGC_Bounds(Owner, Dir) {
	_CRB_Write(Dir . "x.download", "a")
	Err := _CRB_Caught(() => Owner.ReadText(0))
	AssertContains(Err.Message, "positive byte bound")
	AssertEqual("a", Owner.ReadText(1), "one byte is a bound")
	Kept := Owner.Claim
	Owner.Claim := {Handle: _RGC_BogusHandle(), Validated: true, OpeningReturned: true, Activity: 0}
	try AssertFalse(Owner.ReadText(1), "a file that cannot be rewound is not read")
	finally Owner.Claim := Kept
}
Test("layout registry claim: a read is bounded and starts from the first byte", () => _RGC_WithOwner(_RGC_Bounds))

_RGC_Committed(Owner, Dir) {
	Owner.DispositionCommitted := true
	_CRB_AssertRefused("already committed its disposition", () => Owner.ReadText(16), "read")
	_CRB_AssertRefused("already committed its disposition", () => Owner.Publish(Dir . "out"), "publish")
}
Test("layout registry claim: a committed download is neither read nor published",
	() => _RGC_WithOwner(_RGC_Committed))

_RGC_Destination(Owner, Dir) {
	_CRB_Write(Dir . "x.download", "payload")
	Err := _CRB_Caught(() => Owner.Publish(""))
	AssertEqual("ValueError", Type(Err))
	AssertContains(Err.Message, "A registry index publication")
	Other := _CRB_TempDir(), Previous := A_WorkingDir
	try {
		SetWorkingDir(Other)
		AssertTrue(Owner.Publish("published-index.json"))
		AssertEqual("payload", _CRB_Read(Other . "published-index.json"), "a bare name is in the working folder")
		Names := ""
		Loop Files Other . "*", "F"
			Names .= A_LoopFileName . ";"
		AssertEqual("published-index.json;", Names, "under exactly that name")
		AssertFalse(FileExist(Dir . "x.download"))
	} finally {
		SetWorkingDir(Previous)
		DirDelete(Other, true)
	}
}
Test("layout registry claim: publication takes the exact resolved name", () => _RGC_WithOwner(_RGC_Destination))

_RGC_MissingFolder(Owner, Dir) {
	_CRB_AssertRefused("does not exist", () => Owner.Publish(Dir . "missing\out"), "an absent destination folder")
	AssertTrue(FileExist(Dir . "x.download") != "", "the download is still there")
}
Test("layout registry claim: publication needs an existing folder", () => _RGC_WithOwner(_RGC_MissingFolder))

; Refuses the close of the claim once its disposition is committed.
_RGC_WithClaimCloseRefused(Owner, Body) {
	Stand(Real, Slot) => Slot == Owner.Claim && Owner.DispositionCommitted ? false : Real(Slot)
	_RGC_Hooked(_LayoutRegistryDownloadCloseNative, Stand, Body)
}

_RGC_UnclosedPublish(Owner, Dir) {
	_RGC_WithClaimCloseRefused(Owner,
		() => AssertFalse(Owner.Publish(Dir . "out"), "an open claim is not a finished publication"))
	AssertFalse(Owner.Removed)
}
Test("layout registry claim: a publication waits for its close", () => _RGC_WithOwner(_RGC_UnclosedPublish))

_RGC_UnclosedRemove(Owner, Dir) {
	_RGC_WithClaimCloseRefused(Owner, () => AssertFalse(Owner.Remove()))
	AssertTrue(_LayoutRegistryDownloadOwners().Has(Owner), "it stays owned")
	AssertFalse(Owner.Removed)
}
Test("layout registry claim: a removal waits for its close", () => _RGC_WithOwner(_RGC_UnclosedRemove))

_RGC_NativeAnswers(Owner, Dir) {
	Foreign := {Claim: {Handle: _RGC_BogusHandle()}, DispositionCommitted: false}
	AssertFalse(_LayoutRegistryDownloadDiscardNative(Foreign), "a refused deletion")
	AssertFalse(_LayoutRegistryDownloadPublishNative(Foreign, Dir . "out"), "a refused rename")
	AssertFalse(Foreign.DispositionCommitted)
	AssertTrue(Owner._Claim())
	AssertTrue(_LayoutRegistryDownloadDiscardNative(Owner))
	AssertTrue(Owner.DispositionCommitted, "an accepted deletion is recorded")
}
Test("layout registry claim: only an accepted disposition is recorded", () => _RGC_WithOwner(_RGC_NativeAnswers))

_RGC_Forgotten(Owner, Dir) {
	Owner.RequestRetirement := () => true
	AssertTrue(Owner.Remove())
	AssertEqual(0, Owner.RequestRetirement, "a removed download drops its request")
	Owner._Forget()
	AssertTrue(Owner.Removed, "forgetting twice is harmless")
}
Test("layout registry claim: a removed download is forgotten for good", () => _RGC_WithOwner(_RGC_Forgotten))

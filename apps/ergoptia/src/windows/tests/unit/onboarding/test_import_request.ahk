; tests/unit/onboarding/test_import_request.ahk

; ==============================================================================
; MODULE: Onboarding Import Request Tests
; DESCRIPTION:
; The wizard's import answer across the Reload that applies the setup: it is
; taken once, dropped by a later No, and a dialog or a store that refuses can
; neither reopen it at every start nor go unreported. The Lua drivers replay the
; same cases in common/tests/lua/onboarding/import_request_contract.lua.
; ==============================================================================

#Requires AutoHotkey v2.0

; A Storage port over a Map, with refusals to order.
class _TOIR_Store {
	__New(RefuseSet := false, RefuseDelete := false) {
		this.Values := Map(), this.RefuseSet := RefuseSet, this.RefuseDelete := RefuseDelete
	}
	Set(Key, Value) {
		if this.RefuseSet
			return false
		this.Values[Key] := Value
		return true
	}
	Get(Key, DefaultValue) {
		return this.Values.Get(Key, DefaultValue)
	}
	Delete(Key) {
		if this.RefuseDelete
			return false
		if this.Values.Has(Key)
			this.Values.Delete(Key)
		return true
	}
	Record(Wanted) {
		return OnboardingImportRequest_Record(Wanted, ObjBindMethod(this, "Set"), ObjBindMethod(this, "Delete"))
	}
	Take() {
		return OnboardingImportRequest_Take(ObjBindMethod(this, "Get"), ObjBindMethod(this, "Delete"))
	}
}

_TOIR_OpensOnceAfterTheReload() {
	Store := _TOIR_Store(), State := { opened: 0 }
	Open := (*) => (State.opened += 1, true)
	Take := ObjBindMethod(Store, "Take")
	AssertFalse(OnboardingImportRequest_OpenPending(Open, Take), "nothing was asked for")
	AssertTrue(Store.Record(1))
	AssertEqual(0, State.opened, "the wizard only records the answer")
	AssertTrue(OnboardingImportRequest_OpenPending(Open, Take))
	AssertFalse(OnboardingImportRequest_OpenPending(Open, Take), "the next start opens nothing")
	AssertEqual(1, State.opened)
}
Test("onboarding import: the reloaded driver opens the import once (onboarding-import)",
	_TOIR_OpensOnceAfterTheReload)

_TOIR_ALaterNoDropsIt() {
	Store := _TOIR_Store()
	Store.Record(1)
	AssertTrue(Store.Record(0))
	AssertEqual(0, Store.Values.Count)
	AssertFalse(Store.Take())
}
Test("onboarding import: a later No drops a pending request (onboarding-import)", _TOIR_ALaterNoDropsIt)

_TOIR_RefusalsNeverRepeat() {
	Store := _TOIR_Store()
	Store.Record(1)
	AssertFalse(OnboardingImportRequest_OpenPending((*) => false, ObjBindMethod(Store, "Take")))
	AssertFalse(Store.Take(), "a dialog that did not open is not retried at every start")
	Stuck := _TOIR_Store(false, true)
	Stuck.Record(1)
	AssertFalse(Stuck.Take(), "a request that cannot be cleared would open at every start")
	AssertFalse(_TOIR_Store(true).Record(1), "a refused store is reported")
}
Test("onboarding import: refusals are reported and never repeated (onboarding-import)",
	_TOIR_RefusalsNeverRepeat)

; The opening mode is consumed by one payload, so a later opening is ordinary.
_TOIR_OpenModeIsOneShot() {
	global _HsEdWeb_OpenMode
	Saved := _HsEdWeb_OpenMode
	try {
		_HsEdWeb_OpenMode := "import"
		AssertEqual("import", _HsEdWeb_TakeOpenMode())
		AssertEqual("menu", _HsEdWeb_TakeOpenMode())
	} finally _HsEdWeb_OpenMode := Saved
}
Test("onboarding import: the editor's import mode serves one opening (onboarding-import)",
	_TOIR_OpenModeIsOneShot)

; The wizard stores its answer before the commit launches the replacement, and
; drops it when the commit is refused.
_TOIR_CommitCarriesTheAnswer() {
	Key := Identifiers.HotstringImport.REQUEST_KEY
	for Answer in [true, false] {
		; A closure captures a local, never the loop variable, which it reads unset.
		Accepted := Answer
		Store := _TOIR_Store(), State := { atCommit: "" }
		Commit := () => (State.atCommit := Store.Values.Get(Key, ""), Accepted)
		AssertEqual(Accepted, OnboardingImportRequest_AroundCommit(1, Commit, ObjBindMethod(Store, "Record")))
		AssertEqual(1, State.atCommit, "the answer is stored before the replacement can start")
		AssertEqual(Accepted, Store.Take(), "only a saved setup leaves a request")
	}
	Broken := _TOIR_Store(true)
	AssertEqual(true, OnboardingImportRequest_AroundCommit(1, () => true, ObjBindMethod(Broken, "Record")),
		"an answer that cannot be stored never holds the finished setup back")
}
Test("onboarding import: the commit carries the answer to the reloaded driver (onboarding-import)",
	_TOIR_CommitCarriesTheAnswer)

_TOIR_OnlyARefusalIsLogged() {
	Kept := _TOIR_Store(), Broken := _TOIR_Store(true)
	Failure := "The import answer could not be stored"
	AssertEqual(0, _OBLOG_Count(_OBLOG_Capture(() => Kept.Record(1)), Failure), "a stored answer reports nothing")
	AssertEqual(1, _OBLOG_Count(_OBLOG_Capture(() => Broken.Record(1)), Failure), "a lost answer is logged")
}
Test("onboarding import: only a refused store is logged (onboarding-import)", _TOIR_OnlyARefusalIsLogged)

_TOIR_Level(Lines, Level, Text) {
	Count := 0
	for Line in Lines
		if InStr(Line, Level) && InStr(Line, Text)
			Count += 1
	return Count
}

; The log is all that says why the wizard's import did or did not appear.
_TOIR_OpeningIsTraced() {
	Lines := _OBLOG_Capture(() => OnboardingImportRequest_OpenPending((*) => true, () => true))
	AssertEqual(1, _TOIR_Level(Lines, "START", "Opening the import asked for in the setup wizard"))
	AssertEqual(1, _TOIR_Level(Lines, "SUCCESS", "The import dialog opened."))
	AssertEqual(0, _TOIR_Level(Lines, "ERROR", "could not be opened"))
	Lines := _OBLOG_Capture(() => OnboardingImportRequest_OpenPending((*) => false, () => true))
	AssertEqual(1, _TOIR_Level(Lines, "ERROR",
		"The import dialog asked for in the setup wizard could not be opened."))
	AssertEqual(0, _TOIR_Level(Lines, "SUCCESS", "The import dialog opened."))
	Stuck := _TOIR_Store(false, true)
	Stuck.Record(1)
	Lines := _OBLOG_Capture(() => Stuck.Take())
	AssertEqual(1, _TOIR_Level(Lines, "ERROR", "The pending import could not be cleared, so it is not opened."))
}
Test("onboarding import: the opening and its refusals are logged (onboarding-import)", _TOIR_OpeningIsTraced)

; The gallery of the widgets is asked for the same way, under a request of its own.
_TOIR_TheGalleryIsAnotherRequest() {
	Store := _TOIR_Store(), State := { opened: 0 }
	Set := ObjBindMethod(Store, "Set"), Get := ObjBindMethod(Store, "Get"), Delete := ObjBindMethod(Store, "Delete")
	AssertTrue(OnboardingWidgetsRequest_Record(1, Set, Delete))
	AssertFalse(Store.Take(), "it is not the import")
	Open := (*) => (State.opened += 1, true), Take := () => OnboardingWidgetsRequest_Take(Get, Delete)
	AssertTrue(OnboardingWidgetsRequest_OpenPending(Open, Take))
	AssertFalse(OnboardingWidgetsRequest_OpenPending(Open, Take), "the next start opens nothing")
	AssertEqual(1, State.opened)
	OnboardingWidgetsRequest_AroundCommit(1, () => false, (Wanted) => OnboardingWidgetsRequest_Record(Wanted, Set, Delete))
	AssertFalse(Take.Call(), "a refused setup leaves no request")
}
Test("onboarding widgets: the gallery is asked for under its own request (onboarding-widgets)",
	_TOIR_TheGalleryIsAnotherRequest)

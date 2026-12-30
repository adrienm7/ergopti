; tests/unit/settings/engine/migration/boot/test_boot_recovery.ahk

; ==============================================================================
; MODULE: Config Boot Recovery Permission
; DESCRIPTION:
; An unfinished save left a journal beside config.toml. The recovery may write
; only when the file and both recorded images are ones this build understands,
; and only the two recorded images may be put back.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Admitted Files =======
; =================================
; =================================

; Records an unfinished save of Next, or a removal when Next is empty.
_MBV_Journal(World, Next) {
	Spec := Next == "" ? Map("path", World.path, "new_present", 0, "new_content", "")
		: ConfigTransitionPresentTarget(World.path, Next)
	AssertEqual("prepared", ConfigTransitionPrepare(World.locator, [Spec], ConfigTransitionProductionPort())["kind"])
}

_MBV_Capture(World) {
	return ConfigMigrateBoot(World.path, "capture_recovery", World.locator, World.bundle)
}

_MBV_AdmitsBothImages() {
	Oldest := "[_meta]`nschema_version = " . ConfigMigrateShippedRegistry()["oldest"] . "`n"
	Next := _MJM_Current("extra = 1`n")
	for Row in [["prepared", _MJM_Current(), false], ["ready", _MJM_Current(), true],
		["owned", _MJM_Current(), true], ["older", Oldest, false]] {
		State := Row[1], Source := Row[2]
		_MBS_Owned(Source, Body, Row[3])
	}
	Body(World) {
		if State == "owned"
			_MBS_Take(World)
		_MBV_Journal(World, Next)
		Guard := _MBV_Capture(World)
		AssertTrue(HasMethod(Guard, "Call"), State . ": the recovery is admitted")
		for Now in [Source, Next]
			for Then in [Source, Next]
				AssertEqual(1, Guard.Call(Now, 1, Then, 1), State)
		AssertEqual(0, Guard.Call(Source, 1, "other", 1), State . ": other bytes to write")
		AssertEqual(0, Guard.Call("other", 1, Source, 1), State . ": other bytes on disk")
		AssertEqual(0, Guard.Call(Source, 0, Source, 1), State . ": no file on disk")
	}
}
Test("config boot recovery: both recorded images may be put back, nothing else (boot-recovery-images)",
	_MBV_AdmitsBothImages)

_MBV_AdmitsARemoval() {
	_MBS_Owned(_MJM_Current(), Body)
	Body(World) {
		_MBV_Journal(World, "")
		Guard := _MBV_Capture(World)
		AssertTrue(HasMethod(Guard, "Call"), "an unfinished removal can be recovered")
		AssertEqual(1, Guard.Call(_MJM_Current(), 1, "", 0))
		AssertEqual(1, Guard.Call("", 0, _MJM_Current(), 1))
	}
}
Test("config boot recovery: an unfinished removal can be recovered (boot-recovery-removal)", _MBV_AdmitsARemoval)

; The permission is withdrawn with any fact it was given for.
_MBV_PermissionIsWithdrawn() {
	Source := _MJM_Current()
	Withdrawn(Name, Change) {
		_MBS_Owned(Source, Body)
		Body(World) {
			_MBV_Journal(World, _MJM_Current("extra = 1`n"))
			Guard := _MBV_Capture(World)
			AssertEqual(1, Guard.Call(Source, 1, Source, 1))
			Change(World)
			AssertEqual(0, Guard.Call(Source, 1, Source, 1), Name)
		}
	}
	Withdrawn("the registry changed", (World) => _MBS_RegistryChanged())
	Withdrawn("the file was taken", (World) => _MBS_Take(World))
	Withdrawn("the owner is gone", (World) => _ConfigWriteTerminalRelease(World.bundle))
	Withdrawn("the locator is not owned", (World) => _MBS_At(World.seams, _ConfigWriteLeaseSelectOwner,
		(Count, Args) => Args[2] == World.locator ? { answer: false } : 0))
	Withdrawn("writes are refused", (World) => TOML_RefuseWrites(World.path, "refused by the test"))
	Withdrawn("a publication is unsettled", (World) => _MBS_At(World.seams, _ConfigCommitOwned, (*) => { answer: true }))
}
Test("config boot recovery: the permission ends with any fact it was given for (boot-recovery-withdrawn)",
	_MBV_PermissionIsWithdrawn)





; ================================
; ================================
; ======= 2/ Refused Files =======
; ================================
; ================================

; A file refused at its first look is not recovered, whatever it became since.
_MBV_RefusedSchemasStay() {
	Oldest := ConfigMigrateShippedRegistry()["oldest"]
	for Row in [["newer", 99999], ["invalid", '"x"'], ["unsupported", Oldest - 1]] {
		Status := Row[1]
		_MBS_Owned("[_meta]`nschema_version = " . Row[2] . "`n", Body, false)
	}
	Body(World) {
		AssertTrue(FSWriteDurable(World.path, _MJM_Current()))
		_MBV_Journal(World, _MJM_Current("extra = 1`n"))
		AssertEqual(0, _MBV_Capture(World), Status)
		AssertTrue(FSUtf8ExactMatches(World.path, _MJM_Current()))
	}
}
Test("config boot recovery: a file refused for its schema is not recovered (boot-recovery-schema)",
	_MBV_RefusedSchemasStay)

; A boot that lost its file refuses it for the session, even once nothing else does.
_MBV_RefusedBootStays() {
	_MJM_Owned(_MJM_Current(), Body, false)
	Body(Path, Locator, Bundle) {
		World := { path: Path, locator: Locator, bundle: Bundle, seams: _TXM_Seams() }
		_ConfigWriteTerminalRelease(Bundle)
		try {
			_MBS_Once(World.seams, LoggerSuccess, 1, () => TOML_RefuseWrites(Path, "refused by the test"))
			AssertEqual("failed", ConfigMigrateBoot(Path)["status"])
		} finally World.seams.Restore()
		_TOML_WriteRefusals().Delete(_TOML_WriteRefusalKey(Path))
		World.bundle := _ConfigWriteTerminalTryAcquire([Path, Locator])
		try {
			_MBV_Journal(World, _MJM_Current("extra = 1`n"))
			AssertEqual(0, _MBV_Capture(World))
		} finally _ConfigWriteTerminalRelease(World.bundle)
	}
}
Test("config boot recovery: a file whose boot failed is not recovered (boot-recovery-failed-boot)",
	_MBV_RefusedBootStays)

_MBV_JournalMustBeUnderstood() {
	_MBS_Owned(_MJM_Current(), Body)
	Body(World) {
		AssertEqual(0, _MBV_Capture(World), "no journal")
		_MBV_Journal(World, _MJM_Current("extra = 1`n"))
		World.seams.Stub(ConfigTransitionWalPath, _TXM_Thrower("the journal broke"))
		AssertEqual(0, _MBV_Capture(World), "a journal that raises")
		_MBS_Restore(World)
		_MBS_At(World.seams, _ConfigCommitOwned, (*) => { answer: true })
		AssertEqual(0, _MBV_Capture(World), "an unsettled publication")
		_MBS_Restore(World)
		AssertTrue(HasMethod(_MBV_Capture(World), "Call"))
		AssertTrue(FSWriteDurable(World.path, _MJM_Current("outside = 1`n")))
		AssertEqual(0, _MBV_Capture(World), "a file that is neither recorded image")
	}
	_MBS_Owned(_MJM_Current(), Newer)
	Newer(World) {
		_MBV_Journal(World, "[_meta]`nschema_version = 99999`n")
		AssertEqual(0, _MBV_Capture(World), "a recorded image of a newer schema")
	}
}
Test("config boot recovery: a journal that is not understood admits nothing (boot-recovery-journal)",
	_MBV_JournalMustBeUnderstood)

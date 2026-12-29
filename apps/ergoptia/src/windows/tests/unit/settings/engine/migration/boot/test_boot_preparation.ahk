; tests/unit/settings/engine/migration/boot/test_boot_preparation.ahk

; ==============================================================================
; MODULE: Config Boot Preparation
; DESCRIPTION:
; The first look at config.toml, before anything may change it: what it answers,
; why it refuses a file, and what an owner or a cold recovery may prepare again.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ First Look =======
; =============================
; =============================

; Runs Act before the Nth look at one path; other paths are not counted.
_MBC_OnLook(Seams, Path, Nth, Act) {
	Looks := 0
	Hook(Count, Args) {
		if Args[1] == Path {
			Looks += 1
			if Looks == Nth
				Act()
		}
	}
	_MBS_At(Seams, FSPathIsAdmissible, Hook)
}

; Runs Act(Label, Count) as a timed stage of the preparation ends.
_MBC_OnStage(Seams, Act) {
	Hook(Count, Args) {
		Act(Args[1], Count)
	}
	_MBS_At(Seams, PerfStage_End, Hook)
}

_MBC_StagesAreTimed() {
	_MJM_With(_MJM_Current(), Body)
	Body(Path, Dir) {
		Seams := _TXM_Seams(), Started := 0, Ended := ""
		try {
			Seams.Stub(PerfStage_Begin, (*) => ++Started)
			Seams.Stub(PerfStage_End, (Label, Ticks, *) => (Ended .= Label . "@" . Ticks . " ", 0))
			ConfigMigrateBoot(Path, "prepare")
		} finally Seams.Restore()
		AssertEqual("ConfigMigrate.row_load_registry@1 ConfigMigrate.row_compare_and_shadow@2 "
			. "ConfigMigrate.registry_deep_compare@3 ConfigMigrate.row_read_image@4 "
			. "ConfigMigrate.registry_deep_compare@6 ConfigMigrate.row_classify_image@5 ", Ended)
	}
}
Test("config boot preparation: each stage is timed from its own start (boot-prepare-stages)", _MBC_StagesAreTimed)

; The first look at Source refuses it for Reason. Change(Seams, Path) prepares the
; failure and may return a file handle to hold meanwhile.
_MBC_Refused(Name, Source, Reason, Change := 0) {
	_MJM_With(Source, Body)
	Body(Path, Dir) {
		Seams := _TXM_Seams(), Held := Change ? Change(Seams, Path) : 0
		try AssertEqual(0, ConfigMigrateBoot(Path, "prepare"), Name)
		finally {
			Seams.Restore(), _MBS_Repair(), _MBS_RegistryChanged(false)
			if Held is File
				Held.Close()
		}
		AssertEqual(Reason, TOML_WriteRefusal(Path), Name)
		if Source != "absent"
			AssertTrue(FSUtf8ExactMatches(Path, Source), Name . ": the file is untouched")
		AssertEqual(0, ConfigMigrateBoot(Path, "prepare_owned", , 0), Name . ": nobody may own it")
		_RCA_Refuses(() => ConfigMigrateBoot(Path), "Configuration boot requires its exact prepared source")
	}
}

_MBC_FirstLookRefusals() {
	Source := _MJM_Current(), Registry := "The default registry does not match its native source"
	Unread := "The exact configuration source could not be classified"
	Unclassified := "The canonical configuration source could not be classified"
	_MBC_Refused("a file held by another program", Source, Unread, (Seams, Path) => FileOpen(Path, "r-rwd"))
	_MBC_Refused("a file that is no TOML", "[open`n", Unclassified)
	_MBC_Refused("a file that appears between its two looks", "absent", Unread,
		(Seams, Path) => _MBC_OnLook(Seams, Path, 2, () => FSWriteDurable(Path, Source)))
	_MBC_Refused("a registry changed once compared", Source, Registry,
		(Seams, Path) => _MBC_OnStage(Seams, AfterCompare))
	AfterCompare(Label, Count) {
		if Label == "ConfigMigrate.row_compare_and_shadow"
			_MBS_RegistryChanged()
	}
	_MBC_Refused("a registry changed only while the file is classified", Source, Unclassified,
		(Seams, Path) => _MBC_OnStage(Seams, WhileClassified))
	WhileClassified(Label, Count) {
		if Label == "ConfigMigrate.row_read_image" || Label == "ConfigMigrate.row_classify_image"
			_MBS_RegistryChanged(Label == "ConfigMigrate.row_read_image")
	}
	_MBC_Refused("native owners withdrawn only while the file is read", Source, Unread, WhileRead)
	WhileRead(Seams, Path) {
		_MBC_OnStage(Seams, (Label, Count) => Label == "ConfigMigrate.registry_deep_compare" ? _MBS_Withdraw()
			: Label == "ConfigMigrate.row_read_image" ? _MBS_Repair() : 0)
	}
}
Test("config boot preparation: a first look refuses a file for its exact cause (boot-prepare-refusals)",
	_MBC_FirstLookRefusals)

; Files prepared from one registry share its private copy, so one scope compares it
; once; a registry replaced with its file gets a new copy.
_MBC_FilesShareOneRegistryCopy() {
	_MJM_With(_MJM_Current(), First)
	First(Path, Dir) {
		global ConfigMigrateRegistryDeepCompares
		Second := Dir . "\second.toml", Seams := _TXM_Seams()
		ConfigMigrateBoot(Path, "prepare"), ConfigMigrateBoot(Second, "prepare")
		Before := ConfigMigrateRegistryDeepCompares
		ConfigMigrateWithRegistryProof(() => (ConfigSchemaReadOnlyStatus(Path), ConfigSchemaReadOnlyStatus(Second)))
		AssertEqual(1, ConfigMigrateRegistryDeepCompares - Before, "one comparison serves both files")
		try {
			_MBS_RegistryChanged()
			_MBS_At(Seams, ConfigRegistryPristineFor, (*) => { answer: ManifestCloneValue(ConfigMigrateShippedRegistry()) })
			AssertTrue(ConfigMigrateBoot(Dir . "\third.toml", "prepare") is Map, "the replaced registry is admitted")
		} finally Seams.Restore(), _MBS_RegistryChanged(false)
		AssertTrue(ConfigMigrateBoot(Dir . "\fourth.toml", "prepare") is Map, "and so is the one put back")
	}
}
Test("config boot preparation: files share one private registry copy (boot-prepare-shared-copy)",
	_MBC_FilesShareOneRegistryCopy)





; ====================================
; ====================================
; ======= 2/ Owned Preparation =======
; ====================================
; ====================================

_MBC_TextIsClassifiedOnce() {
	Oldest := ConfigMigrateShippedRegistry()["oldest"]
	for Name, Version in Map("current", ConfigMigrateCurrentVersion(), "migrate", Oldest, "newer", 99999,
		"invalid", '"x"', "unsupported", Oldest - 1) {
		Kind := Name, Admitted := Name == "current"
		_MBS_Owned("[_meta]`nschema_version = " . Version . "`n", Body, false)
	}
	Body(World) {
		Seen := {}
		_MBS_Count(World.seams, ConfigMigrateClassify, Seen, "classified")
		Answer := ConfigMigrateBoot(World.path, "prepare_owned", , World.bundle)
		AssertEqual(Admitted, Answer is Map, Kind . ": only a current file may be owned")
		AssertEqual(0, Seen.classified, Kind . ": the text was already classified")
		if !Admitted
			AssertEqual(0, Answer)
	}
}
Test("config boot preparation: an unchanged text is classified once (boot-prepare-classified-once)",
	_MBC_TextIsClassifiedOnce)

_MBC_Owned(World) {
	return HasMethod(ConfigMigrateBoot(World.path, "capture_transition",
		Map("present", 1, "content", _MJM_Current()), World.bundle), "Call")
}

_MBC_OwnedPreparationRefusals() {
	Source := _MJM_Current("Label = 1`n")
	_MBS_Owned(Source, Ready)
	Ready(World) {
		Refused(Name) {
			AssertEqual(0, ConfigMigrateBoot(World.path, "prepare_owned", , World.bundle), Name)
			_MBS_Restore(World)
			AssertFalse(_MBC_Owned(World), Name . ": the file is not taken")
		}
		Lock := FileOpen(World.path, "r-rwd")
		try AssertEqual(0, ConfigMigrateBoot(World.path, "prepare_owned", , World.bundle), "a file that cannot be read")
		finally Lock.Close()
		_MBS_Once(World.seams, _ConfigWriteLeaseSelectOwner, 2, () => { answer: false })
		Refused("the owner is lost as the preparation ends")
		_MBS_Once(World.seams, _ConfigMigrateDeepCompareOwnerCount, 3, () => _MBS_RegistryChanged())
		Refused("the registry changes as the preparation ends")
		AssertTrue(FSWriteDurable(World.path, "[_meta]`nschema_version = 99999`n"))
		Refused("a newer file")
		AssertTrue(FSWriteDurable(World.path, Source))
		Answer := ConfigMigrateBoot(World.path, "prepare_owned", , World.bundle)
		AssertEqual("current/0/2", Answer["status"] . "/" . Answer["read_only"] . "/" . Answer.Count)
		AssertTrue(_MBC_Owned(World))
		AssertEqual(1, _MBS_Settle(World))
		TOML_RefuseWrites(World.path, "refused by the test")
		Refused("a file refused for the session")
	}
	_MBS_Owned(Source, Prepared, false)
	Prepared(World) {
		AssertTrue(FSWriteDurable(World.path, StrReplace(Source, "Label", "label", true)))
		AssertEqual(0, ConfigMigrateBoot(World.path, "prepare_owned", , World.bundle),
			"bytes that changed in letter case only since the first look")
		AssertTrue(FSWriteDurable(World.path, Source))
		_MBS_Take(World)
		_ConfigWriteTerminalRelease(World.bundle)
		Other := _ConfigWriteTerminalTryAcquire([World.path, World.locator])
		try AssertEqual(0, ConfigMigrateBoot(World.path, "prepare_owned", , Other), "a file another owner took")
		finally _ConfigWriteTerminalRelease(Other)
	}
}
Test("config boot preparation: an owner takes only the file it was shown (boot-prepare-owned-refusals)",
	_MBC_OwnedPreparationRefusals)

; An owner that takes a file deleted since the boot owns its absence.
_MBC_OwnedAbsenceIsAdmitted() {
	_MBS_Owned(_MJM_Current(), Body)
	Body(World) {
		FileDelete(World.path)
		AssertEqual(0, ConfigMigrateBoot(World.path, "capture_noop"), "a booted file that vanished")
		AssertEqual("fresh-missing", ConfigMigrateBoot(World.path, "prepare_owned", , World.bundle)["status"])
		Guard := ConfigMigrateBoot(World.path, "capture_noop")
		AssertTrue(HasMethod(Guard, "Call"), "its absence is what the owner took")
		AssertEqual(1, Guard.Call("", 0))
	}
}
Test("config boot preparation: an owner may take the absence of a file (boot-prepare-owned-absence)",
	_MBC_OwnedAbsenceIsAdmitted)





; ========================================
; ========================================
; ======= 3/ After a Cold Recovery =======
; ========================================
; ========================================

; Runs Body(World) on a file first seen by the recovery of an unfinished save,
; which put its old image back.
_MBC_Recovered(Body) {
	_MJM_Owned(_MJM_Current(), Inner, false)
	Inner(Path, Locator, Bundle) {
		World := { path: Path, locator: Locator, bundle: Bundle, seams: _TXM_Seams() }
		AssertEqual("prepared", ConfigTransitionPrepare(Locator, [ConfigTransitionPresentTarget(Path,
			_MJM_Current("extra = 1`n"))], ConfigTransitionProductionPort())["kind"])
		AssertEqual("ok/recovered_old", _MJM_Why(ConfigTransitionRecoverOwned(Locator, Bundle)))
		try Body(World)
		finally _MBS_Restore(World)
	}
}

_MBC_RecoveredFileIsPreparedOnce() {
	_MBC_Recovered(Body)
	Body(World) {
		Path := World.path
		Refused(Name) {
			AssertEqual(0, ConfigMigrateBoot(Path, "prepare"), Name)
			_MBS_Restore(World)
		}
		Lock := FileOpen(Path, "r-rwd")
		try Refused("a file that cannot be read")
		finally Lock.Close()
		Hook(Count, Args) {
			_MBS_RegistryChanged(Count == 1)
		}
		_MBS_At(World.seams, _ConfigMigrateDeepCompareOwnerCount, Hook)
		Refused("a registry changed for the first check only")
		_MBS_Once(World.seams, _ConfigMigrateDeepCompareOwnerCount, 2, () => _MBS_RegistryChanged())
		Refused("a registry changed while the file is classified")
		AssertTrue(FSWriteDurable(Path, "[open`n"))
		Refused("a file that is no TOML")
		AssertTrue(FSWriteDurable(Path, _MJM_Current("outside = 1`n")))
		Result := ConfigMigrateBoot(Path, "prepare")
		AssertEqual("current/1/2", Result["status"] . "/" . Result["read_only"] . "/" . Result.Count)
		_RCA_Refuses(() => ConfigMigrateBoot(Path, "prepare"), "The configuration source was already initialized")
		_MBS_Take(World)
		AssertTrue(_MBC_Owned(World), "an owner takes the bytes the second look saw")
	}
}
Test("config boot preparation: a recovered file is looked at once more (boot-prepare-recovered)",
	_MBC_RecoveredFileIsPreparedOnce)

_MBC_RecoveredFileKeepsItsLatestLook() {
	_MBC_Recovered(Newer)
	Newer(World) {
		AssertTrue(FSWriteDurable(World.path, "[_meta]`nschema_version = 99999`n"))
		AssertEqual("newer", ConfigMigrateBoot(World.path, "prepare")["status"])
		AssertEqual("newer", ConfigSchemaReadOnlyStatus(World.path), "the later file decides")
	}
	_MBC_Recovered(Booted)
	Booted(World) {
		_ConfigWriteTerminalRelease(World.bundle)
		_MBC_OnLook(World.seams, World.path, 1, () => ConfigMigrateBoot(World.path))
		AssertEqual("current", ConfigMigrateBoot(World.path, "prepare")["status"])
		World.seams.Restore()
		AssertFalse(ConfigSchemaCanPrepareWrite(World.path), "a preparation is read-only even over a boot")
		AssertEqual("current", ConfigMigrateBoot(World.path)["status"])
		AssertTrue(ConfigSchemaCanPrepareWrite(World.path))
	}
}
Test("config boot preparation: a recovered file is judged by its latest look (boot-prepare-recovered-look)",
	_MBC_RecoveredFileKeepsItsLatestLook)

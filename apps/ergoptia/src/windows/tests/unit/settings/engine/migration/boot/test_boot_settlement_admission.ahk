; tests/unit/settings/engine/migration/boot/test_boot_settlement_admission.ahk

; ==============================================================================
; MODULE: Config Boot Settlement Admission
; DESCRIPTION:
; The last check before a taken config.toml goes back to its earlier state. Each
; fact is lost alone, at that check only, and the settlement must refuse even
; though every later look would find the fact again.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Facts Lost Alone =======
; ===================================
; ===================================

; Settles a taken file while Change(World) removes one fact. The file must stay
; owned, and the same request must settle it once the fact is back.
_MBF_Refuses(Name, Change) {
	_MBS_Owned(_MJM_Current(), Body)
	Body(World) {
		_MBS_Take(World)
		Change(World)
		AssertEqual(0, _MBS_Settle(World), Name)
		_MBS_Restore(World)
		AssertTrue(FSWriteDurable(World.path, _MJM_Current()))
		AssertTrue(_MBS_StillOwned(World), Name . ": the file is still owned")
		AssertEqual(1, _MBS_Settle(World), Name . ": the same request settles once the fact is back")
	}
}

; One fact per row: the call that reads it at the last check, and its answer.
_MBF_EveryFactIsNeeded() {
	Late(Target, Nth, Answer) => (World) => _MBS_Once(World.seams, Target, Nth, () => { answer: Answer(World) })
	_MBF_Refuses("config.toml is not owned", Late(_ConfigWriteLeaseSelectOwner, 3, (*) => false))
	_MBF_Refuses("the locator is not owned", Late(_ConfigWriteLeaseSelectOwner, 4, (*) => false))
	_MBF_Refuses("a publication is unsettled", Late(_ConfigCommitOwned, 2, (*) => true))
	_MBF_Refuses("writes are refused", Late(_TOML_WriteRefusals, 2,
		(World) => Map(_TOML_WriteRefusalKey(World.path), "refused late")))
	_MBF_Refuses("the journal cannot be proved absent", Late(ConfigTransitionWalPath, 2, (*) => false))
}
Test("config boot settlement: each fact is needed at the last check (boot-settle-last-facts)",
	_MBF_EveryFactIsNeeded)

; The registry changes for one comparison and is back for the next one.
_MBF_RegistryIsNeeded() {
	_MBF_Refuses("the registry changed at the last check", AtTheLastCheck)
	AtTheLastCheck(World) {
		Hook(Count, Args) {
			if Count == 3 || Count == 4
				_MBS_RegistryChanged(Count == 3)
		}
		_MBS_At(World.seams, _ConfigMigrateDeepCompareOwnerCount, Hook)
	}
	_MBF_Refuses("the registry changed while the file was classified", WhileClassified)
	WhileClassified(World) {
		Hook(Count, Args) {
			if Count == 2 || Count == 3
				_MBS_RegistryChanged(Count == 2)
		}
		_MBS_At(World.seams, _ConfigMigrateDeepCompareOwnerCount, Hook)
	}
}
Test("config boot settlement: a registry changed for one check refuses it (boot-settle-last-registry)",
	_MBF_RegistryIsNeeded)

_MBF_BytesAndOwnersAreNeeded() {
	_MBF_Refuses("the bytes changed after they were read", (World) => _MBS_Once(World.seams,
		_ConfigMigrateDeepCompareOwnerCount, 3, () => FSWriteDurable(World.path, _MJM_Current("late = 1`n"))))
	_MBF_Refuses("the native owners were withdrawn as the check ended",
		(World) => _MBS_Once(World.seams, _ConfigWriteLeaseSelectOwner, 6, _MBS_Withdraw))
	_MBS_Owned("absent", Appears)
	Appears(World) {
		_MBS_Take(World)
		_MBS_Once(World.seams, _ConfigMigrateDeepCompareOwnerCount, 3,
			() => FSWriteDurable(World.path, _MJM_Current()))
		AssertEqual(0, _MBS_Settle(World), "a file appeared where none was taken")
		AssertTrue(FSUtf8ExactMatches(World.path, _MJM_Current()))
	}
}
Test("config boot settlement: late bytes and withdrawn owners refuse it (boot-settle-last-bytes)",
	_MBF_BytesAndOwnersAreNeeded)





; =============================================
; =============================================
; ======= 2/ Files Taken Over Meanwhile =======
; =============================================
; =============================================

; From here every ownership question about the released bundle is answered yes, so
; only the state of the file itself can refuse the settlement.
_MBF_AnswerOwned(World) {
	World.seams.Stub(_ConfigWriteTerminalTryAcquire, (*) => true)
	World.seams.Stub(_ConfigWriteLeaseSelectOwner, (*) => {})
}

; A boot finished between the read and the last check: the file is ready again and
; no longer the settlement's to give back.
_MBF_BootedMeanwhile() {
	_MBS_Owned(_MJM_Current(), Body)
	Body(World) {
		_MBS_Take(World)
		Hook(Count, Args) {
			if Count == 3 {
				_ConfigWriteTerminalRelease(World.bundle)
				AssertEqual("current", ConfigMigrateBoot(World.path)["status"])
				_MBF_AnswerOwned(World)
			}
			if Count == 4
				_MBS_Take(World)
		}
		_MBS_At(World.seams, _ConfigMigrateDeepCompareOwnerCount, Hook)
		AssertEqual(0, _MBS_Settle(World))
		_MBS_Restore(World)
		AssertTrue(ConfigSchemaCanPrepareWrite(World.path), "the file the boot declared ready stays ready")
	}
}
Test("config boot settlement: a file booted meanwhile is not settled (boot-settle-booted-meanwhile)",
	_MBF_BootedMeanwhile)

; The file was settled and taken by another owner during the check.
_MBF_TakenMeanwhile() {
	_MBS_Owned(_MJM_Current(), Body)
	Body(World) {
		Other := 0
		Swap() {
			AssertEqual(1, _MBS_Settle(World))
			_ConfigWriteTerminalRelease(World.bundle)
			Other := _ConfigWriteTerminalTryAcquire([World.path, World.locator])
			AssertTrue(ConfigSchemaPrepareOwnedSource(World.path, Other))
			_MBF_AnswerOwned(World)
		}
		_MBS_Take(World)
		_MBS_Once(World.seams, _ConfigMigrateDeepCompareOwnerCount, 3, Swap)
		try {
			AssertEqual(0, _MBS_Settle(World))
			_MBS_Restore(World)
			World.bundle := Other
			AssertTrue(_MBS_StillOwned(World), "the other owner keeps the file")
		} finally _ConfigWriteTerminalRelease(Other)
	}
}
Test("config boot settlement: a file taken by another owner meanwhile is not settled (boot-settle-taken-meanwhile)",
	_MBF_TakenMeanwhile)

; The same owner took the file again after a boot: giving back the older state
; would undo that boot.
_MBF_ReadyMeanwhile() {
	_MBS_Owned(_MJM_Current(), Body, false)
	Body(World) {
		Swap() {
			AssertEqual(1, _MBS_Settle(World))
			_ConfigWriteTerminalRelease(World.bundle)
			AssertEqual("current", ConfigMigrateBoot(World.path)["status"])
			_MBF_AnswerOwned(World)
			_MBS_Take(World)
		}
		_MBS_Take(World)
		_MBS_Once(World.seams, _ConfigMigrateDeepCompareOwnerCount, 3, Swap)
		AssertEqual(0, _MBS_Settle(World))
		_MBS_At(World.seams, _ConfigMigrateDeepCompareOwnerCount, (*) => 0)
		AssertEqual(1, _MBS_Settle(World), "a new request settles the state the boot left")
		AssertTrue(ConfigSchemaCanPrepareWrite(World.path))
	}
}
Test("config boot settlement: a file booted and taken again meanwhile is not settled (boot-settle-ready-meanwhile)",
	_MBF_ReadyMeanwhile)

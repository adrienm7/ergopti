; tests/unit/settings/engine/migration/boot/test_boot_rare_answers.ahk

; ==============================================================================
; MODULE: Config Boot Rare Answers
; DESCRIPTION:
; Answers Windows or a neighboring module gives the boot owner of config.toml so
; seldom that no real file shows them, and what the boot makes of each one.
; ==============================================================================

#Requires AutoHotkey v2.0

; A program that opens files for Windows (a sync client, a network drive) can
; answer with the lowest error code there is. It is a refusal like any other.
_MBN_LowestErrorIsARefusal() {
	_MJM_With(_MJM_Current(), Body)
	Body(Path, Dir) {
		ConfigMigrateBoot(Path)
		Refuse(Code) {
			Open(*) {
				A_LastError := Code
				return -1
			}
			return _TDK_WithWindows(Map("kernel32\CreateFileW", Open), () => ConfigMigrateBoot(Path, "capture_read"))
		}
		AssertEqual(0, Refuse(1))
		AssertEqual(2, _MBR_Consume(Path), "Windows refused to open a file that is there")
		AssertEqual(0, Refuse(0))
		AssertEqual(0, _MBR_Consume(Path), "a failure without an error code names no cause")
	}
}
Test("config boot: the lowest Windows error still leaves a receipt (boot-rare-lowest-error)",
	_MBN_LowestErrorIsARefusal)

; A receipt belongs to the exact spelling of the path that was read.
_MBN_ReceiptNamesItsSpelling() {
	_MJM_With(_MJM_Current(), Body)
	Body(Path, Dir) {
		ConfigMigrateBoot(Path)
		_MBR_LockedRead(Path)
		AssertEqual(0, _MBR_Consume(StrUpper(Path)))
		_MBR_LockedRead(Path)
		AssertEqual(2, _MBR_Consume(Path))
	}
}
Test("config boot: a receipt is for the spelling that was read (boot-rare-spelling)", _MBN_ReceiptNamesItsSpelling)

; A schema answer this build does not know admits nothing and is asked for again:
; only the five known answers are remembered.
_MBN_UnknownSchemaAnswerIsNotRemembered() {
	_MBS_Owned(_MJM_Current(), Body)
	Body(World) {
		AssertTrue(FSWriteDurable(World.path, _MJM_Current("extra = 1`n")))
		Asked := 0
		_MBS_At(World.seams, ConfigMigrateClassify, (*) => (Asked += 1, { answer: "unheard of" }))
		loop 2
			AssertEqual(0, ConfigMigrateBoot(World.path, "prepare_owned", , World.bundle))
		AssertEqual(2, Asked)
		_MBS_Restore(World)
		_MBS_Take(World)
	}
}
Test("config boot: an unknown schema answer is refused and not remembered (boot-rare-schema-answer)",
	_MBN_UnknownSchemaAnswerIsNotRemembered)

; Only a read request leaves a receipt: an owner that finds the file held does not.
_MBN_OwnedPreparationLeavesNoReceipt() {
	_MBS_Owned(_MJM_Current(), Body)
	Body(World) {
		Lock := FileOpen(World.path, "r-rwd")
		try AssertEqual(0, ConfigMigrateBoot(World.path, "prepare_owned", , World.bundle))
		finally Lock.Close()
		AssertEqual(0, _MBR_Consume(World.path))
	}
}
Test("config boot: an owner that cannot read the file leaves no receipt (boot-rare-owner-read)",
	_MBN_OwnedPreparationLeavesNoReceipt)

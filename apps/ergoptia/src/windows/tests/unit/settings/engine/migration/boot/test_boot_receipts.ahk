; tests/unit/settings/engine/migration/boot/test_boot_receipts.ahk

; ==============================================================================
; MODULE: Config Boot Read Receipts
; DESCRIPTION:
; A read of config.toml that Windows refused leaves one receipt, which tells the
; caller whether a file is there (2) or could not even be looked for (1). It is
; valid once, for the same path, image and owner; every other failure leaves none.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Receipts Given Back =======
; ======================================
; ======================================

_MBR_Consume(Path) {
	return ConfigMigrateBoot(Path, "consume_read_failure")
}

; Reads the file while another program holds it, which leaves a receipt.
_MBR_LockedRead(Path) {
	Lock := FileOpen(Path, "r-rwd")
	try AssertEqual(0, ConfigMigrateBoot(Path, "capture_read"))
	finally Lock.Close()
}

_MBR_EachStateOfAFile() {
	_MJM_With("[_meta]`nschema_version = 99999`n", Refused)
	Refused(Path, Dir) {
		AssertEqual(0, _MBR_Consume(Path), "a file never seen has no receipt")
		ConfigMigrateBoot(Path, "prepare")
		AssertEqual(0, _MBR_Consume(Path), "nor has one never read")
		_MBR_LockedRead(Path)
		AssertEqual(2, _MBR_Consume(Path), "prepared")
		_MBR_LockedRead(Path)
		ConfigMigrateBoot(Path)
		AssertEqual(0, _MBR_Consume(Path), "a receipt from before the boot says nothing after it")
		_MBR_LockedRead(Path)
		AssertEqual(2, _MBR_Consume(Path), "refused")
		AssertEqual(0, _MBR_Consume(Path), "a receipt is consumed once")
	}
	_MBS_Owned(_MJM_Current(), Owned)
	Owned(World) {
		_MBR_LockedRead(World.path)
		AssertEqual(2, _MBR_Consume(World.path), "ready")
		_MBR_LockedRead(World.path)
		_MBS_Take(World), AssertEqual(1, _MBS_Settle(World))
		AssertEqual(0, _MBR_Consume(World.path), "the file was read again since")
		_MBS_Take(World), _MBR_LockedRead(World.path)
		AssertEqual(2, _MBR_Consume(World.path), "owned")
		_MBR_LockedRead(World.path), _MBS_Take(World)
		AssertEqual(0, _MBR_Consume(World.path), "its owner read it again since")
		_MBR_LockedRead(World.path), _ConfigWriteTerminalRelease(World.bundle)
		AssertEqual(0, _MBR_Consume(World.path), "its owner is gone")
	}
}
Test("config boot receipts: every state of a file gives its receipt back once (boot-receipt-states)",
	_MBR_EachStateOfAFile)

; Only the next read replaces a receipt, and a changed registry only delays it.
_MBR_ReceiptOutlivesOtherRequests() {
	_MJM_With(_MJM_Current(), Body)
	Body(Path, Dir) {
		ConfigMigrateBoot(Path)
		_MBR_LockedRead(Path)
		AssertTrue(HasMethod(ConfigMigrateBoot(Path, "capture_noop"), "Call"))
		try {
			_MBS_RegistryChanged()
			AssertEqual(0, _MBR_Consume(Path), "a changed registry hands no receipt out")
		} finally _MBS_RegistryChanged(false)
		AssertEqual(2, _MBR_Consume(Path), "the receipt was kept")
		_MBR_LockedRead(Path)
		AssertTrue(HasMethod(ConfigMigrateBoot(Path, "capture_read"), "Call"))
		AssertEqual(0, _MBR_Consume(Path), "a read that succeeds withdraws the earlier receipt")
	}
}
Test("config boot receipts: only the next read replaces a receipt (boot-receipt-kept)",
	_MBR_ReceiptOutlivesOtherRequests)





; =============================
; =============================
; ======= 2/ No Receipt =======
; =============================
; =============================

; Runs one request whose Nth look at the path raises Raised, and returns the
; receipt it left. Before runs just before the failure.
_MBR_AfterFailure(Path, Raised, Nth := 1, Request := "capture_read", Before := 0) {
	Seams := _TXM_Seams()
	Fail() {
		if Before
			Before()
		throw Raised
	}
	try {
		_MBS_Once(Seams, FSPathIsAdmissible, Nth, Fail)
		AssertEqual(0, ConfigMigrateBoot(Path, Request), "a failed look answers nothing")
	} finally {
		Seams.Restore(), _MBS_Repair(), _MBS_RegistryChanged(false)
	}
	return _MBR_Consume(Path)
}

_MBR_OnlyARefusedLookLeavesOne() {
	_MJM_With(_MJM_Current(), Present)
	Present(Path, Dir) {
		ConfigMigrateBoot(Path)
		Denied := OSError(5)
		AssertEqual(1, _MBR_AfterFailure(Path, Denied), "Windows refused to say whether the file is there")
		AssertEqual(0, _MBR_AfterFailure(Path, Error("broken")), "an error of another kind")
		AssertEqual(0, _MBR_AfterFailure(Path, Denied, 1, "capture_noop"), "a request that is no read")
		AssertEqual(0, _MBR_AfterFailure(Path, Denied, 2), "an error raised after the file was seen")
		AssertEqual(0, _MBR_AfterFailure(Path, Denied, 1, , _MBS_Withdraw), "withdrawn native owners")
		AssertEqual(0, _MBR_AfterFailure(Path, Denied, 1, , _MBS_RegistryChanged), "a changed registry")
		AssertEqual(1, _MBR_AfterFailure(Path, Denied), "none of them prevents the next receipt")
	}
	_MJM_With("absent", Absent)
	Absent(Path, Dir) {
		ConfigMigrateBoot(Path)
		AssertEqual(0, _MBR_AfterFailure(Path, OSError(5), 2), "the second look at a missing file")
	}
}
Test("config boot receipts: only a look Windows refused leaves a receipt (boot-receipt-kinds)",
	_MBR_OnlyARefusedLookLeavesOne)

; The file opened, so its unreadable bytes are not a refusal by Windows.
_MBR_BrokenBytesLeaveNone() {
	_MJM_With(_MJM_Current(), Body)
	Body(Path, Dir) {
		ConfigMigrateBoot(Path)
		Handle := FileOpen(Path, "w")
		Handle.WriteUChar(0xFF), Handle.WriteUChar(0xFE), Handle.WriteUChar(0xFF)
		Handle.Close()
		AssertEqual(0, ConfigMigrateBoot(Path, "capture_read"))
		AssertEqual(0, _MBR_Consume(Path))
	}
}
Test("config boot receipts: bytes that are no text leave no receipt (boot-receipt-bytes)", _MBR_BrokenBytesLeaveNone)

; The owner is asked before the file is opened, and again before a receipt.
_MBR_LostOwnerLeavesNone() {
	_MBS_Owned(_MJM_Current(), Body)
	Body(World) {
		Seen := {}
		_MBS_Take(World)
		_MBS_Once(World.seams, _ConfigWriteLeaseSelectOwner, 2, () => { answer: false })
		_MBR_LockedRead(World.path)
		World.seams.Restore()
		AssertEqual(0, _MBR_Consume(World.path), "the owner was lost during the read")
		_ConfigWriteTerminalRelease(World.bundle)
		_MBS_Count(World.seams, FSPathIsAdmissible, Seen, "looks", World.path)
		AssertEqual(0, ConfigMigrateBoot(World.path, "capture_read"))
		AssertEqual(0, Seen.looks, "a file whose owner is gone is not even looked for")
	}
}
Test("config boot receipts: a lost owner reads nothing and leaves no receipt (boot-receipt-owner)",
	_MBR_LostOwnerLeavesNone)

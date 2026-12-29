; tests/unit/settings/engine/migration/boot/test_boot_settlement.ahk

; ==============================================================================
; MODULE: Config Boot Settlement
; DESCRIPTION:
; What happens to a config.toml once a journal is over: it goes back to the state
; it had before its owner took it, or it stays owned. Every guard of the
; settlement is lost alone, at its exact moment, and the file must stay owned.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Moments =======
; ==========================
; ==========================

; Runs Hook(Count, Args) before each call of a production function, which still
; answers for itself unless the hook returns { answer: Value }. The calls a hook
; causes are neither counted nor hooked, so a count names one moment of the
; request under test.
_MBS_At(Seams, Target, Hook) {
	Calls := 0, Inside := false
	Through(Args*) {
		if Inside
			return Func.Prototype.Call.Call(Target, Args*)
		Calls += 1, Inside := true
		try Given := Hook(Calls, Args)
		finally Inside := false
		return IsObject(Given) ? Given.answer : Func.Prototype.Call.Call(Target, Args*)
	}
	Seams.Stub(Target, Through)
}

; Runs Act before the Nth call only.
_MBS_Once(Seams, Target, Nth, Act) {
	Hook(Count, Args) {
		if Count == Nth
			return Act()
	}
	_MBS_At(Seams, Target, Hook)
}

; Counts in Seen.%Name% the calls of a production function, for one path if given.
_MBS_Count(Seams, Target, Seen, Name, Path := "") {
	Seen.%Name% := 0
	Hook(Count, Args) {
		if Path == "" || Args[1] == Path
			Seen.%Name% += 1
	}
	_MBS_At(Seams, Target, Hook)
}

; The native owners of the boot are withdrawn while one of them is replaced.
_MBS_Withdraw(*) {
	ConfigMigrateRun.DefineProp("Call", { Call: (*) => 0 })
}

_MBS_Repair(*) {
	if ConfigMigrateRun.HasOwnProp("Call")
		ConfigMigrateRun.DeleteProp("Call")
}

; The live registry stops matching the private copy the boot admitted.
_MBS_RegistryChanged(Changed := true) {
	static Genuine := ConfigMigrateShippedRegistry()["steps"][1]["reason"]
	ConfigMigrateShippedRegistry()["steps"][1]["reason"] := Genuine . (Changed ? " changed" : "")
}

; Runs Body(World) on a managed config.toml whose terminal owner is held. Booted
; completes the boot first, otherwise the file is only prepared.
_MBS_Owned(Source, Body, Booted := true) {
	_MJM_With(Source, Inner)
	Inner(Path, Dir) {
		Locator := Dir . "\paths.toml"
		AssertTrue(ConfigMigrateBoot(Path, Booted ? "boot" : "prepare") is Map)
		Bundle := _ConfigWriteTerminalTryAcquire([Path, Locator])
		AssertTrue(Bundle is Object)
		World := { path: Path, locator: Locator, bundle: Bundle, seams: _TXM_Seams() }
		try Body(World)
		finally {
			_MBS_Restore(World)
			_ConfigWriteTerminalRelease(Bundle)
		}
	}
}

_MBS_Restore(World) {
	World.seams.Restore(), _MBS_Repair(), _MBS_RegistryChanged(false)
}

_MBS_Take(World) {
	AssertEqual(0, ConfigMigrateBoot(World.path, "prepare_owned", , World.bundle)["read_only"])
}

; The raw answer of one settlement request: 1 settled, 0 refused.
_MBS_Settle(World, Side := "old", Bounds := 0) {
	Request := Map("locator", World.locator, "side", Side)
	if Bounds is Map
		Request["expected_present"] := Bounds["present"], Request["expected_hash"] := Bounds["hash"]
	return ConfigMigrateBoot(World.path, "settle_owned", Request, World.bundle)
}

_MBS_Bounds(Source) {
	return Map("present", 1, "hash", CryptoSha256(Source))
}

; A file is still owned when its owner may stage a transition over it.
_MBS_StillOwned(World) {
	_MBS_Restore(World)
	return HasMethod(ConfigMigrateBoot(World.path, "capture_transition",
		Map("present", 1, "content", _MJM_Current("staged = 1`n")), World.bundle), "Call")
}





; ===========================
; ===========================
; ======= 2/ Requests =======
; ===========================
; ===========================

; A malformed request is refused before anyone is asked who owns the files.
_MBS_MalformedRequestsAskNothing() {
	_MBS_Owned(_MJM_Current(), Body, false)
	Body(World) {
		Good := Map("locator", World.locator, "side", "old"), Seen := {}
		Hash := CryptoSha256(_MJM_Current())
		_MBS_At(World.seams, _ConfigWriteLeaseSelectOwner, (*) => (Seen.asked += 1, { answer: {} }))
		Rows := Map("no request", [], "a list", [["locator", "side"]],
			"no locator", [Map("side", "old", "other", 1)], "no side", [Map("locator", World.locator, "other", 1)],
			"a locator that is no text", [Map("locator", 5, "side", "old")],
			"an empty locator", [Map("locator", "", "side", "old")],
			"a side that is no text", [Map("locator", World.locator, "side", 5)],
			"an unknown side", [Map("locator", World.locator, "side", "sideways")],
			"five fields", [Map("locator", World.locator, "side", "old", "expected_present", 1, "expected_hash", Hash, "more", 1)],
			"no bound presence", [Map("locator", World.locator, "side", "old", "expected_hash", Hash, "more", 1)],
			"no bound hash", [Map("locator", World.locator, "side", "old", "expected_present", 1, "more", 1)],
			"a bound presence out of range", [Map("locator", World.locator, "side", "old", "expected_present", 2, "expected_hash", Hash)],
			"a bound hash that is no hash", [Map("locator", World.locator, "side", "old", "expected_present", 1, "expected_hash", "x")])
		for Name, Row in Rows {
			Seen.asked := 0
			AssertEqual(0, ConfigMigrateBoot(World.path, "settle_owned", Row*), Name . " without an owner")
			Row.Length := 2, Row[2] := World.bundle
			AssertEqual(0, ConfigMigrateBoot(World.path, "settle_owned", Row*), Name . " is refused")
			AssertEqual(0, Seen.asked, Name . " is refused before any ownership question")
		}
		Seen.asked := 0
		AssertEqual(0, ConfigMigrateBoot(World.path, "settle_owned", Good), "no owner")
		AssertEqual(0, Seen.asked)
		AssertEqual(1, ConfigMigrateBoot(World.path, "settle_owned", Good, World.bundle), "the same request in full")
	}
}
Test("config boot settlement: a malformed request is refused before any ownership question (boot-settle-malformed)",
	_MBS_MalformedRequestsAskNothing)

; The owner, the debt and the journal are read in that order, and each refusal
; leaves the later ones unread.
_MBS_RefusalsBeforeTheJournal() {
	_MBS_Owned(_MJM_Current(), Body)
	Body(World) {
		Refused(Name, Expected, Change) {
			Seams := World.seams, Seen := {}
			Change(Seams)
			_MBS_Count(Seams, ConfigTransitionWalPath, Seen, "journal")
			_MBS_Count(Seams, _TOML_WriteRefusals, Seen, "refusals")
			try Answer := _MBS_Settle(World)
			finally _MBS_Restore(World)
			AssertEqual(0, Answer, Name)
			AssertEqual(Expected, Seen.journal, Name . ": journal reads")
			AssertEqual(0, Seen.refusals, Name . ": the refusal list is not reached")
		}
		Disown(Path) => (Seams) => _MBS_At(Seams, _ConfigWriteLeaseSelectOwner,
			(Count, Args) => Args[2] == Path ? { answer: false } : 0)
		Refused("config.toml is not owned", 0, Disown(World.path))
		Refused("the locator is not owned", 0, Disown(World.locator))
		Refused("an earlier publication is unsettled", 0,
			(Seams) => _MBS_At(Seams, _ConfigCommitOwned, (*) => { answer: true }))
		Refused("the native owners were withdrawn", 0,
			(Seams) => _MBS_Once(Seams, _ConfigCommitOwned, 1, _MBS_Withdraw))
		Refused("the registry changed", 1, (*) => _MBS_RegistryChanged())
	}
}
Test("config boot settlement: a refused owner, debt or registry stops before the next check (boot-settle-order)",
	_MBS_RefusalsBeforeTheJournal)

; The journal decides even for a file this driver never admitted.
_MBS_UnmanagedFileWaitsForItsJournal() {
	_MJM_Owned(_MJM_Current(), Body, false)
	Body(Path, Locator, Bundle) {
		World := { path: Path, locator: Locator, bundle: Bundle }
		AssertEqual(1, _MBS_Settle(World), "nothing to settle")
		AssertEqual("prepared", ConfigTransitionPrepare(Locator, [ConfigTransitionPresentTarget(Path,
			_MJM_Current("extra = 1`n"))], ConfigTransitionProductionPort())["kind"])
		AssertEqual(0, _MBS_Settle(World), "its journal is still on disk")
		AssertEqual(0, ConfigMigrateBoot(Path, "known"), "a settlement never adopts the file")
	}
}
Test("config boot settlement: a pending journal refuses an unmanaged file too (boot-settle-journal)",
	_MBS_UnmanagedFileWaitsForItsJournal)





; ==================================
; ==================================
; ======= 3/ Files Not Taken =======
; ==================================
; ==================================

; Nobody took the file, so its state is confirmed without reading it.
_MBS_UntakenFileIsConfirmed() {
	for Booted in [false, true]
		_MBS_Owned(_MJM_Current(), Body, Booted)
	Body(World) {
		Seen := {}, Bounds := _MBS_Bounds(_MJM_Current())
		_MBS_Count(World.seams, FSPathIsAdmissible, Seen, "reads", World.path)
		AssertEqual(1, _MBS_Settle(World), "an untaken file has nothing to settle")
		AssertEqual(0, Seen.reads, "and its bytes prove nothing")
		AssertEqual(1, _MBS_Settle(World, "new", Bounds), "its recorded bytes are still there")
		AssertTrue(Seen.reads > 0, "only a bounded settlement reads the file")
		TOML_RefuseWrites(World.path, "refused by the test")
		AssertEqual(1, _MBS_Settle(World), "a refusal of this session is left as it is")
		AssertEqual(0, _MBS_Settle(World, "old", Bounds), "a refused file proves no bytes")
		AssertEqual("refused by the test", TOML_WriteRefusal(World.path))
	}
}
Test("config boot settlement: a file nobody took is confirmed, never read (boot-settle-untaken)",
	_MBS_UntakenFileIsConfirmed)

_MBS_UntakenFileLosesAGuard() {
	_MBS_Owned(_MJM_Current(), Body)
	Body(World) {
		_MBS_Once(World.seams, _ConfigCommitOwned, 2, () => { answer: true })
		AssertEqual(0, _MBS_Settle(World), "an unsettled publication appeared during the check")
	}
}
Test("config boot settlement: a debt appearing during the check refuses it (boot-settle-untaken-debt)",
	_MBS_UntakenFileLosesAGuard)

; A bounded settlement answers for the exact bytes the journal recorded.
_MBS_BoundsAreExact() {
	Source := _MJM_Current(), Bounds := _MBS_Bounds(Source)
	Absent := Map("present", 0, "hash", CONFIG_TRANSITION_HASH_ABSENT)
	_MBS_Owned(Source, Present, false)
	Present(World) {
		AssertEqual(1, _MBS_Settle(World, "old", Bounds))
		AssertEqual(0, _MBS_Settle(World, "old", _MBS_Bounds("other")), "other bytes")
		AssertEqual(0, _MBS_Settle(World, "old", Absent), "a file where none was recorded")
		Lock := FileOpen(World.path, "r-rwd")
		try AssertEqual(0, _MBS_Settle(World, "old", Bounds), "a file that cannot be read")
		finally Lock.Close()
	}
	_MBS_Owned("absent", Missing, false)
	Missing(World) {
		AssertEqual(1, _MBS_Settle(World, "old", Absent), "no file, as recorded")
		AssertEqual(0, _MBS_Settle(World, "old", Bounds), "no file where one was recorded")
	}
}
Test("config boot settlement: recorded presence and bytes must both match (boot-settle-bounds)",
	_MBS_BoundsAreExact)

; The owners are checked after the read and again after the hash: a withdrawal
; between the two is seen even when it is repaired at once.
_MBS_BoundedReadLosesItsOwner() {
	_MBS_Owned(_MJM_Current(), Body, false)
	Body(World) {
		Bounds := _MBS_Bounds(_MJM_Current())
		_MBS_Once(World.seams, FSPathIsAdmissible, 2, _MBS_Withdraw)
		_MBS_Once(World.seams, _CryptoSha256WithProvider, 1, _MBS_Repair)
		AssertEqual(0, _MBS_Settle(World, "old", Bounds), "withdrawn during the read")
		_MBS_Restore(World)
		_MBS_Once(World.seams, _CryptoSha256WithProvider, 1, _MBS_Withdraw)
		AssertEqual(0, _MBS_Settle(World, "old", Bounds), "withdrawn during the hash")
		_MBS_Restore(World)
		AssertEqual(1, _MBS_Settle(World, "old", Bounds), "nothing was lost for the next request")
	}
}
Test("config boot settlement: owners withdrawn during the bounded read refuse it (boot-settle-bounded-owner)",
	_MBS_BoundedReadLosesItsOwner)





; ==============================
; ==============================
; ======= 4/ Taken Files =======
; ==============================
; ==============================

; Each side, state and presence settles back to what the file was before.
_MBS_TakenFileGoesBack() {
	Source := _MJM_Current()
	for Booted in [false, true] {
		_MBS_Owned(Source, Same, Booted)
		_MBS_Owned("absent", Same, Booted)
	}
	Same(World) {
		Present := FileExist(World.path) != "", Was := ConfigSchemaCanPrepareWrite(World.path)
		Bounds := Present ? _MBS_Bounds(Source) : Map("present", 0, "hash", CONFIG_TRANSITION_HASH_ABSENT)
		Seen := {}, Reads := []
		for Bound in [0, Bounds] {
			_MBS_Take(World), _MBS_Take(World)
			_MBS_Count(World.seams, FSPathIsAdmissible, Seen, "reads", World.path)
			AssertEqual(1, _MBS_Settle(World, "old", Bound))
			World.seams.Restore(), Reads.Push(Seen.reads)
			AssertEqual(Was, ConfigSchemaCanPrepareWrite(World.path), "the state it had before its owner")
		}
		AssertEqual(Reads[1], Reads[2], "the bounded image is not read a second time")
		AssertEqual(Present, FileExist(World.path) != "")
	}
}
Test("config boot settlement: a taken file goes back to its earlier state (boot-settle-back)",
	_MBS_TakenFileGoesBack)

; The bytes must be the ones the owner took, or the ones it staged.
_MBS_OtherBytesStayOwned() {
	Source := _MJM_Current("Label = 1`n"), Next := _MJM_Current("extra = 1`n")
	_MBS_Owned(Source, Body)
	Body(World) {
		_MBS_Take(World)
		AssertEqual(0, _MBS_Settle(World, "new"), "nothing was staged")
		for Name, Bytes in Map("other bytes", Next, "another letter case", StrReplace(Source, "Label", "label", true),
			"a newer file", "[_meta]`nschema_version = 99999`n", "a broken file", "[open`n") {
			AssertTrue(FSWriteDurable(World.path, Bytes))
			AssertEqual(0, _MBS_Settle(World), Name)
			AssertTrue(FSUtf8ExactMatches(World.path, Bytes), "a refusal leaves the file as it is")
		}
		AssertTrue(FSWriteDurable(World.path, Source))
		Lock := FileOpen(World.path, "r-rwd")
		try AssertEqual(0, _MBS_Settle(World), "a file that cannot be read")
		finally Lock.Close()
		AssertTrue(_MBS_StillOwned(World))
		AssertTrue(FSWriteDurable(World.path, StrReplace(Next, "extra", "staged")))
		AssertEqual(0, _MBS_Settle(World), "the staged bytes are not the old ones")
		AssertEqual(1, _MBS_Settle(World, "new"), "the staged bytes")
		_MBS_Take(World)
		AssertEqual(0, _MBS_Settle(World, "new"), "an earlier staged image is forgotten once settled")
	}
}
Test("config boot settlement: other bytes keep the file owned (boot-settle-bytes)", _MBS_OtherBytesStayOwned)

; A settled file keeps no reference to the owner that is about to be released.
_MBS_SettledFileForgetsItsOwner() {
	_MBS_Owned(_MJM_Current(), Body)
	Body(World) {
		Held() => (ObjAddRef(ObjPtr(World.bundle)), ObjRelease(ObjPtr(World.bundle)))
		Before := Held()
		_MBS_Take(World)
		AssertTrue(Held() > Before, "the owned file names its owner")
		AssertEqual(1, _MBS_Settle(World))
		AssertEqual(Before, Held())
	}
}
Test("config boot settlement: a settled file forgets its owner (boot-settle-forgets)", _MBS_SettledFileForgetsItsOwner)

; A file refused for the session belongs to no owner, whatever its bytes became.
_MBS_RefusedAndForeignFilesStay() {
	_MBS_Owned("[_meta]`nschema_version = 99999`n", Refused)
	Refused(World) {
		AssertTrue(FSWriteDurable(World.path, _MJM_Current()))
		_TOML_WriteRefusals().Delete(_TOML_WriteRefusalKey(World.path))
		AssertEqual(0, _MBS_Settle(World), "a refused file")
		AssertEqual("newer", ConfigSchemaReadOnlyStatus(World.path))
	}
	_MBS_Owned(_MJM_Current(), Foreign)
	Foreign(World) {
		global ConfigMigrateRegistryChecks
		_MBS_Take(World)
		_ConfigWriteTerminalRelease(World.bundle)
		Other := _ConfigWriteTerminalTryAcquire([World.path, World.locator])
		try {
			Before := ConfigMigrateRegistryChecks
			AssertEqual(0, ConfigMigrateBoot(World.path, "settle_owned", Map("locator", World.locator, "side", "old"), Other))
			AssertEqual(2, ConfigMigrateRegistryChecks - Before, "another owner is refused before the final admission")
		} finally _ConfigWriteTerminalRelease(Other)
	}
}
Test("config boot settlement: refused files and other owners settle nothing (boot-settle-foreign)",
	_MBS_RefusedAndForeignFilesStay)

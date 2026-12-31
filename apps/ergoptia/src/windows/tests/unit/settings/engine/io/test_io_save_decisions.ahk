; tests/unit/settings/engine/io/test_io_save_decisions.ahk

; ==============================================================================
; MODULE: How one full save decides
; DESCRIPTION:
; Whether a full save writes, waits or refuses: before its request, on the way
; to the lease, once it holds the file, and after its writer. Each case says the
; outcome, the retry armed and the line left in the log.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; A driver booted on a private file, with one mandatory save already accepted.
; World.steps records the collector ("c") and the writer ("w").
_TISD_With(Body) {
	global ConfigurationFile, _DriverReady, _TIOQ_Arms, _ConfigBootRejectedOverrides, _ConfigBootOutdatedEntries
	Runtime := _CFGFS_CaptureRuntime(), Prior := _ConfigFullSaveCoordinator()
	Rejected := _ConfigBootRejectedOverrides, Outdated := _ConfigBootOutdatedEntries
	Path := TestLongTemp() . "\io_save_decisions_" . A_TickCount . "_" . Random(1, 999999) . ".toml"
	try {
		_CFGFS_Prepare(Path)
		_ConfigBootRejectedOverrides := 0, _ConfigBootOutdatedEntries := Map()
		State := _ConfigFullSaveCoordinator(_TIOQ_Fresh())
		AssertEqual(1, _ConfigFullSaveRequest(true, Path))
		_TIOQ_Arms := []
		World := { path: Path, state: State, steps: "" }
		World.collect := (*) => (World.steps .= "c", [])
		World.write := (*) => (World.steps .= "w", 1)
		Body.Call(World)
	} finally {
		_ConfigFullSaveCoordinator(Prior)
		_CFGFS_RestoreRuntime(Runtime)
		_ConfigBootRejectedOverrides := Rejected, _ConfigBootOutdatedEntries := Outdated
		_TOML_InvalidateParseCache(Path)
		if FileExist(Path)
			FileDelete(Path)
	}
}
_TISD_Case(Name, Body) => Test("io save decision: " . Name, _TISD_With.Bind(Body))

; The next attempt at the accepted save, as its timer makes it.
_TISD_Attempt(World, PreLease := 0, Owner := 0) =>
	_ConfigDrainFullSave(World.write, _TIOQ_Timer, Owner, World.collect, PreLease)

; Expects Attempt to end with Outcome after Steps, with one retry of Delay ms (0
; for none), and answers what it logged.
_TISD_Expect(World, Outcome, Steps, Delay, Attempt) {
	global _TIOQ_Arms
	_TIOQ_Arms := [], World.steps := "", World.state.timer_armed := false
	Log := _TIFW_Logged(() => AssertEqual(Outcome, Attempt.Call(), "outcome"))
	AssertEqual(Steps, World.steps, "collector and writer")
	AssertEqual(Delay ? 1 : 0, _TIOQ_Arms.Length, "retries armed")
	if Delay
		AssertEqual(Delay, _TIOQ_Arms[1])
	return Log
}

_TISD_Move(Path, *) {
	global ConfigurationFile
	ConfigurationFile := Path . ".moved"
}





; =================================
; =================================
; ======= 2/ Before writing =======
; =================================
; =================================

_TISD_PlainSave(World) {
	AssertEqual(CONFIG_SAVE_OK, SaveFullConfig(World.write, _TIOQ_Timer, , , World.collect))
	AssertEqual("cw", World.steps)
	AssertEqual(2, World.state.committed_generation, "a plain save is a request of its own")
}
_TISD_Case("a save nobody qualified counts as a new request", _TISD_PlainSave)

_TISD_Sealed(World) {
	World.state.reload_required := true
	Log := _TISD_Expect(World, 0, "", 0, () => SaveFullConfig(World.write, _TIOQ_Timer, , , World.collect))
	AssertContains(Log, "Refusing a new full save after terminal or disk-reload authority was sealed.")
}
_TISD_Case("a save after the reload was decided is refused aloud", _TISD_Sealed)

_TISD_NotReady(World) {
	global _DriverReady
	_DriverReady := false
	Counts := _PerfCountersOwner().Counts, Name := "config_io.save_retry_deferred_before_admission"
	Before := Counts.Get(Name, 0), Asked := []
	_TICA_Watch(ConfigFullStateCanPersist, (*) => Asked.Push(1),
		() => _TISD_Expect(World, 2, "", -100, () => _TISD_Attempt(World)))
	AssertEqual(0, Asked.Length, "a retry of a starting driver does not pay the admission")
	AssertEqual(Before + 1, Counts.Get(Name, 0), "and is counted for the boot report")
	_DriverReady := true
	_TISD_Expect(World, 1, "cw", 0, () => _TISD_Attempt(World))
}
_TISD_Case("a retry waits for the driver before anything else", _TISD_NotReady)

_TISD_Rebased(World) {
	Log := _TICA_Watch(_ConfigFullSaveBoundPath, (*) => _TISD_Move(World.path),
		() => _TISD_Expect(World, 0, "", 0, () => _TISD_Attempt(World)))
	AssertContains(Log, "Refusing to rebase a pending full save from '" . World.path . "' onto '"
		. World.path . ".moved'. Settle the original path before publishing a config relocation.")
	AssertTrue(_ConfigFullSaveHasPending())
}
_TISD_Case("a pending save is not rebased onto another file", _TISD_Rebased)

; The configuration may also move between the two readings of a save, and once
; more while it takes its lease.
_TISD_Moved(World) {
	global ConfigurationFile
	Sentence := "Refusing a full save after the selected configuration path changed."
	Leased := [], PreLease := (Path) => Leased.Push(Path)
	Log := _TICA_Watch(_ConfigFullSavePathMatches, (*) => _TISD_Move(World.path),
		() => _TISD_Expect(World, 0, "", 0, () => _TISD_Attempt(World, PreLease)))
	AssertContains(Log, Sentence)
	AssertEqual(0, Leased.Length, "refused before the lease")
	ConfigurationFile := World.path
	Log := _TISD_Expect(World, 0, "", 0, () => _TISD_Attempt(World, _TISD_Move))
	AssertContains(Log, Sentence)
	_TIOC_AssertFree(World.path)
	ConfigurationFile := World.path
	_TISD_Expect(World, 1, "cw", 0, () => _TISD_Attempt(World, PreLease))
	AssertEqual(World.path, Leased[1])
}
_TISD_Case("a save follows no configuration that moves under it", _TISD_Moved)

_TISD_Borrowed(World) {
	Stale := _ConfigWriteLeaseTryAcquire(World.path, "io-decision")
	_ConfigWriteLeaseRelease(Stale)
	Log := _TISD_Expect(World, 0, "", 0, () => _TISD_Attempt(World, 0, Stale))
	AssertContains(Log, "Refusing a full save through a stale configuration owner.")
	Owner := _ConfigWriteLeaseTryAcquire(World.path, "io-decision")
	try {
		_TICM_Reading(World.path, () => _TISD_Expect(World, 2, "", -100, () => _TISD_Attempt(World, 0, Owner)))
		_TISD_Expect(World, 1, "cw", 0, () => _TISD_Attempt(World, 0, Owner))
		AssertTrue(_ConfigWriteLeaseOwns(Owner, World.path), "the lender keeps its lease")
	} finally _ConfigWriteLeaseRelease(Owner)
}
_TISD_Case("a lent lease must be live, and is given back", _TISD_Borrowed)

_TISD_SettledMeanwhile(World) {
	_TISD_Expect(World, 1, "", 0, () => _TISD_Attempt(World, (*) => _ConfigFullSaveAcknowledge(1)))
}
_TISD_Case("a save settled while its lease is taken writes nothing more", _TISD_SettledMeanwhile)

_TISD_Interruptible(World) {
	Seen := [], Write := World.write
	World.write := (*) => (Seen.Push(A_IsCritical), Write())
	Free := (*) => Seen.Push(A_IsCritical)
	AssertEqual(1, _TICA_Critical(() => _TICA_Watch(ConfigFullStateCanPersist, Free, () => _TISD_Attempt(World))))
	AssertEqual(2, Seen.Length)
	for Critically in Seen
		AssertEqual(0, Critically, "step " . A_Index)
}
_TISD_Case("a save asked by a Critical thread never freezes it", _TISD_Interruptible)





; =======================================
; =======================================
; ======= 3/ Collector and writer =======
; =======================================
; =======================================

_TISD_PhaseWords(World) {
	Start := "The full configuration ", Collect := World.collect
	World.write := (*) => (World.steps .= "w", _TIOC_Raise("disk"))
	AssertContains(_TISD_Expect(World, 0, "cw", -1000, () => _TISD_Attempt(World)), Start . "writer raised an error: disk.")
	World.collect := _TIOC_Raise.Bind("no menu")
	AssertContains(_TISD_Expect(World, 0, "", -1000, () => _TISD_Attempt(World)), Start . "collector raised an error: no menu.")
	World.collect := (*) => "rows"
	AssertContains(_TISD_Expect(World, 0, "", -1000, () => _TISD_Attempt(World)),
		Start . "collector raised an error: The full configuration collector must return an Array.")
	World.collect := Collect
	for Image in [0, Map(), Map("status", "error", "kind", "rendered", "source_content", "", "source_present", 0),
			Map("status", "ok", "kind", "refused", "source_content", "", "source_present", 0)] {
		Given := Image
		Log := _TICA_Watch(TOML_BuildConfigUpdatedContent, (*) => { answer: Given },
			() => _TISD_Expect(World, 0, "", -1000, () => _ConfigDrainFullSave(0, _TIOQ_Timer, 0, World.collect)))
		AssertContains(Log, Start . "source raised an error: The full configuration source could not be admitted.")
	}
}
_TISD_Case("a save that raises says in which step", _TISD_PhaseWords)

_TISD_DefaultWriter(World) {
	Preserved := []
	_TICA_Watch(ConfigFullSnapshotPreserveObsoleteSource, (*) => Preserved.Push(1),
		() => _TISD_Expect(World, 1, "c", 0, () => _ConfigDrainFullSave(0, _TIOQ_Timer, 0, World.collect)))
	AssertEqual(1, Preserved.Length, "entries of older versions are kept by the driver's own writer")
}
_TISD_Case("the driver's writer keeps what it does not own", _TISD_DefaultWriter)

_TISD_NothingLeft(World) {
	Asked := []
	_TICA_Watch(_ConfigArmFullSaveRetry, (*) => Asked.Push(1),
		() => _TISD_Expect(World, 1, "cw", 0, () => _TISD_Attempt(World)))
	AssertEqual(0, Asked.Length)
}
_TISD_Case("a save that settled everything asks for no other", _TISD_NothingLeft)

; A request accepted while the writer runs is not covered by that write.
_TISD_NewerRequest(World) {
	World.write := (*) => (World.steps .= "w", _ConfigFullSaveRequest(true, World.path), 1)
	_TISD_Expect(World, 1, "cw", -100, () => _TISD_Attempt(World))
	AssertTrue(_ConfigFullSaveHasPending())
	World.state.timer_armed := false, World.steps := ""
	AssertEqual(0, _ConfigDrainFullSave(World.write, _TIOQ_ThrowingTimer, 0, World.collect),
		"a newer request nobody will retry is a failure")
	AssertEqual("cw", World.steps)
}
_TISD_Case("a request made during the write gets its own", _TISD_NewerRequest)

_TISD_Unacknowledged(World) {
	_TICA_Watch(_ConfigFullSaveAcknowledge, (*) => { answer: 0 },
		() => _TISD_Expect(World, 0, "cw", -1000, () => _TISD_Attempt(World)))
	AssertTrue(_ConfigFullSaveHasPending())
}
_TISD_Case("a write that is not acknowledged is not a success", _TISD_Unacknowledged)





; ======================================
; ======================================
; ======= 4/ Boot-optional saves =======
; ======================================
; ======================================

; A boot-optional save is dropped, not written, once the file is not the image
; the boot read. Image is that boot image, 0 for none.
_TISD_Optional(World, Image, Outcome, Steps, Delay := 0) {
	State := World.state := _ConfigFullSaveCoordinator(_TIOQ_Fresh())
	Generation := _TICA_Watch(_ConfigFullSaveCaptureOptionalBootSource, (*) => { answer: Image },
		() => _ConfigFullSaveRequest(false, World.path))
	AssertEqual(1, Generation)
	_TISD_Expect(World, Outcome, Steps, Delay, () => _ConfigDrainFullSave(0, _TIOQ_Timer, 0, World.collect))
	return State
}

_TISD_OptionalRows(World) {
	State := _TISD_Optional(World, 0, 1, "")
	AssertEqual(0, State.committed_generation, "a boot that read no image has nothing to canonicalize")
	AssertFalse(FSStrictExists(World.path))
	State := _TISD_Optional(World, { source: "", present: 0 }, 1, "c")
	AssertEqual(1, State.committed_generation, "an absent file still absent may be written")
}
_TISD_Case("a boot-optional save of an absent file needs a boot that saw it absent", _TISD_OptionalRows)

_TISD_OptionalPresent(Path) {
	World := { path: Path, steps: "" }
	World.collect := (*) => (World.steps .= "c", [])
	Source := FSReadUtf8Exact(Path), Other := StrUpper(Source)
	AssertFalse(Source == Other, "the fixture needs a letter")
	State := _TISD_Optional(World, { source: "", present: 0 }, 1, "")
	AssertEqual(0, State.committed_generation, "a file created since the boot is somebody's choice")
	State := _TISD_Optional(World, { source: Source, present: 0 }, 1, "")
	AssertEqual(0, State.committed_generation, "whatever it holds")
	State := _TISD_Optional(World, { source: Other, present: 1 }, 1, "")
	AssertEqual(0, State.committed_generation, "so is a letter whose case changed")
	State := _TISD_Optional(World, { source: Source, present: 1 }, 1, "c")
	AssertEqual(1, State.committed_generation, "the image the boot read may be written back")
	AssertEqual(Source, FSReadUtf8Exact(Path))
}
Test("io save decision: a boot-optional save writes only over the image it read",
	_CFGFS_DurableDebtFixture.Bind(_TISD_OptionalPresent))

_TISD_OptionalOvertaken(World) {
	_TICA_Watch(_ConfigFullSaveAbandonThrough, (*) => { answer: 0 }, () => _TISD_Optional(World, 0, 2, "", -100))
	AssertTrue(_ConfigFullSaveHasPending(), "a request that became mandatory is not dropped")
}
_TISD_Case("an optional save that cannot be dropped is retried", _TISD_OptionalOvertaken)





; ==================================
; ==================================
; ======= 5/ Retained writes =======
; ==================================
; ==================================

_TISD_DebtWords(Path) {
	global LOGGER_MIN_LEVEL
	State := _ConfigFullSaveCoordinator(_TIOQ_Fresh())
	AssertEqual(1, _ConfigFullSaveRequest(true, Path))
	_TICA_Debt(Path)
	World := { state: State, steps: "" }
	Log := _TISD_Expect(World, 0, "", 0, () => SaveFullConfig(0, _TIOQ_Timer))
	AssertContains(Log, "A retained durable publication debt permits only a genuine default full-save "
		. "reconciliation of existing requests.")
	Conflict := "The accepted full-save request conflicts with retained durable publication state; "
		. "both remain pending until explicit reconciliation."
	Saved := LOGGER_MIN_LEVEL
	LOGGER_MIN_LEVEL := Saved == "DEBUG" ? "INFO" : "DEBUG"
	try Log := _TISD_Expect(World, 0, "", -1000, () => _ConfigDrainFullSave(0, _TIOQ_Timer))
	finally LOGGER_MIN_LEVEL := Saved
	AssertContains(Log, Conflict)
	Lookalike := State.Clone()
	_ConfigFullSaveCoordinator(Lookalike)
	AssertEqual(0, _ConfigDrainFullSave(0, _TIOQ_Timer), "a coordinator that accepted nothing settles nothing")
	_ConfigFullSaveCoordinator(_TIOQ_Fresh())
	AssertEqual(0, _ConfigDrainFullSave(0, _TIOQ_Timer), "nor does one that says that nothing is owed")
	_ConfigFullSaveCoordinator(State)
	Log := _TISD_Expect(World, 1, "", 0, () => _ConfigDrainFullSave(0, _TIOQ_Timer))
	AssertFalse(InStr(Log, Conflict), "a settled write leaves no complaint")
}
Test("io save decision: a retained write is settled by the driver's own save only",
	_CFGFS_DurableDebtFixture.Bind(_TISD_DebtWords))

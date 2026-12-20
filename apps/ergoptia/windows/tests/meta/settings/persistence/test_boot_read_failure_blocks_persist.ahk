; tests/meta/settings/persistence/test_boot_read_failure_blocks_persist.ahk

; ==============================================================================
; MODULE: Regression — a transiently unreadable config.toml must never be
;         overwritten with defaults (config-boot-read-failed)
; DESCRIPTION:
; The whole feature configuration could be destroyed by a lock that lasted a few
; hundred milliseconds. Start the driver while config.toml is briefly held by a
; sync client, an AV real-time scan or a backup job, and:
;
;   1. ApplyConfigToml called ReadTomlFile, which caught the sharing violation
;      and returned "";
;   2. `loop parse, ""` applied ZERO overrides, so Features stayed at
;      ManifestBuildFeaturesMap() defaults — and the apply still logged
;      SUCCESS "0 value(s)", indistinguishable from a genuinely fresh config;
;   3. the lock cleared before the -500 ms boot timer fired SaveFullConfig,
;      which re-collected that DEFAULT tree and wrote it out successfully,
;      replacing every one of the user's settings with factory values.
;
; ROOT CAUSE ENCODED: ReadTomlFile collapsed "unreadable" into "empty" and
; exposed no signal to later writers. TOML_BatchWrite's own TOML_ReadFailed
; guard structurally cannot catch this case — it re-parses at WRITE time, and by
; then the lock has cleared, so the write looks safe while the payload it was
; handed is already defaults. The distinction therefore has to be latched at
; READ time and survive until the process restarts.
;
; The three assertions below are the three links of that chain: the sentinel is
; raised, the apply refuses to pretend it succeeded, and the persist declines.
; Breaking any single link re-opens the data loss, so each is asserted
; separately rather than through one end-to-end scenario.
;
; SCOPE: behavioural throughout — the failure is provoked with a real exclusive
; file lock, which is exactly the mechanism the field failure used.
; ==============================================================================

#Requires AutoHotkey v2.0

; Deny every sharing mode so a concurrent FileRead fails with OS error 32, the
; same sharing violation a sync client or an AV scanner produces.
global _CBRF_EXCLUSIVE_LOCK_FLAGS := "r-rwd"





; =======================================================================
; =======================================================================
; ======= 1/ An unreadable existing file raises a sticky sentinel =======
; =======================================================================
; =======================================================================

; ReadTomlFile must keep returning "" (no caller may be made to throw), but it
; has to record that "" meant "could not read" rather than "was empty". The flag
; must be STICKY: the whole point is that the file is readable again by the time
; the write happens, so a flag cleared by the next successful read of ANY path
; would be gone exactly when it is needed.
_CBRF_UnreadableExistingFileIsFlagged() {
	Path := A_Temp . "\ergopti_test_cbrf_locked_" . A_TickCount . ".toml"
	try FileDelete(Path)
	FileAppend("[layout]`nenabled = false`n", Path, "UTF-8")

	Lock := FileOpen(Path, _CBRF_EXCLUSIVE_LOCK_FLAGS)
	Assert(Lock != "" and IsObject(Lock), "the test could not take an exclusive lock — it would otherwise assert nothing")
	Content := ReadTomlFile(Path)
	Flagged := TOML_UnreadableFile(Path)
	Lock.Close()

	Assert(Content == "",
		"ReadTomlFile must stay non-throwing and return empty on a sharing violation")
	Assert(Flagged,
		"an EXISTING file that could not be read must be flagged unreadable — returning an empty string with no signal is what let the caller apply defaults and the next writer persist them over the user's real config")

	; A file that is genuinely absent reads empty too, but that is not a failure:
	; flagging it would block the very first save on a fresh install.
	Missing := A_Temp . "\ergopti_test_cbrf_absent_" . A_TickCount . ".toml"
	try FileDelete(Missing)
	ReadTomlFile(Missing)
	Assert(!TOML_UnreadableFile(Missing),
		"a MISSING file must not be flagged — it legitimately reads as empty, and flagging it would block the first save of a fresh install")

	; Only a successful read of the same path may clear it: that read is the
	; proof that anything derived from the file is now trustworthy again.
	Recovered := ReadTomlFile(Path)
	try FileDelete(Path)
	Assert(InStr(Recovered, "enabled = false") > 0, "the file must read back once unlocked")
	Assert(!TOML_UnreadableFile(Path),
		"a later successful read of the same path must clear the flag, or one transient lock would block every save for the rest of the session")
}





; ====================================================================
; ====================================================================
; ======= 2/ The boot apply refuses to report a silent success =======
; ====================================================================
; ====================================================================

; The destructive step needs TWO things to be true: the tree in memory is
; defaults, and something later serializes it. This asserts the first — the
; apply must neither claim success nor leave the caller unable to tell.
; Construct the exact current source before provoking a native read refusal.
; This does not publish a snapshot that could hide the subsequent real lock.
_CBRF_PrepareCurrentSource(Path) {
	Before := FSReadUtf8Exact(Path)
	Boot := ConfigMigrateBoot(Path)
	AssertEqual("current", Boot["status"], "the independent versioned fixture reaches genuine native Boot")
	AssertEqual(0, Boot["read_only"])
	AssertTrue(ConfigSchemaCanPrepareWrite(Path))
	AssertEqual("", TOML_WriteRefusal(Path))
	AssertEqual(Before, FSReadUtf8Exact(Path), "fixture admission does not normalize its source")
}

_CBRF_ApplyRefusesUnreadableConfig() {
	global _ConfigBootReadFailed
	Path := A_Temp . "\ergopti_test_cbrf_apply_" . A_TickCount . ".toml"
	try FileDelete(Path)
	; A real override: if the apply ever ran, this key would flip in the fixture.

	Fixture := Map("layout", Map("enabled", true))
	PrevFlag := _ConfigBootReadFailed
	Lock := 0
	try {
		FileAppend(_CMJFixtureCurrentSource("[layout]`nenabled = false`n"), Path, "UTF-8")
		_CBRF_PrepareCurrentSource(Path)
		_ConfigBootReadFailed := false

		Lock := FileOpen(Path, _CBRF_EXCLUSIVE_LOCK_FLAGS)
		Assert(Lock != "" and IsObject(Lock), "the test could not take an exclusive lock — it would otherwise assert nothing")
		Result := ApplyConfigToml(Fixture, Path)
		Flag := _ConfigBootReadFailed
		Lock.Close()
		Lock := 0

		Assert(Result == -1,
			"ApplyConfigToml must return a FAILURE signal (-1) for an existing-but-unreadable config — returning 0 is indistinguishable from a config that legitimately carried no overrides")
		Assert(Flag,
			"ApplyConfigToml must latch _ConfigBootReadFailed so the deferred boot save knows the feature tree in memory is defaults rather than the user's settings")
		Assert(Fixture["layout"]["enabled"] == true,
			"nothing may be applied from a file that could not be read")
	} finally {
		try {
			if IsObject(Lock)
				Lock.Close()
		} finally {
			_ConfigBootReadFailed := PrevFlag
			try FileDelete(Path)
		}
	}
}

; The success path must keep working unchanged, or the guard would be a
; permanent regression dressed up as a fix.
_CBRF_ApplyStillWorksWhenReadable() {
	global _ConfigBootReadFailed
	Path := A_Temp . "\ergopti_test_cbrf_ok_" . A_TickCount . ".toml"
	try FileDelete(Path)

	Fixture := Map("layout", Map("enabled", true))
	PrevFlag := _ConfigBootReadFailed
	Lock := 0
	try {
		FileAppend(_CMJFixtureCurrentSource("[layout]`nenabled = false`n"), Path, "UTF-8")
		_CBRF_PrepareCurrentSource(Path)
		_ConfigBootReadFailed := false
		Result := ApplyConfigToml(Fixture, Path)
		Flag := _ConfigBootReadFailed

		Assert(Result >= 1, "a readable config must still apply its overrides")
		Assert(Fixture["layout"]["enabled"] == false, "the override must reach the Features tree")
		Assert(!Flag, "a readable config must not latch the failure flag")
	} finally {
		try {
			if IsObject(Lock)
				Lock.Close()
		} finally {
			_ConfigBootReadFailed := PrevFlag
			try FileDelete(Path)
		}
	}
}





; ================================================================
; ================================================================
; ======= 3/ The persist declines while the flag is raised =======
; ================================================================
; ================================================================

; The last link: even with the file readable again and the driver fully ready,
; SaveFullConfig must refuse, because what it would serialize is the default
; tree that step 2 proved was never overridden.
;
; The ordinary refusal retains its exact mandatory intent. A separate control
; opens only the latch and observes the same request's real native publication;
; fixture cleanup settles its own obligation without touching the caller's.
_CBRF_CaptureSaveRuntime() {
	global ConfigurationFile, _DriverReady, _ConfigBootReadFailed, _ConfigBootRejectedOverrides
	return Map("path_set", IsSet(ConfigurationFile),
		"path", IsSet(ConfigurationFile) ? ConfigurationFile : "",
		"ready_set", IsSet(_DriverReady), "ready", IsSet(_DriverReady) ? _DriverReady : false,
		"flag_set", IsSet(_ConfigBootReadFailed),
		"flag", IsSet(_ConfigBootReadFailed) ? _ConfigBootReadFailed : false,
		"rejected_set", IsSet(_ConfigBootRejectedOverrides),
		"rejected", IsSet(_ConfigBootRejectedOverrides) ? _ConfigBootRejectedOverrides : 0)
}

_CBRF_RestoreSaveRuntime(Runtime) {
	global ConfigurationFile, _DriverReady, _ConfigBootReadFailed, _ConfigBootRejectedOverrides
	if Runtime["path_set"]
		ConfigurationFile := Runtime["path"]
	else
		ConfigurationFile := unset
	if Runtime["ready_set"]
		_DriverReady := Runtime["ready"]
	else
		_DriverReady := unset
	if Runtime["flag_set"]
		_ConfigBootReadFailed := Runtime["flag"]
	else
		_ConfigBootReadFailed := unset
	if Runtime["rejected_set"]
		_ConfigBootRejectedOverrides := Runtime["rejected"]
	else
		_ConfigBootRejectedOverrides := unset
}

; Settle only this fixture's accepted intent with the actual native publisher.
; The caller's coordinator remains detached and is restored by the outer finally.
_CBRF_DrainFixtureIntent(State, Target) {
	global _ConfigBootReadFailed, _ConfigBootRejectedOverrides, CONFIG_SAVE_OK
	AssertTrue(_ConfigFullSaveCoordinator() == State)
	AssertFalse(_ConfigWriteTerminalIsActive(), "cleanup never releases a foreign terminal owner")
	if State.requested_generation <= State.settled_generation
		return
	AssertEqual(Target, State.bound_path, "cleanup drains only the fixture's captured source")
	AssertEqual(_ConfigWriteLeaseKey(Target), State.bound_path_key)
	Before := FSReadUtf8Exact(Target)
	_ConfigBootReadFailed := false
	_ConfigBootRejectedOverrides := 0
	AssertTrue(ConfigFullStateCanPersist(), "only the fixture's read latch is withdrawn for its native cleanup")
	AssertEqual(CONFIG_SAVE_OK, _ConfigDrainFullSave(0, (*) => true, 0, () => []),
		"a genuine native no-change ACK settles the fixture's original request")
	AssertEqual(Before, FSReadUtf8Exact(Target))
	AssertFalse(_ConfigFullSaveHasPending())
	AssertEqual(State.requested_generation, State.committed_generation)
	AssertEqual(State.requested_generation, State.settled_generation)
}

_CBRF_SaveDeclinesWhileFlagged(FailAfterRefusal := false) {
	global _ConfigBootReadFailed, ConfigurationFile, _DriverReady, _ConfigBootRejectedOverrides
	; Each call needs a path no earlier call bound: two calls inside one tick
	; shared a path whose migration row had already left its prepared phase.
	static Calls := 0
	Calls += 1
	Target := A_Temp . "\ergopti_test_cbrf_save_" . ProcessExist() . "_" . A_TickCount . "_" . Calls . ".toml"
	Runtime := _CBRF_CaptureSaveRuntime()
	Coordinator := _ConfigFullSaveCoordinator()
	FixtureState := 0
	BeforeProperties := Map()
	for Name, Value in ObjOwnProps(Coordinator)
		BeforeProperties[Name] := Value
	try {
		try FileDelete(Target)
		; Content that is unmistakably the user's, so any rewrite is visible.
		FileAppend(_CMJFixtureCurrentSource("[layout]`nenabled = false`n"), Target, "UTF-8")
		_CBRF_PrepareCurrentSource(Target)
		Before := FileRead(Target, "UTF-8")
		; The explicit refusal records intent in this fixture's own coordinator.
		; Restore the caller's exact obligation instead of draining or clearing it.
		_ConfigFullSaveCoordinator({
			requested_generation: 0, committed_generation: 0, settled_generation: 0,
			terminal_required_generation: 0, bound_path: "", bound_path_key: "",
			reload_required: false, timer_armed: false, reported_failure_generation: 0
		})
		FixtureState := _ConfigFullSaveCoordinator()
		AssertFalse(_ConfigWriteTerminalIsActive(), "the fresh fixture does not inherit a terminal barrier")
		ConfigurationFile     := Target
		_DriverReady          := true
		_ConfigBootReadFailed := false
		_ConfigBootRejectedOverrides := 0
		AssertTrue(ConfigFullStateCanPersist(), "genuine current source and all other admission gates are open before the unreadable-boot latch")
		AssertEqual(0, _ConfigFullSaveCoordinator().requested_generation)
		AssertFalse(_ConfigFullSaveHasPending())
		_ConfigBootReadFailed := true
		; The caught state is the verdict: an Error with an empty message is still
		; a throw, and a message sentinel alone accepted it.
		Caught  := false
		Threw   := ""
		Refused := ""
		try Refused := SaveFullConfig()
		catch as e {
			Caught := true
			Threw := Type(e) . ": " . e.Message
		}
		After := FileRead(Target, "UTF-8")
		Assert(!Caught,
			"SaveFullConfig must DECLINE cleanly, not throw: it runs from a boot timer where an exception is invisible. Got: " . Threw)
		Assert(Refused == false,
			"SaveFullConfig must return false when it refuses, so the refusal is distinguishable from the !_DriverReady deferral (which returns nothing) and from a save that ran")
		Assert(After == Before,
			"SaveFullConfig must not rewrite config.toml while _ConfigBootReadFailed is set — the tree it would serialize is manifest defaults, and writing it destroys every setting the user had")

		State := _ConfigFullSaveCoordinator()
		AssertEqual(1, State.requested_generation, "the real refused explicit save still owns one accepted intent")
		AssertEqual(1, State.terminal_required_generation, "refusing serialization does not abandon mandatory intent")
		AssertEqual(0, State.committed_generation, "the refused fixture has no disk ACK")
		AssertEqual(0, State.settled_generation, "the refused fixture has not settled its intent")
		AssertTrue(_ConfigFullSaveHasPending(), "accepted intent stays pending within its own fixture")
		AssertEqual(Target, State.bound_path, "the accepted intent belongs to the physical fixture source")
		AssertEqual(_ConfigWriteLeaseKey(Target), State.bound_path_key)
		AssertFalse(State.timer_armed, "boot refusal must not arm a retry timer")
		AssertFalse(State.reload_required)
		AssertEqual(0, State.reported_failure_generation)
		if FailAfterRefusal
			throw Error("CBRF fixture cleanup control after genuine refusal")
	} finally {
		try {
			if IsObject(FixtureState)
				_CBRF_DrainFixtureIntent(FixtureState, Target)
			try FileDelete(Target)
		} finally {
			try _ConfigFullSaveCoordinator(Coordinator)
			finally _CBRF_RestoreSaveRuntime(Runtime)
		}
	}
	AssertTrue(_ConfigFullSaveCoordinator() == Coordinator, "normal cleanup restores the exact caller coordinator")
	AfterProperties := Map()
	for Name, Value in ObjOwnProps(Coordinator)
		AfterProperties[Name] := Value
	AssertEqual(BeforeProperties.Count, AfterProperties.Count)
	for Name, Value in BeforeProperties {
		AssertTrue(AfterProperties.Has(Name), "cleanup preserves every caller coordinator field")
		AssertEqual(Value, AfterProperties[Name], "cleanup leaves caller coordinator fields unchanged")
	}
}


; The order "latch before collection before publication" is driven by
; _CBRF_LatchBlocksOnlyCollection below: the refused save never reaches its
; collector or the disk, and the same request publishes once only the latch
; changes. This test drives the source receipt the publisher is bound to: the
; candidate carries the physical bytes and presence it was built from, and a
; refused native admission leaves the file untouched.
_CBRF_SourceReceiptAndAdmission() {
	Path := A_Temp . "\ergopti_test_cbrf_receipt_" . A_TickCount . ".toml"
	try FileDelete(Path)
	try {
		Source := _CMJFixtureCurrentSource("[layout]`nenabled = false`n")
		FileAppend(Source, Path, "UTF-8")
		_CBRF_PrepareCurrentSource(Path)
		Before := FSReadUtf8Exact(Path)
		Updates := [{ Section: "layout", Key: "enabled", Value: TOML_Bool(true) }]
		Built := TOML_BuildConfigUpdatedContent(Path, Updates)
		AssertEqual("ok", Built["status"])
		AssertEqual(1, Built["source_present"], "the receipt records the source it read")
		AssertEqual(Before, Built["source_content"], "the receipt carries the exact physical bytes")
		AssertTrue(InStr(Built["content"], "enabled = true") > 0, "the candidate holds the update")
		AssertFalse(TOML_ConfigBatchWrite(Path, Updates, [], () => false) == 1,
			"a refused native admission is never acknowledged")
		AssertEqual(Before, FSReadUtf8Exact(Path), "a refused admission leaves the user's file untouched")
		AssertTrue(TOML_ConfigBatchWrite(Path, Updates) == 1, "the gateway returns the native ACK unchanged")
		AssertTrue(InStr(FSReadUtf8Exact(Path), "enabled = true") > 0, "an admitted write publishes")
		FileDelete(Path)
		Absent := TOML_BuildConfigUpdatedContent(Path, Updates)
		AssertEqual(0, Absent["source_present"], "a missing source is recorded as absent")
		AssertEqual("", Absent["source_content"])
	} finally {
		try FileDelete(Path)
	}
}


Test("meta config-boot-read-failed: an unreadable existing TOML raises a sticky sentinel",
	_CBRF_UnreadableExistingFileIsFlagged)
Test("meta config-boot-read-failed: the boot apply refuses an unreadable config",
	_CBRF_ApplyRefusesUnreadableConfig)
Test("meta config-boot-read-failed: a readable config still applies",
	_CBRF_ApplyStillWorksWhenReadable)
Test("meta config-boot-read-failed: the persist declines while the sentinel is raised",
	_CBRF_SaveDeclinesWhileFlagged)
Test("meta config-boot-read-failed: the persist binds the exact source receipt and refused admissions write nothing",
	_CBRF_SourceReceiptAndAdmission)

; Preserve an existing caller obligation through both successful assertions and
; a deliberately thrown assertion-path error after the same real refusal.
_CBRF_SaveFixtureRestoresPendingCaller() {
	Runtime := _CBRF_CaptureSaveRuntime()
	Coordinator := _ConfigFullSaveCoordinator()
	Caller := {
		requested_generation: 7, committed_generation: 3, settled_generation: 3,
		terminal_required_generation: 7, bound_path: A_Temp . "\ergopti_cbrf_caller.toml",
		bound_path_key: _ConfigWriteLeaseKey(A_Temp . "\ergopti_cbrf_caller.toml"),
		reload_required: true, timer_armed: true, reported_failure_generation: 2
	}
	BeforeProperties := Map()
	for Name, Value in ObjOwnProps(Caller)
		BeforeProperties[Name] := Value
	try {
		_ConfigFullSaveCoordinator(Caller)
		for FailAfterRefusal in [false, true] {
			Threw := "", ContractThrew := false
			try _CBRF_SaveDeclinesWhileFlagged(FailAfterRefusal)
			catch as Err {
				ContractThrew := true
				Threw := Err.Message
			}
			AssertEqual(FailAfterRefusal, ContractThrew, "The real cleanup fixture must preserve its actual exception outcome.")
			AssertEqual(FailAfterRefusal ? "CBRF fixture cleanup control after genuine refusal" : "", Threw)
			AssertTrue(_ConfigFullSaveCoordinator() == Caller, "cleanup must restore the original caller object after either exit")
			AfterProperties := Map()
			for Name, Value in ObjOwnProps(Caller)
				AfterProperties[Name] := Value
			AssertEqual(BeforeProperties.Count, AfterProperties.Count)
			for Name, Value in BeforeProperties {
				AssertTrue(AfterProperties.Has(Name))
				AssertEqual(Value, AfterProperties[Name], "foreign pending intent must not be cleared, acknowledged or rebound")
			}
			AssertTrue(_ConfigFullSaveHasPending(), "cleanup retains the caller's own preexisting pending obligation")
			RestoredRuntime := _CBRF_CaptureSaveRuntime()
			for Name, Value in Runtime
				AssertEqual(Value, RestoredRuntime[Name], "cleanup restores runtime values and definedness after either exit")
		}
	} finally {
		try _ConfigFullSaveCoordinator(Coordinator)
		finally _CBRF_RestoreSaveRuntime(Runtime)
	}
}
Test("meta config-boot-read-failed: refused save fixture preserves caller intent on normal and throwing exits",
	_CBRF_SaveFixtureRestoresPendingCaller)

; A refusal alone could also be an unrelated collector error. This control opens
; every other gate and proves the same native request reaches collection only
; after its unreadable-boot latch is removed, then retires by real disk ACK.
_CBRF_LatchBlocksOnlyCollection() {
	global ConfigurationFile, _DriverReady, _ConfigBootReadFailed, _ConfigBootRejectedOverrides
	global CONFIG_SAVE_FAILED, CONFIG_SAVE_OK
	Target := A_Temp . "\ergopti_test_cbrf_reachable_" . A_TickCount . ".toml"
	Runtime := _CBRF_CaptureSaveRuntime()
	Coordinator := _ConfigFullSaveCoordinator()
	FixtureState := 0
	Calls := Map("collector", 0, "timer", 0)
	Collect := () => (Calls["collector"] += 1, [])
	Timer := (*) => (Calls["timer"] += 1, true)
	try {
		FileAppend(_CMJFixtureCurrentSource("[layout]`nenabled = false`n"), Target, "UTF-8")
		_CBRF_PrepareCurrentSource(Target)
		Before := FSReadUtf8Exact(Target)
		_ConfigFullSaveCoordinator({
			requested_generation: 0, committed_generation: 0, settled_generation: 0,
			terminal_required_generation: 0, bound_path: "", bound_path_key: "",
			reload_required: false, timer_armed: false, reported_failure_generation: 0
		})
		FixtureState := _ConfigFullSaveCoordinator()
		AssertFalse(_ConfigWriteTerminalIsActive())
		ConfigurationFile := Target
		_DriverReady := true
		_ConfigBootRejectedOverrides := 0
		_ConfigBootReadFailed := false
		AssertTrue(ConfigFullStateCanPersist())
		_ConfigBootReadFailed := true
		AssertEqual(CONFIG_SAVE_FAILED, SaveFullConfig(0, Timer, true, 0, Collect))
		AssertEqual(0, Calls["collector"], "the actual latch refuses before the controlled collector")
		AssertEqual(0, Calls["timer"])
		AssertEqual(1, FixtureState.requested_generation)
		AssertEqual(0, FixtureState.committed_generation)
		AssertEqual(Before, FSReadUtf8Exact(Target))
		_ConfigBootReadFailed := false
		AssertEqual(CONFIG_SAVE_OK, _ConfigDrainFullSave(0, Timer, 0, Collect),
			"the real publisher drains the same request after only the latch changes")
		AssertEqual(1, Calls["collector"])
		AssertEqual(0, Calls["timer"])
		AssertEqual(1, FixtureState.requested_generation, "draining never creates a second obligation")
		AssertEqual(1, FixtureState.committed_generation)
		AssertEqual(1, FixtureState.settled_generation)
		AssertFalse(_ConfigFullSaveHasPending())
		AssertEqual(Before, FSReadUtf8Exact(Target))
	} finally {
		try {
			if IsObject(FixtureState)
				_CBRF_DrainFixtureIntent(FixtureState, Target)
			try FileDelete(Target)
		} finally {
			try _ConfigFullSaveCoordinator(Coordinator)
			finally _CBRF_RestoreSaveRuntime(Runtime)
		}
	}
}
Test("meta config-boot-read-failed: the actual latch blocks collection before a native same-request repair",
	_CBRF_LatchBlocksOnlyCollection)

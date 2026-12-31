; tests/unit/settings/engine/migration/boot/test_boot_requests.ahk

; ==============================================================================
; MODULE: Config Boot Requests
; DESCRIPTION:
; What the boot owner of config.toml answers to a question about a file, what it
; counts, and when it may skip comparing the live registry again.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Names and Owners =======
; ===================================
; ===================================

_MBQ_EveryRequestIsCounted() {
	global ConfigMigrateBootRequestCalls
	Kept := ConfigMigrateBootRequestCalls, Seams := _TXM_Seams(), Names := []
	ConfigMigrateBootRequestCalls := Map()
	try {
		Seams.Stub(PerfCount, (Name, *) => (Names.Push(Name), true))
		for Request in ["known", "check_write"] {
			ConfigMigrateBoot("", Request), ConfigMigrateBoot("", Request)
			AssertEqual(2, ConfigMigrateBootRequestCalls[Request], "calls counted for " . Request)
			AssertEqual("config_migrate.request." . Request, Names[Names.Length])
		}
		AssertEqual(4, Names.Length)
		_RCA_Refuses(() => ConfigMigrateBoot("", "forget"), "Unknown configuration journal request")
		_RCA_Refuses(() => ConfigMigrateBoot("", 5), "Unknown configuration journal request")
		AssertEqual(2, ConfigMigrateBootRequestCalls.Count, "an unknown request is not counted")
	} finally {
		Seams.Restore()
		ConfigMigrateBootRequestCalls := Kept
	}
}
Test("config boot requests: every known request is counted by name, an unknown one refused (boot-request-count)",
	_MBQ_EveryRequestIsCounted)

; A request that names no real owner is refused before the file is adopted.
_MBQ_OwnerlessRequestsAdoptNothing() {
	_MJM_Owned(_MJM_Current(), Body, false)
	Body(Path, Locator, Bundle) {
		AssertEqual("prepared", ConfigTransitionPrepare(Locator, [ConfigTransitionPresentTarget(Path,
			_MJM_Current("extra = 1`n"))], ConfigTransitionProductionPort())["kind"])
		Seams := _TXM_Seams(), Foreign := "none"
		Refused(Name, Request, Args*) {
			AssertEqual(0, ConfigMigrateBoot(Path, Request, Args*), Name)
			AssertEqual(0, ConfigMigrateBoot(Path, "known"), Name . ": the file is not adopted")
		}
		try {
			Refused("preparing without an owner", "prepare_owned")
			Refused("preparing for a look-alike owner", "prepare_owned", , {})
			_MBS_At(Seams, _ConfigWriteLeaseSelectOwner,
				(Count, Args) => { answer: Args[2] == Foreign ? false : {} })
			Refused("recovering without an owner", "capture_recovery", Locator)
			Refused("recovering without a journal", "capture_recovery", , Bundle)
			Refused("a journal that is no text", "capture_recovery", 5, Bundle)
			Refused("an empty journal path", "capture_recovery", "", Bundle)
			Foreign := Path
			Refused("a file the owner does not hold", "capture_recovery", Locator, Bundle)
			Foreign := Locator
			Refused("a journal the owner does not hold", "capture_recovery", Locator, Bundle)
		} finally Seams.Restore()
		AssertTrue(HasMethod(ConfigMigrateBoot(Path, "capture_recovery", Locator, Bundle), "Call"))
		AssertEqual(1, ConfigMigrateBoot(Path, "known"), "the genuine owner adopts it")
	}
}
Test("config boot requests: a request without its real owner adopts nothing (boot-request-owner)",
	_MBQ_OwnerlessRequestsAdoptNothing)





; =========================
; =========================
; ======= 2/ Status =======
; =========================
; =========================

; The raw answer, which the public reader would replace by "" on a throw.
_MBQ_Status(Path) {
	return ConfigMigrateBoot(Path, "read_only_status")
}

_MBQ_StatusNamesTheRefusedSchema() {
	Oldest := ConfigMigrateShippedRegistry()["oldest"]
	for Row in [["newer", 99999], ["invalid", '"x"'], ["unsupported", Oldest - 1], ["migrate", Oldest]] {
		Expected := Row[1]
		_MJM_With("[_meta]`nschema_version = " . Row[2] . "`n", Body)
	}
	Body(Path, Dir) {
		AssertEqual("", _MBQ_Status(Path), "a file never seen has no status")
		AssertEqual(0, ConfigMigrateBoot(Path, "close_boot_reads"), "and no reads to close")
		AssertEqual(Expected, ConfigMigrateBoot(Path, "prepare")["status"])
		Shown := Expected == "migrate" ? "" : Expected
		AssertEqual(Shown, _MBQ_Status(Path), "prepared")
		try {
			_MBS_RegistryChanged()
			AssertEqual("", _MBQ_Status(Path), "a changed registry vouches for nothing")
			AssertEqual(0, ConfigMigrateBoot(Path, "capture_read"), "and lends no read")
		} finally _MBS_RegistryChanged(false)
		ConfigMigrateBoot(Path)
		AssertEqual(Shown, _MBQ_Status(Path), "after the boot")
	}
}
Test("config boot requests: the status names newer, invalid and unsupported files only (boot-status)",
	_MBQ_StatusNamesTheRefusedSchema)

_MBQ_UnreadFileHasNoStatus() {
	_MJM_With(_MJM_Current(), Body)
	Body(Path, Dir) {
		Lock := FileOpen(Path, "r-rwd")
		try AssertEqual(0, ConfigMigrateBoot(Path, "prepare"))
		finally Lock.Close()
		AssertEqual("", _MBQ_Status(Path), "a file that was never read has no status")
		AssertEqual(0, ConfigMigrateBoot(Path, "capture_read"), "and no first image to compare a read with")
	}
}
Test("config boot requests: a file that could not be read has no status (boot-status-unread)",
	_MBQ_UnreadFileHasNoStatus)





; =======================================
; =======================================
; ======= 3/ Registry Comparisons =======
; =======================================
; =======================================

; Runs Body(Path, Shadow) on a newer, prepared file; Shadow is its private copy of
; the registry. Both comparison memos are emptied after each test.
_MBQ_Compared(Body) {
	_MJM_With("[_meta]`nschema_version = 99999`n", Inner)
	Inner(Path, Dir) {
		global ConfigMigrateRegistryProof, ConfigMigrateBootReadProof
		Read() {
			_MBQ_Status(Path)
			return ConfigMigrateRegistryProof.shadow
		}
		try {
			AssertEqual("newer", ConfigMigrateBoot(Path, "prepare")["status"])
			Body(Path, ConfigMigrateWithRegistryProof(Read))
		} finally _MBQ_Memo(0, 0, 0, false, 0, 0)
	}
}

_MBQ_Memo(Depth, Registry, Shadow, Open, ReadRegistry, ReadShadow) {
	global ConfigMigrateRegistryProof, ConfigMigrateBootReadProof
	Proof := ConfigMigrateRegistryProof, Read := ConfigMigrateBootReadProof
	Proof.depth := Depth, Proof.registry := Registry, Proof.shadow := Shadow
	Read.open := Open, Read.registry := ReadRegistry, Read.shadow := ReadShadow
}

; Comparisons one request pays for.
_MBQ_Compares(Path, Request) {
	global ConfigMigrateRegistryDeepCompares
	Before := ConfigMigrateRegistryDeepCompares
	ConfigMigrateBoot(Path, Request)
	return ConfigMigrateRegistryDeepCompares - Before
}

; A memo spares the comparison only for the same registry, the same private copy
; and a request it may serve.
_MBQ_MemoServesOnlyItsOwnPair() {
	_MBQ_Compared(Body)
	Body(Path, Shadow) {
		Live := ConfigMigrateShippedRegistry(), Other := Map()
		for Row in [["no memo", 1, "read_only_status", 0, 0, 0, false, 0, 0],
			["the scope's pair", 0, "read_only_status", 1, Live, Shadow, false, 0, 0],
			["another registry in the scope", 1, "read_only_status", 1, Other, Shadow, false, 0, 0],
			["another copy in the scope", 1, "read_only_status", 1, Live, Other, false, 0, 0],
			["a pair without a scope", 1, "read_only_status", 0, Live, Shadow, false, 0, 0],
			["a fresh check in the scope", 1, "close_boot_reads", 1, Live, Shadow, true, Live, Shadow],
			["the stretch's pair", 0, "read_only_status", 0, 0, 0, true, Live, Shadow],
			["another registry in the stretch", 1, "read_only_status", 0, 0, 0, true, Other, Shadow],
			["another copy in the stretch", 1, "read_only_status", 0, 0, 0, true, Live, Other],
			["a pair without a stretch", 1, "read_only_status", 0, 0, 0, false, Live, Shadow],
			["a read in the stretch", 0, "capture_read", 0, 0, 0, true, Live, Shadow],
			["a write check in the stretch", 0, "check_write", 0, 0, 0, true, Live, Shadow],
			["a no-op in the stretch", 1, "capture_noop", 0, 0, 0, true, Live, Shadow]] {
			_MBQ_Memo(Row[4], Row[5], Row[6], Row[7], Row[8], Row[9])
			AssertEqual(Row[2], _MBQ_Compares(Path, Row[3]), Row[1])
		}
	}
}
Test("config boot requests: a memo spares only the comparison it proved (boot-compare-memo)",
	_MBQ_MemoServesOnlyItsOwnPair)

; A comparison is remembered where a scope or a stretch is open, and nowhere else.
_MBQ_ComparisonIsRememberedInItsScope() {
	_MBQ_Compared(Body)
	Body(Path, Shadow) {
		global ConfigMigrateRegistryProof, ConfigMigrateBootReadProof
		Live := ConfigMigrateShippedRegistry(), Read := ConfigMigrateBootReadProof
		_MBQ_Memo(0, 0, 0, false, 0, 0), _MBQ_Status(Path)
		AssertEqual(0, ConfigMigrateRegistryProof.registry), AssertEqual(0, Read.registry)
		_MBQ_Memo(1, 0, 0, false, 0, 0), _MBQ_Status(Path)
		AssertTrue(ConfigMigrateRegistryProof.registry == Live && ConfigMigrateRegistryProof.shadow == Shadow)
		AssertEqual(0, Read.registry, "a closed stretch remembers nothing")
		_MBQ_Memo(0, 0, 0, true, 0, 0), _MBQ_Status(Path)
		AssertTrue(Read.registry == Live && Read.shadow == Shadow)
		AssertEqual(0, ConfigMigrateRegistryProof.registry, "a closed scope remembers nothing")
	}
}
Test("config boot requests: a comparison is remembered only while its scope is open (boot-compare-remember)",
	_MBQ_ComparisonIsRememberedInItsScope)

; Each check is counted, named after its request and its callers, and timed.
_MBQ_ComparisonNamesItsOwner() {
	_MBQ_Compared(Body)
	Body(Path, Shadow) {
		global ConfigMigrateRegistryChecks, ConfigMigrateBootReadProof
		Seams := _TXM_Seams(), Spent := [], Checks := ConfigMigrateRegistryChecks
		Kept := ConfigMigrateDeepCompareOwnersTake()
		try {
			Seams.Stub(PerfStage_Begin, (*) => 41)
			Seams.Stub(PerfStage_End, (Label, Started, *) => (Spent.Push(Label . "@" . Started), 0))
			AssertEqual("newer", ConfigSchemaReadOnlyStatus(Path))
			AssertEqual(1, ConfigMigrateRegistryChecks - Checks)
			ConfigMigrateBootReadProof.open := true
			AssertTrue(ConfigMigrateBootReadsClose(Path))
		} finally Seams.Restore()
		Owners := ConfigMigrateDeepCompareOwnersTake()
		AssertEqual(2, Owners.Count)
		AssertEqual(1, Owners.Get("read_only_status:ConfigMigrateBoot<ConfigSchemaReadOnlyStatus", 0))
		AssertEqual(1, Owners.Get("close_boot_reads!:ConfigMigrateBoot<ConfigMigrateBootReadsClose", 0))
		AssertEqual(2, Spent.Length)
		for Line in Spent
			AssertEqual("ConfigMigrate.registry_deep_compare@41", Line)
	}
}
Test("config boot requests: a comparison names its request and callers (boot-compare-owner)",
	_MBQ_ComparisonNamesItsOwner)

; A comparison that raises proves nothing.
_MBQ_BrokenComparisonProvesNothing() {
	_MBQ_Compared(Body)
	Body(Path, Shadow) {
		Seams := _TXM_Seams()
		try {
			Seams.Stub(_ConfigMigrateDeepCompareOwnerCount, _TXM_Thrower("count broke"))
			AssertEqual("", _MBQ_Status(Path))
			AssertEqual(0, ConfigMigrateBoot(Path, "close_boot_reads"))
		} finally Seams.Restore()
		AssertEqual("newer", _MBQ_Status(Path))
	}
}
Test("config boot requests: a comparison that raises vouches for nothing (boot-compare-raise)",
	_MBQ_BrokenComparisonProvesNothing)

; One write permission costs one comparison, whatever it checks.
_MBQ_WriteCheckComparesOnce() {
	_MJM_With(_MJM_Current(), Body)
	Body(Path, Dir) {
		AssertEqual("current", ConfigMigrateBoot(Path)["status"])
		AssertEqual(1, _MBQ_Compares(Path, "check_write"))
		AssertEqual(1, ConfigMigrateBoot(Path, "check_write"))
	}
}
Test("config boot requests: a write permission compares the registry once (boot-check-write-once)",
	_MBQ_WriteCheckComparesOnce)

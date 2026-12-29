; tests/unit/settings/engine/migration/boot/test_boot_guards.ahk

; ==============================================================================
; MODULE: Config Boot Guards
; DESCRIPTION:
; The permissions the boot owner of config.toml hands out for a read, a no-op, a
; write or a staged transition: when it refuses to hand one out, and which bytes
; and owner each one still admits when it is used.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Reads and Unchanged =======
; ======================================
; ======================================

; The raw answer to a request that must be refused.
_MBG_Refuses(World, Request, Name, Args*) {
	AssertEqual(0, ConfigMigrateBoot(World.path, Request, Args*), Request . ": " . Name)
}

_MBG_Guard(World, Request, Args*) {
	Guard := ConfigMigrateBoot(World.path, Request, Args*)
	AssertTrue(HasMethod(Guard, "Call"), Request . " hands a permission out")
	return Guard
}

_MBG_ReadsAdmitOnlyWhatTheySaw() {
	Source := _MJM_Current()
	for Booted in [false, true]
		_MBS_Owned(Source, Read, Booted)
	Read(World) {
		Guard := _MBG_Guard(World, "capture_read")
		AssertEqual(1, Guard.Call(Source, 1))
		for Row in [[Source . "x", 1], [Source, 0], [5, 1], [Source, "x"]]
			AssertEqual(0, Guard.Call(Row*))
	}
	_MBS_Owned(Source, Newer)
	Newer(World) {
		AssertTrue(FSWriteDurable(World.path, "[_meta]`nschema_version = 99999`n"))
		_MBG_Refuses(World, "capture_read", "a booted file replaced by a newer one")
		AssertTrue(FSWriteDurable(World.path, Source))
		_MBS_Take(World)
		_MBS_Once(World.seams, _ConfigWriteLeaseSelectOwner, 2, () => { answer: false })
		_MBG_Refuses(World, "capture_read", "an owner lost during the read")
	}
	_MBS_Owned("absent", Absent)
	Absent(World) {
		AssertEqual(1, _MBG_Guard(World, "capture_read").Call("", 0), "a booted absence is readable")
	}
}
Test("config boot guards: a read permission admits only the bytes it saw (boot-guard-read)",
	_MBG_ReadsAdmitOnlyWhatTheySaw)

; What refuses every permission to leave the file as it is.
_MBG_UnchangedRefusals() {
	_MBS_Owned(_MJM_Current(), Prepared, false)
	Prepared(World) {
		_MBG_Refuses(World, "capture_noop", "a file that was only prepared")
	}
	_MBS_Owned(_MJM_Current(), Ready)
	Ready(World) {
		Lock := FileOpen(World.path, "r-rwd")
		try _MBG_Refuses(World, "capture_noop", "a file that cannot be read")
		finally Lock.Close()
		_MBS_At(World.seams, _ConfigCommitOwned, (*) => { answer: true })
		_MBG_Refuses(World, "capture_noop", "an unsettled publication")
		_MBG_Guard(World, "capture_reconcile_noop")
		_MBS_Restore(World)
		TOML_RefuseWrites(World.path, "refused by the test")
		_MBG_Refuses(World, "capture_noop", "a file refused for the session")
		_MBG_Refuses(World, "capture_reconcile_noop", "a file refused for the session")
	}
	_MBS_Owned("absent", Absent)
	Absent(World) {
		_MBG_Refuses(World, "capture_reconcile_noop", "no file to reconcile")
		AssertEqual(1, _MBG_Guard(World, "capture_noop").Call("", 0), "an absence left as it is")
		AssertTrue(FSWriteDurable(World.path, "[_meta]`nschema_version = 99999`n"))
		_MBG_Refuses(World, "capture_noop", "a newer file where none was")
	}
}
Test("config boot guards: no permission is given over a debt, a refusal or another schema (boot-guard-noop-refusals)",
	_MBG_UnchangedRefusals)

; An unsettled publication withdraws a plain no-op, not the one that settles it.
_MBG_UnchangedUnderDebt() {
	Source := _MJM_Current()
	_MBS_Owned(Source, Body)
	Body(World) {
		Plain := _MBG_Guard(World, "capture_noop"), Reconcile := _MBG_Guard(World, "capture_reconcile_noop")
		AssertEqual(1, Plain.Call(Source, 1)), AssertEqual(1, Reconcile.Call(Source, 1))
		_MBS_At(World.seams, _ConfigCommitOwned, (*) => { answer: true })
		AssertEqual(0, Plain.Call(Source, 1)), AssertEqual(1, Reconcile.Call(Source, 1))
	}
}
Test("config boot guards: only a reconciling no-op outlives an unsettled publication (boot-guard-noop-debt)",
	_MBG_UnchangedUnderDebt)

; A permission belongs to the owner that asked for it, not to the next one.
_MBG_PermissionsStayWithTheirOwner() {
	Source := _MJM_Current(), Next := _MJM_Current("extra = 1`n")
	_MBS_Owned(Source, Body)
	Body(World) {
		_MBS_Take(World)
		Noop := _MBG_Guard(World, "capture_noop"), Write := _MBG_Guard(World, "capture_write", Next)
		AssertEqual(1, Noop.Call(Source, 1)), AssertEqual(1, Write.Call(Source, 1, Next))
		AssertEqual(0, Write.Call(Source, 1, Source), "another candidate")
		AssertEqual(1, _MBS_Settle(World))
		_ConfigWriteTerminalRelease(World.bundle)
		World.bundle := _ConfigWriteTerminalTryAcquire([World.path, World.locator])
		try {
			_MBS_Take(World)
			AssertEqual(0, Noop.Call(Source, 1)), AssertEqual(0, Write.Call(Source, 1, Next))
			AssertEqual(1, _MBG_Guard(World, "capture_noop").Call(Source, 1), "the new owner asks for its own")
		} finally _ConfigWriteTerminalRelease(World.bundle)
	}
}
Test("config boot guards: a permission does not pass to the next owner (boot-guard-owner)",
	_MBG_PermissionsStayWithTheirOwner)





; =========================
; =========================
; ======= 2/ Writes =======
; =========================
; =========================

_MBG_WriteCheckSeesLateChanges() {
	_MBS_Owned(_MJM_Current(), Body)
	Body(World) {
		_MBS_Take(World)
		_MBS_Once(World.seams, _ConfigCommitOwned, 1, () => _ConfigWriteTerminalRelease(World.bundle))
		_MBG_Refuses(World, "check_write", "an owner lost during the check")
	}
	_MBS_Owned(_MJM_Current(), Late)
	Late(World) {
		_MBS_Once(World.seams, _ConfigCommitOwned, 1, () => TOML_RefuseWrites(World.path, "refused late"))
		_MBG_Refuses(World, "check_write", "a refusal recorded during the check")
	}
}
Test("config boot guards: a write check sees what changed while it ran (boot-guard-check-late)",
	_MBG_WriteCheckSeesLateChanges)

_MBG_WriteCandidates() {
	global ConfigMigrateRegistryChecks
	Unstamped := "[llm]`nenabled = false`n", Next := _MJM_Current("extra = 1`n")
	_MBS_Owned(_MJM_Current(), Present)
	Present(World) {
		_MBG_Refuses(World, "capture_write", "no candidate")
		Before := ConfigMigrateRegistryChecks
		_MBG_Refuses(World, "capture_write", "a candidate that is no text", 5)
		AssertEqual(2, ConfigMigrateRegistryChecks - Before, "which is refused before it is judged")
		_MBG_Refuses(World, "capture_write", "a newer candidate", "[_meta]`nschema_version = 99999`n")
		AssertEqual(1, _MBG_Guard(World, "capture_write", Unstamped).Call(_MJM_Current(), 1, Unstamped),
			"an existing file may stay without its version")
	}
	_MBS_Owned("absent", Absent)
	Absent(World) {
		_MBG_Refuses(World, "capture_write", "a new file without its version", Unstamped)
		AssertEqual(1, _MBG_Guard(World, "capture_write", Next).Call("", 0, Next))
		; Its classification is remembered, so only the look for the version reads it.
		Reads := 0
		Hook(Count, Args) {
			if InStr(Args[1], "toml.document_shared_") == 1 && ++Reads
				throw Error("the second reading broke")
		}
		_MBS_At(World.seams, PerfCount, Hook)
		_MBG_Refuses(World, "capture_write", "a new file whose version cannot be read again", Next)
		AssertEqual(1, Reads)
	}
}
Test("config boot guards: only a stamped, current text may be written (boot-guard-write)", _MBG_WriteCandidates)





; ==============================
; ==============================
; ======= 3/ Transitions =======
; ==============================
; ==============================

_MBG_TransitionRequestsAreExact() {
	Source := _MJM_Current(), Next := _MJM_Current("extra = 1`n")
	Good := Map("present", 1, "content", Next)
	_MBS_Owned(Source, Body)
	Body(World) {
		Bundle := World.bundle
		_MBG_Refuses(World, "capture_transition", "a file its owner has not taken", Good, Bundle)
		_MBS_Take(World)
		_MBG_Refuses(World, "capture_transition", "no owner", Good)
		_MBG_Refuses(World, "capture_transition", "no candidate", , Bundle)
		for Name, Candidate in Map("a list", ["present", "content"], "three fields", Map("present", 1, "content", Next, "more", 1),
			"no presence", Map("content", Next, "more", 1), "no content", Map("present", 1, "more", 1),
			"a presence that is no number", Map("present", "1", "content", Next),
			"a presence out of range", Map("present", 2, "content", Next),
			"a content that is no text", Map("present", 1, "content", 5),
			"an absent file with content", Map("present", 0, "content", Next),
			"a newer content", Map("present", 1, "content", "[_meta]`nschema_version = 99999`n"))
			_MBG_Refuses(World, "capture_transition", Name, Candidate, Bundle)
		; The owner is gone from the debt check until the new content is judged.
		Gone := false
		_MBS_At(World.seams, _ConfigWriteLeaseSelectOwner, (*) => Gone ? { answer: false } : 0)
		_MBS_Once(World.seams, _ConfigCommitOwned, 1, () => Gone := true)
		_MBS_Once(World.seams, _ConfigMigrateDeepCompareOwnerCount, 3, () => Gone := false)
		_MBG_Refuses(World, "capture_transition", "an owner lost for one check", Good, Bundle)
		World.seams.Restore(), _MBF_AnswerOwned(World)
		_MBG_Refuses(World, "capture_transition", "a look-alike owner", Good,
			{ id: 1, kind: "terminal", tokens: [], authorized: false, shutdown_claimed: false })
		_MBS_Restore(World)
		Guard := _MBG_Guard(World, "capture_transition", Good, Bundle)
		AssertEqual(1, Guard.Call(Source, 1, Next, 1)), AssertEqual(1, Guard.Call(Next, 1, Source, 1))
		AssertEqual(0, Guard.Call(Source, 1, "other", 1)), AssertEqual(0, Guard.Call("other", 1, Next, 1))
		Removal := _MBG_Guard(World, "capture_transition", Map("present", 0, "content", ""), Bundle)
		AssertEqual(1, Removal.Call(Source, 1, "", 0))
	}
}
Test("config boot guards: a transition is staged only by its owner, in full (boot-guard-transition)",
	_MBG_TransitionRequestsAreExact)

; One fact changes as the planned text is recorded: nothing may be staged.
_MBG_TransitionLosesItsFile() {
	Good := Map("present", 1, "content", _MJM_Current("extra = 1`n")), Other := 0
	Lost(Name, Change) {
		_MBS_Owned(_MJM_Current(), Body)
		Body(World) {
			_MBS_Take(World)
			Bundle := World.bundle
			_MBS_Once(World.seams, _ConfigMigrateDeepCompareOwnerCount, 4, () => Change(World))
			_MBG_Refuses(World, "capture_transition", Name, Good, Bundle)
		}
	}
	Booted(World) {
		_ConfigWriteTerminalRelease(World.bundle)
		AssertEqual("current", ConfigMigrateBoot(World.path)["status"])
		_MBF_AnswerOwned(World)
	}
	Taken(World) {
		AssertEqual(1, _MBS_Settle(World))
		_ConfigWriteTerminalRelease(World.bundle)
		Other := _ConfigWriteTerminalTryAcquire([World.path, World.locator])
		AssertTrue(ConfigSchemaPrepareOwnedSource(World.path, Other))
		_MBF_AnswerOwned(World)
	}
	Lost("the registry changed", (World) => _MBS_RegistryChanged())
	Lost("a boot finished", Booted)
	try Lost("another owner took the file", Taken)
	finally _ConfigWriteTerminalRelease(Other)
	Lost("the owner is gone", (World) => _ConfigWriteTerminalRelease(World.bundle))
}
Test("config boot guards: a file lost while it is staged stages nothing (boot-guard-transition-lost)",
	_MBG_TransitionLosesItsFile)

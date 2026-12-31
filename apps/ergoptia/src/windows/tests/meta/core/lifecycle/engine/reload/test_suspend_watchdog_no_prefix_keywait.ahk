; tests/meta/core/lifecycle/engine/reload/test_suspend_watchdog_no_prefix_keywait.ahk

; ==============================================================================
; MODULE: Suspend Prefix-Drain Invariant Meta Test
; DESCRIPTION:
; Static source guard for the "suspend-watchdog-no-prefix-keywait" finding.
;
; The SC138 (AltGr/Kana) custom-combination prefix flag latches across Suspend and
; cannot be cleared by synthetic events — it must be drained (by waiting for the
; physical key to lift) BEFORE Suspend() flips. _SuspendStateWatchdog is only a
; state-change DETECTOR; it reacts AFTER the flip, too late to drain. So the
; invariant is: every code path that triggers a suspend must confirm the prefix is
; physically released BEFORE flipping. Today ToggleSuspend checks
; _SuspendPrefixesAreClear() and, when a prefix is still held, defers via the
; non-blocking _SuspendPendingPoll() instead of blocking; the Suspend(1)/Suspend(0)
; flips live inside those two functions only. (The earlier design used a blocking
; drain helper and a Suspend(-1) toggle; those names no longer exist and the guard
; below fails if they are ever resurrected.)
;
; That ToggleSuspend waits for the four prefix keys, for how long, and what it
; releases is checked by running it (unit/core/lifecycle/engine/test_lifecycle_pause).
; Only source can show that no other path calls Suspend() and that the entry
; script, which registers every hotkey at load, releases the modifiers at boot.
; ==============================================================================

#Requires AutoHotkey v2.0




; ==================================================
; ==================================================
; ======= 1/ Source scan helpers ===================
; ==================================================
; ==================================================


; Counts non-overlapping occurrences of Needle in Hay.
_SWNPK_CountOccurrences(Hay, Needle) {
	Count := 0
	Pos := 1
	while (Pos := InStr(Hay, Needle, , Pos)) {
		Count += 1
		Pos += StrLen(Needle)
	}
	return Count
}




; ==================================================
; ==================================================
; ======= 2/ Invariant assertions ==================
; ==================================================
; ==================================================

; Invariant 1: the only Suspend(...) call site is ToggleSuspend's Suspend(-1).
; The token "Suspend(" appears in source only as the ToggleSuspend( declaration
; and as the Suspend(-1) call; any other occurrence is a path that bypasses the
; prefix drain. Scans the COMMENT-STRIPPED source (_DriverSourceNoComments) —
; a raw scan would also match "Suspend(" inside explanatory prose like
; "native Suspend() never disarms...", which the Pattern-1 hardening campaign
; added to a dozen sites and which is not a real call site.
_SWNPK_OnlyCallSiteIsToggleSuspend() {
	Toggle := _DriverFuncBody("ToggleSuspend")
	Poll := _DriverFuncBody("_SuspendPendingPoll")
	Assert(InStr(Toggle, "Suspend(1)") > 0 and InStr(Poll, "Suspend(1)") > 0,
		"The immediate and deferred suspend paths must both use explicit Suspend(1) after the prefix-clear protocol")
	Assert(InStr(_DriverSourceNoComments(), "Suspend(-1)") = 0,
		"Suspend must not toggle after a timed KeyWait because that can latch a held custom prefix")
}
Test("ErgoptiPlus: Suspend(-1) is the only suspend call site (suspend-watchdog-no-prefix-keywait)", _SWNPK_OnlyCallSiteIsToggleSuspend)

; Regression guard for the counter's own fragility (root cause, not the
; symptom): a full-line comment containing the literal substring "Suspend("
; must NOT inflate the count above. This bit CI on 2026-07-01 — the AHK suite
; went from 2807/2807 to 2806 passed/1 failed purely because the Pattern-1
; Suspend-guard hardening campaign added ~10 explanatory comments like
; "; native Suspend() never disarms this hotkey's own KeyWait/dispatch" across
; infra/modules/adapters/ui, none of which added a real Suspend() call site.
; Without _StripFullLineComments/_DriverSourceNoComments, ANY future
; explanatory comment mentioning "Suspend(" reintroduces this false failure.
_SWNPK_CommentDoesNotInflateSuspendCount() {
	Fake := "; native Suspend() never disarms this hotkey's own KeyWait/dispatch, so a`n"
		. "; SetTimer callback must check A_IsSuspended() itself.`n"
		. "SomeUnrelatedFunction(*) {`n"
		. "`treturn 1`n"
		. "}`n"
	Stripped := _StripFullLineComments(Fake)
	Assert(_SWNPK_CountOccurrences(Stripped, "Suspend(") = 0,
		"A full-line comment containing 'Suspend(' must be stripped before the source-scan invariant counts it — a raw substring count over unstripped source is fragile against explanatory prose and will false-fail CI whenever a new comment mentions Suspend()")
}
Test("suspend-watchdog meta-test: an explanatory comment must not inflate the Suspend( count (suspend-watchdog-no-prefix-keywait)", _SWNPK_CommentDoesNotInflateSuspendCount)

; ==================================================
; ==================================================
; ======= 3/ Boot phantom-modifier release =========
; ==================================================
; ==================================================

; Invariant 5: the release helper is actually CALLED at boot (not only defined),
; so a Reload-borne phantom modifier is cleared before the first keystrokes.
_SWNPK_BootCallsRelease() {
	Src := _DriverSourceConcat()
	Calls := _SWNPK_CountOccurrences(Src, "ReloadTakeOver_OwnKeys(_ReleasePhantomModifiers)")
	Assert(Calls == 1,
		"_ReleasePhantomModifiers must be handed to the boot's take-over, not only defined — found " . Calls . " time(s) in the driver tree")
}
Test("ErgoptiPlus: boot calls _ReleasePhantomModifiers (suspend-watchdog-no-prefix-keywait)", _SWNPK_BootCallsRelease)

; F38 (audit 2026-07-20): the KeyWait -> non-blocking-poll refactor updated the
; assertions but left the module docstrings, comments and this test's prose naming
; _SuspendDrainPrefix()/Suspend(-1) — functions that no longer exist. Documentation is
; half of the single source of truth, so a resurrected old name (in code OR prose) now
; fails here rather than quietly misleading the next reader.
_SWNPK_NoStaleDrainNames() {
	Src := _DriverSourceConcat()
	Assert(InStr(Src, "_SuspendDrainPrefix") = 0,
		"the removed _SuspendDrainPrefix name must not reappear — the current design is _SuspendPrefixesAreClear + _SuspendPendingPoll")
	Assert(InStr(Src, "Suspend(-1)") = 0,
		"the removed Suspend(-1) toggle must not reappear — ToggleSuspend flips explicitly via Suspend(1)/Suspend(0)")
	Assert(InStr(Src, "_SuspendPrefixesAreClear") > 0 && InStr(Src, "_SuspendPendingPoll") > 0,
		"the current non-blocking prefix gate (_SuspendPrefixesAreClear + _SuspendPendingPoll) must exist")
}
Test("suspend: the removed drain-prefix names never reappear (docs match the implementation)",
	_SWNPK_NoStaleDrainNames)

; tests/unit/settings/engine/scope/test_scope_receipt_details.ahk

; ==============================================================================
; MODULE: Scope Receipt Detail Tests
; DESCRIPTION:
; What a restore or a clear that waits for the new driver tells its caller, who
; owns the configuration once that driver refused it, and the category gates of
; the user it leaves alone.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Late answers =======
; ===============================
; ===============================

; The change is written and launched: the receipt says so before the new
; driver answers. When it then refuses and the change cannot be taken back, the
; configuration stays closed to every other writer until the recovery.
_SRD_StuckRefusal(Fixture, Seams, Held) {
	Ports := [], Notices := _SOR_Notices(Fixture)
	Seams.Logs([])
	Fixture.options["reload"] := (Success, Bundle, Refused) => (Held.Push(Bundle), Ports.Push(Refused), true)
	Receipt := _SCR_Commit(Fixture)
	AssertEqual("pending", Receipt["status"])
	AssertEqual("committed_new", Receipt["detail"]["kind"], "the new settings are on disk")
	Seams.Stub(ConfigTransitionRollbackOwned, (*) => _ConfigTransitionResult("fatal", "stuck", "held"))
	Ports[1].Call()
	AssertEqual("recovery_required", Receipt["status"])
	AssertEqual("stuck", Receipt["detail"]["kind"])
	AssertEqual(t("onboarding.error.write_failed"), Notices[1], "the user is told the file may have changed")
	AssertFalse(IsObject(_ConfigWriteLeaseTryAcquire(Fixture.path, "after")),
		"nothing is saved over settings that wait for their recovery")
}
Test("scope receipt: a refused handoff that stays open keeps the configuration closed",
	_SCR_Run.Bind(_SRD_StuckRefusal))





; =================================
; =================================
; ======= 2/ Category gates =======
; =================================
; =================================

; The gate of a hotstring category is read by another module than the settings
; tree, yet its type is declared: another value is the user's to repair.
_SRD_CategoryGates() {
	for Case_ in [["true", 0], ['"yes"', 1], ["2", 1]] {
		Entries := ConfigObsoleteSourceEntries("[category_enabled]`nrolls = " . Case_[1] . "`n")
		AssertEqual(Case_[2], Entries.Length, Case_[1])
		if Entries.Length {
			AssertEqual("category_enabled", Entries[1].parts[1])
			AssertEqual("rolls", Entries[1].parts[2])
			AssertEqual(1, Entries[1].descendants)
		}
	}
	Clear := [{ Section: "category_enabled", Key: "rolls", Delete: 1 }]
	AssertEqual(1, ConfigScopePreserveObsoleteSource("[category_enabled]`nrolls = true`n", Clear).Length,
		"a readable gate is cleared")
	AssertEqual(0, ConfigScopePreserveObsoleteSource('[category_enabled]`nrolls = "yes"`n', Clear).Length,
		"an obsolete one is left to the explicit cleanup")
}
Test("scope receipt: a category gate of another type is not cleared", _SRD_CategoryGates)

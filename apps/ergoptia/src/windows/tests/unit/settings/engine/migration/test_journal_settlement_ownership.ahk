; tests/unit/settings/engine/migration/test_journal_settlement_ownership.ahk

; ==============================================================================
; MODULE: Config Journal Settlement Ownership
; DESCRIPTION:
; What the owned recovery answers when the ownership it needs disappears once the
; journal is already retired.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Fixture, Bundle, Path, Locator) over a config.toml committed to a new
; image whose journal is still on disk.
_CJO_Committed(Body) {
	Fixture := _ScopeOwnerFixture('[llm]`nenabled = true`n'), Path := Fixture.path, Locator := Fixture.options["locator"]
	NewSource := _CMJFixtureCurrentSource('[llm]`nenabled = false`n'), Bundle := 0
	try {
		Bundle := _ConfigWriteTerminalTryAcquire([Path, Locator])
		Assert(Bundle is Object)
		Assert(ConfigTransitionResultIs(ConfigTransitionCommitOwned(Locator,
			[ConfigTransitionPresentTarget(Path, NewSource)], Bundle), "committed_new"))
		Body(Fixture, Bundle, Path, Locator)
	} finally {
		for Owner in [_ConfigTransitionResult, _ConfigWriteTerminalOwnsExact, ConfigTransitionRecover]
			if Object.Prototype.HasOwnProp.Call(Owner, "Call")
				Owner.DeleteProp("Call")
		if Bundle is Object {
			ConfigTransitionRollbackOwned(Locator, Bundle)
			_ConfigWriteTerminalRelease(Bundle)
		}
		_ScopeOwnerCleanup(Fixture)
	}
}

; Ownership answer after the recovery succeeded: Fault.lose makes the locator
; unowned, otherwise the target check withdraws the recovery producer.
_CJO_Owns(Fault, Owner, Bundle, Path) {
	if Fault.lose && Path = Fault.locator {
		Fault.hits += 1
		return false
	}
	if !Fault.lose && Path = Fault.target {
		Fault.hits += 1
		ConfigTransitionRecover.DefineProp("Call", {Call: (*) => false})
	}
	_ConfigWriteTerminalOwnsExact.DeleteProp("Call")
	try return _ConfigWriteTerminalOwnsExact(Bundle, Path)
	finally _ConfigWriteTerminalOwnsExact.DefineProp("Call", {Call: _CJO_Owns.Bind(Fault)})
}

; Starts the ownership fault at the moment the journal reports its recovery, once
; its last guarded filesystem call is over.
_CJO_Result(Fault, Owner, Status, Kind, Args*) {
	if Kind == "recovered_new"
		_ConfigWriteTerminalOwnsExact.DefineProp("Call", {Call: _CJO_Owns.Bind(Fault)})
	_ConfigTransitionResult.DeleteProp("Call")
	try return _ConfigTransitionResult(Status, Kind, Args*)
	finally _ConfigTransitionResult.DefineProp("Call", {Call: _CJO_Result.Bind(Fault)})
}

; Recovers a committed transition while one ownership fact disappears at its end.
_CJO_RecoverLosing(Lose) {
	_CJO_Committed(Check)
	Check(Fixture, Bundle, Path, Locator) {
		Fault := { locator: Locator, target: Path, lose: Lose, hits: 0 }
		_ConfigTransitionResult.DefineProp("Call", {Call: _CJO_Result.Bind(Fault)})
		Result := ConfigTransitionRecoverOwned(Locator, Bundle)
		AssertTrue(Fault.hits > 0, "the ownership must be lost after the journal was retired")
		AssertEqual("retry/recovery_native_owner_refused", Result["status"] . "/" . Result["kind"],
			"a recovery whose ownership vanished asks to be retried")
	}
}

_CJO_LocatorLost() {
	_CJO_RecoverLosing(true)
}
Test("config journal ownership: a locator lost once the journal is retired is a retry (journal-owner-locator-lost)",
	_CJO_LocatorLost)

_CJO_ProducerWithdrawn() {
	_CJO_RecoverLosing(false)
}
Test("config journal ownership: a producer withdrawn during the last owner check is a retry (journal-owner-withdrawn)",
	_CJO_ProducerWithdrawn)

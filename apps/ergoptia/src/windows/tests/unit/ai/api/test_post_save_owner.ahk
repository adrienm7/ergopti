; tests/unit/ai/api/test_post_save_owner.ahk

; ==============================================================================
; MODULE: Saved API-entry validation ownership regression tests
; DESCRIPTION:
; Acknowledges real native saves, then publishes another actual joint transaction
; while the optional test offer is open. The old continuation cannot re-authorize
; the removed credentials. Real readiness dispatch uses passive HTTP ports only.
; ==============================================================================

#Requires AutoHotkey v2.0

; A save made 1,665 comparisons at 18 ms each, 30 s of the driver's only thread,
; until reading its journal back stopped comparing (llm-api-save-registry-compares).
; Every owner of a save's comparisons is therefore named below with the unit it
; repeats per, by the name ConfigMigrateDeepCompareOwnersTake gives it
; ("request:caller<parent"; a closure has an empty name); an unnamed owner fails.

; The anonymous guards of the guarded native transition ports, the owners of
; that former journal re-read, and the ConfigTransitionGuardCompareBudget
; request that counts their unit: each compares at its admission, at its first
; unproven check and at the two checks of every durable effect, never at a read
; (_ConfigTransitionGuardedProductionPort).
global _WAPO_GUARD_COMPARE_OWNERS := Map(
	"capture_transition:<Func.Prototype.Call", "capture_transition",
	"capture_recovery:<Func.Prototype.Call", "capture_recovery")

; The owners that compare inside ConfigMigrateBoot itself, with the request whose
; calls they repeat per (ConfigMigrateBootRequestCalls) and their most compares
; per call on an existing journal row, read from its body. A read request is in
; neither table: inside the boot's read stretch or a proof scope it reuses the
; standing comparison. Measured per save on 2026-12-13 (the same compares in CI
; run 49072900948, the two-save modes doubling calls and compares alike):
; check_write 30 compares for 31 calls, settle_owned 5, 1 and 2 for 8 calls
; (one reaches its final admission), every other owner its unit for one call.
global _WAPO_CALL_COMPARE_OWNERS := Map(
	; The opening check of a write admission; its closing check reuses the proof.
	"check_write:ConfigMigrateBoot<ConfigSchemaCanPrepareWrite", ["check_write", 1],
	"check_write:ConfigMigrateBoot<Func.Prototype.Call", ["check_write", 1],
	; The row admission, then the re-check under Critical before taking ownership.
	"prepare_owned:ConfigMigrateBoot<ConfigSchemaPrepareOwnedSource", ["prepare_owned", 2],
	"prepare_owned:ClassifyImage<ConfigMigrateBoot", ["prepare_owned", 1],
	; The row admission and, for a prepared or ready row, its unchanged re-check.
	"settle_owned:ConfigMigrateBoot<ConfigSchemaSettleOwnedSource", ["settle_owned", 2],
	"settle_owned:ClassifyImage<ConfigMigrateBoot", ["settle_owned", 1],
	; The final admission compares before and after matching the settled image.
	"settle_owned:FinalAdmission<Func.Prototype.Call", ["settle_owned", 2],
	; The row admission, then the re-check under Critical before the new image.
	"capture_transition:ConfigMigrateBoot<_ConfigTransitionGuardedProductionPort", ["capture_transition", 2],
	; The current image and the candidate image.
	"capture_transition:ClassifyImage<ConfigMigrateBoot", ["capture_transition", 2],
	"capture_recovery:ConfigMigrateBoot<_ConfigTransitionGuardedProductionPort", ["capture_recovery", 1],
	; The old and the new recovered images.
	"capture_recovery:ClassifyImage<ConfigMigrateBoot", ["capture_recovery", 2])

; Takes the comparison owners, guard budgets and journal calls spent since the
; last call.
_WAPO_TakeGuardCompares(Budgets) {
	global ConfigTransitionGuardCompareBudget, ConfigMigrateBootRequestCalls
	Owners := ConfigMigrateDeepCompareOwnersTake()
	Spent := Map()
	for Request, Total in ConfigTransitionGuardCompareBudget {
		Spent[Request] := Total - Budgets.Get(Request, 0)
		Budgets[Request] := Total
	}
	Calls := Map()
	for Request, Total in ConfigMigrateBootRequestCalls {
		Calls[Request] := Total - Budgets.Get("calls:" . Request, 0)
		Budgets["calls:" . Request] := Total
	}
	return { owners: Owners, spent: Spent, calls: Calls }
}

; Every comparison of the save has a named owner and stays within the unit that
; owner repeats per, and the transaction guards really compared.
_WAPO_AssertGuardCompares(Taken) {
	; Every owner is printed, so a run shows each count beside its unit.
	for Owner, Compares in Taken.owners {
		_TestPrint("# api-save registry compares " . Owner . "=" . Compares)
		AssertTrue(_WAPO_GUARD_COMPARE_OWNERS.Has(Owner) || _WAPO_CALL_COMPARE_OWNERS.Has(Owner),
			"Every registry comparison of an API save needs a named owner and unit: " . Owner . "=" . Compares)
	}
	for Owner, Unit in _WAPO_CALL_COMPARE_OWNERS {
		Compares := Taken.owners.Get(Owner, 0)
		Calls := Taken.calls.Get(Unit[1], 0)
		_TestPrint("# api-save call compares " . Owner . "=" . Compares . " calls=" . Calls . " per_call=" . Unit[2])
		AssertTrue(Compares <= Unit[2] * Calls, "The " . Owner . " owner compares at most " . Unit[2]
			. " time(s) per " . Unit[1] . " call: " . Compares . " compares for " . Calls . " call(s)")
	}
	for Owner, Request in _WAPO_GUARD_COMPARE_OWNERS {
		Compares := Taken.owners.Get(Owner, 0)
		Budget := Taken.spent[Request]
		_TestPrint("# api-save guard compares " . Owner . "=" . Compares . " budget=" . Budget)
		AssertTrue(Compares <= Budget, "The " . Request . " guards may compare only at their admission and their "
			. "durable effects, never at a journal read: " . Compares . " compares for a budget of " . Budget)
	}
	AssertTrue(Taken.owners.Get("capture_transition:<Func.Prototype.Call", 0) > 0,
		"Positive control: the save's transaction guards must compare the live registry")
}

_WAPO_Mutate(State, Candidate) {
	if State.Mode == "delete"
		return _LLM_Menu_RemoveApiEntryCandidate(Candidate, State.SavedEntry["Id"])
	Entry := State.SavedEntry.Clone()
	Entry["BaseUrl"] := "http://127.0.0.1:8100/v1"
	Entry["Token"] := "independent-replacement-token"
	Entry["Model"] := "independent-replacement-model"
	Entry["Name"] := "independent replacement"
	return _LLM_Menu_UpsertApiEntryCandidate(Candidate, Entry, Entry["Id"])
}

_WAPO_Publish(State) {
	Options := State.Form.World.Owner.Options
	Owner := LLM_Menu_ApiPrivateSourceOwner(Options)
	Receipt := Owner.Capture()
	AssertTrue(Receipt is LLM_Menu_ApiPrivateSourceReceipt, "The second action must capture the actual acknowledged native files.")
	AssertTrue(LLM_Menu_CommitApiEntriesMutation("the independent post-offer mutation",
		_WAPO_Mutate.Bind(State), Options["apply"], Owner.Port, Options["notify"],
		Options["acquire"], Options["settle"], Options["collect"], Options["build_config"],
		Options["serialize"], Options["pause"], Receipt, Owner, (*) => true),
		"The replacement action must really commit, not merely change an epoch or fake admission.")
	State.SecondCommits += 1
}

_WAPO_CheckFields(State) {
	global _LLM_Menu
	Entry := _LLM_Menu["api_entries"][3]
	AssertTrue(_LLM_Menu_SavedApiEntryCurrent(State.OriginalOwner, _LLM_Menu,
		State.SavedEntry, LLM_AuxGeneration()), "The unchanged saved entry must qualify before negative controls.")
	for Field in ["Id", "Name", "Provider", "BaseUrl", "Token", "Model"] {
		Original := Entry[Field]
		try {
			Entry[Field] := StrUpper(Original)
			AssertTrue(!(Entry[Field] == Original), "Every case-sensitive field control must actually differ.")
			AssertFalse(_LLM_Menu_SavedApiEntryCurrent(State.OriginalOwner, _LLM_Menu,
				State.SavedEntry, LLM_AuxGeneration()), "Even a case-only change must withdraw the saved entry: " . Field)
			Entry[Field] := true
			AssertFalse(_LLM_Menu_SavedApiEntryCurrent(State.OriginalOwner, _LLM_Menu,
				State.SavedEntry, LLM_AuxGeneration()), "A non-string may not coerce into a saved credential field: " . Field)
			State.FieldChecks += 2
		} finally Entry[Field] := Original
	}
	AssertTrue(_LLM_Menu_SavedApiEntryCurrent(State.OriginalOwner, _LLM_Menu,
		State.SavedEntry, LLM_AuxGeneration()), "Restored exact fields must retain the original owner.")
}

_WAPO_Ask(State) {
	global _LLM_Menu, _LLM_AuxOwners
	State.AskCalls += 1
	State.SavedEntry := _LLM_Menu["api_entries"][3].Clone()
	State.SavedApi := FSReadUtf8Exact(State.Form.World.ApiPath)
	State.SavedConfig := FSReadUtf8Exact(State.Form.World.ConfigPath)
	AssertEqual(3, JsonParse(State.SavedApi).Length, "The actual first save must precede the offer.")
	AssertFalse(_ConfigWriteTerminalIsActive(), "The first transaction must settle before another action can enter.")
	Kind := "api_validation:" . State.SavedEntry["Id"]
	AssertTrue(_LLM_AuxOwners.Has(Kind), "The validation owner must exist before any modal answer can pump a replacement.")
	State.OriginalOwner := _LLM_AuxOwners[Kind]
	AssertTrue(LLM_AuxIsCurrent(State.OriginalOwner))
	if State.Mode == "replace" || State.Mode == "delete"
		_WAPO_Publish(State)
	else if State.Mode == "off-on" {
		Suspend(true)
		LLM_AuxInvalidate("suspend")
		Suspend(false)
	} else if State.Mode == "guard-fields"
		_WAPO_CheckFields(State)
	else if State.Mode == "offer-error"
		throw Error("independent optional offer failure")
	return State.Mode == "yes" || State.Mode == "replace" || State.Mode == "delete"
		|| State.Mode == "off-on" || State.Mode == "after-test-replace"
}

_WAPO_Test(State, Unused, EntryId) {
	State.TestCalls += 1
	AssertEqual(State.SavedEntry["Id"], EntryId, "Only the exact saved entry may reach the full-test callback.")
	if State.Mode == "after-test-replace"
		_WAPO_Publish(State)
	return true
}

_WAPO_Resolve(State, Url, Callback) {
	if State.Mode == "late-transport"
		_WAPO_Publish(State)
	return _WAA_ReadyResolve(Url, Callback)
}

_WAPO_Ready(State, Entry, Callback, Owner) {
	State.ReadyCalls += 1
	AssertTrue(Owner == State.OriginalOwner, "Readiness must receive the owner captured before the offer.")
	AssertTrue(HasMethod(Callback, "Call"), "The actual validation handler must be bound for dispatch.")
	Port := Map("resolve_proxy", _WAPO_Resolve.Bind(State),
		"create_http", _WAA_ReadyCreate.Bind(State.Http, 200, '{"data":[]}'))
	LLM_RemoteIsReady_Async(Entry, _WAPO_Result.Bind(State), Owner, Port)
}

_WAPO_Result(State, Value) {
	State.Results.Push(Value)
}

_WAPO_ActualSaveOffer(Mode) {
	return _ManagedRemoteFixtureWithLlmTimings(_WAPO_ActualSaveOfferBody.Bind(Mode))
}

_WAPO_ActualSaveOfferBody(Mode) {
	global _LLM_Menu, _LLM_AuxGeneration, _LLM_AuxOwnerCounter, _LLM_AuxOwners
	global _LLM_AuxCleanupDebt, _LLM_AuxCleanupDebtCounter
	Saved := { Generation: _LLM_AuxGeneration, Counter: _LLM_AuxOwnerCounter,
		Owners: _LLM_AuxOwners, Debt: _LLM_AuxCleanupDebt, DebtCounter: _LLM_AuxCleanupDebtCounter,
		Suspended: A_IsSuspended }
	Form := _WAA_Form("openai")
	PreviousCritical := Critical("On")
	State := { Mode: Mode, Form: Form, AskCalls: 0, TestCalls: 0, ReadyCalls: 0,
		SecondCommits: 0, FieldChecks: 0, OriginalOwner: 0, SavedEntry: 0,
		SavedApi: "", SavedConfig: "", Results: [],
		Http: Map("creates", 0, "opens", 0, "sends", 0, "aborts", 0, "headers", Map()) }
	try {
		Suspend(false)
		_LLM_AuxOwners := Map()
		_LLM_AuxCleanupDebt := Map()
		if Mode == "disabled"
			_LLM_Menu["enabled"] := false
		Form.Port["ask_test"] := _WAPO_Ask.Bind(State)
		Form.Port["test_entry"] := _WAPO_Test.Bind(State)
		Form.Port["ready"] := _WAPO_Ready.Bind(State)
		GuardBudgets := Map()
		_WAPO_TakeGuardCompares(GuardBudgets)
		AssertTrue(Form.Run(), "Optional stale post-save work cannot undo an acknowledged native save.")
		_WAPO_AssertGuardCompares(_WAPO_TakeGuardCompares(GuardBudgets))
		AssertEqual(4, Form.Inputs.Length)
		AssertEqual(1, State.AskCalls, "The actual four-step form must reach its post-save offer.")
		Retired := Mode == "replace" || Mode == "delete" || Mode == "off-on" || Mode == "after-test-replace"
		AssertEqual(!Retired, State.ReadyCalls, "Only an unchanged offer continuation may enter readiness.")
		Sends := !Retired && Mode != "late-transport"
		AssertEqual(Sends, State.Http["creates"], "Retired ownership must block HTTP creation at the real transport fence.")
		AssertEqual(Sends, State.Http["opens"])
		AssertEqual(Sends, State.Http["sends"], "No removed or replaced credentials may be sent.")
		AssertEqual(Sends, State.Results.Length)
		if Sends {
			AssertTrue(State.Results[1])
			AssertEqual("Bearer  private form token ", State.Http["headers"]["Authorization"],
				"Stable validation must preserve the exact saved credential, including spaces.")
		}
		AssertEqual(Mode == "yes" || Mode == "after-test-replace", State.TestCalls,
			"No declines only the full probe; stale Yes cannot test a later entry by its reused id.")
		AssertEqual(1 + State.SecondCommits, Form.World.ApplyCalls, "Each asserted replacement must be an actual applied native commit.")
		AssertEqual(Mode == "replace" || Mode == "delete" || Mode == "after-test-replace" || Mode == "late-transport",
			State.SecondCommits, "Every replacement scenario must exercise the genuine second publication.")
		if !State.SecondCommits {
			AssertEqual(State.SavedApi, FSReadUtf8Exact(Form.World.ApiPath))
			AssertEqual(State.SavedConfig, FSReadUtf8Exact(Form.World.ConfigPath))
		}
		if Mode == "guard-fields"
			AssertEqual(12, State.FieldChecks, "All six exact typed fields require non-vacuous negative controls.")
		AssertFalse(LLM_AuxIsCurrent(State.OriginalOwner), "Validation completion or refusal must settle its exact captured owner.")
		AssertEqual(0, _LLM_AuxOwners.Count, "No post-save validation owner may leak after terminal refusal or completion.")
		AssertFalse(_ConfigWriteTerminalIsActive())
		AssertEqual(0, Form.Notices.Length, "An accepted first save and owned second action must not report persistence failure.")
	} finally {
		try {
			LLM_AuxInvalidate("post_save_offer_fixture")
			Form.Restore()
		} finally {
			Form.Port := 0
			State.Form := 0
			_LLM_AuxGeneration := Saved.Generation
			_LLM_AuxOwnerCounter := Saved.Counter
			_LLM_AuxOwners := Saved.Owners
			_LLM_AuxCleanupDebt := Saved.Debt
			_LLM_AuxCleanupDebtCounter := Saved.DebtCounter
			Suspend(Saved.Suspended)
			Critical(PreviousCritical)
		}
	}
}
for _WAPO_Mode in ["yes", "no", "disabled", "offer-error", "replace", "delete", "off-on", "after-test-replace", "late-transport", "guard-fields"]
	Test("Saved API validation: " . _WAPO_Mode . " (llm-api-post-save-validation-owner)",
		_WAPO_ActualSaveOffer.Bind(_WAPO_Mode))

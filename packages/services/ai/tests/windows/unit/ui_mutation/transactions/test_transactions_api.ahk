; tests/unit/ai/ui_mutation/test_transactions_api.ahk

; ==============================================================================
; MODULE: Menu Transactions Mutation Tests: two-file API commit
; DESCRIPTION:
; Drives LLM_Menu_CommitApiEntriesMutation through its admissions, refusals and
; barrier decisions with the journal engine recorded. The real two-file journal
; is covered by unit/ai/menu/test_api_entries_transactions.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

global _TXM_API_TO_BUILD := "port acquire mutate collect build"
global _TXM_API_TO_SERIALIZE := _TXM_API_TO_BUILD . " serialize"
global _TXM_API_TO_COMMIT := _TXM_API_TO_SERIALIZE . " expected-old snapshot commit"
global _TXM_ADMITTED := "owner.current admission owner.current"





; ==================================
; ==================================
; ======= 1/ Committed Paths =======
; ==================================
; ==================================

_TXM_AssertTargets(Run) {
	Args := _TXM_Calls(Run.rows, "commit")[1].args
	AssertEqual(5, Args.Length)
	AssertEqual(Run.paths, Args[1])
	Targets := Args[2]
	AssertEqual(2, Targets.Length)
	AssertEqual(Run.config, Targets[1]["path"])
	AssertEqual("new-config", Targets[1]["new_content"])
	AssertEqual("config-old", Targets[1]["expected_old"]["hash"])
	AssertEqual(Run.api, Targets[2]["path"])
	AssertEqual("new-api", Targets[2]["new_content"])
	AssertEqual(1, Targets[2]["expected_old"]["present"])
	AssertEqual("api-old", Targets[2]["expected_old"]["hash"])
	AssertTrue(Args[3] == Run.bundle)
	AssertTrue(Args[4] == Run.port, "the resolved port must serve the commit")
	AssertEqual("pause-fn", Args[5])
	return Targets
}

_TXM_ApiSucceeds() {
	Run := _TXM_Api()
	AssertFalse(Run.raised)
	AssertEqual(1, Run.result)
	AssertEqual(_TXM_API_TO_COMMIT . " recover retire apply release", _TXM_Names(Run.rows))
	AssertEqual("raw-port", Run.rows[1].args[1])
	Acquire := Run.rows[2].args
	AssertEqual(5, Acquire.Length)
	AssertEqual(Run.paths, Acquire[1])
	AssertEqual(2, Acquire[2].Length)
	AssertEqual(Run.config, Acquire[2][1])
	AssertEqual(Run.api, Acquire[2][2])
	AssertTrue(Acquire[3] == Run.port)
	AssertEqual("acquire-fn", Acquire[4])
	AssertEqual("settle-fn", Acquire[5])
	Candidate := Run.rows[3].args[1]
	AssertFalse(Candidate == Run.menu, "the mutation must receive a detached menu")
	AssertTrue(Run.live_menu == Candidate)
	Collected := Run.rows[4].args
	AssertTrue(Collected[1] == Run.live_features)
	AssertFalse(Collected[1] == Run.features)
	AssertEqual(0, Run.features["llm"]["enabled"])
	AssertEqual(1, Collected[1]["llm"]["enabled"])
	AssertTrue(Collected[2] == Candidate)
	Build := Run.rows[5].args
	AssertEqual(Run.config, Build[1])
	AssertTrue(Build[2][1].Value is TOML_Bool, "the renderer must receive typed updates")
	AssertTrue(Run.rows[6].args[1] == Candidate)
	Old := _TXM_Calls(Run.rows, "expected-old")[1].args
	AssertEqual(1, Old[1])
	AssertEqual("old-config", Old[2])
	AssertTrue(Old[3] == Run.port)
	Snapshot := _TXM_Calls(Run.rows, "snapshot")[1].args
	AssertTrue(Snapshot[1] == Run.port)
	AssertEqual(Run.api, Snapshot[2])
	_TXM_AssertTargets(Run)
	Recover := _TXM_Calls(Run.rows, "recover")[1].args
	AssertEqual(Run.paths, Recover[1])
	AssertTrue(Recover[2] == Run.bundle)
	AssertTrue(Recover[3] == Run.port)
	AssertTrue(_TXM_Calls(Run.rows, "apply")[1].args[1] == Candidate)
	AssertTrue(_TXM_Calls(Run.rows, "release")[1].args[1] == Run.bundle)
	AssertEqual("", _TXM_Errors(Run.lines))
}
Test("transactions api: a success hands each step the exact images and owners, in order", _TXM_ApiSucceeds)

_TXM_ApiDefaults() {
	Arrange(Seams, Run) {
		Seams.Stub(_ConfigCollectFullSaveUpdates, _TXM_Spy(Run.rows, "default-collect", _LMT_Collect))
		Seams.Stub(TOML_BuildConfigUpdatedContent, _TXM_Spy(Run.rows, "default-build", _TXM_ApiBuilt()))
		Seams.Stub(_LLM_Menu_SerializeApiEntries, _TXM_Spy(Run.rows, "default-serialize", "new-api"))
	}
	Run := _TXM_Api(Map("arg.collect", 0, "arg.build", 0, "arg.serialize", 0, "arg.apply", 0,
		"snapshot", _TXM_ApiSnapshot(0, ""), "arrange", Arrange))
	AssertFalse(Run.raised)
	AssertEqual(1, Run.result, "an absent api_entries.json is a valid old image")
	AssertEqual("port acquire mutate default-collect default-build default-serialize expected-old snapshot"
		. " commit recover retire release", _TXM_Names(Run.rows))
	AssertTrue(Run.rows[4].args[1] == Run.live_features)
	AssertTrue(Run.rows[4].args[2] == Run.live_menu)
	AssertEqual(Run.config, Run.rows[5].args[1])
	AssertTrue(Run.rows[5].args[2][1].Value is TOML_Bool)
	AssertTrue(Run.rows[6].args[1] == Run.live_menu)
	AssertEqual(0, _TXM_Calls(Run.rows, "commit")[1].args[2][2]["expected_old"]["present"])
}
Test("transactions api: production owners serve when no port is given", _TXM_ApiDefaults)

_TXM_ApiOmittedArguments() {
	_TXM_WithSeams(_TXM_ApiOmittedArgumentsBody)
}
_TXM_ApiOmittedArgumentsBody(Seams, Lines) {
	Previous := _LMT_InstallFixture()
	Rows := [], Port := Map("txm", 1)
	Acquired := _TXM_Transition("bundle_acquired")
	Acquired["bundle"] := { kind: "txm" }
	try {
		Seams.Stub(AiOffVariant_ScheduleRefresh, _TXM_Spy([], "refresh"))
		Seams.Stub(_ConfigTransitionRuntimePort, _TXM_Spy(Rows, "port", Port))
		Seams.Stub(ConfigTransitionAcquireLifecycleBundle, _TXM_Spy(Rows, "acquire", Acquired))
		Seams.Stub(_ConfigCollectFullSaveUpdates, _TXM_Spy(Rows, "collect", _LMT_Collect))
		Seams.Stub(TOML_BuildConfigUpdatedContent, _TXM_Spy(Rows, "build", _TXM_ApiBuilt()))
		Seams.Stub(_LLM_Menu_SerializeApiEntries, _TXM_Spy(Rows, "serialize", "new-api"))
		Seams.Stub(ConfigTransitionExpectedOld, _TXM_Spy(Rows, "expected-old", _TXM_ApiImages()["config"]))
		Seams.Stub(_ConfigTransitionReadSnapshot, _TXM_Spy(Rows, "snapshot", _TXM_ApiSnapshot()))
		Seams.Stub(ConfigTransitionCommitOwned, _TXM_Spy(Rows, "commit", _TXM_Transition("committed_new")))
		Seams.Stub(ConfigTransitionRecoverOwned, _TXM_Spy(Rows, "recover", _TXM_Transition("recovered_new")))
		Seams.Stub(_ConfigWriteTerminalRelease, _TXM_Spy(Rows, "release"))
		AssertEqual(1, LLM_Menu_CommitApiEntriesMutation("the TXM entry", _LMT_MutateNested),
			"without a receipt the transaction needs no private owner")
		AssertEqual("port acquire collect build serialize expected-old snapshot commit recover release",
			_TXM_Names(Rows))
		AssertEqual(0, Rows[1].args[1], "an omitted port selects the native one")
		AssertEqual(0, Rows[2].args[4])
		AssertEqual(0, Rows[2].args[5])
		AssertEqual(0, Rows[8].args[5])
	} finally _LMT_RestoreFixture(Previous)
}
Test("transactions api: omitted ports select the production owners", _TXM_ApiOmittedArguments)

_TXM_ApiRestoresCritical() {
	Seen := []
	Previous := _LMT_InstallFixture()
	Seams := _TXM_Seams(), Lines := []
	try {
		Seams.Logs(Lines)
		Seams.Stub(ConfigFullStateCanPersist, _TXM_Spy(Seen, "gate", 0))
		Critical(43)
		Result := LLM_Menu_CommitApiEntriesMutation("the TXM entry", (*) => 1, , , (*) => 1)
		Restored := A_IsCritical
	} finally {
		Critical("Off")
		Seams.Restore()
		_LMT_RestoreFixture(Previous)
	}
	AssertEqual(0, Result)
	AssertEqual(0, Seen[1].critical, "the transaction must run interruptible")
	AssertEqual(43, Restored, "the caller's Critical state must come back")
}
Test("transactions api: the caller's Critical state survives the transaction", _TXM_ApiRestoresCritical)





; =============================================
; =============================================
; ======= 2/ Refusals Before the Commit =======
; =============================================
; =============================================

_TXM_ApiEntryRefusals() {
	Run := _TXM_Api(Map("arrange", (Seams, *) => Seams.Stub(ConfigFullStateCanPersist, (*) => 0)))
	_TXM_AssertApiRefused(Run, "notify", "the boot configuration was not completely loaded", "incomplete boot")
	for Case_ in [["arg.context", ""], ["arg.context", 5], ["arg.mutate", 0]] {
		Run := _TXM_Api(Map(Case_[1], Case_[2]))
		_TXM_AssertApiRefused(Run, "notify", "the candidate mutation contract is invalid", Case_[1],
			false, "", "the LLM API-entry mutation")
	}
	for Case_ in [["arg.owner", Map()], ["arg.owner", "0"], ["arg.owner", 1],
			["arg.admission", (*) => 1], ["arg.admission", "0"], ["arg.admission", 1]] {
		Run := _TXM_Api(Map(Case_[1], Case_[2]))
		_TXM_AssertApiRefused(Run, "notify",
			"private API source admission requires its exact originating receipt", Case_[1] . " " . A_Index)
	}
}
Test("transactions api: a malformed request is refused before the barrier", _TXM_ApiEntryRefusals)

_TXM_ApiSetLive(Name, Value, Seams, Run) {
	global ConfigurationFile, Features, _LLM_Menu, _PathsFile
	Seams.Stub(ConfigFullStateCanPersist, (*) => 1)
	switch Name {
		case "config": ConfigurationFile := Value
		case "features": Features := Value
		case "menu": _LLM_Menu := Value
		case "paths": _PathsFile := Value
	}
}
_TXM_ApiUninitialized() {
	for Case_ in [["paths", ""], ["paths", 5], ["config", ""], ["config", 5], ["features", 0], ["menu", 0]] {
		Run := _TXM_Api(Map("arrange", _TXM_ApiSetLive.Bind(Case_[1], Case_[2])))
		_TXM_AssertApiRefused(Run, "notify", "the live LLM configuration state is not initialized", Case_[1])
	}
	for Value in ["", 0] {
		Run := _TXM_Api(Map("arrange", _TXM_ApiSetPath.Bind(Value)))
		_TXM_AssertApiRefused(Run, "notify", "api_entries.json has no resolved path", "unresolved path")
	}
}
_TXM_ApiSetPath(Value, Seams, Run) {
	Seams.Stub(_LLM_Menu_ApiEntriesPath, _TXM_Reply(Value))
}
Test("transactions api: a malformed live state is refused before the barrier", _TXM_ApiUninitialized)

_TXM_ApiUnsetState() {
	_TXM_WithSeams(_TXM_ApiUnsetStateBody)
}
_TXM_ApiUnsetStateBody(Seams, Lines) {
	global ConfigurationFile, Features, _LLM_Menu, _PathsFile
	Saved := [ConfigurationFile, Features, _LLM_Menu, _PathsFile]
	Rows := []
	Seams.Stub(ConfigFullStateCanPersist, (*) => 1)
	Seams.Stub(_ConfigTransitionRuntimePort, _TXM_Spy(Rows, "port"))
	for Name in ["config", "features", "menu", "paths"] {
		Rows.Length := 0, Lines.Length := 0, Result := "none"
		try {
			switch Name {
				case "config": ConfigurationFile := unset
				case "features": Features := unset
				case "menu": _LLM_Menu := unset
				case "paths": _PathsFile := unset
			}
			Result := LLM_Menu_CommitApiEntriesMutation("the TXM entry", (*) => 1, 0, 0, _TXM_Spy(Rows, "notify"))
		} finally
			ConfigurationFile := Saved[1], Features := Saved[2], _LLM_Menu := Saved[3], _PathsFile := Saved[4]
		AssertEqual(0, Result, "unset " . Name)
		AssertEqual("notify", _TXM_Names(Rows), "unset " . Name)
		AssertEqual("Config|Could not persist the TXM entry: the live LLM configuration state is not initialized.",
			_TXM_Errors(Lines), "unset " . Name)
	}
}
Test("transactions api: an unset live state is refused before the barrier", _TXM_ApiUnsetState)

_TXM_ApiAdmissionRefusals() {
	Run := _TXM_Api(Map("port", _TXM_Thrower("boom")))
	_TXM_AssertApiRefused(Run, "port notify", "the transition filesystem port raised: boom", "raising port")
	Run := _TXM_Api(Map("acquire", _TXM_Thrower("boom")))
	_TXM_AssertApiRefused(Run, "port acquire notify", "terminal transition admission raised: boom", "raising admission")
	Busy := _TXM_Transition("terminal_barrier_busy", "retry")
	Run := _TXM_Api(Map("acquire", Busy))
	_TXM_AssertApiRefused(Run, "port acquire notify",
		"the API-entry transition ended as 'terminal_barrier_busy'", "busy barrier", false,
		"Configuration transition failed (retry/terminal_barrier_busy): ")
}
Test("transactions api: a refused barrier leaves nothing to release", _TXM_ApiAdmissionRefusals)

_TXM_ApiCandidateRefusals() {
	Run := _TXM_Api(Map("mutate", _TXM_Thrower("boom")))
	_TXM_AssertApiRefused(Run, "port acquire mutate notify release", "candidate construction raised: boom", "raising mutation")
	for Value in [0, 2, "1", 1.0] {
		Run := _TXM_Api(Map("mutate", Value))
		_TXM_AssertApiRefused(Run, "port acquire mutate notify release", "candidate construction was refused",
			"mutation " . A_Index)
	}
	Seen := []
	Run := _TXM_Api(Map("arrange", (Seams, *) => Seams.Stub(_LLM_Menu_SyncToFeatures, _TXM_Spy(Seen, "sync", 0))))
	_TXM_AssertApiRefused(Run, "port acquire mutate notify release",
		"the detached LLM state could not be reconciled into Features", "synchronization")
	AssertTrue(Seen[1].args[2] == Run.rows[3].args[1])
	AssertFalse(Seen[1].args[1] == Run.features)
	Run := _TXM_Api(Map("collect", _TXM_Thrower("boom")))
	_TXM_AssertApiRefused(Run, "port acquire mutate collect notify release",
		"candidate serialization raised: boom", "raising collector")
	Run := _TXM_Api(Map("collect", Map()))
	_TXM_AssertApiRefused(Run, "port acquire mutate collect notify release",
		"candidate serialization returned no update batch", "empty collector")
	Run := _TXM_Api(Map("serialize", _TXM_Thrower("boom")))
	_TXM_AssertApiRefused(Run, _TXM_API_TO_SERIALIZE . " notify release",
		"api_entries.json serialization raised: boom", "raising serializer")
	Run := _TXM_Api(Map("serialize", 0))
	_TXM_AssertApiRefused(Run, _TXM_API_TO_SERIALIZE . " notify release",
		"api_entries.json serialization was refused", "refused serializer")
	AssertTrue(Run.live_menu == Run.menu)
	AssertTrue(Run.live_features == Run.features)
	AssertEqual("Live label", Run.menu["user_profiles"][1]["label"], "the live menu must not share the edit")
}
Test("transactions api: a refused candidate releases the barrier unpublished", _TXM_ApiCandidateRefusals)

_TXM_ApiRenderRefusals() {
	Calls := _TXM_API_TO_BUILD . " notify release"
	Run := _TXM_Api(Map("build", _TXM_Thrower("boom")))
	_TXM_AssertApiRefused(Run, Calls, "config.toml rendering raised: boom", "raising renderer")
	Broken := [0]
	for Key in ["status", "kind", "content", "source_present", "source_content"] {
		Built := _TXM_ApiBuilt()
		Built.Delete(Key)
		Broken.Push(Built)
	}
	for Case_ in [["status", "error"], ["kind", "source_unreadable"], ["content", 0]] {
		Built := _TXM_ApiBuilt()
		Built[Case_[1]] := Case_[2]
		Broken.Push(Built)
	}
	for Built in Broken {
		Run := _TXM_Api(Map("build", Built))
		_TXM_AssertApiRefused(Run, Calls, "config.toml could not be rendered from its exact old image",
			"render " . A_Index)
	}
}
Test("transactions api: only a complete render of the old image is accepted", _TXM_ApiRenderRefusals)

_TXM_ApiImageRefusals() {
	Calls := _TXM_API_TO_SERIALIZE . " expected-old snapshot notify release"
	Cause := "the exact pre-transition file images could not be verified"
	Run := _TXM_Api(Map("expected-old", 0))
	_TXM_AssertApiRefused(Run, Calls, Cause, "config image")
	for Snapshot in [0, Map("snapshot", Map()), Map("status", "retry", "snapshot", Map()),
			Map("status", "ok"), Map("status", "ok", "snapshot", 0)] {
		Run := _TXM_Api(Map("snapshot", Snapshot))
		_TXM_AssertApiRefused(Run, Calls, Cause, "api image " . A_Index)
	}
	Run := _TXM_Api(Map("snapshot", _TXM_ApiSnapshot(1, "not json")))
	_TXM_AssertApiRefused(Run, Calls,
		"the API-entry source contains unsupported records; its exact bytes were retained", "foreign records")
}
Test("transactions api: an unverified old image is never replaced", _TXM_ApiImageRefusals)





; =========================================
; =========================================
; ======= 3/ Outcomes of the Commit =======
; =========================================
; =========================================

_TXM_ApiCommitRefusals() {
	Log := "Configuration transition failed (retry/apply_refused): "
	Cause := "the API-entry transition ended as 'apply_refused'"
	for Case_ in [["none", true], [0, true], ["1", true], [2, true], [1, false]] {
		Refused := _TXM_Transition("apply_refused", "retry")
		if Case_[1] !== "none"
			Refused["barrier_retained"] := Case_[1]
		Run := _TXM_Api(Map("commit", Refused))
		_TXM_AssertApiRefused(Run, _TXM_API_TO_COMMIT . " notify" . (Case_[2] ? " release" : ""),
			Cause, "retained marker " . A_Index, false, Log)
		AssertTrue(Run.live_menu == Run.menu)
	}
}
Test("transactions api: only an explicitly retained barrier stays closed", _TXM_ApiCommitRefusals)

_TXM_ApiCleanupRefusals() {
	Log := "Configuration transition failed (retry/wal_busy): "
	Cause := "the API-entry transition ended as 'wal_busy'"
	Base := _TXM_API_TO_COMMIT . " recover retain retire"
	for Apply in [1, 0, _TXM_Thrower("boom")] {
		Run := _TXM_Api(Map("recover", _TXM_Transition("wal_busy", "retry"), "apply", Apply))
		_TXM_AssertApiRefused(Run, Base . " apply notify", Cause, "unresolved journal " . A_Index, true, Log)
		AssertTrue(_TXM_Calls(Run.rows, "retain")[1].args[1] == Run.bundle)
		Candidate := _TXM_Calls(Run.rows, "mutate")[1].args[1]
		AssertTrue(Run.live_menu == Candidate, "both files are durable, so memory must follow")
		AssertTrue(_TXM_Calls(Run.rows, "apply")[1].args[1] == Candidate)
	}
	Run := _TXM_Api(Map("recover", _TXM_Transition("wal_busy", "retry"), "arg.apply", 0))
	_TXM_AssertApiRefused(Run, Base . " notify", Cause, "no application", true, Log)
	Run := _TXM_Api(Map("recover", _TXM_Transition("wal_busy", "retry"),
		"arrange", (Seams, *) => Seams.Stub(_LLM_Menu_PublishCandidate, (*) => 0)))
	_TXM_AssertApiRefused(Run, Base . " notify", Cause, "refused publication", true, Log)
}
Test("transactions api: an unresolved journal keeps the barrier and publishes the durable state", _TXM_ApiCleanupRefusals)

_TXM_ApiPublicationRefusals() {
	Base := _TXM_API_TO_COMMIT . " recover retire"
	Run := _TXM_Api(Map("arrange", (Seams, *) => Seams.Stub(_LLM_Menu_PublishCandidate, (*) => 0)))
	_TXM_AssertApiRefused(Run, Base . " notify release",
		"both files are durable but live publication was refused", "publication", true)
	Run := _TXM_Api(Map("apply", _TXM_Thrower("boom")))
	_TXM_AssertApiRefused(Run, Base . " apply notify release",
		"both files are durable but live application raised: boom", "raising application", true)
	for Value in [0, 2, "1", 1.0] {
		Run := _TXM_Api(Map("apply", Value))
		_TXM_AssertApiRefused(Run, Base . " apply notify release",
			"both files are durable but live application was refused", "application " . A_Index, true)
	}
}
Test("transactions api: refusals after durability say the files were written", _TXM_ApiPublicationRefusals)

_TXM_ApiTransitionReport() {
	_TXM_WithSeams(_TXM_ApiTransitionReportBody)
}
_TXM_ApiTransitionReportBody(Seams, Lines) {
	Rows := []
	Seams.Stub(NotifierSend, _TXM_Spy(Rows, "send"))
	for Case_ in [[_TXM_Transition("busy", "retry"), "ended as 'busy'"], [Map("kind", 5), "returned a malformed result"],
			[Map(), "returned a malformed result"], [0, "returned a malformed result"]] {
		for Unchanged in [1, 0] {
			Lines.Length := 0, Rows.Length := 0
			Result := Unchanged ? _LLM_Menu_ReportApiTransitionFailure("the TXM entry", Case_[1])
				: _LLM_Menu_ReportApiTransitionFailure("the TXM entry", Case_[1], 0, false)
			AssertEqual(0, Result)
			AssertEqual(2, Lines.Length)
			AssertEqual(1, InStr(Lines[1], "ERROR|LLM.ApiEntries|Configuration transition failed ("))
			AssertEqual("ERROR|Config|Could not persist the TXM entry: the API-entry transition " . Case_[2] . ".", Lines[2])
			AssertEqual(1, Rows.Length, "without a notifier the native one serves")
			AssertEqual(t(Unchanged ? "dialog.bulk_toggle.save_failed" : "onboarding.error.write_failed"), Rows[1].args[1])
		}
	}
	AssertFalse(t("dialog.bulk_toggle.save_failed") == t("onboarding.error.write_failed"),
		"the two announced outcomes must read differently")
}
Test("transactions api: a transition failure names its kind and its durability", _TXM_ApiTransitionReport)

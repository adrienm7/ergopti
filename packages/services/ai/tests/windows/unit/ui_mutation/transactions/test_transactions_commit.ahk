; tests/unit/ai/ui_mutation/test_transactions_commit.ahk

; ==============================================================================
; MODULE: Menu Transactions Mutation Tests: config.toml commit
; DESCRIPTION:
; Drives LLM_Menu_CommitMutation through every admission, refusal and exception
; on the real configuration barrier. Each case checks the exact ordered calls,
; the reported cause, the announced durability and the untouched live state.
; ==============================================================================

#Requires AutoHotkey v2.0

; The calls of a run up to a given step, in production order.
global _TXM_TO_COLLECT := "acquire settle mutate profile-prepare collect"
global _TXM_TO_WRITER := _TXM_TO_COLLECT . " writer"





; ==================================
; ==================================
; ======= 1/ Committed Paths =======
; ==================================
; ==================================

_TXM_CommitSucceeds() {
	Outcome := Map()
	Run := _TXM_Commit(Map("outcome", Outcome, "profile", Map("changed", true)))
	AssertFalse(Run.raised)
	AssertEqual(1, Run.result)
	AssertEqual(_TXM_TO_WRITER . " profile-commit refresh apply", _TXM_Names(Run.rows))
	Acquire := _TXM_Calls(Run.rows, "acquire")[1]
	AssertEqual(1, Acquire.args[1].Length)
	AssertEqual(Run.path, Acquire.args[1][1])
	AssertTrue(_TXM_Calls(Run.rows, "settle")[1].args[1] == Run.bundle)
	Candidate := _TXM_Calls(Run.rows, "mutate")[1].args[1]
	AssertFalse(Candidate == Run.menu, "the mutation must receive a detached menu")
	AssertTrue(Run.live_menu == Candidate, "the mutated candidate must become live")
	AssertTrue(_TXM_Calls(Run.rows, "profile-prepare")[1].args[1] == Candidate)
	Collected := _TXM_Calls(Run.rows, "collect")[1].args
	AssertTrue(Collected[1] == Run.live_features)
	AssertFalse(Collected[1] == Run.features, "Features must be detached too")
	AssertEqual(0, Run.features["llm"]["enabled"], "the replaced Features must stay unchanged")
	AssertEqual(1, Collected[1]["llm"]["enabled"], "the candidate must be synchronized into Features")
	AssertTrue(Collected[2] == Candidate)
	AssertEqual(Run.path, _TXM_Calls(Run.rows, "writer")[1].args[1])
	Owner := _TXM_Calls(Run.rows, "profile-commit")[1]
	AssertEqual(1, Owner.args[1]["changed"])
	AssertEqual(16, Owner.critical, "the profile owner and the live state must swap in one critical section")
	AssertTrue(_TXM_Calls(Run.rows, "apply")[1].args[1] == Candidate)
	AssertEqual(0, _TXM_Calls(Run.rows, "apply")[1].critical)
	AssertEqual(1, Outcome["applied"])
	AssertEqual(0, Run.critical)
	AssertFalse(Run.barrier)
	AssertEqual("", _TXM_Errors(Run.lines))
}
Test("transactions commit: a success hands each step the detached candidate, in order", _TXM_CommitSucceeds)

_TXM_CommitObservations() {
	Run := _TXM_Commit()
	Seen := ""
	for Line in Run.lines {
		if RegExMatch(Line, "^INFO\|LLMObservation\.([^|]+)\|(?:LLM stage entered|LLM stage returned \(status=([a-z-]+))", &Found)
			Seen .= Found[1] . (Found[2] == "" ? "" : "=" . Found[2]) . " "
	}
	Expected := "mutation-return.enter "
	for Stage in ["schema-admission", "bundle-admission", "pending-settlement", "candidate-clone",
			"candidate-collector", "durable-writer", "live-publication", "live-application"]
		Expected .= Stage . ".enter " . Stage . ".returned=confirmed "
	AssertEqual(Expected . "mutation-return.returned=confirmed ", Seen)
}
Test("transactions commit: a success observes every stage once, in order", _TXM_CommitObservations)

_TXM_AssertStage(Run, Stage, Status) {
	Prefix := "INFO|LLMObservation." . Stage . ".returned|LLM stage returned (status=" . Status . ","
	Found := 0
	for Line in Run.lines
		if InStr(Line, Prefix) == 1
			Found += 1
	AssertEqual(1, Found, Stage . " must report " . Status)
}

_TXM_CommitRestoresCritical() {
	Seen := { inside: -1, after: -1 }
	Mutate(Candidate) {
		Seen.inside := A_IsCritical
		return _LMT_MutateNested(Candidate)
	}
	Previous := _LMT_InstallFixture()
	Seams := _TXM_Seams()
	try {
		Seams.Stub(AiOffVariant_ScheduleRefresh, (*) => 1)
		; Even an observation that raises must not strand the caller's state.
		Seams.Stub(_LLM_Menu_ObservationEnd, (Stage, *) =>
			Stage == "mutation-return" ? _TXM_Thrower("observer down")() : 0)
		Critical(41)
		try LLM_Menu_CommitMutation("the TXM setting", Mutate, 0, (*) => 1, (*) => 1,
			_LMT_Acquire, _LMT_Settle, _LMT_Collect)
		Seen.after := A_IsCritical
	} finally {
		Critical("Off")
		Seams.Restore()
		_LMT_RestoreFixture(Previous)
	}
	AssertEqual(0, Seen.inside, "the transaction must run interruptible")
	AssertEqual(41, Seen.after, "the caller's Critical state must come back")
}
Test("transactions commit: the caller's Critical state survives a raising observer", _TXM_CommitRestoresCritical)

_TXM_CommitWithoutApply() {
	Outcome := Map()
	Run := _TXM_Commit(Map("apply", 0, "outcome", Outcome))
	AssertEqual(1, Run.result)
	AssertEqual(1, Outcome["applied"])
	AssertEqual(_TXM_TO_WRITER . " profile-commit refresh", _TXM_Names(Run.rows))
	for Line in Run.lines
		AssertFalse(InStr(Line, "live-application"), "no application stage without an application")
}
Test("transactions commit: a commit without live application still succeeds", _TXM_CommitWithoutApply)

_TXM_CommitPreparedOwner() {
	Owner := { native: true }, Rows := []
	Run := _TXM_Commit(Map("prepare", _TXM_Spy(Rows, "prepare", Owner),
		"publish", _TXM_Spy(Rows, "publish", 1)))
	AssertEqual(1, Run.result)
	AssertEqual("prepare publish", _TXM_Names(Rows))
	Candidate := _TXM_Calls(Run.rows, "mutate")[1].args[1]
	AssertTrue(Rows[1].args[1] == Candidate)
	AssertTrue(Rows[2].args[1] == _TXM_Calls(Run.rows, "collect")[1].args[1])
	AssertTrue(Rows[2].args[2] == Candidate)
	AssertTrue(Rows[2].args[3] == Owner, "publication must receive the prepared owner")
	AssertEqual(16, Rows[2].critical)
	AssertTrue(Run.live_menu == Run.menu, "a custom publication replaces the default one")
}
Test("transactions commit: a prepared owner reaches its own publication", _TXM_CommitPreparedOwner)

_TXM_CommitDefaults() {
	Spied := { bundle: 0 }
	Arrange(Seams, Run) {
		Acquire(Paths) {
			Run.bundle := _ConfigWriteTerminalTryAcquire(Paths)
			return Run.bundle
		}
		Seams.Stub(ConfigWriteAcquireLifecycleBundle, _TXM_Spy(Run.rows, "default-acquire", Acquire))
		Seams.Stub(_ConfigFullSaveSettleTerminal, _TXM_Spy(Run.rows, "default-settle"))
		Seams.Stub(_ConfigCollectFullSaveUpdates, _TXM_Spy(Run.rows, "default-collect", _LMT_Collect))
	}
	Run := _TXM_Commit(Map("acquire", 0, "settle", 0, "collect", 0, "arrange", Arrange))
	AssertEqual(1, Run.result)
	AssertEqual("default-acquire default-settle mutate profile-prepare default-collect writer"
		. " profile-commit refresh apply", _TXM_Names(Run.rows))
	AssertEqual(1, Run.rows[1].args[1].Length)
	AssertEqual(Run.path, Run.rows[1].args[1][1])
	AssertTrue(Run.rows[2].args[1] == Run.bundle)
	AssertTrue(Run.rows[5].args[1] == Run.live_features)
	AssertTrue(Run.rows[5].args[2] == Run.live_menu)
}
Test("transactions commit: production owners serve when no port is given", _TXM_CommitDefaults)

_TXM_CommitOmittedArguments() {
	_TXM_WithSeams(_TXM_CommitOmittedArgumentsBody)
}
_TXM_CommitOmittedArgumentsBody(Seams, Lines) {
	Previous := _LMT_InstallFixture()
	Rows := [], Acquired := { bundle: 0 }
	Acquire(Paths) {
		Acquired.bundle := _ConfigWriteTerminalTryAcquire(Paths)
		return Acquired.bundle
	}
	try {
		Seams.Stub(AiOffVariant_ScheduleRefresh, _TXM_Spy(Rows, "refresh"))
		Seams.Stub(ConfigWriteAcquireLifecycleBundle, _TXM_Spy(Rows, "acquire", Acquire))
		Seams.Stub(_ConfigFullSaveSettleTerminal, _TXM_Spy(Rows, "settle"))
		Seams.Stub(_ConfigCollectFullSaveUpdates, _TXM_Spy(Rows, "collect", _LMT_Collect))
		Seams.Stub(ConfigCommitBorrowedUpdates, _TXM_Spy(Rows, "write"))
		AssertEqual(1, LLM_Menu_CommitMutation("the TXM setting", _LMT_MutateNested))
		AssertEqual("acquire settle collect write refresh", _TXM_Names(Rows))
		for Position in [5, 6, 7]
			AssertEqual(0, Rows[4].args[Position], "an omitted port must reach the writer as 0")
	} finally _LMT_RestoreFixture(Previous)
}
Test("transactions commit: omitted ports select the production owners", _TXM_CommitOmittedArguments)

_TXM_CommitBorrowedArguments() {
	for Answer in [1, 0] {
		Outcome := Map(), Seen := []
		Run := _TXM_Commit(Map("writer", "writer-marker", "outcome", Outcome,
			"arrange", _TXM_ArrangeBorrowed.Bind(Seen, Answer)))
		AssertEqual(Answer, Run.result)
		AssertEqual(1, Seen.Length)
		Args := Seen[1].args
		AssertEqual(7, Args.Length)
		AssertTrue(Args[1] is Object, "the write must hold the config.toml lease")
		AssertEqual(Run.path, Args[2])
		AssertEqual("enabled", Args[3][1].Key)
		AssertEqual("the TXM setting", Args[4])
		AssertEqual("writer-marker", Args[5])
		AssertTrue(HasMethod(Args[6], "Call"), "the notifier must reach the writer")
		AssertTrue(Args[7] == Outcome)
		_TXM_AssertStage(Run, "durable-writer", Answer ? "confirmed" : "refused")
		_TXM_AssertStage(Run, "mutation-return", Answer ? "confirmed" : "refused")
		AssertEqual(Answer ? 1 : 0, Outcome.Count, "only an applied change is reported applied")
		AssertEqual(Answer ? 0 : 1, _TXM_Calls(Run.rows, "profile-abort").Length)
		AssertFalse(Run.barrier)
		if !Answer
			_TXM_AssertLiveUntouched(Run, "a refused writer")
	}
}
_TXM_ArrangeBorrowed(Seen, Answer, Seams, Run) {
	Seams.Stub(ConfigCommitBorrowedUpdates, _TXM_Spy(Seen, "borrowed", Answer))
}
Test("transactions commit: the borrowed writer receives the whole contract", _TXM_CommitBorrowedArguments)





; ============================================
; ============================================
; ======= 2/ Refusals Before the Write =======
; ============================================
; ============================================

_TXM_CommitBootRefusal() {
	Run := _TXM_Commit(Map("arrange", (Seams, *) => Seams.Stub(ConfigFullStateCanPersist, (*) => 0)))
	_TXM_AssertRefused(Run, "notify", "the boot configuration was not completely loaded", "incomplete boot")
	_TXM_AssertStage(Run, "schema-admission", "refused")
	_TXM_AssertLiveUntouched(Run, "incomplete boot")
}
Test("transactions commit: an incomplete boot admits no transaction", _TXM_CommitBootRefusal)

_TXM_CommitContractRefusals() {
	for Case_ in [["context", ""], ["context", 5], ["mutate", 0]] {
		Run := _TXM_Commit(Map(Case_[1], Case_[2]))
		_TXM_AssertRefused(Run, "notify", "the candidate mutation contract is invalid",
			Case_[1] . " <" . Case_[2] . ">", false, "the LLM menu mutation")
	}
	for Key in ["prepare", "publish"] {
		Run := _TXM_Commit(Map(Key, (*) => 1))
		_TXM_AssertRefused(Run, "notify", "candidate preparation requires a matching publication owner",
			"only " . Key)
	}
}
Test("transactions commit: a malformed request is refused before the barrier", _TXM_CommitContractRefusals)

_TXM_SetLive(Name, Value, Seams, Run) {
	global ConfigurationFile, Features, _LLM_Menu
	Seams.Stub(ConfigFullStateCanPersist, (*) => 1)
	switch Name {
		case "path": ConfigurationFile := Value
		case "features": Features := Value
		case "menu": _LLM_Menu := Value
		case "path-unset": ConfigurationFile := unset
		case "features-unset": Features := unset
		case "menu-unset": _LLM_Menu := unset
	}
	Run.arranged := true
}
_TXM_CommitUninitialized() {
	for Case_ in [["path", ""], ["path", 5], ["features", 0], ["menu", 0]] {
		Run := _TXM_Commit(Map("arrange", _TXM_SetLive.Bind(Case_[1], Case_[2])))
		_TXM_AssertRefused(Run, "notify", "the live LLM configuration state is not initialized", Case_[1])
	}
}
Test("transactions commit: a malformed live state is refused before the barrier", _TXM_CommitUninitialized)

; The run reads the globals back, so the unset cases drive the call themselves.
_TXM_CommitUnsetState() {
	_TXM_WithSeams(_TXM_CommitUnsetStateBody)
}
_TXM_CommitUnsetStateBody(Seams, Lines) {
	global ConfigurationFile, Features, _LLM_Menu
	Saved := [ConfigurationFile, Features, _LLM_Menu]
	Seams.Stub(ConfigFullStateCanPersist, (*) => 1)
	for Name in ["path", "features", "menu"] {
		Rows := [], Result := "none"
		Lines.Length := 0
		try {
			switch Name {
				case "path": ConfigurationFile := unset
				case "features": Features := unset
				case "menu": _LLM_Menu := unset
			}
			Result := LLM_Menu_CommitMutation("the TXM setting", _TXM_Spy(Rows, "mutate"), 0, 0,
				_TXM_Spy(Rows, "notify"), _TXM_Spy(Rows, "acquire"))
		} finally
			ConfigurationFile := Saved[1], Features := Saved[2], _LLM_Menu := Saved[3]
		AssertEqual(0, Result, "unset " . Name)
		AssertEqual("notify", _TXM_Names(Rows), "unset " . Name)
		AssertEqual("Config|Could not persist the TXM setting: the live LLM configuration state is not initialized.",
			_TXM_Errors(Lines), "unset " . Name)
	}
}
Test("transactions commit: an unset live state is refused before the barrier", _TXM_CommitUnsetState)

_TXM_CommitAcquireRefusals() {
	Run := _TXM_Commit(Map("acquire", _TXM_Thrower("boom")))
	_TXM_AssertRefused(Run, "notify", "terminal configuration admission raised: boom", "raising admission")
	for Bundle in [0, 1, ""] {
		Run := _TXM_Commit(Map("acquire", _TXM_Reply(Bundle)))
		_TXM_AssertRefused(Run, "notify", "another configuration transaction owns the global barrier", "busy barrier")
		_TXM_AssertStage(Run, "bundle-admission", "refused")
	}
}
_TXM_Reply(Value) {
	return (*) => Value
}
Test("transactions commit: a busy or raising barrier stops before any candidate", _TXM_CommitAcquireRefusals)

; A strict step accepts the integer 1 alone; each other reply is a refusal.
_TXM_CommitStrictReplies() {
	for Value in [0, 2, "1", 1.0, "", Map()] {
		Run := _TXM_Commit(Map("settle", _TXM_Reply(Value)))
		_TXM_AssertRefused(Run, "acquire notify",
			"an older accepted full save could not be made durable", "settlement " . A_Index)
		_TXM_AssertLiveUntouched(Run, "settlement")
		Run := _TXM_Commit(Map("mutate", _TXM_Reply(Value)))
		_TXM_AssertRefused(Run, "acquire settle notify", "candidate construction was refused", "mutation " . A_Index)
		_TXM_AssertLiveUntouched(Run, "mutation")
	}
	Run := _TXM_Commit(Map("settle", _TXM_Thrower("boom")))
	_TXM_AssertRefused(Run, "acquire notify", "pending full-save settlement raised: boom", "raising settlement")
	Run := _TXM_Commit(Map("mutate", _TXM_Thrower("boom")))
	_TXM_AssertRefused(Run, "acquire settle notify", "candidate construction raised: boom", "raising mutation")
}
Test("transactions commit: settlement and mutation accept the integer 1 alone", _TXM_CommitStrictReplies)

_TXM_CommitSyncRefusal() {
	Seen := []
	Run := _TXM_Commit(Map("arrange", (Seams, *) =>
		Seams.Stub(_LLM_Menu_SyncToFeatures, _TXM_Spy(Seen, "sync", 0))))
	_TXM_AssertRefused(Run, "acquire settle mutate notify",
		"the detached LLM state could not be reconciled into Features", "synchronization")
	AssertTrue(Seen[1].args[2] == _TXM_Calls(Run.rows, "mutate")[1].args[1])
	AssertFalse(Seen[1].args[1] == Run.features, "the live Features must not be synchronized")
	_TXM_AssertLiveUntouched(Run, "synchronization")
}
Test("transactions commit: a candidate Features refuses is dropped", _TXM_CommitSyncRefusal)

_TXM_CommitProfilePreparationRefusals() {
	Calls := "acquire settle mutate profile-prepare notify"
	Run := _TXM_Commit(Map("profile", _TXM_Thrower("boom")))
	_TXM_AssertRefused(Run, Calls, "profile hotkey owner preparation raised: boom", "raising profile owner")
	Run := _TXM_Commit(Map("profile", 0))
	_TXM_AssertRefused(Run, Calls, "profile hotkey owner preparation was refused", "refused profile owner")
}
Test("transactions commit: a refused profile owner is neither aborted nor written", _TXM_CommitProfilePreparationRefusals)

_TXM_CommitCollectorRefusals() {
	Calls := "acquire settle mutate profile-prepare notify profile-abort"
	Run := _TXM_Commit(Map("collect", _TXM_Thrower("boom")))
	_TXM_AssertRefused(Run, Calls, "candidate serialization raised: boom", "raising collector")
	for Value in [0, Map()] {
		Run := _TXM_Commit(Map("collect", _TXM_Reply(Value)))
		_TXM_AssertRefused(Run, Calls, "candidate serialization returned no update batch", "empty collector")
		_TXM_AssertStage(Run, "candidate-collector", "refused")
		_TXM_AssertLiveUntouched(Run, "empty collector")
	}
}
Test("transactions commit: a failed serialization aborts the profile owner", _TXM_CommitCollectorRefusals)

_TXM_CommitPreparationRefusals() {
	for Value in [0, 1] {
		Run := _TXM_Commit(Map("prepare", _TXM_Reply(Value), "publish", _TXM_Reply(1)))
		_TXM_AssertRefused(Run, _TXM_TO_COLLECT . " notify profile-abort",
			"candidate preparation was refused", "preparation " . Value)
	}
	Run := _TXM_Commit(Map("prepare", _TXM_Thrower("invariant lost"), "publish", _TXM_Reply(1)))
	AssertTrue(IsObject(Run.raised), "a broken invariant must escape")
	AssertEqual("invariant lost", Run.raised.Message)
	AssertEqual(_TXM_TO_COLLECT . " profile-abort", _TXM_Names(Run.rows))
	AssertFalse(Run.barrier, "an escaping error must still release the barrier")
	_TXM_AssertStage(Run, "mutation-return", "not-confirmed")
}
Test("transactions commit: preparation refuses quietly but a broken invariant escapes", _TXM_CommitPreparationRefusals)

_TXM_CommitForeignBundle() {
	Holder := { run: 0 }
	Arrange(Seams, Run) => Holder.run := Run
	Acquire(Paths) {
		Holder.run.bundle := _ConfigWriteTerminalTryAcquire([Paths[1] . ".other"])
		return Holder.run.bundle
	}
	Run := _TXM_Commit(Map("acquire", Acquire, "arrange", Arrange))
	_TXM_AssertRefused(Run, "settle mutate profile-prepare collect notify profile-abort",
		"the terminal bundle does not own config.toml", "foreign bundle")
	_TXM_AssertLiveUntouched(Run, "foreign bundle")
}
Test("transactions commit: a bundle over another file writes nothing", _TXM_CommitForeignBundle)





; ===========================================
; ===========================================
; ======= 3/ Refusals After the Write =======
; ===========================================
; ===========================================

_TXM_CommitProfileOwnerRefusal() {
	Run := _TXM_Commit(Map("profile_commit", 0, "profile", Map("changed", true)))
	_TXM_AssertRefused(Run, _TXM_TO_WRITER . " profile-commit notify profile-abort",
		"config.toml is durable but the profile hotkey owner commit was refused", "profile commit", true)
	AssertEqual(1, _TXM_Calls(Run.rows, "profile-abort")[1].args[1]["changed"])
	_TXM_AssertLiveUntouched(Run, "profile commit")
}
Test("transactions commit: a refused profile owner publishes nothing and is aborted", _TXM_CommitProfileOwnerRefusal)

_TXM_CommitPublicationRefusals() {
	Calls := _TXM_TO_WRITER . " profile-commit notify"
	Run := _TXM_Commit(Map("prepare", _TXM_Reply({}), "publish", _TXM_Thrower("boom")))
	_TXM_AssertRefused(Run, Calls, "config.toml is durable but live publication raised: boom", "raising publication", true)
	AssertEqual(0, _TXM_Calls(Run.rows, "notify")[1].critical, "the report must run interruptible")
	for Value in [0, 2, "1", 1.0] {
		Outcome := Map()
		Run := _TXM_Commit(Map("prepare", _TXM_Reply({}), "publish", _TXM_Reply(Value), "outcome", Outcome))
		_TXM_AssertRefused(Run, Calls, "config.toml is durable but live publication was refused",
			"publication " . A_Index, true)
		AssertFalse(Outcome.Has("applied"), "a refused step is not reported applied")
	}
	; A native owner that already changed cannot be matched to a refused state.
	Run := _TXM_Commit(Map("prepare", _TXM_Reply({}), "publish", _TXM_Reply(0), "profile", Map("changed", true)))
	_TXM_AssertRefused(Run, _TXM_TO_WRITER . " profile-commit quarantine notify",
		"config.toml is durable but live publication was refused", "changed owner", true)
	AssertEqual("Durable profile state could not be published after its native owner commit",
		_TXM_Calls(Run.rows, "quarantine")[1].args[1])
	Run := _TXM_Commit(Map("prepare", _TXM_Reply({}), "publish", _TXM_Reply(0), "profile", Map()))
	AssertEqual(Calls, _TXM_Names(Run.rows), "an owner that names no change is not quarantined")
}
Test("transactions commit: a refused publication is reported durable", _TXM_CommitPublicationRefusals)

_TXM_CommitApplicationRefusals() {
	Calls := _TXM_TO_WRITER . " profile-commit refresh notify"
	Outcome := Map()
	Run := _TXM_Commit(Map("apply", _TXM_Thrower("boom"), "outcome", Outcome))
	_TXM_AssertRefused(Run, Calls, "config.toml is durable but live application raised: boom", "raising application", true)
	AssertFalse(Outcome.Has("applied"), "a refused step is not reported applied")
	for Value in [0, 2, "1", 1.0] {
		Run := _TXM_Commit(Map("apply", _TXM_Reply(Value), "outcome", Outcome))
		_TXM_AssertRefused(Run, Calls, "config.toml is durable but live application was refused",
			"application " . A_Index, true)
		AssertFalse(Outcome.Has("applied"), "a refused application is not reported applied")
		AssertFalse(Run.live_menu == Run.menu, "the durable state stays published")
	}
}
Test("transactions commit: a refused application keeps the durable state published", _TXM_CommitApplicationRefusals)

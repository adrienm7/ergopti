; tests/unit/ai/ui_mutation/transactions_support.ahk

; ==============================================================================
; MODULE: Menu Transactions Mutation Tests: shared seams
; DESCRIPTION:
; Records calls in order, replaces one production function for the length of a
; test, and runs one menu transaction with every collaborator observable. The
; transaction under test always runs for real; only its collaborators are
; replaced, and each replacement is withdrawn in a finally block.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Recorders and Seams =======
; ======================================
; ======================================

; One recorded call: its name, arguments and the Critical state it ran under.
; A callable Answer computes the reply; any other value is the reply.
_TXM_Spy(Rows, Name, Answer := 1) {
	Record(Args*) {
		Rows.Push({ name: Name, args: Args, critical: A_IsCritical })
		return HasMethod(Answer, "Call") ? Answer(Args*) : Answer
	}
	return Record
}

_TXM_Thrower(Message) {
	Raise(*) {
		throw Error(Message)
	}
	return Raise
}

; Replies with one listed value per call, repeating the last one.
_TXM_Sequence(Values*) {
	Index := 0
	Next(*) {
		Index += 1
		return Values[Min(Index, Values.Length)]
	}
	return Next
}

_TXM_Names(Rows) {
	Text := ""
	for Row in Rows
		Text .= (Text == "" ? "" : " ") . Row.name
	return Text
}

_TXM_Calls(Rows, Name) {
	Found := []
	for Row in Rows
		if Row.name == Name
			Found.Push(Row)
	return Found
}

; Replaces production functions for one test. Restore() must run in a finally.
class _TXM_Seams {
	__New() {
		this.Replaced := []
	}

	Stub(Target, Replacement) {
		this.Replaced.Push({ target: Target,
			previous: Target.HasOwnProp("Call") ? Target.GetOwnPropDesc("Call") : 0 })
		Target.DefineProp("Call", { Call: (Self, Args*) => Replacement(Args*) })
	}

	; Captures the messages as the logger would format them, without file output.
	Logs(Lines) {
		this.Stub(LoggerInfo, _TXM_LogTo.Bind(Lines, "INFO"))
		this.Stub(LoggerWarn, _TXM_LogTo.Bind(Lines, "WARNING"))
		this.Stub(LoggerError, _TXM_LogTo.Bind(Lines, "ERROR"))
	}

	Restore() {
		while this.Replaced.Length {
			Entry := this.Replaced.Pop()
			if IsObject(Entry.previous)
				Entry.target.DefineProp("Call", Entry.previous)
			else
				Entry.target.DeleteProp("Call")
		}
	}
}

_TXM_LogTo(Lines, Level, Tag, Message, Args*) {
	Lines.Push(Level . "|" . Tag . "|" . Format(Message, Args*))
}

; Runs Body(Seams, Lines) and withdraws every replacement and Critical state.
_TXM_WithSeams(Body) {
	Seams := _TXM_Seams(), Lines := []
	try {
		Seams.Logs(Lines)
		Body(Seams, Lines)
	} finally {
		Critical("Off")
		Seams.Restore()
	}
}

; The error lines of a run, joined, so an extra or a missing one is a failure.
_TXM_Errors(Lines) {
	Text := ""
	for Line in Lines
		if InStr(Line, "ERROR|") == 1
			Text .= (Text == "" ? "" : "`n") . SubStr(Line, 7)
	return Text
}

_TXM_Warnings(Lines) {
	Text := ""
	for Line in Lines
		if InStr(Line, "WARNING|") == 1
			Text .= (Text == "" ? "" : "`n") . SubStr(Line, 9)
	return Text
}





; ==============================================
; ==============================================
; ======= 2/ config.toml Transaction Run =======
; ==============================================
; ==============================================

; Runs one LLM_Menu_CommitMutation on the private transaction fixture.
; Options replace one collaborator each: "context", "mutate", "apply", "writer",
; "acquire", "settle", "collect", "prepare", "publish", "outcome" are arguments;
; "arrange" receives the seams and the run before the call.
; The run reports the result, the ordered calls, the logs and the live state.
_TXM_Commit(Options := Map()) {
	global Features, _LLM_Menu, ConfigurationFile, _LLM_Menu_ApiPrivateAuthorityGeneration
	Previous := _LMT_InstallFixture()
	SavedGeneration := _LLM_Menu_ApiPrivateAuthorityGeneration
	Seams := _TXM_Seams()
	Run := { rows: [], lines: [], features: Features, menu: _LLM_Menu, path: ConfigurationFile,
		raised: 0, result: "none", bundle: 0 }
	Rows := Run.rows
	Acquire(Paths) {
		Run.bundle := _ConfigWriteTerminalTryAcquire(Paths)
		return Run.bundle
	}
	try {
		Seams.Logs(Run.lines)
		Seams.Stub(AiOffVariant_ScheduleRefresh, _TXM_Spy(Rows, "refresh"))
		Seams.Stub(_LLM_Menu_PrepareProfileOwnerCandidate,
			_TXM_Spy(Rows, "profile-prepare", Options.Get("profile", Map("changed", false))))
		Seams.Stub(_LLM_Menu_CommitProfileOwnerCandidate,
			_TXM_Spy(Rows, "profile-commit", Options.Get("profile_commit", 1)))
		Seams.Stub(_LLM_Menu_AbortProfileOwnerCandidate, _TXM_Spy(Rows, "profile-abort"))
		Seams.Stub(_LLM_NavEventOwnerQuarantine, _TXM_Spy(Rows, "quarantine"))
		if Options.Has("arrange")
			Options["arrange"].Call(Seams, Run)
		try Run.result := LLM_Menu_CommitMutation(
			Options.Get("context", "the TXM setting"),
			Options.Get("mutate", _TXM_Spy(Rows, "mutate", _LMT_MutateNested)),
			Options.Get("apply", _TXM_Spy(Rows, "apply")),
			Options.Get("writer", _TXM_Spy(Rows, "writer")),
			_TXM_Spy(Rows, "notify"),
			Options.Get("acquire", _TXM_Spy(Rows, "acquire", Acquire)),
			Options.Get("settle", _TXM_Spy(Rows, "settle")),
			Options.Get("collect", _TXM_Spy(Rows, "collect", _LMT_Collect)),
			Options.Get("prepare", 0), Options.Get("publish", 0), Options.Get("outcome", 0))
		catch as Err
			Run.raised := Err
		Run.critical := A_IsCritical
		Run.live_features := Features
		Run.live_menu := _LLM_Menu
		Run.barrier := _ConfigWriteTerminalIsActive()
	} finally {
		Critical("Off")
		Seams.Restore()
		if Run.bundle is Object && _ConfigWriteTerminalIsActive()
			_ConfigWriteTerminalRelease(Run.bundle)
		_LLM_Menu_ApiPrivateAuthorityGeneration := SavedGeneration
		_LMT_RestoreFixture(Previous)
	}
	return Run
}

; One refusal: exact calls, exact error, the message for its durability, live
; state untouched and the barrier free. Durable means config.toml was written.
_TXM_AssertRefused(Run, Calls, Detail, Name, Durable := false, Context := "the TXM setting") {
	AssertFalse(Run.raised, Name . ": must not raise")
	AssertEqual(0, Run.result, Name . ": must refuse")
	AssertEqual(Calls, _TXM_Names(Run.rows), Name . ": ordered calls")
	AssertEqual("Config|Could not persist " . Context . ": " . Detail . ".",
		_TXM_Errors(Run.lines), Name . ": reported cause")
	Notice := _TXM_Calls(Run.rows, "notify")
	AssertEqual(1, Notice.Length, Name . ": one notification")
	AssertEqual(t(Durable ? "onboarding.error.write_failed" : "dialog.bulk_toggle.save_failed"),
		Notice[1].args[1], Name . ": announced durability")
	AssertFalse(Run.barrier, Name . ": the barrier must be free")
	AssertEqual(0, Run.critical, Name . ": Critical must be restored")
}

_TXM_AssertLiveUntouched(Run, Name) {
	AssertTrue(Run.live_features == Run.features, Name . ": live Features must stay")
	AssertTrue(Run.live_menu == Run.menu, Name . ": live menu must stay")
	AssertEqual(0, Run.menu["enabled"], Name . ": live values must stay")
	AssertEqual("Live label", Run.menu["user_profiles"][1]["label"], Name . ": nested values must stay")
}





; ===============================================
; ===============================================
; ======= 3/ Two-File API Transaction Run =======
; ===============================================
; ===============================================

; The private source owner's class with every answer recorded and chosen.
class _TXM_SourceOwner extends LLM_Menu_ApiPrivateSourceOwner {
	__New(Rows, Answers) {
		this.Rows := Rows
		this.Answers := Answers
	}

	Reply(Name, Default, Args*) {
		return _TXM_Spy(this.Rows, "owner." . Name, this.Answers.Get("owner." . Name, Default))(Args*)
	}

	Current(Args*) => this.Reply("current", 1, Args*)
	BindBundle(Args*) => this.Reply("bind", 1, Args*)
	UnbindBundle(Args*) => this.Reply("unbind", 1, Args*)
	Expected(Args*) => this.Reply("expected", _TXM_ApiImages(), Args*)
	CaptureCandidate(Args*) => this.Reply("capture", LLM_Menu_ApiPrivateCandidateReceipt(), Args*)
	CandidateAdmitted(Args*) => this.Reply("candidate", 1, Args*)
	PublishCandidate(Args*) => this.Reply("publish", 1, Args*)
}

; The two old file images the simulated disk holds.
_TXM_ApiImages() {
	return Map("config", Map("present", 1, "hash", "config-old"),
		"api", Map("present", 1, "hash", "api-old"))
}

_TXM_Transition(Kind, Status := "ok") {
	return Map("status", Status, "kind", Kind, "detail", "", "record", false)
}

_TXM_ApiBuilt() {
	return Map("status", "ok", "kind", "rendered", "content", "new-config",
		"source_present", 1, "source_content", "old-config")
}

_TXM_ApiSnapshot(Present := 1, Content := "[]", Hash := "api-old") {
	return Map("status", "ok", "kind", "snapshot",
		"snapshot", Map("present", Present, "hash", Hash, "content", Content))
}

; Runs one LLM_Menu_CommitApiEntriesMutation with the journal engine replaced by
; recorders, so that every order and every refusal is reachable. An option
; named after an argument or a recorder replaces its value or its answer.
; "retained" runs the transaction from a private source receipt.
_TXM_Api(Options := Map()) {
	global Features, _LLM_Menu, _PathsFile, ConfigurationFile, _LLM_Menu_ApiPrivateAuthorityGeneration
	Previous := _LMT_InstallFixture()
	SavedPaths := _PathsFile, SavedGeneration := _LLM_Menu_ApiPrivateAuthorityGeneration
	Seams := _TXM_Seams()
	_PathsFile := A_Temp . "\txm_paths.toml"
	Run := { rows: [], lines: [], features: Features, menu: _LLM_Menu, paths: _PathsFile,
		config: ConfigurationFile, api: _LLM_Menu_ApiEntriesPath(), bundle: { kind: "txm" }, port: Map("txm", 1),
		receipt: { kind: "receipt" }, raised: 0, result: "none" }
	Rows := Run.rows
	Acquired := _TXM_Transition("bundle_acquired")
	Acquired["bundle"] := Run.bundle
	Run.owner := _TXM_SourceOwner(Rows, Options)
	Retained := Options.Get("retained", false)
	Callee(Name, Default) => _TXM_Spy(Rows, Name, Options.Get(Name, Default))
	Argument(Name, Default) => Options.Has("arg." . Name) ? Options["arg." . Name] : Default
	; A timer of another test would be heard here as a line or a call of this one.
	TestTimersHold(SetTimer, true)
	try {
		Seams.Logs(Run.lines)
		Seams.Stub(AiOffVariant_ScheduleRefresh, _TXM_Spy([], "refresh"))
		Seams.Stub(_ConfigTransitionRuntimePort, Callee("port", Run.port))
		Seams.Stub(ConfigTransitionAcquireLifecycleBundle, Callee("acquire", Acquired))
		Seams.Stub(ConfigTransitionExpectedOld, Callee("expected-old", _TXM_ApiImages()["config"]))
		Seams.Stub(_ConfigTransitionReadSnapshot, Callee("snapshot", _TXM_ApiSnapshot()))
		Seams.Stub(ConfigTransitionCommitOwned, Callee("commit", _TXM_Transition("committed_new")))
		Seams.Stub(ConfigTransitionRecoverOwned, Callee("recover", _TXM_Transition("recovered_new")))
		Seams.Stub(ConfigTransitionRollbackOwned, Callee("rollback", _TXM_Transition("recovered_old")))
		Seams.Stub(ConfigTransitionRetainBarrier, Callee("retain", 1))
		Seams.Stub(_ConfigWriteTerminalRelease, Callee("release", 1))
		Seams.Stub(LLM_AuxRetirePrefix, Callee("retire", 1))
		if Options.Has("arrange")
			Options["arrange"].Call(Seams, Run)
		try Run.result := LLM_Menu_CommitApiEntriesMutation(
			Argument("context", "the TXM entry"),
			Argument("mutate", Callee("mutate", _LMT_MutateNested)),
			Argument("apply", Callee("apply", 1)), "raw-port", Callee("notify", 1),
			"acquire-fn", "settle-fn",
			Argument("collect", Callee("collect", _LMT_Collect)),
			Argument("build", Callee("build", _TXM_ApiBuilt())),
			Argument("serialize", Callee("serialize", "new-api")), "pause-fn",
			Argument("receipt", Retained ? Run.receipt : 0),
			Argument("owner", Retained ? Run.owner : 0),
			Argument("admission", Retained ? Callee("admission", 1) : 0))
		catch as Err
			Run.raised := Err
		Run.critical := A_IsCritical
		Run.live_features := Features
		Run.live_menu := _LLM_Menu
	} finally {
		Critical("Off")
		Seams.Restore()
		_PathsFile := SavedPaths
		_LLM_Menu_ApiPrivateAuthorityGeneration := SavedGeneration
		_LMT_RestoreFixture(Previous)
		TestTimersHold(SetTimer, false)
	}
	return Run
}

; One API refusal. Steps are the calls after the port and the acquisition.
_TXM_AssertApiRefused(Run, Calls, Detail, Name, Durable := false, Transition := "", Context := "the TXM entry") {
	AssertFalse(Run.raised, Name . ": must not raise")
	AssertEqual(0, Run.result, Name . ": must refuse")
	AssertEqual(Calls, _TXM_Names(Run.rows), Name . ": ordered calls")
	Expected := (Transition == "" ? "" : "LLM.ApiEntries|" . Transition . "`n")
		. "Config|Could not persist " . Context . ": " . Detail . "."
	AssertEqual(Expected, _TXM_Errors(Run.lines), Name . ": reported cause")
	Notice := _TXM_Calls(Run.rows, "notify")
	AssertEqual(1, Notice.Length, Name . ": one notification")
	AssertEqual(t(Durable ? "onboarding.error.write_failed" : "dialog.bulk_toggle.save_failed"),
		Notice[1].args[1], Name . ": announced durability")
	AssertEqual(0, Run.critical, Name . ": Critical must be restored")
}

; tests/unit/settings/engine/io/test_io_coordinator_answers.ahk

; ==============================================================================
; MODULE: What the full-save coordinator answers
; DESCRIPTION:
; Which generation may be abandoned, given back, retried or read as a boot
; intent, what a damaged coordinator answers, and what the retry timer is
; really asked for.
;
; FEATURES & RATIONALE:
; 1. _TICA_Watch() observes or replaces one collaborator for the time of a call,
;    so a case can say who is asked, and in which state, without a second build
;    of the driver.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Body while every call of Fn first goes through Hook(Count, Args*). A Hook
; that answers { answer: value } replaces the call; any other answer lets it run.
; A function with ByRef parameters cannot be watched: a direct call hands the
; watcher their values, not their references.
_TICA_Watch(Fn, Hook, Body) {
	static Native := Func.Prototype.GetOwnPropDesc("Call").Call
	Count := 0
	Watched(Self, Args*) {
		Count += 1
		Verdict := Hook.Call(Count, Args*)
		return Verdict is Object && Verdict.HasOwnProp("answer") ? Verdict.answer : Native(Self, Args*)
	}
	Fn.DefineProp("Call", { Call: Watched })
	try return Body.Call()
	finally Fn.DeleteProp("Call")
}

; Body run by a thread that is already Critical, as a hotkey may be.
_TICA_Critical(Body) {
	Before := Critical("On")
	try {
		Answer := Body.Call()
		AssertTrue(A_IsCritical, "the caller finds its thread as it left it")
		return Answer
	} finally Critical(Before)
}

; Leaves Path with a durable write nobody published, whatever is pending.
_TICA_Debt(Path) {
	Live := { yes: 1 }
	Plan := { updates: [{ Section: "journal_debt_test", Key: "retained", Value: "native" }],
		admission: () => Live.yes, finalize: () => (Live.yes := 0, 1) }
	AssertFalse(ConfigCommitBuilt(Path, "the withdrawn commit", () => Plan, 0, (*) => 1))
	AssertTrue(_ConfigPublicationHasRecoveryDebt(Path))
}

_TICA_Case(Name, Body) => Test("io coordinator: " . Name, _TIOQ_With.Bind(Body))
_TICA_DebtCase(Name, Body) => Test("io coordinator: " . Name, _CFGFS_DurableDebtFixture.Bind(Body))





; =========================================
; =========================================
; ======= 2/ A session's first save =======
; =========================================
; =========================================

_TICA_SessionStart() {
	for Name in ["requested_generation", "committed_generation", "settled_generation",
			"terminal_required_generation", "reported_failure_generation"]
		AssertEqual(0, _TIOI_BootState.%Name%, Name)
	AssertEqual("", _TIOI_BootState.bound_path)
	AssertEqual("", _TIOI_BootState.bound_path_key)
}
Test("io coordinator: a session starts with nothing owed", _TICA_SessionStart)

; Callers outside this module compare with the names and pass the delays to
; SetTimer, where a positive one would repeat for ever.
_TICA_Vocabulary() {
	AssertEqual("0,1,2", CONFIG_SAVE_FAILED . "," . CONFIG_SAVE_OK . "," . CONFIG_SAVE_DEFERRED)
	AssertEqual("0,1,2", CONFIG_SAVE_RESOLVE_BLOCKED . "," . CONFIG_SAVE_RESOLVE_RELOAD . ","
		. CONFIG_SAVE_RESOLVE_DEFERRED)
	AssertEqual("-100,-1000,-500", CONFIG_FULL_SAVE_RETRY_DELAY_MS . ","
		. CONFIG_FULL_SAVE_FAILURE_RETRY_DELAY_MS . "," . CONFIG_FULL_SAVE_BOOT_DELAY_MS)
}
Test("io coordinator: outcomes and one-shot delays keep their values", _TICA_Vocabulary)

_TICA_BareRequest(State) {
	global ConfigurationFile
	Saved := ConfigurationFile
	try {
		ConfigurationFile := TestLongTemp() . "\io_coordinator_bare.toml"
		AssertEqual(1, _ConfigFullSaveRequest())
		AssertEqual(1, State.terminal_required_generation, "a request nobody qualified must reach disk")
		AssertTrue(_ConfigQueueFullSave(-100, _TIOQ_Timer))
		AssertEqual(2, State.terminal_required_generation, "and so must a queued one")
		State.reload_required := true
		AssertEqual(0, _ConfigQueueFullSave(-100, _TIOQ_Timer), "a sealed queue takes nothing")
		AssertEqual(1, _TIOQ_Arms.Length, "nor does it wake for it")
	} finally ConfigurationFile := Saved
}
_TICA_Case("a request is mandatory unless its caller says otherwise", _TICA_BareRequest)

_TICA_NoPath(State) {
	Log := _TIFW_Logged(() => AssertEqual(0, _ConfigFullSaveRequest(true, "")))
	AssertContains(Log, "Refusing a full-save request without a concrete configuration path.")
}
_TICA_Case("a request without a path says so in the log", _TICA_NoPath)

_TICA_Refusal(State) {
	_RCA_Refuses(() => _ConfigFullSaveCoordinator({}),
		"Full-save replacement requires the original native data fields")
}
_TICA_Case("a foreign state is refused by name", _TICA_Refusal)





; ==================================
; ==================================
; ======= 3/ Damaged records =======
; ==================================
; ==================================

; No counter of a damaged state is worth reading: every question gets its
; closed answer, and nothing is armed for it.
_TICA_Damaged(State) {
	_TIOQ_Request()
	State.reload_required := 5
	AssertEqual(0, _TIOQ_Request("one"), "no new request")
	AssertEqual("", _ConfigFullSaveBoundPath())
	AssertEqual(0, _ConfigFullSaveCapture())
	AssertEqual(0, _ConfigFullSaveTimerStarted())
	AssertEqual(0, _ConfigArmFullSaveRetry(-100, _TIOQ_Timer))
	AssertEqual(0, _TIOQ_Arms.Length)
	AssertTrue(_ConfigFullSaveHasPending(), "nothing proves that no save is owed")
	State.reload_required := false
}
_TICA_Case("a damaged state answers nothing it cannot prove", _TICA_Damaged)

; A request reads the state twice: between the two, another thread may have
; damaged it, replaced it, or moved the configuration.
_TICA_RequestMeets(Event, Required, Expected) {
	global ConfigurationFile
	Saved := ConfigurationFile
	try {
		ConfigurationFile := TestLongTemp() . "\io_coordinator_race.toml"
		return _TICA_Watch(_ConfigFullSaveCoordinatorDataAdmitted,
			(Count, *) => Count == 2 ? Event.Call() : "",
			() => AssertEqual(Expected, _ConfigFullSaveRequest(Required), "required=" . Required))
	} finally ConfigurationFile := Saved
}
_TICA_RequestRaces(State) {
	global ConfigurationFile
	Move() {
		ConfigurationFile := TestLongTemp() . "\io_coordinator_moved.toml"
	}
	Forget() {
		ConfigurationFile := unset
	}
	Damage() {
		State.reload_required := 5
	}
	_TICA_RequestMeets(Damage, true, 0)
	State.reload_required := false
	_TICA_RequestMeets(() => _ConfigFullSaveCoordinator(_TIOQ_Fresh()), true, 0)
	AssertEqual(0, _ConfigFullSaveCoordinator().requested_generation)
	_ConfigFullSaveCoordinator(State)
	_TICA_RequestMeets(Move, false, 0)
	_TICA_RequestMeets(Forget, false, 0)
	AssertEqual(0, State.requested_generation, "no refused request counts")
	_TICA_RequestMeets(Move, true, 1)
}
_TICA_Case("a request overtaken while it is recorded is refused", _TICA_RequestRaces)

_TICA_NoBinding(State) {
	AssertFalse(_ConfigFullSavePathMatches(""), "an unbound queue belongs to no file, not to the unnamed one")
	_TIOQ_Request()
	AssertTrue(_ConfigFullSaveAcknowledge(1))
	AssertEqual("", State.bound_path_key, "a settled queue forgets its file")
}
_TICA_Case("a queue without a file matches none", _TICA_NoBinding)





; =======================================
; =======================================
; ======= 4/ Settling and undoing =======
; =======================================
; =======================================

_TICA_NeverBackwards(State) {
	_TIOQ_Request(), _TIOQ_Request(), _TIOQ_Request()
	AssertTrue(_ConfigFullSaveAcknowledge(2))
	AssertTrue(_ConfigFullSaveAcknowledge(1))
	AssertEqual(2, State.committed_generation, "an older proof does not lower the committed one")
	AssertTrue(_ConfigFullSaveAbandonThrough(1))
	AssertEqual(2, State.settled_generation, "nor does an older abandonment")
}
_TICA_Case("settled work never becomes pending again by an older answer", _TICA_NeverBackwards)

_TICA_RejectDisarms(State) {
	_TIOQ_Request()
	State.timer_armed := true
	AssertTrue(_ConfigFullSaveRejectExact(1))
	AssertEqual(0, State.timer_armed, "a wake-up of the rejected save counts for nothing")
	State.timer_armed := true
	AssertTrue(_ConfigFullSaveResumeRejected(1, _TIOQ_Timer))
	AssertEqual(1, _TIOQ_Arms.Length, "the save given back gets its own wake-up")
}
_TICA_Case("a rejected save loses its wake-up and gets one back", _TICA_RejectDisarms)

; Only the newest request, rejected and never written, can be given back.
_TICA_ResumeRows(State) {
	for Row in [["not sealed", 1, 1, 1, 0, 0], ["a newer request", 1, 2, 1, 0, 1],
			["not settled", 2, 2, 1, 0, 1], ["written", 1, 1, 1, 1, 1], ["no request", 0, 0, 0, -1, 1]] {
		State.requested_generation := Row[3], State.settled_generation := Row[4]
		State.committed_generation := Row[5], State.reload_required := Row[6]
		AssertEqual(0, _ConfigFullSaveResumeRejected(Row[2], _TIOQ_Timer), Row[1])
		AssertEqual(Row[4], State.settled_generation, Row[1])
	}
	AssertEqual(0, _TIOQ_Arms.Length)
	State.committed_generation := 0
}
_TICA_Case("only the exact rejected request is given back", _TICA_ResumeRows)





; ===============================
; ===============================
; ======= 5/ Boot intents =======
; ===============================
; ===============================

_TICA_IntentQuestions(State) {
	global ConfigurationFile
	Saved := ConfigurationFile
	try {
		ConfigurationFile := TestLongTemp() . "\io_coordinator_intent.toml"
		AssertEqual(1, _ConfigFullSaveRequest(true))
		Intent := _ConfigFullSaveRequest(false, 1, State, 3)
		AssertEqual(0, Intent.optional)
		AssertEqual(0, Intent.admitted)
		AssertEqual(0, Intent.present, "no boot image, no file seen")
		AssertEqual("", Intent.source, "no boot image, no bytes")
		AssertEqual(0, _ConfigFullSaveRequest(false, "1", State, 3), "a generation is a number")
		AssertEqual(0, _ConfigFullSaveRequest(false, , State, 3), "and must be named")
		AssertEqual(0, _ConfigFullSaveRequest(false, 1, State, 4), "a mandatory save is not abandoned")
		AssertTrue(_ConfigFullSaveHasPending())
		_ConfigFullSaveCoordinator(_TIOQ_Fresh())
		AssertEqual(0, _ConfigFullSaveRequest(false, 1, State, 3), "a replaced coordinator has no authority left")
	} finally ConfigurationFile := Saved
}
_TICA_Case("a boot intent answers only for the current exact request", _TICA_IntentQuestions)

_TICA_IntentRetired(State) {
	global ConfigurationFile
	Saved := ConfigurationFile
	try {
		ConfigurationFile := TestLongTemp() . "\io_coordinator_retire.toml"
		AssertEqual(1, _ConfigFullSaveRequest(false))
		AssertEqual(0, _ConfigFullSaveRequest(true, , State, true), "a pending intent is not retired")
		AssertEqual(1, _ConfigFullSaveRequest(false, 1, State, 4))
		AssertEqual(0, _ConfigFullSaveRequest(true, , State, true), "an abandoned intent is already gone")
		AssertEqual(2, _ConfigFullSaveRequest(true))
		State.settled_generation := 2
		AssertEqual(1, _ConfigFullSaveRequest(true, , State, true))
		AssertEqual(0, _ConfigFullSaveRequest(true, , State, true), "a settled intent is retired once")
	} finally ConfigurationFile := Saved
}
_TICA_Case("an intent is retired once it is settled", _TICA_IntentRetired)

; Which accepted requests a retained durable write still concerns.
_TICA_IntentWithDebt(Path) {
	Optional := _ConfigFullSaveCoordinator(_TIOQ_Fresh())
	AssertEqual(1, _ConfigFullSaveRequest(false, Path))
	_TICA_Debt(Path)
	AssertEqual(0, _ConfigFullSaveRequest(true, , 0), "a boot-optional save owes nothing")
	AssertEqual(0, _ConfigFullSaveRequest(true, , Optional))
	State := _ConfigFullSaveCoordinator(_TIOQ_Fresh())
	AssertEqual(1, _ConfigFullSaveRequest(true, Path))
	AssertEqual(1, _ConfigFullSaveRequest(true, , 0), "the session's first mandatory save does")
	AssertEqual(1, _ConfigFullSaveRequest(true, , State))
	AssertEqual(0, _ConfigFullSaveRequest(true, , 1), "another number names no request")
	AssertEqual(0, _ConfigFullSaveRejectExact(1), "a retained write keeps its request from the disk's authority")
	AssertTrue(_ConfigFullSaveHasPending())
}
_TICA_DebtCase("only a mandatory request owes the retained write", _TICA_IntentWithDebt)





; ==================================
; ==================================
; ======= 6/ Boot-read image =======
; ==================================
; ==================================

_TICA_BootImage(Path) {
	global _BootConfigSnapshot
	Held := IsSet(_BootConfigSnapshot) ? _BootConfigSnapshot : unset
	try _TICA_BootImageRows(Path)
	finally _BootConfigSnapshot := IsSet(Held) ? Held : unset
}
_TICA_BootImageRows(Path) {
	global _BootConfigSnapshot
	Reads := [], Read := () => _ConfigFullSaveCaptureOptionalBootSource(Path)
	Count(*) {
		Reads.Push(A_IsCritical)
	}
	_BootConfigSnapshot := unset
	AssertEqual(0, _TICA_Watch(ConfigTomlReadSnapshot, Count, Read), "nothing was booted")
	_BootConfigSnapshot := 0
	AssertEqual(0, _TICA_Watch(ConfigTomlReadSnapshot, Count, Read))
	AssertEqual(0, Reads.Length, "and the file is not read for it")
	ParseConfigTomlFile(Path)
	_BootConfigSnapshot := ConfigTomlReadSnapshot(Path)
	Image := _TICA_Critical(() => _TICA_Watch(ConfigTomlReadSnapshot, Count, Read))
	AssertEqual(FSReadUtf8Exact(Path), Image.source)
	AssertTrue(Image.present)
	AssertEqual(1, Reads.Length)
	AssertEqual(0, Reads[1], "a read never freezes the input thread")
	_BootConfigSnapshot := { Source: "", Present: true }
	AssertEqual(0, Read(), "the image of another boot has no authority")
	AssertEqual(0, _TICA_Watch(ConfigTomlReadSnapshot, (*) => _TIOC_Raise("unreadable"), Read),
		"nor has a file that cannot be read")
}
_TICA_DebtCase("a boot image is trusted only while it is the current one", _TICA_BootImage)





; ==============================
; ==============================
; ======= 7/ Retry timer =======
; ==============================
; ==============================

_TICA_RealTimer(State) {
	_TIOQ_Request()
	Asked := []
	Armed := _TICA_Watch(SetTimer, (Count, Args*) => (Asked.Push(Args), { answer: "" }),
		() => _ConfigArmFullSaveRetry(250))
	AssertEqual(1, Armed)
	AssertEqual(1, Asked.Length, "without another timer, the driver's own is armed")
	AssertEqual(_SaveFullConfigDeferred, Asked[1][1])
	AssertEqual(-250, Asked[1][2], "once")
}
_TICA_Case("a retry arms a one-shot timer of the driver", _TICA_RealTimer)

_TICA_TimerFailures(State) {
	_TIOQ_Request()
	Log := _TIFW_Logged(() => AssertEqual(0, _ConfigArmFullSaveRetry(0, _TIOQ_Timer)))
	AssertContains(Log, "Could not arm the pending full-save retry: A full-save retry delay cannot be zero..")
	Log := _TIFW_Logged(() => AssertEqual(0, _ConfigArmFullSaveRetry(-100, _TIOQ_ThrowingTimer)))
	AssertContains(Log, "Could not arm the pending full-save retry: no timer left.")
}
_TICA_Case("a retry that cannot be armed says why", _TICA_TimerFailures)

; Arming, draining and telling the user can all wait for another thread.
_TICA_NeverFreezes(State) {
	Seen := Map()
	Note(Name, Answer) => (*) => (Seen[Name] := A_IsCritical, Answer)
	_TIOQ_Request()
	AssertEqual(1, _TICA_Critical(() => _ConfigArmFullSaveRetry(-100, Note("timer", ""))))
	AssertEqual(0, _TICA_Critical(() => _ConfigReportDeferredFullSaveFailure(Note("notice", ""))))
	AssertEqual(CONFIG_SAVE_DEFERRED, _TICA_Critical(() => _TICA_Watch(_ConfigDrainFullSave,
		Note("drain", { answer: CONFIG_SAVE_DEFERRED }), _SaveFullConfigDeferred)))
	for Name in ["timer", "notice", "drain"]
		AssertEqual(0, Seen[Name], Name)
}
_TICA_Case("a hotkey that asks for a save never freezes it", _TICA_NeverFreezes)

; The wake-up is spent when it fires: a save refused before its writer arms
; another one, and says so once.
_TICA_RefusedDrain(State) {
	global _ConfigBootReadFailed
	Runtime := _CFGFS_CaptureRuntime(), Notices := []
	Path := TestLongTemp() . "\io_coordinator_drain_" . A_TickCount . ".toml"
	try {
		_CFGFS_Prepare(Path)
		_ConfigBootReadFailed := true
		_ConfigFullSaveCoordinator(State)
		AssertEqual(1, _ConfigFullSaveRequest(true, Path))
		State.timer_armed := true
		AssertEqual(CONFIG_SAVE_FAILED,
			_SaveFullConfigDeferred(0, _TIOQ_Timer, (Message, *) => Notices.Push(Message)))
		AssertEqual(1, _TIOQ_Arms.Length)
		AssertEqual(-1000, _TIOQ_Arms[1])
		AssertEqual(1, Notices.Length)
		AssertTrue(_ConfigFullSaveHasPending())
	} finally {
		_ConfigFullSaveCoordinator(State)
		_CFGFS_RestoreRuntime(Runtime)
	}
}
_TICA_Case("a refused wake-up arms the next one", _TICA_RefusedDrain)

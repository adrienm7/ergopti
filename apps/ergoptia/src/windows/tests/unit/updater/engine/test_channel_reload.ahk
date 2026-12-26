; tests/unit/updater/engine/test_channel_reload.ahk

; ==============================================================================
; MODULE: Channel Restart Tests
; DESCRIPTION:
; A change of channel restarts the program once every running request is over.
; Here is that wait and its three ends: the restart, the time that runs out and
; the restart that is refused, each told once.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\fresh_requests.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\channel_change.ahk

; One planned restart with everything it calls recorded.
class _UpdRst_Restart {
	Timers := [], Reloads := [], Failures := [], Recoveries := []
	Schedule := 1, Reload := 1, Recovery := 1
	Notices := UpdaterNotices()

	; Plans it; the arguments replace the start time and the allowed wait.
	Begin(Scene, StartTick := unset, TimeoutMs := unset) {
		this.Boundary := _Updater_BeginAsyncAdmissionBoundary("channel switch")
		Scene.Holding := 1
		return this.State := _Updater_BeginDeferredChannelReload(this.Boundary,
			(Bundle, Refused) => (this.Reloads.Push({Bundle: Bundle, Refused: Refused}), Scene._Note("reload"),
				_UpdRst_Answer(this.Reload)),
			(Continuation, Delay) => (this.Timers.Push({Continuation: Continuation, Delay: Delay}), _UpdRst_Answer(this.Schedule)),
			(Message, Err) => (this.Failures.Push({Message: Message, Err: Err}), 1),
			(Message, Err, Schedule, Start, Owner) => (this.Recoveries.Push({Message: Message, Err: Err, Schedule: Schedule,
				Start: Start, Owner: Owner}), Scene._Note("recover"), _UpdRst_Answer(this.Recovery)),
			StartTick?, TimeoutMs?, this.Notices, Scene.Bundle)
	}
}

_UpdRst_Answer(Answer) {
	if Answer is Error
		throw Answer
	return Answer
}

; Runs Body(Scene, Restart) with a planned restart and nothing real behind it.
_UpdRst_With(Body) {
	Scene := UpdaterChannelScene()
	UpdaterRequests_Fresh(() => Scene.Play(() => Body.Call(Scene, _UpdRst_Restart())))
}





; ===========================
; ===========================
; ======= 1/ The plan =======
; ===========================
; ===========================

_UpdRst_Plan(Scene, Restart) {
	global UPDATER_CHANNEL_RELOAD_QUIESCE_TIMEOUT_MS
	Before := A_TickCount
	State := 0
	AssertEqual("", UpdaterLog_Of(() => State := Restart.Begin(Scene)))
	AssertEqual(1, State.ArmEpoch)
	AssertTrue(State.Scheduled)
	AssertTrue(State.StartTick >= Before && State.StartTick <= A_TickCount)
	AssertEqual(UPDATER_CHANNEL_RELOAD_QUIESCE_TIMEOUT_MS, State.TimeoutMs)
	AssertEqual(25, Restart.Timers[1].Delay)
	AssertTrue(Scene.Retained, "the plan holds the configuration files")
	AssertTrue(_Updater_ChannelReloadTransitionActive())
	AssertFalse(_Updater_ArmDeferredChannelReload(State), "it is planned once")
	AssertFalse(_Updater_ArmDeferredChannelReload({Scheduled: false}))
	AssertFalse(_Updater_ScheduleDeferredChannelReloadIfReady())
	AssertFalse(_Updater_RetireDeferredChannelReload({}), "another plan is not this one")
	AssertEqual(0, _Updater_BeginDeferredChannelReload(Restart.Boundary, , , , , , , , Scene.Bundle), "one plan at a time")
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(_Updater_RetireDeferredChannelReload(State))))
	AssertFalse(_Updater_RetireDeferredChannelReload(State))
	AssertFalse(_Updater_ArmDeferredChannelReload(State), "a plan given up is not planned again")
	for Stranger in [0, {}]
		AssertEqual(0, _Updater_BeginDeferredChannelReload(Stranger, , , , , , , , Scene.Bundle), "without its turn")
	for Wait in [0, -1, "5", 1.5]
		AssertEqual("Channel Reload timeout must be a positive integer", _UpdRst_WaitRefusal(Restart.Boundary, Wait, Scene.Bundle))
	Scene.Retain := 0
	AssertEqual(0, _Updater_BeginDeferredChannelReload(Restart.Boundary, , , , , , 1, , Scene.Bundle),
		"without the configuration files")
	AssertFalse(_Updater_ChannelReloadTransitionActive())
	AssertEqual(1, Restart.Timers.Length)
}
Test("Channel restart: it is planned once by the change that asked for it (channel-restart)",
	() => _UpdRst_With(_UpdRst_Plan))

; Why a plan with this allowed wait is refused.
_UpdRst_WaitRefusal(Boundary, Wait, Bundle) {
	try _Updater_BeginDeferredChannelReload(Boundary, , , , , , Wait, , Bundle)
	catch ValueError as Refusal
		return Refusal.Message
	return ""
}

_UpdRst_Defaults(Scene, Restart) {
	Timers := [], Reloads := []
	Body() {
		Boundary := _Updater_BeginAsyncAdmissionBoundary("channel switch")
		State := _Updater_BeginDeferredChannelReload(Boundary, , , , , , , , Scene.Bundle)
		AssertTrue(IsObject(State))
		AssertEqual(-25, Timers[1][2], "a timer that runs once")
		AssertTrue(Timers[1][1].Call())
		AssertEqual(0, Reloads[1][1])
		AssertEqual(ObjPtr(Scene.Bundle), ObjPtr(Reloads[1][2]), "the restart takes the configuration files with it")
		AssertTrue(HasMethod(Reloads[1][3], "Call"))
		AssertTrue(_Updater_DefaultChannelRecoverySchedule(Body, 7))
		AssertEqual(-7, Timers[2][2])
		AssertEqual(ObjPtr(Body), ObjPtr(Timers[2][1]))
	}
	UpdaterDouble_During([SetTimer, (Arguments*) => Timers.Push(Arguments),
		ReloadPreservingSuspend, (Arguments*) => (Reloads.Push(Arguments), 1)], Body)
}
Test("Channel restart: it restarts the program with its pause kept (channel-restart)",
	() => _UpdRst_With(_UpdRst_Defaults))





; ===========================
; ===========================
; ======= 2/ The wait =======
; ===========================
; ===========================

_UpdRst_Wait(Scene, Restart) {
	global _UpdaterActiveSendLeaseCount
	State := Restart.Begin(Scene, 1000, 40)
	_UpdaterActiveSendLeaseCount := 1
	Run(Epoch, Now) => _Updater_RunDeferredChannelReload(State, Epoch, Now)
	AssertFalse(Run(2, 1000), "a timer of another plan")
	AssertEqual("", UpdaterLog_Of(() => AssertFalse(Run(1, 1039))))
	AssertEqual(2, Restart.Timers.Length, "it waits a little more")
	AssertEqual(0, Restart.Failures.Length)
	AssertFalse(Run(1, 1039), "the timer that ran is over")
	AssertEqual("[ERROR] [Updater] Deferred channel Reload failed: channel reload quiescence timed out.`n"
		. "[ERROR] [Updater] The persisted update channel could not be applied safely.`n",
		UpdaterLog_Of(() => AssertFalse(Run(2, 1041))))
	AssertEqual(1, Restart.Failures.Length)
	AssertEqual("channel reload quiescence timed out", Restart.Failures[1].Message)
	AssertEqual(0, Restart.Failures[1].Err)
	AssertEqual("error|" . t("updater.title_update") . "|" . t("updater.channel_transition_failed"), Restart.Notices.Seen[1])
	AssertEqual(1, Restart.Recoveries.Length)
	AssertEqual("channel reload quiescence timed out", Restart.Recoveries[1].Message)
	AssertEqual("Channel recovery", Restart.Recoveries[1].Owner.Action)
	AssertTrue(State.RecoveryOwned)
	AssertFalse(_Updater_ChannelReloadTransitionActive())
	AssertFalse(_Updater_AsyncAdmissionBoundaryActive())
	AssertEqual(0, Restart.Reloads.Length)
	AssertEqual("recover, release", Scene.Done)
	AssertEqual("", UpdaterLog_Of(() => _Updater_FailDeferredChannelReload(State, "again")), "a failure is told once")
	AssertEqual(1, Restart.Failures.Length)
}
Test("Channel restart: requests that never end give the restart up (channel-restart)",
	() => _UpdRst_With(_UpdRst_Wait))

; The end of the last request plans the restart that had to wait.
_UpdRst_Woken(Scene, Restart) {
	global _UpdaterAsyncRequests
	State := Restart.Begin(Scene)
	Wake(Fn, Label) {
		State.Scheduled := false
		Count := Restart.Timers.Length
		Fn.Call()
		AssertEqual(Count + 1, Restart.Timers.Length, Label)
		AssertTrue(State.Scheduled, Label)
	}
	Wake(() => AssertTrue(_Updater_ScheduleDeferredChannelReloadIfReady()), "when asked")
	Wake(() => _Updater_EndAsyncTerminalRecord(Map("terminal_claimed", true)), "after an answer")
	Wake(_Updater_EndAsyncTerminalDelivery, "after an answer without a request")
	Record := Map("send_leased", true, "cancel_terminal", 0)
	Wake(() => _Updater_ReleaseAsyncSendLease({Record: Record}), "after a use of the transport")
	State.Scheduled := false
	_Updater_EndAsyncTerminalRecord(Map("terminal_claimed", false))
	AssertFalse(State.Scheduled, "nothing ended")
	State.Scheduled := true
	; A request that starts the moment the wait ends takes the plan with it.
	Leaving := Map()
	Leaving.DefineProp("Count", {Get: (*) => (_Updater_RetireDeferredChannelReload(State), 0)})
	_UpdaterAsyncRequests := Leaving
	AssertFalse(_Updater_RunDeferredChannelReload(State))
	AssertEqual(0, Restart.Reloads.Length)
	_UpdaterAsyncRequests := Map()
}
Test("Channel restart: the end of the last request wakes it (channel-restart)",
	() => _UpdRst_With(_UpdRst_Woken))





; ==============================
; ==============================
; ======= 3/ The restart =======
; ==============================
; ==============================

_UpdRst_Restarts(Scene, Restart) {
	State := Restart.Begin(Scene)
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(Restart.Timers[1].Continuation.Call())))
	AssertEqual(ObjPtr(Scene.Bundle), ObjPtr(Restart.Reloads[1].Bundle))
	AssertFalse(_Updater_AsyncAdmissionBoundaryActive())
	AssertFalse(_Updater_ChannelReloadTransitionActive())
	AssertEqual("reload", Scene.Done, "the files stay held until the program ends")
	AssertFalse(Restart.Timers[1].Continuation.Call())
	Text := UpdaterLog_Of(() => Restart.Reloads[1].Refused.Call("a window is open"))
	AssertContains(Text, "[ERROR] [Updater] Deferred channel Reload failed: Reload was refused after launch: a window is open.`n")
	AssertEqual("Reload was refused after launch: a window is open", Restart.Failures[1].Message)
	AssertEqual("reload, recover, release", Scene.Done)
}
Test("Channel restart: it takes the files with it and gives them back when refused (channel-restart)",
	() => _UpdRst_With(_UpdRst_Restarts))

_UpdRst_LostTurn(Scene, Restart) {
	State := Restart.Begin(Scene)
	_Updater_EndAsyncAdmissionBoundary(Restart.Boundary)
	AssertEqual("[ERROR] [Updater] Launched channel Reload did not release its exact admission boundary.`n",
		UpdaterLog_Of(() => AssertFalse(Restart.Timers[1].Continuation.Call())))
	AssertEqual(1, Restart.Reloads.Length)
	AssertEqual(0, State.BoundaryOwner, "a refusal later asks for a new turn")
}
Test("Channel restart: a turn that was lost is told in the log (channel-restart)",
	() => _UpdRst_With(_UpdRst_LostTurn))

; Runs one failing restart and returns its log.
_UpdRst_Fails(Set) {
	Log := ""
	Body(Scene, Restart) {
		Set.Call(Restart, Scene)
		Log := UpdaterLog_Of(() => (Restart.Begin(Scene), Restart.State ? Restart.Timers[1].Continuation.Call() : 0))
		AssertFalse(_Updater_ChannelReloadTransitionActive())
		AssertFalse(_Updater_AsyncAdmissionBoundaryActive())
		AssertEqual(1, Restart.Failures.Length)
		AssertEqual(1, Restart.Recoveries.Length)
		Log .= "|" . Restart.Failures[1].Message . "|" . (Restart.Failures[1].Err is Error ? Restart.Failures[1].Err.Message : "")
	}
	_UpdRst_With(Body)
	return Log
}

_UpdRst_Failures() {
	Failed(Detail) => "[ERROR] [Updater] Deferred channel Reload failed: " . Detail . ".`n"
		. "[ERROR] [Updater] The persisted update channel could not be applied safely.`n"
	AssertEqual(Failed("Reload returned false") . "|Reload returned false|",
		_UpdRst_Fails((Restart, *) => Restart.Reload := 0))
	AssertEqual(Failed("no program") . "|Reload raised an exception|no program",
		_UpdRst_Fails((Restart, *) => Restart.Reload := Error("no program")))
	AssertEqual(Failed("channel Reload continuation could not be scheduled")
		. "|channel Reload continuation could not be scheduled|", _UpdRst_Fails((Restart, *) => Restart.Schedule := 0))
	AssertEqual(Failed("no timer") . "|channel Reload continuation could not be scheduled|no timer",
		_UpdRst_Fails((Restart, *) => Restart.Schedule := Error("no timer")))
	Text := _UpdRst_Fails((Restart, *) => (Restart.Reload := 0, Restart.Recovery := 0))
	AssertContains(Text, "[ERROR] [Updater] Channel recovery callback did not complete successfully.`n"
		. "[ERROR] [Updater] Deferred channel Reload recovery did not complete successfully.`n")
	Text := _UpdRst_Fails((Restart, *) => (Restart.Reload := 0, Restart.Recovery := Error("worse")))
	AssertContains(Text, "[ERROR] [Updater] Channel recovery callback threw: worse.`n")
	Silent(Scene, Restart) {
		State := Restart.Begin(Scene)
		State.FailureFn := 0
		AssertEqual("", StrReplace(UpdaterLog_Of(() => _Updater_FailDeferredChannelReload(State, "x")), Failed("x")))
		State.FailureDelivered := false
		Broken(*) {
			throw Error("no reader")
		}
		State.FailureFn := Broken
		AssertContains(UpdaterLog_Of(() => _Updater_FailDeferredChannelReload(State, "x")),
			"[ERROR] [Updater] Deferred channel Reload failure callback threw: no reader.`n")
		AssertFalse(State.RecoveryOwned, "the turn was already given back")
	}
	_UpdRst_With(Silent)
}
Test("Channel restart: a restart that fails is told once and recovered (channel-restart)", _UpdRst_Failures)

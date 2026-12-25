; tests/unit/updater/engine/test_channel_recovery.ahk

; ==============================================================================
; MODULE: Channel Change Recovery Tests
; DESCRIPTION:
; After a change of channel that failed, the program must go on as before: the
; automatic checks run again, the menu is drawn, the configuration files are free
; and another action may start. Each thing that does not follow is logged.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\fresh_requests.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\channel_change.ahk

; Runs Body(Scene) with nothing real behind it.
_UpdRcv_With(Body) {
	Scene := UpdaterChannelScene()
	UpdaterRequests_Fresh(() => Scene.Play(() => Body.Call(Scene)))
}





; =============================
; =============================
; ======= 1/ Whose turn =======
; =============================
; =============================

_UpdRcv_Turn(Scene) {
	Seen := []
	Recover(Arguments*) {
		Seen.Push(Arguments)
		AssertTrue(_Updater_AsyncActionLeaseOwned(Arguments[5]))
		AssertTrue(Scene.Retained || !Scene.Holding)
		return 1
	}
	Failure := Error("why")
	Result := "unset"
	Invoke(Boundary, Bundle, Fn := Recover) => UpdaterLog_Of(
		() => Result := _Updater_InvokeChannelRecovery(Fn, "message", Failure, Boundary, Bundle))
	Scene.Holding := 1
	AssertEqual("", Invoke(_Updater_BeginAsyncAdmissionBoundary("channel switch"), Scene.Bundle))
	AssertTrue(Result)
	AssertEqual("message", Seen[1][1])
	AssertEqual(ObjPtr(Failure), ObjPtr(Seen[1][2]))
	AssertEqual(0, Seen[1][3])
	AssertEqual(0, Seen[1][4])
	AssertEqual("Channel recovery", Seen[1][5].Action)
	AssertFalse(_Updater_AsyncActionLeaseOwned(Seen[1][5]), "its turn ends with it")
	AssertFalse(_Updater_AsyncAdmissionBoundaryActive())
	AssertEqual("release", Scene.Done)
	AssertEqual("", Invoke(0, 0), "a restart refused later has no turn and no files left")
	AssertTrue(Result)
	NoTurn := "[ERROR] [Updater] Channel recovery could not acquire exact action ownership.`n"
	Scene.Holding := 1
	AssertEqual(NoTurn, Invoke({}, Scene.Bundle))
	AssertFalse(Result)
	AssertEqual("release, release", Scene.Done)
	AssertEqual(NoTurn, Invoke({}, 0))
	Scene.Holding := 1, Scene.Retain := 0
	Boundary := _Updater_BeginAsyncAdmissionBoundary("channel switch")
	AssertEqual("[ERROR] [Updater] Channel recovery could not retain the exact configuration bundle.`n",
		Invoke(Boundary, Scene.Bundle))
	AssertFalse(Result)
	AssertEqual("release, release, release", Scene.Done)
	AssertTrue(IsObject(_Updater_BeginAsyncAdmissionBoundary("channel switch")), "the next action may start")
	AssertEqual(2, Seen.Length)
}
Test("Channel recovery: it takes over the turn and the files of the change (channel-recovery)",
	() => _UpdRcv_With(_UpdRcv_Turn))

; A recovery that says it goes on keeps its turn and the files.
_UpdRcv_Kept(Scene) {
	Owner := 0
	Later(Message, Err, Schedule, Start, Lease) {
		Lease.RecoveryRetained := true
		Owner := Lease
		return 1
	}
	Scene.Holding := 1
	AssertTrue(_Updater_InvokeChannelRecovery(Later, "x", 0, 0, Scene.Bundle))
	AssertTrue(_Updater_AsyncActionLeaseOwned(Owner))
	AssertEqual("", Scene.Done)
	_Updater_ReleaseAsyncActionLease(Owner)
	Finished := (Message, Err, Schedule, Start, Lease) => (Lease.RecoveryRetained := false, Owner := Lease, 1)
	AssertTrue(_Updater_InvokeChannelRecovery(Finished, "x", 0, 0, Scene.Bundle))
	AssertFalse(_Updater_AsyncActionLeaseOwned(Owner))
	AssertEqual("release", Scene.Done)
}
Test("Channel recovery: one that goes on keeps its turn (channel-recovery)",
	() => _UpdRcv_With(_UpdRcv_Kept))





; ================================
; ================================
; ======= 2/ The usual one =======
; ================================
; ================================

_UpdRcv_Usual(Scene) {
	Timers := []
	Result := "unset"
	Recover() => UpdaterLog_Of(() => UpdaterDouble_During([SetTimer, (Arguments*) => Timers.Push(Arguments)],
		() => Result := _Updater_InvokeChannelRecovery(0, "x", 0, 0, Scene.Bundle)))
	Scene.Holding := 1
	AssertEqual("", Recover())
	AssertTrue(Result)
	AssertEqual("start", Scene.Done, "the automatic checks first, the menu a moment later")
	AssertEqual(-1, Timers[1][2])
	AssertEqual(0, _Updater_BeginAsyncAdmissionBoundary("channel switch"), "until then nothing else starts")
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(Timers[1][1].Call())))
	AssertEqual("start, menu, release", Scene.Done)
	AssertFalse(Timers[1][1].Call(), "the menu is drawn once")
	_UpdRcv_DrawnOnce(Scene, Timers, Recover)
	Boundary := _Updater_BeginAsyncAdmissionBoundary("channel switch")
	AssertTrue(IsObject(Boundary))
	_Updater_EndAsyncAdmissionBoundary(Boundary)
	Scene.Menu := 0, Scene.Holding := 1
	Timers.Length := 1, Scene.Done := "start, menu, release"
	Recover()
	Notices := UpdaterNotices()
	AssertEqual("[ERROR] [Updater] The updater menu could not be restored after channel transition.`n",
		UpdaterDouble_During([NotifierSend, Notices], () => UpdaterLog_Of(() => AssertFalse(Timers[2][1].Call()))))
	AssertEqual("error|" . t("updater.title_update") . "|" . t("updater.channel_transition_failed"), Notices.Seen[1])
	AssertEqual("start, menu, release, start, menu, release", Scene.Done)
}
Test("Channel recovery: the checks start again and the menu is drawn (channel-recovery)",
	() => _UpdRcv_With(_UpdRcv_Usual))

; The drawing may let the timer that asked for it run again.
_UpdRcv_DrawnOnce(Scene, Timers, Recover) {
	Drawn := 0
	Scene.Holding := 1
	Recover()
	Draw(*) {
		if ++Drawn == 1
			AssertEqual(false, Timers[2][1].Call(), "a drawing inside a drawing")
		return 1
	}
	AssertTrue(UpdaterDouble_During([RebuildTrayMenu, Draw], () => Timers[2][1].Call()))
	AssertEqual(1, Drawn)
}

_UpdRcv_Failures(Scene) {
	global _UpdaterAsyncActionLeases
	Kept := [], Schedule := 1, Inline := false
	Plan(Continuation, Delay) {
		AssertEqual(1, Delay)
		Kept.Push(Continuation)
		if Schedule is Error
			throw Schedule
		if Inline
			Continuation.Call()
		return Schedule
	}
	Result := "unset"
	Recover(Start := 0, Owner := 0) => UpdaterLog_Of(
		() => Result := _Updater_RecoverCommittedChannelTransition("x", 0, Plan, Start, Owner))
	NotStarted := "[ERROR] [Updater] Channel-transition cadence recovery did not start.`n"
	NotDrawn := "[ERROR] [Updater] Channel-transition menu recovery was not scheduled.`n"
	Scene.Start := 0
	AssertEqual(NotStarted, Recover())
	AssertFalse(Result, "without the checks it is no recovery")
	AssertEqual(1, _UpdaterAsyncActionLeases.Count, "but the menu is still drawn")
	AssertTrue(Kept[1].Call())
	AssertEqual(0, _UpdaterAsyncActionLeases.Count)
	Scene.Start := Error("no clock")
	AssertEqual("[ERROR] [Updater] Could not restore channel-transition cadence: no clock.`n" . NotStarted, Recover())
	AssertFalse(Result)
	Kept[2].Call()
	Scene.Start := 0
	AssertEqual("", Recover(() => 1), "the caller's own start replaces the usual one")
	AssertTrue(Result)
	Kept[3].Call()
	Scene.Start := 1, Schedule := 0
	AssertEqual(NotDrawn, Recover())
	AssertFalse(Result)
	AssertEqual(0, _UpdaterAsyncActionLeases.Count)
	AssertFalse(Kept[4].Call(), "a drawing that was refused is over")
	Schedule := Error("no timer")
	AssertEqual("[ERROR] [Updater] Could not schedule channel-transition menu recovery: no timer.`n" . NotDrawn, Recover())
	Schedule := 0
	Lease := _Updater_AcquireAsyncActionLease("Channel recovery")
	Recover(, Lease)
	AssertTrue(_Updater_AsyncActionLeaseOwned(Lease), "a turn that was lent is left to its owner")
	AssertFalse(Kept[6].Call(), "and a refused drawing does not use it")
	AssertEqual("[WARNING] [Updater] Channel recovery refused while async admission is closed (Channel recovery).`n"
		. "[ERROR] [Updater] Channel-transition recovery could not acquire action admission.`n",
		UpdaterDouble_During([NotifierSend, UpdaterNotices()], () => Recover()))
	AssertFalse(Result)
	_Updater_ReleaseAsyncActionLease(Lease)
	Schedule := 1, Inline := true
	AssertEqual("", Recover())
	AssertTrue(Result, "a drawing done at once is done")
	Scene.Menu := 0
	Text := UpdaterDouble_During([NotifierSend, UpdaterNotices()], () => Recover())
	AssertContains(Text, NotDrawn)
	AssertFalse(Result)
	AssertEqual(0, _UpdaterAsyncActionLeases.Count)
}
Test("Channel recovery: what does not come back is logged (channel-recovery)",
	() => _UpdRcv_With(_UpdRcv_Failures))





; ====================================
; ====================================
; ======= 3/ Before the change =======
; ====================================
; ====================================

_UpdRcv_Before(Scene) {
	Lease := _Updater_AcquireAsyncActionLease("Channel recovery")
	Result := "unset"
	Restore(Start := 0, Owner := Lease) => UpdaterLog_Of(
		() => Result := _Updater_RestorePrecommitCadence("x", 0, 0, Start, Owner))
	AssertEqual("", Restore())
	AssertTrue(Result)
	AssertEqual("start", Scene.Done)
	Scene.Start := 0
	AssertEqual("", Restore())
	AssertFalse(Result)
	Restore(() => 1)
	AssertTrue(Result)
	Scene.Start := Error("no clock")
	AssertEqual("[ERROR] [Updater] Could not restore pre-commit background cadence: no clock.`n", Restore())
	AssertFalse(Result)
	_Updater_ReleaseAsyncActionLease(Lease)
	Scene.Start := 1, Scene.Done := ""
	Restore()
	AssertFalse(Result, "a turn that ended starts nothing")
	AssertEqual("", Scene.Done)
}
Test("Channel recovery: a change that never began only starts the checks again (channel-recovery)",
	() => _UpdRcv_With(_UpdRcv_Before))

_UpdRcv_Files(Scene) {
	Bundle := "unset"
	Acquire() => UpdaterLog_Of(() => Bundle := _Updater_AcquireChannelConfigBundle())
	AssertEqual("", Acquire())
	AssertEqual(ObjPtr(Scene.Bundle), ObjPtr(Bundle))
	Scene.Hold := 0
	AssertEqual("", Acquire())
	AssertEqual(0, Bundle)
	Scene.Hold := Error("a file is locked")
	AssertEqual("[ERROR] [Updater] Could not acquire the channel-transition configuration bundle: a file is locked.`n", Acquire())
	AssertEqual(0, Bundle)
	Scene.Hold := 1, Scene.Retain := 0
	Acquire()
	AssertEqual(0, Bundle)
	AssertEqual("free the files", Scene.Done, "files that cannot be kept are freed at once")
}
Test("Channel recovery: the configuration files are held whole or not at all (channel-recovery)",
	() => _UpdRcv_With(_UpdRcv_Files))

; The real receipt of a held configuration, one step at a time.
_UpdRcv_Receipt() {
	global ConfigurationFile
	Receipt := _Updater_ChannelConfigBundleReceipt
	for Nothing in [0, "", 7]
		AssertFalse(Receipt.Call(Nothing, "register"))
	Bundle := _UpdaterTest_AcquireChannelConfigBundle()
	Saved := ConfigurationFile
	try {
		AssertFalse(Receipt.Call(Bundle), "not known yet")
		AssertFalse(_Updater_ChannelConfigBundleRetained(Bundle))
		ConfigurationFile := A_Temp . "\another_configuration.toml"
		AssertFalse(Receipt.Call(Bundle, "register"), "it holds another file")
		ConfigurationFile := Saved
		AssertEqual("", UpdaterLog_Of(() => AssertTrue(Receipt.Call(Bundle, "register"))))
		AssertTrue(Receipt.Call(Bundle))
		AssertTrue(Receipt.Call(Bundle, "register"))
		AssertFalse(_Updater_ChannelConfigBundleRetained(Bundle))
		AssertFalse(Receipt.Call(Bundle, "retain"), "kept for somebody")
		AssertFalse(_Updater_ChannelConfigBundleRetained(Bundle))
		Owner := {}
		AssertTrue(_Updater_RetainChannelConfigBundle(Bundle, Owner))
		AssertTrue(_Updater_ChannelConfigBundleRetained(Bundle))
		AssertEqual(ObjPtr(Bundle), ObjPtr(Owner.ConfigBundle))
		AssertEqual(false, UpdaterDouble_During([_ConfigWriteLeaseSelectOwner, (Asked, *) => Asked],
			() => Receipt.Call(Bundle.Clone(), "register")), "a copy is not the hold, even for a selector that trusts it")
		AssertTrue(Receipt.Call(Bundle, "register"))
		AssertTrue(_Updater_ChannelConfigBundleRetained(Bundle), "asking again does not forget who keeps it")
		AssertEqual(false, UpdaterDouble_During([_ConfigWriteTerminalRelease, (*) => false],
			() => _Updater_ReleaseChannelConfigBundle(Bundle)))
		AssertTrue(_Updater_ChannelConfigBundleRetained(Bundle), "files that were not freed are still kept")
		AssertTrue(_Updater_ReleaseChannelConfigBundle(Bundle))
		AssertFalse(_Updater_ChannelConfigBundleRetained(Bundle))
		AssertTrue(Receipt.Call(Bundle), "its end is remembered")
		AssertFalse(Receipt.Call(Bundle, "register"))
	} finally {
		ConfigurationFile := Saved
		_ConfigWriteTerminalRelease(Bundle)
	}
}
Test("Channel recovery: a held configuration is kept and freed once (channel-recovery)", _UpdRcv_Receipt)

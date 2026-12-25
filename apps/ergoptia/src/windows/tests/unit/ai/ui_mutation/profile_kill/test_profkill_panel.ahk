; tests/unit/ai/ui_mutation/profile_kill/test_profkill_panel.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: local server panel races
; DESCRIPTION:
; Reentrant changes that arrive during a port call of the local server panel,
; and the Critical interval of its initialization.
; ==============================================================================

#Requires AutoHotkey v2.0






; =================================
; =================================
; ======= 1/ Initialization =======
; =================================
; =================================

_PKP_InitIntervals(World) {
	global _LLM_LocalServerPanel, _LLM_LocalServerPanelInitBusy, _LOGGER_TEST_SINK
	_LLM_LocalServerPanel := 0
	Lines := [], Reentry := []
	_LOGGER_TEST_SINK := Sink
	World.ClearLogs()
	_PNL_UnderCritical(() => LLM_Menu_LocalServersInit(false))
	Started := 0, Finished := 0
	for Line in Lines {
		if InStr(Line[1], "Initializing local server menu ownership")
			Started := Line
		if InStr(Line[1], "Local server menu owner initialized.")
			Finished := Line
	}
	AssertTrue(Started && Finished)
	AssertEqual(0, Started[2], "construction starts outside Critical")
	AssertEqual(0, Finished[2], "and ends outside it")
	AssertTrue(Started[3], "the claim is held during construction")
	AssertEqual(1, Reentry.Length)
	AssertFalse(Reentry[1], "a reentrant initialization is refused")

	Sink(Line) {
		global _LLM_LocalServerPanelInitBusy
		Lines.Push([Line, A_IsCritical, _LLM_LocalServerPanelInitBusy])
		if InStr(Line, "Initializing local server menu ownership") && !Reentry.Length
			Reentry.Push(LLM_Menu_LocalServersInit(false))
	}
}
Test("profkill panel: initialization holds its claim, not Critical, while constructing",
	_PNL_With.Bind(_PKP_InitIntervals))





; ====================================
; ====================================
; ======= 2/ Preparation races =======
; ====================================
; ====================================

_PKP_SuccessorWhileDropping(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	World.Native.ConfigurationGeneration += 1
	Successor := Map("successor", true)
	World.OnTimer := Install
	AssertFalse(Panel._QueuePreparation(), "a successor installed during the drop owns the slot")
	AssertTrue(Panel.Preparation == Successor)
	Panel.Preparation := 0

	Install(Callback, Period) {
		World.OnTimer := 0
		Panel.Preparation := Successor
	}
}
Test("profkill panel: a preparation queued during a drop is not overwritten", _PNL_With.Bind(_PKP_SuccessorWhileDropping))

_PKP_ReleasedDuringRender(World) {
	Panel := World.Panel
	World.Native.Projection["results"]["alpha"] := _PNL_Verdict("needs_key", [])
	Panel._QueuePreparation()
	Record := Panel.Preparation
	World.OnFormat := () => Panel.Preparation := 0
	_PNL_AssertStatusRows(Panel._PrepareRows(Record))
	AssertFalse(Record.Has("owner"))
	AssertFalse(Panel.LastSnapshot is Map, "a released preparation publishes no snapshot")
}
Test("profkill panel: a preparation released during the render publishes nothing",
	_PNL_With.Bind(_PKP_ReleasedDuringRender))

_PKP_TransitionOnRelease(World) {
	global _LifecycleLatestTransition
	Panel := World.Panel
	Panel._QueuePreparation()
	World.OnTimer := Change
	Panel._RepairTick(Panel.Preparation)
	AssertFalse(Panel.PreparedRows is Array, "the fence is read again at the claim")
	AssertEqual(0, World.Builds.Length)

	Change(Callback, Period) {
		global _LifecycleLatestTransition
		if Period == 0
			_LifecycleLatestTransition := {}
	}
}
Test("profkill panel: a transition during the release publishes no prepared rows",
	_PNL_With.Bind(_PKP_TransitionOnRelease))





; ==================================
; ==================================
; ======= 3/ Discovery races =======
; ==================================
; ==================================

_PKP_PriorStaleDuringItsCheck(World) {
	Panel := World.Panel
	Old := _PNL_QueueDiscoveryRecord(World)
	World.Source.CurrentCalls := 0
	World.Source.OnCurrent := Change
	AssertTrue(Panel._QueueDiscovery(World.Source.Receipt), "the outdated record is replaced")
	AssertFalse(Panel.Discovery == Old)
	AssertEqual(101, Panel.Discovery["epoch"])

	Change(Calls) {
		if Calls == 2
			World.State["generation"] += 1
	}
}
Test("profkill panel: a discovery outdated by its own source check is replaced",
	_PNL_With.Bind(_PKP_PriorStaleDuringItsCheck))

_PKP_StalePriorNotChecked(World) {
	Panel := World.Panel
	Old := _PNL_QueueDiscoveryRecord(World)
	World.State["generation"] += 1
	World.Source.CurrentCalls := 0
	AssertTrue(Panel._QueueDiscovery(World.Source.Receipt))
	AssertEqual(2, World.Source.CurrentCalls, "entry and recheck: an outdated record's source is not read")
}
Test("profkill panel: an outdated discovery costs no source check", _PNL_With.Bind(_PKP_StalePriorNotChecked))

_PKP_StaleTickReadsNothing(World) {
	Panel := World.Panel
	Record := _PNL_QueueDiscoveryRecord(World)
	World.State["generation"] += 1
	World.Source.CurrentCalls := 0
	Panel._RepairTick(Record)
	AssertEqual(0, World.Source.CurrentCalls, "a stale tick does no source read")
	AssertEqual(0, Panel.RepairRecords.Count)
}
Test("profkill panel: a stale discovery tick reads no source", _PNL_With.Bind(_PKP_StaleTickReadsNothing))

_PKP_DiscoveryAfterSource(Kind, World) {
	global _DriverReady
	Panel := World.Panel
	Record := _PNL_QueueDiscoveryRecord(World)
	World.TimerLog := []
	World.Source.OnCurrent := Change
	Panel._RepairTick(Record)
	AssertEqual(0, World.Native.RescanCalls.Length)
	AssertEqual(1, World.TimerLog.Length, Kind . " touches the timer once")
	AssertEqual(Kind == "stale" ? 0 : -_PNL_Poll(), World.TimerLog[1][2])

	Change(*) {
		global _DriverReady
		if Kind == "stale"
			World.State["generation"] += 1
		else
			_DriverReady := false
	}
}
for _PKP_Kind in ["stale", "unready"]
	Test("profkill panel: a discovery " . _PKP_Kind . " after its source check is settled at once",
		_PNL_With.Bind(_PKP_DiscoveryAfterSource.Bind(_PKP_Kind)))





; ==========================================
; ==========================================
; ======= 4/ Resume, rescan and drop =======
; ==========================================
; ==========================================

_PKP_ResumeSuccessorIntent(World) {
	Panel := World.Panel
	Transition := World.Transition("resume")
	Panel.ResumeRequested()
	Successor := Map("successor", true)
	World.Panel.Options["build"] := (*) => (Panel.ResumeIntent := Successor, 1)
	AssertTrue(Panel.ResumeFinished(Transition))
	AssertTrue(Panel.ResumeIntent == Successor, "a newer intent recorded during the repair is kept")
}
Test("profkill panel: finishing a resume keeps a successor intent", _PNL_With.Bind(_PKP_ResumeSuccessorIntent))

_PKP_ResumeQueuedUnbuilt(World) {
	Panel := World.Panel
	Transition := World.Transition("resume")
	Panel.ResumeRequested()
	World.Source.Admitted := false
	AssertTrue(Panel.ResumeFinished(Transition))
	AssertTrue(Panel.Repair is Map, "the repair waits for its admission")
	AssertEqual(0, Panel.ResumeIntent, "the queued repair owns the intent")
}
Test("profkill panel: a queued but unbuilt repair takes over the resume intent", _PNL_With.Bind(_PKP_ResumeQueuedUnbuilt))

_PKP_ResumeRequestInterval(World) {
	World.Transition("resume")
	AssertTrue(_PNL_UnderCritical(() => World.Panel.ResumeRequested()))
	Critical("Off")
	AssertTrue(World.Panel.ResumeRequested())
	AssertEqual(0, A_IsCritical, "no interval is left behind")
}
Test("profkill panel: a resume request restores the caller's Critical", _PNL_With.Bind(_PKP_ResumeRequestInterval))

_PKP_SweepAfterAddress(World) {
	Owner := World.Owner()
	Outcome := _PNL_WithDialogs("OK", "http://new.example/v1", () => World.Panel._Address(Owner, "alpha"))
	AssertTrue(Outcome.Accepted)
	for Value in World.Observed
		AssertEqual(0, Value, "the sweep starts outside Critical")
	_PNL_ReportSetup(World)
	World.Native.RescanCalls[1].Call(true)
	AssertEqual(1, World.Notices.Length, "the sweep's end reports the written server")
	AssertEqual("Alpha", World.Notices[1][2])
}
Test("profkill panel: the sweep after a write reports that server", _PNL_With.Bind(_PKP_SweepAfterAddress))

_PKP_DroppedByItsTimer(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	Record := Panel.Preparation
	World.OnTimer := Remove
	AssertTrue(Panel._DropRepair(Record), "a record removed while cancelling is settled")
	AssertFalse(Panel.Preparation is Map)

	Remove(Callback, Period) {
		World.OnTimer := 0
		Panel.RepairRecords.Delete(ObjPtr(Record))
	}
}
Test("profkill panel: a record removed during its cancellation is still released",
	_PNL_With.Bind(_PKP_DroppedByItsTimer))

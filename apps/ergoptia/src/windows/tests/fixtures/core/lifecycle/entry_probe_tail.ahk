; tests/fixtures/core/lifecycle/entry_probe_tail.ahk

; ==============================================================================
; MODULE: The Owners The Entry Declares
; DESCRIPTION:
; Calls, in a booted driver, the small functions the entry file declares and
; hands to the take-over, the layout poll and the watch, over recorded ports.
; ==============================================================================

#Requires AutoHotkey v2.0

global ENTRY_PROBE_CALLS := []

EntryProbe_Note(Text) => ENTRY_PROBE_CALLS.Push(Text)

EntryProbe_Calls() {
	Text := ""
	for Item in ENTRY_PROBE_CALLS
		Text .= Item . ";"
	ENTRY_PROBE_CALLS.Length := 0
	return Text
}

EntryProbe_TailChecks() {
	EntryProbe.Trap := true
	EntryProbe_UpdateChecks()
	EntryProbe_Reveal()
	EntryProbe_Replay()
	EntryProbe_BootSave()
	EntryProbe_KeyboardHook()
	EntryProbe_PollPort()
	EntryProbe_PollSample()
	EntryProbe.Trap := false
}

EntryProbe_UpdateChecks() {
	EntryReplace(Updater_StartBackgroundChecks, (*) => (EntryProbe_Note("poll"), EntryProbe_Throw("no poll")))
	EntryReplace(Updater_InitTrayNotifyHandler, (*) => EntryProbe_Note("notify"))
	EntryFact("update_checks", EntryProbe_Outcome(() => (_DriverStartUpdateChecks(), EntryProbe_Calls())))
}

EntryProbe_Reveal() {
	A_IconHidden := true
	_DriverRevealTrayIcon()
	EntryFact("reveal", A_IconHidden ? 1 : 0)
}

EntryProbe_Replay() {
	EntryReplace(MenuReloadReplay_Consume, (*) => "clicked")
	Kept := []
	EntryReplace(MenuStartupCommands_Begin, (ReadyFn, Paths) => Kept.Push(ReadyFn, Paths))
	_DriverReplayMenuCommands()
	Ready := ""
	global _DriverReady, _LLM_Menu_RuntimeActivated
	Was := [_DriverReady, _LLM_Menu_RuntimeActivated]
	for Pair in [[0, 0], [0, 1], [1, 0], [1, 1]] {
		_DriverReady := Pair[1], _LLM_Menu_RuntimeActivated := Pair[2]
		Ready .= Kept[1].Call() ? 1 : 0
	}
	_DriverReady := Was[1], _LLM_Menu_RuntimeActivated := Was[2]
	EntryFact("replay", Ready . " " . Kept[2])
}

; The full save the boot owes: asked once, only while nothing ends the driver.
EntryProbe_BootSave() {
	State := Map()
	EntryReplace(_ConfigWriteTerminalIsActive, (*) => State["ending"].Length > 1 ? State["ending"].RemoveAt(1) : State["ending"][1])
	EntryReplace(ConfigFullStateCanPersist, (*) => State["persists"])
	EntryReplace(_ConfigQueueFullSave, (Delay, Timer := 0, Required := true) => (EntryProbe_Note("queue "
		. (Delay == CONFIG_FULL_SAVE_BOOT_DELAY_MS ? "boot-delay" : Delay) . " " . Timer . " " . Required), State["queues"]))
	EntryReplace(ConfigReportPersistenceFailure, (Context, *) => EntryProbe_Note("report " . Context))
	for Name, Given in Map("saved", [[0], 1, 1], "ending", [[1], 1, 1], "frozen", [[0], 0, 1],
			"refused", [[0], 1, 0], "refused_ending", [[0, 1], 1, 0]) {
		State["ending"] := Given[1].Clone(), State["persists"] := Given[2], State["queues"] := Given[3]
		_DriverQueueBootFullSave()
		EntryFact("boot_save_" . Name, "[" . EntryProbe_Calls() . "]")
	}
}

EntryProbe_KeyboardHook() {
	Answer := [true]
	HookDispatcher.DefineProp("Start", {call: (*) => (EntryProbe_Note("start"), Answer[1])})
	EntryReplace(BootProfile_StageBegin, (Name) => EntryProbe_Note("begin " . Name))
	EntryReplace(BootProfile_StageEnd, (Name, Said := "") => EntryProbe_Note("end " . Name . ": " . Said))
	EntryFact("hook_started", EntryProbe_Outcome(() => (_DriverStartKeyboardHook(), "kept")) . " " . EntryProbe_Calls())
	Answer[1] := false
	EntryFact("hook_refused", EntryProbe_Outcome(() => (_DriverStartKeyboardHook(), "kept")) . " " . EntryProbe_Calls())
}

EntryProbe_PollPort() {
	Port := LayoutPollPort()
	Names := ""
	for Name in ["needs_reload", "reload", "pending", "veto_honored", "now", "notify", "number_row"]
		Names .= Port.Has(Name) ? "" : "missing " . Name . ";"
	EntryFact("port_missing", Names)
	EntryFact("port_same", Port == LayoutPollPort() ? 1 : 0)
	Same := (Given, Function) => Given == Function ? 1 : 0
	EntryFact("port_owners", Same.Call(Port["needs_reload"], LayoutRemapNeedsReload)
		. Same.Call(Port["pending"], ReloadTerminalHandoffPending)
		. Same.Call(Port["veto_honored"], LifecycleShutdownVetoHonored)
		. Same.Call(Port["notify"], ReloadRefusedNotify))
	EntryFact("port_now", Abs(Port["now"].Call() - A_TickCount) < 1000 ? 1 : 0)
	Refused := () => 0
	EntryReplace(ReloadPreservingSuspend, (Values*) => EntryProbe_Note("reload " . Values[1] . " " . Values[2]
		. " " . (Values[3] == Refused) . " " . (Values[4] == LayoutPollStageRefused)))
	Port["reload"].Call(Refused)
	EntryFact("port_reload", EntryProbe_Calls())
	EntryReplace(NumberRowLayoutObserved, (Hkl, Refresh) => (EntryProbe_Note("row " . Hkl), Refresh.Call()))
	EntryReplace(RebuildTrayMenu, (*) => EntryProbe_Note("menu"))
	Port["number_row"].Call(1234)
	EntryFact("port_number_row", EntryProbe_Calls())
}

; One sample of the layout poll: what it reads, and what it hands to the decision.
EntryProbe_PollSample() {
	global HSE_Suppressed, _PrefixWatcherSuppressed, InDeadKeySequence, _SpaceHoldInputHook
	Filter := [false], Held := [false]
	EntryReplace(MF_ShouldFilter, (*) => Filter[1] == "raise" ? EntryProbe_Throw("filter") : Filter[1])
	EntryReplace(SIHO_HasActive, (*) => Held[1])
	EntryReplace(GetForegroundKeyboardLayout, (*) => 4321)
	EntryReplace(AltGrFamilyFollow, (Hkl, *) => EntryProbe_Note("follow " . Hkl))
	EntryReplace(LayoutPollTick, (Hkl, Suspended, Listed, Hse, Prefix, Idle, Busy, Port) => EntryProbe_Note(
		Hkl . " " . Suspended . " " . Listed . " " . Hse . " " . Prefix . " " . (Idle == A_TimeIdlePhysical || Idle >= 0)
		. " " . Busy . " " . (Port == LayoutPollPort())))
	HSE_Suppressed := 3, _PrefixWatcherSuppressed := 4, InDeadKeySequence := false, _SpaceHoldInputHook := ""
	CheckKeyboardLayoutChange()
	EntryFact("poll_quiet", EntryProbe_Calls())
	Filter[1] := true, Suspend(true)
	CheckKeyboardLayoutChange()
	Suspend(false), Filter[1] := "raise"
	CheckKeyboardLayoutChange()
	EntryFact("poll_listed", EntryProbe_Calls())
	Filter[1] := false
	for Arrange in [() => (InDeadKeySequence := true), () => (InDeadKeySequence := false, _SpaceHoldInputHook := {}),
			() => (_SpaceHoldInputHook := "x"), () => (Held[1] := true)] {
		Arrange.Call()
		CheckKeyboardLayoutChange()
	}
	EntryFact("poll_busy", EntryProbe_Calls())
	; Held by hand: Space, Alt and AltGr, then a key that means nothing here.
	Held[1] := false, Down := [""]
	EntryReplace(KS_IsDown, (Key) => Key == Down[1])
	for Key in ["SC039", "SC038", "SC138", "SC01E"] {
		Down[1] := Key
		CheckKeyboardLayoutChange()
	}
	EntryFact("poll_held_keys", EntryProbe_Calls())
}

; tests/unit/menu/engine/test_startup_commands_edges_behaviour.ahk

; ==============================================================================
; MODULE: Menu Startup Command Edge Tests
; DESCRIPTION:
; The refusals of each startup command wrapper, the admission owner's state
; after each call, the capacity and join rules, and what reload takes over
; (menu/engine/startup_commands.ahk). A captured scheduler stands for timers.
; ==============================================================================

#Requires AutoHotkey v2.0

_SCE_Wrappers() {
	Seen := []
	Callback := (Args*) => (Seen.Push(Args.Length), "answer")
	for Class in [MenuStartupSafeCommand, MenuStartupReloadCommand] {
		AssertThrows(((Ctor) => Ctor.Call("text")).Bind(Class), "a command is callable")
		AssertEqual("answer", Class.Call(Callback).Call(1, 2))
	}
	Ready := () => true
	Ui := MenuStartupUiCommand(Callback, Ready)
	AssertTrue(Ui.ReadyFn == Ready && Ui.Callback == Callback)
	AssertEqual("answer", Ui.Call(1))
	AssertThrows(() => MenuStartupUiCommand(Callback, "x"), "an early window names its readiness owner")
	AssertThrows(() => MenuStartupUiCommand("x", Ready))
	Toggle := MenuStartupRepeatableToggleCommand(MenuCommand.LLM_TOGGLE, Callback)
	AssertEqual(MenuCommand.LLM_TOGGLE, Toggle.Id)
	AssertEqual("answer", Toggle.Call(1, 2, 3))
	AssertThrows(() => MenuStartupRepeatableToggleCommand(5, Callback))
	AssertThrows(() => MenuStartupRepeatableToggleCommand("reload", Callback), "only the AI toggle repeats")
	AssertThrows(() => MenuStartupRepeatableToggleCommand(MenuCommand.LLM_TOGGLE, "x"))
	AssertEqual(2, Seen[1])
	AssertEqual(3, Seen[Seen.Length])
}
Test("menu startup edges: each wrapper validates and forwards", _SCE_Wrappers)

_SCE_Diagnostics() {
	global _DriverUiCleanupReady, _DriverMenuReady
	SavedUi := IsSet(_DriverUiCleanupReady) ? _DriverUiCleanupReady : unset
	SavedMenu := IsSet(_DriverMenuReady) ? _DriverMenuReady : unset
	try {
		for Row in [[false, false, false], [true, false, false], [false, true, false], [true, true, true]] {
			_DriverUiCleanupReady := Row[1], _DriverMenuReady := Row[2]
			AssertEqual(Row[3], MenuStartupDiagnosticsReady() ? true : false)
		}
	} finally {
		_DriverUiCleanupReady := IsSet(SavedUi) ? SavedUi : unset
		_DriverMenuReady := IsSet(SavedMenu) ? SavedMenu : unset
	}
}
Test("menu startup edges: diagnostics need both the cleanup owner and the menu", _SCE_Diagnostics)

_SCE_Construction() {
	AssertThrows(() => MenuStartupCommands("x"), "a readiness owner")
	Owner := MenuStartupCommands(() => true)
	AssertTrue(Owner.ScheduleFn == SetTimer, "without a scheduler the native timer runs the drain")
	AssertEqual(0, Owner.Pending.Length)
	AssertEqual(0, Owner.Draining.Length)
	AssertFalse(Owner.Released || Owner.Canceled || Owner.ReplayAdopted)
	AssertEqual(0, Owner.Generation)
}
Test("menu startup edges: a new owner holds nothing", _SCE_Construction)

_SCE_Adopt() {
	Owner := MenuStartupCommands(() => true)
	Lines := _DRB_Logged(() => Owner.AdoptReplay([]))
	AssertEqual(0, _DRB_Count(Lines, "retained until input initialization"), "nothing handed, nothing said")
	Other := MenuStartupCommands(() => true)
	Lines := _DRB_Logged(() => Other.AdoptReplay([["a"], ["b"]]))
	AssertEqual(1, _DRB_Count(Lines, "2 menu command(s) from before the reload retained"))
	AssertEqual(2, Other.Pending.Length)
	AssertEqual("b", Other.Pending[2].ReplayPath[1])
	Bad := MenuStartupCommands(() => true)
	AssertThrows(() => Bad.AdoptReplay([[""]]), "a row path is validated")
	Canceled := MenuStartupCommands(() => true)
	Canceled.Cancel()
	AssertThrows(() => Canceled.AdoptReplay([]))
	Released := MenuStartupCommands(() => true)
	Released.NotifyReady()
	AssertThrows(() => Released.AdoptReplay([]))
}
Test("menu startup edges: handed-over rows are adopted before anything else", _SCE_Adopt)

_SCE_Retain() {
	global MENU_STARTUP_MAX_PENDING
	Owner := MenuStartupCommands(() => false, (*) => 0)
	AssertThrows(() => Owner.Retain("x", []))
	AssertThrows(() => Owner.Retain((*) => 0, "x"))
	Args := [1]
	Desired := {ItemId: 5, Token: 6, Desired: 0}
	Result := Map()
	Lines := _DRB_Logged(() => (Result["ok"] := Owner.Retain((*) => 0, Args, Desired)))
	AssertTrue(Result["ok"])
	AssertEqual(1, _DRB_Count(Lines, "retained until input initialization completes; 1 pending."))
	Args.Push(2)
	Entry := Owner.Pending[1]
	AssertEqual(1, Entry.Args.Length)
	AssertEqual(5, Entry.Identity.ItemId)
	AssertEqual(6, Entry.Identity.Token)
	AssertEqual(0, Entry.Identity.Desired)
	AssertEqual("", Entry.RepeatId)
	Owner.Retain((*) => 0, [], {ItemId: 5, Token: 6})
	AssertFalse(Owner.Pending[2].Identity.HasOwnProp("Desired"))
	Owner.Retain((*) => 0, [])
	AssertEqual(0, Owner.Pending[3].Identity)
	loop MENU_STARTUP_MAX_PENDING - 3
		Owner.Retain((*) => 0, [])
	AssertThrows(() => Owner.Retain((*) => 0, []), "the seventeenth selection is refused")
	AssertEqual(MENU_STARTUP_MAX_PENDING, Owner.Pending.Length)
	Released := MenuStartupCommands(() => true, (*) => 0)
	Released.NotifyReady()
	AssertFalse(Released.Retain((*) => 0, []), "after release a selection runs at once")
	Released.Cancel()
	AssertThrows(() => Released.Retain((*) => 0, []), "a canceled owner takes nothing")
}
Test("menu startup edges: a selection is copied, bounded and refused after cancellation", _SCE_Retain)

_SCE_Join() {
	Owner := MenuStartupCommands(() => false, (*) => 0)
	Callback := (*) => 0
	Toggle := MenuStartupRepeatableToggleCommand(MenuCommand.LLM_TOGGLE, Callback)
	Result := Map()
	Owner.Retain(Toggle, [], {ItemId: 5, Token: 6})
	Lines := _DRB_Logged(() => (Result["joined"] := Owner.Retain(Toggle, [], {ItemId: 5, Token: 6})))
	AssertTrue(Result["joined"])
	AssertEqual(1, _DRB_Count(Lines, "Repeated pending AI toggle joined"))
	AssertEqual(1, Owner.Pending.Length)
	Owner.Retain(Toggle, [], {ItemId: 7, Token: 6})
	Owner.Retain(Toggle, [], {ItemId: 5, Token: 8})
	AssertEqual(3, Owner.Pending.Length, "another row or token is another selection")
	for Registration in [0, {ItemId: 0, Token: 6}, {ItemId: 5, Token: 0}, {ItemId: "5", Token: 6},
			{ItemId: 5, Token: "6"}] {
		Before := Owner.Pending.Length
		Owner.Retain(Toggle, [], Registration)
		Owner.Retain(Toggle, [], Registration)
		AssertEqual(Before + 2, Owner.Pending.Length, "an unidentified click never joins " . A_Index)
	}
}
Test("menu startup edges: only an identified repeat of the AI toggle joins", _SCE_Join)

_SCE_Release() {
	global _TrayStartupCommands
	Saved := IsSet(_TrayStartupCommands) ? _TrayStartupCommands : false
	State := {Timers: []}
	Schedule := (Fn, Delay) => State.Timers.Push({Fn: Fn, Delay: Delay})
	try {
		_TrayStartupCommands := false
		Empty := MenuStartupCommands(() => true, Schedule)
		AssertTrue(Empty.NotifyReady())
		AssertEqual(0, State.Timers.Length, "nothing to drain, nothing scheduled")
		AssertTrue(Empty.Released)
		Owner := MenuStartupCommands(() => true, Schedule)
		Owner.Retain((*) => 0, [])
		Owner.NotifyReady()
		AssertEqual(-1, State.Timers[1].Delay)
		AssertEqual(0, Owner.Pending.Length)
		AssertEqual(1, Owner.Draining.Length)
		_TrayStartupCommands := TrayStartupCommands(() => false, (*) => 0, (*) => 0)
		_TrayStartupCommands.Request("quit")
		Superseded := MenuStartupCommands(() => true, Schedule)
		Superseded.Retain((*) => 0, [])
		Lines := _DRB_Logged(() => Superseded.NotifyReady())
		AssertEqual(1, _DRB_Count(Lines, "superseded by the accepted startup lifecycle command 'quit'"))
		AssertEqual(1, State.Timers.Length)
		AssertEqual(0, Superseded.Pending.Length)
		Canceled := MenuStartupCommands(() => true, Schedule)
		Canceled.Cancel()
		AssertThrows(() => Canceled.NotifyReady())
		Failing := MenuStartupCommands(() => true, (*) => _DRB_Throw("no timer"))
		_TrayStartupCommands := false
		Failing.Retain((*) => 0, [])
		Lines := _DRB_Logged(() => AssertThrows(() => Failing.NotifyReady()))
		AssertEqual(1, _DRB_Count(Lines, "could not be scheduled: no timer"))
		AssertEqual(0, Failing.Draining.Length)
	} finally _TrayStartupCommands := Saved
}
Test("menu startup edges: release schedules one drain unless a lifecycle command wins", _SCE_Release)

_SCE_Take(Fixture) {
	global _MenuReloadReplayRoot, _MenuDispatchTokens
	Tray := _MRR_BuildTray(Fixture, "here")
	_MenuReloadReplayRoot := Tray.Root
	Owner := MenuStartupCommands(() => true, (*) => 0)
	Owner.AdoptReplay([["handed"]])
	Owner.Retain((*) => 0, [], {ItemId: Tray.Identity.ItemId, Token: Tray.Identity.Token, Desired: 1})
	Owner.Retain((*) => 0, [])
	Owner.Retain((*) => 0, [], {ItemId: 999999, Token: 1})
	Owner.Retain((*) => 0, [], {ItemId: 0, Token: 1})
	Owner.Draining := [{ReplayPath: ["draining"]}]
	Held := Owner.Draining
	Result := Map()
	Lines := _DRB_Logged(() => (Result["paths"] := Owner.TakeForReload()))
	Paths := Result["paths"]
	AssertEqual(3, Paths.Length)
	AssertEqual("draining", Paths[1][1])
	AssertEqual("handed", Paths[2][1])
	AssertEqual("Toggle", Paths[3][2])
	AssertEqual(1, Paths[3].ReplayDesired)
	AssertTrue(_DRB_Count(Lines, "A retained startup selection is not reachable from the tray") >= 1,
		"rows the tray cannot name are reported")
	AssertEqual(1, _DRB_Count(Lines, "The tray could not be read for a retained startup selection"))
	AssertEqual(0, Held.Length, "the interrupted drain finds nothing left")
	AssertEqual(0, Owner.Pending.Length)
	Owner.Cancel()
	AssertEqual(0, Owner.TakeForReload().Length)
}
Test("menu startup edges: reload takes every retained row once, in order", (*) => _MRR_Run(_SCE_Take))

_SCE_Drain(Fixture) {
	global _SuspendPending, _MenuReloadReplayRoot, _MenuDispatchTokens
	Tray := _MRR_BuildTray(Fixture, "here")
	_MenuReloadReplayRoot := Tray.Root
	Runs := []
	Owner := MenuStartupCommands(() => true, (*) => 0)
	Entry := (Identity) => {Callback: (*) => Runs.Push(1), Args: [], Identity: Identity, AcceptedAt: A_TickCount}
	Entries := [Entry.Call(0)]
	AssertFalse(Owner.Drain(Entries, Owner.Generation + 1))
	AssertEqual(1, Entries.Length)
	AssertTrue(Owner.Drain(Entries, Owner.Generation))
	AssertEqual(1, Runs.Length)
	_SuspendPending := true
	Lines := _DRB_Logged(() => Owner.Drain([{ReplayPath: ["Features", "Toggle"]}, Entry.Call(0)],
		Owner.Generation))
	_SuspendPending := false
	AssertEqual(1, _DRB_Count(Lines, "from before the reload refused: the driver is paused"))
	AssertEqual(1, _DRB_Count(Lines, "Retained startup selection refused"))
	AssertEqual(1, Runs.Length)
	AssertEqual(0, Fixture.Runs.Length)
	Lines := _DRB_Logged(() => Owner.Drain([Entry.Call({ItemId: 999999, Token: 1}),
		Entry.Call({ItemId: Tray.Identity.ItemId, Token: Tray.Identity.Token + 1})], Owner.Generation))
	AssertTrue(_DRB_Count(Lines, "Retained startup selection refused") >= 1)
	AssertEqual(1, Runs.Length)
	Lines := _DRB_Logged(() => Owner.Drain([Entry.Call({ItemId: Tray.Identity.ItemId,
		Token: Tray.Identity.Token})], Owner.Generation))
	AssertEqual(2, Runs.Length)
	AssertEqual(1, _DRB_Count(Lines, "Retained startup selection runs after "))
}
Test("menu startup edges: a drain refuses a paused driver and retired rows", (*) => _MRR_Run(_SCE_Drain))

_SCE_Cancel() {
	Owner := MenuStartupCommands(() => true, (*) => 0)
	Owner.Retain((*) => 0, [])
	Lines := _DRB_Logged(() => Owner.Cancel())
	AssertTrue(Owner.Canceled)
	AssertEqual(1, Owner.Generation)
	AssertEqual(0, Owner.Pending.Length)
	AssertEqual(1, _DRB_Count(Lines, "Startup menu selection ownership canceled."))
}
Test("menu startup edges: cancellation retires the generation", _SCE_Cancel)

_SCE_Globals() {
	global _MenuStartupCommands, _TrayStartupCommands
	Saved := _MenuStartupCommands
	SavedTray := IsSet(_TrayStartupCommands) ? _TrayStartupCommands : false
	try {
		_TrayStartupCommands := false
		Seen := []
		AssertEqual("direct", MenuStartupLifecycleDispatch("quit", (A, B) => (Seen.Push(A . B), "direct"), "x", "y"))
		AssertEqual("xy", Seen[1])
		_TrayStartupCommands := TrayStartupCommands(() => false, (*) => 0, (*) => 0)
		AssertTrue(MenuStartupLifecycleDispatch("quit", (*) => _DRB_Throw("never")))
		AssertEqual("quit", _TrayStartupCommands.Pending)
		_MenuStartupCommands := false
		MenuStartupCommands_Shutdown()
		MenuStartupCommands_Begin(() => false, [["a"]])
		AssertEqual(1, _MenuStartupCommands.Pending.Length)
		Ready := Map("value", false)
		Ui := MenuStartupUiCommand((*) => 0, () => Ready["value"])
		AssertTrue(MenuStartupCommands_Defer(Ui, []))
		Ready["value"] := true
		AssertFalse(MenuStartupCommands_Defer(Ui, []), "a ready window runs at once")
		AssertFalse(MenuStartupCommands_Defer(MenuStartupSafeCommand((*) => 0), []))
		AssertTrue(MenuStartupCommands_Defer((*) => 0, []))
		MenuStartupCommands_Shutdown()
		AssertTrue(_MenuStartupCommands.Canceled)
	} finally {
		_MenuStartupCommands := Saved
		_TrayStartupCommands := SavedTray
	}
}
Test("menu startup edges: the module functions reach the single owner", _SCE_Globals)

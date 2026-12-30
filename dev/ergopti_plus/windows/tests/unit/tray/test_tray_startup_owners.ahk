; tests/unit/tray/test_tray_startup_owners.ahk

; ==============================================================================
; MODULE: Tray Startup Owner Tests
; DESCRIPTION:
; Drives the boot-time tray owners: the click gate of
; tray/adapters/startup_click.ahk (registration, menu loop accounting, early
; owners, release) and the command owner of startup_commands.ahk (refusals,
; completion, first-run setup).
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Click gate =======
; =============================
; =============================

_TSO_ReadyNowReadsTheBootState() {
	global _DriverMenuReady, _DriverInputInitPending
	HadMenu := IsSet(_DriverMenuReady), HadInput := IsSet(_DriverInputInitPending)
	SavedMenu := HadMenu ? _DriverMenuReady : 0, SavedInput := HadInput ? _DriverInputInitPending : 0
	try {
		_DriverMenuReady := true, _DriverInputInitPending := false
		AssertTrue(TrayStartupClickReadyNow())
		_DriverMenuReady := false
		AssertFalse(TrayStartupClickReadyNow(), "no root")
		_DriverMenuReady := true, _DriverInputInitPending := true
		AssertFalse(TrayStartupClickReadyNow(), "input pending")
		_DriverMenuReady := unset, _DriverInputInitPending := false
		AssertFalse(TrayStartupClickReadyNow(), "an unset root is not ready")
		_DriverMenuReady := true, _DriverInputInitPending := unset
		AssertFalse(TrayStartupClickReadyNow(), "an unset input state is not ready")
	} finally {
		_DriverMenuReady := HadMenu ? SavedMenu : unset
		_DriverInputInitPending := HadInput ? SavedInput : unset
	}
}
Test("tray startup gate: the boot state decides, and unset state is not ready", _TSO_ReadyNowReadsTheBootState)

_TSO_RegistersItsMessages() {
	Registered := []
	Gate := TrayStartupClick(() => true, (*) => 0, (*) => 0,
		(Message, Callback, Threads) => Registered.Push([Message, Callback, Threads]))
	AssertEqual(3, Registered.Length)
	for Index, Message in [0x404, 0x211, 0x212] {
		AssertEqual(Message, Registered[Index][1])
		AssertEqual(1, Registered[Index][3])
	}
	AssertTrue(Registered[1][2] == Gate.OnMessageFn)
	AssertTrue(Registered[2][2] == Gate.OnMenuLoopFn)
	AssertTrue(Registered[3][2] == Gate.OnMenuLoopFn)
	Caught := 0
	try TrayStartupClick(0, (*) => 0, (*) => 0, (*) => 0)
	catch TypeError as Err
		Caught := Err
	AssertTrue(Caught is TypeError, "a gate without a readiness owner is refused")
}
Test("tray startup gate: one owner registers the icon and menu loop messages", _TSO_RegistersItsMessages)

_TSO_MenuLoopIsAccounted() {
	global _KeyboardHookGuardModal
	Saved := _KeyboardHookGuardModal
	_KeyboardHookGuardModal := { open_ms: 0, ms: 0.0 }
	Gate := TrayStartupClick(() => true, (*) => 0, (*) => 0, (*) => 0)
	try {
		Gate.OnNativeMenuLoop(0, 0, 0x212, 0)
		AssertFalse(Gate.MenuLoopOpen, "an unmatched close opens nothing")
		AssertEqual(0, _KeyboardHookGuardModal.open_ms)
		Gate.OnNativeMenuLoop(0, 0, 0x211, 0)
		AssertTrue(Gate.MenuLoopOpen)
		AssertTrue(_KeyboardHookGuardModal.open_ms != 0, "the stall watchdog is told the menu is open")
		Gate.MenuLoopAt := 12345
		Gate.OnNativeMenuLoop(0, 0, 0x211, 0)
		AssertEqual(12345, Gate.MenuLoopAt, "a nested enter does not restart the measure")
		Gate.OnNativeMenuLoop(0, 0, 0x200, 0)
		AssertTrue(Gate.MenuLoopOpen, "another message does not close the loop")
		Gate.OnNativeMenuLoop(0, 0, 0x212, 0)
		AssertFalse(Gate.MenuLoopOpen)
		AssertEqual(0, _KeyboardHookGuardModal.open_ms, "and told it closed")
	} finally _KeyboardHookGuardModal := Saved
}
Test("tray startup gate: a native menu loop is opened and closed once", _TSO_MenuLoopIsAccounted)

_TSO_HighWordIsIgnored() {
	Shown := []
	Gate := TrayStartupClick(() => true, () => Shown.Push(1), (*) => 0, (*) => 0)
	AssertEqual(0, Gate.OnTrayMessage(0, 0x10202, 0x404, 0))
	AssertEqual(1, Shown.Length, "only the low word names the notification")
}
Test("tray startup gate: the notification is the low word of lParam", _TSO_HighWordIsIgnored)

_TSO_EarlyOwnerTakesTheClick() {
	Calls := []
	Gate := TrayStartupClick(() => false, () => Calls.Push("show"), (*) => 0, (*) => 0,
		() => Calls.Push("popup"), 0, () => (Calls.Push("owner"), true), () => (Calls.Push("native"), true))
	AssertEqual(0, Gate.OnTrayMessage(0, 0x202, 0x404, 0))
	AssertEqual(1, Calls.Length, "the first-run owner is the only one asked")
	AssertFalse(Gate.Pending)
	AssertEqual(0, Gate.RequestCount)
}
Test("tray startup gate: the first-run owner keeps an early click", _TSO_EarlyOwnerTakesTheClick)

_TSO_EarlyNativePrimaryClickShows() {
	Shown := []
	Gate := TrayStartupClick(() => false, () => Shown.Push(1), (*) => 0, (*) => 0, 0, 0, 0, () => true)
	AssertEqual(0, Gate.OnTrayMessage(0, 0x202, 0x404, 0))
	AssertEqual(1, Shown.Length, "a first early left click opens the native root at once")
	AssertEqual(1, Gate.RequestCount)
	AssertFalse(Gate.Pending)
	AssertEqual(0, Gate.OnTrayMessage(0, 0x202, 0x404, 0))
	AssertEqual(1, Shown.Length, "a repeat waits for the complete root")
	AssertTrue(Gate.Pending)
	AssertEqual(2, Gate.RequestCount)
	Gate.RequestedAt := 77
	Gate.OnTrayMessage(0, 0x202, 0x404, 0)
	AssertEqual(77, Gate.RequestedAt, "the wait is measured from the first retained request")
}
Test("tray startup gate: an early left click opens the bootstrap root once", _TSO_EarlyNativePrimaryClickShows)

_TSO_PopupRunsForAQueuedClick() {
	Calls := []
	Gate := TrayStartupClick(() => false, (*) => 0, (*) => 0, (*) => 0, () => Calls.Push("popup"))
	AssertEqual(0, Gate.OnTrayMessage(0, 0x205, 0x404, 0))
	AssertEqual(1, Calls.Length)
	AssertTrue(Gate.HasOwnProp("PopupElapsedMs") && Gate.PopupElapsedMs >= 0)
}
Test("tray startup gate: a queued click runs the popup port", _TSO_PopupRunsForAQueuedClick)

_TSO_CloseOrderAndIdleClose() {
	Events := []
	State := { Ready: false, Timers: [] }
	Gate := TrayStartupClick(() => State.Ready, () => Events.Push("show"),
		(Fn, Delay) => State.Timers.Push(Fn), (*) => 0, 0, () => Events.Push("close"))
	Gate.OnTrayMessage(0, 0x205, 0x404, 0)
	State.Ready := true
	AssertTrue(Gate.NotifyReady())
	AssertEqual(0, Events.Length, "nothing closes before the scheduled opening")
	AssertFalse(Gate.NotifyReady())
	AssertEqual(0, Events.Length, "a repeated notification does not close over the scheduled opening")
	State.Timers[1].Call()
	AssertEqual("close", Events[1])
	AssertEqual("show", Events[2])
	Events.Length := 0
	AssertFalse(Gate.NotifyReady())
	AssertEqual(1, Events.Length, "with nothing pending the early surface is closed")
	AssertEqual("close", Events[1])
}
Test("tray startup gate: the early surface closes before the menu, or when nothing waits",
	_TSO_CloseOrderAndIdleClose)

_TSO_CancelClearsTheRequest() {
	Gate := TrayStartupClick(() => false, (*) => 0, (*) => 0, (*) => 0)
	Gate.OnTrayMessage(0, 0x205, 0x404, 0)
	Generation := Gate.Generation
	Gate.CancelPending()
	AssertFalse(Gate.Pending)
	AssertFalse(Gate.Scheduled)
	AssertFalse(Gate.ShowPending(Generation))
	AssertFalse(Gate._RetainPending(Generation), "a cancelled generation is never revived")
	AssertFalse(Gate.Pending)
}
Test("tray startup gate: cancellation drops the request for good", _TSO_CancelClearsTheRequest)

_TSO_CancelDuringReadinessCheck() {
	State := { Gate: 0, Cancel: false, Shown: 0 }
	Ready() {
		if State.Cancel
			State.Gate.CancelPending()
		return true
	}
	State.Gate := TrayStartupClick(Ready, () => State.Shown += 1, (*) => 0, (*) => 0)
	State.Cancel := true
	AssertFalse(State.Gate.ShowPending(State.Gate.Generation))
	AssertEqual(0, State.Shown, "a cancellation during the readiness check wins")
	State.Cancel := false
	State.Gate := 0
}
Test("tray startup gate: a cancellation during the readiness check opens nothing", _TSO_CancelDuringReadinessCheck)





; ================================
; ================================
; ======= 2/ Command owner =======
; ================================
; ================================

_TSO_AssertThrows(Class, Fn, Why) {
	Caught := 0
	try Fn()
	catch Error as Err
		Caught := Err
	AssertTrue(Caught is Class, Why)
}

_TSO_CommandOwnerRefusals() {
	_TSO_AssertThrows(TypeError, () => TrayStartupCommands(0, (*) => 0), "no readiness owner")
	_TSO_AssertThrows(TypeError, () => TrayStartupCommands(() => true, 0), "no dispatch owner")
	for Answer in [2, "1", ""] {
		Owner := TrayStartupCommands(((A) => A).Bind(Answer), (*) => 0, (*) => 0)
		_TSO_AssertThrows(TypeError, ObjBindMethod(Owner, "InputReady"), "readiness must be a Boolean")
		Owner.Retire()
	}
	Timers := []
	Owner := TrayStartupCommands(() => true, (*) => 0, (Fn, Delay) => Timers.Push(Fn))
	_TSO_AssertThrows(ValueError, ObjBindMethod(Owner, "Request", "restart"), "an unknown command")
	AssertEqual("", Owner.Pending)
	AssertEqual(0, Timers.Length)
	AssertFalse(Owner.Dispatch(), "nothing to dispatch")
	AssertTrue(Owner.NotifyReady())
	AssertEqual(0, Timers.Length, "readiness without a request schedules nothing")
}
Test("tray startup commands: bad owners, answers and ids are refused", _TSO_CommandOwnerRefusals)

_TSO_CompleteAndRetire() {
	Timers := [], Ran := []
	Owner := TrayStartupCommands(() => true, (Id) => Ran.Push(Id), (Fn, Delay) => Timers.Push(Fn))
	AssertTrue(Owner.Request("quit"))
	AssertFalse(Owner.Complete(), "a pending command keeps the owner alive")
	Timers[1].Call()
	AssertEqual("quit", Ran[1])
	AssertTrue(Owner.Complete())
	AssertFalse(Owner.Request("quit"), "a completed owner accepts nothing")
	AssertFalse(Owner.InputReady())
	AssertFalse(Owner.NotifyReady())
	Other := TrayStartupCommands(() => true, (Id) => Ran.Push(Id), (Fn, Delay) => Timers.Push(Fn))
	Other.Request("suspend")
	Other.Retire()
	AssertEqual("", Other.Pending)
}
Test("tray startup commands: an owner completes only once nothing is pending", _TSO_CompleteAndRetire)

_TSO_UnreadyReloadRecovers() {
	Timers := [], Ran := []
	Owner := TrayStartupCommands(() => false, (Id) => Ran.Push(Id), (Fn, Delay) => Timers.Push(Fn))
	AssertTrue(Owner.Request("reload"))
	AssertEqual(1, Timers.Length)
	AssertTrue(Owner.Dispatch(), "reload recovers a stalled startup")
	AssertEqual("reload", Ran[1])
}
Test("tray startup commands: reload runs while input is still pending", _TSO_UnreadyReloadRecovers)

_TSO_OnboardingOwnsRequests() {
	global ConfigurationFile, _OB_ALTGR_PASSTHROUGH, _ob_gui
	SavedFile := ConfigurationFile, SavedActive := _OB_ALTGR_PASSTHROUGH
	HadGui := IsSet(_ob_gui)
	SavedGui := HadGui ? _ob_gui : 0
	Present := A_Temp . "\tso_config_" . A_TickCount . ".toml"
	Window := 0
	try {
		_ob_gui := unset
		ConfigurationFile := Present
		AssertTrue(TrayStartupOnboarding(), "without a configuration the first run owns the tray")
		FileAppend("", Present)
		_OB_ALTGR_PASSTHROUGH := false
		AssertFalse(TrayStartupOnboarding(), "a configured driver leaves the click to the tray")
		_OB_ALTGR_PASSTHROUGH := true
		AssertTrue(TrayStartupOnboarding(), "the open wizard owns the click")
		Window := Gui()
		_ob_gui := Window
		AssertTrue(TrayStartupOnboarding())
		AssertTrue(DllCall("IsWindowVisible", "ptr", Window.Hwnd) != 0, "the wizard window is brought back")
	} finally {
		ConfigurationFile := SavedFile, _OB_ALTGR_PASSTHROUGH := SavedActive
		_ob_gui := HadGui ? SavedGui : unset
		if Window
			Window.Destroy()
		if FileExist(Present)
			FileDelete(Present)
	}
}
Test("tray startup commands: first-run setup owns the tray and presents its window", _TSO_OnboardingOwnsRequests)

_TSO_SuspendRunsTheMenuOwner() {
	global _Stub_SentText, _MenuStartupCommands, _TrayStartupCommands
	Saved := _Stub_SentText
	SavedMenu := _MenuStartupCommands
	SavedTray := IsSet(_TrayStartupCommands) ? _TrayStartupCommands : false
	try {
		_Stub_SentText := []
		_MenuStartupCommands := false
		_TrayStartupCommands := false
		TrayStartupCommand("suspend")
		AssertEqual(1, _Stub_SentText.Length)
		AssertEqual("toggle_suspend", _Stub_SentText[1].kind)
		_TSO_AssertThrows(Error, () => TrayStartupCommand("unknown"), "an unknown id runs nothing")
		AssertEqual(1, _Stub_SentText.Length)
	} finally {
		_Stub_SentText := Saved
		_MenuStartupCommands := SavedMenu
		_TrayStartupCommands := SavedTray
	}
}
Test("tray startup commands: an admitted pause runs the ordinary pause command", _TSO_SuspendRunsTheMenuOwner)

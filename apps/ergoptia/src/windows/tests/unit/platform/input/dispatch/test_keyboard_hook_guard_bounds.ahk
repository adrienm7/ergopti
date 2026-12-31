; tests/unit/platform/input/dispatch/test_keyboard_hook_guard_bounds.ahk

; ==============================================================================
; MODULE: Keyboard hook guard bounds
; DESCRIPTION:
; What a start discards, the exact hold that reaches LowLevelHooksTimeout, the
; calls that take the hooks out, and that answering a waiting hook thread
; delivers what another thread sent. The port recorders are those of
; test_keyboard_hook_guard.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0



_KHGB_StartDropsTheEarlierLifecycle() {
	State := _KHGT_State()
	State["work"] := {Tag: "Khgb", Msg: "Booting…", Ms: 9000.0, Running: false}
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try AssertFalse(IsObject(State["work"]),
		"work logged before the start is no culprit of the first interval")
	finally KeyboardHookGuard_Stop()
}
Test("keyboard hook guard: a start drops the lifecycle logged before it",
	_KHGB_StartDropsTheEarlierLifecycle)

_KHGB_MenuGapOfExactlyTheTimeout() {
	global _KeyboardHookGuard
	State := _KHGT_State()
	State["timeout"] := 300
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		State["now"] += 300
		State["modal"] := 10
		Lines := _KHGT_Capture(() => _KHGT_Watch().Call())
		Assert(InStr(_KHGT_FindLine(Lines, "native menu"), "waited 300 ms") > 0,
			"a gap of the whole timeout behind a menu is explained by the menu")
		AssertEqual(0, _KeyboardHookGuard["waits"])
	} finally KeyboardHookGuard_Stop()
}
Test("keyboard hook guard: a menu gap of exactly the timeout is the menu's",
	_KHGB_MenuGapOfExactlyTheTimeout)

_KHGB_StallWithoutInputIsQuiet() {
	Guard := Map("stalls", 0, "watch_ms", 100, "timeout_ms", 300, "reinstall_due", false)
	AssertEqual("quiet", KeyboardHookGuard_ReportStall(Guard, 900, 900, 0))
	AssertFalse(Guard["reinstall_due"], "no key leaked, so no reinstall is owed")
	AssertEqual(1, Guard["stalls"])
}
Test("keyboard hook guard: a hold with no input is reported quiet",
	_KHGB_StallWithoutInputIsQuiet)

_KHGB_HeartbeatDisarmAnswers() {
	AssertTrue(_KeyboardHookGuardPumpArm(0), "disarming cannot fail")
}
Test("keyboard hook guard: disarming the heartbeat succeeds", _KHGB_HeartbeatDisarmAnswers)

_KHGB_RemovalCalls(Calls, Name, Args*) {
	Text := Name
	for Value in Args
		Text .= " " . Value
	Calls.Push(Text)
}

_KHGB_RemovalForcesBothHooks() {
	Calls := []
	AssertTrue(KeyboardHookGuard_RemoveHooks(
		_KHGB_RemovalCalls.Bind(Calls, "remove"), _KHGB_RemovalCalls.Bind(Calls, "install"),
		() => 0, _KHGB_RemovalCalls.Bind(Calls, "mouse")))
	Expected := ["mouse 1", "remove", "mouse 0 1"]
	AssertEqual(Expected.Length, Calls.Length, "one attempt is enough")
	for Index, Call in Expected
		AssertEqual(Call, Calls[Index], "step " . Index)
}
Test("keyboard hook guard: a removal holds a mouse hook, then forces it out",
	_KHGB_RemovalForcesBothHooks)

_KHGB_SyntheticHoldIsBusy() {
	global _TH_SyntheticHeldKeys
	Had := IsSet(_TH_SyntheticHeldKeys)
	Saved := Had ? _TH_SyntheticHeldKeys : unset
	try {
		_TH_SyntheticHeldKeys := Map("LCtrl", true)
		AssertTrue(_KeyboardHookGuardInputBusy(() => true),
			"a held tap-hold modifier keeps the hook in place")
	} finally {
		if Had
			_TH_SyntheticHeldKeys := Saved
		else
			_TH_SyntheticHeldKeys := Map()
	}
}
Test("keyboard hook guard: a synthetic hold alone makes the driver busy",
	_KHGB_SyntheticHoldIsBusy)

global _KHGB_Delivered := 0

_KHGB_OnSent(*) {
	global _KHGB_Delivered
	_KHGB_Delivered += 1
}

; Starts the producer and waits, without pumping, until its message is in this
; thread's queue.
_KHGB_StartSender(Message, &Pid) {
	Ready := A_Temp . "\khgb-ready-" . DllCall("GetCurrentProcessId") . "-" . Message . "-" . A_TickCount
	Quote := Chr(34), Pid := 0
	Run(Quote . A_AhkPath . Quote . " /ErrorStdOut " . Quote . A_LineFile
		. "\..\..\..\..\..\fixtures\platform_child_hook_sender.ahk" . Quote . " " . A_ScriptHwnd . " "
		. Message . " " . Quote . Ready . Quote, A_Temp, "Hide", &Pid)
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while !FileExist(Ready) {
		if A_TickCount > Deadline
			throw Error("the sender did not start")
		DllCall("Kernel32\Sleep", "UInt", 1)
	}
	try FileDelete(Ready)
}

_KHGB_AnswerNowDeliversWhatWasSent() {
	global _KHGB_Delivered
	static MESSAGE := 0x8B41
	_KHGB_Delivered := 0
	OnMessage(MESSAGE, _KHGB_OnSent)
	Previous := Critical(-1)
	Pid := 0
	try {
		_KHGB_StartSender(MESSAGE, &Pid)
		Before := _KHGB_Delivered
		KeyboardHookGuard_AnswerNow()
		After := _KHGB_Delivered
	} finally {
		Critical(Previous)
		OnMessage(MESSAGE, _KHGB_OnSent, 0)
		if Pid
			ProcessClose(Pid)
	}
	AssertEqual(0, Before, "nothing is delivered before the guard answers")
	AssertEqual(1, After, "the message another thread sent is delivered")
}
Test("keyboard hook guard: answering delivers what another thread sent",
	_KHGB_AnswerNowDeliversWhatWasSent)

_KHGB_RemovalReadsTheClock() {
	Calls := []
	; AutoHotkey gives up on a thread after 500 ms: a removal that lasted is done again.
	Remove() {
		Calls.Push("remove")
		if Calls.Length == 1
			DllCall("Sleep", "UInt", 450) ; host-bound: the real clock measures the removal
	}
	AssertTrue(KeyboardHookGuard_RemoveHooks(Remove, _KHGB_RemovalCalls.Bind(Calls, "install"), ,
		_KHGB_RemovalCalls.Bind([], "mouse")))
	AssertEqual("remove install 1 1 remove", Calls[1] . " " . Calls[2] . " " . Calls[3])
	AssertEqual(3, Calls.Length)
}
Test("keyboard hook guard: a removal that took too long is made again", _KHGB_RemovalReadsTheClock)

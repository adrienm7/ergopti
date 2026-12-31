; packages/features/keyboard/tests/windows/unit/engine/layers/test_capsword_auto_off_lifecycle.ahk

; ==============================================================================
; MODULE: CapsWord Auto-Off Lifecycle Tests
; DESCRIPTION:
; An activation that ended keeps nothing: no timer, no listener, and no late
; event that would end or prolong the CapsWord started after it. Then a setting
; changed while CapsWord is on, and what a typed value in the file reads as.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk
#Include %A_ScriptDir%/support/layer_vocabulary.ahk
#Include %A_ScriptDir%/support/log_capture.ahk
#Include %A_ScriptDir%/support/platform_child.ahk





; =======================================
; =======================================
; ======= 1/ Arming and disarming =======
; =======================================
; =======================================

_CWAL_Boot() {
	PlatformChildExpect("capsword_auto_off.ahk", "boot", "settings '' ''", "armed '' generation 0 judged 0", "end '' at ''",
		"timers 0 0, listeners 0, callbacks 0", "native 0 tap 0")
}
Test("capsword auto-off: a boot has read, armed and ended nothing", _CWAL_Boot)

; Counts the calls of a timer the test arms in place of a real one.
class _CWAL_Spy {
	Calls := 0
	Call(*) => this.Calls += 1
}

; Waits for a timer of its own, armed last and due after every timer a test may
; have left running: AutoHotkey runs those that are due in the order they were armed.
_CWAL_LetTimersRun() {
	Witness := _CWAL_Spy(), Started := A_TickCount
	SetTimer(Witness, -60)
	while Witness.Calls == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(5)
	AssertEqual(1, Witness.Calls, "the host runs its timers")
}

; Puts spies where the running activation holds its two timers, which are stopped.
_CWAL_SpyTimers() {
	for Name in ["idle", "motion"] {
		if CapsWordAutoOff.Callbacks.Has(Name)
			SetTimer(CapsWordAutoOff.Callbacks[Name], 0)
	}
	Spies := Map("idle", _CWAL_Spy(), "motion", _CWAL_Spy())
	CapsWordAutoOff.Callbacks := Spies
	return Spies
}

_CWAL_DisarmStopsItsTimers() {
	try {
		_CWAO_ArmWith([], Map("pointer_motion", 1), 3600)
		AssertTrue(RegExMatch(CapsWordAutoOff.LastPointer, "^-?\d+,-?\d+$"), "the pointer's place is known from the start")
		Before := CapsWordAutoOff.Generation, Spies := _CWAL_SpyTimers()
		TestTimersHeld(ArmThenDisarm)
		ArmThenDisarm() {
			for , Spy in Spies
				SetTimer(Spy, 20)
			AssertFalse(CapsWordAutoOffDisarm(Before - 1), "an older activation disarms nothing")
			AssertTrue(CapsWordAutoOff.Armed is Map && CapsWordAutoOff.IdleRunning)
			AssertTrue(CapsWordAutoOffDisarm() > Before, "each activation is newer than the last")
		}
		_CWAL_LetTimersRun()
		for Name, Spy in Spies
			AssertEqual(0, Spy.Calls, "the " . Name . " timer is stopped")
		AssertEqual("", CapsWordAutoOff.Armed)
		AssertEqual("", CapsWordAutoOff.EndFn, "nothing is kept of what it would have called")
		AssertEqual("", CapsWordAutoOff.LastPointer)
	} finally {
		if IsSet(Spies) {
			for , Spy in Spies
				SetTimer(Spy, 0)
		}
		_CWAO_Reset()
	}
}
Test("capsword auto-off: a disarmed CapsWord stops its timers and forgets its owner", _CWAL_DisarmStopsItsTimers)

_CWAL_AnyRemainIsLogged() {
	Remains := Map("Armed", Map(), "Subscriptions", [[HookDispatcherConst.EVT_KB_CHAR, _CWAL_Spy()]],
		"IdleRunning", true, "MotionRunning", true)
	_CWAO_Reset()
	AssertEqual(0, TestCaptureLog(CapsWordAutoOffDisarm).Length, "disarming nothing says nothing")
	for Field, Value in Remains {
		_CWAL_SpyTimers()
		CapsWordAutoOff.%Field% := Value
		Lines := TestCaptureLog(CapsWordAutoOffDisarm)
		AssertEqual("[DEBUG] [CapsWord] Auto-off disarmed.", Lines[Lines.Length], Field . " alone was still something to clear")
	}
}
Test("capsword auto-off: whatever an activation left is cleared and logged", _CWAL_AnyRemainIsLogged)

_CWAL_MotionPollRuns() {
	global CapsWordEnabled
	try {
		_CWAO_ArmWith([], Map("pointer_motion", 1))
		for Pair in CapsWordAutoOff.Subscriptions
			AssertEqual("CapsWord", HookDispatcher._subscriber_names.Get(Pair[1] . ":" . ObjPtr(Pair[2]), ""),
				"a slow listener is reported under its owner's name")
		Generation := CapsWordAutoOff.Generation
		CapsWordAutoOff.LastPointer := _CapsWordAutoOffPointerPosition()
		_CapsWordAutoOff_OnMotionPoll(Generation)
		AssertTrue(CapsWordEnabled, "a still pointer keeps CapsWord")
		CapsWordAutoOff.LastPointer := "elsewhere"
		Suspend(true)
		_CapsWordAutoOff_OnMotionPoll(Generation)
		AssertTrue(CapsWordEnabled, "a paused driver ends nothing")
		Suspend(false)
		Started := A_TickCount
		while CapsWordEnabled && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10)
		AssertFalse(CapsWordEnabled, "the poll itself sees the pointer moved")
	} finally {
		Suspend(false)
		_CWAO_Reset()
	}
}
Test("capsword auto-off: the pointer is polled while CapsWord is on, and only a move ends it", _CWAL_MotionPollRuns)

_CWAL_PointerInScreenCoordinates() {
	Window := Gui(, "Ergopti pointer origin")
	Window.AddText("w80", "x")
	try {
		Window.Show("x140 y110")
		WinActivate("ahk_id " . Window.Hwnd)
		WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)
		CoordMode("Mouse", "Client")
		Point := Buffer(8, 0)
		DllCall("GetCursorPos", "Ptr", Point)
		AssertEqual(NumGet(Point, 0, "Int") . "," . NumGet(Point, 4, "Int"), _CapsWordAutoOffPointerPosition(),
			"a window that comes to the front is no pointer motion")
	} finally
		Window.Destroy()
}
Test("capsword auto-off: the pointer is placed on the screen, not in the active window", _CWAL_PointerInScreenCoordinates)

_CWAL_ArmingRefused() {
	global CapsWordEnabled, _LOGGER_TEST_SINK
	Saved := CapsWordAutoOff.Configured, Lines := []
	Overtake(Line) {
		Lines.Push(SubStr(Line, InStr(Line, "[")))
		if InStr(Line, "before the configuration read")
			CapsWordAutoOffDisarm()
	}
	ArmOvertaken() {
		global _LOGGER_TEST_SINK := Overtake
		AssertEqual(0, CapsWordAutoOffArm(_CWAO_Recorder()), "a newer change wins")
	}
	try {
		_CWAO_ArmWith([])
		_CWAO_ClearFlag()
		AssertEqual(0, CapsWordAutoOffArm(_CWAO_Recorder()), "a CapsWord that is off arms nothing")
		AssertFalse(CapsWordAutoOff.Armed is Map)
		CapsWordEnabled := true
		CapsWordAutoOff.Configured := ""
		TestCaptureLog(ArmOvertaken)
		AssertFalse(CapsWordAutoOff.Armed is Map)
		AssertEqual("[DEBUG] [CapsWord] Auto-off armed before the configuration read " . Chr(0x2014) . " using the manifest defaults.", Lines[1])
	} finally {
		CapsWordAutoOff.Configured := Saved
		_CWAO_Reset()
	}
}
Test("capsword auto-off: a CapsWord switched off or overtaken while arming stays disarmed", _CWAL_ArmingRefused)





; ==============================
; ==============================
; ======= 2/ Late events =======
; ==============================
; ==============================

_CWAL_EventsOfARetiredActivation() {
	global CapsWordEnabled
	try {
		_CWAO_ArmWith(["space"], Map(), 3600)
		Now := CapsWordAutoOff.Generation, Old := Now - 1
		AssertTrue(_CapsWordAutoOffActive(Now))
		AssertEqual(0, _CapsWordAutoOffActive(Old), "an older activation is over")
		_CapsWordAutoOff_OnIdle(Old)
		AssertTrue(CapsWordEnabled && CapsWordAutoOff.IdleRunning, "its delay does not touch the new one")
		Suspend(true)
		_CapsWordAutoOff_OnIdle(Now)
		Suspend(false)
		AssertTrue(CapsWordEnabled, "a paused driver ends nothing")
		AssertFalse(CapsWordAutoOff.IdleRunning, "the delay has run all the same")
		_CWAO_ClearFlag()
		AssertEqual(0, _CapsWordAutoOffActive(Now), "a flag cleared elsewhere ends the listeners")
		AssertFalse(CapsWordAutoOff.Armed is Map)
		; On again, not armed yet: every late event finds nothing to judge with.
		CapsWordEnabled := true
		Now := CapsWordAutoOff.Generation
		Late := TestCaptureLog(_CWAL_EveryLateEvent.Bind(Now))
		AssertEqual(0, Late.Length, "and leaves CapsWord as it is")
		AssertTrue(CapsWordEnabled)
	} finally {
		Suspend(false)
		_CWAO_Reset()
	}
}
_CWAL_EveryLateEvent(Generation) {
	AssertEqual(0, _CapsWordAutoOffActive(Generation), "nothing is armed")
	_CapsWordAutoOffEnd(Generation, "late")
	CapsWordAutoOffObserveOutput(" ")
	CapsWordAutoOffObserveKeystroke("{F5}")
	_CapsWordAutoOff_OnChar(Generation, 0, " ")
	_CapsWordAutoOff_OnKeyDown(Generation, 0, 0x74, 0)
	_CapsWordAutoOff_OnIdle(Generation)
	_CapsWordAutoOff_OnPointer(Generation, "middle_click")
	_CapsWordAutoOff_OnMotionPoll(Generation)
}
Test("capsword auto-off: a late event of an ended activation changes nothing", _CWAL_EventsOfARetiredActivation)

; The error net clears the flag alone; the listeners disarm at the next real event.
_CWAL_NothingTypedIsNoEvent() {
	try {
		_CWAO_ArmWith(["space"])
		Generation := CapsWordAutoOff.Generation
		_CWAO_ClearFlag()
		for Nothing in ["", 5] {
			CapsWordAutoOffObserveOutput(Nothing)
			AssertEqual(Generation, CapsWordAutoOff.Generation, "output that holds no text is no event")
		}
		CapsWordAutoOffObserveOutput("word")
		AssertTrue(CapsWordAutoOff.Generation > Generation, "any text sent is one")
		AssertFalse(CapsWordAutoOff.Armed is Map)
	} finally
		_CWAO_Reset()
}
Test("capsword auto-off: output without text does not wake the listeners", _CWAL_NothingTypedIsNoEvent)

_CWAL_KeyDuringARestart() {
	Saved := CapsWordAutoOff.ModsFn, Spies := 0
	; CapsWord ends and starts again while a letter of the first one is judged.
	Restart() {
		_CWAO_ArmWith([], Map(), 3600)
		Spies := _CWAL_SpyTimers()
		CapsWordAutoOff.Armed["idle_ms"] := 1
		return []
	}
	try {
		_CWAO_ArmWith([], Map(), 0)
		_CapsWordAutoOff_OnKeyDown(CapsWordAutoOff.Generation, 0, 0x41, 0)
		AssertFalse(CapsWordAutoOff.IdleRunning, "without a delay a letter starts none")
		_CWAO_ArmWith([], Map(), 3600)
		CapsWordAutoOff.ModsFn := Restart
		_CapsWordAutoOff_OnKeyDown(CapsWordAutoOff.Generation, 0, 0x41, 0)
		_CWAL_LetTimersRun()
		AssertEqual(0, Spies["idle"].Calls, "the letter does not restart the new delay")
	} finally {
		CapsWordAutoOff.ModsFn := Saved
		if IsObject(Spies)
			SetTimer(Spies["idle"], 0)
		_CWAO_Reset()
	}
}
Test("capsword auto-off: a key of the first CapsWord does not restart the delay of the next", _CWAL_KeyDuringARestart)

_CWAL_DelayThatRanOut() {
	Spies := 0
	try {
		_CWAO_ArmWith([], Map(), 3600)
		Spies := _CWAL_SpyTimers()
		CapsWordAutoOff.Armed["idle_ms"] := 1
		_CapsWordAutoOff_OnKeyDown(CapsWordAutoOff.Generation, 0, 0x41, 0)
		Started := A_TickCount
		while Spies["idle"].Calls == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(5)
		AssertEqual(1, Spies["idle"].Calls, "control: a letter restarts a running delay")
		Suspend(true)
		_CapsWordAutoOff_OnIdle(CapsWordAutoOff.Generation)
		Suspend(false)
		_CapsWordAutoOff_OnKeyDown(CapsWordAutoOff.Generation, 0, 0x41, 0)
		_CWAL_LetTimersRun()
		AssertEqual(1, Spies["idle"].Calls, "one that ran out during a pause is not started again")
	} finally {
		Suspend(false)
		if IsObject(Spies)
			SetTimer(Spies["idle"], 0)
		_CWAO_Reset()
	}
}
Test("capsword auto-off: a letter restarts a running delay, not one that ran out", _CWAL_DelayThatRanOut)

_CWAL_ReplacedWhileEnding() {
	try {
		_CWAO_ArmWith([], Map(), 0)
		Generation := CapsWordAutoOff.Generation
		CapsWordAutoOff.DefineProp("EndFn", {Get: (*) => (CapsWordAutoOffDisarm(), _CWAO_Recorder()), Set: (*) => 0})
		Lines := TestCaptureLog(() => _CapsWordAutoOffEnd(Generation, "late"))
		for Line in Lines
			AssertFalse(InStr(Line, "switched off"), "only the change that came first is logged")
		AssertTrue(Lines.Length > 0)
		AssertEqual(0, _CWAO_Ended.Length)
	} finally {
		CapsWordAutoOff.DefineProp("EndFn", {Value: ""})
		_CWAO_Reset()
	}
}
Test("capsword auto-off: a CapsWord replaced while it ends is not ended twice", _CWAL_ReplacedWhileEnding)





; ================================================
; ================================================
; ======= 3/ Settings while CapsWord is on =======
; ================================================
; ================================================

_CWAL_ChangesAreLoggedAndRefused() {
	_CWAO_WithDefaultSettings(Body)
	Body(Fixture) {
		Path := "shortcuts.caps_word.idle_timeout_seconds"
		try {
			_CWAO_ArmWith([], Map(), 0)
			Generation := CapsWordAutoOff.Generation
			Lines := TestCaptureLog(() => AssertFalse(CapsWordAutoOffStore(Path, 3, Fixture.directory)))
			AssertEqual(Generation, CapsWordAutoOff.Generation, "a refused change leaves the running CapsWord alone")
			AssertContains(_CWAA_Join(Lines), "the CapsWord auto-off settings", "the refusal says which settings")
			Lines := TestCaptureLog(() => AssertTrue(CapsWordAutoOffStore(Path, 7)))
			AssertEqual(7, TOML_ParseFreshFile(Fixture.path)["shortcuts.caps_word"]["idle_timeout_seconds"],
				"without a path the driver's own file is written")
			AssertContains(_CWAA_Join(Lines), "[INFO] [CapsWord] Auto-off settings changed (" . Path . "): delay=7000 ms,")
			AssertEqual(7000, CapsWordAutoOff.Armed["idle_ms"], "and the running CapsWord follows")
		} finally
			_CWAO_Reset()
	}
}
Test("capsword auto-off: a change is logged with its path, a refused one touches nothing", _CWAL_ChangesAreLoggedAndRefused)

_CWAL_RearmNeedsARunningCapsWord() {
	try {
		_CWAO_ArmWith([])
		CapsWordAutoOff.EndFn := ""
		AssertEqual("Error at _CapsWordAutoOffRearmActive: CapsWord auto-off: an armed CapsWord has no end function.",
			TestLayerThrown(_CapsWordAutoOffRearmActive))
		_CWAO_ClearFlag()
		Generation := CapsWordAutoOff.Generation
		AssertEqual(0, _CapsWordAutoOffRearmActive(), "a CapsWord that is off is not armed again")
		AssertEqual(Generation, CapsWordAutoOff.Generation)
	} finally
		_CWAO_Reset()
}
Test("capsword auto-off: only a running CapsWord takes new settings", _CWAL_RearmNeedsARunningCapsWord)

_CWAL_StoredShapes() {
	Prepared := _CapsWordAutoOffPrepareStore("shortcuts.caps_word.keys.deletion", 5, CapsWordAutoOffReadValues(Map()))
	AssertEqual(1, Prepared.value, "a switch is stored as true or false")
	AssertEqual(1, Prepared.values["key_kinds"]["deletion"])
	Saved := [CapsWordAutoOff.Values, CapsWordAutoOff.Configured]
	try
		AssertEqual(1, _CapsWordAutoOffPublishStore(Prepared.values, Prepared.policy), "the commit is acknowledged")
	finally
		CapsWordAutoOff.Values := Saved[1], CapsWordAutoOff.Configured := Saved[2]
	Reason := ""
	for Seconds in [4000, -1, "soon"] {
		AssertEqual("", _CapsWordAutoOffNativeIdleMs(Seconds, &Reason), Seconds . " s is no delay")
		AssertEqual("invalid_idle_timeout", Reason)
	}
	AssertEqual(1, _CapsWordAutoOffNativeIdleMs(0.0005), "the smallest delay is one millisecond")
	Values := CapsWordAutoOffReadValues(Map())
	Values["terminators"] := ["hyphen"]
	AssertEqual("", _CapsWordAutoOffCompileNativePolicy(Values, &Reason))
	AssertEqual("unknown_terminator", Reason)
	Values["idle_timeout_seconds"] := -1
	AssertEqual("", _CapsWordAutoOffCompileNativePolicy(Values, &Reason))
	Switches := _CapsWordAutoOffReadSwitches(Map("shortcuts.caps_word.keys", Map("deletion", "yes")), "shortcuts.caps_word.keys", ["deletion"])
	AssertEqual(0, Switches["deletion"], "a wrong switch reads as its own default, off")
	AssertEqual(0, _CapsWordAutoOffReadSwitches(Map(), "shortcuts.caps_word.keys", ["deletion"])["deletion"], "an absent one too")
}
Test("capsword auto-off: each setting is stored and refused in its own shape", _CWAL_StoredShapes)

; The parsed cache holds true as 1, so the file itself says which was written.
_CWAL_TypesOfTheFile() {
	_CWAO_WithDefaultSettings(Body)
	Body(Fixture) {
		File := FileOpen(Fixture.path, "w", "UTF-8-RAW")
		File.Write("[shortcuts.caps_word]`nidle_timeout_seconds = true`n[shortcuts.caps_word.pointer]`nmiddle_click = 2`n")
		File.Close()
		Values := 0
		Cache := ParseConfigTomlFile(Fixture.path)
		Lines := TestCaptureLog(() => Values := CapsWordAutoOffReadValues(Cache))
		AssertEqual(10, Values["idle_timeout_seconds"], "true is no number of seconds")
		AssertEqual(1, Values["pointer"]["middle_click"], "2 is no switch")
		AssertFalse(InStr(_CWAA_Join(Lines), "[CapsWord]"), "the boot reader has already reported both")
	}
}
Test("capsword auto-off: a value of another type in the file reads as the default", _CWAL_TypesOfTheFile)

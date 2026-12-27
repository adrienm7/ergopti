; tests/unit/shortcuts/engine/test_timed_pause_rules.ahk

; ==============================================================================
; MODULE: Timed Pause Rules
; DESCRIPTION:
; A timed pause ends by itself and once: the admitted minutes, the single timer,
; the pause the user takes back by hand and the lines the log keeps. The
; suspension, the toggle and the timer are recorded stand-ins.
; ==============================================================================

#Requires AutoHotkey v2.0

; One recorded driver: its suspension, the toggles and the timers armed.
_TPR_World(Suspended := false) {
	World := { Suspended: Suspended, Toggles: 0, Armed: [], Lines: [] }
	World.Toggle := () => (World.Suspended := !World.Suspended, World.Toggles += 1)
	World.IsSuspended := () => World.Suspended
	World.Schedule := (Fn, Ms) => World.Armed.Push({ Fn: Fn, Ms: Ms })
	return World
}

_TPR_Start(World, Minutes) {
	return TimedPause_Start(Minutes, World.Toggle, World.IsSuspended, World.Schedule)
}

; Runs a test with a captured log and leaves no pause behind.
_TPR_Run(Body) {
	global _LOGGER_TEST_SINK
	Saved := _LOGGER_TEST_SINK
	World := _TPR_World()
	try {
		TimedPause_Stop((*) => 0)
		LoggerSetTestSink((Line) => World.Lines.Push(Line))
		Body.Call(World)
	} finally {
		_LOGGER_TEST_SINK := Saved
		TimedPause_Stop((*) => 0)
	}
}

_TPR_Logged(World, Fragment) {
	Count := 0
	for Line in World.Lines
		Count += InStr(Line, Fragment) ? 1 : 0
	return Count
}

_TPR_Admits() {
	Low := TimingsGet("ui", "timed_pause_min_minutes"), High := TimingsGet("ui", "timed_pause_max_minutes")
	AssertTrue(TimedPause_Admits(Low), "the shortest pause")
	AssertTrue(TimedPause_Admits(High), "the longest pause")
	AssertFalse(TimedPause_Admits(Low - 1))
	AssertFalse(TimedPause_Admits(High + 1))
	AssertFalse(TimedPause_Admits(Low + 0.5), "a fraction of a minute")
	AssertFalse(TimedPause_Admits("15"), "text is not a number of minutes")
}
Test("timed pause rules: only whole minutes within the shared bounds are admitted", _TPR_Admits)

_TPR_RefusedBody(World) {
	AssertFalse(_TPR_Start(World, 0))
	AssertEqual(0, World.Toggles, "a refused request pauses nothing")
	AssertEqual(0, World.Armed.Length)
	AssertFalse(TimedPause_Pending())
	AssertEqual(1, _TPR_Logged(World, "The timed pause of 0 min was refused."))
}
Test("timed pause rules: a refused request pauses nothing and says so", () => _TPR_Run(_TPR_RefusedBody))

_TPR_EndsOnceBody(World) {
	AssertTrue(_TPR_Start(World, 3))
	AssertTrue(World.Suspended, "paused at once")
	AssertEqual(1, World.Toggles)
	AssertTrue(TimedPause_Pending())
	AssertEqual(1, World.Armed.Length)
	AssertEqual(-180000, World.Armed[1].Ms, "one shot after three minutes")
	AssertEqual(1, _TPR_Logged(World, "Pausing for 3 min"))
	AssertEqual(1, _TPR_Logged(World, "Paused for 3 min."))
	Fire := World.Armed[1].Fn
	; The suspension settles: the tray refresh reports it.
	TimedPause_Changed(true, World.Schedule)
	Fire.Call()
	AssertFalse(World.Suspended, "the timer resumes")
	AssertEqual(2, World.Toggles)
	AssertFalse(TimedPause_Pending())
	AssertEqual(1, _TPR_Logged(World, "Timed pause of 3 min over: resumed."))
	; The user pauses again by hand; a queued second run of the timer changes nothing.
	World.Suspended := true
	TimedPause_Changed(true, World.Schedule)
	Fire.Call()
	AssertTrue(World.Suspended, "the pause ends once")
	AssertEqual(2, World.Toggles)
}
Test("timed pause rules: the pause ends by itself and only once", () => _TPR_Run(_TPR_EndsOnceBody))

_TPR_DeferredBody(World) {
	; The toggle is deferred (a prefix key is held): no suspension was seen yet.
	World.Toggle := () => (World.Toggles += 1)
	AssertTrue(_TPR_Start(World, 2))
	Fire := World.Armed[1].Fn
	World.Suspended := true
	Fire.Call()
	AssertEqual(1, World.Toggles, "a suspension the timer never saw begin stays")
	AssertFalse(TimedPause_Pending())
}
Test("timed pause rules: a pause never seen to begin is not resumed", () => _TPR_Run(_TPR_DeferredBody))

_TPR_ResumedByHandBody(World) {
	AssertTrue(_TPR_Start(World, 2))
	Fire := World.Armed[1].Fn
	TimedPause_Changed(true, World.Schedule)
	AssertEqual(1, World.Armed.Length, "a suspension arms or cancels nothing")
	World.Suspended := false
	TimedPause_Changed(false, World.Schedule)
	AssertFalse(TimedPause_Pending(), "resuming by hand cancels the timer")
	AssertEqual(2, World.Armed.Length)
	AssertEqual(0, World.Armed[2].Ms)
	AssertTrue(World.Armed[2].Fn == Fire, "the armed timer itself is canceled")
	; Paused again by hand: the canceled callback, if already queued, does nothing.
	World.Suspended := true
	Fire.Call()
	AssertTrue(World.Suspended)
	AssertEqual(1, World.Toggles)
}
Test("timed pause rules: resuming by hand cancels the timer for good", () => _TPR_Run(_TPR_ResumedByHandBody))

_TPR_UnseenResumeBody(World) {
	AssertTrue(_TPR_Start(World, 2))
	Fire := World.Armed[1].Fn
	TimedPause_Changed(true, World.Schedule)
	World.Suspended := false
	Fire.Call()
	AssertEqual(1, World.Toggles, "an already running driver is not toggled back into a pause")
	AssertFalse(World.Suspended)
}
Test("timed pause rules: a driver already running is not paused by the timer", () => _TPR_Run(_TPR_UnseenResumeBody))

_TPR_ReplaceBody(World) {
	World.Suspended := true
	AssertTrue(_TPR_Start(World, 5))
	AssertEqual(0, World.Toggles, "an already paused driver is not toggled")
	First := World.Armed[1].Fn
	AssertTrue(_TPR_Start(World, 10))
	AssertEqual(3, World.Armed.Length, "the first timer is canceled before the second is armed")
	AssertEqual(0, World.Armed[2].Ms)
	AssertTrue(World.Armed[2].Fn == First)
	AssertEqual(-600000, World.Armed[3].Ms)
	World.Armed[3].Fn.Call()
	AssertFalse(World.Suspended, "the pause in force is the timer's: it resumes it")
	AssertEqual(1, _TPR_Logged(World, "Timed pause of 10 min over"))
}
Test("timed pause rules: a new request replaces the running one", () => _TPR_Run(_TPR_ReplaceBody))

_TPR_StopBody(World) {
	World.Suspended := true
	AssertTrue(_TPR_Start(World, 5))
	Fire := World.Armed[1].Fn
	TimedPause_Stop(World.Schedule)
	AssertFalse(TimedPause_Pending())
	AssertEqual(0, World.Armed[2].Ms)
	Fire.Call()
	AssertEqual(0, World.Toggles, "a stopped pause never resumes")
	TimedPause_Stop(World.Schedule)
	AssertEqual(2, World.Armed.Length, "stopping nothing cancels nothing")
	TimedPause_Changed(false, World.Schedule)
	AssertEqual(2, World.Armed.Length, "without a timed pause a change is not ours")
}
Test("timed pause rules: a stopped pause never fires", () => _TPR_Run(_TPR_StopBody))

; The tray icon is refreshed during the boot, before this module's globals exist.
_TPR_BootBody(World) {
	global _TimedPauseTimer
	try {
		_TimedPauseTimer := unset
		TimedPause_Changed(false, World.Schedule)
		TimedPause_Changed(true, World.Schedule)
	} finally _TimedPauseTimer := 0
	AssertEqual(0, World.Armed.Length)
}
Test("timed pause rules: a change reported before boot is ignored", () => _TPR_Run(_TPR_BootBody))

; Without test seams the driver's own toggle and timer are used.
_TPR_DefaultsBody(World) {
	global _Stub_SentText
	Saved := _Stub_SentText
	try {
		_Stub_SentText := []
		AssertTrue(TimedPause_Start(1))
		AssertEqual(1, _Stub_SentText.Length, "the driver's suspend toggle is asked")
		AssertEqual("toggle_suspend", _Stub_SentText[1].kind)
		AssertTrue(TimedPause_Pending())
		TimedPause_Stop()
		AssertFalse(TimedPause_Pending())
	} finally _Stub_SentText := Saved
}
Test("timed pause rules: the driver's own toggle and timer are the defaults", () => _TPR_Run(_TPR_DefaultsBody))

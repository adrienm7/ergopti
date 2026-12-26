; tests/unit/shortcuts/engine/test_auto_click_owner_session.ahk

; ==============================================================================
; MODULE: Anti-Sleep Mode and Auto-Click Run (Windows)
; DESCRIPTION:
; The run that shortcuts/engine/auto_click.ahk owns: what starts and stops the
; auto-clicker, its timer, its link to the keep-awake session, what Ctrl+M
; does for each preset, and the ports it gives a session.
;
; ROOT CAUSE ENCODED:
; Clicks that outlived the keep-awake session, a stop or a second Ctrl+M would
; keep pressing buttons after the user took the machine back.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

class _TACR_Spawned {
	static calls := 0
}

_TACR_Spawn(Executable, Args, OnDone) {
	_TACR_Spawned.calls += 1
	return { start: (*) => true, requestTerminate: (*) => true }
}

; Ports that record the scans and see one allowed window.
_TACR_Ports(Scans) {
	return Map("foreground", (*) => Map("window", 11, "app_id", "a.exe"), "state", (*) => Map(),
		"scan", (Window, Request, Callback) => Scans.Push(Callback), "click", (*) => true,
		"now_ms", (*) => 1, "log", (*) => 0)
}

_TACR_Plan(KeepAwake := 0, AutoClick := 1) {
	return Map("keep_awake", KeepAwake, "auto_click", AutoClick, "allowed_apps", [],
		"templates", [Map("id", "t")], "text_targets", [Map("id", "a"), Map("id", "b")])
}

; Runs Body(Scans, Lines) with no run active, fake ports and the log kept.
_TACR_With(Body, FakePorts := true) {
	global ActivitySimulation, _LOGGER_DEDUP_KEY
	global _TrayRootActive, _TrayRootRequestedGeneration, _TrayRootRetryGeneration
	global _TrayRootAutomaticRetryCount, _TrayRootLatestAuthorizeFn, _TrayRootLatestWorkerFn
	global _TrayRootLatestCallerLlm
	Owner := Map()
	for Name in ["doc", "session", "coupled", "clicks", "vision_started", "ports", "timer", "last_refusal"]
		Owner[Name] := AutoClickOwner.%Name%
	Tray := [_TrayRootActive, _TrayRootRequestedGeneration, _TrayRootRetryGeneration, _TrayRootAutomaticRetryCount,
		_TrayRootLatestAuthorizeFn, _TrayRootLatestWorkerFn, _TrayRootLatestCallerLlm]
	Simulating := IsSet(ActivitySimulation) ? ActivitySimulation : false
	Scans := [], Lines := []
	try {
		AutoClickOwner.doc := 0, AutoClickOwner.session := 0, AutoClickOwner.coupled := false
		AutoClickOwner.clicks := 0, AutoClickOwner.vision_started := false, AutoClickOwner.timer := 0
		AutoClickOwner.ports := FakePorts ? _TACR_Ports(Scans) : 0
		ActivitySimulation := false
		_TrayRootActive := true
		_LOGGER_DEDUP_KEY := ""
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Body.Call(Scans, Lines)
	} finally {
		if IsObject(AutoClickOwner.timer)
			TimerCancel(AutoClickOwner.timer)
		LoggerClearTestSink()
		for Name, Value in Owner
			AutoClickOwner.%Name% := Value
		ActivitySimulation := Simulating
		_TrayRootActive := Tray[1], _TrayRootRequestedGeneration := Tray[2], _TrayRootRetryGeneration := Tray[3]
		_TrayRootAutomaticRetryCount := Tray[4], _TrayRootLatestAuthorizeFn := Tray[5]
		_TrayRootLatestWorkerFn := Tray[6], _TrayRootLatestCallerLlm := Tray[7]
	}
}

_TACR_Count(Lines, Needle) {
	Found := 0
	for Line in Lines
		Found += InStr(Line, "[AutoClick] " . Needle, true) ? 1 : 0
	return Found
}





; ====================================
; ====================================
; ======= 2/ Start, tick, stop =======
; ====================================
; ====================================

_TACR_Start(Scans, Lines) {
	AssertFalse(AutoClickStart(_TACR_Plan(1, 0)), "a plan that clicks nothing starts nothing")
	AssertFalse(AutoClickRunning())
	AssertTrue(AutoClickStart(_TACR_Plan()))
	AssertTrue(AutoClickRunning())
	Session := AutoClickOwner.session
	AssertTrue(Session.Ports == AutoClickOwner.ports)
	AssertEqual(TimingsGet("keep_awake", "auto_click_cooldown_ms"), Session.Settings["cooldown_ms"])
	AssertEqual(3000, Session.Settings["cooldown_ms"])
	AssertEqual(0.92, Session.Settings["options"]["threshold"])
	AssertEqual("sparse", Session.Settings["ocr"]["layout"])
	AssertEqual(0, AutoClickOwner.coupled, "not tied to a keep-awake session by default")
	Timer := AutoClickOwner.timer
	AssertEqual(700, Timer["Interval"], "one tick per auto_click_tick_ms")
	AssertTrue(Timer["UserCallback"] == _AutoClickTick)
	AssertEqual(1, _TACR_Count(Lines, "Auto-click started: 1 image(s), 2 text target(s)."))
	AssertFalse(AutoClickOwner.vision_started, "given ports need no screen vision")
	AssertTrue(AutoClickStart(_TACR_Plan(1, 0), true), "already running")
	AssertTrue(AutoClickOwner.session == Session, "one session at a time")
}
Test("anti-sleep run: one session starts with the plan, the shared timings and one timer",
	() => _TACR_With(_TACR_Start))

_TACR_Stop(Scans, Lines) {
	AssertTrue(AutoClickStop(), "stopping nothing succeeds")
	AssertEqual(0, _TACR_Count(Lines, "Auto-click stopped."))
	AutoClickStart(_TACR_Plan())
	Session := AutoClickOwner.session
	Timer := AutoClickOwner.timer
	AssertTrue(AutoClickStop())
	AssertFalse(AutoClickRunning())
	AssertEqual(0, AutoClickOwner.timer)
	AssertEqual(0, Timer["Fn"], "the timer is released")
	AssertEqual(2, Session.Generation, "a pending answer is ignored")
	AssertEqual(1, _TACR_Count(Lines, "Auto-click stopped."))
	_AutoClickTick()
	AssertEqual(0, Scans.Length, "a late tick does nothing")
}
Test("anti-sleep run: stop cancels the timer and retires the session", () => _TACR_With(_TACR_Stop))

_TACR_Tick(Scans, Lines) {
	global ActivitySimulation
	AutoClickStart(_TACR_Plan())
	_AutoClickTick()
	AssertEqual(1, Scans.Length, "an uncoupled run ticks without a keep-awake session")
	AutoClickStop()
	AutoClickStart(_TACR_Plan(), true)
	ActivitySimulation := true
	_AutoClickTick()
	AssertEqual(2, Scans.Length, "a coupled run ticks while the session runs")
	AssertEqual(1, AutoClickOwner.coupled)
	ActivitySimulation := false
	_AutoClickTick()
	AssertFalse(AutoClickRunning(), "the keep-awake session ended: the clicks end")
	AssertEqual(2, Scans.Length)
	AssertEqual(1, _TACR_Count(Lines, "The keep-awake session ended; automatic clicks stop with it."))
}
Test("anti-sleep run: a coupled run stops with the keep-awake session", () => _TACR_With(_TACR_Tick))

_TACR_Vision(Scans, Lines) {
	global _VendorDir
	SavedSpawn := ScreenVisionOwner.spawn_fn
	SavedVendor := _VendorDir
	ScreenVisionStop()
	try {
		; The service only checks that its worker files are there; the DLL is built by CI.
		_VendorDir := A_Temp . "\ergopti_tacr_vendor"
		DirCreate(_VendorDir)
		for Name in ["ergopti_screen_vision_worker.ps1", "ergopti_screen_vision.dll"]
			FileOpen(_VendorDir . "\" . Name, "w").Close()
		ScreenVisionOwner.spawn_fn := _TACR_Spawn
		_TACR_Spawned.calls := 0
		AssertTrue(AutoClickStart(_TACR_Plan()))
		AssertEqual(1, _TACR_Spawned.calls, "the worker is started for a real run")
		AssertEqual(1, AutoClickOwner.vision_started)
		Ports := AutoClickOwner.session.Ports
		for Name, Fn in Map("foreground", _AutoClickForeground, "state", _AutoClickState, "scan", _AutoClickScan,
			"click", _AutoClickClick, "log", _AutoClickLog, "on_click", _AutoClickOnClick)
			AssertTrue(Ports[Name] == Fn, "the Windows port " . Name)
		Before := A_TickCount
		Now := Ports["now_ms"].Call()
		AssertTrue(Now >= Before && Now <= A_TickCount, "the port clock is the tick count")
		AssertTrue(AutoClickVision(), "a second need starts nothing more")
		AssertEqual(1, _TACR_Spawned.calls)
		; The scan port hands the request to the service.
		Queue := ScreenVisionOwner.queue
		_AutoClickScan(77, Map("templates", [], "options", Map()), (*) => 0)
		Sent := JsonParse(FileRead(Queue . "\00000001.req.json", "UTF-8"))
		AssertEqual("scan", Sent["op"])
		AssertEqual(77, Sent["window_id"])
	} finally {
		ScreenVisionStop()
		ScreenVisionOwner.spawn_fn := SavedSpawn
		try DirDelete(_VendorDir, true)
		_VendorDir := SavedVendor
	}
}
Test("anti-sleep run: without given ports the screen vision starts once and the Windows ports serve",
	() => _TACR_With(_TACR_Vision, false))

_TACR_Ported(Scans, Lines) {
	global _TrayRootRequestedGeneration
	for Level, Tag in Map("info", "[INFO]", "warn", "[WARNING]", "debug", "[DEBUG]") {
		Lines.Length := 0
		_AutoClickLog(Level, "port {1} {2}", Level, "line")
		AssertEqual(1, _TACR_Count(Lines, "port " . Level . " line"), Level)
		AssertContains(Lines[Lines.Length], Tag, "at its level " . Level)
	}
	Before := _TrayRootRequestedGeneration
	_AutoClickOnClick(1, "t")
	_AutoClickOnClick(2, "t")
	AssertEqual(2, AutoClickOwner.clicks, "every click is counted")
	AssertEqual(Before + 2, _TrayRootRequestedGeneration, "and the menu shows it")
}
Test("anti-sleep run: the log port keeps its level and each click is counted", () => _TACR_With(_TACR_Ported))





; =========================
; =========================
; ======= 3/ Ctrl+M =======
; =========================
; =========================

; A document whose active preset has these two switches.
_TACR_Preset(KeepAwake, AutoClick) {
	Apps := Map("windows", [], "macos", [], "linux", [])
	AutoClickOwner.doc := Map("version", 1, "active", "p", "presets", [Map("id", "p", "name", "P",
		"keep_awake", KeepAwake, "auto_click", AutoClick, "allowed_apps", Apps, "images", [], "texts", [])])
}

; Toggles the mode with a recording keep-awake session.
_TACR_Toggle(Calls, Active, Started := true) {
	return AutoClickToggleMode((*) => (Calls.Push("start"), Started), (*) => Calls.Push("stop"), (*) => Active)
}

_TACR_Off(Scans, Lines) {
	for Entry in [[true, false, ""], [false, true, "stop"], [true, true, "stop"]] {
		_TACR_Preset(1, 1)
		if Entry[1]
			AutoClickStart(_TACR_Plan())
		Calls := []
		AssertTrue(_TACR_Toggle(Calls, Entry[2]), "turned off " . A_Index)
		AssertFalse(AutoClickRunning())
		AssertEqual(Entry[3], Calls.Length ? Calls[1] : "", "keep-awake " . A_Index)
		AssertEqual(Entry[3] = "" ? 0 : 1, Calls.Length)
	}
}
Test("anti-sleep run: Ctrl+M stops whatever part of the mode runs and starts nothing",
	() => _TACR_With(_TACR_Off))

_TACR_KeepAwakeOnly(Scans, Lines) {
	_TACR_Preset(1, 0)
	Calls := []
	AssertTrue(_TACR_Toggle(Calls, false))
	AssertEqual(1, Calls.Length)
	AssertEqual("start", Calls[1])
	AssertFalse(AutoClickRunning())
	AssertFalse(_TACR_Toggle([], false, false), "the session refused to start")
	AssertFalse(_TACR_Toggle([], false, "maybe"), "only true admits")
}
Test("anti-sleep run: a keep-awake preset starts the session alone", () => _TACR_With(_TACR_KeepAwakeOnly))

_TACR_ClickOnly(Scans, Lines) {
	_TACR_Preset(0, 1)
	Calls := []
	AssertTrue(_TACR_Toggle(Calls, false))
	AssertEqual(0, Calls.Length, "no keep-awake session")
	AssertTrue(AutoClickRunning())
	AssertEqual(0, AutoClickOwner.coupled, "the clicks live on their own")
}
Test("anti-sleep run: an auto-click preset starts the clicks alone", () => _TACR_With(_TACR_ClickOnly))

_TACR_Both(Scans, Lines) {
	for Started in [true, false] {
		_TACR_Preset(1, 1)
		Calls := []
		AssertEqual(Started, _TACR_Toggle(Calls, false, Started))
		AssertEqual("start", Calls[1])
		AssertEqual(1, AutoClickOwner.coupled, "the clicks end with the session")
		AutoClickStop()
	}
}
Test("anti-sleep run: a preset with both starts coupled clicks and reports a refused session",
	() => _TACR_With(_TACR_Both))

_TACR_Empty(Scans, Lines) {
	global _NotifierDisplaySink
	Saved := _NotifierDisplaySink
	Shown := []
	try {
		NotifierSetDisplaySink((Message, Title, Flag) => (Shown.Push(Message . "|" . Title), 1))
		_TACR_Preset(0, 0)
		Calls := []
		AssertFalse(_TACR_Toggle(Calls, false))
		AssertEqual(0, Calls.Length)
		AssertFalse(AutoClickRunning())
		AssertEqual(1, _TACR_Count(Lines, "The active anti-sleep preset keeps nothing awake and clicks nothing."))
		AssertEqual(t("keepawake.preset_empty") . "|" . t("keepawake.title"), Shown[1], "the user is told")
	} finally NotifierSetDisplaySink(Saved)
}
Test("anti-sleep run: a preset with nothing to do says so and starts nothing", () => _TACR_With(_TACR_Empty))

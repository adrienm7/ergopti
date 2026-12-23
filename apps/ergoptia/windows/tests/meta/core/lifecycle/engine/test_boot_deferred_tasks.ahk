; tests/meta/core/lifecycle/engine/test_boot_deferred_tasks.ahk

; ==============================================================================
; MODULE: Boot Deferred-Tasks Ordering Test
; DESCRIPTION:
; Guards the rule that every HEAVY off-critical-path boot task is armed only
; AFTER the driver reports "Driver fully initialised" — never mid-boot.
;
; WHY THIS MATTERS (the regression this encodes):
;   AHK runs startup as one interruptible auto-execute thread. A SetTimer armed
;   mid-boot (e.g. in the metrics block) fires roughly its-delay later, WHILE the
;   ~5400-hotstring registration is still running, and AHK preempts that thread
;   to run the timer. Two concrete failures were observed when WPMWidget_Show was
;   armed mid-boot:
;     1. WebView2's ~3 s cold-start was dragged back into contention with the
;        registration, re-inflating time-to-ready by ~2.5 s.
;     2. The interruption pumped the message queue, so a tray click the user had
;        queued during startup was painted against a half-built menu (the
;        "menu shows only the first items" bug).
;   Arming after "ready" means the countdowns start once the critical path is
;   done, so the tasks fire on the idle message loop with the menu fully built.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ..\..\..\..\test_framework.ahk





; =====================================
; =====================================
; ======= 1/ Test registrations =======
; =====================================
; =====================================

_MetaCheckBootDeferredTasks() {
	; Locate Ergoptia.ahk relative to the tests/ directory.
	SplitPath(A_ScriptDir, , &WindowsDir)
	BootFile := WindowsDir . "\Ergoptia.ahk"

	Body := ""
	try Body := FileRead(BootFile)
	Assert(Body != "", "Ergoptia.ahk must be readable for the deferred-tasks meta-test")

	; Locate the executable ready log rather than its earlier explanatory comments.
	; The exact call also keeps a future comment edit from moving this boundary.
	ReadyMarker := "LoggerSuccess(" . Chr(34) . "ErgoptiPlus" . Chr(34) . ", "
		. Chr(34) . "Driver fully initialised"
	ReadyPos := InStr(Body, ReadyMarker)
	Assert(ReadyPos > 0,
		"Ergoptia.ahk must execute the 'Driver fully initialised' ready log")

	; The emoji/symbol hotstrings reserve their rank during the synchronous
	; registration and register their rows in slices only once ready: a slice
	; armed before ready would preempt the boot exactly as described above.
	HotstringsPos := InStr(Body, "RegisterAllHotstrings(true, true)")
	PrefixIndexPos := InStr(Body, "TimerArmOneShotMs(HotstringPrefixWatcherRebuildIndex, 1)")
	SlicesPos := InStr(Body, "HSE_DeferredRegistrationStart()")
	Assert(HotstringsPos > 0,
		"Ergoptia.ahk must register the hotstrings synchronously at boot")
	; Maintainer decision, 4 December 2026: the trigger index (near-miss analytics,
	; never expansion or the preview row) is built once ready.
	Assert(PrefixIndexPos > ReadyPos,
		"the prefix trigger index must be built by a one-shot timer armed after ready")
	Assert(HotstringsPos < ReadyPos,
		"the boot hotstring registration, which reserves the emoji/symbol rank, must precede ready")
	Assert(SlicesPos > ReadyPos,
		"the emoji/symbol slices must start only after the driver reports ready")
	Assert(InStr(Body, "SetTimer(RegisterEmojisSymbolsDeferred") = 0,
		"the boot entrypoint must not arm the emoji/symbol pass as one timer")

	; Every remaining heavy deferred task must be armed strictly AFTER the ready
	; marker. InStr returns the FIRST occurrence, so Pos > ReadyPos proves NO
	; occurrence sits before ready — exactly the regression we must prevent.
	for _, Probe in [
		"SetTimer(WPMWidget_BootShow",
		"SetTimer(BuildLanguageMenuDeferred" ] {
		Pos := InStr(Body, Probe)
		Assert(Pos > 0, "Ergoptia.ahk must arm '" . Probe . "...' at boot")
		Assert(Pos > ReadyPos,
			"'" . Probe . "...' must be armed AFTER 'Driver fully initialised' "
			. "(arm at offset " . Pos . ", ready at " . ReadyPos . ") so the deferred "
			. "task never preempts the still-running hotstring registration")
	}
	; Work that serves no keystroke and no tray row starts after ready: the browser
	; warm-up held the boot thread and interrupted the registration, the developer
	; watcher walked the whole source tree before ready (field log, 3 December 2026).
	for _, Probe in [
		"WebView_BeginBrowserWarmup()",
		"DriverControl_Start()",
		"DevSourceWatcher_Start(",
		"FieldRun_Start(",
		"KL_IngestStart()",
		"TimerArmOneShotMs(DictionaryLayer_BootStart, 1)" ] {
		Pos := InStr(Body, Probe)
		Assert(Pos > 0, "Ergoptia.ahk must call '" . Probe . "' at boot")
		Assert(Pos > ReadyPos,
			"'" . Probe . "' must run after 'Driver fully initialised' (call at offset "
			. Pos . ", ready at " . ReadyPos . "): it serves no keystroke and no tray row")
	}
	; The metrics ingest replays the journal with a durable append. KL_Init armed it
	; 250 ms later, in the middle of the boot; the boot now publishes it unarmed.
	Assert(InStr(Body, "KL_Init(KL_MetricsDirFor(_ConfigDir), true)") > 0,
		"the boot must initialise keystats with its ingest deferred to ready")
	InitBody := _DriverFuncBody("KL_Init")
	Assert(InStr(InitBody, '"arm", !DeferIngest') > 0,
		"KL_Init must publish the ingest timers unarmed when the boot defers them")
	; Metrics serve no keystroke: they start once the last keyboard owner is installed,
	; so a long history never delays the first key (boot-keys-before-metrics).
	WatcherPos := InStr(Body, "`nHotstringPrefixWatcherInit()")
	ServedPos := InStr(Body, "`nReloadTimingKeysServed(")
	Assert(WatcherPos > 0 && ServedPos > WatcherPos, "the keys count as served once the prefix watcher runs")
	for _, Probe in ["`t`tMF_StartFocusRefresh()", "KL_Init(KL_MetricsDirFor(_ConfigDir), true)", "KL_CaptureStart("] {
		Pos := InStr(Body, Probe)
		Assert(Pos > ServedPos && Pos < ReadyPos,
			"'" . Trim(Probe, "`t") . "' must start between the first served key and ready")
	}
	Assert(InStr(Body, "SetTimer(LLM_Menu_RequestBuild") == 0,
		"the entrypoint must not arm LLM independently of the deferred root publication owner")
}

Test("meta boot: heavy deferred timers armed after 'ready'", _MetaCheckBootDeferredTasks)

; tests/fixtures/core/lifecycle/moments/lifecycle_neighbour_moments_body.ahk

; ==============================================================================
; MODULE: Neighbor Moments Of The Lifecycle
; DESCRIPTION:
; One thing the pause, the reload, the hand-off marker or the tray promise their
; neighbors per line. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\..\stand_ins\lifecycle_moments.ahk

; The layout owner fails only where a story says so.
LayoutDone := 1
PauseLayoutSwitch_Apply := (Why) => (Story.Say("layout " . Why), LayoutDone)
TimerSetCallback := (Fn, Ms) => Story.Say("timed pause stopped " . Ms)
_PrefixIndexRebuildPending := true
Moment(Label, Work, Said := 0) => Story.One(Label, () => (Fresh(), Answer := Work(), Story.Trace := "", Answer), Said)

Moment("a resume with a rebuild owed and no index", () => Ergopti_OnSuspendResume())

; The pause intent on disk, over files held in memory.
Files := Map()
Usual.Answers["FSWriteDurable"] := {Do: (Path, Content) => (Files[Path] := Content, 1)}
Usual.Answers["FSRead"] := {Do: (Path) => Files.Get(Path, "")}
Usual.Answers["FSStrictExists"] := {Do: (Path) => Files.Has(Path)}
Usual.Answers["FSAtomicMoveReplace"] := {Do: (From, To) => (Files[To] := Files.Delete(From), 1)}
Usual.Answers["FSDeleteStrict"] := {Do: (Path) => (Files.Has(Path) ? Files.Delete(Path) : 0, 1)}
Published() {
	Answer := _SuspendHandoffPrepareMarker("C:\m") . _SuspendHandoffCommitMarker("C:\m")
	Answer .= " live=" . Files.Get("C:\m", "none") . " pending=" . Files.Has("C:\m.pending")
	Answer .= " other kept=" . _SuspendHandoffRetractMarker("C:\m", "2") . Files.Has("C:\m")
	return Answer . " withdrawn=" . _SuspendHandoffRetractMarker("C:\m", "1") . Files.Has("C:\m")
}
Moment("an intent published and withdrawn", Published)
Canceled() {
	Files.Clear()
	Answer := _SuspendHandoffPrepareMarker("C:\m")
	return Answer . Files.Has("C:\m.pending") . " " . _SuspendHandoffCancelMarker("C:\m") . Files.Has("C:\m.pending")
}
Moment("an intent canceled", Canceled)
NoLocator() {
	global _PathsFile := ""
	return "<" . _SuspendMarkerPath() . ">"
}
Moment("a marker without a locator", NoLocator)

; A bundle the caller lends stays the caller's when the reload stops before its launch.
Lent() => ReloadPreservingSuspend(0, {Name: "lent"}, (*) => 0) . " released=" . Told("_ConfigWriteTerminalRelease")
Moment("a lent bundle that owns another path", Lent, Map("_ConfigWriteLeaseSelectOwner1", 0))
Raising() {
	try ReloadPreservingSuspend()
	catch as Err
		return Err.Message . " released=" . Told("_ConfigWriteTerminalRelease(lease)")
	return "no error"
}
Moment("an owned bundle when the launch raises", Raising, Map("_ConfigWriteTerminalAuthorize1", Error("no authority")))

QuitLayout() => _LifecycleApplyQuitLayout() . " logged=" . Told("E<quit transition owner 'keyboard-layout' failed: returned false.>")
Moment("a quit layout that switches", QuitLayout)
Failing() {
	global LayoutDone := 0
	Answer := QuitLayout()
	LayoutDone := 1
	return Answer
}
Moment("a quit layout that does not", Failing)

; A pause that left debt asks to be compensated by the transition that drives it.
Compensation := {Do: (Suspended, Enter, Resume, SuspendFn, Icon, Needs) => (Enter(), Story.Say("needs " . Needs()), 1)}
Watched() {
	Suspend(1)
	_SuspendStateWatchdog()
	Suspend(0)
	return Told("needs 1")
}
Moment("a pause with a step that failed", Watched, Map("_LLM_NavEventOwnerApplyExternalSuspendTransition1", Compensation, "SIHO_StopAll1", Error("held")))

; The tray.
Built() {
	global _MenuPopulationBuilding
	_TrayRootBuildBoot(0)
	return "owner=" . (_MenuPopulationBuilding is MenuPopulation) . " left=" . _MenuPopulationBuilding
}
Moment("a tray published", Built)
Moment("a tray refused", () => _TrayRootBuildBoot(0) . " " . Told("BootProfile_StageAbort(tray menu,publication refused (status 0); the build will be retried)"), Map("initMenu1", 0))
AiOff() {
	_TrayRootBuildBoot(0)
	return Told("LLM_Menu_RequestBuild(boot)")
}
Moment("the AI submenu while the AI is off", AiOff, Map("_TrayRootScheduleBootProjectionIfDisabled1", {Do: (Enabled, Fn, *) => (Fn(), 0)}))
AiByApi() {
	_TrayRootBuildBoot(0)
	Story.Trace := ""
	Fire()
	return Told("LLM_Menu_RequestBuild(boot)")
}
Fire() => Timers[Timers.Length]()
Moment("the AI submenu of the api backend", AiByApi)

A_TrayMenu.Delete()
A_TrayMenu.Add(MenuSuspend, (*) => 0)
Ticked() => (DllCall("GetMenuState", "ptr", A_TrayMenu.Handle, "uint", 0, "uint", 0x400, "uint") & 0x8) ? 1 : 0
Ticks() {
	Suspend(1)
	UpdateTrayIcon()
	Answer := Ticked()
	Suspend(0)
	UpdateTrayIcon()
	return Answer . Ticked()
}
Moment("the pause row is ticked while paused", Ticks)
Claimed() {
	global _TimedPauseTimer := () => 0, _TimedPauseOwned := false
	Suspend(1)
	UpdateTrayIcon()
	Answer := _TimedPauseOwned
	Suspend(0)
	UpdateTrayIcon()
	return Answer . " " . Told("timed pause stopped 0")
}
Moment("a resume by hand ends a timed pause", Claimed)

; tests/fixtures/core/lifecycle/lifecycle_neighbours_body.ahk

; ==============================================================================
; MODULE: Lifecycle With Its Neighbours
; DESCRIPTION:
; The lifecycle in a script that has every optional neighbour: each is called with
; what it is told. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\stand_ins\lifecycle_doors.ahk

global AiOffVariant_ScheduleRefresh, DisableCapsWord, GameChatMode_OnPause, GameKeys_ReleaseAll, GestureScreenshotCancelAll, GetSelectionCancel, HSE_HardReset, HotstringPrefixWatcherOnResume
global HotstringPrefixWatcherOnSuspend, HotstringPrefixWatcherRebuildIndex, KLWV_OnSuspendResume, KL_Mig_OnResume, KL_Mig_OnSuspend, KL_Watchers_OnSuspend, KeylayoutEmulation_ResetDeadKey
global LLM_Agent_OnSuspend, LLM_AuxInvalidate, LLM_Menu_ApiPrivateBeginShutdown, LLM_Menu_ApiPrivateRefuseShutdown, LLM_Menu_LocalServersOnSuspend, LLM_Menu_LocalServersPrepareShutdown
global LLM_Menu_LocalServersResumeFinished, LLM_Menu_LocalServersShutdownRefused, LLM_Menu_OnResume, LLM_Menu_ServiceBuilds, LLM_NavEventOwner_QuiesceForLifecycle, NotifierSend, NotifyPauseState
global PauseLayoutSwitch_Apply, PauseLayoutSwitch_IsUserQuit, ProgramActions_Stop, RawTouchpadOnPause, ScreenBrightnessCancel, ScriptShortcutPausedChordsCarry, ScriptShortcutPausedChordsOnSuspend
global StartActivitySimulation, TakeNoteRevokePending, TapCopyCheckStop, TrayMenu_RebuildForPauseState, Updater_OnSuspendResume, UserHotstringsInvalidate, WPMTrayReadout_HideForPause
global WebViewHost_OnSuspendResume, WorkflowsAbortAll, _ConfigFullSavePublicationDebtNeedsRetention, _MI_LayoutRearmForPause, _ResetPrefixBuffer, _TrayRootOnSuspendEnter, _TrayRootServiceRetained
Doors(A_LineFile)
class Hook {
	static Stop() => Story.Ask("Hook.Stop", 1)
}
class MetricsShortcuts {
	static enabled := true
}
class Click {
	static NotifyReady() => Story.Say("ready to click")
}
ActivitySimulation := true, Features := Map("shortcuts", Map(ConfigLeaf.WRAP_TEXT_IF_SELECTED, true)), _DriverInputInitPending := false, _DriverSmokeInputQuarantined := false, _LLM_Bridge_Active := true, _MagicKeyEditorInputHook := Hook, _SpaceHoldInputHook := Hook, _PathsFile := "C:\cfg\paths.toml", _PrefixIndexRebuildPending := true, _TrayStartupClick := Click
#Include lifecycle_scenarios.ahk

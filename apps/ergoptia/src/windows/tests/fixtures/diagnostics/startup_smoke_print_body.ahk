; tests/fixtures/diagnostics/startup_smoke_print_body.ahk

; ==============================================================================
; MODULE: What The Startup Smoke Prints
; DESCRIPTION:
; Prints one line through the probe's own port, in a process whose output the test
; reads. The driver's functions the ports name are only names here.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#Warn All, Off

ToggleSuspend(*) => 0
LoggerPrepareShutdown(*) => 0
StartupSmokePublishFullSave(*) => 0
StartupSmokePublishReady(*) => 0
StartupSmokeAwaitObserver(*) => 0
PLC_ExitProcessNow(*) => 0
DriverMutex_ResidentLives(*) => 0
DriverSmokeInput_Decide(*) => 0
LoggerInfo(*) => 0
TickExpired(*) => 0
#Include ../../../diagnostics/engine/field_run/startup_smoke_boot.ahk

StartupSmokeBoot.Ports()["print"].Call("phase=é`n")
ExitApp(0)

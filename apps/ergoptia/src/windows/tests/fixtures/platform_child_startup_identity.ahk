; tests/fixtures/platform_child_startup_identity.ahk

; ==============================================================================
; MODULE: Startup Identity Fixture
; DESCRIPTION:
; Loads the startup receipts alone and tells the runtime identity they are signed
; with, as a source run or as a released build.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\diagnostics\engine\field_run\startup_smoke.ahk

Identity() {
	Known := _StartupSmokeRuntimeIdentity()
	Out("compiled=" . Known.compiled . " own=" . (Known.pid = ProcessExist())
		. " script=" . (Known.executable = A_ScriptFullPath))
}

ChildMain(Map("identity", Identity))

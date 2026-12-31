; tests/fixtures/platform_child_error_dialog.ahk

; ==============================================================================
; MODULE: Error Window State Fixture
; DESCRIPTION:
; Loads the error window's owner alone and tells its state before anything started
; it.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\diagnostics\ui\error_dialog.ahk

State() {
	Out(ED_WIDTH . "x" . ED_HEIGHT . " " . ED_VHOST . " " . ED_BOOT_RETRY_MS)
	Out("enabled " . ErrorDialog_IsEnabled() . ", policy " . _ED_Policy . ", decisions " . _ED_Decisions)
	Out("busy " . _ED_Busy . ", pending " . _ED_PendingRecord . ", folded " . _ED_Folded . ", closed " . _ED_ResetDone)
	Out("session " . _ED_Session . ", opening " . _ED_OpeningHost . ", retired " . _ED_RetiredHosts.Length . ", epoch " . _ED_WindowEpoch)
}

ChildMain(Map("state", State))

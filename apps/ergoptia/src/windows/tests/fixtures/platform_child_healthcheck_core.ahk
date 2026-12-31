; tests/fixtures/platform_child_healthcheck_core.ahk

; ==============================================================================
; MODULE: Diagnostics Core Fixture
; DESCRIPTION:
; Loads the diagnostics window's owner alone and tells its state before anything
; opened it, which no test of the shared suite process can still see.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\_generated\identifiers.ahk
#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\diagnostics\ui\healthcheck\core.ahk

Fresh() {
	Out(_HC_Join(["<" . _HealthCheckLastError . ">", _HealthCheckWarnCount, _HealthCheckErrCount, _HealthCheckWindowControl,
		_HC_WindowlessEffects, _HC_Config], " "))
	Out(_HC_Join([HC_WIDTH, HC_HEIGHT, _HC_WindowEpoch, _HC_ResetDone, _HC_Session, "<" . _HC_ReuseKey . ">",
		_HC_OpenStarted], " "))
	Out(_HC_Join([_HC_Opening, _HC_PendingOpen, _HC_RequestSerial, _HC_PendingSerial, _HC_CloseDuringOpen, _HC_Retiring], " "))
}
; The counters before their module is loaded, as an early error finds them.
Early() {
	global _HealthCheckWarnCount := unset, _HealthCheckErrCount := unset, _HealthCheckLastError := unset
	HealthCheck_RecordError("early"), HealthCheck_RecordWarn()
	Out(_HealthCheckLastError . " " . _HealthCheckErrCount . " " . _HealthCheckWarnCount)
}

ChildMain(Map("fresh", Fresh, "early", Early))

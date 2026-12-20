; tests/meta/diagnostics/ui/test_healthcheck_recordwarn_called.ahk

; ==============================================================================
; MODULE: HealthCheck RecordWarn Meta Test
; DESCRIPTION:
; Static source guard for the "healthcheck-recordwarn-never-called" finding.
; ==============================================================================

#Requires AutoHotkey v2.0

_THR_Check() {
	Src := _DriverDirsConcat("shortcuts/engine", "metrics/engine", "keyboard/engine", "onboarding/engine", "hotstrings/engine", "diagnostics/engine/reports", "diagnostics/engine/field_run", "apps/engine", "ai/engine", "tray", "menu/engine", "settings/engine", "platform/input", "core/ui/engine", "core/timing/engine", "core/text/engine", "core/network/engine", "core/logger/engine", "core/lifecycle/engine", "core/i18n/engine", "core/fs/engine")
	Assert(Src != "", "Source file logger.ahk must exist")
	Assert(InStr(Src, "HealthCheck_RecordWarn()") > 0, "logger.ahk must call HealthCheck_RecordWarn")
	Assert(InStr(Src, "HealthCheck_RecordError(Line)") > 0, "logger.ahk must record the full ERROR line")
}

Test("HealthCheck: logger increments warn/err counters", _THR_Check)

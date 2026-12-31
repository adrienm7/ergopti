; tests/fixtures/platform_child_day_log.ahk

; ==============================================================================
; MODULE: Day Log Fixture
; DESCRIPTION:
; Loads the day log alone, to ask it for an attachment before any was prepared.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\diagnostics\ui\healthcheck\day_log.ahk

ChildMain(Map("fresh", () => Out(HealthCheck_DayLogRetained(Map("day_log_attachment", 1)))))

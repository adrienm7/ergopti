; tests/fixtures/core/lifecycle/lifecycle_alone_body.ahk

; ==============================================================================
; MODULE: Lifecycle Without Neighbours
; DESCRIPTION:
; The lifecycle in a script that has none of its optional neighbours: each of
; them is left out, and nothing else changes. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\stand_ins\lifecycle_doors.ahk

#Include lifecycle_scenarios.ahk

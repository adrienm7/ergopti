; tests/fixtures/diagnostics/sampler_window.ahk

; ==============================================================================
; MODULE: Fake Ordinary Window
; DESCRIPTION:
; An ordinary window that carries the title of a sampled script and shows a view
; of executed lines in its edit field: the line sampler must leave it alone.
;
; Arguments: <window title> <ready file> <view file>
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon

Ordinary := Gui("+AlwaysOnTop", A_Args[1])
Ordinary.Add("Edit", "w300 h100", FileRead(A_Args[3], "UTF-8"))
Ordinary.Show("NoActivate")
FileAppend("ready", A_Args[2])
; A case that dies must not leave the fake behind.
SetTimer(() => ExitApp(), -60000)

; tests/fixtures/core/idle_child_body.ahk

; A child that does nothing and lives as long as the test that started it (its
; process id is the first argument), unless that test ends it.

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off

SetTimer(() => ProcessExist(Integer(A_Args[1])) ? 0 : ExitApp(0), 500)

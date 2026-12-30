; tests/fixtures/settings/publication_first_moments_child.ahk

; ==============================================================================
; MODULE: Configuration Publication First Moments
; DESCRIPTION:
; What the registry cache and the write lease hold in a process that has loaded
; and written nothing yet; the suite has done both long before its first test.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#Warn VarUnset, Off
#Include ..\..\..\settings\engine\publication\write_lease.ahk
#Include ..\..\..\settings\engine\publication\registry_cache.ahk

; A failure ends the process without a report instead of asking someone to read it.
OnError((*) => ExitApp(1))

_CFM_Say(Label, Text) => FileAppend(Label . ": " . Text . "`n", A_Args[1], "UTF-8")

_CFM_Say("published", ConfigRegistryCacheFlushPending())
_CFM_Say("busy", ConfigWriteLeaseBusy())
_CFM_Say("first lease", _ConfigWriteLeaseTryAcquire(A_Args[1] . ".toml").id)
ExitApp()

; tests/fixtures/core/text/toml_alone_body.ahk

; ==============================================================================
; MODULE: TOML Reader Alone
; DESCRIPTION:
; Loads the TOML reader without the profiler, as a worker does, and writes the
; number of documents read so far, then what a file holds. Argument: the report
; file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\..\..\..\core\text\engine\toml\helpers.ahk

Line(Label, Text) => FileAppend(Label . ": " . Text . "`n", A_Args[1], "UTF-8-RAW")
Line("profiler", IsSet(PerfCount) ? "there" : "absent")
Line("documents read", _TOML_DocumentParses)
Config := A_Args[1] . ".toml"
FileAppend("[t]`na = 1`n", Config, "UTF-8-RAW")
try Line("a", ParseTomlFile(Config)["t"]["a"])
catch as Err
	Line("a", Type(Err) . ", " . Err.Message)
finally FileDelete(Config)

; tests/fixtures/core/ui/repeat_key_alone_body.ahk

; ==============================================================================
; MODULE: Repeat Key Without Its Engine
; DESCRIPTION:
; Flips the repeat key where the engine that shows the previews is not loaded.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

global Features := Map("hotstrings", Map()), HSE_RepeatEnabled := 1, ConfigurationFile := "c.toml"
_FeatureUsesDesiredState(Features) => false
ConfigCommitBuilt(Path, Context, BuildFn, WriterFn, NotifyFn) => (BuildFn().publish.Call(), 1)
#Include ..\..\..\..\core\ui\ui\editors.ahk

Story.One("repeat key off", () => ToggleRepeatKeyEnabled(, , () => (Story.Say("menu"), 1)) . " " . HSE_RepeatEnabled)
ExitApp(0)

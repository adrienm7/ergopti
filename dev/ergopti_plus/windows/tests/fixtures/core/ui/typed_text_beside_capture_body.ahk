; tests/fixtures/core/ui/typed_text_beside_capture_body.ahk

; ==============================================================================
; MODULE: Typed Text Beside The Magic Key Capture
; DESCRIPTION:
; Types letters through the layout engine before the magic key editor was ever
; opened, while its capture is held, and once it is stopped. The engine remembers
; only the letters that reached the screen. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\..\layouts\layout_engine_ports.ahk
#Include ..\..\..\..\layouts\engine\layout.ahk
#Include ..\..\..\..\core\ui\ui\editors.ahk

_EMIT_SUPPRESSING_HOOKS := ["_MagicKeyEditorInputHook"]

; Types one letter and reports what the engine remembers of it.
Typed(Label, Letter) {
	_Pushed.Length := 0
	_RemapEmit("{Blind}" . Letter, Letter)
	FileAppend(Label . ": <" . (_Pushed.Length ? _Pushed[1] : "") . ">`n", A_Args[1], "UTF-8-RAW")
}

Typed("no editor opened yet", "a")
_MagicKeyEditorInputHook := { Stop: (*) => 0 }
Typed("the editor waits for a key", "b")
_MagicKeyEditorStopOwned(_MagicKeyEditorInputHook)
Typed("the editor is closed", "c")
ExitApp(0)

; tests/fixtures/layout_macro_ctrl_shift_v_body.ahk

; The real built-in registration (RemapKey) under a keyboard macro's Ctrl+V
; struck while a Shift is held: Shift down, then Ctrl down, V down, V up and
; Ctrl up within a few milliseconds. The hook picks a variant with the
; modifiers held at key-down, an exact chord over the wildcard
; (project-ahk-hotkey-without-wildcard-ignores-held-modifiers), and the variant's
; thread runs later, once the macro's Ctrl has come up. A {Blind} payload takes
; the modifiers held then; any other payload presses its own
; (macro-ctrl-shift-v). Every output service is passive.
global _SharedDir := A_Args[3]
global Features := Map("layout", Map("ergopti_base", true,
	"emulate_number_row", true, "emulate_top_row", true,
	"emulate_home_row", true, "emulate_bottom_row", true))
global ScriptInformation := Map()
global RemappedList := Map(), KeyboardShortcutAssignments := Map(), LayerEnabled := false
global _MCV_Hotkeys := Map(), _MCV_Emits := []

Hotkey(Name, Callback := "", Options := "") {
	global _MCV_Hotkeys
	_MCV_Hotkeys[Name] := Callback
}
IsCategoryGated(*) => true
; The built-in emulation's hotkeys are on (modules/keymap/layout/layout_emulation_hotkeys.ahk).
LayoutEmulationIsOn() => true
SIHO_HasActive() => false
_EmitReachedScreen() => true
_RemapEmit(Keys, Character, *) {
	global _MCV_Emits
	_MCV_Emits.Push(Keys)
}
_LockWorkstationEmit(*) {
	throw Error("the fixture must never request a workstation lock")
}
RunKeyboardShortcutAction(Slot) {
	global _MCV_Emits
	_MCV_Emits.Push(Slot)
}

_MCV_Require(Condition, Message) {
	if !Condition
		throw Error(Message)
}

; The variant the hook fires for Sc under the modifiers held at key-down: the
; exact chord when one is registered, the wildcard otherwise.
_MCV_HookPick(Sc, ModsAtKeyDown) {
	global _MCV_Hotkeys
	if _MCV_Hotkeys.Has(ModsAtKeyDown . Sc)
		return ModsAtKeyDown . Sc
	_MCV_Require(_MCV_Hotkeys.Has("*" . Sc), "the wildcard variant must exist for " . Sc)
	return "*" . Sc
}

; What the application receives: a {Blind} payload under the modifiers held
; when the thread sends, any other payload under its own.
_MCV_Delivered(Payload, ModsWhenSent) {
	return SubStr(Payload, 1, 7) == "{Blind}" ? ModsWhenSent . SubStr(Payload, 8) : Payload
}

; One strike of Sc: the variant chosen at key-down, run once the modifiers are
; ModsWhenSent, and what reaches the application.
_MCV_Strike(Sc, ModsAtKeyDown, ModsWhenSent) {
	global _MCV_Hotkeys, _MCV_Emits
	Name := _MCV_HookPick(Sc, ModsAtKeyDown)
	_MCV_Emits := []
	_MCV_Hotkeys[Name].Call(Name)
	_MCV_Require(_MCV_Emits.Length == 1, Name . " must emit once, emitted " . _MCV_Emits.Length)
	return _MCV_Delivered(_MCV_Emits[1], ModsWhenSent)
}

_MCV_Run() {
	; Ergopti's V, on the QWERTY H position.
	RemapKey("SC023", "v")
	; The macro's Ctrl came up before the thread ran; the Shift is still held.
	; Physical left or right Shift, a laptop's own Shift or a tap-hold held as
	; Shift all reach the hook as the same logical Shift.
	Got := _MCV_Strike("SC023", "^+", "+")
	_MCV_Require(Got == "^+v", "Shift + the macro's Ctrl+V must deliver Ctrl+Shift+V, delivered '" . Got . "'")
	Got := _MCV_Strike("SC023", "^+", "^+")
	_MCV_Require(Got == "^+v", "a manual Ctrl+Shift+V must stay Ctrl+Shift+V, delivered '" . Got . "'")
	Got := _MCV_Strike("SC023", "^", "")
	_MCV_Require(Got == "^v", "the macro alone must still paste, delivered '" . Got . "'")
	Got := _MCV_Strike("SC023", "!+", "+")
	_MCV_Require(Got == "!+v", "an Alt+Shift chord must keep its Alt the same way, delivered '" . Got . "'")
	Got := _MCV_Strike("SC023", "+", "+")
	_MCV_Require(Got == "+v", "Shift alone still types the capital through the wildcard, delivered '" . Got . "'")
}

try {
	_MCV_Run()
	FileAppend("PASS macro-ctrl-shift-v", "*")
	ExitApp(0)
} catch as Err {
	FileAppend(Err.Message . "`n" . Err.Stack, "**")
	ExitApp(1)
}

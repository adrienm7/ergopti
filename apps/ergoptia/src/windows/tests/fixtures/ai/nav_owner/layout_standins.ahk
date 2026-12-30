; tests/fixtures/ai/nav_owner/layout_standins.ahk

; ==============================================================================
; MODULE: Navigation Owner Layout Stand-Ins
; DESCRIPTION:
; The number row and the keyboard layout the shipped navigation owner reads, as
; doubles: one key that types a letter, and a row that binds nothing.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Layout =======
; =========================
; =========================
global KEYLAYOUT_NEUTRAL_STATE := "none"
global _LNLB_Model := Map("name", "stub")

; The number row: its choice, what binds it and one binding per key.
global _LNLB_Row10 := {Mode: () => "native", Factory: 0, Bind: (*) => 0}
DigitRow_BindingSource() => _LNLB_Row10.Factory
DigitRow_CaptureBinding(Factory, Scan) => _LNLB_Row10.Bind.Call(Factory, Scan)
NumberRowEffectiveMode() => _LNLB_Row10.Mode.Call()
_KLE_CanonicalSourceOwner(*) => 0
KeylayoutEmulation_CaptureCanonicalSource() {
	return _LNLB_Layout.Source := Map("active", 1, "model", _LNLB_Model, "layout_name", "stub", "current", _LNLB_IsCurrent.Bind(), "read", _LNLB_Read.Bind())
}
; Whether the layout is still the captured one, what reading it does besides, and the last capture.
global _LNLB_Layout := {Current: true, OnRead: (*) => 0, Source: 0}
_LNLB_IsCurrent() => _LNLB_Layout.Current
_LNLB_Read(Args*) {
	_LNLB_Layout.OnRead.Call()
	return _LNLB_Row(Args*)
}
_LNLB_Row(Request, State, Scan, Shift) {
	return Map("before_id", 0, "after_id", 0, "kind", 1, "output", Shift ? "A" : "a", "index", Shift, "keycode", 0, "scan", Scan)
}
Keylayout_Resolve(Model, Index, Code) => Map("Kind", "text", "Text", Index ? "A" : "a")

; The source of a refresh: no layout, or one whose only key types a letter.
_LNLB_Source(Active) {
	Source := Map("active", Active, "caps", 0)
	if Active
		for Name, Value in Map("model", _LNLB_Model, "layout_name", "stub", "keys", Map("SC010", 0),
				"composition_state", "none", "capture", _LNLB_Recipe, "eligible", (*) => true)
			Source[Name] := Value
	return Source
}
_LNLB_Recipe(Scan, Shift, *) {
	return Map("model", _LNLB_Model, "layout_id", "stub", "scan", Scan, "index", Shift, "keycode", 0)
}

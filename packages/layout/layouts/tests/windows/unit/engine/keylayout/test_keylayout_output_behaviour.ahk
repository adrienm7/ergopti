; tests/unit/layouts/engine/keylayout/test_keylayout_output_behaviour.ahk

; ==============================================================================
; MODULE: Layout Emulation Output Behaviour Tests (Windows)
; DESCRIPTION:
; What each handler of layouts/engine/keylayout/emulation.ahk sends for a key, an
; AltGr key and a chord, and that every registered row runs its own key at its
; own level.
; The layout, the recorded sends and the stand-ins are the helpers of
; test_keylayout_typing_behaviour.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ What is sent =======
; ===============================
; ===============================

_KTB_PressNative() {
	_KTB_With(_KTB_Layout(ConfigLeaf.ERGOPTI_BASE, false, "direct_access_digits", "digits"), _KTB_NativeDigits)
	_KTB_With(_KTB_Layout(ConfigLeaf.ERGOPTI_BASE, false, "direct_access_digits", "symbols"), _KTB_NativeSymbols)
	_KTB_With(_KTB_Layout(ConfigLeaf.ERGOPTI_BASE, false), _KTB_NativePlain)
}
_KTB_PressText(Sc, Shift, Hkl) => KeylayoutEmulation_PressNative(Sc, Shift, false, Hkl)["Output"]
_KTB_NativeDigits(Sent) {
	_KTB_Load()
	_KTB_Doubled(_KTB_Host(Sent), () => _NRP_WithAzertyShapedForeground((Hkl) => (
		AssertEqual("1590", _KTB_PressText("SC002", false, Hkl) . _KTB_PressText("SC006", false, Hkl)
			. _KTB_PressText("SC00A", false, Hkl) . _KTB_PressText("SC00B", false, Hkl), "the digit of each key"),
		AssertEqual("&&", _KTB_PressText("SC002", true, Hkl) . _KTB_PressText("SC00B", true, Hkl), "Shift types its symbol"),
		AssertEqual("nnnn", _KTB_PressText("SC001", false, Hkl) . _KTB_PressText("SC00C", false, Hkl)
			. _KTB_PressText("SC001", true, Hkl) . _KTB_PressText("SC00C", true, Hkl), "the keys around stay the OS layout's"))))
}
_KTB_NativeSymbols(Sent) {
	_KTB_Load()
	_KTB_Doubled(_KTB_Host(Sent), () => _NRP_WithQwertyShapedForeground((Hkl) => (
		AssertEqual("!)", _KTB_PressText("SC002", false, Hkl) . _KTB_PressText("SC00B", false, Hkl)),
		AssertEqual("20", _KTB_PressText("SC003", true, Hkl) . _KTB_PressText("SC00B", true, Hkl)),
		AssertEqual("nn", _KTB_PressText("SC001", false, Hkl) . _KTB_PressText("SC00C", false, Hkl)))))
	; Where the choice cannot apply, the OS character is kept.
	_KTB_Doubled(_KTB_Host(Sent), () => _NRP_WithAzertyShapedForeground((Hkl) => AssertEqual("n", _KTB_PressText("SC002", false, Hkl))))
}
_KTB_NativePlain(Sent) {
	global KLE_State
	_KTB_Load()
	Asked := []
	Text := (Args*) => (Asked.Push(_KLT_Join(Args, " ")), {Count: 1, Text: "e"})
	KLE_State := "acute"
	_KTB_Doubled(_KTB_Host(Sent, KS_KeyTextNoStateChange, Text), () => (
		AssertEqual("E1", KeylayoutEmulation_PressNative("SC010", true, false, 77)["Output"], "the OS character completes the accent"),
		KeylayoutEmulation_PressNative("SC002", false, true, 77)))
	AssertEqual("1016 16 77 1 0|1002 2 77 0 1", _KLT_Join(Asked, "|"), "it is read on the given layout with the given modifiers")
}
Test("keylayout output behaviour: a dead key continues with the OS row as reordered", _KTB_PressNative)

_KTB_OnKey() {
	_KTB_With(_KTB_Layout("emulate_bottom_row", false), _KTB_OnKeyPlain)
	_KTB_With(_KTB_Layout(ConfigLeaf.ERGOPTI_BASE, false), _KTB_OnKeyBaseOff)
	_KTB_With(_KTB_Layout("direct_access_digits", "digits"), _KTB_OnKeyDigits)
	_KTB_With(_KTB_Layout("direct_access_digits", "symbols"), _KTB_OnKeySymbols)
}
_KTB_OnKeyPlain(Sent) {
	global KLE_State
	_KTB_Load()
	Critical("Off")
	_KTB_Doubled(_KTB_Host(Sent), () => (_KLE_OnKey("SC01E", false), _KLE_OnKey("SC01E", true, "+SC01E"), _KLE_OnKey("SC002", true)))
	AssertEqual("text:a|text:A|text:!", _KTB_Take(Sent), "the layout types, uninterrupted")
	AssertFalse(A_IsCritical, "the thread is interruptible again")
	_KTB_Doubled(_KTB_Host(Sent), () => _KLE_OnKey("SC02C", false))
	AssertEqual("text:n", _KTB_Take(Sent), "a row switched off types the OS character")
	_KTB_Doubled(_KTB_Host(Sent, KS_KeyTextNoStateChange, (*) => {Count: 0, Text: ""}),
		() => (_KLE_OnKey("SC02C", false), _KLE_OnKey("SC02C", true)))
	AssertEqual("keys:{SC02C}|keys:+{SC02C}", _KTB_Take(Sent), "a key typing nothing is sent on")
	KLE_State := "acute"
	_KTB_Doubled(_KTB_Host(Sent, KS_KeyTextNoStateChange, (*) => {Count: -1, Text: "^"}), () => _KLE_OnKey("SC02C", false))
	AssertEqual("text:'|keys:{SC02C}", _KTB_Take(Sent), "after the accent it ends")
	AssertFalse(A_IsCritical)
}
_KTB_OnKeyBaseOff(Sent) {
	global KLE_State
	_KTB_Load()
	KLE_State := "acute"
	_KTB_Doubled(_KTB_Host(Sent, KS_KeyTextNoStateChange, (*) => {Count: 1, Text: "e"}), () => _KLE_OnKey("SC01E", false))
	AssertEqual("text:E1", _KTB_Take(Sent), "AltGr alone: its accent takes the OS character")
}
_KTB_OnKeyDigits(Sent) {
	global KLE_State
	_KTB_Load("synthetic", 0, true)
	Presses := () => (_KLE_OnKey("SC002", false), _KLE_OnKey("SC002", true), _KLE_OnKey("SC00B", true), _KLE_OnKey("SC00C", true),
		_KLE_OnKey("SC01E", true), KLE_State := "acute", _KLE_OnKey("SC003", true))
	_KTB_Doubled(_KTB_Host(Sent), () => _NRP_WithQwertyShapedForeground((Hkl) => Presses()))
	AssertEqual("text:1|text:!|text:)|text:_|text:A|text:'@", _KTB_Take(Sent),
		"digits unshifted, symbols on Shift, the other keys as the layout has them")
}
_KTB_OnKeySymbols(Sent) {
	_KTB_Load()
	Presses := () => (_KLE_OnKey("SC002", false), _KLE_OnKey("SC002", true), _KLE_OnKey("SC00B", false), _KLE_OnKey("SC00C", false),
		_KLE_OnKey("SC01E", false))
	_KTB_Doubled(_KTB_Host(Sent), () => _NRP_WithQwertyShapedForeground((Hkl) => Presses()))
	AssertEqual("text:!|text:1|text:)|text:-|text:a", _KTB_Take(Sent), "the layout's own levels, swapped on the ten keys")
}
Test("keylayout output behaviour: a key types by its row, its layer and the number-row choice", _KTB_OnKey)

_KTB_Held() => _KTB_With(_KTB_Layout(), _KTB_HeldBody)
_KTB_HeldBody(Sent) {
	global KLE_State
	_KTB_Load()
	Held := []
	Hold := (Sc, Text) => (Held.Push(Sc . "=" . Text), Text == "a")
	_KTB_Doubled(_KTB_Host(Sent, GameKeys_TryHold, Hold), () => (_KLE_Emit("SC01E", false, false), _KLE_Emit("SC01E", true, false),
		_KLE_Emit("SC01E", false, true), _KLE_Emit("SC012", false, false)))
	AssertEqual("SC01E=a|SC01E=A|SC01E=c", _KTB_Take(Held), "a dead key is never offered to a game")
	AssertEqual("text:A|text:c", _KTB_Take(Sent), "a key a game holds is not typed as well")
	AssertEqual("acute", KLE_State)
	KLE_State := "none"
	_KTB_Doubled(_KTB_Host(Sent, KS_CapsLockToggleState, () => 1), () => (_KLE_Emit("SC01E", false, false),
		_KLE_Emit("SC01E", true, true)))
	AssertEqual("text:b|text:h", _KTB_Take(Sent), "Caps Lock is read at the press")
}
Test("keylayout output behaviour: a key held for a game is not typed", _KTB_Held)

_KTB_AltGr() => _KTB_With(_KTB_Layout(), _KTB_AltGrBody)
_KTB_AltGrBody(Sent) {
	global KLE_State, KeyboardShortcutAssignments, CategoryEnabled
	_KTB_Load(_KTB_ComposerId())
	Had := IsSet(KeyboardShortcutAssignments), Saved := Had ? KeyboardShortcutAssignments : 0
	Hand := {Shift: 0, Ctrl: false}
	Run := (Slot) => Sent.Push("slot:" . Slot . " " . KLE_State)
	Press := (Shift, Ctrl) => (Hand.Shift := Shift, Hand.Ctrl := Ctrl, KLE_State := "acute", _KLE_OnAltGr("SC01E", "SC138 & SC01E"))
	Doubles := _KTB_Host(Sent, KS_ShiftIsHeld, () => Hand.Shift, _KLE_RealCtrlHeld, (*) => Hand.Ctrl, RunKeyboardShortcutAction, Run)
	try {
		KeyboardShortcutAssignments := Map("primary_x", "select_line", "primary_shift_x", "none")
		_KTB_Doubled(Doubles, () => (Press(0, false), Press(1, false)))
		AssertEqual("text:'c|text:'d", _KTB_Take(Sent), "AltGr types its level after the accent")
		_KTB_Doubled(Doubles, () => (Press(0, true), Press(1, true)))
		AssertEqual("slot:primary_x none|keys:^+{x}", _KTB_Take(Sent), "with Ctrl, the slot of the chord or the chord itself")
		AssertEqual("none", KLE_State, "either drops the accent")
		CategoryEnabled["Shortcuts"] := false
		_KTB_Doubled(Doubles, () => Press(0, true))
		AssertEqual("keys:^{x}", _KTB_Take(Sent), "no slot runs while the shortcuts are off")
	} finally KeyboardShortcutAssignments := Had ? Saved : unset
}
Test("keylayout output behaviour: AltGr types its level, Ctrl+AltGr the chord", _KTB_AltGr)

_KTB_Chords() => _KTB_With(_KTB_Layout(), _KTB_ChordsBody)
_KTB_ChordsBody(Sent) {
	global KLE_State, _LockWorkstationEmit
	_KTB_Load(_KTB_ComposerId(), Map(8, Map(37, "l", 40, "L"), 9, Map(37, "l")))
	Had := IsSet(_LockWorkstationEmit), Saved := Had ? _LockWorkstationEmit : 0
	Critical("Off")
	try {
		_LockWorkstationEmit := (*) => Sent.Push("lock")
		KLE_State := "acute"
		_KTB_Doubled(_KTB_Host(Sent), () => (_KLE_OnShortcut("SC01E", "^", "^SC01E"), _KLE_OnShortcut("SC01E", "<^<!#+"),
			_KLE_OnShortcut("SC01E", "!+"), _KLE_OnShortcut("SC01E", "#")))
		AssertEqual("keys:^{x}|keys:^!#+{x}|keys:!+{y}|keys:#{w}", _KTB_Take(Sent), "the letter of the level, with the same modifiers")
		AssertEqual("none", KLE_State, "a chord drops a pending accent")
		AssertFalse(A_IsCritical)
		_KTB_Doubled(_KTB_Host(Sent), () => (_KLE_OnShortcut("SC010", "^"), _KLE_OnShortcut("SC010", "<^<!")))
		AssertEqual("keys:^{SC010}|keys:^!{SC010}", _KTB_Take(Sent), "a key without a letter there stays the physical key")
		_KTB_Doubled(_KTB_Host(Sent), () => (_KLE_OnShortcut("SC026", "#"), _KLE_OnShortcut("SC026", "#+"),
			_KLE_OnShortcut("SC026", "^"), _KLE_OnShortcut("SC025", "#")))
		AssertEqual("lock|keys:#+{l}|keys:^{l}|keys:#{L}", _KTB_Take(Sent), "Win+L alone locks through its helper")
		_LockWorkstationEmit := unset
		_KTB_Doubled(_KTB_Host(Sent), () => _KLE_OnShortcut("SC026", "#"))
		AssertEqual("keys:#{l}", _KTB_Take(Sent), "without the helper it is sent as any chord")
	} finally _LockWorkstationEmit := Had ? Saved : unset
}
Test("keylayout output behaviour: a chord sends the letter of its level", _KTB_Chords)





; ===============================
; ===============================
; ======= 2/ Registration =======
; ===============================
; ===============================

; Registers with recording ports. Rows holds {Name, Callback, Options, Criterion} in order.
_KTB_Register(Rows, Broker) {
	Context := {Criterion: 0}
	Count := KeylayoutEmulation_Register(LayoutRegistry_Keycodes(),
		(Name, Callback, Options) => Rows.Push({Name: Name, Callback: Callback, Options: Options, Criterion: Context.Criterion}),
		(Args*) => Context.Criterion := Args.Length ? Args[1] : "released", 0,
		(Sc, Callback, Criterion) => Broker[Sc] := {Callback: Callback, Criterion: Criterion})
	AssertEqual("released", Context.Criterion, "the criterion is released at the end")
	return Count
}

_KTB_Registration() => _KLTR_WithObserver(() => _KTB_With(_KTB_Layout("emulate_top_row", false), _KTB_RegistrationBody))
_KTB_RegistrationBody(Sent) {
	global KLE_Registered, KLE_State
	Rows := [], Broker := Map(), ByName := Map()
	Count := _KTB_Register(Rows, Broker)
	AssertEqual(Rows.Length + 48, Count, "every hotkey and the 48 Win chords of the broker are counted")
	_KTB_Load()
	for Position, Row in Rows {
		AssertFalse(ByName.Has(Row.Name), Row.Name . " is registered once")
		ByName[Row.Name] := Row, Row.Position := Position
		Alt := SubStr(Row.Name, 1, 1) == "!"
		AssertEqual(Alt ? "I3" : "I2", Row.Options, Row.Name . ": an Alt chord takes a higher input level")
	}
	AssertFalse(ByName.Has("#SC01E") || ByName.Has("^SC039"), "Win goes to the broker, the space bar's chords stay native")
	AssertTrue(ByName["<^<!#+SC035"].Position < ByName["SC138 & SC039"].Position && ByName["SC138 & SC035"].Position < ByName["~SC00E"].Position,
		"base and chords, then AltGr, then the keys ending a dead key")
	; Each row runs its own key and its own level.
	Press := (Name) => ByName[Name].Callback.Call(Name)
	_KTB_Doubled(_KTB_Host(Sent, KS_ShiftIsHeld, () => 0, _KLE_RealCtrlHeld, (*) => false), () => (Press("SC01E"), Press("+SC01E"),
		Press("SC138 & SC01E"), Press("^+SC01E"), Broker["SC01E"].Callback.Call("#SC01E")))
	AssertEqual("text:a|text:A|text:c|keys:^+{w}|keys:#{w}", _KTB_Take(Sent))
	KLE_State := "acute"
	AssertTrue(ByName["~SC00E"].Criterion.Call("~SC00E"), "a pending dead key can be cancelled")
	Press("~SC00E")
	AssertFalse(ByName["~SC00E"].Criterion.Call("~SC00E"))
	; Each criterion asks for its own row, whatever name AutoHotkey passes it.
	AssertTrue(ByName["SC01E"].Criterion.Call("SC01E") && ByName["+SC01E"].Criterion.Call("+SC01E"))
	AssertFalse(ByName["SC010"].Criterion.Call("SC010") || ByName["+SC010"].Criterion.Call("+SC010"))
	AssertTrue(ByName["^SC01E"].Criterion.Call("^SC01E"))
	AssertFalse(ByName["^SC010"].Criterion.Call("^SC010"))
	AssertTrue(Broker["SC01E"].Criterion.Call(), "the broker names no hotkey")
	AssertFalse(Broker["SC010"].Criterion.Call())
	; A retry hands the broker the same criterion.
	Again := Map()
	KLE_Registered := false
	_KTB_Register([], Again)
	AssertTrue(Again["SC01E"].Criterion == Broker["SC01E"].Criterion)
}
Test("keylayout output behaviour: each registered row runs its key at its level", _KTB_Registration)

_KTB_RegistrationRefusals() => _KLTR_WithObserver(_KTB_RegistrationRefusalsBody)
_KTB_RegistrationRefusalsBody() {
	global KLE_Registered, _KLE_ResetObserverRegistering, _KLE_ResetObserverGeneration
	Register := () => _KTB_Register([], Map())
	KLE_Registered := true
	AssertContains(_KTB_Refusal(Register), "already registered")
	KLE_Registered := false
	Guard := Map("invalid", false)
	_KLE_ResetObserverRegistering := Guard
	AssertContains(_KTB_Refusal(Register), "already in progress")
	AssertTrue(Guard["invalid"], "the registration under way learns it was reentered")
	_KLE_ResetObserverRegistering := 0
	for Last in [-1, 0x7FFFFFFFFFFFFFFF] {
		_KLE_ResetObserverGeneration := Last
		AssertContains(_KTB_Refusal(Register), "identity overflowed")
		AssertFalse(KLE_Registered)
	}
	_KLE_ResetObserverGeneration := 0
	AssertEqual("", _KTB_Refusal(Register))
	AssertTrue(KLE_Registered && _KLE_ResetObserverGeneration == 1 && _KLE_ResetObserverRegistering == 0)
}
Test("keylayout output behaviour: a registration is refused twice, reentered or out of numbers", _KTB_RegistrationRefusals)

_KTB_ResetCapture() => _KLTR_WithObserver(_KTB_ResetCaptureBody)
_KTB_ResetCaptureBody() {
	global KLE_State, KLE_Id
	AssertEqual(0, KeylayoutEmulation_CaptureResetObserver("SC00E"), "nothing is registered")
	_KTB_Register([], Map())
	AssertTrue(HasMethod(KeylayoutEmulation_CaptureResetObserver("SC00E"), "Call"))
	for Other in ["SC01E", "SC00e", "~SC00E", 0x0E]
		AssertEqual(0, KeylayoutEmulation_CaptureResetObserver(Other), "not a key that ends a dead key: " . Other)
	KLE_Id := ""
	AssertEqual(0, KeylayoutEmulation_CaptureResetObserver("SC00E"), "a layout has a name")
	KLE_Id := "ergol", KLE_State := "none"
	AssertEqual(0, KeylayoutEmulation_CaptureResetObserver("SC00E"), "no dead key is pending")
	KLE_State := "acute"
	AssertTrue(HasMethod(KeylayoutEmulation_CaptureResetObserver("SC00E"), "Call"))
}
Test("keylayout output behaviour: only a pending dead key and its keys give a reset", _KTB_ResetCapture)

_KTB_Declarations() {
	AssertEqual("SC138 I2", _KLE_BindingDeclaration("altgr_scan") . " " . _KLE_BindingDeclaration("input_level"))
	AssertContains(_KTB_Refusal(() => _KLE_BindingDeclaration("prefix")), "Unknown native layout binding")
}
Test("keylayout output behaviour: AltGr is the right Alt, at input level 2", _KTB_Declarations)

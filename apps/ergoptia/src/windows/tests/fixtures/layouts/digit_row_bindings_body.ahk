; tests/fixtures/layouts/digit_row_bindings_body.ahk

; ==============================================================================
; MODULE: Digit Row Binding Cases
; DESCRIPTION:
; Recording stand-ins for what the digit emitters call, then the cases. The
; parent appends the static number-row slots this child owns and names the case.
; ==============================================================================

#Warn All, Off

global _DR_Sent := [], _DR_Recorded := [], _DR_OnScreen := true

NumberRowSendEvent(Keys) {
	global _DR_Sent
	_DR_Sent.Push(Keys . (A_IsCritical ? "" : " (interruptible)"))
}
_EmitReachedScreen() => _DR_OnScreen
UpdateLastSentCharacter(Character) {
	global _DR_Recorded
	_DR_Recorded.Push(Character)
}
NumberRowEffectiveMode() => "digits"
TapHoldKanaAltGrHeld() => false

_DR_Check(Condition, Message) {
	if !Condition
		throw Error(Message)
}

_DR_Refusal(Operation) {
	try Operation.Call()
	catch Error as Refusal
		return Refusal
	throw Error("the operation was accepted")
}

_DR_Nothing(*) {
}

; A hotkey created now must be global: a criterion left selected would own it.
_DR_CheckCriterionReleased() {
	Hotkey("F13", _DR_Nothing)
	HotIf('NumberRowEffectiveMode() == "digits" && !TapHoldKanaAltGrHeld()')
	Owned := true
	try Hotkey("F13", "Off")
	catch Error
		Owned := false
	HotIf()
	_DR_Check(!Owned, "the digit criterion stayed selected after registration")
}

_DR_register() {
	global _DR_Sent, _DR_Recorded, _DR_OnScreen
	_DR_Check(DigitRow_BindingSource() == 0, "a source existed before registration")
	_DR_Check(DigitRow_RegisterBindings() == 20, "twenty slots were not updated")
	_DR_Check(!A_IsCritical, "registration left the thread critical")
	_DR_CheckCriterionReleased()
	Source := DigitRow_BindingSource()
	_DR_Check(Source is BoundFunc, "no source was issued")
	_DR_Check(DigitRow_BindingSource() == Source, "the source changed between two reads")
	for Index, Digit in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"] {
		Binding := DigitRow_CaptureBinding(Source, Index + 1)
		_DR_Check(Binding is Map, "position " . (Index + 1) . " has no binding")
		_DR_Check(Binding["digit"] == Digit && Binding["scan"] == Index + 1, "position " . (Index + 1) . " is misnumbered")
		_DR_Check(Binding["input_level"] == 2 && Binding["metadata_only"], "the binding metadata changed")
	}
	for Position in [0x01, 0x0C, 2.5, "2"]
		_DR_Check(DigitRow_CaptureBinding(Source, Position) == 0, "a position outside the number row resolved")
	_DR_Check(DigitRow_CaptureBinding(_DR_Nothing.Bind(), 0x02) == 0, "a foreign source resolved")

	First := DigitRow_CaptureBinding(Source, 0x02)
	First["down"].Call()
	First["up"].Call()
	_DR_Check(_DR_Sent.Length == 2 && _DR_Sent[1] == "{1 Down}" && _DR_Sent[2] == "{1 Up}",
		"the digit edges were not sent serialized")
	_DR_Check(_DR_Recorded.Length == 1 && _DR_Recorded[1] == "1", "the pressed digit was not recorded")
	_DR_OnScreen := false
	First["down"].Call()
	_DR_Check(_DR_Sent.Length == 3 && _DR_Recorded.Length == 1, "a consumed digit was recorded")
}

_DR_authority() {
	Refusal := _DR_Refusal(_DigitRowBindingOwner.Bind("register", 0, 1))
	_DR_Check(Refusal is ValueError && InStr(Refusal.Message, "supplied authority"), "a supplied scan was accepted")
	Refusal := _DR_Refusal(_DigitRowBindingOwner.Bind("reset"))
	_DR_Check(Refusal is ValueError && InStr(Refusal.Message, "Unknown"), "an unknown operation is unnamed")
	Refusal := _DR_Refusal(_DigitRowBindingOwner.Bind(Map()))
	_DR_Check(Refusal is TypeError, "a non-text operation was accepted")
	_DR_Check(DigitRow_RegisterBindings() == 20, "a refused call spent the one registration")
}

_DR_withdrawn() {
	HotIf.DefineProp("Call", {value: _DR_Nothing})
	Refusal := _DR_Refusal(DigitRow_RegisterBindings)
	HotIf.DeleteProp("Call")
	_DR_Check(InStr(Refusal.Message, "withdrawn"), "a withdrawn primitive is unnamed")
}

_DR_missing_slot() {
	Refusal := _DR_Refusal(DigitRow_RegisterBindings)
	_DR_Check(!A_IsCritical, "a failed registration left the thread critical")
	_DR_CheckCriterionReleased()
	_DR_Check(DigitRow_BindingSource() == 0, "a partial registration issued a source")
	Refusal := _DR_Refusal(DigitRow_RegisterBindings)
	_DR_Check(InStr(Refusal.Message, "already been attempted"), "a failed registration was retried")
}

; Runs Fn(Binding, Rank) as each binding's record is created, in mid-registration.
_DR_During(Fn) {
	Native := Map.Prototype.__New, Rank := 0
	Create(This, Pairs*) {
		if Pairs.Length && Pairs[1] == "digit" {
			Rank += 1
			Fn.Call(This, Rank)
		}
		return Native.Call(This, Pairs*)
	}
	Map.Prototype.DefineProp("__New", {call: Create})
}

; Registration is refused with Needle, and leaves neither a source nor its criterion.
_DR_Interrupted(Needle) {
	Refusal := _DR_Refusal(DigitRow_RegisterBindings)
	_DR_Check(InStr(Refusal.Message, Needle), "wrong refusal: " . Refusal.Message)
	_DR_Check(!A_IsCritical, "a refused registration left the thread critical")
	_DR_CheckCriterionReleased()
	_DR_Check(DigitRow_BindingSource() == 0, "a refused registration issued a source")
}

_DR_reentered() {
	Nested := ""
	Again(Binding, Rank) {
		if Rank == 1
			Nested := _DR_Refusal(DigitRow_RegisterBindings).Message
	}
	_DR_During(Again)
	_DR_Interrupted("lost its original ownership")
	_DR_Check(InStr(Nested, "was reentered"), "the second registration was not named: " . Nested)
}

_DR_replaced() {
	Records := []
	Replace(Binding, Rank) {
		Records.Push(Binding)
		if Rank == 2
			Records[1]["down"].DefineProp("Call", {call: _DR_Nothing})
	}
	_DR_During(Replace)
	_DR_Interrupted("did not complete all bindings")
}

_DR_slot_replaced() {
	DigitRow_RegisterBindings()
	Source := DigitRow_BindingSource()
	Slot := DigitRow_CaptureBinding(Source, 0x02)["up"]
	Slot.DefineProp("Call", {call: _DR_Nothing})
	_DR_Check(DigitRow_CaptureBinding(Source, 0x03) == 0, "a source with a replaced callback still answered")
	Slot.DeleteProp("Call")
	_DR_Check(DigitRow_BindingSource() == 0, "the source came back with the callback")
}

try {
	_DR_%A_Args[5]%()
	FileAppend("PASS digit-row", "*")
	ExitApp(0)
} catch as Failure {
	FileAppend(Failure.Message . " (line " . Failure.Line . ")`n" . Failure.Stack, "**")
	ExitApp(1)
}

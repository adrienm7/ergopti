; tests/fixtures/layouts/binding_source_body.ahk

; ==============================================================================
; MODULE: AltGr Binding Source Cases
; DESCRIPTION:
; The real registration over the real hotkey built-ins, which the process of the
; suite cannot host: it issues one binding source per process. The parent names
; the case.
; ==============================================================================

#Warn All, Off

AccentedShortcutChordPrefixes() => ["^", "!", "#"]

StarSlotRecordLayoutFallback(*) {
}

_BS_Check(Condition, Message) {
	if !Condition
		throw Error(Message)
}

_BS_Refusal(Operation) {
	try Operation.Call()
	catch Error as Refusal
		return Refusal
	throw Error("the operation was accepted")
}

_BS_Register(Table) => KeylayoutEmulation_Register(Table)

_BS_issue() {
	global KLE_Registered
	_BS_Check(!KLE_Registered, "a fresh process has registered nothing")
	_BS_Check(KeylayoutEmulation_AltGrBindingSource() == 0, "no source exists before registration")
	Table := LayoutRegistry_Keycodes()
	Before := A_IsCritical
	Count := _BS_Register(Table)
	_BS_Check(A_IsCritical == Before, "registration restores the caller's criticality")
	_BS_Check(Count > Table["keys"].Length, "every key must be registered")
	Source := KeylayoutEmulation_AltGrBindingSource()
	_BS_Check(Source is BoundFunc, "a completed native registration issues its source")
	_BS_Check(KeylayoutEmulation_AltGrBindingSource() == Source, "the source is issued once")
	Scan := Table["keys"][1]["ahk"]
	Row := KeylayoutEmulation_CaptureAltGrBinding(Source, Scan)
	_BS_Check(Row is Map && Row["source"] == Source && Row["scan"] == Scan, "the slot names its source")
	_BS_Check(Row["prefix"] == "SC138" && Row["name"] == "SC138 & " . Scan, "the slot is an AltGr combination")
	_BS_Check(Row["callback"] is BoundFunc && Row["options"] == "I2" && Row["metadata_only"],
		"the slot carries the registered callback and input level")
	_BS_Check(Row["criterion"] == _KLE_AltGrCriterion, "the slot carries the AltGr criterion")
	for Probe in ["SC999", "", 0]
		_BS_Check(KeylayoutEmulation_CaptureAltGrBinding(Source, Probe) == 0, "an unknown slot grants nothing")
	_BS_Check(KeylayoutEmulation_CaptureAltGrBinding(((*) => 0).Bind(), Scan) == 0,
		"another factory grants nothing")
	Again := _BS_Refusal(_BS_Register.Bind(Table))
	_BS_Check(InStr(Again.Message, "already registered"), "a second registration is refused: " . Again.Message)
	_BS_Check(KeylayoutEmulation_AltGrBindingSource() == Source, "a refused repeat keeps the source")
}

_BS_withdrawn() {
	global KLE_Registered
	_BS_Register(LayoutRegistry_Keycodes())
	Source := KeylayoutEmulation_AltGrBindingSource()
	KLE_Registered := false
	_BS_Check(KeylayoutEmulation_AltGrBindingSource() == 0, "a withdrawn registration withdraws the source")
	KLE_Registered := true
	_BS_Check(KeylayoutEmulation_AltGrBindingSource() == 0, "a withdrawn source is never revived")
	_BS_Check(KeylayoutEmulation_CaptureAltGrBinding(Source, LayoutRegistry_Keycodes()["keys"][1]["ahk"]) == 0,
		"the retained factory grants nothing afterwards")
}

; A table that does not describe the shared file is refused before any hotkey.
_BS_Refused(Table, Needle) {
	global KLE_Registered
	Refusal := _BS_Refusal(_BS_Register.Bind(Table))
	_BS_Check(Refusal is ValueError && InStr(Refusal.Message, Needle), "wrong refusal: " . Refusal.Message)
	_BS_Check(!KLE_Registered, "a refused inventory registers nothing")
	_BS_Check(KeylayoutEmulation_AltGrBindingSource() == 0, "a refused inventory issues nothing")
}

_BS_incomplete() {
	Keys := LayoutRegistry_Keycodes()["keys"].Clone()
	Keys.Pop()
	_BS_Refused(Map("keys", Keys), "not complete")
}

_BS_reordered() {
	Keys := LayoutRegistry_Keycodes()["keys"].Clone()
	First := Keys[1], Keys[1] := Keys[2], Keys[2] := First
	_BS_Refused(Map("keys", Keys), "was replaced")
}

_BS_declaration() {
	global KLE_ALTGR_SC
	KLE_ALTGR_SC := "SC038"
	_BS_Refused(LayoutRegistry_Keycodes(), "declarations were replaced")
}

; A replaced dependency still registers the hotkeys, without any source.
_BS_replaced() {
	global KLE_Registered
	LayoutRegistry_Keycodes.DefineProp("Call", {call: (This) => _LayoutRegistryReadKeycodes()})
	_BS_Register(_LayoutRegistryReadKeycodes())
	_BS_Check(KLE_Registered, "the emulation itself still registers")
	_BS_Check(KeylayoutEmulation_AltGrBindingSource() == 0, "a replaced dependency issues nothing")
}

try {
	_BS_%A_Args[5]%()
	FileAppend("PASS binding-source", "*")
	ExitApp(0)
} catch as BindingSourceFailure {
	FileAppend(BindingSourceFailure.Message . " (line " . BindingSourceFailure.Line . ")`n" . BindingSourceFailure.Stack, "**")
	ExitApp(1)
}

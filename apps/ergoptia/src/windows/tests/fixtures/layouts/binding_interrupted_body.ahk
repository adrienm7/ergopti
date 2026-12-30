; tests/fixtures/layouts/binding_interrupted_body.ahk

; ==============================================================================
; MODULE: Interrupted AltGr Binding Cases
; DESCRIPTION:
; What the binding owner answers when something runs in the middle of its one
; registration. The functions it calls are declared here: _BI_During runs once
; inside the shared file's read, inside a slot given to the Win broker, or inside
; a built-in the owner calls between two of its checks. The parent names the case.
; ==============================================================================

#Warn All, Off

AccentedShortcutChordPrefixes() => ["^", "!", "#"]

FSReadStrict(Path) {
	Text := FileRead(Path, "UTF-8-RAW")
	Answer := _BI_Run("read")
	return Answer is String && Answer != "" ? Answer : Text
}

StarSlotRecordLayoutFallback(*) {
	_BI_Run("broker")
}

global _BI_During := Map()
_BI_Run(Moment) {
	global _BI_During
	return _BI_During.Has(Moment) ? _BI_During.Delete(Moment).Call() : ""
}

; Runs Fn once, the next time the maps' method Name is called with First.
_BI_Interrupt(Name, First, Fn) {
	Native := Map.Prototype.%Name%
	Interrupted(This, Args*) {
		if First != "" && Args[1] != First
			return Native.Call(This, Args*)
		Map.Prototype.DefineProp(Name, {call: Native})
		Fn.Call()
		return Native.Call(This, Args*)
	}
	Map.Prototype.DefineProp(Name, {call: Interrupted})
}

_BI_Check(Condition, Message) {
	if !Condition
		throw Error(Message)
}

; Fn must raise an error whose text holds Needle.
_BI_Refused(Needle, Fn) {
	try Fn.Call()
	catch Error as Refusal
		return _BI_Check(InStr(Refusal.Message, Needle), "wrong refusal: " . Refusal.Message . "`n" . Refusal.Stack)
	throw Error("nothing was refused: " . Needle)
}

; The registration is refused with Needle and grants no source, then or later.
_BI_Withdrawn(Needle) {
	Table := LayoutRegistry_Keycodes(), Before := A_IsCritical
	_BI_Refused(Needle, () => KeylayoutEmulation_Register(Table))
	_BI_Check(A_IsCritical == Before, "a refused registration left the thread critical")
	_BI_Check(KeylayoutEmulation_AltGrBindingSource() == 0, "a refused registration issued a source")
}

; A damaged copy read behind the table the caller holds.
_BI_Damaged(Text) {
	LayoutRegistry_Keycodes()
	_BI_During["read"] := () => Text
	_BI_Withdrawn("keycode source is malformed")
}
_BI_empty_file() => _BI_Damaged('{"keys":[]}')
_BI_no_keys() => _BI_Damaged('{}')
_BI_keys_not_a_list() => _BI_Damaged('{"keys":{"ahk":"SC010"}}')

; A table that carries something of its own is not the shared one.
_BI_decorated_table() {
	Table := LayoutRegistry_Keycodes()
	Table["keys"].DefineProp("Extra", {value: 1})
	_BI_Refused("inventory is not complete", () => KeylayoutEmulation_Register(Table))
	_BI_Check(KeylayoutEmulation_AltGrBindingSource() == 0, "a decorated table issued a source")
}
_BI_unknown_scan() => _BI_Damaged('{"keys":[{"ahk":"SC1"}]}')
_BI_repeated_scan() => _BI_Damaged('{"keys":[{"ahk":"SC010"},{"ahk":"SC010"}]}')

_BI_reentered() {
	Table := LayoutRegistry_Keycodes(), Nested := 0
	Again() {
		_BI_Refused("was reentered", () => KeylayoutEmulation_Register(Table))
		Nested += 1
	}
	_BI_During["read"] := Again
	_BI_Withdrawn("preflight was withdrawn")
	_BI_Check(Nested == 1, "the nested registration did not run")
}

_BI_reentered_late() {
	Table := LayoutRegistry_Keycodes()
	Again() {
		_BI_Refused("was reentered", KeylayoutEmulation_Register.Bind(Table))
	}
	_BI_Interrupt("Has", "keys", Again)
	_BI_Withdrawn("cannot adopt a reentered attempt")
}

_BI_registered_meanwhile() {
	Meanwhile() {
		global KLE_Registered := true
	}
	_BI_During["broker"] := Meanwhile
	_BI_Withdrawn("registration was withdrawn")
}

_BI_guard_replaced() {
	Meanwhile() {
		global _KLE_ResetObserverRegistering := Map("invalid", false)
	}
	_BI_During["broker"] := Meanwhile
	_BI_Withdrawn("registration guard was withdrawn")
}

_BI_prefix_replaced() {
	Meanwhile() {
		global KLE_ALTGR_SC := "SC038"
	}
	_BI_During["broker"] := Meanwhile
	_BI_Withdrawn("slot did not register completely")
}

_BI_unregistered_at_end() {
	Meanwhile() {
		global KLE_Registered := false
	}
	_BI_Interrupt("Clone", "", Meanwhile)
	_BI_Withdrawn("source did not complete")
}

_BI_slot_replaced() {
	KeylayoutEmulation_Register(LayoutRegistry_Keycodes())
	Source := KeylayoutEmulation_AltGrBindingSource(), Scan := LayoutRegistry_Keycodes()["keys"][1]["ahk"]
	Slot := KeylayoutEmulation_CaptureAltGrBinding(Source, Scan)
	Slot["callback"].DefineProp("Call", {call: (*) => 0})
	_BI_Check(KeylayoutEmulation_CaptureAltGrBinding(Source, Scan) == 0, "a slot whose callback was replaced was granted")
	Slot["callback"].DeleteProp("Call")
	_BI_Check(KeylayoutEmulation_AltGrBindingSource() == 0, "the source came back with the callback")
}

; Before the module's own initialization, which the parent includes afterwards.
_BI_Early() {
	_BI_Refused("has not been initialized", () => _KLE_AltGrBindingOwner("register", 1, 2, 3, 4, 5))
	_BI_Refused("initialization is unavailable", () => _KLE_AltGrBindingOwner("initialize"))
}
_BI_initialization() => 0

; A captured source whose graph reader is replaced is refused by the next capture.
_BI_graph_replaced() {
	KeylayoutEmulation_Load("case", FileRead(A_Args[6], "UTF-8-RAW"), "ansi", LayoutRegistry_Keycodes())
	HasOwn := Object.Prototype.HasOwnProp, Seen := []
	Observe(This, Value, Name) {
		if Value is BoundFunc
			Seen.Push(Value)
		return Func.Prototype.Call.Call(This, Value, Name)
	}
	HasOwn.DefineProp("Call", {call: Observe})
	try Lease := KeylayoutEmulation_CaptureCanonicalSource()
	finally HasOwn.DeleteProp("Call")
	_BI_Check(Lease["current"].Call() && Seen.Length, "PRECONDITION: a loaded source is captured")
	Seen[Seen.Length].DefineProp("Call", {call: (*) => 0})
	_BI_Refused("graph reader was withdrawn", KeylayoutEmulation_CaptureCanonicalSource)
}

; A map that answers another case rule at each look is not the data that was prepared.
_BI_data_changed() {
	Looks := 0
	Text := FileRead(A_Args[6], "UTF-8-RAW")
	Native := Map.Prototype.GetOwnPropDesc("CaseSense")
	; The parser's own vocabulary is checked the same way: it keeps its rule.
	Map.Prototype.DefineProp("CaseSense", {get: (This) => This == KEYLAYOUT_MODIFIER_TOKENS ? Native.Get.Call(This) : ++Looks,
		set: Native.Set})
	try _BI_Refused("changed before issuance", () => KeylayoutEmulation_Load("case", Text, "ansi", LayoutRegistry_Keycodes()))
	finally Map.Prototype.DefineProp("CaseSense", Native)
	_BI_Check(KLE_Id == "", "a refused load published its layout")
}

_BI_Main() {
	try {
		_BI_%A_Args[5]%()
		FileAppend("PASS binding-interrupted", "*")
		ExitApp(0)
	} catch as Failure {
		FileAppend(Failure.Message . " (line " . Failure.Line . ")`n" . Failure.Stack, "**")
		ExitApp(1)
	}
}

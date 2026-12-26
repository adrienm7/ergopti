; tests/unit/keyboard/engine/tap_hold/test_buffered_data_snapshot_ports.ahk

; ==============================================================================
; MODULE: Data snapshots — every substituted built-in is noticed
; DESCRIPTION:
; A snapshot says whether data is still what it was. It can only say so while the
; built-ins it reads with are the original ones: a substitute that answers just
; like the original is refused too, since the next answer may differ. Each
; built-in is replaced here by such a perfect copy, one at a time.
; ==============================================================================

#Requires AutoHotkey v2.0

_THSN_ErrorOf(Fn) {
	try Fn.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return "accepted"
}

; Whether the owner still trusts its built-ins while Property of Target is
; Description. Nothing else runs meanwhile: the substitute is the whole process's.
; @param Description {Object|0} 0 takes the property away.
_THSN_CurrentWith(Owner, Target, Property, Description) {
	Desc := Object.Prototype.GetOwnPropDesc
	Define := Object.Prototype.DefineProp, Remove := Object.Prototype.DeleteProp
	Had := Object.Prototype.HasOwnProp.Call(Target, Property)
	Original := Had ? Desc.Call(Target, Property) : 0
	PreviousCritical := Critical("On")
	try {
		if Had
			Remove.Call(Target, Property)
		if IsObject(Description)
			Define.Call(Target, Property, Description)
		Trusted := Owner.Current()
	} finally {
		if IsObject(Description)
			Remove.Call(Target, Property)
		if Had
			Define.Call(Target, Property, Original)
		Critical(PreviousCritical)
	}
	return Trusted
}

; The same descriptor, its functions replaced by callers of the originals.
_THSN_PerfectCopy(Original) {
	Copy := {}
	for Field in ["Get", "Set", "Call"] {
		if Original.HasOwnProp(Field)
			Copy.DefineProp(Field, { Value: _THSN_Forward.Bind(Original.%Field%) })
	}
	return Copy
}
_THSN_Forward(Fn, Args*) => Fn(Args*)

_THSN_SubstitutedMethodIsNoticed() {
	Owner := BufferedDataSnapshotOwner()
	Methods := [[Object.Prototype, "GetOwnPropDesc", "HasOwnProp"],
		[Map.Prototype, "__Enum", "Get", "Has", "Delete", "Clear", "__Item", "Count", "CaseSense"],
		[Array.Prototype, "Length", "Has", "__Enum", "Push", "__Item"]]
	AssertTrue(Owner.Current())
	for Row in Methods {
		Target := Row.RemoveAt(1)
		for Name in Row {
			Copy := _THSN_PerfectCopy(Object.Prototype.GetOwnPropDesc.Call(Target, Name))
			AssertFalse(_THSN_CurrentWith(Owner, Target, Name, Copy), Name . " replaced")
			AssertTrue(Owner.Current(), Name . " given back")
		}
	}
	; Only the setter: the reads still go through the original.
	Item := Object.Prototype.GetOwnPropDesc.Call(Map.Prototype, "__Item")
	AssertFalse(_THSN_CurrentWith(Owner, Map.Prototype, "__Item",
		{ Get: Item.Get, Set: _THSN_Forward.Bind(Item.Set) }), "a replaced setter alone")
	AssertFalse(_THSN_CurrentWith(Owner, Map.Prototype, "Clear", 0), "a method taken away")
	AssertTrue(Owner.Current())
}
Test("data snapshots: a built-in method replaced by a perfect copy is refused", _THSN_SubstitutedMethodIsNoticed)

_THSN_SubstitutedPrototypeIsNoticed() {
	Owner := BufferedDataSnapshotOwner()
	for Class in [BufferedDataSnapshotOwner, Map, Array, Object, TOML_Bool, Func] {
		Name := Class.Prototype.__Class
		AssertFalse(_THSN_CurrentWith(Owner, Class, "Prototype", { Value: {} }), Name . " prototype replaced")
		AssertTrue(Owner.Current(), Name . " prototype given back")
	}
}
Test("data snapshots: a class whose prototype is replaced is refused", _THSN_SubstitutedPrototypeIsNoticed)

; What the owner kept no longer is the built-in it was made with.
_THSN_ForeignBuiltinIsNoticed() {
	Copies := Map("_class", { Prototype: BufferedDataSnapshotOwner.Prototype }, "_type", (Value) => Type(Value),
		"_base", (Value) => ObjGetBase(Value), "_names", (Value) => ObjOwnProps(Value),
		"_compare", (Left, Right, Exact) => StrCompare(Left, Right, Exact),
		"_mapClass", { Prototype: Map.Prototype }, "_arrayClass", { Prototype: Array.Prototype },
		"_objectClass", { Prototype: Object.Prototype }, "_boolClass", { Prototype: TOML_Bool.Prototype },
		"_funcClass", { Prototype: Func.Prototype })
	Source := Map("key", "Escape")
	for Field, Copy in Copies {
		Owner := BufferedDataSnapshotOwner()
		Token := Owner.Capture(Source)
		AssertTrue(Owner.Matches(Source, Token))
		Owner.%Field% := Copy
		AssertFalse(Owner.Matches(Source, Token), Field)
		AssertEqual("Error: Original data snapshot ports changed", _THSN_ErrorOf(() => Owner.Capture(Source)), Field)
		AssertEqual(1, Owner._images.Count, Field . ": a refused capture keeps no image")
	}
}
Test("data snapshots: an owner holding a copy of a built-in captures and matches nothing", _THSN_ForeignBuiltinIsNoticed)

; The Current helper itself, replaced on the function object: it is never asked.
_THSN_ReplacedCheckIsNotAsked() {
	Owner := BufferedDataSnapshotOwner()
	Capture := Owner.Capture.Bind(Owner)
	Method := Object.Prototype.GetOwnPropDesc.Call(BufferedDataSnapshotOwner.Prototype, "Current").Call
	Asked := []
	try {
		Method.DefineProp("Call", { Call: (*) => (Asked.Push(1), true) })
		Answer := _THSN_ErrorOf(() => Capture.Call(Map("key", "Escape")))
	} finally Method.DeleteProp("Call")
	AssertEqual("Error: Original data snapshot ports changed", Answer)
	AssertEqual(0, Asked.Length)
}
Test("data snapshots: a replaced check cannot vouch for itself", _THSN_ReplacedCheckIsNotAsked)

; A meta function added to every object would run inside the reads.
_THSN_NewMetaFunctionIsNoticed() {
	Owner := BufferedDataSnapshotOwner()
	; An enumerator is an object too: the added __Enum must give it back unchanged.
	for Name in ["__Get", "__Set", "__Call", "__Enum"] {
		AssertFalse(_THSN_CurrentWith(Owner, Object.Prototype, Name, { Call: (Self, *) => Self }), Name . " added")
		AssertTrue(Owner.Current(), Name . " taken back")
	}
}
Test("data snapshots: a meta function added to every object is refused", _THSN_NewMetaFunctionIsNoticed)

; A meta function that was there from the start is an original, in every detail.
_THSN_ExistingMetaFunctionIsKept() {
	First := (*) => 0, Second := (*) => 0
	Rows := [["Value", { Value: First }, { Value: Second }], ["Get", { Get: First }, { Get: Second }],
		["Set", { Set: First }, { Set: Second }], ["Call", { Call: First }, { Call: Second }],
		["one less", { Get: First, Set: Second }, { Get: First }], ["one more", { Get: First }, { Get: First, Set: Second }]]
	for Row in Rows {
		try {
			Object.Prototype.DefineProp("__Call", Row[2])
			Owner := BufferedDataSnapshotOwner()
			Same := Owner.Current()
			Changed := _THSN_CurrentWith(Owner, Object.Prototype, "__Call", Row[3])
			Gone := _THSN_CurrentWith(Owner, Object.Prototype, "__Call", 0)
			Again := Owner.Current()
		} finally Object.Prototype.DeleteProp("__Call")
		AssertTrue(Same, Row[1] . ": unchanged")
		AssertFalse(Changed, Row[1] . ": changed")
		AssertFalse(Gone, Row[1] . ": taken away")
		AssertTrue(Again, Row[1] . ": given back")
	}
}
Test("data snapshots: a meta function present from the start must stay the same", _THSN_ExistingMetaFunctionIsKept)

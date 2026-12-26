; tests/unit/keyboard/engine/tap_hold/test_buffered_data_snapshot_leaves.ahk

; ==============================================================================
; MODULE: Data snapshots — what counts as plain data, and as unchanged
; DESCRIPTION:
; A snapshot accepts the shapes the configuration is made of and says why it
; refuses any other: a refusal without its reason leaves a settings write that
; cannot be explained. Then every small change of an accepted shape is noticed.
; ==============================================================================

#Requires AutoHotkey v2.0

_THSN_PlainFunction(*) => 0

; Containers of the user's own class, which still give the original's name.
class _THSN_OwnMap extends Map {
}
class _THSN_OwnArray extends Array {
}
class _THSN_OwnObject extends Object {
}
class _THSN_OwnBool extends TOML_Bool {
}
_THSN_Disguised(Class, Args*) {
	Name := Class.Prototype.Base.__Class
	Class.Prototype.DefineProp("__Class", { Value: Name })
	Value := Class(Args*)
	AssertEqual(Name, Type(Value))
	return Value
}

_THSN_AcceptedLeaves() {
	Owner := BufferedDataSnapshotOwner()
	Shared := ["Escape"]
	Captured := 1
	Leaves := Map("text", "Escape", "integer", 3, "decimal", 1.5, "function", _THSN_PlainFunction,
		"bound function", _THSN_PlainFunction.Bind(1), "closure", (*) => Captured,
		"yes", TOML_Bool(true), "no", TOML_Bool(false), "shared", [Shared, Shared], "object", { Key: 1 }, "none", [])
	for Name, Leaf in Leaves {
		Source := Map("leaf", Leaf)
		Token := Owner.Capture(Source)
		AssertTrue(Owner.Matches(Source, Token), Name . " is unchanged")
		Source["leaf"] := "something else"
		AssertFalse(Owner.Matches(Source, Token), Name . " is replaced")
	}
	AssertTrue(Owner.Release({}), "a snapshot already gone is released")
	AssertEqual(Leaves.Count, Owner._images.Count, "and no other with it")
}
Test("data snapshots: every shape of the configuration is captured", _THSN_AcceptedLeaves)

; Value once Change has run on it, for the tables below.
_THSN_With(Value, Change) {
	Change.Call(Value)
	return Value
}

_THSN_RefusedLeaves() {
	Owner := BufferedDataSnapshotOwner()
	Refuse(Reason, Value, Name) {
		AssertEqual(Reason, _THSN_ErrorOf(() => Owner.Capture(Value)), Name)
		AssertEqual(0, Owner._images.Count, Name . ": no image is kept")
	}
	Leaf := "TypeError: Unsupported original data snapshot leaf"
	Refuse(Leaf, Buffer(1), "a buffer")
	; Each still calls itself by its class's name, but runs another prototype.
	Refuse(Leaf, _THSN_Disguised(_THSN_OwnMap), "a derived Map")
	Refuse(Leaf, _THSN_Disguised(_THSN_OwnArray), "a derived Array")
	Refuse(Leaf, _THSN_Disguised(_THSN_OwnObject), "a derived Object")
	Refuse(Leaf, _THSN_Disguised(_THSN_OwnBool, true), "a derived Boolean")

	for Name in ["__Enum", "__Item", "Get", "Has", "Count", "CaseSense", "Length", "Push", "Delete", "Clear"] {
		for Container in [Map(), []] {
			Container.DefineProp(Name, { Value: 1 })
			Refuse("TypeError: Container operation has an own descriptor", Container, Type(Container) . "." . Name)
		}
	}
	Refuse("TypeError: Named container properties are not original data", _THSN_With([], (Value) => Value.Note := 1), "a named property")
	Refuse("TypeError: Unsupported original data snapshot key", Map({}, 1), "an object as a key")
	Asked := []
	Refuse("TypeError: Accessors are not original snapshot data",
		_THSN_With({}, (Value) => Value.DefineProp("Key", { Get: (*) => Asked.Push(1) })), "a getter")
	AssertEqual(0, Asked.Length, "a refused getter is not run")
	Loop1 := []
	Loop1.Push(Loop1)
	Refuse("ValueError: Cyclic original data snapshot", Loop1, "a list holding itself")
	Loop1.Pop()
	Replaced := (*) => Asked
	Replaced.DefineProp("Call", { Call: (*) => 0 })
	Refuse("TypeError: Original callable has a substituted Call descriptor", Replaced, "a function called by another")
}
Test("data snapshots: anything but plain data is refused with its reason", _THSN_RefusedLeaves)

_THSN_MalformedBooleans() {
	Owner := BufferedDataSnapshotOwner()
	Rows := Map("a second field", (Value) => Value.Note := 1, "no field", (Value) => Value.DeleteProp("Value"),
		"another field", (Value) => (Value.DeleteProp("Value"), Value.Other := 1),
		"a text", (Value) => Value.Value := "1", "a number", (Value) => Value.Value := 2,
		"a negative number", (Value) => Value.Value := -1)
	for Name, Change in Rows {
		Flag := _THSN_With(TOML_Bool(true), Change)
		AssertEqual("TypeError: Malformed original typed Boolean", _THSN_ErrorOf(() => Owner.Capture(Flag)), Name)
	}
}
Test("data snapshots: a typed Boolean is exactly true or false", _THSN_MalformedBooleans)

; A function that no longer descends from the original functions.
_THSN_ForeignFunctionIsRefused() {
	Owner := BufferedDataSnapshotOwner()
	Owner._funcBase := {}
	AssertEqual("TypeError: Function leaf has no original Func base",
		_THSN_ErrorOf(() => Owner._Read(_THSN_PlainFunction, Map())))
}
Test("data snapshots: a function of another family is refused", _THSN_ForeignFunctionIsRefused)

_THSN_SmallChangesAreNoticed() {
	Owner := BufferedDataSnapshotOwner()
	Exact := Map()
	Exact.CaseSense := "On"
	Exact["Alpha"] := 1
	Rows := Map(
		"the last item removed", [["a", "b"], (Value) => Value.Pop()],
		"an item added", [["a"], (Value) => Value.Push("b")],
		"an item emptied", [["a", "b"], (Value) => Value.Delete(1)],
		"a number become text", [[1], (Value) => Value[1] := "1"],
		"a decimal changed", [[1.5], (Value) => Value[1] := 2.5],
		"a list become text", [[["a"]], (Value) => Value[1] := "a"],
		"the case of a key", [Exact, (Value) => (Value.Delete("Alpha"), Value["alpha"] := 1)],
		"the case of a field", [{ Key: 1 }, (Value) => (Value.DeleteProp("Key"), Value.DefineProp("key", { Value: 1 }))])
	for Name, Row in Rows {
		Token := Owner.Capture(Row[1])
		AssertTrue(Owner.Matches(Row[1], Token), Name . ": before")
		Row[2].Call(Row[1])
		AssertFalse(Owner.Matches(Row[1], Token), Name)
	}
	Read := (Value) => Owner._Read(Value, Map())
	AssertEqual(false, Owner._Equal(Read.Call(["a"]), Read.Call("a")), "two kinds are different, not an error")
}
Test("data snapshots: the smallest change is noticed", _THSN_SmallChangesAreNoticed)

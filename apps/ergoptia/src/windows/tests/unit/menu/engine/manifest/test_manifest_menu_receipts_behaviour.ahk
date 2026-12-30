; tests/unit/menu/engine/manifest/test_manifest_menu_receipts_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Receipt Behavior Tests
; DESCRIPTION:
; The guarded half of the manifest renderer: the receipt a numbered command or a
; replaced group takes of plain data, when it stops holding, and when a callable
; or a native menu it names is no longer the one it saw.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Receipts =======
; ===========================
; ===========================

_MMRC_Receipt() {
	Inner := Map("k", "v"), Rows := [Inner, 2]
	Source := Map("rows", Rows, "n", 1), Receipt := _MR_ReasonedGroupSnapshot(Source)
	Holds() => _MR_ReasonedGroupCurrent(Receipt)
	AssertTrue(Receipt is Map)
	AssertTrue(Holds())
	Source["n"] := 2
	AssertFalse(Holds(), "a changed value")
	Source["n"] := "1"
	AssertFalse(Holds(), "a value of another type")
	Source["n"] := 1
	AssertTrue(Holds(), "the original value holds again")
	Inner["k"] := "V"
	AssertFalse(Holds(), "a nested change of case")
	Inner["k"] := "v", Inner["new"] := 1
	AssertFalse(Holds(), "a nested addition")
	Inner.Delete("new"), Source["rows"] := [Inner, 2]
	AssertFalse(Holds(), "an equal list is another list")
	Source["rows"] := Rows, Source.Delete("n"), Source["m"] := 1
	AssertFalse(Holds(), "a renamed key of the same size")
	Source.Delete("m"), Source["n"] := 1, Rows.Extra := 1
	AssertFalse(Holds(), "a container that gained a property")
	Rows.DeleteProp("Extra")
	AssertTrue(Holds())
	AssertFalse(_MR_ReasonedGroupCurrent("receipt"))
	Cycle := Map(), Cycle["self"] := Cycle
	Receipt := _MR_ReasonedGroupSnapshot(Cycle)
	AssertTrue(Holds(), "a cycle is walked once")
	Receipt["fields"].Clear(), Cycle.Delete("self")
	AssertFalse(_MR_ReasonedGroupSnapshot([1, , 2]), "a hole is not plain data")
	Extra := Map("in", Map()), Extra["in"].Own := 1
	AssertFalse(_MR_ReasonedGroupSnapshot(Extra))
}
Test("manifest receipts: a receipt holds while its data is unchanged", _MMRC_Receipt)

_MMRC_Callables() {
	Fn := (*) => 0, Native := Menu()
	Receipt := _MR_ReasonedGroupSnapshot([Map("action", Fn), Native])
	AssertTrue(_MR_FrameReceiptCallablesCurrent(Receipt))
	Fn.DefineProp("Call", {Call: (*) => 1})
	AssertTrue(_MR_ReasonedGroupCurrent(Receipt), "the data itself is unchanged")
	AssertFalse(_MR_FrameReceiptCallablesCurrent(Receipt), "a callable whose call was replaced")
	Fn.DeleteProp("Call")
	AssertTrue(_MR_FrameReceiptCallablesCurrent(Receipt))
	for Name in ["Handle", "Add", "SetIcon"] {
		Native.DefineProp(Name, {Value: 1})
		AssertFalse(_MR_FrameReceiptCallablesCurrent(Receipt), "a menu hiding its own " . Name)
		Native.DeleteProp(Name)
	}
	AssertTrue(_MR_FrameReceiptCallablesCurrent(Receipt))
}
Test("manifest receipts: a replaced call or native method is noticed", _MMRC_Callables)

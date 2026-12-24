; tests/unit/menu/engine/manifest/test_manifest_menu_frames_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Frame Behaviour Tests
; DESCRIPTION:
; The guarded half of the manifest renderer: plain-data receipts and when they
; stop holding, which frames and leaves are admitted, the publication of one
; with its exact rollback, and the pending leaves of a tray build.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Receipts =======
; ===========================
; ===========================

_MMFR_Receipt() {
	Inner := Map("k", "v"), Rows := [Inner, 2]
	Source := Map("rows", Rows, "n", 1), Receipt := _MR_ReasonedGroupSnapshot(Source)
	Holds() => _MR_ReasonedGroupCurrent(Receipt)
	AssertTrue(Receipt is Map)
	AssertTrue(Holds())
	AssertEqual(3, _MR_FrameReceiptContainers(Receipt), "the map, its list and the map inside")
	AssertEqual(0, _MR_FrameReceiptContainers(_MR_ReasonedGroupSnapshot("text")))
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
Test("manifest frames: a receipt holds while its data is unchanged", _MMFR_Receipt)

_MMFR_ReceiptShape() {
	Good() => _MR_ReasonedGroupSnapshot(Map("a", [1]))
	AssertTrue(_MR_FrameReceiptAdmitted(Good()))
	AssertTrue(_MR_FrameReceiptAdmitted(_MR_ReasonedGroupSnapshot("scalar")))
	AssertFalse(_MR_FrameReceiptAdmitted("text"))
	AssertFalse(_MR_FrameReceiptAdmitted(Map()))
	AssertFalse(_MR_FrameReceiptAdmitted(Map("value", 1, "extra", 1)))
	for Case_ in [["size", -1], ["size", "1"], ["fields", []], ["extra", 1], ["fields", Map("a", "text")]] {
		Bad := Good(), Bad[Case_[1]] := Case_[2]
		AssertFalse(_MR_FrameReceiptAdmitted(Bad), "refused for its " . Case_[1])
	}
	Bad := Good(), Bad.Delete("size"), Bad["other"] := 1
	AssertFalse(_MR_FrameReceiptAdmitted(Bad))
	Bad := Good(), Bad.Own := 1
	AssertFalse(_MR_FrameReceiptAdmitted(Bad))
	Bad := Good(), Bad["fields"].Own := 1
	AssertFalse(_MR_FrameReceiptAdmitted(Bad))
}
Test("manifest frames: only a receipt of the snapshot's shape is admitted", _MMFR_ReceiptShape)

_MMFR_Callables() {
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
Test("manifest frames: a replaced call or native method is noticed", _MMFR_Callables)

_MMFR_Image() {
	Row := ["a", 1, 0, 0]
	AssertTrue(_MR_FrameNativeImageEqual([Row], [["a", 1, 0, 0]]))
	for Other in [["A", 1, 0, 0], ["a", 2, 0, 0], ["a", 1, "0", 0], ["a", 1, 0, 5]]
		AssertFalse(_MR_FrameNativeImageEqual([Row], [Other]))
	AssertFalse(_MR_FrameNativeImageEqual([Row], [Row, Row]))
	AssertFalse(_MR_FrameNativeImageEqual("a", [Row]))
	AssertFalse(_MR_FrameNativeImageEqual([Row], "a"))
	AssertTrue(_MR_FrameNativeImageEqual([], []))
}
Test("manifest frames: two native images compare field by field", _MMFR_Image)





; ==================================
; ==================================
; ======= 2/ Frame Admission =======
; ==================================
; ==================================

_MMFR_Definition() {
	Line := Map("type", "---"), Kids := Map("type", "group", "id", "kids", "i18n", "k.b")
	AssertTrue(_MR_FrameDefinitionAdmitted([Line, Line, Kids], "kids"))
	AssertTrue(_MR_FrameDefinitionAdmitted([Kids], "kids"))
	AssertFalse(_MR_FrameDefinitionAdmitted([Kids], "other"))
	AssertFalse(_MR_FrameDefinitionAdmitted([], "kids"))
	AssertFalse(_MR_FrameDefinitionAdmitted("frame", "kids"))
	AssertFalse(_MR_FrameDefinitionAdmitted([Kids, Line], "kids"), "the parent comes last")
	AssertFalse(_MR_FrameDefinitionAdmitted([Kids, Kids], "kids"), "one parent only")
	AssertFalse(_MR_FrameDefinitionAdmitted(["text", Kids], "kids"))
	for Field, Value in Map("type", "list", "i18n", "", "platforms", ["hs"], "unavailable", "grey", "checked_when", []) {
		Bad := Kids.Clone(), Bad[Field] := Value
		AssertFalse(_MR_FrameDefinitionAdmitted([Line, Bad], "kids"), "a parent refused for its " . Field)
	}
	for Field, Value in Map("id", "x", "unavailable", "grey", "platforms", ["hs"]) {
		Bad := Line.Clone(), Bad[Field] := Value
		AssertFalse(_MR_FrameDefinitionAdmitted([Bad, Kids], "kids"), "a line refused for its " . Field)
	}
	Kids["unavailable"] := "hide"
	AssertTrue(_MR_FrameDefinitionAdmitted([Kids], "kids"))
}
Test("manifest frames: a frame is its lines and one closing parent", _MMFR_Definition)

_MMFR_Leaf() {
	Run := (*) => 0
	AssertTrue(_MR_FrameLeafAdmitted([Map("label", "a", "action", Run, "checked", 1, "disabled", 0, "replay_id", "r", "checked_fn", Run)]))
	AssertTrue(_MR_FrameLeafAdmitted([]))
	for Row in [Map("label", "a"), Map("separator", 1), Map("label", "a", "items", []), Map("label", "a", "submenu", Menu()),
			Map("label", "a", "action", Run, "icon", "x"), Map("label", "a", "action", "f")]
		AssertFalse(_MR_FrameLeafAdmitted([Map("label", "ok", "action", Run), Row]), "a leaf row is one command")
	Taken := (*) => 0, Taken.DefineProp("Call", {Call: (*) => 1})
	AssertFalse(_MR_FrameLeafAdmitted([Map("label", "a", "action", Taken)]))
}
Test("manifest frames: a leaf holds plain commands alone", _MMFR_Leaf)

_MMFR_Stage() {
	One := (*) => 1, Two := (*) => 2
	Data := [Map("label", "R&D", "action", One), Map("label", "b", "action", Two)]
	Stage() => [["R&&D", 101, 0, 0, One, 7], ["b", 102, 0, 0, Two, 8]]
	AssertTrue(_MR_FrameStageAdmitted(Stage(), Data, false))
	AssertFalse(_MR_FrameStageAdmitted(Stage(), Data, true), "a seeded leaf holds its first row alone")
	AssertTrue(_MR_FrameStageAdmitted([Stage()[1]], Data, true))
	AssertFalse(_MR_FrameStageAdmitted([Stage()[1]], Data, false), "a row is missing")
	AssertFalse(_MR_FrameStageAdmitted("stage", Data, false))
	for Case_ in [[1, "B"], [4, 5], [5, One], [6, 0], [6, "8"]] {
		Bad := Stage(), Bad[2][Case_[1]] := Case_[2]
		AssertFalse(_MR_FrameStageAdmitted(Bad, Data, false), "refused for field " . Case_[1])
	}
	Data.Push(Map("label", "b", "action", One))
	AssertFalse(_MR_FrameStageAdmitted(Stage(), Data, false), "a repeated caption keeps its last command")
	Bad := Stage(), Bad[2][5] := One
	AssertTrue(_MR_FrameStageAdmitted(Bad, Data, false))
}
Test("manifest frames: a staged leaf holds each supplied command", _MMFR_Stage)





; ==============================================
; ==============================================
; ======= 3/ Publication, Pending Leaves =======
; ==============================================
; ==============================================

_MMFR_Methods() {
	Methods := Map()
	for Name in ["Add", "Delete", "Check", "Disable", "Enable", "Uncheck"]
		Methods[Name] := Object.Prototype.GetOwnPropDesc.Call(Menu.Prototype, Name).Call
	return Methods
}

_MMFR_Publish() {
	Rows := [Map("separator", 1), Map("label", "p")]
	; Publishes while the source still holds for Allowed checks, then withdraws it.
	Publish(Allowed, OldFlags := -1) {
		Target := Menu(), Target.Add("first", (*) => 0), Old := false, Checks := 0
		if OldFlags >= 0 {
			Old := Menu(), Old.Add("old child", (*) => 0), Target.Add("p", Old)
			if OldFlags & 8
				Target.Check("p")
			if OldFlags & 3
				Target.Disable("p")
		}
		Child := Menu(), Child.Add("new child", (*) => 0)
		Before := _MR_FrameDestinationSnapshot(Target), Message := ""
		Current() => ++Checks <= Allowed
		try _MR_FramePublish(Target, Child, Rows, "p", Before, _MMFR_Methods(), Old, Max(OldFlags, 0), Current)
		catch as Failure
			Message := Failure.Message . (Failure.Extra == "" ? "" : " / " . Failure.Extra)
		Sub := TrayMenuSubmenuHandle(Target.Handle, 1)
		return Message . "=>" . _MMFX_Native(Target) . (Sub ? TrayMenuHandleItemText(Sub, 0) : "")
	}
	AssertEqual("=>first|-|p/s|", Publish(4), "one check on each side of both native writes")
	Withdrawn := "Declared DATA source withdrawn "
	AssertEqual(Withdrawn . "before native separator=>first|", Publish(0))
	AssertEqual(Withdrawn . "after native separator=>first|", Publish(1), "the drawn line is taken back")
	AssertEqual(Withdrawn . "before native group=>first|", Publish(2))
	AssertEqual(Withdrawn . "after native group=>first|", Publish(3))
	AssertEqual(Withdrawn . "after native group=>first|p/s|old child", Publish(3, 0), "the replaced child comes back")
	AssertEqual(Withdrawn . "after native group=>first|p/g/c/s|old child", Publish(3, 0x9), "with its state")
	AssertThrows(() => _MR_FramePublish(Menu(), Menu(), Rows, "p", [], _MMFR_Methods(), false, 0, "current"))
}
Test("manifest frames: a publication withdrawn midway restores its menu", _MMFR_Publish)

_MMFR_Pending() {
	Leaf := Menu(), Other := Menu()
	Entry := {MenuObj: Leaf, Depth: 1, Rows: [Map("label", "a")]}, Pending := Map(Leaf.Handle, Entry)
	AssertTrue(_MR_FramePendingOwnEntry(Pending, Leaf) == Entry)
	AssertFalse(_MR_FramePendingOwnEntry(Pending, Other))
	AssertFalse(_MR_FramePendingOwnEntry(Pending, Other, Leaf.Handle), "the entry belongs to another menu")
	AssertFalse(_MR_FramePendingOwnEntry("pending", Leaf))
	Capture := _MR_FramePendingSnapshot(Pending)
	Holds(Child := false, New := false) => _MR_FramePendingCurrent(Capture, Child, New) ? 1 : 0
	AssertEqual(1, Holds())
	Entry.Depth := 2
	AssertEqual(0, Holds())
	Entry.Depth := 1, Entry.Rows[1]["label"] := "b"
	AssertEqual(0, Holds(), "rows held open are watched too")
	Entry.Rows[1]["label"] := "a", Entry.More := 1
	AssertEqual(0, Holds())
	Entry.DeleteProp("More")
	Rows := Entry.Rows, Entry.DeleteProp("Rows")
	AssertEqual(0, Holds(), "a field that went away")
	Entry.Rows := Rows
	AssertEqual(1, Holds())
	NewEntry := {MenuObj: Other}, Pending[Other.Handle] := NewEntry
	AssertEqual(0, Holds(), "an entry nobody announced")
	AssertEqual(1, Holds(Other, NewEntry))
	AssertEqual(0, Holds(Other, {MenuObj: Other}), "another entry than the announced one")
	AssertEqual(0, Holds(false, NewEntry))
	Pending.Delete(Other.Handle)
	AssertEqual(0, Holds(Other, NewEntry), "the announced entry is missing")
	Pending[Leaf.Handle] := Entry.Clone()
	AssertEqual(0, Holds(), "an equal entry is another entry")
	AssertFalse(_MR_FramePendingSnapshot("pending"))
	AssertFalse(_MR_FramePendingSnapshot(Map("handle", Entry)))
	AssertFalse(_MR_FramePendingSnapshot(Map(1, "entry")))
	AssertFalse(_MR_FramePendingSnapshot(Map(1, Map())))
	Computed := {MenuObj: Leaf}, Computed.DefineProp("Rows", {Get: (*) => 1})
	AssertFalse(_MR_FramePendingSnapshot(Map(1, Computed)), "a computed field cannot be vouched for")
}
Test("manifest frames: a waiting leaf is recognised by its own entry and fields", _MMFR_Pending)

_MMFR_Sealed() {
	Leaf := Menu(), Fn := (*) => 0
	Entry := {MenuObj: Leaf, Rows: MenuSealedRows([Map("label", "a", "action", Fn)])}, Pending := Map(Leaf.Handle, Entry)
	Capture := _MR_FramePendingSnapshot(Pending)
	AssertTrue(_MR_FramePendingCurrent(Capture, false, false))
	Fn.DefineProp("Call", {Call: (*) => 1})
	AssertFalse(_MR_FramePendingCurrent(Capture, false, false), "a sealed row's command was replaced")
	AssertFalse(_MR_FramePendingSnapshot(Pending))
	Fn.DeleteProp("Call")
	AssertTrue(_MR_FramePendingCurrent(Capture, false, false))
	Leaf.DefineProp("Add", {Call: (*) => 1})
	AssertFalse(_MR_FramePendingCurrent(Capture, false, false), "a waiting menu lost its native method")
	AssertFalse(_MR_FramePendingSnapshot(Pending))
	Leaf.DeleteProp("Add")
}
Test("manifest frames: a sealed waiting leaf keeps its commands and menu", _MMFR_Sealed)

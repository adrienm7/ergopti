; tests/unit/layouts/engine/keylayout/test_keylayout_replay_graph_behaviour.ahk

; ==============================================================================
; MODULE: Layout Replay Graph Refusal Tests (Windows)
; DESCRIPTION:
; The replay graphs, the source image and the source owner of
; layouts/engine/keylayout/emulation.ahk on small literal inputs: what each
; refuses and with which cause, the first and last value each accepts, and the
; literal rows a graph holds. The shipped layouts' graphs are pinned by
; test_keylayout_canonical_source.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Two levels over four keys: a dead key, a digit, two digits, a letter; the dead
; key « A » and the dead key « a » are two states.
_KGB_Model() {
	Base := '<keyMap index="0"><key code="0" action="upper"/><key code="1" output="5"/><key code="2" output="55"/>'
		. '<key code="3" action="letter"/></keyMap>'
	Shifted := '<keyMap index="1" baseMapSet="S" baseIndex="0"><key code="0" action="lower"/></keyMap>'
	Actions := '<action id="upper"><when state="none" next="A"/></action><action id="lower"><when state="none" next="a"/></action>'
		. '<action id="letter"><when state="none" output="e"/><when state="A" output="E"/><when state="a" output="x"/></action>'
	return Keylayout_Parse(_KLT_Doc(_KLT_Layouts(), _KLT_Modifiers(), Base . Shifted, Actions))
}

_KGB_Keys() => Map("SC00A", 3, "SC002", 0, "SC1FF", 2, "SC003", 1, "SC004", 9)

_KGB_Fixed(Changes*) {
	Args := [_KGB_Model(), _KGB_Keys(), [0, 1], "small", 0, 0]
	Loop Changes.Length // 2
		Args[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return _KLE_BuildReplayGraph(Args*)
}

_KGB_Selector(Shift, Index, Caps := 0, Option := 0) => Map("shift", Shift, "caps", Caps, "option", Option, "index", Index)

; The refusal of a graph built from these two selectors.
_KGB_SelectorRefusal(Selectors, Normal := false, Model := 0) {
	return _KTB_Refusal(() => _KLE_BuildReplayGraphOwned(IsObject(Model) ? Model : _KGB_Model(), _KGB_Keys(), Selectors, "small", Normal))
}





; =========================
; =========================
; ======= 2/ Graphs =======
; =========================
; =========================

_KGB_Rows() {
	Graph := _KGB_Fixed()
	AssertEqual("none A a", _KLT_Join(Graph.Call("states"), " "), "the dead keys in the order they are reached, in both cases")
	Info := Graph.Call("info")
	AssertEqual("small 0 0 5 3 30", Info["layout_name"] . " " . Info["caps"] . " " . Info["option"] . " " . Info["physical_keys"]
		. " " . Info["states"] . " " . Info["transitions"])
	Scans := ""
	Loop 5
		Scans .= Graph.Call("row", A_Index * 2)["scan"] . " "
	AssertEqual("SC002 SC003 SC004 SC00A SC1FF ", Scans, "the keys in the order of their scan codes, two levels each")
	Kind := (State, Scan, Shift := 0) => (Row := Graph.Call("find", State, Scan, Shift), Row["kind"] . ":" . Row["output"] . ">" . Row["after"])
	AssertEqual("3:>A", Kind("none", "SC002"), "a key starting a dead key")
	AssertEqual("3:>a", Kind("none", "SC002", 1), "Shift starts the other one")
	AssertEqual("2:5>none", Kind("none", "SC003"), "a digit")
	AssertEqual("1:55>none", Kind("none", "SC1FF"), "two digits are a text")
	AssertEqual("1:e>none", Kind("none", "SC00A"))
	AssertEqual("0:>none", Kind("none", "SC004"), "a key typing nothing")
	AssertEqual("3:E>none", Kind("A", "SC00A"), "a key ending a dead key")
	AssertEqual("3:x>none", Kind("a", "SC00A"), "the other dead key has its own rule")
	Last := Graph.Call("row", 30)
	AssertEqual("a SC1FF 1 2", Last["before"] . " " . Last["scan"] . " " . Last["shift"] . " " . Last["before_id"])
	AssertEqual("1 1", _KGB_Fixed(5, 1, 6, 1).Call("info")["caps"] . " " . _KGB_Fixed(5, 1, 6, 1).Call("info")["option"])
}
Test("keylayout graph behaviour: each row says what its key does in its state", _KGB_Rows)

_KGB_FixedRefusals() {
	for Wrong in [[1, 0], [2, []], [3, Map()], [3, [0]], [3, [0, 1, 0]], [4, 5], [4, ""], [5, -1], [5, 2], [5, "0"], [6, -1], [6, 2], [6, "0"]]
		AssertContains(_KTB_Refusal(_KGB_Fixed.Bind(Wrong*)), "complete fixed canonical graph family",
			"argument " . Wrong[1] . ", case " . A_Index)
	Normal := (Levels) => () => _KLE_BuildNormalReplayGraph(_KGB_Model(), _KGB_Keys(), Levels, "small")
	AssertContains(_KTB_Refusal(Normal([0, 1])), "normal canonical selector table is required")
	Complete := Map("", 0, "s", 1, "o", 0, "so", 1, "c", 0, "sc", 1, "co", 0, "sco", 1)
	AssertEqual("", _KTB_Refusal(Normal(Complete)))
	for Name in Complete.Clone() {
		Partial := Complete.Clone()
		Partial.Delete(Name)
		AssertContains(_KTB_Refusal(Normal(Partial)), "selector table is incomplete", "without the level " . Name)
	}
}
Test("keylayout graph behaviour: a family is refused by any wrong part", _KGB_FixedRefusals)

_KGB_SelectorRefusals() {
	Two := (First, Second := 0) => _KGB_SelectorRefusal([First, IsObject(Second) ? Second : _KGB_Selector(1, 1)])
	AssertEqual("", Two(_KGB_Selector(0, 0)))
	AssertEqual("", Two(_KGB_Selector(0, 1)), "both levels may read one keyMap")
	for Normal in [2, -1, "0"]
		AssertContains(_KGB_SelectorRefusal([_KGB_Selector(0, 0), _KGB_Selector(1, 1)], Normal), "selector inventory is required")
	AssertContains(_KGB_SelectorRefusal([_KGB_Selector(0, 0)]), "selector inventory is required", "two levels, not one")
	AssertContains(_KGB_SelectorRefusal([_KGB_Selector(0, 0), _KGB_Selector(1, 1)], true), "selector inventory is required", "eight, not two")
	AssertContains(Two("shift"), "selector is invalid")
	for Name in ["shift", "caps", "option"] {
		for Wrong in [2, -1, "0", 0.0] {
			Changed := _KGB_Selector(0, 0)
			Changed[Name] := Wrong
			AssertContains(Two(Changed), "modifier selector is invalid", Name . " " . Type(Wrong) . " " . Wrong)
		}
		Missing := _KGB_Selector(0, 0)
		Missing.Delete(Name)
		AssertContains(Two(Missing), "modifier selector is invalid", "without " . Name)
	}
	for Index in [-1, 7, "0"]
		AssertContains(Two(_KGB_Selector(0, Index)), "level identity is invalid", "keyMap " . Index)
	Missing := _KGB_Selector(0, 0)
	Missing.Delete("index")
	AssertContains(Two(Missing), "level identity is invalid")
	AssertContains(Two(_KGB_Selector(1, 0)), "inventory is ambiguous", "Shift twice")
	AssertContains(Two(_KGB_Selector(0, 0, 1)), "inventory is ambiguous", "a level of another Caps Lock state")
	AssertContains(Two(_KGB_Selector(0, 0, 0, 1)), "inventory is ambiguous", "a level of another AltGr state")
}
Test("keylayout graph behaviour: a level selector is refused by its wrong part", _KGB_SelectorRefusals)

_KGB_ModelRefusals() {
	Selectors := [_KGB_Selector(0, 0), _KGB_Selector(1, 1)]
	for Change in [(M) => M.Delete("KeyMapSets"), (M) => M.Delete("MapSet"), (M) => M["MapSet"] := 5, (M) => M["MapSet"] := "other",
			(M) => M["KeyMapSets"]["S"] := 0] {
		Model := _KGB_Model()
		Change.Call(Model)
		AssertContains(_KGB_SelectorRefusal(Selectors, false, Model), "map set is undefined", "change " . A_Index)
	}
	; A keyMap written only as another one's base is a level too.
	Model := _KGB_Model()
	Model["KeyMapSets"]["S"].Delete(1)
	AssertEqual("", _KGB_SelectorRefusal(Selectors, false, Model))
	Model["Bases"].Clear()
	AssertContains(_KGB_SelectorRefusal(Selectors, false, Model), "level identity is invalid")
	for Wrong in [[0, _KGB_Keys(), "small"], [_KGB_Model(), 0, "small"], [_KGB_Model(), _KGB_Keys(), ""], [_KGB_Model(), _KGB_Keys(), 5]]
		AssertContains(_KTB_Refusal(_KLE_BuildReplayGraphOwned.Bind(Wrong[1], Wrong[2], Selectors, Wrong[3], false)),
			"selector inventory is required", "part " . A_Index)
}
Test("keylayout graph behaviour: a graph needs the levels its layout defines", _KGB_ModelRefusals)

_KGB_KeyRefusals() {
	AssertContains(_KTB_Refusal(() => _KGB_Fixed(2, Map())), "requires its physical key inventory")
	for Scan in ["SC000", "SC200", "sc010", "SC01", "SC0100", 16]
		AssertContains(_KTB_Refusal(_KGB_Fixed.Bind(2, Map(Scan, 0))), "physical identity is invalid", "scan code " . Scan)
	for Code in [-1, "0"]
		AssertContains(_KTB_Refusal(_KGB_Fixed.Bind(2, Map("SC010", Code))), "physical identity is invalid", "key code " . Type(Code))
	for Scan in ["SC001", "SC1FF"]
		AssertEqual(Scan, _KGB_Fixed(2, Map(Scan, 0)).Call("row", 1)["scan"])
}
Test("keylayout graph behaviour: a graph takes the scan codes 1 to 1FF", _KGB_KeyRefusals)

_KGB_Reads() {
	Graph := _KGB_Fixed()
	Read := (Args*) => _KTB_Refusal(() => Graph.Call(Args*))
	AssertEqual("", Read("row", 1) . Read("row", 30) . Read("info") . Read("states") . Read("find", "none", "SC002", 1))
	for Wrong in [[], [0], [31], ["1"], [1, 1]]
		AssertContains(Read("row", Wrong*), "row identity is invalid", "row #" . A_Index)
	AssertContains(Read("info", 0), "info takes no arguments")
	AssertContains(Read("states", 0), "states take no arguments")
	AssertContains(Read("matches_model"), "takes one argument")
	for Wrong in [["none", "SC002"], ["none", "SC002", 0, 0], [5, "SC002", 0], ["none", 2, 0], ["none", "SC002", "0"], ["none", "SC002", -1],
			["none", "SC002", 2], ["other", "SC002", 0], ["none", "sc002", 0], ["none", "SC02", 0]]
		AssertContains(Read("find", Wrong*), "lookup identity is invalid", "find #" . A_Index)
	AssertContains(Read("find", "none", "SC010", 0), "does not own that transition")
	Normal := _KLE_BuildNormalReplayGraph(_KGB_Model(), _KGB_Keys(),
		Map("", 0, "s", 1, "o", 0, "so", 1, "c", 0, "sc", 1, "co", 0, "sco", 1), "small")
	for Wrong in [[-1, 0], [2, 0], [0, -1], [0, 2], [0, "1"]]
		AssertContains(_KTB_Refusal(Normal.Bind("find", "none", "SC002", 0, Wrong*)), "lookup modifier is invalid", "modifiers #" . A_Index)
	Row := Normal.Call("find", "none", "SC002", 1, 0, 1)
	AssertEqual("1 0 1 a", Row["shift"] . " " . Row["caps"] . " " . Row["option"] . " " . Row["after"])
}
Test("keylayout graph behaviour: a read is refused by its arguments", _KGB_Reads)





; ==================================
; ==================================
; ======= 3/ Image and owner =======
; ==================================
; ==================================

class _KGB_OwnMap extends Map {
}

_KGB_ImageRefusals() {
	Capture := (Value) => _KTB_Refusal(() => _KLE_CaptureCanonicalImage([Map("inner", Value)]))
	AssertEqual("", Capture(1) . Capture("text") . Capture([]) . Capture(Map(1, 2)))
	AssertContains(Capture(1.5), "scalars must have exact types")
	AssertContains(Capture(Map({}, 1)), "keys must have exact scalar types")
	Hole := [1, 2]
	Hole.Delete(1)
	AssertContains(Capture(Hole), "cannot contain holes")
	Tagged := Map(), TaggedList := [1]
	Tagged.DefineProp("tag", {Value: 1}), TaggedList.DefineProp("tag", {Value: 1})
	for Other in [{}, _KGB_OwnMap(), Tagged, TaggedList, () => 0]
		AssertContains(Capture(Other), "containers must be plain data", "container #" . A_Index)
}
Test("keylayout graph behaviour: a source image holds plain data only", _KGB_ImageRefusals)

_KGB_ImageChanges() {
	Inner := Map(1, "x"), List := [1, 2], Root := Map("inner", Inner, "list", List)
	Root["self"] := Root
	Current := _KLE_CaptureCanonicalImage([Root])
	Changed := (Change, Undo, Caption) => (Change.Call(), AssertFalse(Current.Call(), Caption), Undo.Call(),
		AssertTrue(Current.Call(), Caption . ", undone"))
	AssertTrue(Current.Call(), "a Map holding itself is read once")
	Changed(() => List.Push(3), () => List.Pop(), "a longer list")
	Changed(() => List.Pop(), () => List.Push(2), "a shorter list")
	Changed(() => List[2] := 3, () => List[2] := 2, "its last item")
	Changed(() => List.DefineProp("tag", {Value: 1}), () => List.DeleteProp("tag"), "a property on a list")
	Changed(() => (Inner.Delete(1), Inner[2] := "x"), () => (Inner.Delete(2), Inner[1] := "x"), "another key")
	Changed(() => (Inner.Delete(1), Inner["1"] := "x"), () => (Inner.Delete("1"), Inner[1] := "x"), "the same key as a text")
	Changed(() => Inner.Delete(1), () => Inner[1] := "x", "a key less")
	Changed(() => Inner[1] := "X", () => Inner[1] := "x", "the case of a value")
	Root.Delete("self")
}
Test("keylayout graph behaviour: a source image sees each change of its data", _KGB_ImageChanges)

_KGB_OwnerRequests() {
	Ask := (Args*) => _KTB_Refusal(() => _KLE_CanonicalSourceOwner(Args*))
	AssertEqual(49, _KTB_Load(), "a load returns its key count")
	Lease := KeylayoutEmulation_CaptureCanonicalSource()
	AssertTrue(Lease["active"] == true && Lease["layout_name"] == "synthetic")
	AssertContains(Ask(0), "source operation is required")
	AssertContains(Ask("reset"), "Unknown canonical source operation")
	AssertContains(Ask("capture", Lease), "takes no supplied witness")
	AssertContains(Ask("unload", 1), "invalid arguments")
	AssertContains(Ask("load", "synthetic", _KTB_Xml(), "iso"), "invalid arguments")
	AssertContains(Ask("load", "synthetic", _KTB_Xml(), "iso", LayoutRegistry_Keycodes(), 0), "invalid arguments")
	AssertContains(Ask("initialize", 1), "cannot initialize twice")
	AssertTrue(Lease["current"].Call(), "none of them touches the source")
	AssertEqual(Lease["epoch"], KeylayoutEmulation_CaptureCanonicalSource()["epoch"])
	AssertEqual(0, _KLE_CanonicalSourceOwner("unload"), "an unload leaves no key")
	Empty := KeylayoutEmulation_CaptureCanonicalSource()
	AssertEqual(Lease["epoch"] + 1, Empty["epoch"], "and is one change of the source")
	AssertTrue(Empty["layout_name"] == "" && Empty["model"] == 0 && Empty["active"] == false)
	AssertEqual(0, KLE_KeyCodes.Count + KLE_Compositions.Count)
}
Test("keylayout graph behaviour: the source owner answers four requests with their exact arguments",
	() => _KLT_WithEmulation(_KGB_OwnerRequests))

_KGB_LoadResets() {
	global KLE_State, KLE_Ergopti
	Saved := KLE_Ergopti
	try {
		_KTB_Load()
		KLE_State := "acute", KLE_Ergopti := true
		_KTB_Load()
		AssertTrue(KLE_State == "none" && KLE_Ergopti == false, "a new layout starts with no dead key and no family")
		KLE_State := "acute", KLE_Ergopti := true
		KeylayoutEmulation_Unload()
		AssertTrue(KLE_State == "none" && KLE_Ergopti == false && KLE_Id == "" && KLE_Model == 0)
	} finally KLE_Ergopti := Saved
}
Test("keylayout graph behaviour: a load and an unload start from no dead key", () => _KLT_WithEmulation(_KGB_LoadResets))

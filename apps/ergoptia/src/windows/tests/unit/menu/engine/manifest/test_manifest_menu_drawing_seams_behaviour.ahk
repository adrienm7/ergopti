; tests/unit/menu/engine/manifest/test_manifest_menu_drawing_seams_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Drawing Seam Tests
; DESCRIPTION:
; What the renderer hands to its neighbors and refuses from them: the depth and
; list a nested leaf is created with, the identity a grayed row registers, an
; unreadable native state, and the owner a rejected call is attributed to.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Drawn Leaves =======
; ===============================
; ===============================

; Records what a leaf is created or filled with, and draws nothing.
class MMDSPopulation extends MenuPopulation {
	__New() {
		super.__New()
		this.Seen := ""
	}

	Create(Rows, ListId, Depth) {
		this.Seen .= "create " . ListId . " " . Depth . "|"
		return Menu()
	}

	Fill(Target, Rows, ListId, Depth) {
		this.Seen .= "fill " . ListId . " " . Depth . "|"
		return 0
	}
}

_MMDS_Depths(Root) {
	global _MenuPopulationBuilding
	Leaf := []
	loop 4
		Leaf.Push(Map("label", "leaf " . A_Index, "action", (*) => 0))
	Choices := []
	loop 4
		Choices.Push(Map("value", "v" . A_Index, "label", "Value " . A_Index))
	Root["m"] := [Map("type", "choice", "id", "pick", "i18n", "k.a", "path", "p", "choices", Choices)]
	Saved := _MenuPopulationBuilding, Population := MMDSPopulation()
	try {
		_MR_RenderRows(Menu(), [Map("label", "tree", "items", Leaf)], "rows", 3, Population)
		AssertEqual("create rows 4|", Population.Seen, "a nested leaf is one level deeper")
		Population.Seen := "", _MenuPopulationBuilding := Population
		MenuRenderer_Build("m", "Cat", Map(), , , Map("pick", (*) => 0), Map("p", () => "v1"))
		AssertEqual("create pick 2|", Population.Seen, "a choice opens the second level of its own list")
		Population.Seen := ""
		MenuRenderer_FillFromList(Menu(), "m", "langs", () => Leaf)
		AssertEqual("fill langs 1|", Population.Seen)
	} finally {
		_MenuPopulationBuilding := Saved
		Population.Stop()
	}
}
Test("drawing seams: a leaf is created at the level and under the list it hangs from",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMDS_Depths))

; Draws one row through a recorded registration answering Answer.
_MMDS_Registered(Row, Answer, Tracked, &Refusal) {
	Seen := "", Refusal := ""
	Record(Self, Target, Label, Callback, ReplayId := "none", CheckedFn := 0) {
		Seen .= Label . " <" . ReplayId . "> <" . String(Callback.Call()) . ">" . (CheckedFn ? " ticked by " . CheckedFn.Call() : "")
		return Answer
	}
	Noted := {N: 0}
	Draw() {
		try _MR_RenderRows(Menu(), [Row], "x", 1, 0, Tracked)
		catch as Failure
			Refusal := Failure.Message
	}
	_MWT_Override(RegisterMenuItem, Record,
		() => _MWT_Override(MenuRowEntry_NoteLeaf, (*) => Noted.N += 1, Draw))
	return Seen . " noted " . Noted.N
}

_MMDS_Registrations(Root) {
	Plain := Map("label", "plain", "replay_id", "id")
	Grey := Map("label", "grey", "action", (*) => 0, "disabled", 1, "disabled_reason_key", "k.why", "replay_id", "id")
	AssertEqual("plain <> <> noted 1", _MMDS_Registered(Plain, 1, true, &Refusal), "a label has no route and runs nothing")
	AssertEqual("", Refusal)
	AssertEqual("grey — Paused <id> <> noted 1", _MMDS_Registered(Grey, 1, true, &Refusal), "a grayed row keeps its route")
	Grey.Delete("replay_id")
	AssertEqual("grey — Paused <> <> noted 1", _MMDS_Registered(Grey, 1, true, &Refusal))
	AssertEqual("plain <> <> noted 0", _MMDS_Registered(Plain, 0, true, &Refusal))
	AssertEqual("Native leaf label registration was refused", Refusal)
	AssertEqual("plain <> <> noted 1", _MMDS_Registered(Plain, 0, false, &Refusal), "an untracked row needs no receipt")
	AssertEqual("", Refusal)
	Ticked := Map("label", "ticked", "action", (*) => "ran", "checked", 1, "checked_fn", (*) => "state")
	AssertEqual("ticked <> <ran> ticked by state noted 1", _MMDS_Registered(Ticked, 1, true, &Refusal))
	Live := Map("label", "live", "action", (*) => "ran")
	AssertEqual("live <> <ran> noted 0", _MMDS_Registered(Live, 0, true, &Refusal))
	AssertEqual("Native leaf command registration was refused", Refusal)
}
Test("drawing seams: a tracked row must be registered, with its own route",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMDS_Registrations))

_MMDS_StandIn(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.a", "disabled_when", ["ready"], "disabled_reason_key", "k.why")
	Root["m"] := [Item], Target := Menu(), Calls := {N: 0}
	Drawn := _MWT_Override(RegisterMenuItem, (*) => Calls.N += 1,
		() => _MR_RenderCommand(Target, Item, "m", Map("c", (*) => 0), Map("ready", () => 0)))
	AssertEqual("1 drawn, 0 registered", Drawn . " drawn, " . Calls.N . " registered")
	AssertEqual("Aye — Paused/g|", _MMFX_Native(Target))
	Blank := Map("label", ""), Rows := [Map("label", Chr(0x2795)), Blank, Map("label", 5)]
	Distinct := _MR_NativeDistinctRows(Rows)
	AssertTrue(Distinct[2] == Blank, "an empty caption is left for the renderer to drop")
	AssertTrue(Distinct[3] == Rows[3])
}
Test("drawing seams: a reasoned command is a stand-in no click reaches",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMDS_StandIn))

; Stands for a native menu whose captions and callbacks are read back.
class MMDSMenu {
	Text := "", Answer := "unread"

	Add(Label, Callback) {
		this.Text .= Label, this.Answer := Callback.Call()
	}

	Disable(Label) {
		this.Text .= "/g"
	}
}

_MMDS_Inert(Root) {
	Target := MMDSMenu()
	_MR_RenderSectionHeader(Target, Map("i18n", "k.head"))
	AssertEqual("— Section —/g", Target.Text)
	AssertEqual("", Target.Answer, "a header runs nothing")
	Target := MMDSMenu()
	AssertEqual("1", String(_MR_RenderGreyedStandIn(Target, Map("i18n", "k.a", "reason_key", "k.why"), "m")))
	AssertEqual("Aye — Paused/g", Target.Text)
	AssertEqual("", Target.Answer, "a stand-in runs nothing")
	Drawn := [], Shipped := Menu.Prototype.GetOwnPropDesc("SetIcon")
	Menu.Prototype.DefineProp("SetIcon", {Call: (Self, Label, Icon) => Drawn.Push(Label . "=" . Icon)})
	try _MR_RenderRows(Menu(), [Map("label", "flag", "icon", "fr.ico"),
		Map("label", "blank", "icon", ""), Map("label", "none")], "x", 1)
	finally Menu.Prototype.DefineProp("SetIcon", Shipped)
	AssertEqual("flag=fr.ico", _TSCS_Join(Drawn))
}
Test("drawing seams: inert rows run nothing and an icon goes to its own row",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMDS_Inert))





; =================================
; =================================
; ======= 2/ Graying Passes =======
; =================================
; =================================

; Grays one menu of two rows through both passes, reading Native as its state.
_MMDS_Passes(Native) {
	Text := ""
	Rule := Map("reason_key", "k.off", "roles", Map(1, "plain", 2, "unreasoned"))
	Gate := (Target) => _MR_ApplyCapabilityGate(Target, Rule, Map("name", "eng", "reason_key", "k.missing"))
	for Pass in [Gate, (Target) => _MR_ApplyCategoryOff(Target, Rule)] {
		Paint := Pass, Target := Menu(), Target.Add("one", (*) => 0), Target.Add("two", (*) => 0)
		Thrown := _MWT_Thrown(() => _MWT_Override(TrayMenuHandleItemState, (*) => Native, () => Paint(Target)))
		Text .= Thrown ? Type(Thrown) . " " . Thrown.Extra . " in " . Thrown.What . "|" : _MMFX_Native(Target)
	}
	return Text
}

_MMDS_States(Root) {
	AssertEqual("one/g|two — Missing/g|one/g|two — Off/g|", _MMDS_Passes(1),
		"a row the system reports gray already names its own reason")
	AssertEqual("one — Missing/g|two — Missing/g|one — Off/g|two — Off/g|", _MMDS_Passes(0))
	AssertEqual("OSError GetMenuState failed in _MR_ApplyCapabilityGate|OSError GetMenuState failed in _MR_ApplyCategoryOff|",
		_MMDS_Passes(0xFFFFFFFF))
}
Test("drawing seams: a graying pass stops on a state it cannot read",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMDS_States))

_MMDS_Lines(Root) {
	Root["capabilities"] := Map("eng", Map("reason_key", "k.missing"))
	Root["m"] := [Map("type", "toggle", "id", "sw", "i18n", "k.a", "checked_when", ["on"], "requires", ["eng"]),
		Map("type", "list", "id", "rows", "disabled_when", ["ready"])]
	Rows := () => [Map("label", "One"), Map("separator", 1), Map("label", "Two")]
	Build() => MenuRenderer_Build("m", "Cat", Map(), , Map("rows", Rows), Map("sw", (*) => 0), Map("on", () => 1))
	MenuCapability_Register("eng", "t", () => 0)
	AssertEqual("Aye — Missing/g|One — Missing/g|-|Two — Missing/g|", _MMFX_Native(Build()), "a line takes no reason")
	for Absent in [Map(), "text"] {
		if Absent is Map
			Root.Delete("capabilities")
		else
			Root["capabilities"] := Absent
		Text := _MMDG_Lines(() => AssertEqual("Aye/c|One/g|-|Two/g|", _MMFX_Native(Build())))
		AssertContains(Text, "'m' requires the undeclared capability 'eng'")
	}
}
_MMDS_WithCapabilities() {
	Table := _MenuCapabilityTable(), Probes := Table["probes"], Owners := Table["owners"]
	MenuCapability_ResetForTest()
	try _MMFX_With(Map(), _MMFX_Strings(), _MMDS_Lines)
	finally Table["probes"] := Probes, Table["owners"] := Owners
}
Test("drawing seams: a capability gate leaves the lines and an undeclared name alone", _MMDS_WithCapabilities)

; The native names forgotten once 256 menus have drawn a declared row.
_MMDS_Forgets() {
	Next := {Handle: 0x70000000}, Asked := {N: 0}, Live := Map()
	Count(Self, Handle) {
		Asked.N += 1
		return Live.Get(Handle, -1)
	}
	; Draws in new menus until the names are pruned; answers how many it took.
	Cycle() {
		Asked.N := 0
		loop 600 {
			Next.Handle += 1
			_MR_DeclaredTwinLabel({Handle: Next.Handle}, "m`nrow", "Row")
			if Asked.N
				return A_Index
		}
		return "never"
	}
	_MWT_Override(TrayMenuHandleItemCount, Count, _MMDS_Threshold.Bind(Cycle, Live, Next, Asked))
}
_MMDS_Threshold(Cycle, Live, Next, Asked) {
	Cycle()
	AssertEqual(256, Cycle(), "every destroyed menu is forgotten")
	AssertEqual(256, Asked.N)
	Live[Next.Handle + 1] := 0, Live[Next.Handle + 2] := 3
	Cycle()
	AssertEqual(254, Cycle(), "a live menu, empty or not, is kept")
}
Test("drawing seams: the native names of destroyed menus are forgotten together", _MMDS_Forgets)





; ======================================
; ======================================
; ======= 3/ Attributed Refusals =======
; ======================================
; ======================================

_MMDS_Blamed(Body) {
	Thrown := _MWT_Thrown(Body)
	return Thrown ? Type(Thrown) . ": " . Thrown.Message . " [" . Thrown.What . "]" . (Thrown.Extra == "" ? "" : " " . Thrown.Extra)
		: "accepted"
}

_MMDS_Attributed() {
	Table := _MenuCapabilityTable(), Probes := Table["probes"], Owners := Table["owners"]
	MenuCapability_ResetForTest()
	_MMDS_BadName() => MenuCapability_Register("Bad", "o", () => 1)
	try {
		Text := _MMDS_Blamed(_MMDS_BadName) . "`n" . _MMDS_Blamed(() => MenuCapability_Register("abc", "", () => 1))
			. "`n" . _MMDS_Blamed(() => MenuCapability_Register("abc", "o", "probe"))
		MenuCapability_Register("abc", "first", () => 1)
		Text .= "`n" . _MMDS_Blamed(() => MenuCapability_Register("abc", "second", () => 1))
	} finally Table["probes"] := Probes, Table["owners"] := Owners
	AssertEqual("ValueError: A menu capability name must be snake_case. [MenuCapability_Register] Bad`n"
		. "ValueError: Menu capability 'abc' needs its owner. [MenuCapability_Register]`n"
		. "TypeError: Menu capability 'abc' needs a probe function. [MenuCapability_Register]`n"
		. "Error: Menu capability 'abc' is already probed by first. [MenuCapability_Register]", Text)
	AssertEqual("TypeError: The call between menu rows must be callable or 0. [MenuRenderer_BetweenRows]",
		_MMDS_Blamed(() => MenuRenderer_BetweenRows("serve")))
}
Test("drawing seams: a refused registration names the call that was refused", _MMDS_Attributed)

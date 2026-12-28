; tests/unit/menu/engine/manifest/test_manifest_menu_build_edges_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Build Edge Tests
; DESCRIPTION:
; What a menu build does with the unusual declarations: missing owners, pending
; separators around a grayed stand-in, a switch that drew nothing, capability
; gating over rows already grayed, deep lists, and the deferred build's segments.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Build Refusals =======
; =================================
; =================================

_MMBE_With(Body) {
	_MMFX_With(Map(), _MMFX_Strings(), Body)
}

_MMBE_Bare(Root) {
	Root["m"] := [Map("type", "command", "id", "c", "i18n", "k.title"),
		Map("type", "toggle", "id", "t", "i18n", "k.a", "checked_when", ["on"]),
		Map("type", "choice", "id", "h", "i18n", "k.a", "path", "p", "choices", [Map("value", "a", "i18n", "k.a")]),
		Map("type", "group", "id", "g", "i18n", "k.b"), Map("type", "list", "id", "rows"),
		Map("type", "action", "id", "act")]
	Built := ""
	Text := _MMDG_Lines(() => Built := MenuRenderer_Build("m", "Cat", Map()))
	AssertTrue(Built is Menu, "a build without any owner still answers a menu")
	AssertEqual("", _MMFX_Native(Built))
	AssertContains(Text, "No provider for list item 'rows' in 'm'")
	AssertContains(Text, "No handler for action item 'act' in 'm'")
	Thrown := ""
	try MenuRenderer_Build("m", "Cat", Map(), , , , , , Map("g", 2))
	catch as Failure
		Thrown := Failure.Message
	AssertContains(Thrown, "requires an explicit Boolean fact.")
}
Test("build edges: a build without owners draws nothing and says why", () => _MMBE_With(_MMBE_Bare))

_MMBE_Unnamed(Root) {
	Calls := {N: 0}
	Handler(*) => Calls.N += 1
	Rows() => [Map("label", "never")]
	Root["m"] := [Map("type", "action"), Map("type", "list")]
	Built := MenuRenderer_Build("m", "Cat", Map("", Handler), , Map("", Rows))
	AssertEqual(0, Calls.N, "a row without an id has no handler")
	AssertEqual("", _MMFX_Native(Built), "a list without an id has no provider")
}
Test("build edges: a row without an id reaches no handler or provider", () => _MMBE_With(_MMBE_Unnamed))

_MMBE_Drift(Root) {
	Hidden := Map("type", "command", "id", "h", "i18n", "k.a", "platforms", ["hs"])
	Text := ""
	Drawn(Item, Handlers) {
		Root["m"] := [Item]
		return _MMDG_Lines(() => MenuRenderer_Build("m", "Cat", Handlers))
	}
	AssertContains(Drawn(Hidden, Map("h", (*) => 0)), "Item 'h' in 'm' is platform-filtered out")
	AssertFalse(InStr(Drawn(Hidden, Map("other", (*) => 0)), "platform-filtered"), "no handler, no drift")
	Hidden.Delete("id")
	AssertFalse(InStr(Drawn(Hidden, Map("", (*) => 0)), "platform-filtered"), "no id, no drift")
}
Test("build edges: a handler of a hidden row is reported as drift", () => _MMBE_With(_MMBE_Drift))





; ====================================
; ====================================
; ======= 2/ Lines And Graying =======
; ====================================
; ====================================

_MMBE_Lines(Root) {
	Command := Map("type", "command", "id", "c", "i18n", "k.title")
	Grey := Map("type", "command", "id", "x", "i18n", "k.b", "platforms", ["hs"], "unavailable", "grey",
		"reason_key", "k.why")
	Other := Map("type", "command", "id", "d", "i18n", "k.a")
	Root["m"] := [Command, Map("type", "---"), Grey, Other]
	Built := MenuRenderer_Build("m", "Cat", Map(), , , Map("c", (*) => 0, "d", (*) => 0))
	AssertEqual("Title|-|Bee — Paused/g|Aye|", _MMFX_Native(Built), "one declared line, drawn once")
}
Test("build edges: a line before a grayed stand-in is drawn once", () => _MMBE_With(_MMBE_Lines))

_MMBE_Counted(Root) {
	Item := _MMPC_Counted(_MMPC_Policy())
	Root["m"] := [Item, Map("type", "list", "id", "rows")]
	Child := Menu(), Child.Add("inside", (*) => 0)
	Entry := MenuRowEntry("first", false)
	Built := MenuRenderer_Build("m", "Cat", Map(), Map("g", () => Child),
		Map("rows", () => [Map("label", "One", "action", (*) => 0, "entry", Entry)]), ,
		Map("total", () => 2, "present", () => 1))
	try {
		AssertEqual("Title (2)/s|One|", _MMFX_Native(Built), "a well-formed count policy draws its group")
		AssertEqual("m/rows", Entry.List, "a listed entry is named after its menu and list")
	} finally MenuDispatcher_PruneMenu(Built)
}
Test("build edges: a counted group and a listed entry are drawn", () => _MMBE_With(_MMBE_Counted))

_MMBE_CountPolicy(Root) {
	Root["m"] := [Map("type", "group", "id", "g", "i18n", "k.a", "caption_count_policy", Map()),
		Map("type", "group", "id", "h", "i18n", "k.b")]
	Child := Menu(), Child.Add("inside", (*) => 0)
	Built := MenuRenderer_Build("m", "Cat", Map(), Map("g", () => Child, "h", () => Child))
	AssertEqual("Bee/s|", _MMFX_Native(Built), "a group with a malformed count policy is not drawn")
}
Test("build edges: a malformed count policy drops its row alone", () => _MMBE_With(_MMBE_CountPolicy))

_MMBE_EmptySwitch(Root) {
	Root["m"] := [Map("type", "command", "id", "a", "i18n", "k.a"),
		Map("type", "toggle", "id", "sw", "i18n", "k.title", "checked_when", ["on"], "submenu_off_reason_key", "k.off"),
		Map("type", "command", "id", "b", "i18n", "k.b")]
	Commands := Map("a", (*) => 0, "b", (*) => 0)
	Getters := Map("on", () => 0)
	Built := MenuRenderer_Build("m", "Cat", Map(), , , Commands, Getters)
	AssertEqual("Aye|Bee|", _MMFX_Native(Built), "a switch that drew no row grays nothing")
	Commands["sw"] := (*) => 0
	Built := MenuRenderer_Build("m", "Cat", Map(), , , Commands, Getters)
	AssertEqual("Aye — Off/g|Title|Bee — Off/g|", _MMFX_Native(Built), "the rows above the switch too")
}
Test("build edges: only a drawn switch grays its category", () => _MMBE_With(_MMBE_EmptySwitch))

_MMBE_Gate(Root) {
	Root["capabilities"] := Map("eng", Map("reason_key", "k.missing"))
	Root["m"] := [Map("type", "command", "id", "c", "i18n", "k.title", "requires", ["eng"]),
		Map("type", "command", "id", "w", "i18n", "k.free", "disabled_when", ["ready"], "disabled_reason_key", "k.why")]
	Commands := Map("c", (*) => 0, "w", (*) => 0), Getters := Map("ready", () => 0, "on", () => 1)
	MenuCapability_Register("eng", "t", () => 0)
	Built() => _MMFX_Native(MenuRenderer_Build("m", "Cat", Map(), , , Commands, Getters))
	AssertEqual("Title|Other… — Paused/g|", Built(), "only a switch requires a capability")
	Root["m"].InsertAt(1, Map("type", "toggle", "id", "sw", "i18n", "k.a", "checked_when", ["on"], "requires", ["eng"]))
	Commands["sw"] := (*) => 0
	Text := _MMDG_Lines(() => AssertEqual("Aye — Missing/g|Title — Missing/g|Other… — Paused/g|", Built(),
		"a reason is named once"))
	AssertFalse(InStr(Text, "gave no answer"), "an answering probe is no failure")
	MenuCapability_Register("eng", "t", () => "no")
	Text := _MMDG_Lines(() => Built())
	AssertContains(Text, "probe returned String, expected a Boolean or an empty answer")
}
_MMBE_WithCapabilities() {
	Table := _MenuCapabilityTable(), Probes := Table["probes"], Owners := Table["owners"]
	MenuCapability_ResetForTest()
	try _MMBE_With(_MMBE_Gate)
	finally Table["probes"] := Probes, Table["owners"] := Owners
}
Test("build edges: a missing capability leaves a reasoned row as it reads", _MMBE_WithCapabilities)

_MMBE_Registry() {
	Table := _MenuCapabilityTable(), Probes := Table["probes"], Owners := Table["owners"]
	MenuCapability_ResetForTest()
	try {
		MenuCapability_Register("abc", "first", () => 1)
		Thrown := ""
		try MenuCapability_Register("abc", "second", () => 0)
		catch as Failure
			Thrown := Failure.Message
		AssertEqual("Menu capability 'abc' is already probed by first.", Thrown)
		AssertEqual(1, MenuCapability_Read("abc"))
	} finally Table["probes"] := Probes, Table["owners"] := Owners
	Saved := MenuRenderer_BetweenRows(), Thrown := ""
	try MenuRenderer_BetweenRows("serve")
	catch TypeError as Failure
		Thrown := Failure.Message
	finally MenuRenderer_BetweenRows(Saved)
	AssertEqual("The call between menu rows must be callable or 0.", Thrown)
}
Test("build edges: a second owner and a bad served call are named", _MMBE_Registry)





; ================================
; ================================
; ======= 3/ List And Tree =======
; ================================
; ================================

; How many nested menus a list draws below its first one.
_MMBE_Depth(Built) {
	Depth := 0, Handle := Built.Handle
	while Child := TrayMenuSubmenuHandle(Handle, 0)
		Handle := Child, Depth += 1
	return Depth
}

_MMBE_Nesting(Root) {
	Rows := [Map("label", "leaf")]
	loop MR_MAX_LIST_DEPTH + 1
		Rows := [Map("label", "level", "items", Rows)]
	Root["m"] := [Map("type", "list", "id", "rows")]
	Built := MenuRenderer_Build("m", "Cat", Map(), , Map("rows", () => Rows))
	AssertEqual(MR_MAX_LIST_DEPTH, _MMBE_Depth(Built), "the first level of a list is depth one")
	AssertEqual("0", String(_MR_RenderRows(Menu(), [Map("label", "deep")], "x", MR_MAX_LIST_DEPTH + 1)))
	Text := _MMDG_Lines(() => _MR_RenderRows(Menu(), [Map("label", "both", "action", (*) => 0, "submenu", Menu())], "x", 1))
	AssertContains(Text, "carries both an 'action' and a subtree")
}
Test("build edges: a list nests up to the shared limit", () => _MMBE_With(_MMBE_Nesting))

; Records the segment names a build opens, without reading process counters.
class MMBEProbe extends MenuDeferredProbe {
	__New() {
		this.Stack := [], this.Names := ""
	}

	Begin(Label) {
		this.Stack.Push(Label), this.Names .= Label . "|"
	}

	Unwind(Depth) {
		while this.Stack.Length > Depth
			this.Stack.Pop()
	}
}

_MMBE_Probe(Root) {
	global _MenuDeferredProbe
	Root["m"] := [Map("type", "command", "id", "c", "i18n", "k.title"), Map("type", "list", "id", "rows"),
		Map("type", "---"), Map()]
	Saved := _MenuDeferredProbe
	try {
		Probe := MMBEProbe()
		_MenuDeferredProbe := Probe
		Probe.Begin("build")
		MenuRenderer_Build("m", "Cat", Map(), , Map("rows", () => [Map("label", "One")]), Map("c", (*) => 0))
		AssertEqual(1, Probe.Stack.Length, "a build closes its segments")
		AssertEqual("build|m|m:prologue|m/c|m/rows|m/rows:render|m/---|m/?|m:epilogue|", Probe.Names)
	} finally _MenuDeferredProbe := Saved
}
Test("build edges: a deferred build times each step under its own name", () => _MMBE_With(_MMBE_Probe))

_MMBE_Families(Root) {
	Message(Node) {
		Root["dynamic_hotstring_families"] := Node
		try _MR_GetDynamicHotstringFamilies()
		catch as Failure
			return Failure.Message
		return "accepted"
	}
	Family := Map("id", "a", "section", "s", "i18n", "k.a", "legacy_key", "l")
	AssertEqual("accepted", Message(Map("rows", [Family, Map("separator", 1)])))
	AssertEqual("Dynamic hotstring family must be a record.", Message(Map("rows", ["a"])))
	AssertEqual("Dynamic separator cannot also be a family.", Message(Map("rows", [Map("separator", 1, "id", "a")])))
	for Key in ["id", "section", "i18n", "legacy_key"] {
		for Bad in ["", 5] {
			Row := Family.Clone(), Row[Key] := Bad
			AssertEqual("Dynamic hotstring family requires " . Key . ".", Message(Map("rows", [Row])))
		}
		Row := Family.Clone(), Row.Delete(Key)
		AssertEqual("Dynamic hotstring family requires " . Key . ".", Message(Map("rows", [Row])))
	}
	AssertEqual("Duplicate Dynamic hotstring family: a.", Message(Map("rows", [Family, Family])))
}
Test("build edges: a malformed hotstring family is named", () => _MMBE_With(_MMBE_Families))

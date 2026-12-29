; tests/unit/settings/engine/publication/test_binding_identity_publications.ahk

; ==============================================================================
; MODULE: Binding Identity Publication Tests
; DESCRIPTION:
; A stored binding is retired only against a complete catalogue its native
; owner published: anything else stays unjudged, so no user binding is offered
; for cleanup by mistake. Covers the gesture, script, tap-key and keyboard
; domains, what each publication refuses and the reason shown for a retired one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/metrics/refusal.ahk




_TBIP_Catalogue(Prefix, Names*) {
	Slots := Map()
	for Name in Names
		Slots[Name] := true
	return Map("prefix", Prefix, "slots", Slots)
}

_TBIP_GestureVerdicts() {
	Swipes := _TBIP_Catalogue("swipe__", "up", "down")
	for Row in [["swipe__up", "current"], ["swipe__down", "current"], ["swipe__left", "retired"],
		["swipe__UP", "retired"], ["SWIPE__up", "unjudged"], ["tap__up", "unjudged"], ["up", "unjudged"],
		["swipe__", "retired"]]
		AssertEqual(Row[2], ConfigBindingIdentityGestureStatus(Row[1], Swipes), "prefixed " . Row[1])
	Bare := _TBIP_Catalogue("", "up")
	for Row in [["up", "current"], ["down", "retired"], ["Up", "retired"], ["swipe__up", "unjudged"]]
		AssertEqual(Row[2], ConfigBindingIdentityGestureStatus(Row[1], Bare), "unprefixed " . Row[1])
	for Id in [5, 1.5, Map()]
		AssertEqual("unjudged", ConfigBindingIdentityGestureStatus(Id, Swipes), "an id that is no text")
	AssertEqual("unjudged", ConfigBindingIdentityGestureStatus("swipe__up"), "no publication, no verdict")
}
Test("binding identity: a gesture binding is retired only inside its published domain", _TBIP_GestureVerdicts)

_TBIP_MalformedGestureCatalogues() {
	Rows := [
		["catalogue", "catalogue"],
		["catalogue", Map("slots", Map("a", true))],
		["catalogue", Map("prefix", "p__")],
		["catalogue", Map("prefix", 5, "slots", Map("a", true))],
		["catalogue", Map("prefix", "p__", "slots", ["a"])],
		["slot name not text", Map("prefix", "p__", "slots", Map(5, true))],
		["empty slot name", Map("prefix", "p__", "slots", Map("", true))],
		["slot name with a separator", Map("prefix", "p__", "slots", Map("a__b", true))],
		["member not Boolean", Map("prefix", "p__", "slots", Map("a", "1"))],
		["member not true", Map("prefix", "p__", "slots", Map("a", false))],
		["a bad member after a good one", Map("prefix", "p__", "slots", Map("a", true, "b", 0))],
	]
	for Row in Rows {
		Said := "config_binding_identity: invalid published " . (Row[1] == "catalogue" ? "catalogue" : "slot set")
		for Id in ["p__a", 5]
			AssertRefused("ValueError", Said, ConfigBindingIdentityGestureStatus.Bind(Id, Row[2]))
	}
}
Test("binding identity: a malformed catalogue is refused, never judged", _TBIP_MalformedGestureCatalogues)

; The three strict domains accept only their own prefix and a nonempty set.
_TBIP_StrictDomains() {
	return [
		["script", ConfigBindingIdentityScriptStatus, "script__", "script catalogue"],
		["tap key", ConfigBindingIdentityTapStatus, "tap_key__", "tap-key catalogue"],
		["keyboard", ConfigBindingIdentityKeyboardStatus, "keyboard__", "keyboard catalogue"],
	]
}

_TBIP_StrictDomainVerdictsAndRefusals() {
	for Domain in _TBIP_StrictDomains() {
		Name := Domain[1], Status := Domain[2], Prefix := Domain[3]
		Good := _TBIP_Catalogue(Prefix, "k")
		AssertEqual("current", Status.Call(Prefix . "k", Good), Name)
		AssertEqual("retired", Status.Call(Prefix . "z", Good), Name)
		AssertEqual("unjudged", Status.Call("other__k", Good), Name)
		AssertEqual("unjudged", Status.Call(Prefix . "k"), Name . " without a publication")
		Rows := [
			["not a map", "catalogue"],
			["no prefix", Map("slots", Map("k", true))],
			["another prefix", _TBIP_Catalogue("other__", "k")],
			["prefix in capitals", _TBIP_Catalogue(StrUpper(Prefix), "k")],
			["no slots", Map("prefix", Prefix)],
			["slots not a map", Map("prefix", Prefix, "slots", ["k"])],
			["no slot at all", Map("prefix", Prefix, "slots", Map())],
		]
		for Row in Rows
			AssertRefused("ValueError", "config_binding_identity: invalid published " . Domain[4],
				Status.Bind(Prefix . "k", Row[2]))
	}
	AssertEqual("no script chord slot of this build has this name", ConfigBindingIdentityScriptRetiredReason())
	AssertEqual("no number-row tap key of this build has this name", ConfigBindingIdentityTapRetiredReason())
	AssertEqual("no keyboard shortcut slot of this build has this name", ConfigBindingIdentityKeyboardRetiredReason())
}
Test("binding identity: script, tap-key and keyboard judge only their own complete domain",
	_TBIP_StrictDomainVerdictsAndRefusals)

_TBIP_SparseIds() {
	Ids := ["a"]
	Ids.Length := 2
	return Ids
}

_TBIP_BadIdLists() => [
	["not an array", Map(1, "a")], ["empty", []], ["not text", [5]], ["an empty name", [""]],
	["a separator in a name", ["a__b"]], ["a duplicate", ["a", "a"]],
	["a bad name after a good one", ["a", ""]],
]

_TBIP_ScriptPublication() {
	for Row in _TBIP_BadIdLists()
		AssertRefused("ValueError", "script chords: invalid published slot catalogue",
			ConfigBindingIdentityScriptPublication.Bind(Row[2]))
	; The hole is refused where it is read, before the count of the names.
	AssertRefused("UnsetError", "variable", ConfigBindingIdentityScriptPublication.Bind(_TBIP_SparseIds()))
	Short := ["a", "b"]
	Short.DefineProp("__Enum", { Call: (This, Count) => ["a"].__Enum(Count) })
	AssertRefused("ValueError", "script chords: invalid published slot catalogue",
		ConfigBindingIdentityScriptPublication.Bind(Short))
	Ids := ["a", "A", "b"]
	Published := ConfigBindingIdentityScriptPublication(Ids)
	Assert(Published.Source == Ids, "the publication names the declaration it was built from")
	AssertEqual("script__", Published.Catalogue["prefix"])
	AssertEqual(3, Published.Catalogue["slots"].Count, "names differing by case are two slots")
	AssertEqual("current", ConfigBindingIdentityScriptStatus("script__A", Published.Catalogue))
	AssertEqual("retired", ConfigBindingIdentityScriptStatus("script__B", Published.Catalogue))
}
Test("binding identity: the script publication admits only a complete exact slot list", _TBIP_ScriptPublication)

_TBIP_TapPublication() {
	for Row in _TBIP_BadIdLists()
		AssertRefused("ValueError", "tap keys: invalid published slot catalogue",
			ConfigBindingIdentityTapPublication.Bind(Row[2], Map("a", 2)))
	AssertRefused("UnsetError", "variable", ConfigBindingIdentityTapPublication.Bind(_TBIP_SparseIds(), Map("a", 2)))
	Rows := [
		["invalid published slot", ["a"], [2]],
		["incomplete published scan", ["a", "b"], Map("a", 2)],
		["incomplete published scan", ["a"], Map("a", 2, "b", 3)],
		["invalid published scan", ["a"], Map("b", 2)],
		["invalid published scan", ["a"], Map(1, 2)],
		["invalid published scan", ["a"], Map("a", "2")],
		["invalid published scan", ["a"], Map("a", 0)],
		["invalid published scan", ["a"], Map("a", -1)],
		["invalid published scan", ["a", "b"], Map("a", 2, "b", 2)],
	]
	for Row in Rows
		AssertRefused("ValueError", "tap keys: " . Row[1] . " catalogue",
			ConfigBindingIdentityTapPublication.Bind(Row[2], Row[3]))
	Ids := ["a", "A"], Scans := Map("a", 1, "A", 2)
	Published := ConfigBindingIdentityTapPublication(Ids, Scans)
	Assert(Published.Source == Ids, "the publication names its order declaration")
	Assert(Published.ScanSource == Scans, "and its scan declaration")
	Scans["a"] := 99
	AssertEqual(1, Published.Scans["a"], "a later change of the declaration leaves the publication")
	AssertEqual(2, Published.Scans["A"])
	AssertEqual(2, Published.Scans.Count)
	AssertEqual("tap_key__", Published.Catalogue["prefix"])
	AssertEqual("current", ConfigBindingIdentityTapStatus("tap_key__A", Published.Catalogue))
	AssertEqual("retired", ConfigBindingIdentityTapStatus("tap_key__b", Published.Catalogue))
}
Test("binding identity: the tap-key publication needs one distinct scan for each slot", _TBIP_TapPublication)

class _TBIP_NativeList extends Array {
}

_TBIP_KeyboardPublication() {
	Named := ["a"]
	Named.DefineProp("Note", { value: 1 })
	Bad := _TBIP_BadIdLists()
	Bad.Push(["sparse", _TBIP_SparseIds()], ["a list of another class", _TBIP_NativeList("a")], ["a list with a property", Named])
	for Row in Bad
		AssertRefused("ValueError", "config_binding_identity: invalid native keyboard catalogue",
			ConfigBindingIdentityKeyboardCatalogue.Bind(Row[2]))
	Catalogue := ConfigBindingIdentityKeyboardCatalogue(["a", "A"])
	AssertEqual("keyboard__", Catalogue["prefix"])
	AssertEqual(2, Catalogue["slots"].Count, "names differing by case are two slots")
	AssertEqual("current", ConfigBindingIdentityKeyboardStatus("keyboard__A", Catalogue))
	AssertEqual("retired", ConfigBindingIdentityKeyboardStatus("keyboard__b", Catalogue))
}
Test("binding identity: the keyboard publication admits only a complete plain slot list", _TBIP_KeyboardPublication)

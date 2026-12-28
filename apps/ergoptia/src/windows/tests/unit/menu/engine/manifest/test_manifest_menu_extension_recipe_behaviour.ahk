; tests/unit/menu/engine/manifest/test_manifest_menu_extension_recipe_behaviour.ahk

; ==============================================================================
; MODULE: Extension Menu Recipe Behavior Tests
; DESCRIPTION:
; An extension submenu is built only from a well-formed declared construction,
; by untouched owners, and a construction source changed while the extension's
; builder runs publishes nothing further.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; A list and a record of another class: `is` accepts them, their base does not.
class MMXCMap extends Map {
}
class MMXCList extends Array {
}

_MMXC_Derived(Source) {
	if Source is Array {
		Copy := MMXCList()
		Copy.Push(Source*)
		return Copy
	}
	Copy := MMXCMap()
	for Key, Value in Source
		Copy[Key] := Value
	return Copy
}

BuildExtMenu_mmxc_extension(Target, *) {
	global _MMXC_Builder
	_MMXC_Builder.Call(Target)
}

; The real owner behind a `Call` of its own: it answers exactly as before, so
; only a check of the owner itself can refuse it.
_MMXC_Rewrapped(Owner, Body) {
	Invoke := Func.Prototype.Call
	Owner.DefineProp("Call", {Call: (Self, Params*) => Invoke.Call(Self, Params*)})
	try Body()
	finally Owner.DeleteProp("Call")
}

_MMXC_Wrap(Owner) {
	Owner.DefineProp("Call", {Call: ((Invoke) => (Self, Params*) => Invoke.Call(Self, Params*))(Func.Prototype.Call)})
}

; Body gets Make, which answers "made" or "refused" from a private copy of the
; shipped root, and the ledger every made menu must join.
_MMXC_With(Body) {
	global _MM_MANIFEST_ROOT_CACHE, _MMXC_Builder
	Saved := _MM_GetManifestRoot(), Key := "shortcut_extension_construction_ahk"
	Root := Saved.Clone()
	_MM_MANIFEST_ROOT_CACHE := Root
	_MMXC_Builder := (Target) => Target.Add("real", (*) => 0)
	Owned := []
	Make(Ledger := unset) {
		Made := MenuRenderer_ConstructObservedMenu(Key, "mmxc-extension", "Name", _SC_ObserveExtensionMenu,
			IsSet(Ledger) ? Ledger : Owned)
		return Made is Menu ? "made" : "refused " . Made
	}
	try Body(Root, Key, Make, Owned)
	finally {
		_MM_MANIFEST_ROOT_CACHE := Saved
		for Native in Owned {
			Native.Delete()
			MenuDispatcher_PruneMenu(Native)
		}
	}
}





; =======================================
; =======================================
; ======= 2/ Declared Recipes ===========
; =======================================
; =======================================

_MMXC_Recipes(Root, Key, Make, Owned) {
	Shipped := Root[Key], Program := Shipped["program"]
	AssertEqual("made", Make(), "the shipped recipe builds")
	Refused(Recipe, Why) {
		Root[Key] := Recipe
		AssertEqual("refused 0", Make(), Why)
	}
	With(Field, Value) {
		Recipe := Shipped.Clone(), Recipe[Field] := Value
		return Recipe
	}
	Refused(With("kind", "other_menu"), "another kind of construction")
	Refused(With("platform", "hs"), "another platform's recipe")
	Refused(With("program", Map()), "a program that is no list")
	Refused(With("result_frame", 5), "a frame name that is no text")
	Refused(With("result_frame", ""), "an empty frame name")
	Refused(With("append_outcomes", "failed"), "outcomes that are no list")
	Refused(With("extra", 1), "a field the construction does not know")
	for Outcomes in [["populated"], ["unknown"], ["failed", "failed"], [5]]
		Refused(With("append_outcomes", Outcomes), "no such eligible outcome")
	for Steps in [[Program[1], Program[2], Program[3]], [Program[1], Program[2], Program[3], Program[3]],
		[Program[1], Program[2], Program[3], "other"]]
		Refused(With("program", Steps), "four distinct declared steps")
	Tagged := Shipped.Clone(), Tagged.Extra := 1
	Refused(Tagged, "a recipe that is not plain data")
	Refused(_MMXC_Derived(Shipped), "a recipe of another class")
	for Field in ["program", "append_outcomes"] {
		List := Shipped[Field].Clone(), List.Extra := 1
		Refused(With(Field, List), Field . " that is not plain data")
		Refused(With(Field, _MMXC_Derived(Shipped[Field])), Field . " of another class")
	}
	Root.Delete(Key)
	AssertEqual("refused 0", Make(), "no recipe declared")
	Root[Key] := Shipped
	AssertEqual(1, Owned.Length, "no refusal allocated a menu")
	Tagged := [], Tagged.Extra := 1
	for Ledger in [Tagged, MMXCList()] {
		AssertEqual("refused 0", Make(Ledger), "a ledger that is not a plain list")
		AssertEqual(0, Ledger.Length)
	}
	Root[Key] := Shipped, Root["other_construction"] := Shipped
	AssertFalse(MenuRenderer_ConstructObservedMenu("other_construction", "mmxc-extension", "Name",
		_SC_ObserveExtensionMenu, Owned), "only the declared construction key")
	Root.Extra := 1
	AssertEqual("refused 0", Make(), "a root that is not plain data")
	Root.DeleteProp("Extra")
	_MM_Swap(_MMXC_Derived(Root))
	AssertEqual("refused 0", Make(), "a root of another class")
}
Test("extension recipe: only a well-formed declared construction builds", () => _MMXC_With(_MMXC_Recipes))

_MMXC_Owners(Root, Key, Make, Owned) {
	for Owner in [MenuRenderer_ConstructObservedMenu, _MR_DeclaredParentCallable, _MR_GetManifestRoot,
		_MM_GetManifestRoot, _MR_ReasonedGroupSnapshot, _MR_ReasonedGroupCurrent, _MR_FrameNativeConstructorCurrent,
		_SC_ObserveExtensionMenu, MenuRenderer_TemplateRows, _MR_AppendTemplateRowsAdmitted]
		_MMXC_Rewrapped(Owner, ((Name) => () => AssertEqual("refused 0", Make(), "rewrapped " . Name))(Owner.Name))
	AssertEqual(0, Owned.Length)
	AssertEqual("made", Make(), "the untouched owners build again")
}
Test("extension recipe: an owner that gained its own call is refused", () => _MMXC_With(_MMXC_Owners))

_MMXC_Withdrawn(Root, Key, Make, Owned) {
	global _MMXC_Builder
	Shipped := Root[Key]
	Recipe := Shipped.Clone(), Recipe["result_frame"] := Shipped["result_frame"]
	Root[Key] := Recipe
	for Change in [() => Root[Key] := Recipe.Clone(), () => Recipe["kind"] := "other",
		() => Root.Delete(Key), () => Root.Extra := 1, () => _MM_Swap(Root.Clone()),
		() => _MMXC_Wrap(_SC_ObserveExtensionMenu), () => _MMXC_Wrap(_MR_DeclaredParentCallable)] {
		Root[Key] := Recipe, Recipe["kind"] := Shipped["kind"]
		_MM_Swap(Root)
		_MMXC_Builder := ((Action) => (Target) => (Target.Add("real", (*) => 0), Action()))(Change)
		AssertContains(_MMXC_Thrown(Make), "Shortcut extension construction source was withdrawn")
		for Owner in [_SC_ObserveExtensionMenu, _MR_DeclaredParentCallable]
			if Owner.HasOwnProp("Call")
				Owner.DeleteProp("Call")
		if Root.HasOwnProp("Extra")
			Root.DeleteProp("Extra")
	}
}
Test("extension recipe: a source changed during the builder publishes nothing further",
	() => _MMXC_With(_MMXC_Withdrawn))

_MM_Swap(Root) {
	global _MM_MANIFEST_ROOT_CACHE
	_MM_MANIFEST_ROOT_CACHE := Root
}

_MMXC_Thrown(Make) {
	try Make()
	catch as Failure
		return Failure.Message
	return "no refusal"
}

_MMXC_Markers(Root, Key, Make, Owned) {
	global _MMXC_Builder
	Empty := Root["shortcut_extension_error_frame"]
	_MMXC_Builder := (Target) => 0
	AssertEqual("made", Make())
	AssertEqual(1, TrayMenuItemCount(Owned[1]), "an empty build shows its marker")
	_MMXC_Builder := (Target) => Root["shortcut_extension_error_frame"] := []
	AssertEqual("Shortcut extension error marker was withdrawn during its native builder", _MMXC_Thrown(Make))
	Root["shortcut_extension_error_frame"] := Empty
}
Test("extension recipe: a marker withdrawn during the builder is reported", () => _MMXC_With(_MMXC_Markers))

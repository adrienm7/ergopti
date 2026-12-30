; tests/unit/menu/engine/manifest/test_manifest_menu_construction_sweep_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Construction Sweep Tests
; DESCRIPTION:
; A parent replacement and an extension menu are the two renderer paths that
; hand over a native menu. Each sweep withdraws one source at every look they
; take: nothing is admitted, built or published from a source that moved while
; something was still to be read. The sweeper is the withdrawal sweep file's.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Parent Replacement =======
; =====================================
; =====================================

; A prime step reaches every kind of look without replaying all thousand.
_MMWC_STEP() {
	return 13
}

_MMWC_Moves(Root, Target, Previous) {
	Rows := Root["m"], Item := Rows[1], Moves := _MMWS_Roots(Root)
	Moves.Delete("reclassed"), Moves.Delete("tagged")
	Moves["redeclared"] := _MMWS_Field(Root, "m", Rows.Clone())
	Moves["undeclared"] := _MMWS_Field(Root, "m")
	Moves["renamed"] := _MMWS_Field(Item, "i18n", "k.a")
	Moves["disabled"] := [() => Item["disabled_when"] := ["x"], () => Item.Delete("disabled_when")]
	Moves["tagged rows"] := [() => Rows.Extra := 1, () => Rows.DeleteProp("Extra")]
	return Moves
}

_MMWC_Admission(Root, Target, Previous, Next) {
	Admit() => MenuRenderer_GroupReplacement(Target, "m", "g", Previous)
	for Name, Moves in _MMWC_Moves(Root, Target, Previous)
		_MMWS_Holds("admission " . Name, Moves, Admit, Name == "reloaded" || Name == "redeclared" ? "ArA" : "rA",
			Name == "reloaded" ? 80 : 41, _MMWC_STEP())
	_MMWS_Holds("caption moved", [() => Target.Rename("2&", "Moved"), () => Target.Rename("2&", "Title")],
		Admit, "rA", 357, _MMWC_STEP())
	_MMWS_Holds("second caption", [() => (Target.Add("copy", (*) => 0), Target.Rename("3&", "Title")),
		() => Target.Delete("3&")], Admit, "rA", 714, _MMWC_STEP())
	for Owner in [MenuRenderer_GroupReplacement, MenuRenderer_GroupRow, _MR_RenderRows, _I18nEnsureFallbacksLoaded]
		_MMWS_Holds("admission without " . Owner.Name, _MMWS_Wrapped(Owner), Admit, "rA", 38, _MMWC_STEP())
}
Test("construction sweep: a parent replacement is refused whenever its source or slot moves",
	() => _MMRP_With(_MMWC_Admission))

_MMWC_Publication(Root, Target, Previous, Next) {
	Receiver := MenuRenderer_GroupReplacement(Target, "m", "g", Previous)
	Publish() {
		Answer := Receiver.Call(Next)
		if TrayMenuSubmenuHandle(Target.Handle, 1) != Next.Handle
			return Answer
		Target.Add("Title", Previous)
		return Answer == 1 ? Next : "mixed"
	}
	for Name, Moves in _MMWC_Moves(Root, Target, Previous)
		_MMWS_Holds("publication " . Name, Moves, Publish, "rA", Name == "reloaded" ? 80 : 41, _MMWC_STEP())
	_MMWS_Holds("second caption", [() => (Target.Add("copy", (*) => 0), Target.Rename("3&", "Title")),
		() => Target.Delete("3&")], Publish, "rA", 714, _MMWC_STEP())
	for Owner in [MenuRenderer_GroupReplacement, _MR_RenderRows]
		_MMWS_Holds("publication without " . Owner.Name, _MMWS_Wrapped(Owner), Publish, "rA", 38, _MMWC_STEP())
}
Test("construction sweep: a parent replacement publishes nothing whenever its source moves",
	() => _MMRP_With(_MMWC_Publication))





; ==================================
; ==================================
; ======= 2/ Extension Menus =======
; ==================================
; ==================================

; Builds one extension menu and forgets it, whatever the outcome.
_MMWC_Build(Key) {
	Owned := []
	try return MenuRenderer_ConstructObservedMenu(Key, "mmxc-extension", "Name", _SC_ObserveExtensionMenu, Owned)
	finally {
		for Native in Owned
			MenuDispatcher_PruneMenu(Native)
	}
}

_MMWC_Extension(Root, Key, Make, Owned) {
	Build() => _MMWC_Build(Key)
	Roots := _MMWS_Roots(Root)
	_MMWS_Holds("tagged", Roots["tagged"], Build, "rtrtA", 3)
	_MMWS_Holds("reclassed", Roots["reclassed"], Build, "rtrtA", 3)
	_MMWS_Holds("reloaded", Roots["reloaded"], Build, "AtrtA", 4)
	_MMWS_Holds("redeclared", _MMWS_Field(Root, Key, Root[Key].Clone()), Build, "AtrtA", 3)
	_MMWS_Holds("undeclared", _MMWS_Field(Root, Key), Build, "rtrtA", 3)
}
Test("construction sweep: an extension menu is built from one unmoved declaration", () => _MMXC_With(_MMWC_Extension))

_MMWC_ExtensionOwners(Root, Key, Make, Owned) {
	global _MMXC_Builder
	Build() => _MMWC_Build(Key)
	Unseen := 11
	for Owner in [_MR_DeclaredParentCallable, MenuRenderer_ConstructObservedMenu, _MR_GetManifestRoot,
		_MM_GetManifestRoot, _MR_ReasonedGroupSnapshot, _MR_ReasonedGroupCurrent, _MR_FrameNativeConstructorCurrent,
		_SC_ObserveExtensionMenu]
		_MMWS_Holds("without " . Owner.Name, _MMWS_Wrapped(Owner), Build, "rtrtA", Unseen--)
	_MMWS_Holds("without the template owner", _MMWS_Wrapped(MenuRenderer_TemplateRows), Build, "rA", 75)
	_MMWS_Holds("without the row admission", _MMWS_Wrapped(_MR_AppendTemplateRowsAdmitted), Build, "rA", 92)
}
Test("construction sweep: an extension menu is built by its own owners alone",
	() => _MMXC_With(_MMWC_ExtensionOwners))

_MMWC_Reader(Name) {
	Shipped := Func.Prototype.GetOwnPropDesc(Name)
	return [() => Func.Prototype.DefineProp(Name, {Get: _MMPP_Forward(Shipped.Get)}),
		() => Func.Prototype.DefineProp(Name, Shipped)]
}

_MMWC_Constructor() {
	Shipped := Menu.GetOwnPropDesc("Call"), Factory := Shipped.Call
	Current() {
		Answer := _MR_FrameNativeConstructorCurrent(Menu)
		return Answer == 1 ? Menu : Answer
	}
	_MMWS_Holds("factory replaced", [() => Menu.DefineProp("Call", {Call: _MMPP_Forward(Factory)}),
		() => Menu.DefineProp("Call", Shipped)], Current, "rA", 8)
	_MMWS_Holds("factory tagged", [() => Factory.DefineProp("Extra", {Value: 1}), () => Factory.DeleteProp("Extra")],
		Current, "rA", 6)
	for Name, Unseen in Map("Name", 2, "IsBuiltIn", 5) {
		_MMWS_Holds("reader " . Name, _MMWC_Reader(Name), Current, "rA", Unseen)
	}
}
Test("construction sweep: the native constructor is refused whenever one of its readers moves", _MMWC_Constructor)

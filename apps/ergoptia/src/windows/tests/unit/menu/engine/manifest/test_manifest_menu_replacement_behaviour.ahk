; tests/unit/menu/engine/manifest/test_manifest_menu_replacement_behaviour.ahk

; ==============================================================================
; MODULE: Declared Parent Replacement Behavior Tests
; DESCRIPTION:
; A declared submenu is swapped for a rebuilt one only while the destination,
; the declaration and the caption are those the replacement was admitted for,
; and only through the untouched native menu methods.
; ==============================================================================

#Requires AutoHotkey v2.0





_MMRP_With(Body) {
	Run(Root) {
		Item := Map("type", "group", "id", "g", "i18n", "k.title"), Root["m"] := [Item]
		Previous := Menu(), Previous.Add("old", (*) => 0)
		Target := Menu(), Target.Add("first", (*) => 0), Target.Add("Title", Previous)
		Next := Menu(), Next.Add("new", (*) => 0)
		Body(Root, Target, Previous, Next)
	}
	_MMFX_With(Map(), _MMFX_Strings(), Run)
}

_MMRP_Admit(Target, Previous, Key := "m", Id := "g") {
	Receiver := MenuRenderer_GroupReplacement(Target, Key, Id, Previous)
	return Receiver is Func || Receiver is Closure ? "admitted" : "refused " . Receiver
}

_MMRP_Admission(Root, Target, Previous, Next) {
	AssertEqual("admitted", _MMRP_Admit(Target, Previous))
	AssertEqual("refused 0", _MMRP_Admit("menu", Previous), "no destination menu")
	AssertEqual("refused 0", _MMRP_Admit(Target, "menu"), "no attached child")
	AssertEqual("refused 0", _MMRP_Admit(Target, Previous, "absent"), "an undeclared menu")
	Root[""] := Root["m"]
	AssertEqual("refused 0", _MMRP_Admit(Target, Previous, ""), "no menu name")
	AssertEqual("refused 0", _MMRP_Admit(Target, Previous, "m", "other"), "an undeclared parent")
	AssertEqual("refused 0", _MMRP_Admit(Target, Next), "a child that is not attached")
	Root["m"][1].Extra := 1
	AssertEqual("refused 0", _MMRP_Admit(Target, Previous), "a declaration that is not plain data")
	Root["m"][1].DeleteProp("Extra"), Root["m"][1]["disabled_when"] := ["ready"]
	AssertEqual("refused 0", _MMRP_Admit(Target, Previous), "a parent that reads disabled")
}
Test("parent replacement: only the attached child of a declared enabled parent is admitted",
	() => _MMRP_With(_MMRP_Admission))

_MMRP_Natives(Root, Target, Previous, Next) {
	for Native in [Target, Previous] {
		Handle := Native.Handle
		Native.DefineProp("Handle", {Get: ((H) => (*) => H)(Handle)})
		try AssertEqual("refused 0", _MMRP_Admit(Target, Previous), "a menu answering its own handle")
		finally Native.DeleteProp("Handle")
	}
	for Name in ["Add", "Enable", "Uncheck", "Check"] {
		Shipped := Menu.Prototype.GetOwnPropDesc(Name)
		Forward := ((Original) => (Self, Params*) => Original.Call(Self, Params*))(Shipped.Call)
		Menu.Prototype.DefineProp(Name, {Call: Forward})
		try AssertEqual("refused 0", _MMRP_Admit(Target, Previous), "a replaced native " . Name)
		finally Menu.Prototype.DefineProp(Name, Shipped)
		_MMXC_Rewrapped(Shipped.Call, ((N) => () => AssertEqual("refused 0", _MMRP_Admit(Target, Previous),
			"a rewrapped native " . N))(Name))
	}
	AssertEqual("admitted", _MMRP_Admit(Target, Previous), "the untouched methods admit again")
}
Test("parent replacement: a tampered native menu or method admits nothing", () => _MMRP_With(_MMRP_Natives))

_MMRP_Stale(Root, Target, Previous, Next) {
	global _I18nCache
	Publish := MenuRenderer_GroupReplacement(Target, "m", "g", Previous)
	Refused(Why) {
		AssertEqual(0, Publish.Call(Next), Why)
		AssertEqual(Previous.Handle, TrayMenuSubmenuHandle(Target.Handle, 1), Why)
		AssertEqual("first|Title/s|", _MMFX_Native(Target), Why)
	}
	Rows := Root["m"]
	_MM_Swap(Root.Clone())
	Refused("the manifest was reloaded")
	_MM_Swap(Root)
	Root["m"] := Rows.Clone()
	Refused("the menu was redeclared")
	Root.Delete("m")
	Refused("the menu is no longer declared")
	Root["m"] := Rows
	_I18nCache["k.title"] := "Renamed"
	Refused("the caption changed with the language")
	_I18nCache["k.title"] := "Title"
	Target.Rename("2&", "Moved")
	AssertEqual(0, Publish.Call(Next), "the slot shows another caption")
	Target.Rename("2&", "Title")
	Target.Add("copy", (*) => 0), Target.Rename("3&", "Title")
	AssertEqual(0, Publish.Call(Next), "two rows carry the caption")
	Target.Delete("3&")
	AssertEqual(0, Publish.Call(Previous))
	AssertEqual(0, Publish.Call(Target))
	AssertEqual("first|Title/s|", _MMFX_Native(Target))
	Target.Check("Title")
	AssertEqual(1, Publish.Call(Next))
	AssertEqual(Next.Handle, TrayMenuSubmenuHandle(Target.Handle, 1))
	AssertEqual("first|Title/s|", _MMFX_Native(Target))
}
Test("parent replacement: nothing is published once the source or the slot moved",
	() => _MMRP_With(_MMRP_Stale))

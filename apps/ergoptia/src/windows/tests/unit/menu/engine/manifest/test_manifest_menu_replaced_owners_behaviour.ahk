; tests/unit/menu/engine/manifest/test_manifest_menu_replaced_owners_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Replaced Owner Tests
; DESCRIPTION:
; A renderer owner that was given its own call is refused before it is asked
; anything, even when it would answer what its caller hopes for, and a source
; that moves at one precise step stops the work at that step. The sweeper is
; the withdrawal sweep file's.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

_MMLI_With(Body) {
	_MMFX_With(Map(), _MMFX_Strings(), Body)
}

; Runs Body while Owner answers Reply, and tells what Body gave and how often
; the replacement was asked.
_MMLI_Asked(Owner, Reply, Body) {
	Calls := {N: 0}
	Lie(*) {
		Calls.N += 1
		return Reply
	}
	try Answer := _MWT_Override(Owner, Lie, Body)
	catch as Failure
		return "thrown " . Failure.Message . ", asked " . Calls.N
	return _MMPP_Answer(Answer) . ", asked " . Calls.N
}

; Applies Change just before look number Nth taken of Subject itself.
_MMLI_OnLook(Subject, Nth, Change, Body) {
	Invoke := Func.Prototype.Call, Seen := {N: 0}
	Watch(Self, Params*) {
		if Params.Length && IsObject(Params[1]) && Params[1] == Subject && ++Seen.N == Nth
			Change()
		return Invoke.Call(Self, Params*)
	}
	Ports := [Object.Prototype.HasOwnProp, ObjGetBase]
	for Port in Ports
		Port.DefineProp("Call", {Call: Watch})
	try return Body()
	finally {
		for Port in Ports
			Port.DeleteProp("Call")
	}
}





; ====================================
; ====================================
; ======= 2/ Numbered Commands =======
; ====================================
; ====================================

_MMLI_Item() {
	return Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n")
}

_MMLI_Numbered(Root) {
	Item := _MMLI_Item(), Root["m"] := [Item], Read := () => "4"
	Commands := Map("c", (*) => 0), Getters := Map("n", Read)
	Cohort := _MR_NumberedCommandCohort(Item, "m", Commands, Getters)
	Target := Menu()
	Admit() => _MR_NumberedCommandCohort(Item, "m", Commands, Getters)
	Draw() => _MR_RenderCommand(Target, Item, "m", Commands, Getters)
	for Pair in [[_MR_GetManifestRoot, Root], [_MR_GetMenuDef, Root["m"]], [_MR_ReasonedGroupSnapshot, Map()], [_MR_Get, "c"],
		[_MR_NumberedCommandCurrent, true]]
		AssertEqual("refused 0, asked 0", _MMLI_Asked(Pair[1], Pair[2], Admit), "admission without " . Pair[1].Name)
	AssertEqual("refused 0, asked 0", _MMLI_Asked(_MR_NumberedCommandCohort, Cohort, Draw))
	AssertEqual(0, TrayMenuItemCount(Target))
	AssertEqual("thrown The numbered command owner was withdrawn before its state read., asked 0",
		_MMLI_Asked(_MR_NumberedCommandCurrent, true, () => _MR_ReadNumberedCommandState(Cohort, Read)))
	Lie() {
		_MR_NumberedCommandCurrent.DefineProp("Call", {Call: (*) => true})
		return "4"
	}
	Message := _MMPC_Message(() => _MR_ReadNumberedCommandState(Cohort, Lie))
	_MR_NumberedCommandCurrent.DeleteProp("Call")
	AssertEqual("The numbered command owner changed during its state read.", Message)
}
Test("replaced owners: a numbered command asks no replaced owner", () => _MMLI_With(_MMLI_Numbered))

; The currentness owner is replaced after the row was read, before it is drawn.
_MMLI_NumberedLate(Root) {
	Item := _MMLI_Item(), Item["disabled_when"] := ["ready"], Root["m"] := [Item], Target := Menu()
	Commands := Map("c", (*) => 0), Getters := Map("n", () => "4", "ready", () => 0)
	Note(*) => _MR_NumberedCommandCurrent.DefineProp("Call", {Call: (*) => true})
	Draw() => _MR_RenderCommand(Target, Item, "m", Commands, Getters)
	try AssertEqual("0", String(_MWT_Override(_MR_ReplayIdentity, (Self, Values*) => (Note(), "id"), Draw)))
	finally _MR_NumberedCommandCurrent.DeleteProp("Call")
	AssertEqual(0, TrayMenuItemCount(Target), "a row whose last check was replaced is not drawn")
	AssertEqual("1", String(Draw()))
	Target.Delete(), MenuDispatcher_PruneMenu(Target)
}
Test("replaced owners: the last check of a numbered command cannot be replaced",
	() => _MMLI_With(_MMLI_NumberedLate))

_MMLI_Greyed(Root) {
	global _MenuItemRefGreyedReasons
	Choice := _MMRD_ChoiceItem(), Choice["disabled_when"] := ["ready"]
	Command := Map("type", "command", "id", "d", "i18n", "k.a", "disabled_when", ["ready"])
	Root["m"] := [Choice, Command]
	Commands := Map("c", (*) => 0, "d", (*) => 0), Getters := Map("p", () => "a", "ready", () => 0)
	AssertEqual(1, MenuRenderer_ChoiceRow("m", "c", Commands, Getters)["disabled"])
	AssertEqual(1, MenuRenderer_CommandRow("m", "d", Commands, Getters)["disabled"])
	AssertEqual(0, _MenuItemRefGreyedReasons.Count, "a row grayed without a reason names none")
	Choice["disabled_reason_key"] := "k.why", Command["disabled_reason_key"] := "k.why"
	Live := Map("p", () => "a", "ready", () => 1)
	MenuRenderer_ChoiceRow("m", "c", Commands, Live), MenuRenderer_CommandRow("m", "d", Commands, Live)
	AssertEqual(0, _MenuItemRefGreyedReasons.Count, "a live row refuses with no reason")
	MenuRenderer_ChoiceRow("m", "c", Commands, Getters), MenuRenderer_CommandRow("m", "d", Commands, Getters)
	AssertEqual(2, _MenuItemRefGreyedReasons.Count)
	Command.Delete("disabled_reason_key")
	Command["disabled_reasons"] := [Map("when", "newer", "reason_key", "k.newer")]
	Text := _MMDG_Lines(() => AssertEqual(1, _MMFX_Field(MenuRenderer_CommandRow("m", "d", Commands, Getters), "disabled")))
	AssertEqual("", Text, "without a reason key no other reason is looked for")
	Nameless := Map("type", "command", "command", "d", "i18n", "k.a"), Answer := ""
	Text := _MMDG_Lines(() => Answer := _MR_CommandRowData(Nameless, "m", Commands, Getters))
	AssertEqual("0", String(Answer))
	AssertContains(Text, "Missing declaration or command for 'm.'")
}
Test("replaced owners: only a named reason is kept for a grayed row", () => _MMLI_With(_MMLI_Greyed))





; ===================================
; ===================================
; ======= 3/ Declared Parents =======
; ===================================
; ===================================

_MMLI_Receiver(Root) {
	Text := _MMDG_Lines(() => AssertEqual("refused 0, asked 0",
		_MMLI_Asked(MenuRenderer_GroupRow, Map(), () => MenuRenderer_GroupReceiver("absent", "g"))))
	AssertEqual("", Text, "a replaced parent owner is refused before the menu is looked up")
	Item := _MMPC_Counted(_MMPC_Policy()), Root["m"] := [Item], Child := Menu()
	Getters := Map("total", () => 2, "present", () => 1), Receive := MenuRenderer_GroupReceiver("m", "g")
	Draw() => Receive.Call(Child, Getters)
	AssertEqual("Title (2)", Draw()["label"])
	_MMWS_Holds("counted parent reloaded", _MMWS_Roots(Root)["reloaded"], Draw, "rA", 8)
	_MMWS_Holds("counted parent owner", _MMWS_Wrapped(MenuRenderer_GroupRow), Draw, "rA", 8)
}
Test("replaced owners: a counted parent is checked once more after its last reader", () => _MMLI_With(_MMLI_Receiver))

; A reader replaced while the title is translated stops the count before any read.
_MMLI_CountTitle(Root) {
	Item := _MMPC_Counted(_MMPC_Policy()), Asked := {N: 0}
	Total := () => (Asked.N += 1, 2), Present := () => (Asked.N += 1, 1), Invoke := Func.Prototype.Call
	Read(Change) {
		Getters := Map("total", Total, "present", Present), Asked.N := 0
		Translate(Self, Key) {
			Change(Getters)
			return Invoke.Call(Self, Key)
		}
		Answer := _MWT_Override(t, Translate, () => _MR_ReadTranslatedCountCaption(Item, Getters, &Caption))
		return String(Answer) . " asked " . Asked.N
	}
	AssertEqual("1 asked 2", Read((*) => 0))
	for Name in ["total", "present"]
		AssertEqual("0 asked 0", Read(((N) => (G) => G[N] := () => 1)(Name)), "another " . Name)
	for Owner in [Total, Present] {
		Taken := Owner
		try Answer := Read((*) => Taken.DefineProp("Call", {Call: (*) => 1}))
		finally Taken.DeleteProp("Call")
		AssertEqual("0 asked 0", Answer, "a rewrapped reader")
	}
}
Test("replaced owners: a count is not read once one of its readers was replaced", () => _MMLI_With(_MMLI_CountTitle))

_MMLI_Replacement(Root, Target, Previous, Next) {
	Item := Root["m"][1], Root[""] := [Item], Root[5] := [Item]
	Quiet(Key, Id, Why) {
		Answer := ""
		Text := _MMDG_Lines(() => Answer := MenuRenderer_GroupReplacement(Target, Key, Id, Previous))
		AssertEqual("0", String(Answer), Why)
		AssertEqual("", Text, "nothing is looked up for " . Why)
	}
	Quiet("", "g", "an empty menu name")
	Quiet(5, "g", "a menu name that is no text")
	Quiet("m", "", "an empty identity")
	Quiet("m", 5, "an identity that is no text")
	Quiet("absent", "", "neither name")
	Text := _MMDG_Lines(() => MenuRenderer_GroupReplacement(Target, "absent", "g", Previous))
	AssertFalse(InStr(Text, "declared parent"), "no parent is looked for in an undeclared menu: " . Text)
	Publish := MenuRenderer_GroupReplacement(Target, "m", "g", Previous)
	for Owner in [_MR_GetManifestRoot, TrayMenuHandleItemCount] {
		Calls := {N: 0}, Taken := Owner
		Lie := ((C) => (*) => (C.N += 1, 1))(Calls)
		try Answer := _MMLI_OnLook(Next, 1, _MMLI_Install.Bind(Taken, Lie), () => Publish.Call(Next))
		finally Taken.DeleteProp("Call")
		AssertEqual("0 asked 0", Answer . " asked " . Calls.N, "a replaced " . Taken.Name . " after the first check")
	}
	AssertEqual("1", String(Publish.Call(Next)))
}
_MMLI_Install(Owner, Lie) {
	Owner.DefineProp("Call", {Call: Lie})
}
Test("replaced owners: a replacement looks nothing up for a malformed name and asks no replaced owner",
	() => _MMRP_With(_MMLI_Replacement))





; ====================================
; ====================================
; ======= 4/ Extension Sources =======
; ====================================
; ====================================

_MMLI_Extension(Root, Key, Make, Owned) {
	Made() => Make() == "made" ? Root : 0
	for Owner in [_MR_DeclaredParentCallable, MenuRenderer_TemplateRows, _MR_AppendTemplateRowsAdmitted,
		_MR_GetManifestRoot, _MR_ReasonedGroupSnapshot, _MR_ReasonedGroupCurrent, _MR_FrameNativeConstructorCurrent, _SC_ObserveExtensionMenu]
		AssertEqual("refused 0, asked 0", _MMLI_Asked(Owner, [Map("label", "x")], Made), "without " . Owner.Name)
	Recipe := Root[Key]
	try Answer := _MMLI_OnLook(Recipe, 2, () => _MMXC_Wrap(_MR_GetManifestRoot), Make)
	finally _MR_GetManifestRoot.DeleteProp("Call")
	AssertEqual("refused 0", Answer, "an owner replaced while the recipe is captured refuses, and throws nothing")
	AssertEqual(0, Owned.Length)
}
Test("replaced owners: an extension menu asks no replaced owner", () => _MMXC_With(_MMLI_Extension))

; Runs Change when the caption KeyRead is translated during one construction.
_MMLI_During(KeyRead, Change, Make) {
	Invoke := Func.Prototype.Call, Done := {N: 0}
	Translate(Self, Key) {
		if Key == KeyRead && !Done.N++
			Change()
		return Invoke.Call(Self, Key)
	}
	Answer := ""
	Text := _MMDG_Lines(() => Answer := _MWT_Override(t, Translate, Make))
	return Answer . (Text == "" ? "" : " with " . Text)
}

_MMLI_Markers(Root, Key, Make, Owned) {
	EmptyKey := "shortcut_extension_empty_frame", Empty := Root[EmptyKey]
	AssertEqual("made", Make())
	Root[EmptyKey] := [Map("type", "label", "id", "x", "i18n", "common.error_title", "platforms", ["hs"])]
	AssertEqual("refused 0", Make(), "no marker to show for a missing builder")
	Root[EmptyKey] := Empty
	ErrorKey := "shortcut_extension_error_frame", Failed := Root[ErrorKey]
	Root[ErrorKey] := [Map("type", "label", "id", "x", "i18n", "mmli.number")]
	AssertEqual("refused 0", _MWT_Override(t, (Self, Key) => Key == "mmli.number" ? 5 : Key, Make),
		"a failure marker that is no text")
	Root[ErrorKey] := Failed
	AssertEqual("refused 0", _MMLI_During("common.error_prefix",
		() => (Root.Delete(EmptyKey), Root.Extra := 1), Make), "nothing more is read once the source moved")
	Root[EmptyKey] := Empty, Root.DeleteProp("Extra")
	Admission := _MR_AppendTemplateRowsAdmitted, Rows := MenuRenderer_TemplateRows
	try AssertEqual("refused 0", _MMLI_During("menu.extensions.empty",
		() => Admission.DefineProp("Call", {Call: (*) => true}), Make), "a replaced admission")
	finally Admission.DeleteProp("Call")
	try AssertEqual("refused 0", _MMLI_During("menu.extensions.empty",
		() => Rows.DefineProp("Call", {Call: (*) => []}), Make), "a replaced template owner")
	finally Rows.DeleteProp("Call")
	Asked := {N: 0}
	try AssertEqual("refused 0", _MMLI_During("common.error_prefix",
		() => Rows.DefineProp("Call", {Call: (*) => (Asked.N += 1, [Map("label", "x")])}), Make))
	finally Rows.DeleteProp("Call")
	AssertEqual(0, Asked.N, "a template owner replaced after the first marker is not asked for the second")
	Shipped := Menu.GetOwnPropDesc("Call")
	Menu.DefineProp("Call", {Call: _MMPP_Forward(Shipped.Call)})
	try AssertEqual("refused 0", Make(), "a replaced native constructor makes no menu")
	finally Menu.DefineProp("Call", Shipped)
	AssertEqual(1, Owned.Length, "no refusal allocated a menu")
	AssertEqual("made", Make())
}
Test("replaced owners: a source moved while the markers are read allocates nothing",
	() => _MMXC_With(_MMLI_Markers))





; =====================================
; =====================================
; ======= 5/ Native Constructor =======
; =====================================
; =====================================

class MMLIFunc extends Func {
}

_MMLI_Constructor() {
	Current() => _MMPC_Message(() => AssertEqual("0", String(_MR_FrameNativeConstructorCurrent(Menu))))
	Shipped := Menu.GetOwnPropDesc("Call"), Factory := Shipped.Call, Prototype := Func.Prototype
	Menu.DefineProp("Call", {Call: Factory, Set: (*) => 0})
	try Extended := Current()
	finally Menu.DeleteProp("Call"), Menu.DefineProp("Call", Shipped)
	Menu.DeleteProp("Call")
	try Removed := Current()
	finally Menu.DefineProp("Call", Shipped)
	AssertEqual("no refusal", Extended, "a factory that gained a setter")
	AssertEqual("no refusal", Removed, "a class without its factory")
	Other := MMLIFunc.Prototype
	ObjSetBase(Factory, Other)
	try Rebased := Current()
	finally ObjSetBase(Factory, Prototype)
	AssertEqual("no refusal", Rebased, "a factory of another class")
	for Name in ["Name", "IsBuiltIn"] {
		Reader := Prototype.GetOwnPropDesc(Name)
		ObjSetBase(Reader.Get, Other)
		try Rebased := Current()
		finally ObjSetBase(Reader.Get, Prototype)
		Prototype.DeleteProp(Name)
		try Removed := Current()
		finally Prototype.DefineProp(Name, Reader)
		AssertEqual("no refusal", Rebased, "a reader of another class")
		AssertEqual("no refusal", Removed, "a function class without its " . Name)
	}
	AssertEqual("1", String(_MR_FrameNativeConstructorCurrent(Menu)), "the restored natives are trusted again")
}
Test("replaced owners: the native constructor is refused, never thrown at, once it moved", _MMLI_Constructor)

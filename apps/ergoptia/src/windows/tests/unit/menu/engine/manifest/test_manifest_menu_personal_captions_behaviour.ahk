; tests/unit/menu/engine/manifest/test_manifest_menu_personal_captions_behaviour.ahk

; ==============================================================================
; MODULE: Personal File And Folder Caption Guard Tests
; DESCRIPTION:
; A personal file or folder parent is captioned only from the plain declaration
; and the untouched owners its receipt was taken with; any change since refuses
; the row.
; ==============================================================================

#Requires AutoHotkey v2.0





_MMPP_With(Body) {
	Run(Root) {
		Root["hotstring_personal_file_caption"] := Map("format", "%s (%s)")
		Root["hotstring_personal_folder_caption"] := Map("positive_format", "%s [%s]", "nonpositive_format", "%s")
		Body(Root, _MMOG_Ledger(Root))
	}
	_MMFX_With(Map(), _MMFX_Strings(), Run)
}

_MMPP_Answer(Value) {
	return Value is Map ? "admitted" : "refused " . Value
}





; ============================================
; ============================================
; ======= 1/ Declarations And Owners =========
; ============================================
; ============================================

_MMPP_Policies(Root, Child) {
	File := Root["hotstring_personal_file_caption"], Folder := Root["hotstring_personal_folder_caption"]
	Both(Why) {
		AssertEqual("refused 0", _MMPP_Answer(MenuRenderer_PersonalFileCaptionPolicy()), Why)
		AssertEqual("refused 0", _MMPP_Answer(MenuRenderer_PersonalFolderCaptionPolicy()), Why)
	}
	AssertEqual("admitted", _MMPP_Answer(MenuRenderer_PersonalFileCaptionPolicy()))
	AssertEqual("admitted", _MMPP_Answer(MenuRenderer_PersonalFolderCaptionPolicy()))
	for Owner in [_MR_DeclaredParentCallable, MenuRenderer_PersonalFileParentRow,
		MenuRenderer_PersonalFolderParentRow]
		_MMXC_Rewrapped(Owner, ((O) => () => AssertEqual("refused 0", _MMPP_Answer(O == "MenuRenderer_PersonalFolderParentRow"
			? MenuRenderer_PersonalFolderCaptionPolicy() : MenuRenderer_PersonalFileCaptionPolicy()), O))(Owner.Name))
	for Owner in [_MR_CaptionValues, _MR_GetManifestRoot, _MM_GetManifestRoot, _MR_ReasonedGroupCurrent,
		_MR_ReasonedGroupSnapshot, _MR_PlainUnicodeCaption]
		_MMXC_Rewrapped(Owner, () => Both("a rewrapped owner"))
	_MM_Swap(_MMXC_Derived(Root))
	Both("a root of another class")
	_MM_Swap(Root)
	Kept := Map("format", File, "folder", Folder)
	Root.Delete("hotstring_personal_file_caption"), Root.Delete("hotstring_personal_folder_caption")
	Both("no declaration")
	Refused(Key, Policy, Why) {
		Root[Key] := Policy
		Answer := Key == "hotstring_personal_file_caption" ? MenuRenderer_PersonalFileCaptionPolicy()
			: MenuRenderer_PersonalFolderCaptionPolicy()
		AssertEqual("refused 0", _MMPP_Answer(Answer), Why)
	}
	Tagged := File.Clone(), Tagged.Extra := 1
	for Policy in [Tagged, _MMXC_Derived(File), Map("format", "%s (%s)", "extra", "x"), Map("other", "%s (%s)"),
		Map("format", 5), Map("format", "%s`t%s"), Map("format", "%s"), "format"]
		Refused("hotstring_personal_file_caption", Policy, "a malformed file caption")
	Tagged := Folder.Clone(), Tagged.Extra := 1
	for Policy in [Tagged, Map("positive_format", "%s [%s]"), Map("positive_format", "%s [%s]", "other", "%s"),
		Map("other", "%s [%s]", "nonpositive_format", "%s"), Map("positive_format", 5, "nonpositive_format", "%s"),
		Map("positive_format", "%s`t%s", "nonpositive_format", "%s"), Map("positive_format", "%s [%s]", "nonpositive_format", 5),
		Map("positive_format", "%s [%s]", "nonpositive_format", "%s`t"), Map("positive_format", "%s", "nonpositive_format", "%s"),
		Map("positive_format", "%s [%s]", "nonpositive_format", "%s %s"), "format"]
		Refused("hotstring_personal_folder_caption", Policy, "a malformed folder caption")
}
Test("personal captions: a receipt needs a plain declaration and untouched owners",
	() => _MMPP_With(_MMPP_Policies))





; ================================
; ================================
; ======= 2/ Drawn Parents =======
; ================================
; ================================

; Draws both parents from fresh receipts, after Change has been applied.
_MMPP_AfterReceipt(Root, Child, Change, Undo, Why) {
	File := MenuRenderer_PersonalFileCaptionPolicy(), Folder := MenuRenderer_PersonalFolderCaptionPolicy()
	Change(File, Folder)
	try {
		AssertEqual("refused 0", _MMPP_Answer(MenuRenderer_PersonalFileParentRow(File, "a", "2", Child)), Why)
		AssertEqual("refused 0", _MMPP_Answer(MenuRenderer_PersonalFolderParentRow(Folder, 1, "d", "3", Child)), Why)
	} finally Undo()
}

_MMPP_Parents(Root, Child) {
	File := Root["hotstring_personal_file_caption"], Folder := Root["hotstring_personal_folder_caption"]
	Nothing := (*) => 0
	AssertEqual("admitted", _MMPP_Answer(MenuRenderer_PersonalFileParentRow(
		MenuRenderer_PersonalFileCaptionPolicy(), "a", "2", Child)))
	_MMPP_AfterReceipt(Root, Child,
		(*) => (Root["hotstring_personal_file_caption"] := File.Clone(), Root["hotstring_personal_folder_caption"] := Folder.Clone()),
		() => (Root["hotstring_personal_file_caption"] := File, Root["hotstring_personal_folder_caption"] := Folder),
		"a declaration replaced since the receipt")
	_MMPP_AfterReceipt(Root, Child,
		(*) => (File["format"] := "%s - %s", Folder["nonpositive_format"] := "%s."),
		() => (File["format"] := "%s (%s)", Folder["nonpositive_format"] := "%s"),
		"a format changed since the receipt")
	_MMPP_AfterReceipt(Root, Child, (*) => _MM_Swap(Root.Clone()), () => _MM_Swap(Root), "a reloaded root")
	_MMPP_AfterReceipt(Root, Child, (*) => Root.Extra := 1, () => Root.DeleteProp("Extra"), "a tagged root")
	_MMPP_AfterReceipt(Root, Child, (*) => Root.Base := MMXCMap.Prototype, () => Root.Base := Map.Prototype,
		"a root that changed its class")
	_MMPP_AfterReceipt(Root, Child, (F, D) => (F.Extra := 1, D.Extra := 1), Nothing, "a tagged receipt")
	_MMPP_AfterReceipt(Root, Child, (F, D) => (F.Base := MMXCMap.Prototype, D.Base := MMXCMap.Prototype), Nothing,
		"a receipt that changed its class")
	Guard := _MR_DeclaredParentCallable
	_MMPP_AfterReceipt(Root, Child,
		(*) => Guard.DefineProp("Call", {Call: ((Invoke) => (Self, Params*) => Invoke.Call(Self, Params*))(Func.Prototype.Call)}),
		() => Guard.DeleteProp("Call"), "a guard rewrapped since the receipt")
}
Test("personal captions: nothing is drawn from a receipt whose source moved",
	() => _MMPP_With(_MMPP_Parents))





; =====================================
; =====================================
; ======= 3/ Native Constructor =======
; =====================================
; =====================================

_MMPP_Forward(Original) {
	return (Self, Params*) => Original.Call(Self, Params*)
}

; Asserts the constructor is refused while one native descriptor is replaced.
_MMPP_Replaced(Owner, Name, Descriptor, Why) {
	Shipped := Owner.GetOwnPropDesc(Name)
	Answer := "unread"
	Owner.DefineProp(Name, Descriptor)
	try Answer := _MR_FrameNativeConstructorCurrent(Menu)
	finally Owner.DefineProp(Name, Shipped)
	AssertEqual(0, Answer, Why)
}

_MMPP_Constructor() {
	Factory := Menu.GetOwnPropDesc("Call").Call
	_MMPP_Replaced(Menu, "Call", {Call: _MMPP_Forward(Factory)}, "a replaced factory")
	for Name in ["Name", "IsBuiltIn"] {
		Getter := Func.Prototype.GetOwnPropDesc(Name).Get
		_MMPP_Replaced(Func.Prototype, Name, {Get: _MMPP_Forward(Getter)}, "a replaced reader of " . Name)
		Answer := "unread"
		Getter.DefineProp("Extra", {Value: 1})
		try Answer := _MR_FrameNativeConstructorCurrent(Menu)
		finally Getter.DeleteProp("Extra")
		AssertEqual(0, Answer, "a tagged reader of " . Name)
		Func.Prototype.DefineProp(Name, {Set: (*) => 0})
		try Answer := _MR_FrameNativeConstructorCurrent(Menu)
		finally {
			Func.Prototype.DeleteProp(Name)
			Func.Prototype.DefineProp(Name, {Get: Getter})
		}
		AssertEqual(0, Answer, "a reader of " . Name . " that gained a setter")
	}
	AssertEqual(1, _MR_FrameNativeConstructorCurrent(Menu), "the restored natives are trusted again")
}
Test("personal captions: the native constructor is refused once a native reader moved", _MMPP_Constructor)

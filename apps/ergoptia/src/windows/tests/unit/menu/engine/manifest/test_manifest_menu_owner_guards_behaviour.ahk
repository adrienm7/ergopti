; tests/unit/menu/engine/manifest/test_manifest_menu_owner_guards_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Owner Guard Behavior Tests
; DESCRIPTION:
; The renderer serves a declared parent, a personal file row, a template child
; or an extension menu only from the declaration and the owners it admitted:
; what each refuses when one of them was replaced or malformed. The menu
; fixture is the row data file's.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Declared Parents =======
; ===================================
; ===================================

_MMOG_Receiver(Root) {
	Item := Map("type", "group", "id", "g", "i18n", "k.title"), Root["m"] := [Item]
	Child := Menu()
	MenuRenderer_GroupRow.DefineProp("Call", {Call: (*) => false})
	try AssertFalse(MenuRenderer_GroupReceiver("m", "g"), "no receiver over a replaced parent owner")
	finally MenuRenderer_GroupRow.DeleteProp("Call")
	Item.Extra := 1
	AssertFalse(MenuRenderer_GroupReceiver("m", "g"), "no receiver over a row that is not plain data")
	Item.DeleteProp("Extra")
	Receive := MenuRenderer_GroupReceiver("m", "g")
	Getters := Map(), Getters.Extra := 1
	AssertFalse(Receive.Call(Child, Getters), "state ports must be plain")
	Taken := () => 1, Taken.DefineProp("Call", {Call: (*) => 1})
	AssertFalse(Receive.Call(Child, Map("on", Taken)), "a reader whose call was replaced")
	AssertTrue(Receive.Call(Child, Map()) is Map)
}
Test("manifest guards: a captured parent needs its owner and plain data",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMOG_Receiver))

_MMOG_Replacement(Root) {
	Item := Map("type", "group", "id", "g", "i18n", "k.title"), Root["m"] := [Item]
	Previous := Menu(), Previous.Add("old", (*) => 0)
	Target := Menu(), Target.Add("first", (*) => 0), Target.Add("Title", Previous)
	Admit() => HasMethod(MenuRenderer_GroupReplacement(Target, "m", "g", Previous), "Call") ? 1 : 0
	AssertEqual(1, Admit())
	Item["disabled_when"] := ["ready"]
	AssertEqual(0, Admit(), "a parent that reads disabled is not replaced")
	Item.Delete("disabled_when"), Item.Extra := 1
	AssertEqual(0, Admit(), "a row that is not plain data")
	Item.DeleteProp("Extra")
	for Name in ["Add", "Check", "Handle"] {
		Target.DefineProp(Name, {Value: 1})
		try AssertEqual(0, Admit(), "a destination hiding its own " . Name)
		finally Target.DeleteProp(Name)
	}
	_MR_RenderRows.DefineProp("Call", {Call: (*) => 0})
	try AssertEqual(0, Admit(), "a replaced renderer owner")
	finally _MR_RenderRows.DeleteProp("Call")
	Publish := MenuRenderer_GroupReplacement(Target, "m", "g", Previous)
	AssertFalse(Publish.Call(Previous), "the previous child is no replacement")
	AssertFalse(Publish.Call(Target))
	AssertFalse(Publish.Call("menu"))
	Next := Menu(), Next.Add("new", (*) => 0)
	AssertTrue(Publish.Call(Next))
	AssertEqual("first|Title/s|", _MMFX_Native(Target))
	AssertEqual(Next.Handle, TrayMenuSubmenuHandle(Target.Handle, 1))
}
Test("manifest guards: a parent is replaced only in the destination that was admitted",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMOG_Replacement))





; ==================================
; ==================================
; ======= 2/ Template Childs =======
; ==================================
; ==================================

_MMOG_Fill(Root) {
	Root["twins"] := [Map("type", "label", "id", "a", "i18n", "k.a"), Map("type", "label", "id", "b", "i18n", "k.a")]
	Root["one"] := [Map("type", "label", "id", "a", "i18n", "k.a")]
	Ledger := [], Child := MenuRenderer_TemplateChild(Ledger)
	Fill(Name) => MenuRenderer_FillTemplateChild(Child, Name, Map(), Map(), Map(), &Admitted)
	Ledger[1].Add("foreign", (*) => 0)
	AssertEqual(0, Fill("one"), "a child that already holds a row")
	Ledger[1].Delete()
	Added := "unset"
	Text := _MMDG_Lines(() => Added := Fill("twins"))
	AssertEqual(0, Added, "two rows AHK merges into one item")
	AssertContains(Text, "Template child 'twins' drew a different native row count")
	AssertFalse(_MR_TemplateChildMenu(Child))
	Ledger[1].Delete()
	AssertEqual(0, Fill("one"), "one fill per reservation, even a refused one")
	AssertEqual(0, TrayMenuItemCount(Ledger[1]))
	Other := MenuRenderer_TemplateChild(Ledger)
	Owned := Map(), Owned.Extra := 1
	Text := _MMDG_Lines(() => Added := MenuRenderer_FillTemplateChild(Other, "one", Map(), Map(), Owned))
	AssertEqual(1, Added)
	AssertEqual(0, MenuRenderer_FillTemplateChild(Other, "one", Map(), Map(), Map()), "a filled child")
	AssertEqual(1, TrayMenuItemCount(Ledger[2]))
	Third := MenuRenderer_TemplateChild(Ledger)
	Root["raw"] := [Map("type", "list", "id", "rows")]
	Text := _MMDG_Lines(() => Added := MenuRenderer_FillTemplateChild(Third, "raw", Map(), Map(),
		Map("rows", () => [{}])))
	AssertEqual(0, Added)
}
Test("manifest guards: a template child is filled once, with exactly its rows",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMOG_Fill))

_MMOG_Ticks(Root) {
	Root["m"] := [Map("type", "check", "id", "c", "i18n", "k.title", "checked_when", ["on"]),
		Map("type", "check", "id", "d", "i18n", "k.a", "checked_when", ["off"])]
	Ledger := [], Child := MenuRenderer_TemplateChild(Ledger), Parent := Menu(), Commits := {N: 0}
	try {
		AssertEqual(2, MenuRenderer_FillTemplateChild(Child, "m", Map("c", (*) => 0, "d", (*) => 0),
			Map("on", () => 0, "off", () => 1), Map()))
		Parent.Add("Parent", Ledger[1])
		Row := Map("label", "Parent", "submenu", Ledger[1])
		Commit := () => Commits.N += 1
		Repaint(Checked) => MenuRenderer_RepaintTemplateChild(Child, Parent, Row, Row, Checked, Commit)
		AssertFalse(Repaint("Unknown"), "a label that is no drawn check row")
		AssertEqual(0, Commits.N)
		AssertTrue(Repaint("Title"), "the first row can be ticked")
		AssertEqual("Title/c|Aye|", _MMFX_Native(Ledger[1]))
		AssertTrue(Repaint(""))
		AssertEqual("Title|Aye|", _MMFX_Native(Ledger[1]), "no label unchecks every check row")
		AssertEqual(2, Commits.N)
	} finally {
		Parent.Delete()
		MenuDispatcher_PruneMenu(Ledger[1])
	}
}
Test("manifest guards: a repaint ticks only a check row the child drew",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMOG_Ticks))





; =============================================
; =============================================
; ======= 3/ Personal File And Folder =========
; =============================================
; =============================================

_MMOG_Ledger(Root) {
	Root["one"] := [Map("type", "label", "id", "a", "i18n", "k.a")]
	Ledger := [], Child := MenuRenderer_TemplateChild(Ledger)
	MenuRenderer_FillTemplateChild(Child, "one", Map(), Map(), Map())
	return Child
}

_MMOG_Policies(Root) {
	File := Map("format", "%s (%s)"), Folder := Map("positive_format", "%s [%s]", "nonpositive_format", "%s")
	Root["hotstring_personal_file_caption"] := File, Root["hotstring_personal_folder_caption"] := Folder
	for Owner in [MenuRenderer_PersonalFileParentRow, _MR_PlainUnicodeCaption] {
		Owner.DefineProp("Call", {Call: (*) => true})
		try AssertFalse(MenuRenderer_PersonalFileCaptionPolicy(), "a replaced owner admits no receipt")
		finally Owner.DeleteProp("Call")
	}
	Root.Extra := 1
	AssertFalse(MenuRenderer_PersonalFileCaptionPolicy(), "a root that is not plain data")
	AssertFalse(MenuRenderer_PersonalFolderCaptionPolicy())
	Root.DeleteProp("Extra")
	for Format in ["%s`n%s", "%s", 5] {
		File["format"] := Format
		AssertFalse(MenuRenderer_PersonalFileCaptionPolicy(), "no file format " . Format)
	}
	for Field, Format in Map("positive_format", "%s`n%s", "nonpositive_format", "%s`n") {
		Saved := Folder[Field], Folder[Field] := Format
		AssertFalse(MenuRenderer_PersonalFolderCaptionPolicy(), "a control character in " . Field)
		Folder[Field] := 5
		AssertFalse(MenuRenderer_PersonalFolderCaptionPolicy())
		Folder[Field] := Saved
	}
	AssertTrue(MenuRenderer_PersonalFolderCaptionPolicy() is Map)
}
Test("manifest guards: a personal caption policy is finite, plain and originally owned",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMOG_Policies))

_MMOG_ParentRows(Root) {
	Root["hotstring_personal_file_caption"] := Map("format", "%s (%s)")
	Root["hotstring_personal_folder_caption"] := Map("positive_format", "%s [%s]", "nonpositive_format", "%s")
	Child := _MMOG_Ledger(Root)
	File := MenuRenderer_PersonalFileCaptionPolicy(), Folder := MenuRenderer_PersonalFolderCaptionPolicy()
	AssertEqual("a (2)", MenuRenderer_PersonalFileParentRow(File, "a", "2", Child)["label"])
	AssertEqual("d [3]", MenuRenderer_PersonalFolderParentRow(Folder, 1, "d", "3", Child)["label"])
	AssertEqual("d", MenuRenderer_PersonalFolderParentRow(Folder, 0, "d", "", Child)["label"],
		"an empty folder shows its name alone")
	for Bad in [[2, "d", "3"], ["1", "d", "3"], [1, 5, "3"], [1, "d", 3]]
		AssertFalse(MenuRenderer_PersonalFolderParentRow(Folder, Bad[1], Bad[2], Bad[3], Child))
	AssertFalse(MenuRenderer_PersonalFileParentRow(File, 5, "2", Child))
	AssertFalse(MenuRenderer_PersonalFileParentRow(File, "a", 2, Child))
	for Receipt in [File.Clone(), Folder.Clone()] {
		Row(R) => R.Has("policy") && R["policy"].Count == 1
			? MenuRenderer_PersonalFileParentRow(R, "a", "2", Child)
			: MenuRenderer_PersonalFolderParentRow(R, 1, "d", "3", Child)
		AssertTrue(Row(Receipt) is Map)
		Extra := Receipt.Clone(), Extra["more"] := 1
		AssertFalse(Row(Extra), "a receipt of another size")
		Short := Receipt.Clone(), Short.Delete("loader"), Short["more"] := 1
		AssertFalse(Row(Short), "a receipt missing a port")
		for Port in ["guard", "parent", "formatter", "root_reader", "loader", "current"] {
			Foreign := Receipt.Clone(), Foreign[Port] := (*) => true
			AssertFalse(Row(Foreign), "a foreign " . Port)
		}
		Other := Receipt.Clone(), Other["root"] := Map()
		AssertFalse(Row(Other), "a receipt of another root")
		Root.Extra := 1
		AssertFalse(Row(Receipt), "a root that gained a property")
		Root.DeleteProp("Extra")
	}
}
Test("manifest guards: a personal parent row is served only from its own receipt",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMOG_ParentRows))





; ===================================
; ===================================
; ======= 4/ Extension Menus ========
; ===================================
; ===================================

BuildExtMenu_mmog_extension(Target, *) {
	global _MMOG_ExtensionCalls
	_MMOG_ExtensionCalls.Call(Target)
}

_MMOG_Construct() {
	global _MMOG_ExtensionCalls
	Root := _MR_GetManifestRoot(), Key := "shortcut_extension_construction_ahk", Recipe := Root[Key]
	Frame := Root["shortcut_extension_error_frame"], Result := Root["shortcut_extension_result_frame"]
	Built := {N: 0}
	_MMOG_ExtensionCalls := (Target) => (Built.N += 1, Target.Add("real", (*) => 0))
	Owned := []
	Make(Recipe_ := unset, Observer := unset) => MenuRenderer_ConstructObservedMenu(Key, "mmog-extension", "Name",
		IsSet(Observer) ? Observer : _SC_ObserveExtensionMenu, Owned)
	try {
		Made := Make()
		AssertTrue(Made is Menu)
		AssertEqual(1, TrayMenuItemCount(Made))
		AssertEqual(1, Owned.Length, "the made menu joins the caller's ledger")
		AssertFalse(MenuRenderer_ConstructObservedMenu("other", "mmog-extension", "Name", _SC_ObserveExtensionMenu, Owned))
		AssertFalse(Make(, (*) => "populated"), "only the genuine observer builds")
		AssertFalse(MenuRenderer_ConstructObservedMenu(Key, "mmog-extension", "Name", _SC_ObserveExtensionMenu, "ledger"))
		Program := Recipe["program"]
		for Order in [[2, 1, 3, 4], [1, 3, 2, 4], [1, 2, 4, 3]] {
			Changed := Recipe.Clone(), Changed["program"] := [Program[Order[1]], Program[Order[2]],
				Program[Order[3]], Program[Order[4]]]
			Root[Key] := Changed
			AssertFalse(Make(), "a construction out of order builds nothing")
		}
		Root[Key] := Recipe
		Root["shortcut_extension_error_frame"] := [Frame[1].Clone()]
		Root["shortcut_extension_error_frame"][1]["platforms"] := ["hs"]
		AssertFalse(Make(), "no marker to show for a failure")
		Root["shortcut_extension_error_frame"] := Frame
		Root["shortcut_extension_result_frame"] := [Map("type", "label", "id", "x", "i18n", "common.error_title")]
		AssertFalse(Make(), "a populated menu takes no marker row")
		Root["shortcut_extension_result_frame"] := Result
		AssertEqual(1, Owned.Length, "nothing was allocated by a refusal")
		AssertEqual(1, Built.N)
		Caught := ""
		_MMOG_ExtensionCalls := (*) => MenuRenderer_AppendTemplate.DefineProp("Call", {Call: (*) => 0})
		try Make()
		catch as Failure
			Caught := Failure.Message
		finally MenuRenderer_AppendTemplate.DeleteProp("Call")
		AssertEqual("Shortcut extension result placement owner was withdrawn", Caught)
	} finally {
		Root[Key] := Recipe, Root["shortcut_extension_error_frame"] := Frame
		Root["shortcut_extension_result_frame"] := Result
		for Native in Owned {
			Native.Delete()
			MenuDispatcher_PruneMenu(Native)
		}
	}
}
Test("manifest guards: an extension menu is built by its genuine observer in declared order", _MMOG_Construct)

_MMOG_Constructor() {
	AssertTrue(_MR_FrameNativeConstructorCurrent(Menu))
	for Other in [MenuBar, Gui, Map, "Menu"]
		AssertFalse(_MR_FrameNativeConstructorCurrent(Other), "only the native Menu class")
	Factory := Object.Prototype.GetOwnPropDesc.Call(Menu, "Call").Call
	Factory.DefineProp("Extra", {Value: 1})
	try AssertFalse(_MR_FrameNativeConstructorCurrent(Menu), "a factory that gained a property")
	finally Factory.DeleteProp("Extra")
	AssertTrue(_MR_FrameNativeConstructorCurrent(Menu))
}
Test("manifest guards: only the untouched native Menu constructor is trusted", _MMOG_Constructor)

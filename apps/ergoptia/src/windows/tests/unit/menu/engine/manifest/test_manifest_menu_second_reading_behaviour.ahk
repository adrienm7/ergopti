; tests/unit/menu/engine/manifest/test_manifest_menu_second_reading_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Second Reading Tests
; DESCRIPTION:
; Inputs a second reader found for renderer checks that looked redundant: odd
; field names and record classes, a menu read by its own handlers while it is
; built, and a source that disappears between two of its checks.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ While Building =======
; =================================
; =================================

_MMSD_With(Body) {
	_MMFX_With(Map(), _MMFX_Strings(), Body)
}

; Answers how many native rows an action handler found already drawn.
_MMSD_Found(Root, Before) {
	Found := "unread"
	Handler(Target, *) {
		Found := TrayMenuItemCount(Target)
		Target.Add("acted", (*) => 0)
	}
	Root["m"] := [Before*], Root["m"].Push(Map("type", "action", "id", "a"))
	MenuRenderer_Build("m", "Cat", Map("a", Handler))
	return Found
}

_MMSD_Building(Root) {
	Hidden := Map("type", "command", "id", "x", "i18n", "k.b", "platforms", ["hs"], "unavailable", "grey",
		"reason_key", "k.why")
	AssertEqual(0, _MMSD_Found(Root, [Map("type", "---")]), "no line is drawn before the first row")
	AssertEqual(1, _MMSD_Found(Root, [Map("type", "---"), Hidden]), "nor before a grayed stand-in")
	AssertEqual(0, _MMSD_Found(Root, [Map("type", "---", "id", Map())]), "an odd identity is not read outside a probe")
	Numbered := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n")
	Root["m"] := [Numbered]
	Text := _MMDG_Lines(() => MenuRenderer_Build("m", "Cat", Map(), , , , Map("n", () => "4")))
	AssertContains(Text, "Missing declaration or command for 'm.c'", "omitted commands are an empty record")
}
Test("second reading: a menu holds no early line while its rows are built", () => _MMSD_With(_MMSD_Building))

_MMSD_Rows(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.value", "caption_getters", ["a"]), Root["m"] := [Item]
	Commands := Map("c", (*) => 0)
	Root["m"] := [Map("type", "command", "id", "blank", "i18n", "k.only", "caption_getters", ["a"])]
	Text := _MMDG_Lines(() => _MWT_Override(t, (Self, Key) => Key == "k.only" ? "%s" : Key,
		() => MenuRenderer_Build("m", "Cat", Map(), , , Map("blank", (*) => 0), Map("a", () => ""))))
	AssertContains(Text, "List 'blank' produced a row with no label")
	Asked := {N: 0}
	Item["caption_getters"] := ["a", "b"], Item["i18n"] := "k.pair"
	Getters := Map("a", () => 5, "b", () => (Asked.N += 1, "x"))
	AssertEqual("0", String(_MR_ReadCaptionValues(Item, Getters, &Caption)))
	AssertEqual(0, Asked.N, "no reader is asked after one that answered no text")
	Lost := Map("type", "command", "id", "c", "i18n", "k.untranslated", "disabled_when", ["ready"],
		"disabled_reason_key", "k.why", "disabled_reasons", []), Root["m"] := [Lost]
	Text := _MMDG_Lines(() => _MR_CommandRowData(Lost, "m", Commands, Map("ready", () => 0)))
	AssertContains(Text, "Invalid disabled reasons on 'm.c'")
	AssertFalse(InStr(Text, "No translation"), "a refused row is not translated")
}
Test("second reading: a refused row reads and translates nothing more", () => _MMSD_With(_MMSD_Rows))

; An ordinary word is an ordinary identity, title or reason, whatever it is.
_MMSD_Words(Root) {
	global _I18nCache
	Word := "mutated", _I18nCache["k.word"] := Word
	Label := Map("type", "label", "id", Word, "i18n", "k.value", "caption_getter", "n")
	Root["m"] := [Label]
	AssertEqual("Value 7", MenuRenderer_TemplateRows("m", Map(), Map("n", () => "7"), Map())[1]["label"])
	Titled := Map("type", "label", "id", "a", "i18n", "k.word", "caption_getter", "n", "caption_layout", "prefix",
		"caption_joiner", ": ")
	Root["m"] := [Titled]
	AssertEqual("mutated: 7", MenuRenderer_TemplateRows("m", Map(), Map("n", () => "7"), Map())[1]["label"])
	Counted := _MMPC_Counted(_MMPC_Policy()), Counted["i18n"] := "k.word"
	AssertEqual("1", String(_MR_ReadTranslatedCountCaption(Counted, Map("total", () => 2, "present", () => 1), &Caption)))
	AssertEqual("mutated (2)", Caption)
	Root["m"] := [Map("type", "group", "id", Word, "i18n", "k.a")]
	AssertEqual("Aye", MenuRenderer_GroupRow("m", Word, Menu())["label"])
	Choice := _MMRD_ChoiceItem(), Choice["disabled_when"] := ["ready"], Choice["disabled_reason_key"] := Word
	Command := Map("type", "command", "id", "d", "i18n", "k.a", "disabled_when", ["ready"], "disabled_reason_key", Word)
	Root["m"] := [Choice, Command]
	Getters := Map("p", () => "a", "ready", () => 0)
	MenuRenderer_ChoiceRow("m", "c", Map("c", (*) => 0), Getters)
	MenuRenderer_CommandRow("m", "d", Map("d", (*) => 0), Getters)
	AssertEqual(2, _MenuItemRefGreyedReasons.Count, "both rows keep their reason")
}
Test("second reading: no word is reserved in an identity, a title or a reason", () => _MMSD_With(_MMSD_Words))





; ==============================
; ==============================
; ======= 2/ Odd Records =======
; ==============================
; ==============================

_MMSD_Templates(Root) {
	Read(Children := unset, Getters := unset) {
		Rows := MenuRenderer_TemplateRows("m", Map(), Getters ?? Map(), Children ?? Map())
		return Rows is Array ? Rows.Length . (Rows.Length ? " " . Rows[1]["label"] : "") : "refused " . Rows
	}
	Root["number"] := [Map("type", "label", "id", "5", "i18n", "k.a")], Root["line"] := [Map("type", "---")]
	for Bad in [["number", 5], ["line", ""]] {
		Root["inner"] := [Map("type", "include", "section", Bad[1], "row_id", Bad[2])]
		AssertEqual("0", String(_MR_TemplateInertPresentation("inner", Map())), "a row name is a nonempty text")
	}
	Root["inner"] := [Map("type", "include", "section", "line", "", "x")]
	AssertEqual("0", String(_MR_TemplateInertPresentation("inner", Map())), "an unknown field")
	Group := Map("type", "group", "id", "g", "i18n", "k.a", "", 1), Root["m"] := [Group]
	AssertEqual("1 Aye", Read(Map("g", [])), "a nameless field is no layout")
	Group["i18n"] := "k.value", Group["caption_getter"] := "n"
	AssertEqual("1 Value 7", Read(Map("g", []), Map("n", () => "7")))
}
; A native name that reads as text once, then as nothing, and a list too deep to draw.
_MMSD_Twice(Root) {
	Root["m"] := [Map("type", "group", "id", "g", "caption_source", "native", "caption_getter", "n", "unavailable", "hide")]
	Reads := {N: 0}
	Answer(Last) {
		Reads.N := 0
		Rows := MenuRenderer_TemplateRows("m", Map(), Map("n", () => ++Reads.N < Last ? "Name" : 5), Map("g", []))
		return Rows is Array ? Rows[1]["label"] : "refused " . Rows
	}
	AssertEqual("Name", Answer(9))
	AssertEqual("refused 0", Answer(1))
	AssertEqual("refused 0", Answer(2), "the name drawn is read again")
	Rows := [Map("label", "leaf")]
	loop 12
		Rows := [Map("label", "level", "items", Rows)]
	Target := Menu()
	_MR_RenderRows(Target, Rows, "x", 1)
	AssertEqual(8, _MMBE_Depth(Target), "eight levels are drawn, as by the shared renderer")
}
Test("second reading: a native name is read again when drawn, and a list stops at eight levels",
	() => _MMSD_With(_MMSD_Twice))

Test("second reading: a template row is named by a text and laid out by its two fields",
	() => _MMSD_With(_MMSD_Templates))

class MMSDMap extends Map {
	static Asked := 0

	Has(Key) {
		MMSDMap.Asked += 1
		throw Error("this record answers nothing")
	}

	Get(Key, Default := "") {
		throw Error("this record answers nothing")
	}

	__Enum(Count) {
		throw Error("this record answers nothing")
	}
}
class MMSDList extends Array {
	__Enum(Count) {
		throw Error("this list answers nothing")
	}
}

_MMSD_Receiver(Root) {
	Root["m"] := [Map("type", "group", "id", "g", "i18n", "k.title")]
	Receive := MenuRenderer_GroupReceiver("m", "g")
	AssertEqual("0", String(Receive.Call(Menu(), MMSDMap())), "readers of another class are not walked")
	Item := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n")
	Root["m"] := [Item], MMSDMap.Asked := 0
	ObjSetBase(Root, MMSDMap.Prototype)
	try Answer := _MR_RenderCommand(Menu(), Item, "m", Map("c", (*) => 0), Map("n", () => "4"))
	finally ObjSetBase(Root, Map.Prototype)
	AssertEqual("0 asked 0", Answer . " asked " . MMSDMap.Asked, "a root of another class is asked nothing")
}
Test("second reading: a record of another class is refused unread", () => _MMSD_With(_MMSD_Receiver))





; ====================================
; ====================================
; ======= 3/ Personal Captions =======
; ====================================
; ====================================

_MMSD_Personal(Root, Child) {
	FileKey := "hotstring_personal_file_caption", FolderKey := "hotstring_personal_folder_caption"
	File := MenuRenderer_PersonalFileCaptionPolicy(), Folder := MenuRenderer_PersonalFolderCaptionPolicy()
	Draw(Stem := "a") {
		try return _MMPP_Answer(MenuRenderer_PersonalFileParentRow(File, Stem, "2", Child))
			. " " . _MMPP_Answer(MenuRenderer_PersonalFolderParentRow(Folder, 1, "d", "3", Child))
			. " " . _MMPP_Answer(MenuRenderer_PersonalFolderParentRow(Folder, 0, "d", "", Child))
		catch as Failure
			return "thrown " . Failure.Message
	}
	AssertEqual("admitted admitted admitted", Draw())
	Root[FileKey].Delete("format"), Root[FolderKey].Delete("positive_format")
	AssertEqual("refused 0 refused 0 refused 0", Draw(), "a format removed since the receipt")
	Root[FileKey]["format"] := "%s (%s)", Root[FolderKey]["positive_format"] := "%s [%s]"
	MMSDMap.Asked := 0
	ObjSetBase(Root, MMSDMap.Prototype)
	try Answer := Draw()
	finally ObjSetBase(Root, Map.Prototype)
	AssertEqual("refused 0 refused 0 refused 0 asked 0", Answer . " asked " . MMSDMap.Asked)
	; A receipt taken by hand, over a declaration with the wrong count of values.
	Root[FileKey] := Map("format", "%s"), Root[FolderKey] := Map("positive_format", "%s", "nonpositive_format", "%s %s")
	for Pair in [[File, FileKey], [Folder, FolderKey]]
		Pair[1]["policy"] := Root[Pair[2]], Pair[1]["source"] := _MR_ReasonedGroupSnapshot(Root[Pair[2]])
	AssertEqual("refused 0 refused 0 refused 0", Draw(), "a format that takes other values")
}
Test("second reading: a personal caption survives neither a lost format nor a root of another class",
	() => _MMPP_With(_MMSD_Personal))

; Body while no manifest can be read, and the lines it logged.
_MMSD_Unloaded(Root, Body) {
	global _MM_MANIFEST_ROOT_CACHE, _SharedDir
	Shared := _SharedDir
	try {
		_MM_MANIFEST_ROOT_CACHE := false, _SharedDir := "Z:\no\such\folder"
		return _MMDG_Lines(Body)
	} finally _MM_MANIFEST_ROOT_CACHE := Root, _SharedDir := Shared
}

_MMSD_Quiet(Root, Child) {
	File := MenuRenderer_PersonalFileCaptionPolicy()
	AssertContains(_MMSD_Unloaded(Root, () => MenuRenderer_PersonalFileParentRow(File, "a", "2", Child)), "manifest not found")
	AssertEqual("", _MMSD_Unloaded(Root, () => MenuRenderer_PersonalFileParentRow(File, 5, "2", Child)),
		"a stem that is no text is refused before the manifest is read")
	AssertEqual("", _MMSD_Unloaded(Root, () => MenuRenderer_ConstructObservedMenu("shortcut_extension_construction_ahk",
		"x", "X", _SC_ObserveExtensionMenu, "ledger")), "so is a ledger that is no list")
}
Test("second reading: a malformed argument is refused before the manifest is read", () => _MMPP_With(_MMSD_Quiet))





; ===================================
; ===================================
; ======= 4/ Extension Recipe =======
; ===================================
; ===================================

_MMSD_Recipes(Root, Key, Make, Owned) {
	Shipped := Root[Key], Program := Shipped["program"]
	Refused(Recipe, Why) {
		Root[Key] := Recipe
		try Answer := Make()
		catch as Failure
			Answer := "thrown " . Failure.Message
		AssertEqual("refused 0", Answer, Why)
	}
	Silent := MMSDMap()
	for Field, Value in Shipped
		Silent[Field] := Value
	Refused(Silent, "a recipe that answers nothing")
	Listed := MMSDList(), Listed.Push(Program*)
	Changed := Shipped.Clone(), Changed["program"] := Listed
	Refused(Changed, "a program that cannot be walked")
	Longer := Program.Clone(), Longer.Length := 5
	Changed := Shipped.Clone(), Changed["program"] := Longer
	Refused(Changed, "a program with a hole after its last step")
	Spelled := Map()
	Spelled.CaseSense := "Off"
	for Field, Value in Shipped
		Spelled[Field == "kind" ? "KIND" : Field] := Value
	Refused(Spelled, "a field spelled another way")
	Root[Key] := Shipped
	AssertEqual("made", Make())
	AssertEqual(1, Owned.Length)
}
Test("second reading: an unreadable recipe is refused, never thrown at", () => _MMXC_With(_MMSD_Recipes))

; Every answer of a construction while its observer is replaced at one look.
_MMSD_Observer(Root, Key, Make, Owned) {
	Observer := _SC_ObserveExtensionMenu, Seen := Map()
	Build() {
		try return Make()
		catch as Failure
			return Failure.Message
	}
	_MMWS_At(0, () => 0, Build, &Total)
	loop Total {
		try Answer := _MMWS_At(A_Index, () => Observer.DefineProp("Call", {Call: (*) => "bogus"}), Build, &Looks)
		finally Observer.DeleteProp("Call")
		Seen[Answer] := true
	}
	AssertTrue(Seen.Has("Shortcut extension native observation was refused"), "a foreign outcome is named")
	AssertFalse(Seen.Has(""), "no refusal is left without its words")
}
Test("second reading: a foreign observer's outcome is refused by name", () => _MMXC_With(_MMSD_Observer))

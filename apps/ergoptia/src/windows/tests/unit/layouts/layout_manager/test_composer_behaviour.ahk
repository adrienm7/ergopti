; unit/layouts/layout_manager/test_composer_behaviour.ahk

; ==============================================================================
; MODULE: Layout Composer Host Behaviour Tests (Windows)
; DESCRIPTION:
; The bounds, refusals and failure paths of layouts/ui/layout_manager/composer.ahk:
; what each check refuses and why, both sides of every limit, and what the page
; is told when a store, a removal, an elevation or a reload does not succeed.
; The collaborators are the composer's own injectable ones over a scratch
; configuration folder; nothing is elevated and nothing is reloaded.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; "<failure code>|<reason>" of a refusal, "accepted" when nothing was raised.
_LCB_Refusal(Fn) {
	try Fn.Call()
	catch Any as Err
		return Err.Extra . "|" . Err.Message
	return "accepted"
}

; The refusal is the host's own (code invalid) and names the expected reason.
_LCB_AssertRefused(Reason, Fn, Label) {
	AssertEqual("invalid|" . Reason, SubStr(_LCB_Refusal(Fn), 1, StrLen("invalid|" . Reason)), Label)
}

_LCB_Raise(Message) {
	throw Error(Message)
}

_LCB_Repeat(Character, Count) => StrReplace(Format("{:" . Count . "}", ""), " ", Character)

; Text followed by enough filler to measure exactly Bytes UTF-8 bytes.
_LCB_PadTo(Text, Bytes, Filler := " ") {
	return Text . _LCB_Repeat(Filler, Bytes - (StrPut(Text, "UTF-8") - 1))
}

; The composition of the shared corpus and its layout, both under another name.
_LCB_Named(Literal, Name) {
	return Map("declaration", StrReplace(_LCH_Declaration(), '"Composer Corpus"', Literal),
		"keylayout", StrReplace(_LCH_Text(), "Composer Corpus", Name))
}

; Calls Fn(Dir) with a scratch configuration folder and removes it.
_LCB_InTempDir(Fn) {
	Dir := _LCH_TempDir()
	try Fn.Call(Dir)
	finally DirDelete(Dir, true)
}

_LCB_Write(Path, Text) {
	SplitPath(Path, , &Folder)
	DirCreate(Folder)
	if FileExist(Path)
		FileDelete(Path)
	FileAppend(Text, Path, "UTF-8-RAW")
}

_LCB_CompositionPayload(Use := 0) => Map("declaration", _LCH_Declaration(), "keylayout", _LCH_Text(), "use", Use)

; "ok/code/used" of the one result the page received.
_LCB_Outcome(Log) {
	Results := []
	States := 0
	for Row in Log {
		if Row.Has("push") && Row["push"] == "composerResult"
			Results.Push(Row["payload"])
		if Row.Has("push") && Row["push"] == "updateState"
			States += 1
	}
	AssertEqual(1, Results.Length, "one request publishes one result")
	AssertEqual(1, States, "and refreshes the page's state once")
	return _LCB_Flag(Results[1]["ok"]) . "/" . Results[1]["code"] . "/" . _LCB_Flag(Results[1]["used"])
}

_LCB_Flag(Value) => (Value is LayMgrJsonBool) ? (Value.Value ? 1 : 0) : Value

_LCB_Detail(Log) => _LCH_Pushed(Log, "composerResult")["detail"]





; ==================================
; ==================================
; ======= 2/ The composition =======
; ==================================
; ==================================

_LCB_CompositionTexts() {
	Declaration := _LCH_Declaration(), Text := _LCH_Text()
	_LCB_AssertRefused("The composition must be sent as text.", () => LayoutComposer_Check(5, Text), "a number")
	_LCB_AssertRefused("The composition must be sent as text.", () => LayoutComposer_Check(Declaration, 5), "a layout number")
	_LCB_AssertRefused("The composition is not valid JSON.", () => LayoutComposer_Check("{ nope", Text), "broken JSON")
	_LCB_AssertRefused("The composition has an unknown schema version.", () => LayoutComposer_Check("[1]", Text), "a list")
	_LCB_AssertRefused("The composition has an unknown schema version.",
		() => LayoutComposer_Check('{"name":"Composer Corpus"}', Text), "no schema")
	_LCB_AssertRefused("The composition has an unknown schema version.",
		() => LayoutComposer_Check(StrReplace(Declaration, '"schema_version": 1', '"schema_version": 2'), Text), "the next schema")
	_LCB_AssertRefused("The keycode convention is neither iso nor ansi.",
		() => LayoutComposer_Check(StrReplace(Declaration, '"iso"', '"jis"'), Text), "another convention")
	_LCB_AssertRefused("The compiled layout is not named after the composition.",
		() => LayoutComposer_Check(Declaration, StrReplace(Text, "Composer Corpus", "Other")), "another name")
	_LCB_AssertRefused("The compiled layout cannot be read: ", () => LayoutComposer_Check(Declaration, "<keyboard>"),
		"a file the reader refuses")
}
Test("layout composer behaviour: each refused composition says which rule it breaks", _LCB_CompositionTexts)

; The product check is judged on a layout that already bears the right name.
_LCB_CompositionProduct() {
	Registry := _KLT_LayoutText("ergol")
	Name := Keylayout_Parse(Registry)["Name"]
	Declaration := StrReplace(_LCH_Declaration(), '"Composer Corpus"', JsonStringLiteral(Name))
	_LCB_AssertRefused("The compiled layout is not a composer product.",
		() => LayoutComposer_Check(Declaration, Registry), "a registry layout under its own name")
}
Test("layout composer behaviour: a layout the composer did not build is refused even under the right name",
	_LCB_CompositionProduct)

; The bound counts UTF-8 bytes: the corpus holds « É », two bytes in one character.
_LCB_CompositionBounds() {
	Text := _LCH_Text()
	Bound := 65536
	Largest := _LCB_PadTo(_LCH_Declaration(), Bound)
	Assert(StrLen(Largest) < Bound, "the fixture has fewer characters than bytes")
	AssertEqual("accepted", _LCB_Refusal(() => LayoutComposer_Check(Largest, Text)), "the largest composition")
	_LCB_AssertRefused("The composition is larger than 65536 bytes.",
		() => LayoutComposer_Check(Largest . " ", Text), "one byte more")
	Layout := _LCB_PadTo(Text, 2097152)
	AssertEqual("accepted", _LCB_Refusal(() => LayoutComposer_Check(_LCH_Declaration(), Layout)), "the largest layout")
	_LCB_AssertRefused("The compiled layout is larger than 2097152 bytes.",
		() => LayoutComposer_Check(_LCH_Declaration(), Layout . " "), "one byte more")
}
Test("layout composer behaviour: the composition and its layout are accepted up to their exact byte bounds",
	_LCB_CompositionBounds)

_LCB_CompositionNames() {
	Reason := "The layout name is empty, too long or holds control characters."
	Check(Literal, Name) {
		Named := _LCB_Named(Literal, Name)
		return _LCB_Refusal(() => LayoutComposer_Check(Named["declaration"], Named["keylayout"]))
	}
	Longest := _LCB_Repeat("n", 64)
	AssertEqual("accepted", Check('"' . Longest . '"', Longest), "64 characters")
	AssertEqual("invalid|" . Reason, Check('"' . Longest . 'n"', Longest . "n"), "65 characters")
	AssertEqual("accepted", Check('"A\u00a0B"', "A" . Chr(0xA0) . "B"), "the first character past the C1 controls")
	AssertEqual("accepted", Check('"A~B"', "A~B"), "the last printable ASCII character")
	for Literal in ['""', '"   "', "7", '"A\u0001B"', '"A\u001fB"', '"A\tB"', '"A\u007fB"', '"A\u009fB"']
		AssertEqual("invalid|" . Reason, Check(Literal, "AB"), "refused name " . Literal)
}
Test("layout composer behaviour: a composition name is non-blank, at most 64 characters and free of controls",
	_LCB_CompositionNames)

_LCB_CompositionEntry() {
	Checked := LayoutComposer_Check(_LCH_Declaration(), _LCH_Text())
	AssertEqual("Composer Corpus", Checked["declaration"]["name"])
	Entry := Checked["entry"]
	Expected := Map("id", "composed", "name", "Composer Corpus", "family", "composed", "keyboard_name", "Composer Corpus",
		"version", "1.0.0", "file", "composed/composed.keylayout", "keycode_convention", "iso",
		"licence", "", "author", "", "homepage", "")
	for Field, Value in Expected
		AssertEqual(Value, Entry[Field], Field)
	AssertEqual(Expected.Count + 2, Entry.Count, "the record adds its size and digest, nothing else")
	; The size is in bytes, which exceed the characters of an accented file.
	AssertEqual(3, LayoutComposer_Entry(Map("name", "n", "keycode_convention", "ansi"), "é!")["size"])
}
Test("layout composer behaviour: the installed record of a composition describes the compiled file", _LCB_CompositionEntry)

_LCB_FailureCodes() {
	for Name, Code in Map("install", "install_failed", "elevation", "elevation_refused", "foreign", "foreign_layout",
			"profile", "profile_not_added", "uninstall", "uninstall_failed", "emulate_not_saved", "emulate_not_saved",
			"emulate", "emulate_failed")
		AssertEqual(Code, LayoutComposer_Failure(Name), Name)
	Raised := 0
	try LayoutComposer_Failure("unheard")
	catch as Err
		Raised := Err
	Assert(Raised is ValueError, "an unlisted failure is a bug, not a code")
	AssertEqual("unheard", Raised.Extra)
}
Test("layout composer behaviour: every failure name has the page's code and an unknown one raises", _LCB_FailureCodes)





; ================================
; ================================
; ======= 3/ What it reads =======
; ================================
; ================================

_LCB_DeclarationRead(Dir) {
	global JSON_NULL
	Path := LayoutComposer_DeclarationPath(Dir)
	AssertEqual(Dir . "layout_composer\composition.json", Path)
	AssertTrue(LayoutComposer_ReadDeclaration(Dir) == JSON_NULL, "no composition yet is null, not an empty text")
	Largest := _LCB_PadTo("{}", 65536)
	_LCB_Write(Path, Largest)
	AssertEqual(Largest, LayoutComposer_ReadDeclaration(Dir), "the largest composition reopens")
	_LCB_Write(Path, Largest . " ")
	AssertContains(_LCB_Refusal(() => LayoutComposer_ReadDeclaration(Dir)), "Cannot read the stored composition " . Path)
}
Test("layout composer behaviour: the stored composition reopens up to its bound and is null before the first save",
	() => _LCB_InTempDir(_LCB_DeclarationRead))

_LCB_SourceIds(Sources) {
	Ids := Map()
	for Source in Sources {
		AssertFalse(Ids.Has(Source["id"]), Source["id"] . " is offered once")
		Ids[Source["id"]] := Source
	}
	return Ids
}

_LCB_InstallLocal(LocalDir, Id) {
	DirCreate(LocalDir)
	Done := []
	LayoutCatalogue_InstallLocal(_KLT_Entry(Id), LocalDir, _KLT_LayoutText(Id), (Ok, Detail*) => Done.Push(Ok))
	AssertEqual(1, Done.Length)
	AssertTrue(Done[1], Id . " is installed for the test")
}

_LCB_SourcesOffered(Dir) {
	LocalDir := LayoutRegistry_LocalDir(Dir)
	Empty := Dir . "no_registry\"
	DirCreate(Empty)
	AssertEqual(0, LayoutComposer_Sources(LocalDir, Empty).Length, "unreadable shipped files are not offered")
	_LCB_InstallLocal(LocalDir, "ergol")
	Offered := LayoutComposer_Sources(LocalDir, Empty)
	AssertEqual(1, Offered.Length, "the installed copy is, on its own")
	AssertEqual("ergol", Offered[1]["id"])
	AssertEqual(_KLT_Entry("ergol")["name"], Offered[1]["name"])
	AssertEqual(_KLT_Entry("ergol")["keycode_convention"], Offered[1]["convention"])
	AssertEqual(_KLT_LayoutText("ergol"), Offered[1]["text"])
	; Shipped and installed: one source. The user's own composition is never one.
	Deps := _LCH_Deps(Dir, [])
	LayoutComposer_Handle("composer_save", _LCB_CompositionPayload(), Deps)
	AssertTrue(LayoutCatalogue_ReadInstalled(LocalDir).Has("composed"))
	Ids := _LCB_SourceIds(LayoutComposer_Sources(LocalDir))
	AssertTrue(Ids.Has("ergol") && Ids.Has("ergopti"))
	AssertFalse(Ids.Has("composed"))
	; A copy edited by hand no longer matches its record: only that one is left out.
	FileAppend(" ", LocalDir . "ergol.keylayout", "UTF-8-RAW")
	AssertEqual(0, LayoutComposer_Sources(LocalDir, Empty).Length, "a copy that fails its checksum is not offered")
	; An unreadable record costs the installed layouts, not the shipped ones.
	_LCB_Write(LocalDir . LayoutRegistry_Settings()["installed_file"], "{broken")
	AssertTrue(_LCB_SourceIds(LayoutComposer_Sources(LocalDir)).Has("ergol"))
}
Test("layout composer behaviour: sources are the verified shipped and installed layouts, each once",
	() => _LCB_InTempDir(_LCB_SourcesOffered))

_LCB_SourceShape() {
	Named := _LayoutComposer_Source(Map("id", "x", "name", "Name", "keycode_convention", "ansi"), "text")
	AssertEqual("x Name ansi text", Named["id"] . " " . Named["name"] . " " . Named["convention"] . " " . Named["text"])
	AssertEqual("x", _LayoutComposer_Source(Map("id", "x", "name", "", "keycode_convention", "iso"), "")["name"],
		"a layout without a name is shown by its id")
	AssertEqual("x", _LayoutComposer_Source(Map("id", "x", "keycode_convention", "iso"), "")["name"])
	AssertEqual("x", _LayoutComposer_Source(Map("id", "x", "name", 5, "keycode_convention", "iso"), "")["name"])
	AssertTrue(_LayoutComposer_Supports(Map("platforms", ["macos", "windows"])))
	AssertFalse(_LayoutComposer_Supports(Map("platforms", ["macos", "linux"])), "a layout of other systems")
	AssertFalse(_LayoutComposer_Supports(Map("platforms", "windows")), "a platform list is a list")
	AssertFalse(_LayoutComposer_Supports(Map()))
}
Test("layout composer behaviour: a source is named by its layout and only a Windows layout is one", _LCB_SourceShape)

_LCB_StoredSource(Dir) {
	AssertEqual(0, LayoutComposer_ReadComposed(Dir), "nothing stored")
	KeylayoutPath := _LCS_Composer(Dir, "keylayout_file"), SourcePath := _LCS_Composer(Dir, "source_file")
	_LCB_Write(KeylayoutPath, _LCS_Keylayout())
	AssertContains(_LCB_Refusal(() => LayoutComposer_ReadComposed(Dir)), "or its source is unreadable",
		"a layout without its source is not emulated")
	_LCB_Write(SourcePath, _LCS_Source())
	Stored := LayoutComposer_ReadComposed(Dir)
	AssertEqual(_LCS_Keylayout(), Stored["Text"])
	AssertEqual("composed", Stored["Entry"]["id"])
	AssertEqual("Source Fixture", Stored["Entry"]["name"])
	AssertEqual("iso", Stored["Entry"]["keycode_convention"])
	AssertEqual("1.0.0", Stored["Entry"]["version"])
	; A file edited by hand is checked again as a save checks it.
	_LCB_Write(KeylayoutPath, StrReplace(_LCS_Keylayout(), 'name="source_fixture"', 'name="edited"'))
	_LCB_AssertRefused("The compiled layout is not named after the source.", () => LayoutComposer_ReadComposed(Dir), "edited")
	_LCB_Write(KeylayoutPath, _LCB_PadTo(_LCS_Keylayout(), 2097153))
	AssertContains(_LCB_Refusal(() => LayoutComposer_ReadComposed(Dir)), "or its source is unreadable", "over its bound")
}
Test("layout composer behaviour: the stored composed layout is read with its source and checked again",
	() => _LCB_InTempDir(_LCB_StoredSource))

_LCB_StoredEmulation(Dir) {
	AssertEqual(0, LayoutComposer_ReadEmulation(Dir), "no table stored")
	Path := _LCS_Composer(Dir, "emulation_file")
	_LCB_Write(Path, _LCB_PadTo('{"layout":"mine"}', 262144))
	AssertEqual("mine", LayoutComposer_ReadEmulation(Dir)["layout"], "the largest table")
	_LCB_Write(Path, _LCB_PadTo('{"layout":"mine"}', 262145))
	AssertContains(_LCB_Refusal(() => LayoutComposer_ReadEmulation(Dir)), Path . " is unreadable or larger than its bound")
	_LCB_Write(Path, "{broken")
	AssertContains(_LCB_Refusal(() => LayoutComposer_ReadEmulation(Dir)), Path . " is not JSON")
}
Test("layout composer behaviour: the stored emulation table is read within its bound and refused when broken",
	() => _LCB_InTempDir(_LCB_StoredEmulation))

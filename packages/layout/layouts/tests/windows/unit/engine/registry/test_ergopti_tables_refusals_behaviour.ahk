; tests/unit/layouts/engine/registry/test_ergopti_tables_refusals_behaviour.ahk

; ==============================================================================
; MODULE: Ergopti Tables Refusals Behavior Tests
; DESCRIPTION:
; What the built-in Ergopti emulation refuses, and says about it: a layout file
; it cannot run, a damaged wrap catalogue, a shipped folder that disagrees with
; itself. The controls beside each case show the refusal comes from the edit.
; What the emulation answers about the selected layout before or without its
; settings is here too: it is asked by hotkey criteria during the first pump.
; ==============================================================================

#Requires AutoHotkey v2.0

; The id of the variant that adds keys to Ergopti: the last one the manifest declares.
_ETR_PlusId() {
	for Feature in ManifestFeaturesForSection("layout")
		if Feature["id"] == "ergopti_variant"
			return Feature["enum_values"][Feature["enum_values"].Length]
}





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_ETR_Spec(Changes) {
	return ErgoptiLayout_BuildSpec(
		Keylayout_Parse(Changes.Get("ergopti", _EKT_Bundled("ergopti")["Text"])),
		Keylayout_Parse(Changes.Get("plus", _EKT_Bundled(_ETR_PlusId())["Text"])),
		Changes.Get("keycodes", _EKT_KeyCodes()), _EKT_WrapPairs(),
		Changes.Has("keys") ? Changes["keys"] : unset, Changes.Has("dead_keys") ? Changes["dead_keys"] : unset)
}

; The refusal of a build, as « message | what it names ».
_ETR_Refusal(Changes) {
	Err := _EKT_Thrown(() => _ETR_Spec(Changes))
	return Err.Message . " | " . Err.Extra
}

; Runs Body(Dir) on a fresh folder, removed after.
_ETR_WithFolder(Body) {
	Dir := A_Temp . "\ergopti_tables_refusals_" . A_TickCount . "_" . Random(1000, 999999) . "\"
	DirCreate(Dir)
	try Body.Call(Dir)
	finally DirDelete(Dir, true)
}

_ETR_Write(Path, Text) {
	F := FileOpen(Path, "w", "UTF-8-RAW")
	F.Write(Text)
	F.Close()
}

; Runs Body() on an emulation whose tables are not read yet, as at boot.
_ETR_Unloaded(Body) {
	global ERGOPTI_SPEC, DeadkeyMappingCircumflex, DeadkeyMappingDiaresis, DeadkeyMappingSuperscript
	global DeadkeyMappingSubscript, DeadkeyMappingGreek, DeadkeyMappingR, DeadkeyMappingCurrency
	_TestEnsureErgoptiLayout()
	Saved := [ERGOPTI_SPEC, DeadkeyMappingCircumflex, DeadkeyMappingDiaresis, DeadkeyMappingSuperscript,
		DeadkeyMappingSubscript, DeadkeyMappingGreek, DeadkeyMappingR, DeadkeyMappingCurrency]
	ERGOPTI_SPEC := 0
	try Body.Call()
	finally {
		ERGOPTI_SPEC := Saved[1], DeadkeyMappingCircumflex := Saved[2], DeadkeyMappingDiaresis := Saved[3]
		DeadkeyMappingSuperscript := Saved[4], DeadkeyMappingSubscript := Saved[5], DeadkeyMappingGreek := Saved[6]
		DeadkeyMappingR := Saved[7], DeadkeyMappingCurrency := Saved[8]
	}
}





; ===============================
; ===============================
; ======= 2/ Layout files =======
; ===============================
; ===============================

_ETR_UnknownDeadKey() {
	Text := StrReplace(_EKT_Bundled("ergopti")["Text"], "s7_RR", "s8_new")
	AssertEqual("The Ergopti .keylayout has a dead key the emulation does not name. | s8_new",
		_ETR_Refusal(Map("ergopti", Text)), "a dead key of Ergopti the emulation has no table for")
	Text := StrReplace(_EKT_Bundled(_ETR_PlusId())["Text"], "s7_RR", "s8_new")
	AssertEqual("The Ergopti .keylayout enters an unknown dead-key state. | s8_new",
		_ETR_Refusal(Map("plus", Text)), "a key of the Plus variant that starts such a dead key")
}
Test("ergopti tables behavior: a dead key the emulation cannot name is refused by name", _ETR_UnknownDeadKey)

_ETR_ChainedDeadKey() {
	Text := _EKT_Tamper(_EKT_Bundled("ergopti")["Text"], '<when state="s2_currency" output="' . Chr(0x20BF) . '"/>',
		'<when state="s2_currency" next="s1_circumflex"/>')
	Refusal := _ETR_Refusal(Map("ergopti", Text))
	AssertContains(Refusal, "The Ergopti emulation cannot chain dead keys. | s2_currency + ",
		"the refusal names the dead key and the key typed after it")
}
Test("ergopti tables behavior: a dead key that leads to another one is refused", _ETR_ChainedDeadKey)

_ETR_Deviations() {
	Spec := _ETR_Spec(Map("dead_keys", Map("Circumflex", Map("a", "changed"))))
	AssertEqual("changed", Spec["dead_keys"]["Circumflex"]["a"], "control: a deviation replaces what the file says")
	AssertEqual("A dead-key deviation names a dead key the layout lacks. | Ghost",
		_ETR_Refusal(Map("dead_keys", Map("Ghost", Map("a", "b")))))
	Spec := _ETR_Spec(Map("keys", Map("base", Map("SC010", Map("text", "changed")))))
	AssertEqual("changed", Spec["levels"]["base"]["SC010"]["text"], "control: a key deviation replaces the key")
	AssertEqual("A key deviation names an unknown table. | ghost",
		_ETR_Refusal(Map("keys", Map("ghost", Map("SC010", Map("text", "b"))))))
	AssertEqual("A key deviation names a key its table lacks. | base SC07E",
		_ETR_Refusal(Map("keys", Map("base", Map("SC07E", Map("text", "b"))))))
}
Test("ergopti tables behavior: a deviation that changes nothing is refused", _ETR_Deviations)

; A key the layout types nothing on stays the native one on every level.
_ETR_UntypedKey() {
	KeyCodes := _EKT_KeyCodes().Clone()
	KeyCodes["SC07E"] := 126
	Expected := _ETR_Spec(Map())["levels"], Levels := _ETR_Spec(Map("keycodes", KeyCodes))["levels"]
	for Name, Table in Levels {
		AssertFalse(Table.Has("SC07E"), "the " . Name . " level leaves the key alone")
		AssertEqual(Expected[Name].Count, Table.Count, "and keeps its other keys: " . Name)
	}
}
Test("ergopti tables behavior: a key the layout says nothing about is taken on no level", _ETR_UntypedKey)





; ================================
; ================================
; ======= 3/ Shipped files =======
; ================================
; ================================

_ETR_WrapCatalogue() => _ETR_WithFolder(_ETR_WrapCatalogueBody)
_ETR_WrapCatalogueBody(Dir) {
	Path := Dir . "wrap.json"
	Refusal(Text) {
		_ETR_Write(Path, Text)
		return StrReplace(_EKT_Thrown(() => ErgoptiLayout_ReadWrapPairs(Path)).Message, Path, "<path>")
	}
	_ETR_Write(Path, '{"groups": [{"pairs": [{"left": "(", "right": ")", "label": "x"}]}]}')
	Pairs := ErgoptiLayout_ReadWrapPairs(Path)
	AssertEqual("1 ( )", Pairs.Length . " " . Pairs[1]["left"] . " " . Pairs[1]["right"], "control: a good catalogue reads")
	for Text in ['[]', '{"pairs": []}', '{"groups": "x"}']
		AssertEqual("The wrap catalogue has no groups: <path>", Refusal(Text), Text)
	for Text in ['{"groups": [{"pairs": ["()"]}]}', '{"groups": [{"pairs": [{"left": "("}]}]}', '{"groups": [{"pairs": [{"right": ")"}]}]}']
		AssertEqual("The wrap catalogue holds a malformed pair: <path>", Refusal(Text), Text)
	AssertEqual("The wrap catalogue lists no pair: <path>", Refusal('{"groups": [{"pairs": []}]}'))
}
Test("ergopti tables behavior: a damaged wrap catalogue is refused with its path", _ETR_WrapCatalogue)

_ETR_NotRead() => _ETR_Unloaded(_ETR_NotReadBody)
_ETR_NotReadBody() {
	AssertFalse(ErgoptiLayout_IsLoaded())
	AssertContains(_EKT_Thrown(() => ErgoptiLayout_Spec()).Message, "has not run", "no table is served before the boot read them")
	ErgoptiLayout_Init(LayoutRegistry_BundledDir())
	AssertTrue(ErgoptiLayout_IsLoaded())
	AssertTrue(ErgoptiLayout_Spec()["levels"].Has("base"), "control: they are served after")
	AssertContains(_EKT_Thrown(() => ErgoptiLayout_Init(LayoutRegistry_BundledDir())).Message, "already loaded", "and read once")
}
Test("ergopti tables behavior: the tables are served only once the boot has read them", _ETR_NotRead)

; Boots on a copy of the two shipped layouts, their texts and index edited; the
; index is given the sums of the edited texts, so no checksum refuses them first.
_ETR_BootRefusal(Dir, EditText, EditIndex) {
	Index := FSReadStrict(LayoutRegistry_BundledDir() . "index.json")
	for Id in ["ergopti", _ETR_PlusId()] {
		Shipped := _EKT_Bundled(Id)
		Text := EditText.Call(Shipped["Text"])
		DirCreate(Dir . Id)
		_ETR_Write(Dir . Id . "\" . Id . ".keylayout", Text)
		Index := StrReplace(Index, Shipped["Entry"]["sha256"], CryptoSha256(Text))
		Index := StrReplace(Index, '"size": ' . Shipped["Entry"]["size"] . ",", '"size": ' . (StrPut(Text, "UTF-8") - 1) . ",")
	}
	_ETR_Write(Dir . "index.json", EditIndex.Call(Index))
	Errors := []
	LoggerSetTestSink((Line) => InStr(Line, "The Ergopti layout tables cannot be read") ? Errors.Push(Line) : 0)
	try Message := _EKT_Thrown(() => ErgoptiLayout_Init(Dir)).Message
	finally LoggerClearTestSink()
	AssertEqual(1, Errors.Length, "the refusal is logged once")
	AssertContains(Errors[1], Message, "with its cause")
	AssertFalse(ErgoptiLayout_IsLoaded(), "and no table is published")
	return Message
}

_ETR_Conventions() => _ETR_Unloaded(() => _ETR_WithFolder((Dir) => AssertContains(
	_ETR_BootRefusal(Dir, (Text) => Text, (Index) => RegExReplace(Index,
		's)("id": "' . _ETR_PlusId() . '",.*?"keycode_convention": )"iso"', '$1"ansi"')),
	"number their keys differently in the registry.")))
Test("ergopti tables behavior: a boot on layouts that number their keys differently is refused and logged", _ETR_Conventions)

_ETR_WithoutCurrency(Text) {
	Text := StrReplace(Text, '<when state="none" next="s2_currency"/>', '<when state="none" output="$"/>')
	return RegExReplace(Text, "[^\n]*s2_currency[^\n]*\n")
}
_ETR_MissingDeadKey() => _ETR_Unloaded(() => _ETR_WithFolder((Dir) => AssertEqual(
	"The Ergopti .keylayout lacks the Currency dead key.",
	_ETR_BootRefusal(Dir, _ETR_WithoutCurrency, (Index) => Index))))
Test("ergopti tables behavior: a boot on a layout without one of the dead keys is refused and logged", _ETR_MissingDeadKey)





; ==================================
; ==================================
; ======= 4/ Selected layout =======
; ==================================
; ==================================

_ETR_WithFeatures(Body) {
	global Features
	Had := IsSet(Features), Saved := Had ? Features : 0
	try Body.Call()
	finally Features := Had ? Saved : unset
}

; Before the settings are read, no layout is selected: the keys stay native.
_ETR_BeforeSettings() => _ETR_WithFeatures(_ETR_BeforeSettingsBody)
_ETR_BeforeSettingsBody() {
	global Features
	Features := Map("layout", Map("ergopti_variant", _ETR_PlusId(), "emulated_layout", ""))
	AssertEqual(_ETR_PlusId(), ErgoptiLayout_BuiltinVariant(), "control: the live settings are read")
	AssertTrue(ErgoptiLayout_LayoutIsSelected())
	AssertTrue(ErgoptiLayout_PlusIsActive())
	Features := unset
	AssertEqual("", ErgoptiLayout_BuiltinVariant())
	AssertFalse(ErgoptiLayout_LayoutIsSelected(), "nothing is emulated yet")
	AssertFalse(ErgoptiLayout_PlusIsActive())
}
Test("ergopti variant behavior: no layout is selected before the settings are read", _ETR_BeforeSettings)

_ETR_BrokenSettings() {
	for Source in ["layout", 1, Map("layout", _ETR_PlusId()), Map(), Map("layout", Map("ergopti_variant", 1)),
		Map("layout", Map("ergopti_variant", StrTitle(_ETR_PlusId())))]
		AssertFalse(ErgoptiLayout_BuiltinVariant(Source) == _ETR_PlusId() || ErgoptiLayout_BuiltinVariant(Source) == "ergopti",
			"case " . A_Index . " selects no variant")
	AssertEqual("", ErgoptiLayout_BuiltinVariant("layout"), "settings that are no table")
	AssertEqual("", ErgoptiLayout_BuiltinVariant(Map("layout", "x")), "a layout section that is no table")
	AssertEqual("none", ErgoptiLayout_BuiltinVariant(Map()), "an absent section is no variant chosen")
}
Test("ergopti variant behavior: malformed settings select no variant", _ETR_BrokenSettings)

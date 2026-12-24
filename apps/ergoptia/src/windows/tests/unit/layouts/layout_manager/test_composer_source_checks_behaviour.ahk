; unit/layouts/layout_manager/test_composer_source_checks_behaviour.ahk

; ==============================================================================
; MODULE: Layout Composer Source Check Tests (Windows)
; DESCRIPTION:
; What the composer accepts as a layout source, an emulation table and Windows
; DLL images: each refusal by its own reason and both sides of every bound. The
; helpers are those of test_composer_behaviour.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ The source checks =======
; ====================================
; ====================================

_LCB_SourceRefusals() {
	Source := _LCS_Source(), Layout := _LCS_Keylayout()
	Refused(Reason, Source2, Layout2, Label) {
		_LCB_AssertRefused(Reason, () => LayoutComposer_CheckSource(Source2, Layout2), Label)
	}
	Refused("The layout source must be sent as text.", 1, Layout, "a number")
	Refused("The layout source must be sent as text.", Source, 1, "a layout number")
	Refused("The layout source is not valid TOML.", "[layout", Layout, "broken TOML")
	Unknown := "The layout source has an unknown format or version."
	Refused(Unknown, StrReplace(Source, '"ergopti-layout"', '"other"'), Layout, "another format")
	Refused(Unknown, StrReplace(Source, "`nversion = 1`n", "`nversion = 2`n"), Layout, "the next version")
	Refused(Unknown, StrReplace(Source, "`nversion = 1`n", '`nversion = "1"`n'), Layout, "a version written as text")
	Refused("The layout id is not a source identifier.", StrReplace(Source, 'id = "source_fixture"', 'id = "Bad Id"'),
		Layout, "an id with a space")
	Plain := "The compiled layout is not a plain .keylayout."
	Refused(Plain, Source, " " . Layout, "text before the XML declaration")
	Refused(Plain, Source, StrReplace(Layout, "<keyboard", "<!ENTITY x 'y'><keyboard"), "an entity")
	Refused("The compiled layout is not a readable .keylayout: ", Source, '<?xml version="1.0"?><keyboard>', "a cut file")
	Refused("The compiled layout is not named after the source.",
		StrReplace(Source, 'id = "source_fixture"', 'id = "renamed"'), Layout, "another layout")
	Refused("The compiled layout cannot be read: ", Source,
		StrReplace(Layout, '<key code="0" action="a"/>', '<key code="0" action="missing"/>', , , 1), "an undefined action")
}
Test("layout composer behaviour: each refused layout source says which rule it breaks", _LCB_SourceRefusals)

_LCB_SourceBounds() {
	Source := _LCS_Source(), Layout := _LCS_Keylayout()
	Largest := _LCB_PadTo(Source . "`n#", 262144, "x")
	Assert(StrLen(Largest) < 262144, "the fixture has fewer characters than bytes")
	AssertEqual("accepted", _LCB_Refusal(() => LayoutComposer_CheckSource(Largest, Layout)), "the largest source")
	_LCB_AssertRefused("The layout source is larger than 262144 bytes.",
		() => LayoutComposer_CheckSource(Largest . "x", Layout), "one byte more")
	LargestLayout := _LCB_PadTo(Layout, 2097152)
	AssertEqual("accepted", _LCB_Refusal(() => LayoutComposer_CheckSource(Source, LargestLayout)), "the largest layout")
	_LCB_AssertRefused("The compiled layout is larger than 2097152 bytes.",
		() => LayoutComposer_CheckSource(Source, LargestLayout . " "), "one byte more")
}
Test("layout composer behaviour: a source and its layout are accepted up to their exact byte bounds", _LCB_SourceBounds)

_LCB_SourceNames() {
	Check(Literal) => _LCB_Refusal(() => LayoutComposer_CheckSource(
		StrReplace(_LCS_Source(), 'name = "Source Fixture"', "name = " . Literal), _LCS_Keylayout()))
	Reason := "invalid|The layout name is empty, too long or holds control characters."
	Longest := _LCB_Repeat("n", 64)
	AssertEqual("accepted", Check('"' . Longest . '"'), "64 characters")
	AssertEqual(Reason, Check('"' . Longest . 'n"'), "65 characters")
	for Literal in ['""', '"  "', "7", '"A\u001fB"', '"A\u007fB"']
		AssertEqual(Reason, Check(Literal), "refused name " . Literal)
}
Test("layout composer behaviour: a source name is non-blank, at most 64 characters and free of controls", _LCB_SourceNames)

_LCB_SourceInternalName() {
	Renamed := StrReplace(_LCS_Source(), 'id = "source_fixture"', 'id = "renamed"')
	Internal := StrReplace(Renamed, "[exports.macos]", '[exports.macos]`ninternal_name = "source_fixture"')
	Checked := LayoutComposer_CheckSource(Internal, _LCS_Keylayout())
	AssertEqual("source_fixture", Checked["keyboard_name"], "the macOS internal name names the compiled layout")
	AssertEqual("Source Fixture", Checked["name"], "the display name stays the source's")
	AssertEqual("iso", Checked["convention"])
	AssertEqual("renamed", _LayoutComposer_TomlField(Checked["document"], "layout.id"))
}
Test("layout composer behaviour: a source's macOS internal name is the name its compiled layout bears", _LCB_SourceInternalName)

; A preserved import is its own .keylayout, in its own keycode convention.
_LCB_SourceImported() {
	Layout := _LCS_Keylayout()
	Preserved(Text, Convention) => StrReplace(_LCS_Source(), 'id = "source_fixture"', 'id = "imported"')
		. "`n[imported_keylayout]`ntext = " . JsonStringLiteral(Text) . "`nconvention = " . JsonStringLiteral(Convention) . "`n"
	Checked := LayoutComposer_CheckSource(Preserved(Layout, "ansi"), Layout)
	AssertEqual("ansi", Checked["convention"])
	AssertEqual("source_fixture", Checked["keyboard_name"], "the import keeps its own keyboard name")
	_LCB_AssertRefused("The layout is not the source's imported .keylayout.",
		() => LayoutComposer_CheckSource(Preserved(Layout . " ", "ansi"), Layout), "another file")
	_LCB_AssertRefused("The keycode convention is neither iso nor ansi.",
		() => LayoutComposer_CheckSource(Preserved(Layout, "jis"), Layout), "an unknown convention")
}
Test("layout composer behaviour: a preserved import is checked against its own file and convention", _LCB_SourceImported)

_LCB_TomlField() {
	Document := TOML_ParseDocument('[a]`ntext = "x"`ncount = 3`n')
	AssertEqual("x", _LayoutComposer_TomlField(Document, "a.text"))
	AssertEqual(3, _LayoutComposer_TomlField(Document, "a.count", 0))
	AssertEqual("", _LayoutComposer_TomlField(Document, "a.count"), "a number is no text")
	AssertEqual(9, _LayoutComposer_TomlField(Document, "a.text", 9), "a text is no number")
	AssertEqual("none", _LayoutComposer_TomlField(Document, "a.absent", "none"))
}
Test("layout composer behaviour: a source field of another type reads as absent", _LCB_TomlField)

_LCB_EmulationRefusals() {
	Document := TOML_ParseDocument(_LCS_Source())
	Table := _LCS_Emulation()
	Refused(Reason, Text, Label) => _LCB_AssertRefused(Reason, () => LayoutComposer_CheckEmulation(Text, Document), Label)
	Refused("The emulation table must be sent as text.", Map(), "a table")
	Refused("The emulation table is not valid JSON.", "{broken", "broken JSON")
	Refused("The emulation table cannot be performed: ", "{}", "an empty table")
	Refused("The emulation table is not the source's.", StrReplace(Table, '"source_fixture"', '"other"'), "another layout")
	Refused("The emulation table is not compiled for windows.", StrReplace(Table, '"windows"', '"linux"'), "another system")
	Largest := _LCB_PadTo(Table, 262144)
	AssertEqual("source_fixture", LayoutComposer_CheckEmulation(Largest, Document)["layout"], "the largest table")
	Refused("The emulation table is larger than 262144 bytes.", Largest . " ", "one byte more")
}
Test("layout composer behaviour: an emulation table is refused by its own reason and bound", _LCB_EmulationRefusals)

_LCB_NativeDocument(Dll := "kbdmine", LayoutId := "0000040C", Company := "Me") {
	return TOML_ParseDocument('[layout]`nname = "Mine"`n[exports.windows]`ndll_name = "' . Dll . '"`nlayout_id = "'
		. LayoutId . '"`ncompany = "' . Company . '"`n')
}

; An image of Size bytes starting with First and Second.
_LCB_Image(Size, First := 0x4D, Second := 0x5A) {
	Bytes := Buffer(Size, 0)
	NumPut("UChar", First, Bytes, 0)
	if Size > 1
		NumPut("UChar", Second, Bytes, 1)
	return CryptoBase64Encode(Bytes)
}

_LCB_NativePayload(Overrides := 0, Dll := "kbdmine") {
	Dlls := Map("x86", _LCB_Image(2), "wow64", _LCB_Image(3), "x64", _LCB_Image(4), "arm64", _LCB_Image(5))
	if Overrides is Map
		for Arch, Data in Overrides
			Dlls[Arch] := Data
	return Map("dll_name", Dll, "dlls", Dlls)
}

_LCB_NativeAccepted() {
	Native := LayoutComposer_CheckNative(_LCB_NativePayload(), _LCB_NativeDocument())
	AssertEqual("kbdmine", Native["dll"])
	AssertEqual("Mine", Native["text"])
	AssertEqual("040c", Native["lcid"], "the language is the lower half of the layout id, in lower case")
	AssertEqual("Me", Native["company"])
	AssertEqual(4, Native["images"].Count)
	for Arch, Size in Map("x86", 2, "wow64", 3, "x64", 4, "arm64", 5)
		AssertEqual(Size, Native["images"][Arch].Size, Arch . ": the decoded image")
	Largest := LayoutComposer_CheckNative(_LCB_NativePayload(Map("arm64", _LCB_Image(1048576))), _LCB_NativeDocument())
	AssertEqual(1048576, Largest["images"]["arm64"].Size, "1 MiB is the largest image")
	AssertEqual("kbdmines", LayoutComposer_CheckNative(_LCB_NativePayload(0, "kbdmines"),
		_LCB_NativeDocument("kbdmines"))["dll"], "eight characters is the longest DLL name")
}
Test("layout composer behaviour: the Windows images of a source are decoded under the source's own names", _LCB_NativeAccepted)

_LCB_NativeRefusals() {
	Refused(Reason, Payload, Document, Label) => _LCB_AssertRefused(Reason,
		() => LayoutComposer_CheckNative(Payload, Document), Label)
	for Dll in ["Kbdmine", "kbdminess", "1kbd", "kbd-x", "", 5]
		Refused("The DLL name is not a keyboard layout DLL name.", _LCB_NativePayload(0, Dll), _LCB_NativeDocument(), String(Dll))
	Refused("The DLL is not the one the source's exports.windows names.", _LCB_NativePayload(0, "kbdothr"),
		_LCB_NativeDocument(), "another DLL")
	for LayoutId in ["000040c", "00000040c", "0000040g"]
		Refused("The source's exports.windows.layout_id is not eight hexadecimal digits.", _LCB_NativePayload(),
			_LCB_NativeDocument(, LayoutId), LayoutId)
	Refused("The source's exports.windows.company is not one line of text.", _LCB_NativePayload(),
		_LCB_NativeDocument(, , "Me\nYou"), "two lines")
	Refused("The message carries no DLL images.", Map("dll_name", "kbdmine", "dlls", "x"), _LCB_NativeDocument(), "no images")
	Refused("The message carries no DLL images.", Map("dll_name", "kbdmine"), _LCB_NativeDocument(), "no field")
	for Data in ["", 5]
		Refused("The wow64 DLL image is missing.", _LCB_NativePayload(Map("wow64", Data)), _LCB_NativeDocument(), "no wow64")
	Refused("The x64 DLL image is empty or larger than 1 MiB.", _LCB_NativePayload(Map("x64", _LCB_Image(1))),
		_LCB_NativeDocument(), "one byte")
	Refused("The x64 DLL image is empty or larger than 1 MiB.", _LCB_NativePayload(Map("x64", _LCB_Image(1048577))),
		_LCB_NativeDocument(), "1 MiB and one byte")
	Refused("The arm64 DLL image is not a Windows image.", _LCB_NativePayload(Map("arm64", _LCB_Image(4, 0x4E))),
		_LCB_NativeDocument(), "a wrong first byte")
	Refused("The arm64 DLL image is not a Windows image.", _LCB_NativePayload(Map("arm64", _LCB_Image(4, 0x4D, 0x5B))),
		_LCB_NativeDocument(), "a wrong second byte")
}
Test("layout composer behaviour: each refused Windows image or name says which rule it breaks", _LCB_NativeRefusals)

; tests/unit/core/text/toml/read_write_rules/test_array_owned_tables.ahk

; ==============================================================================
; MODULE: TOML Tables Under an Array (Windows)
; DESCRIPTION:
; Replays common/tests/corpus/toml/array_owned_vectors.json through the writer: a
; setting of a table an array of tables owns cannot be written by its path, however
; the array spells its name, and any other one can. The macOS and Linux suites
; replay the corpus through the record scanner their editors write with
; (common/tests/lua/core_text/toml_reader/array_owned_vectors_contract.lua).
; ==============================================================================

#Requires AutoHotkey v2.0

_TAO_Write(Source, Path) {
	Dot := InStr(Path, ".", true, -1)
	return TOML_BuildConfigDocumentCandidate(Source,
		[{ Section: SubStr(Path, 1, Dot - 1), Key: SubStr(Path, Dot + 1), Value: 2 }], [])["content"]
}

_TAO_Replay(Vector) {
	Source := Vector["toml"]
	for Path in Vector["owned"]
		AssertThrows(() => _TAO_Write(Source, Path), Path . " belongs to the array")
	for Path in Vector["rewritable"] {
		Before := TOML_ParseDocument(Source), After := TOML_ParseDocument(_TAO_Write(Source, Path))
		Node := Before, Parts := StrSplit(Path, ".")
		loop Parts.Length - 1
			Node := Node[Parts[A_Index]]
		AssertExact(1, Node["k"], "control: the document holds " . Path)
		Node["k"] := 2
		AssertTrue(TOML_SameValue(Before, After), "only " . Path . " changed")
	}
}

_TAO_Register() {
	global _SharedDir
	Vectors := JsonParse(FileRead(_SharedDir . "\tests\corpus\toml\array_owned_vectors.json", "UTF-8"))["vectors"]
	for Vector in Vectors
		Test("toml array owned: " . Vector["id"], _TAO_Replay.Bind(Vector))
	Test("toml array owned: the corpus holds its cases",
		() => AssertTrue(Vectors.Length >= 8, "got " . Vectors.Length))
}
_TAO_Register()

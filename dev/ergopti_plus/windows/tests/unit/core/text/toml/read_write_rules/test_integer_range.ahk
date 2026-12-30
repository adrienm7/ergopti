; tests/unit/core/text/toml/read_write_rules/test_integer_range.ahk

; ==============================================================================
; MODULE: TOML Integer Range (Windows)
; DESCRIPTION:
; Replays _shared/tests/corpus/toml/integer_range_vectors.json through the typed
; document reader, as the macOS and Linux suites do through their codec
; (_shared/tests/lua/settings/toml_integer_range_vectors_contract.lua): a
; document with an integer past the signed 64-bit range is refused whole and the
; refusal names its line. A hotstring file is the exception on every OS: one bad
; number must not cost the user the other entries of the file.
;
; ROOT CAUSE ENCODED:
; An integer that large was kept as text, so a setting the user wrote as a number
; was silently of another kind, and macOS and Linux refused the same file.
; ==============================================================================

#Requires AutoHotkey v2.0

_TIR_Corpus() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\toml\integer_range_vectors.json", "UTF-8"))
}

; The message of the refusal, "" when the document is read.
_TIR_Refusal(Source, &Document) {
	Document := 0
	try Document := TOML_ParseDocument(Source)
	catch ValueError as Err
		return Err.Message == "" ? "a refusal without a message" : Err.Message
	return ""
}

_TIR_Replay(Vector) {
	Refusal := _TIR_Refusal(Vector["toml"], &Document)
	if Vector.Has("refused_line") {
		AssertContains(Refusal, "line " . Vector["refused_line"] . ":")
		return
	}
	AssertExact("", Refusal, "the document is read")
	if Vector.Has("integer") {
		AssertTrue(Document["n"] is Integer, "an integer is read as one")
		AssertExact(Vector["integer"], String(Document["n"]), "its value")
	}
}

_TIR_Register() {
	Vectors := _TIR_Corpus()["vectors"]
	for Vector in Vectors
		Test("toml integer range: " . Vector["id"], _TIR_Replay.Bind(Vector))
	Test("toml integer range: the corpus holds its cases",
		() => AssertTrue(Vectors.Length >= 30, "got " . Vectors.Length))
}
_TIR_Register()

; The discovery of the additional personal files reads the whole document first:
; it must still admit a file whose one priority is out of range.
_TIR_HotstringFileStaysReadable() {
	Source := "[[s]]`n" . '"aa" = { output = "kept", priority = 99999999999999999999 }' . "`n"
		. '"bb" = { output = "too" }' . "`n"
	AssertContains(_TIR_Refusal(Source, &Document), "line 2:", "a setting document is refused")
	Document := TOML_ParseHotstringDocument(Source, &Records, &Physical)
	AssertExact("too", Document["s"][1]["bb"]["output"], "the other entry is read")
	AssertEqual(2, Records.Length, "both records are listed")
}
Test("toml integer range: a hotstring file keeps its other entries", _TIR_HotstringFileStaysReadable)

_TIR_AdditionalFileIsAdmitted() {
	global ScriptInformation
	Folder := A_Temp . "\ergopti_integer_range_" . DllCall("GetCurrentProcessId", "UInt")
	Saved := ScriptInformation
	ScriptInformation := Saved.Clone()
	DirCreate(Folder)
	try {
		ScriptInformation["PersonalHotstringsDir"] := Folder
		ScriptInformation["PersonalTomlPath"] := Folder . "\personal_hotstrings.toml"
		FileAppend("[[s]]`n" . '"aa" = { output = "kept", priority = 99999999999999999999 }' . "`n"
			. '"bb" = { output = "too" }' . "`n", Folder . "\extra.toml", "UTF-8-RAW")
		Found := PersonalFileControls.Scan()
		AssertEqual(1, Found.Length, "the additional file is found")
		AssertTrue(Found[1]["admitted"], "one bad priority does not refuse the file: " . Found[1].Get("reason", ""))
		AssertEqual(2, Found[1]["count"], "both hotstrings are there")
	} finally {
		ScriptInformation := Saved
		DirDelete(Folder, true)
	}
}
Test("toml integer range: an additional personal file with a bad priority is loaded", _TIR_AdditionalFileIsAdmitted)

; tests/fixtures/core/text/config_guards_body.ahk

; ==============================================================================
; MODULE: Configuration Checks Behind Other Checks
; DESCRIPTION:
; The reader and the writer of the settings file check again what an earlier step
; already ensures. Here that earlier step is made to fail, once for each check.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\stand_ins\stories.ahk
#Include ..\..\..\..\core\text\engine\toml\helpers.ahk
#Include ..\..\..\..\core\text\engine\toml\config_loader.ahk

ManifestFindEntryByPath(Path) => 0
ManifestSections() => []
ManifestFeatures() => []
PerfCount(Name, Count := 1) => 0
UnescapeTomlString(Text) => TOML_UnescapeBasicStringContents(Text)
TomlCoerceValue(Raw) => TOML_CoerceValue(Raw)
GestureBindingId(Kind, Slot) => Kind . "__" . Slot
GestureSlotIds() => Story.Said["slots"]
Counting(Count) => (List := ["left", "right"], List.DefineProp("Length", {get: (Self) => Count}), List)
for Count in [1, 2, 3]
	Story.One("two slots counted " . Count, () => TomlConfigGestureSlotCatalogue()["slots"].Count, Map("slots", Counting(Count)))

; Runs a piece of work while a function answers through another.
During(Function, By, Work) {
	Function.DefineProp("Call", {call: (Self, Values*) => By(Values*)})
	try return Work()
	finally Function.DeleteProp("Call")
}

Expected(Section, Key) => TomlConfigExpectedType(Section, Key, &Entry) . "/" . IsObject(Entry)
for Section in ["hotstrings.personal.mine", "Hotstrings.personal.mine", "x.hotstrings.personal.mine", "hotstrings.other.mine"]
	for Key in ["enabled", "time_activation_seconds", "other"]
		Story.One("type of " . Section . " " . Key, During.Bind(_ConfigTomlDynamicPersonal, (*) => false, Expected.Bind(Section, Key)))

Rows(Found) => During(_TOML_DocumentLookup, (*) => Map("found", true, "value", Found), () => ConfigTomlDecodeSnapshot("[[l]]`na = 1").ArrayRows.Length)
for Name, Found in Map("a list", [1], "a table", Map("a", 1), "a number", 5)
	Story.One("a list of tables found as " . Name, Rows.Bind(Found))

; The kind of the first record is changed after it was read.
Reread(Kind, Self, Source, &Records := 0, &Physical := 0) {
	Document := (Func.Prototype.Call)(Self, Source, &Records, &Physical), Physical[1].Kind := Kind
	return Document
}
Edited(Kind) {
	TOML_ParseDocument.DefineProp("Call", {call: (Self, Source, &Records := 0, &Physical := 0) => Reread(Kind, Self, Source, &Records, &Physical)})
	try return StrReplace(TOML_BuildConfigDocumentCandidate("# note`na = 1`n", [{Section: "", Key: "a", Value: 2}], [])["content"], "`n", "¶")
	finally TOML_ParseDocument.DeleteProp("Call")
}
for Kind in ["trivia", "opaque"]
	Story.One("a record that is " . Kind, Edited.Bind(Kind))

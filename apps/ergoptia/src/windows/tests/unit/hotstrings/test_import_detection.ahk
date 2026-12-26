; tests/unit/hotstrings/test_import_detection.ahk

; ==============================================================================
; MODULE: Import Tool Detection Tests
; DESCRIPTION:
; Replays the Windows cases of _shared/tests/corpus/import_detection/cases.json
; over the shipped catalogue, as the shared Lua module does for macOS and Linux,
; then checks the payload the pages receive and that a failed look-up only
; loses the list.
; ==============================================================================

#Requires AutoHotkey v2.0

; FileExist over the paths of a case: a path exists as itself or as a parent
; folder, and a * at the end matches any name.
_THID_Exists(Paths, Pattern) {
	Prefix := (SubStr(Pattern, -1) == "*") ? SubStr(Pattern, 1, -1) : ""
	for Known in Paths {
		if (Prefix != "" && InStr(Known, Prefix, true) == 1)
			return "A"
		if (Known == Pattern || InStr(Known, Pattern . "\", true) == 1)
			return "A"
	}
	return ""
}

_THID_Vectors() {
	global _SharedDir
	Corpus := JsonParse(FSReadStrict(_SharedDir . "\tests\corpus\import_detection\cases.json"))
	Catalogue := JsonParse(FSReadStrict(_SharedDir . "\" . Identifiers.HotstringImport.SOURCES_FILE))
	Replayed := 0
	for Vector in Corpus["cases"] {
		if (Vector["system"] != "windows")
			continue
		Replayed += 1
		Env := Vector["env"]
		Found := ImportDetection_Find(Catalogue, (Name) => Env.Get(Name, ""), _THID_Exists.Bind(Vector["paths"]))
		AssertEqual(Vector["expected"].Length, Found.Length, Vector["id"] . ": how many tools")
		for Index, Expected in Vector["expected"] {
			AssertEqual(Expected["id"], Found[Index]["id"], Vector["id"] . ": tool")
			AssertEqual(Expected["path"], Found[Index]["path"], Vector["id"] . ": path")
		}
	}
	AssertTrue(Replayed >= 3, "the corpus holds the Windows cases")
}
Test("import detection: the Windows cases of the shared corpus (import-detection)", _THID_Vectors)

_THID_RealFolderAndPattern() {
	Root := A_Temp . "\ergopti_import_detection_" . A_ScriptHwnd . "_" . A_TickCount
	Catalogue := Map("sources", [
		Map("id", "folder", "locations", Map("windows", [Map("base", "APPDATA", "segments", ["tool", "data"])])),
		Map("id", "pattern", "locations", Map("windows", [Map("base", "APPDATA", "segments", ["names", "acor_*"])])),
		Map("id", "absent", "locations", Map("windows", [Map("base", "APPDATA", "segments", ["names", "none_*"])]))
	])
	DirCreate(Root . "\tool\data"), DirCreate(Root . "\names")
	try {
		FileAppend("", Root . "\names\acor_fr-FR.dat")
		Found := ImportDetection_Find(Catalogue, (Name) => Root)
		AssertEqual(2, Found.Length, "FileExist answers for a folder and for a pattern")
		AssertEqual(Root . "\tool\data", Found[1]["path"])
		AssertEqual(Root . "\names", Found[2]["path"], "a pattern names the folder to choose")
	} finally DirDelete(Root, true)
}
Test("import detection: a real folder and a real pattern (import-detection)", _THID_RealFolderAndPattern)

_THID_PayloadIsJson() {
	Payload := JsonParse(ImportDetection_PayloadJson(
		(*) => [Map("id", "espanso", "path", 'C:\Users\ana "x"\match')]))
	AssertEqual("espanso", Payload[1]["id"])
	AssertEqual('C:\Users\ana "x"\match', Payload[1]["path"])
	AssertEqual("[]", ImportDetection_PayloadJson((*) => []))
	AssertEqual("[]", ImportDetection_PayloadJson((*) => _THID_Throw()), "a failed look-up only loses the list")
	AssertTrue(JsonParse(ImportDetection_PayloadJson()) is Array, "the real look-up answers an array")
}
; The log says how many tools were found or why none could be, never which.
_THID_Told() {
	Told := []
	Log(Level) => (Tag, Text, Values*) => Told.Push(Level . " " . Tag . ": " . Format(Text, Values*))
	Two := (*) => [Map("id", "a", "path", "C:\1"), Map("id", "b", "path", "C:\2")]
	Payloads := []
	_HUI_With([[LoggerInfo, Log("INFO")], [LoggerError, Log("ERROR")]],
		() => Payloads.Push(ImportDetection_PayloadJson(Two), ImportDetection_PayloadJson((*) => _THID_Throw())))
	AssertExact("INFO Hotstrings: Import sources found on this computer: 2. | ERROR Hotstrings: The installed import sources could not be looked up: no disk.", _HUI_Join(Told, " | "))
	AssertEqual("2 b", JsonParse(Payloads[1]).Length . " " . JsonParse(Payloads[1])[2]["id"])
}
Test("import detection: the log counts the tools found or says what failed (import-detection)", _THID_Told)
_THID_Throw() {
	throw Error("no disk")
}
Test("import detection: the page receives a JSON array (import-detection)", _THID_PayloadIsJson)

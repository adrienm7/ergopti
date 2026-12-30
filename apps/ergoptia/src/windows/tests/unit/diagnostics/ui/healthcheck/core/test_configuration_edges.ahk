; tests/unit/diagnostics/ui/healthcheck/core/test_configuration_edges.ahk

; ==============================================================================
; MODULE: Configuration Row Edge Tests
; DESCRIPTION:
; The configuration section at its edges: characters written on two units, numbers
; too long or too large, tables, the order of the rows and files that cannot be
; read.
; ==============================================================================

#Requires AutoHotkey v2.0

_HCGE_Texts() {
	AssertEqual(1, _HCConfig_CharacterCount(Chr(0x10000)), "the first character on two units")
	AssertEqual(2, _HCConfig_CharacterCount("a" . Chr(0x103FF)))
	AssertEqual("9007199254740993", _HCConfig_NumberText(9007199254740993), "a whole number keeps its digits")
	AssertEqual("1.7e+308", _HCConfig_NumberText(1.7e308), "the largest number told")
	AssertEqual("", _HCConfig_NumberText(1.75e308))
	Nothing(Value) => (Row := _HCConfig_Reduce("p", Value, 0), Type(Row) . (Row is Map ? "" : Row))
	AssertEqual("Integer0", Nothing(1.75e308))
	AssertEqual("Integer0", Nothing(Map()), "a table is no setting")
	AssertEqual("Map", Nothing(1))
}
Test("configuration: long texts and numbers are told exactly (configuration-values)", _HCGE_Texts)

_HCGE_Feature(Path, Default := 0) {
	return Map("path", Path, "platforms", ["ahk"], "default", Default)
}
_HCGE_Rows() {
	Features := [_HCGE_Feature("b"), _HCGE_Feature("B"), _HCGE_Feature("mutated"), _HCGE_Feature("table"),
		_HCGE_Feature("same", 1), _HCGE_Feature("a")]
	Document := Map("b", 1, "B", 2, "mutated", 3, "table", Map("x", 1), "same", 1, "a", 4)
	Said := ""
	for Row in HealthCheck_ConfigurationRows(Features, Document, "windows", 10)
		Said .= Row["setting"] . "=" . Row["value"] . " "
	AssertEqual("B=2 a=4 b=1 mutated=3 ", Said, "capitals first, as the other drivers sort, and no table")
	AssertEqual("Unknown diagnostics driver: amiga",
		_LXO_Message(HealthCheck_ConfigurationRows.Bind(Features, Document, "amiga", 10)))
	AssertEqual("Unknown configuration file: elsewhere", _LXO_Message(_HCConfig_PathOf.Bind("elsewhere")))
}
Test("configuration: the changed settings are sorted as on the other systems (configuration-rows)", _HCGE_Rows)

_HCGE_Files() {
	Dir := _LEX_Folder("configuration")
	try {
		FileAppend("a = 1`n", Dir . "layers", "UTF-8-RAW")
		Broken := FileOpen(Dir . "config", "w")
		Broken.WriteUChar(0xFF), Broken.Close()
		DirCreate(Dir . "folder")
		Read := HealthCheck_ConfigurationFiles(["layers", "config", "folder", "absent", "defaults"], (Id) => Dir . Id)
		States := ""
		for Item in Read["items"]
			States .= Item["id"] . "=" . Item["state"] . " "
		AssertEqual("layers=ok config=unreadable folder=unreadable absent=missing defaults=ok ", States)
		AssertTrue(Read["document"] is Integer && Read["document"] = 0,
			"another file's text is never taken for the settings")
	} finally DirDelete(Dir, true)
}
Test("configuration: a file that cannot be read is told and gives no settings (configuration-files)", _HCGE_Files)

; The layers file is held by another program, then the settings raise when read.
_HCGE_Held() {
	Dir := _LEX_Folder("configuration-held")
	Read(Ids*) => HealthCheck_ConfigurationFiles(Ids, (Id) => Dir . Id)
	try {
		for Name in ["layers", "config"]
			FileAppend("a = 1`n", Dir . Name, "UTF-8-RAW")
		Held := FileOpen(Dir . "layers", "r-rwd")
		try AssertEqual("unreadable", Read("layers")["items"][1]["state"], "another program holds the file")
		finally Held.Close()
		Answer := _LXO_With(FSReadUtf8Exact, _CWRU_Throw.Bind("no read"), Read.Bind("layers", "config"))
		AssertEqual("ok", Answer["items"][1]["state"])
		AssertEqual("unreadable", Answer["items"][2]["state"])
		AssertEqual("Integer", Type(Answer["document"]), "the layers are never taken for the settings")
	} finally DirDelete(Dir, true)
}
Test("configuration: a file another program holds is told unreadable (configuration-held)", _HCGE_Held)

_HCGE_FailedBody() {
	Snapshot := Map("probes", Map(), "sections", Map())
	Overrides := Map("path_of", _CWRU_Throw.Bind("no path"))
	AssertEqual(false, HealthCheck_CompleteConfiguration(Snapshot, HealthCheck_Config()["schema"], Overrides))
	AssertContains(_ENR_Logged(), "[Healthcheck] The configuration could not be collected: no path")
	AssertEqual("error", Snapshot["probes"]["configuration"]["state"])
}
Test("configuration: a collection that fails is logged (configuration-failed)", _LEX_Isolated.Bind(_HCGE_FailedBody))

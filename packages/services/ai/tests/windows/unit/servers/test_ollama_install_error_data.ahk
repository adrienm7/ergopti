; tests/unit/ai/servers/test_ollama_install_error_data.ahk

; ==============================================================================
; MODULE: Managed Ollama Install Error Data
; DESCRIPTION:
; Refuses each malformed part of the install-error data file by name, reads the
; first matching class of an evidence line, and holds the free-space rule at
; its boundary. Only scratch files are written; no volume is changed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ The Data File =======
; ================================
; ================================

/** A minimal admitted data file, its parts replaceable one at a time. */
_LOIE_Text(Changes := 0) {
	Parts := Map("schema_version", "1", "unmatched", '"other"',
		"messages", '{"full":"ollama.install_error.full","other":"ollama.install_error.other_cause"}',
		"pull", '{"no_space":"full","dns":"offline"}',
		"pull_messages", '{"full":"ollama.pull_error.full","offline":"ollama.pull_error.offline"}',
		"pull_levels", '{"full":"error","offline":"info"}',
		"classes", '[["disk","full"],["disk is","other"]]')
	if Changes is Map
		for Name, Value in Changes
			Parts[Name] := Value
	Text := ""
	for Name, Value in Parts
		if Value != ""
			Text .= (Text == "" ? "{" : ",") . '"' . Name . '":' . Value
	return Text . "}"
}

/** Reads Text as a data file. */
_LOIE_Read(Text) {
	Path := A_Temp . "\ergopti_loie_" . A_TickCount . "_" . Random(1000, 999999) . ".json"
	FileAppend(Text, Path, "UTF-8-RAW")
	try return LLM_OllamaInstallErrors(Path)
	finally FileDelete(Path)
}

_LOIE_Refused(Body, Kind, Message, Extra := "") {
	Caught := 0
	try Body.Call()
	catch Any as Err
		Caught := Err
	AssertTrue(Caught is Kind, "refused: " . Message)
	AssertEqual(Message, Caught.Message)
	AssertEqual(Extra, Caught.Extra)
	return Caught
}

_LOIE_Malformed() {
	Name := "ollama_install_errors.json "
	for Row in [["schema_version", ["", "0", "2", '"x"'], "is malformed."],
			["messages", ["", "[]", "1"], "is malformed."],
			["classes", ["", "{}", "[]", '"x"'], "is malformed."],
			["unmatched", ["", "1", '"absent"', '""'], "names no message for its unmatched class."],
			["messages", ['{"other":1}', '{"other":"ollama.install_error."}', '{"other":"ollama.pull_error.other"}',
				'{"other":"ollama.install_error.Other"}', '{"other":"ollama.install_error.other2"}',
				'{"other":"x ollama.install_error.other"}', '{"other":"ollama_install_error.other"}'], "message of other is malformed."],
			["pull", ["", "[]"], "names no pull classes."],
			["pull_messages", ["", "[]"], "names no pull classes."],
			["pull_levels", ["", "[]"], "names no pull classes."],
			["pull_messages", ['{"full":1}', '{"full":"ollama.install_error.full"}', '{"full":"ollama.pull_error."}',
				'{"full":"ollama.pull_error.full2"}', '{"full":"a ollama.pull_error.full"}'], "pull message of full is malformed."],
			["pull_messages", ['{"":"ollama.pull_error.full"}'], "pull message of  is malformed."],
			["pull_levels", ['{"offline":"info"}', '{"full":"warn","offline":"info"}', '{"full":1,"offline":"info"}',
				'{"full":"","offline":"info"}'], "pull level of full is malformed."],
			["pull", ['{"dns":1}', '{"dns":"absent"}', '{"dns":"other"}'], "pull class dns is malformed."],
			["pull", ['{"":"full"}'], "pull class  is malformed."],
			["classes", ['["disk"]', '[["disk"]]', '[["disk","full","more"]]', '[[1,"full"]]', '[["","full"]]',
				'[["Disk","full"]]', '[["disk",1]]', '[["disk","absent"]]', '[{"disk":"full"}]'], "class row 1 is malformed."],
			["classes", ['[["disk","full"],["Disk","full"]]'], "class row 2 is malformed."]]
		for Value in Row[2]
			_LOIE_Refused(_LOIE_Read.Bind(_LOIE_Text(Map(Row[1], Value))), ValueError, Name . Row[3])
	_LOIE_Refused(() => _LOIE_Read("[]"), ValueError, Name . "is malformed.")
}
Test("managed install errors: each malformed part of the data file is named (ollama-install-error-data)", _LOIE_Malformed)

_LOIE_Loaded() {
	Shared := LLM_OllamaInstallErrors()
	Read := _LOIE_Read(_LOIE_Text())
	AssertEqual("ollama.install_error.full", Read["messages"]["full"])
	AssertEqual("other", Read["unmatched"])
	AssertEqual(2, Read["classes"].Length)
	AssertEqual(true, LLM_OllamaInstallErrors() == Shared, "another file never replaces the shared one")
	AssertEqual("unknown", Shared["unmatched"], "which is read once")
}
Test("managed install errors: the shared data file is read once (ollama-install-error-data)", _LOIE_Loaded)





; ===============================
; ===============================
; ======= 2/ Class Lookup =======
; ===============================
; ===============================

_LOIE_Classes() {
	Data := _LOIE_Read(_LOIE_Text())
	AssertEqual("full", LLM_OllamaInstallErrorClass("The DISK IS gone", Data), "the first matching row wins, whatever the case")
	AssertEqual("other", LLM_OllamaInstallErrorClass("", Data))
	AssertEqual("other", LLM_OllamaInstallErrorClass("dis k", Data))
	AssertEqual("unknown", LLM_OllamaInstallErrorClass("The disk is gone"), "the shared classes are the default")
	; Needles are compared as written: the evidence alone is lowercased.
	AssertEqual("other", LLM_OllamaInstallErrorClass("DISK", Map("classes", [["DISK", "full"]], "unmatched", "other")))
	for Value in [1, 0, {}]
		_LOIE_Refused(LLM_OllamaInstallErrorClass.Bind(Value, Data), TypeError, "Install failure evidence must be a string.")
	AssertEqual("offline", LLM_OllamaPullInstallClass("dns", Data))
	AssertEqual("full", LLM_OllamaPullInstallClass("no_space", Data))
	AssertEqual("", LLM_OllamaPullInstallClass("timeout", Data))
	AssertEqual("disk_full", LLM_OllamaPullInstallClass("no_space"), "the shared classes are the default")
	for Value in [1, 0, {}]
		_LOIE_Refused(LLM_OllamaPullInstallClass.Bind(Value, Data), TypeError, "A pull class must be a string.")
	AssertEqual("ollama.install_error.permission", LLM_OllamaInstallErrorKey("permission"))
	AssertEqual("ollama.pull_error.offline", LLM_OllamaPullInstallKey("offline"))
	AssertEqual("info", LLM_OllamaPullInstallLevel("offline"))
	AssertEqual("error", LLM_OllamaPullInstallLevel("disk_full"))
	for Row in [[LLM_OllamaInstallErrorKey, "Unknown Ollama install error class."],
			[LLM_OllamaPullInstallKey, "No pull message for this Ollama install error class."],
			[LLM_OllamaPullInstallLevel, "No pull level for this Ollama install error class."]] {
		Caught := _LOIE_Refused(Row[1].Bind("absent"), ValueError, Row[2], "absent")
		AssertEqual(Row[1].Name, Caught.What, "the refusal names the lookup")
	}
}
Test("managed install errors: a class, its key and its level are looked up or refused (ollama-install-error-data)", _LOIE_Classes)





; =============================
; =============================
; ======= 3/ Free Space =======
; =============================
; =============================

_LOIE_Fits() {
	AssertEqual(false, LLM_OllamaInstallFits(100, 20, 3, 122))
	AssertEqual(true, LLM_OllamaInstallFits(100, 20, 3, 123), "the exact room is enough")
	AssertEqual(true, LLM_OllamaInstallFits(100, 20, 3, 124))
	AssertEqual(true, LLM_OllamaInstallFits(0, 0, 0, 0))
	for Index in [1, 2, 3, 4]
		for Value in [-1, "1", 1.0, ""] {
			Values := [5, 5, 5, 50]
			Values[Index] := Value
			_LOIE_Refused(LLM_OllamaInstallFits.Bind(Values*), ValueError, "Free-space inputs must be non-negative integers.")
		}
}
Test("managed install errors: the free-space rule holds at its exact boundary (ollama-install-free-space)", _LOIE_Fits)

_LOIE_FreeBytes() {
	; Windows' own answer in mebibytes; another program may use the volume meanwhile.
	Near(Path, Label) {
		Expected := DriveGetSpaceFree(SubStr(A_Temp, 1, 3))
		Actual := LLM_OllamaInstallFreeBytes(Path)
		AssertTrue(Actual is Integer && Abs(Actual // 1048576 - Expected) <= Max(64, Expected // 20), Label . ": " . Actual)
	}
	File := A_Temp . "\ergopti_loie_file_" . A_TickCount
	Near(A_Temp, "an existing folder")
	Near(A_Temp . "\\\", "a trailing separator")
	Near(SubStr(A_Temp, 1, 3), "a volume root")
	Near(A_Temp . "\ergopti_absent\a\b\c", "folders to be created")
	FileAppend("x", File)
	try Near(File . "\below", "a file is no folder")
	finally FileDelete(File)
	for Path in ["", 0, 5, "relative\path", "C:", "C:relative", "\\server\share", "C:/x", "1:\x"]
		_LOIE_Refused(LLM_OllamaInstallFreeBytes.Bind(Path), ValueError, "Free space needs an absolute local path.")
	Letter := ""
	for Candidate in ["Q", "R", "S", "T", "U", "V", "W", "X"]
		if !InStr(DriveGetList(), Candidate)
			Letter := Candidate
	AssertTrue(Letter != "", "this computer has a free drive letter")
	Caught := 0
	try LLM_OllamaInstallFreeBytes(Letter . ":\ollama\deep")
	catch OSError as Err
		Caught := Err
	AssertTrue(IsObject(Caught), "a volume that is not there has no free space")
	AssertEqual("No existing folder holds the managed root.", Caught.Message)
}
Test("managed install errors: free space is read from the nearest existing folder (ollama-install-free-space)", _LOIE_FreeBytes)

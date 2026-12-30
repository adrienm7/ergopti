; tests/unit/ai/servers/managed/test_managed_owner_edges.ahk

; ==============================================================================
; MODULE: Managed Ollama Owner Edges (Windows)
; DESCRIPTION:
; What the install's file owner publishes twice or never, what its error table
; admits, and what an uninstall removes. The rigs are those of
; test_ollama_install_files_admission.ahk and test_ollama_uninstall_ports.ahk.
;
; ROOT CAUSE ENCODED:
; An operation published before its helper is gone frees the folder under a
; running process; a link followed by an uninstall removes files that were never
; its own.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ File Owner =======
; =============================
; =============================

_MOE_PublicationBarriers() {
	; Each thing still owed holds the publication back.
	Rows := [["another operation", (Rig, Record) => Rig.Port.Record := Record.Clone()], ["a construction", (Rig, Record) => Record["building"] := true],
		["a task", (Rig, Record) => Record["task"] := {}], ["no ending", (Rig, Record) => Record["terminal"] := 0],
		["a publication under way", (Rig, Record) => Record["physical_busy"] := true]]
	for Row in Rows {
		Rig := _NFP_Rig()
		Rig.Acknowledge := false
		Rig.Run()
		Rig.Done.Call(0, "", "")
		Record := Rig.Port.Record, Seen := Rig.Evidence.Length
		Rig.Acknowledge := true
		Row[2].Call(Rig, Record)
		AssertEqual(false, Rig.Port._PublishPhysical(Record), Row[1])
		AssertEqual(Seen, Rig.Evidence.Length, Row[1] . " shows no evidence")
	}
}
Test("managed owner edges: nothing is published while something is owed", _MOE_PublicationBarriers)

_MOE_AcknowledgedOnce() {
	; The source's own check can come back to the port before the result is told.
	Rig := _NFP_Rig()
	Rig.Run()
	Rig.OnCurrent := (Count) => Rig.Evidence.Length ? (Rig.DeleteProp("OnCurrent"), Rig.Port.Cancel()) : 0
	Rig.Done.Call(0, "", "")
	AssertEqual(1, Rig.Evidence.Length, "the files are handed over once")
	AssertEqual(0, Rig.Results.Length, "a canceled operation tells no result")
	AssertEqual(false, Rig.Port.HasOwner())
}
Test("managed owner edges: evidence already accepted is not shown again", _MOE_AcknowledgedOnce)

_MOE_Owns() {
	Rig := _NFP_Rig()
	Rig.Run()
	Record := Rig.Port.Record
	AssertEqual(true, Rig.Port._Owns(Record))
	AssertEqual(false, Rig.Port._Owns(Record.Clone()), "a copy owns nothing")
	Rig.Done.Call(0, "", "")
	AssertEqual(false, Rig.Port._Owns(Record), "nor does an operation that ended")
}
Test("managed owner edges: an operation is told from its copy", _MOE_Owns)





; ==============================
; ==============================
; ======= 2/ Error Table =======
; ==============================
; ==============================

; Admits the shared table once Change has edited its decoded text.
_MOE_Table(Change) {
	global _SharedDir
	Path := _SharedDir . "\ai\data\ollama_install_errors.json"
	Data := JsonParse(FileRead(Path, "UTF-8"))
	Change.Call(Data)
	Seen := "admitted"
	_LTSO_With([[JsonParse, (*) => Data]], _Load)
	return Seen
	_Load() {
		try LLM_OllamaInstallErrors(Path)
		catch as Err
			Seen := Err.Message
	}
}

_MOE_Without(Name, Data) {
	Data.Delete(Name)
}
_MOE_Adds(Section, Key, Value, Data) {
	Data[Section][Key] := Value
}
_MOE_AddsLevel(Level, Data) {
	Data["pull_messages"]["new"] := "ollama.pull_error.a", Data["pull_levels"]["new"] := Level
}
_MOE_Rows(Row, Data) {
	Data["classes"] := [Row]
}

_MOE_TableRules() {
	Malformed := "ollama_install_errors.json is malformed.", Unmatched := "ollama_install_errors.json names no message for its unmatched class."
	Pulls := "ollama_install_errors.json names no pull classes."
	Said(Text) => "ollama_install_errors.json " . Text . " is malformed."
	AssertEqual("admitted", _MOE_Table((*) => 0), "the shipped table")
	for Name in ["schema_version", "messages", "classes"]
		AssertEqual(Malformed, _MOE_Table(_MOE_Without.Bind(Name)), "without " . Name)
	AssertEqual(Malformed, _MOE_Table((Data) => Data["schema_version"] := 2))
	AssertEqual(Malformed, _MOE_Table((Data) => Data["classes"] := []))
	AssertEqual(Unmatched, _MOE_Table((Data) => Data.Delete("unmatched")))
	AssertEqual(Unmatched, _MOE_Table((Data) => Data["unmatched"] := "nobody"))
	for Name in ["pull", "pull_messages", "pull_levels"]
		AssertEqual(Pulls, _MOE_Table(_MOE_Without.Bind(Name)), "without " . Name)
	for Key in [5, "ollama.install_error.", "xollama.install_error.a", "ollama.install_error.A"]
		AssertEqual(Said("message of new"), _MOE_Table(_MOE_Adds.Bind("messages", "new", Key)), "message " . Key)
	for Key in [5, "ollama.pull_error.", "xollama.pull_error.a", "ollama.pull_error.A"]
		AssertEqual(Said("pull message of new"), _MOE_Table(_MOE_Adds.Bind("pull_messages", "new", Key)), "pull message " . Key)
	AssertEqual(Said("pull message of "), _MOE_Table((Data) => Data["pull_messages"][""] := "ollama.pull_error.a"))
	AssertEqual(Said("pull level of new"), _MOE_Table((Data) => Data["pull_messages"]["new"] := "ollama.pull_error.a"), "a message without a level")
	for Level in ["warn", "", 5]
		AssertEqual(Said("pull level of new"), _MOE_Table(_MOE_AddsLevel.Bind(Level)), "level " . Level)
	for Class in [5, "nobody"]
		AssertEqual(Said("pull class new"), _MOE_Table(_MOE_Adds.Bind("pull", "new", Class)), "pull class " . Class)
	AssertEqual(Said("pull class "), _MOE_Table((Data) => (Data["pull"][""] := _MOE_AnyKey(Data["pull_messages"]))))
	for Row in [5, ["x"], ["x", "unknown", "y"], [5, "unknown"], ["", "unknown"], ["X", "unknown"], ["x", 5], ["x", "nobody"]]
		AssertEqual(Said("class row 1"), _MOE_Table(_MOE_Rows.Bind(Row)), "class row " . A_Index)
	AssertEqual("admitted", _MOE_Table((Data) => Data["classes"] := [["x", "unknown"]]))
}
_MOE_AnyKey(Items) {
	for Key in Items
		return Key
}
Test("managed owner edges: each wrong field of the error table is named", _MOE_TableRules)

_MOE_FreeBytes() {
	Asked := []
	Answer(Self, Name, Values*) {
		Asked.Push(Values[2])
		NumPut("Int64", 77, Values[4])
		return 1
	}
	_LTSO_With([[DllCall, Answer]], () => AssertEqual(77, LLM_OllamaInstallFreeBytes(A_Temp . "\not-there\deeper\")))
	AssertEqual(1, Asked.Length)
	AssertEqual(A_Temp . "\", Asked[1], "the nearest folder that exists is asked")
	_LTSO_With([[DllCall, Answer]], () => LLM_OllamaInstallFreeBytes(A_Temp . "\"))
	AssertEqual(A_Temp . "\", Asked[2], "a trailing separator is not doubled")
	_LTSO_With([[FileExist, (*) => ""]], () => AssertEqual("No existing folder holds the managed root.",
		_NFP_Caught(() => LLM_OllamaInstallFreeBytes("C:\a\b"), "a volume that is not there").Message))
	for Path in [5, "", "a\b", "\\server\share", "xC:\a"]
		AssertEqual("Free space needs an absolute local path.", _NFP_Caught(LLM_OllamaInstallFreeBytes.Bind(Path), "path " . Path).Message)
}
Test("managed owner edges: free space is read on the nearest folder", _MOE_FreeBytes)





; ============================
; ============================
; ======= 3/ Uninstall =======
; ============================
; ============================

_MOE_AnsweredThenThrew() {
	Rig := _LOUN_Ports(), Rig.Map["stop"] := (Done) => (Done.Call(false), _NFS_Throw("stop broke"))
	AssertEqual("stop broke", _NFP_Caught(() => Rig.Run(false), "a step that broke").Message)
	AssertEqual(1, Rig.Results.Length, "an uninstall that ended is not ended again")
	AssertEqual("stop", Rig.Results[1]["step"])
}
Test("managed owner edges: an uninstall ends once", _MOE_AnsweredThenThrew)

_MOE_NestedLink() {
	Root := _OllamaUninstallScratchRoot(), Answers := [], Lines := []
	; The walk names each file in full, whatever short folder (RUNNER~1) holds it.
	Blob := ""
	loop files Root . "\models\blobs\sha256-ab"
		Blob := A_LoopFileFullPath
	AssertTrue(Blob != "", "the link's file is there")
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		_LTSO_With([[_LLM_OllamaUninstallIsLink, (*) => A_LoopFileFullPath == Blob]],
			() => _LLM_OllamaUninstallRemoveFiles(true, (Ok) => Answers.Push(Ok), Root))
		AssertEqual(1, Answers.Length)
		AssertEqual(false, Answers[1], "one link, however deep, refuses the removal")
		AssertTrue(FileExist(Root . "\receipt.json") != "", "and nothing is removed")
		AssertEqual(1, _LPP_LinesWith(Lines, "ERROR", "A link sits in the app's Ollama folder (" . Blob . ")"))
	} finally {
		LoggerClearTestSink()
		DirDelete(Root, true)
	}
}
Test("managed owner edges: a link deep in the folder refuses the uninstall", _MOE_NestedLink)

_MOE_RootKept() {
	; A file that appeared during the removal is not taken with the folder.
	Root := _OllamaUninstallScratchRoot(), Answers := [], Calls := []
	try {
		_LTSO_With([[DirDelete, (Self, Path, Recurse := false) => Calls.Push([Path, Recurse])]],
			() => _LLM_OllamaUninstallRemoveFiles(true, (Ok) => Answers.Push(Ok), Root))
		AssertEqual(Root, Calls[Calls.Length][1])
		AssertEqual(false, Calls[Calls.Length][2], "the folder goes only once it is empty")
	} finally DirDelete(Root, true)
}
Test("managed owner edges: an uninstall empties its folder before removing it", _MOE_RootKept)

_MOE_RootAbsent() {
	Answers := []
	_LLM_OllamaUninstallRemoveFiles(true, (Ok) => Answers.Push(Ok), A_Temp . "\moe-not-there")
	AssertEqual(1, Answers.Length)
	AssertEqual(true, Answers[1], "a folder already gone is uninstalled")
}
Test("managed owner edges: a folder already gone needs nothing", _MOE_RootAbsent)

Test("managed owner edges: a replaced receiver is freed outside the lock", () => _LROE_FreedOutside(_NFP_Rig().Port))

_MOE_FinishedOnce() {
	Told := []
	Sequence := _LLM_OllamaUninstallSequence(true, Map(), (Result) => Told.Push(Result))
	AssertEqual(true, Sequence._Finish(true, ""))
	AssertEqual(false, Sequence._Finish(true, "stop"), "an uninstall ends once")
	AssertEqual(1, Told.Length)
}
Test("managed owner edges: an uninstall ends once", _MOE_FinishedOnce)

_MOE_UnreadableDisk() {
	Caught := 0
	_AAG_WithFn(DllCall, (*) => 0, _Ask)
	_Ask() {
		try LLM_OllamaInstallFreeBytes("C:\")
		catch OSError as Err
			Caught := Err
	}
	AssertTrue(IsObject(Caught), "an unreadable disk is no empty disk")
	AssertEqual("LLM_OllamaInstallFreeBytes", Caught.What, "the failure names what asked")
	AssertEqual("GetDiskFreeSpaceExW", Caught.Extra)
}
Test("managed owner edges: a disk that cannot be read is told by name", _MOE_UnreadableDisk)

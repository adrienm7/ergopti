; unit/layouts/layout_manager/test_source_store_operations_behaviour.ahk

; ==============================================================================
; MODULE: Layout Source Store Operation Tests (Windows)
; DESCRIPTION:
; What a save, a reopening, a download and the Studio documents leave on the
; disk, and what each failure reports. The in-memory disk and the helpers are
; those of test_source_store_behaviour.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Saving, reopening =======
; ====================================
; ====================================

_LSB_SaveWrites() {
	Settings := SourceStore_SharedSettings()
	Folder := _LSB_Folder()
	Disk := Map(), Trace := []
	Save(Payload) {
		Trace.Length := 0
		return SourceStore_Save(Settings, "C:\cfg\", Payload, _LSB_Ports(Disk, Trace))
	}
	Result := Save(Map("filename", "mine.toml", "text", "a", "compiled", Map("keylayout", "k")))
	AssertEqual(1, Result["ok"])
	AssertEqual("", Result["code"])
	AssertEqual(Folder . "mine.toml", Result["detail"])
	AssertEqual("mine.toml", Result["filename"])
	; The pointer goes last: it never names a source whose compiled form was not kept.
	AssertEqual("write " . Folder . "mine.toml|write " . Folder . "mine.compiled.json|write " . Folder . "last_source",
		_LCC_Join(Trace))
	AssertEqual('{"format":"compiled-layout-source","version":1,"keylayout":"k"}', Disk[Folder . "mine.compiled.json"])
	Save(Map("filename", "mine.toml", "text", "b"))
	AssertEqual("write " . Folder . "mine.toml|delete " . Folder . "mine.compiled.json|write " . Folder . "last_source",
		_LCC_Join(Trace), "the compiled form of the older text is removed")
	Save(Map("filename", "mine.toml", "text", "c"))
	AssertEqual("write " . Folder . "mine.toml|write " . Folder . "last_source", _LCC_Join(Trace), "nothing stale to remove")
	Save(Map("filename", "mine.keylayout", "text", "k"))
	AssertEqual("write " . Folder . "mine.keylayout", _LCC_Join(Trace), "an export is written alone")
	Refused := Save(Map("filename", "mine.keylayout", "text", "k", "compiled", Map("refused", 1)))
	AssertEqual("only a layout source carries a compiled form", Refused["detail"])
	AssertEqual("source_invalid_file", Refused["code"])
	AssertEqual("", Refused["filename"])
	AssertEqual("the compiled form is not a table",
		Save(Map("filename", "mine.toml", "text", "d", "compiled", 5))["detail"])
	AssertEqual(0, Trace.Length, "a refused file writes nothing")
	AssertEqual("c", Disk[Folder . "mine.toml"])
}
Test("layout source store behaviour: a save writes the source, its compiled form, then the pointer", _LSB_SaveWrites)

_LSB_SaveFailures() {
	Settings := SourceStore_SharedSettings()
	Folder := _LSB_Folder()
	Save(FailingPath, Payload, Disk := 0, Overrides := 0) {
		Trace := []
		Ports := _LSB_Ports(Disk is Map ? Disk : Map(), Trace)
		Write := Ports["write"]
		Ports["write"] := (Path, Text) => Path == FailingPath ? _LSB_Raise("full: " . Path) : Write(Path, Text)
		if Overrides is Map
			for Name, Port in Overrides
				Ports[Name] := Port
		Result := SourceStore_Save(Settings, "C:\cfg\", Payload, Ports)
		AssertFalse(Result["ok"])
		AssertEqual("write_failed", Result["code"])
		AssertEqual("mine.toml", Result["filename"])
		return Result["detail"] . "|" . Trace.Length
	}
	Compiled := Map("filename", "mine.toml", "text", "a", "compiled", Map("refused", 1))
	AssertEqual("full: " . Folder . "mine.toml|0", Save(Folder . "mine.toml", Compiled))
	AssertEqual("full: " . Folder . "mine.compiled.json|1", Save(Folder . "mine.compiled.json", Compiled))
	AssertEqual("full: " . Folder . "last_source|2", Save(Folder . "last_source", Compiled))
	Stale := Map(Folder . "mine.compiled.json", "old")
	AssertEqual("cannot delete " . Folder . "mine.compiled.json|1",
		Save("", Map("filename", "mine.toml", "text", "a"), Stale, Map("delete", (Path) => false)))
}
Test("layout source store behaviour: a save that fails at any of its writes says which one and stops", _LSB_SaveFailures)

_LSB_Reopen() {
	Settings := SourceStore_SharedSettings()
	Folder := _LSB_Folder()
	Open(Disk, Reads := 0) => SourceStore_Open(Settings, "C:\cfg\", _LSB_Ports(Disk, , Reads))
	AssertEqual(1, Open(Map()).Count, "a first opening has only its folder")
	Reads := Map()
	Opened := Open(Map(Folder . "last_source", "mine.toml `t`r`n", Folder . "mine.toml", ""), Reads)
	AssertEqual("mine.toml", Opened["filename"], "the pointer's line end is no part of the name")
	AssertEqual("", Opened["text"], "an empty source reopens")
	AssertEqual(82, Reads[Folder . "last_source"], "the pointer is a name and its line end")
	AssertEqual(4194304, Reads[Folder . "mine.toml"])
	for Name in ["", "mine.keylayout", "layers.toml", "Mine.toml"] {
		Disk := Map(Folder . "last_source", Name, Folder . Name, "text")
		if Name == ""
			Disk := Map(Folder . "last_source", "`n")
		AssertFalse(Open(Disk).Has("text"), "not a source to reopen: " . Name)
	}
	AssertFalse(Open(Map(Folder . "last_source", false)).Has("filename"), "an unreadable pointer")
	AssertFalse(Open(Map(Folder . "last_source", "mine.toml", Folder . "mine.toml", false)).Has("filename"),
		"an unreadable source")
}
Test("layout source store behaviour: only the readable source the pointer names is reopened", _LSB_Reopen)

_LSB_SavedEntries() {
	Settings := SourceStore_SharedSettings()
	Folder := _LSB_Folder()
	Named := '[layout]`nname = "Mine"`n'
	Head := '{"format":"compiled-layout-source","version":1,'
	State(Compiled, Source := "", Composed := "") {
		Disk := Map(Folder . "mine.toml", Source != "" ? Source : Named)
		if Compiled != ""
			Disk[Folder . "mine.compiled.json"] := Compiled
		Reads := Map()
		Entries := SourceStore_Saved(Settings, "C:\cfg\", Composed, _LSB_Ports(Disk, , Reads))
		AssertEqual(1, Entries.Length)
		if Reads.Has(Folder . "mine.compiled.json")
			AssertEqual(4194304 * 4, Reads[Folder . "mine.compiled.json"], "two texts and their JSON escapes")
		Entry := Entries[1]
		return Entry["name"] . "|" . Entry["emulable"] . "|" . Entry["reason"] . "|" . Entry["composed"]
	}
	AssertEqual("Mine|1||0", State(Head . '"keylayout":"k"}'))
	AssertEqual("Mine|1||1", State(Head . '"keylayout":"k"}', , Named), "the source the composer holds")
	AssertEqual("Mine|0|refused|0", State(Head . '"refused":true}'))
	AssertEqual("Mine|0|not_compiled|0", State(""))
	for Broken in ["{broken", "[1]", '{"format":"other","version":1,"keylayout":"k"}',
			'{"format":"compiled-layout-source","version":2,"keylayout":"k"}', '{"version":1,"keylayout":"k"}',
			'{"format":"compiled-layout-source","keylayout":"k"}', Head . '"emulation":"e"}']
		AssertEqual("Mine|0|not_compiled|0", State(Broken), Broken)
	for Source in ['[layout]`nname = "  "`n', "[layout]`nname = 5`n", "[layout"]
		AssertEqual("mine.toml|0|unreadable|0", State(Head . '"keylayout":"k"}', Source, Source), "no title: " . Source)
	; Only the editor's sources are listed, in the folder's order.
	Disk := Map(Folder . "a.toml", Named, Folder . "layers.toml", Named, Folder . "Upper.toml", Named, Folder . "z.toml", Named)
	Files := []
	for Entry in SourceStore_Saved(Settings, "C:\cfg\", "", _LSB_Ports(Disk))
		Files.Push(Entry["file"])
	AssertEqual("a.toml|z.toml", _LCC_Join(Files))
}
Test("layout source store behaviour: a saved source is emulable only with a valid compiled form", _LSB_SavedEntries)

_LSB_SavedPayloads() {
	Settings := SourceStore_SharedSettings()
	Folder := _LSB_Folder()
	Head := '{"format":"compiled-layout-source","version":1,'
	Payload(Disk, Name := "mine.toml") => SourceStore_SavedPayload(Settings, "C:\cfg\", Name, _LSB_Ports(Disk))
	Whole := Payload(Map(Folder . "mine.toml", "s", Folder . "mine.compiled.json", Head . '"keylayout":"k"}'))
	AssertEqual("s", Whole["source"])
	AssertEqual("k", Whole["keylayout"])
	AssertEqual(2, Whole.Count, "no emulation table, no field for it")
	Fails(Message, Disk, Name := "mine.toml") => AssertEqual(Message, _LSB_Raised(() => Payload(Disk, Name)))
	for Name in ["../mine.toml", "mine.keylayout", "layers.toml", 5]
		Fails("not a saved layout source name", Map(), Name)
	Fails("the saved layout source mine.toml is unreadable", Map())
	Fails("the saved layout source mine.toml has no compiled form", Map(Folder . "mine.toml", "s"))
	Fails("Windows cannot emulate mine.toml",
		Map(Folder . "mine.toml", "s", Folder . "mine.compiled.json", Head . '"refused":true}'))
	Fails("unreadable", Map(Folder . "mine.toml", "s", Folder . "mine.compiled.json", false))
	Fails("not JSON", Map(Folder . "mine.toml", "s", Folder . "mine.compiled.json", "{"))
	Fails("not a compiled form of version 1", Map(Folder . "mine.toml", "s", Folder . "mine.compiled.json", "[1]"))
}
Test("layout source store behaviour: a saved source hands over what was compiled from it or says why not", _LSB_SavedPayloads)

_LSB_DownloadFailures() {
	Settings := SourceStore_SharedSettings()
	Payload := Map("filename", "a.zip", "data", "QQ==")
	Ports := _LSS_ExportPorts(Map())
	Ports["downloads_dir"] := () => _LSB_Raise("no known folder")
	Result := SourceStore_Export(Settings, Payload, Ports)
	AssertEqual("0|write_failed|no known folder|", Result["ok"] . "|" . Result["code"] . "|" . Result["detail"] . "|" . Result["path"])
	; A trailing backslash of the folder is not doubled in the path.
	Ports := _LSS_ExportPorts(Map(), "C:\Users\u\Downloads\")
	Ports["dir_exists"] := (Path) => true
	Result := SourceStore_Export(Settings, Payload, Ports)
	AssertEqual("1|||C:\Users\u\Downloads\a.zip", Result["ok"] . "|" . Result["code"] . "|" . Result["detail"] . "|" . Result["path"])
}
Test("layout source store behaviour: a download without its folder is a write failure", _LSB_DownloadFailures)





; ===================================
; ===================================
; ======= 2/ Studio's layouts =======
; ===================================
; ===================================

_LSB_StudioRules() {
	Settings := _LSB_SmallStudio(Map("max_layout_bytes", 20, "id_max_length", 6))
	Check(Id, Text) => StudioStore_Check(Settings, Map("id", Id, "text", Text))
	AssertEqual("", Check("user_a", '{"id":"user_a" }    '), "twenty bytes")
	AssertEqual("the layout is larger than its bound", Check("user_a", '{"id":"user_a" }     '), "twenty-one bytes")
	AssertEqual("the layout is larger than its bound", Check("user_a", '{"id":"user_a","éé"}'), "bytes, not characters")
	for Id in ["user_ab", "user_", "User_a", "xuser_a", 5]
		AssertEqual("the layout id is not a personal layout id", Check(Id, '{"id":"user_a"}'), String(Id))
	AssertEqual("the layout is empty", Check("user_a", ""))
	AssertEqual("the layout is empty", Check("user_a", 5))
	AssertEqual("the layout is not a JSON object", Check("user_a", "{broken"))
	AssertEqual("the layout is not a JSON object", Check("user_a", "[1]"))
	AssertEqual("the layout names another id", Check("user_a", '{"id":"user_b"}'))
	AssertEqual("the layout names another id", Check("user_a", '{"id":5}'))
	AssertEqual("the layout names another id", Check("user_a", "{}"))
	AssertEqual("the save request is not a table", StudioStore_Check(Settings, "x"))
}
Test("Studio layout store behaviour: a personal layout is refused by the rule it breaks", _LSB_StudioRules)

_LSB_StudioLoads() {
	Settings := _LSB_SmallStudio(Map("max_layouts", 2, "max_layout_bytes", 100, "id_max_length", 10))
	Path := "C:\cfg\layout_sources\studio_layouts.json"
	AssertEqual(Path, StudioStore_Path(Settings, "C:\cfg\"))
	List(Text) {
		Reads := Map()
		Result := StudioStore_List(Settings, "C:\cfg\", _LSB_Ports(Map(Path, Text), , Reads))
		AssertEqual(2 * (100 * 2 + 10 + 8) + 64, Reads[Path], "the bound holds every layout at its largest, escaped")
		if Result["ok"]
			return "ok " . Result["layouts"].Length
		AssertEqual("studio_unreadable", Result["code"])
		return Result["detail"]
	}
	AssertEqual("ok 0", List('{"schema":1,"layouts":{}}'))
	AssertEqual("ok 2", List('{"schema":1,"layouts":{"user_a":"x","user_b":"y"}}'), "the most the store holds")
	AssertEqual(Path . " holds more layouts than its bound",
		List('{"schema":1,"layouts":{"user_a":"x","user_b":"y","user_c":"z"}}'))
	AssertEqual(Path . " could not be read", List(false))
	AssertEqual(Path . " is not a layout store", List("{broken"))
	for Broken in ["[1]", '{"layouts":{}}', '{"schema":2,"layouts":{}}', '{"schema":1}', '{"schema":1,"layouts":[]}']
		AssertEqual(Path . " is not a schema 1 layout store", List(Broken), Broken)
	for Broken in ['{"schema":1,"layouts":{"bepo":"x"}}', '{"schema":1,"layouts":{"user_a":5}}']
		AssertEqual(Path . " holds an entry that is not a personal layout", List(Broken), Broken)
}
Test("Studio layout store behaviour: a store file is read whole or refused with its reason", _LSB_StudioLoads)

_LSB_StudioWrites() {
	Settings := _LSB_SmallStudio(Map("max_layouts", 2))
	Path := StudioStore_Path(Settings, "C:\cfg\")
	Disk := Map()
	Text(Id) => '{"id":"' . Id . '"}'
	Save(Id, Ports := 0) {
		Result := StudioStore_Save(Settings, "C:\cfg\", Map("id", Id, "text", Text(Id)), Ports ? Ports : _LSB_Ports(Disk))
		return (Result["ok"] ? "ok" : Result["code"]) . "|" . Result["detail"]
	}
	AssertEqual("ok|user_a", Save("user_a"))
	AssertEqual('{"layouts":{"user_a":"{\"id\":\"user_a\"}"},"schema":1}`n', Disk[Path])
	AssertEqual("ok|user_b", Save("user_b"))
	Before := Disk[Path]
	AssertEqual("studio_invalid_layout|the store already holds its maximum number of layouts", Save("user_c"))
	AssertEqual(Before, Disk[Path])
	AssertEqual("ok|user_b", Save("user_b"), "a full store still replaces one of its own")
	Failing := _LSB_Ports(Disk)
	Failing["write"] := (*) => _LSB_Raise("disk full")
	AssertEqual("studio_write_failed|disk full", Save("user_a", Failing))
	Remove(Payload, Ports := 0) {
		Result := StudioStore_Remove(Settings, "C:\cfg\", Payload, Ports ? Ports : _LSB_Ports(Disk))
		return (Result["ok"] ? "ok" : Result["code"]) . "|" . Result["detail"]
	}
	AssertEqual("studio_write_failed|disk full", Remove(Map("id", "user_a"), Failing))
	AssertEqual(Before, Disk[Path], "a failed write leaves the store as it was")
	for Payload in ["x", Map(), Map("id", "bepo")]
		AssertEqual("studio_invalid_layout|the layout id is not a personal layout id", Remove(Payload))
	AssertEqual("ok|user_c", Remove(Map("id", "user_c"), Failing), "an absent layout needs no write")
	AssertEqual("ok|user_a", Remove(Map("id", "user_a")))
	AssertEqual('{"layouts":{"user_b":"{\"id\":\"user_b\"}"},"schema":1}`n', Disk[Path], "only that one is removed")
	Disk[Path] := "{broken"
	AssertEqual("studio_unreadable|" . Path . " is not a layout store", Remove(Map("id", "user_b")))
	AssertEqual("{broken", Disk[Path])
}
Test("Studio layout store behaviour: a full store replaces but never grows, and a failure changes nothing", _LSB_StudioWrites)

_LSB_StudioFiles() {
	Settings := StudioStore_SharedSettings()
	Path := "C:\shared\ui\layout_analysis\_generated\corpus_fr.js"
	Corpus(Payload, Disk, Reads := 0) {
		Result := StudioStore_Corpus(Settings, "C:\shared", Payload, _LSB_Ports(Disk, , Reads))
		if !Result["ok"]
			AssertEqual("studio_corpus_unavailable", Result["code"])
		return Result["ok"] ? "ok " . Result["text"] : Result["detail"]
	}
	Reads := Map()
	AssertEqual("ok js", Corpus(Map("id", "fr"), Map(Path, "js"), Reads))
	AssertEqual(8388608, Reads[Path])
	AssertEqual(Path . " does not exist", Corpus(Map("id", "fr"), Map()))
	AssertEqual(Path . " could not be read", Corpus(Map("id", "fr"), Map(Path, false)))
	Longest := _LSB_Repeat("a", 80)
	LongPath := "C:\shared\ui\layout_analysis\_generated\corpus_" . Longest . ".js"
	AssertEqual("ok js", Corpus(Map("id", Longest), Map(LongPath, "js")), "eighty characters")
	for Payload in [Map("id", Longest . "a"), Map("id", "a-b"), Map(), "fr"]
		AssertEqual("the corpus id is not a built-in corpus id", Corpus(Payload, Map(LongPath, "js")))
	; The generic installer, from its own file, within 1 MiB.
	StubPath := "C:\shared\ui\layout_editor\_generated\ergopti-layout-setup.exe"
	Stub(Size, Bytes := 0, Exists := true) {
		Asked := []
		Result := StudioStore_SetupStub(Settings, "C:\shared", Map("exists", (File) => (Asked.Push(File), Exists),
			"size", (File) => Size, "read_bytes", (File) => Bytes ? Bytes : _LSB_Raise("locked")))
		AssertEqual(StubPath, Asked[1])
		if !Result["ok"]
			AssertEqual("kbd_setup_stub_unavailable", Result["code"])
		return Result["ok"] ? "ok " . Result["data"] : Result["detail"]
	}
	AssertEqual("ok TVo=", Stub(1048576, _LSS_Bytes(0x4D, 0x5A)), "the largest installer")
	AssertEqual("ok TVo=", Stub(1, _LSS_Bytes(0x4D, 0x5A)))
	for Size in [0, -1, 1048577]
		AssertEqual(StubPath . " is empty or larger than its bound", Stub(Size, _LSS_Bytes(0x4D)))
	AssertEqual(StubPath . " could not be read", Stub(2))
	AssertEqual(StubPath . " does not exist", Stub(2, _LSS_Bytes(0x4D), false))
}
Test("Studio layout store behaviour: a corpus and the installer are read from their one path within their bound", _LSB_StudioFiles)

_LSB_StudioDocuments() {
	Settings := _LSB_SmallStudio(Map("max_profile_bytes", 10, "max_workspace_bytes", 12))
	for Kind in [["profile", StudioStore_ProfileLoad, StudioStore_ProfileSave, StudioStore_ProfilePath, 10, "fingering profile"],
			["workspace", StudioStore_WorkspaceLoad, StudioStore_WorkspaceSave, StudioStore_WorkspacePath, 12, "editor workspace"]] {
		Field := Kind[1], Load := Kind[2], Save := Kind[3], Bound := Kind[5], Label := Kind[6]
		Path := Kind[4].Call(Settings, "C:\cfg\")
		AssertEqual("C:\cfg\layout_sources\studio_" . Field . ".json", Path)
		Disk := Map(), Reads := Map()
		Ports := _LSB_Ports(Disk, , Reads)
		Largest := '{"a":"é"}' . _LSB_Repeat(" ", Bound - 10)
		AssertTrue(Save.Call(Settings, "C:\cfg\", Map("text", Largest), Ports)["ok"], "the largest " . Label)
		AssertEqual(Largest, Load.Call(Settings, "C:\cfg\", Ports)[Field])
		AssertEqual(Bound * 2 + 64, Reads[Path])
		Refused(Payload, Detail) {
			Result := Save.Call(Settings, "C:\cfg\", Payload, Ports)
			AssertFalse(Result["ok"])
			AssertEqual("studio_invalid_layout", Result["code"])
			AssertEqual(Detail, Result["detail"])
		}
		Refused(Map("text", Largest . " "), "the " . Label . " is larger than its bound")
		Refused("x", "the " . Label . " is empty")
		Refused(Map("text", 5), "the " . Label . " is empty")
		Refused(Map("text", "[1]"), "the " . Label . " is not a JSON object")
		AssertEqual(Largest, Load.Call(Settings, "C:\cfg\", Ports)[Field], "a refused save changes nothing")
		Failing := _LSB_Ports(Disk)
		Failing["write"] := (*) => _LSB_Raise("disk full")
		Result := Save.Call(Settings, "C:\cfg\", Map("text", "{}"), Failing)
		AssertEqual("0|studio_write_failed|disk full", Result["ok"] . "|" . Result["code"] . "|" . Result["detail"])
		for Broken, Detail in Map("[1]", " is not a schema 1 " . Label, '{"schema":2}', " is not a schema 1 " . Label,
				'{"schema":1,"' . Field . '":5}', " is not a schema 1 " . Label) {
			Disk[Path] := Broken
			Result := Load.Call(Settings, "C:\cfg\", Ports)
			AssertEqual("0|studio_unreadable|" . Path . Detail, Result["ok"] . "|" . Result["code"] . "|" . Result["detail"])
		}
		Disk[Path] := false
		AssertEqual(Path . " could not be read", Load.Call(Settings, "C:\cfg\", Ports)["detail"])
		Disk[Path] := '{"schema":1}'
		AssertEqual("", Load.Call(Settings, "C:\cfg\", Ports)[Field], "a reset document is empty")
	}
}
Test("Studio layout store behaviour: a kept document is bounded in bytes and refused with its reason", _LSB_StudioDocuments)

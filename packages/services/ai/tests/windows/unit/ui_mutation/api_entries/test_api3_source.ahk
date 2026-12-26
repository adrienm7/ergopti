; tests/unit/ai/ui_mutation/test_api3_source.ahk

; ==============================================================================
; MODULE: API Entries Mutation Tests: Source Capture
; DESCRIPTION:
; What a capture requires of the loaded state, which spellings of config.toml it
; can trust, and which later changes retire the receipt.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================================
; ========================================
; ======= 1/ Configuration Reading =======
; ========================================
; ========================================

_API3_Canonical(Source) {
	Document := TOML_ParseDocument(Source, &Records)
	return LLM_Menu_ApiPrivateSourceOwner()._ConfigProjectionCanonical(Document, Records)
}

; The settings loader reads only the flat spelling: any other one of these keys
; would be ignored by it, so the file would not say what the driver runs.
_API3_CanonicalSpellings() {
	Trusted := ["", '[llm]`napi_entry_id = "a"`n[llm.models]`nselected = "api"`n[_meta]`nschema_version = 1`n',
		'[other]`nx = 1`n', '[llm]`nx = 1`n', '[_meta]`nx = 1`n', '[llm.models]`nother = 1`n', '[llm]`nmodels.other = 1`n',
		'[llm]`nother.models = 1`n', '[llm]`nother.api_entry_id = 1`n', '[_meta]`nother.schema_version = 1`n',
		'[other]`nmodels = 1`nselected = 1`napi_entry_id = 1`nschema_version = 1`n', '[other.llm]`nmodels = 1`n',
		'llm = { other = 1 }`n', '_meta = { other = 1 }`n', '[llm.models]`n"selected" = "api"`n']
	for Source in Trusted
		AssertEqual(true, _API3_Canonical(Source), "trusted: " . Source)
	Refused := ['[LLM]`nx = 1`n', '[_META]`nx = 1`n', '[llm]`nMODELS = 1`n', '[llm]`nApi_Entry_Id = "a"`n',
		'[_meta]`nSchema_Version = 1`n', '[llm.models]`nSelected = "api"`n', 'llm = 3`n', '_meta = 3`n', '[llm]`nmodels = 3`n',
		'llm = { models = { x = 1 } }`n', 'llm = { api_entry_id = "a" }`n', '_meta = { schema_version = 1 }`n',
		'[llm]`nmodels = { x = 1 }`n', '[llm]`nmodels.selected = "api"`n', 'llm.models.selected = "api"`n',
		'llm.api_entry_id = "a"`n', '_meta.schema_version = 1`n', '[llm.models]`n`'selected`' = "api"`n',
		'[llm]`n`'api_entry_id`' = "a"`n', "[_meta]`n'schema_version' = 1`n", '["llm"]`napi_entry_id = "a"`n',
		'["_meta"]`nschema_version = 1`n', '["llm".models]`nselected = "api"`n', '[llm.api_entry_id]`nx = 1`n',
		'[_meta.schema_version]`nx = 1`n']
	for Source in Refused
		AssertEqual(false, _API3_Canonical(Source), "refused: " . Source)
	Owner := LLM_Menu_ApiPrivateSourceOwner()
	AssertEqual(true, Owner._ConfigProjectionCanonical(Map(), [{ Path: [] }]), "a record without path names no setting")
}
Test("api3 source: only the flat spelling of the AI settings is trusted", _API3_CanonicalSpellings)

_API3_Authority(Source, Backend := "ollama", ActiveId := "one", Ids := ["one", "two"], DefaultBackend := "ollama") {
	Entries := []
	for Id in Ids
		Entries.Push(_API3_Entry(Id))
	return LLM_Menu_ApiPrivateSourceOwner()._ConfigAuthorityMatches(Map("content", Source),
		Map("backend", Backend, "active_id", ActiveId, "entries", Entries, "default_backend", DefaultBackend))
}

_API3_AuthorityBackend() {
	Selected := '[llm.models]`nselected = "api"`n'
	AssertEqual(true, _API3_Authority(Selected, "api"))
	AssertEqual(false, _API3_Authority(Selected, "ollama"), "the file names another backend")
	AssertEqual(false, _API3_Authority('[llm.models]`nselected = "API"`n', "api"), "a backend is compared with its case")
	AssertEqual(false, _API3_Authority('[llm.models]`nselected = 3`n', 3), "a backend is a text")
	AssertEqual(true, _API3_Authority("", "ollama"), "an empty file means the defaults")
	AssertEqual(true, _API3_Authority("", "api", "one", ["one"], "api"))
	AssertEqual(false, _API3_Authority("", "api"), "the default backend is not the loaded one")
	AssertEqual(false, _API3_Authority('[llm.models]`nother = 1`n', "api"), "a missing choice means the default")
	AssertEqual(false, _API3_Authority("", 3, "one", ["one"], 3), "a default that is no text is refused")
}
Test("api3 source: the file's backend must be the loaded one", _API3_AuthorityBackend)

_API3_AuthorityActive() {
	Named := (Id) => '[llm]`napi_entry_id = "' . Id . '"`n'
	AssertEqual(true, _API3_Authority(Named("two"), "ollama", "two"))
	AssertEqual(false, _API3_Authority(Named("two"), "ollama", "one"), "the file names another entry")
	AssertEqual(false, _API3_Authority(Named("one"), "ollama", "ONE", ["one"]), "an id is compared with its case")
	AssertEqual(true, _API3_Authority("", "ollama", "one"), "no id means the first entry")
	AssertEqual(false, _API3_Authority("", "ollama", "two"))
	AssertEqual(false, _API3_Authority("", "ollama", ""), "with entries, one is active")
	AssertEqual(true, _API3_Authority(Named("gone"), "ollama", "one"), "an id without entry means the first one")
	AssertEqual(false, _API3_Authority(Named("gone"), "ollama", "gone"))
	AssertEqual(true, _API3_Authority(Named("one"), "ollama", "one", ["zero", "one"]), "an id of one entry is kept")
	AssertEqual(false, _API3_Authority(Named("same"), "ollama", "same", ["zero", "same", "same"]), "an id of two entries names none")
	AssertEqual(true, _API3_Authority("", "ollama", "", []), "without entries, none is active")
	AssertEqual(true, _API3_Authority(Named("gone"), "ollama", "", []))
	AssertEqual(false, _API3_Authority(Named("gone"), "ollama", "gone", []))
	AssertEqual(false, _API3_Authority('[llm]`napi_entry_id = 3`n'), "an id is a text")
	AssertEqual(false, _API3_Authority('[llm]`napi_entry_id = "a\u0007"`n'), "an id holds no control character")
}
Test("api3 source: the file's active entry must be the loaded one", _API3_AuthorityActive)

_API3_AuthoritySchema() {
	Stamped := (Version) => '[_meta]`nschema_version = ' . Version . '`n'
	Current := ConfigMigrateCurrentVersion()
	AssertEqual(true, _API3_Authority(Stamped(Current)))
	AssertEqual(false, _API3_Authority(Stamped(Current + 1)), "a newer file is not understood")
	AssertEqual(true, _API3_Authority(Stamped(1)), "an older stamp is not newer")
	for Wrong in ['"abc"', "0", "-1", "1.5"]
		AssertEqual(false, _API3_Authority(Stamped(Wrong)), "not a version: " . Wrong)
	AssertEqual(true, _API3_Authority('[_meta]`nother = 1`n'), "an unstamped file counts as current")
	AssertEqual(true, _API3_Authority("# a comment`n`n"))
	AssertEqual(false, _API3_Authority("stray words`n"), "a line the parser cannot read refuses the file")
	AssertEqual(false, _API3_Authority('[LLM]`nx = 1`n'), "an alias spelling refuses the file")
}
Test("api3 source: a newer, invalid or unreadable file is refused", _API3_AuthoritySchema)





; ==================================
; ==================================
; ======= 2/ Loaded State ==========
; ==================================
; ==================================

; The names of the globals a capture requires, each with values it must refuse.
_API3_RequiredGlobals(World) {
	global Features, _LLM_Menu, LLM_Defaults, LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS, _PathsFile, ConfigurationFile
	Owner := World.Owner
	Saved := [Features, _LLM_Menu, LLM_Defaults, LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS, _PathsFile, ConfigurationFile]
	try {
		for Index, Name in ["Features", "_LLM_Menu", "LLM_Defaults", "LLM_API_PROVIDERS", "LLM_LOCAL_API_SERVERS", "_PathsFile", "ConfigurationFile"] {
			for Wrong in [5, "", unset] {
				if IsSet(Wrong)
					%Name% := Wrong
				else
					%Name% := unset
				AssertEqual(false, Owner.Capture(), Name . " refused when " . (IsSet(Wrong) ? "it is <" . Wrong . ">" : "unset"))
				%Name% := Saved[Index]
			}
		}
		AssertTrue(Owner.Capture() is LLM_Menu_ApiPrivateSourceReceipt, "the state is whole again")
	} finally {
		Features := Saved[1], _LLM_Menu := Saved[2], LLM_Defaults := Saved[3], LLM_API_PROVIDERS := Saved[4]
		LLM_LOCAL_API_SERVERS := Saved[5], _PathsFile := Saved[6], ConfigurationFile := Saved[7]
	}
}
Test("api3 source: a capture refuses each missing part of the loaded state",
	(*) => _LSP_WithWorld(_API3_RequiredGlobals))

; With no saved entry the providers are never read, so only their own check
; keeps a broken catalogue out.
_API3_EmptyWorld(World) {
	global _LLM_Menu, ConfigurationFile
	AssertTrue(FSDeleteStrict(World.ConfigPath))
	AssertTrue(FSDeleteStrict(World.ApiPath))
	World.ConfigPath .= ".absent"
	ConfigurationFile := World.ConfigPath
	AssertEqual("absent", ConfigMigrateBoot(World.ConfigPath)["status"])
	_LLM_Menu["api_entries"] := []
	_LLM_Menu["api_entry_id"] := ""
	AssertTrue(World.Owner.Capture() is LLM_Menu_ApiPrivateSourceReceipt, "no file and no entry is an honest empty state")
}

_API3_EmptyWorldState(World) {
	global _LLM_Menu, LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS, LLM_Defaults
	_API3_EmptyWorld(World)
	Saved := [LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS]
	try {
		LLM_API_PROVIDERS := "text"
		AssertEqual(false, World.Owner.Capture(), "providers are a Map")
		LLM_API_PROVIDERS := Saved[1], LLM_LOCAL_API_SERVERS := "text"
		AssertEqual(false, World.Owner.Capture(), "servers are a Map")
	} finally LLM_API_PROVIDERS := Saved[1], LLM_LOCAL_API_SERVERS := Saved[2]
	_LLM_Menu["api_entries"] := [_API3_Entry("ram-only")]
	_LLM_Menu["api_entry_id"] := "ram-only"
	AssertEqual(false, World.Owner.Capture(), "an entry in memory without its file is refused")
	_LLM_Menu["api_entries"] := []
	_LLM_Menu["api_entry_id"] := ""
	for Field in ["api_entries", "backend", "api_entry_id"] {
		Kept := _LLM_Menu.Delete(Field)
		AssertEqual(false, World.Owner.Capture(), "a menu without " . Field . " is refused")
		_LLM_Menu[Field] := 7
		AssertEqual(false, World.Owner.Capture(), "a menu with a broken " . Field . " is refused")
		_LLM_Menu[Field] := Kept
	}
	Backend := LLM_Defaults.Delete("llm_backend")
	AssertEqual(false, World.Owner.Capture(), "defaults without backend are refused")
	LLM_Defaults["llm_backend"] := Backend
	AssertTrue(World.Owner.Capture() is LLM_Menu_ApiPrivateSourceReceipt)
}
Test("api3 source: an empty state still needs its catalogues and fields",
	(*) => _LSP_WithWorld(_API3_EmptyWorldState))

; The menu and the feature tree must name one backend before a file is read.
_API3_SplitBackend(World) {
	global Features
	Reads := World.ReadCalls
	Features["llm"]["models"]["selected"] := "api"
	try AssertEqual(false, World.Owner.Capture(), "a menu and a feature tree that disagree are refused")
	finally Features["llm"]["models"]["selected"] := "ollama"
	AssertEqual(Reads, World.ReadCalls, "nothing was read for it")
	AssertTrue(World.Owner.Capture() is LLM_Menu_ApiPrivateSourceReceipt)
}
Test("api3 source: a split backend is refused before any file is read",
	(*) => _LSP_WithWorld(_API3_SplitBackend))

_API3_CaptureRecord(World) {
	global _LLM_Menu, Features, LLM_Defaults, LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS, _PathsFile
	Lifecycle := _LLM_Menu_ApiPrivateLifecycleState()
	Record := World.Owner._Held(World.Capture())
	AssertTrue(Record["owner"] == World.Owner)
	AssertTrue(Record["lifecycle"] == Lifecycle)
	AssertEqual(Lifecycle["generation"], Record["lifecycle_generation"])
	AssertEqual(0, Record["paused"])
	AssertTrue(Record["features"] == Features && Record["menu"] == _LLM_Menu)
	AssertTrue(Record["providers"] == LLM_API_PROVIDERS && Record["servers"] == LLM_LOCAL_API_SERVERS && Record["defaults"] == LLM_Defaults)
	AssertEqual(World.ConfigPath, Record["config_path"])
	AssertEqual(World.ApiPath, Record["api_path"])
	AssertEqual(_PathsFile, Record["locator"])
	AssertEqual("ollama", Record["default_backend"])
	AssertEqual("ollama", Record["backend"])
	AssertEqual("native-active", Record["active_id"])
	AssertEqual(CryptoSha256(World.ConfigImage), Record["config"]["hash"])
	AssertEqual(CryptoSha256(World.ApiImage), Record["api"]["hash"])
	AssertTrue(Record["entries"] != _LLM_Menu["api_entries"], "the record keeps its own copy of the entries")
	AssertTrue(Record["entries"][1] != _LLM_Menu["api_entries"][1])
	Expected := World.Owner.Expected(World.Receipt)
	AssertEqual(2, Expected.Count)
	for Name, Image in Map("config", World.ConfigImage, "api", World.ApiImage) {
		AssertEqual(2, Expected[Name].Count, "the expected image holds no content")
		AssertEqual(1, Expected[Name]["present"])
		AssertEqual(CryptoSha256(Image), Expected[Name]["hash"])
	}
	AssertEqual(false, World.Owner.Expected(LLM_Menu_ApiPrivateSourceReceipt()))
	AssertTrue(FSWriteDurable(World.ApiPath, World.ApiImage . "`n"))
	AssertEqual(false, World.Owner.Expected(World.Receipt), "a changed file has no expected image")
}
Test("api3 source: a receipt records the exact files and state it captured",
	(*) => _LSP_WithWorld(_API3_CaptureRecord))

_API3_HeldReceipts(World) {
	Receipt := World.Capture(), Owner := World.Owner
	Records := _LLM_Menu_ApiPrivateSourceReceipts()
	AssertTrue(Owner._Held(Receipt) == Records[ObjPtr(Receipt)])
	AssertEqual(false, LLM_Menu_ApiPrivateSourceOwner()._Held(Receipt), "another owner holds nothing")
	AssertEqual(false, Owner._Held(LLM_Menu_ApiPrivateSourceReceipt()), "an unregistered receipt holds nothing")
	Candidate := LLM_Menu_ApiPrivateCandidateReceipt()
	Records[ObjPtr(Candidate)] := Map("owner", Owner)
	AssertEqual(false, Owner._Held(Candidate), "a candidate is no source")
	for Wrong in ["text", 0, {}]
		AssertEqual(false, Owner._Held(Wrong))
	AssertEqual(false, Owner.Current("text"))
}
Test("api3 source: a receipt answers only to the owner that issued it",
	(*) => _LSP_WithWorld(_API3_HeldReceipts))





; ========================================
; ========================================
; ======= 3/ What Retires A Source =======
; ========================================
; ========================================

; Each change on its own retires the source; putting it back revives it.
; A row is [name, change, restore].
_API3_ContextChanges(World, Record) {
	global Features, _LLM_Menu, ConfigurationFile, _PathsFile, LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS, LLM_Defaults
	Menu := _LLM_Menu, Tree := Features, Config := ConfigurationFile, Paths := _PathsFile
	Providers := LLM_API_PROVIDERS, Servers := LLM_LOCAL_API_SERVERS, Defaults := LLM_Defaults
	State := Record["lifecycle"]
	return [
		["features replaced", (*) => Features := Tree.Clone(), (*) => Features := Tree],
		["menu replaced", (*) => _LLM_Menu := Menu.Clone(), (*) => _LLM_Menu := Menu],
		["configuration moved", (*) => ConfigurationFile := Config . ".other", (*) => ConfigurationFile := Config],
		["locator moved", (*) => _PathsFile := Paths . ".other", (*) => _PathsFile := Paths],
		["providers replaced", (*) => LLM_API_PROVIDERS := Providers.Clone(), (*) => LLM_API_PROVIDERS := Providers],
		["servers replaced", (*) => LLM_LOCAL_API_SERVERS := Servers.Clone(), (*) => LLM_LOCAL_API_SERVERS := Servers],
		["defaults replaced", (*) => LLM_Defaults := Defaults.Clone(), (*) => LLM_Defaults := Defaults],
		["default backend changed", (*) => Defaults["llm_backend"] := "api", (*) => Defaults["llm_backend"] := "ollama"],
		["default backend gone", (*) => Defaults.Delete("llm_backend"), (*) => Defaults["llm_backend"] := "ollama"],
		["backend changed", (*) => Menu["backend"] := "api", (*) => Menu["backend"] := "ollama"],
		["backend gone", (*) => Menu.Delete("backend"), (*) => Menu["backend"] := "ollama"],
		["active entry changed", (*) => Menu["api_entry_id"] := "native-first", (*) => Menu["api_entry_id"] := "native-active"],
		["active entry gone", (*) => Menu.Delete("api_entry_id"), (*) => Menu["api_entry_id"] := "native-active"],
		["selected backend changed", (*) => Tree["llm"]["models"]["selected"] := "api", (*) => Tree["llm"]["models"]["selected"] := "ollama"],
		["shutdown attempt", (*) => State["attempt"] := 99, (*) => State["attempt"] := 0],
		["shutdown generation", (*) => State["generation"] += 1, (*) => State["generation"] -= 1]
	]
}

_API3_ContextDrift(World) {
	global Features
	Receipt := World.Capture(), Owner := World.Owner, Record := Owner._Held(Receipt)
	AssertEqual(true, Owner._NativeContextCurrent(Record))
	AssertEqual(true, Owner._NativeCurrent(Record))
	for Change in _API3_ContextChanges(World, Record) {
		Change[2].Call()
		try {
			AssertEqual(false, Owner._NativeContextCurrent(Record), Change[1] . " retires the context")
			AssertEqual(false, Owner._NativeCurrent(Record), Change[1] . " retires the state")
			AssertEqual(false, Owner.Current(Receipt), Change[1] . " retires the receipt")
		} finally Change[3].Call()
		AssertEqual(true, Owner._NativeCurrent(Record), Change[1] . " undone")
	}
	Tree := Features, Llm := Tree["llm"], Models := Llm["models"]
	for Broken in [(*) => Tree.Delete("llm"), (*) => Tree["llm"] := "text", (*) => Llm.Delete("models"),
			(*) => Llm["models"] := "text", (*) => Models.Delete("selected")] {
		Broken.Call()
		try {
			AssertEqual(false, Owner._NativeContextCurrent(Record), "a feature tree without its backend is refused")
			AssertEqual(false, Owner._NativeCurrent(Record))
		} finally Tree["llm"] := Llm, Llm["models"] := Models, Models["selected"] := "ollama"
	}
	AssertEqual(true, Owner.Current(Receipt), "everything is back")
}
Test("api3 source: each change of the loaded state retires a receipt alone",
	(*) => _LSP_WithWorld(_API3_ContextDrift))

; The full admission is asked last, where the context alone would still hold.
_API3_FullAdmissionLast(World) {
	global _ConfigBootReadFailed
	Receipt := World.Capture(), Owner := World.Owner, Record := Owner._Held(Receipt), Saved := _ConfigBootReadFailed
	try {
		_ConfigBootReadFailed := true
		AssertEqual(true, Owner._NativeContextCurrent(Record), "the context does not ask how the boot went")
		AssertEqual(false, Owner._NativeCurrent(Record), "the state does")
		AssertEqual(false, Owner.Current(Receipt))
	} finally _ConfigBootReadFailed := Saved
	AssertEqual(true, Owner.Current(Receipt))
}
Test("api3 source: a receipt also needs the full admission", (*) => _LSP_WithWorld(_API3_FullAdmissionLast))

_API3_UnreadableFiles(World) {
	Receipt := World.Capture(), Owner := World.Owner
	Read := ObjBindMethod(World, "Read")
	for Path in [World.ConfigPath, World.ApiPath] {
		Blocked := Path
		World.Port["read"] := (Asked) => Asked == Blocked ? false : Read.Call(Asked)
		AssertEqual(false, Owner._Snapshot(Blocked), "an unreadable file has no image")
		AssertEqual(false, Owner.Current(Receipt), "an unreadable file retires the receipt")
		AssertEqual(false, Owner.Capture(), "an unreadable file is never captured")
	}
	World.Port["read"] := Read
	AssertEqual(World.ApiImage, Owner._Snapshot(World.ApiPath)["content"])
	AssertEqual(true, Owner.Current(Receipt))
	Owner.DefineProp("_Snapshot", { Call: (This, Path) => _LSP_RaisePrivateError() })
	AssertEqual(false, Owner.Current(Receipt), "an error while reading is a refusal")
	AssertEqual(false, Owner.Capture())
	Owner.DeleteProp("_Snapshot")
}
Test("api3 source: an unreadable file is a refusal, never an absence", (*) => _LSP_WithWorld(_API3_UnreadableFiles))

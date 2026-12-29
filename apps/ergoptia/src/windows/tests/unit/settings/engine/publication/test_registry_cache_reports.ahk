; tests/unit/settings/engine/publication/test_registry_cache_reports.ahk

; ==============================================================================
; MODULE: Registry Cache Reports
; DESCRIPTION:
; What the log says of a cache that is used, missed, refused or not published,
; and what a failed publication leaves on disk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body in its own folder and returns the registry cache's log lines.
_RCP_Lines(Body) {
	Lines := [], Seams := _TXM_Seams(), Text := ""
	Seams.Logs(Lines)
	try Body.Call(Seams)
	finally Seams.Restore()
	for Line in Lines
		if InStr(Line, "|ConfigMigration|")
			Text .= Line . "`n"
	return Text
}

_RCP_Paths(Root) {
	Source := Root . "\registry.toml"
	FileAppend("one", Source, "UTF-8-RAW")
	return [Source, Root . "\registry.cache"]
}

_RCP_Load(Paths, Code) {
	try AssertEqual("one", ConfigRegistryCacheLoad(Paths[1], Paths[2], Code, _RCA_Model, _RCA_Same)["source"])
	finally _ConfigRegistryPristineStore().Delete(Paths[1])
}





; =======================
; =======================
; ======= 2/ Load =======
; =======================
; =======================

_RCP_UsedCache(Root) {
	Paths := _RCP_Paths(Root), Code := CryptoSha256("reports")
	Log := _RCP_Lines((*) => _RCP_Load(Paths, Code))
	AssertContains(Log, "INFO|ConfigMigration|Registry parse cache miss")
	AssertFalse(InStr(Log, "WARNING"), "a first load is no fault")
	Log := _RCP_Lines((*) => AssertTrue(ConfigRegistryCacheFlushPending()))
	Bytes := ConfigRegistryCodec.Encode(Map("source", "one")).Size
	AssertContains(Log, "INFO|ConfigMigration|")
	AssertContains(Log, "(" . Bytes . " payload bytes)")
	Log := _RCP_Lines((*) => _RCP_Load(Paths, Code))
	AssertContains(Log, "INFO|ConfigMigration|Registry parse cache hit")
	AssertFalse(InStr(Log, "miss"), "a hit parses nothing")
}
Test("registry cache reports: a miss, a publication and a hit are told", _RCA_InFolder.Bind(_RCP_UsedCache))

_RCP_RefusedCache(Root) {
	Paths := _RCP_Paths(Root), Code := CryptoSha256("reports")
	Log := _RCP_Lines((*) => _RCP_Load(Paths, "short"))
	AssertContains(Log, "WARNING|ConfigMigration|Registry parse cache refused: Registry cache identity hashing failed")
	; The largest envelope that is read, then one byte more.
	Limit := 2 * 4194304
	for Row in [[Limit, "envelope is malformed"], [Limit + 1, "envelope could not be read"]] {
		File := FileOpen(Paths[2], "w", "UTF-8-RAW")
		File.RawWrite(Buffer(Row[1], 0x78))
		File.Close()
		Log := _RCP_Lines((*) => _RCP_Load(Paths, Code))
		AssertContains(Log, Row[2], "a cache of " . Row[1] . " bytes")
	}
}
Test("registry cache reports: a refused cache says why", _RCA_InFolder.Bind(_RCP_RefusedCache))

; Without an identity nothing is cached, and the settings still load.
_RCP_NoIdentity(Root) {
	global _ConfigRegistryCachePending
	Paths := _RCP_Paths(Root), Labels := []
	Parse(Source, Label) {
		Labels.Push(Label)
		return Map("source", Source)
	}
	Unknown(Seams) {
		Seams.Stub(ConfigRegistryCacheCodeIdentity, _TIOC_Raise.Bind("no parser"))
		AssertEqual("one", ConfigRegistryCacheLoad(Paths[1], Paths[2], , Parse, _RCA_Same)["source"])
	}
	Unhashed(Seams) {
		Seams.Stub(CryptoSha256, (*) => "x")
		AssertEqual("one", ConfigRegistryCacheLoad(Paths[1], Paths[2], Format("{:064}", 0), Parse, _RCA_Same)["source"])
	}
	AssertContains(_RCP_Lines(Unknown), "Registry parse cache refused: no parser")
	AssertContains(_RCP_Lines(Unhashed), "identity hashing failed")
	AssertFalse(_ConfigRegistryCachePending)
	AssertFalse(_ConfigRegistryPristineStore().Has(Paths[1]), "no copy is kept without its content hash")
	AssertEqual("the shipped migration registry", Labels[1], "a parse error names what it read")
}
Test("registry cache reports: an unknown identity only costs the cache", _RCA_InFolder.Bind(_RCP_NoIdentity))

; Every source that shapes the cached model takes part in its identity.
_RCP_IdentitySources() {
	Native := Func.Prototype.GetOwnPropDesc("Call").Call
	Read := Map(), Seams := _TXM_Seams()
	Seams.Stub(FSReadBytesStrict, (Path) => (Read[Path] := true, Native(FSReadBytesStrict, Path)))
	try ConfigRegistryCacheCodeIdentity()
	finally Seams.Restore()
	Names := Map()
	for Path in Read {
		SplitPath(Path, &Name)
		Names[Name] := true
	}
	for Name in ["migrate.ahk", "manifest_reader.ahk", "config_migration_ops.ahk", "registry_cache.ahk",
			"helpers.ahk", "inline_tables.ahk", "config_loader.ahk"]
		AssertTrue(Names.Has(Name), Name . " shapes the cached model")
	; Another AutoHotkey may parse otherwise: its caches are not reused.
	Hashed := []
	Seams.Stub(CryptoSha256, (Text) => (Hashed.Push(Text), "digest"))
	try AssertEqual("digest", ConfigRegistryCacheCodeIdentity())
	finally Seams.Restore()
	AssertContains(Hashed[1], A_AhkVersion . "`n")
	Seams.Stub(CryptoSha256Bytes, (*) => "short")
	try _RCA_Refuses(ConfigRegistryCacheCodeIdentity, "parser identity could not be hashed")
	finally Seams.Restore()
}
Test("registry cache reports: the identity covers every parser source", _RCP_IdentitySources)

; A compiled driver is known by its executable; a source tree by its parser files.
_RCP_IdentityOwners(Root) {
	AssertEqual(_ConfigRegistryExecutableIdentity(A_ScriptFullPath), ConfigRegistryCacheCodeIdentity(true))
	for Name in ["settings\engine\migration\migrate.ahk", "menu\engine\manifest_reader.ahk",
			"_generated\config_migration_ops.ahk"] {
		SplitPath(Root . "\" . Name, , &Folder)
		DirCreate(Folder)
		FileAppend("one", Root . "\" . Name, "UTF-8-RAW")
	}
	_RCA_Refuses(ConfigRegistryCacheCodeIdentity.Bind(false, Root),
		"Registry parser identity found no TOML parser source")
	DirCreate(Root . "\core\text\engine\toml")
	Parser := Root . "\core\text\engine\toml\helpers.ahk"
	FileAppend("one", Parser, "UTF-8-RAW")
	Before := ConfigRegistryCacheCodeIdentity(false, Root)
	AssertTrue(RegExMatch(Before, "^[0-9a-f]{64}$") > 0, "one parser file is enough")
	AssertEqual(Before, ConfigRegistryCacheCodeIdentity(false, Root))
	FileAppend("two", Parser, "UTF-8-RAW")
	AssertTrue(Before != ConfigRegistryCacheCodeIdentity(false, Root), "a changed parser is another")
}
Test("registry cache reports: a build and a source tree each have their own identity",
	_RCA_InFolder.Bind(_RCP_IdentityOwners))

; A commit's last digit and a size's first one cannot trade places.
_RCP_IdentityFields(Root) {
	global BUNDLE_VERSION, BUNDLE_COMMIT
	Saved := [BUNDLE_VERSION, BUNDLE_COMMIT], Seen := []
	try {
		BUNDLE_VERSION := "1.0.0"
		for Row in [["abc1", 23], ["abc12", 3]] {
			Path := Root . "\program" . A_Index . ".bin"
			FileAppend(Format("{:0" . Row[2] . "}", 0), Path, "UTF-8-RAW")
			FileSetTime("20260102030405", Path)
			BUNDLE_COMMIT := Row[1]
			Seen.Push(_ConfigRegistryExecutableIdentity(Path))
		}
	} finally BUNDLE_VERSION := Saved[1], BUNDLE_COMMIT := Saved[2]
	AssertTrue(Seen[1] != Seen[2])
}
Test("registry cache reports: two builds never share an identity", _RCA_InFolder.Bind(_RCP_IdentityFields))





; ==============================
; ==============================
; ======= 3/ Publication =======
; ==============================
; ==============================

; One publication with a file operation that fails; answers its log.
_RCP_FailedPublication(Root, Target, Answer) {
	global _ConfigRegistryCachePending
	_ConfigRegistryCachePending := {Path: Root . "\registry.cache", Identity: "id", Model: "m"}
	Body(Seams) {
		Seams.Stub(Target, Answer)
		AssertFalse(ConfigRegistryCacheFlushPending())
	}
	Log := _RCP_Lines(Body)
	AssertFalse(FileExist(Root . "\registry.cache"), "nothing is published")
	return Log
}

_RCP_FailedSteps(Root) {
	for Row in [[FSWriteCreateDurable, "stage could not be created"],
			[FSUtf8ExactMatches, "staging bytes could not be verified"],
			[FSAtomicMoveReplace, "stage could not be published"]] {
		Log := _RCP_FailedPublication(Root, Row[1], (*) => 0)
		AssertContains(Log, "WARNING|ConfigMigration|Registry cache could not be published: ")
		AssertContains(Log, Row[2])
		AssertFalse(InStr(Log, "ERROR"), "the stage was removed")
		AssertEqual(0, _RCA_Files(Root), "no stage is left: " . Row[2])
	}
}
Test("registry cache reports: each failed step of a publication is named and cleaned",
	_RCA_InFolder.Bind(_RCP_FailedSteps))

_RCP_StageThatStays(Root) {
	global _ConfigRegistryCachePending
	DirCreate(Root . "\blocked")
	_ConfigRegistryCachePending := {Path: Root . "\blocked", Identity: "id", Model: "m"}
	Body(Seams) {
		Seams.Stub(FSDelete, (*) => false)
		AssertFalse(ConfigRegistryCacheFlushPending())
	}
	Log := _RCP_Lines(Body)
	AssertContains(Log, "ERROR|ConfigMigration|Registry cache stage could not be retired: " . Root . "\blocked.")
	AssertEqual(1, _RCA_Files(Root))
}
Test("registry cache reports: a stage that cannot be removed is named",
	_RCA_InFolder.Bind(_RCP_StageThatStays))

; The stage lies beside the cache under a name of this process and publication.
_RCP_Stages(Root) {
	global _ConfigRegistryCachePending
	Native := Func.Prototype.GetOwnPropDesc("Call").Call
	Target := Root . "\registry.cache", Stages := [], Deleted := []
	Publish(Seams) {
		Seams.Stub(FSWriteCreateDurable, (Path, Text) => (Stages.Push(Path), Native(FSWriteCreateDurable, Path, Text)))
		Seams.Stub(FSDelete, (Path) => (Deleted.Push(Path), true))
		Loop 2 {
			_ConfigRegistryCachePending := {Path: Target, Identity: "id", Model: "m"}
			AssertTrue(ConfigRegistryCacheFlushPending())
		}
	}
	_RCP_Lines(Publish)
	AssertEqual(2, Stages.Length)
	for Stage in Stages
		AssertTrue(RegExMatch(Stage, "^\Q" . Target . "\E\." . A_ScriptHwnd . "\.\d+\.stage$") > 0, Stage)
	AssertTrue(Stages[1] != Stages[2])
	AssertEqual(0, Deleted.Length, "a published stage is gone already")
}
Test("registry cache reports: each publication has its own stage", _RCA_InFolder.Bind(_RCP_Stages))

_RCP_ForeignStage(Root) {
	global _ConfigRegistryCachePending
	_ConfigRegistryCachePending := {Path: Root . "\registry.cache", Identity: "id", Model: "m"}
	Taken(Seams) {
		Seams.Stub(FSWriteCreateDurable, (Path, Text) => (FileAppend("theirs", Path), 0))
		AssertFalse(ConfigRegistryCacheFlushPending())
	}
	_RCP_Lines(Taken)
	AssertEqual(1, _RCA_Files(Root), "a file this publication did not create stays")
}
Test("registry cache reports: a stage of someone else is left alone", _RCA_InFolder.Bind(_RCP_ForeignStage))

; An envelope no load could open again is not published.
_RCP_UnreadableEnvelope(Root) {
	global _ConfigRegistryCachePending
	_ConfigRegistryCachePending := {Path: Root . "\registry.cache", Identity: "two`nlines", Model: "m"}
	Log := _RCP_Lines((*) => AssertFalse(ConfigRegistryCacheFlushPending()))
	AssertContains(Log, "could not be published: Registry cache envelope is malformed")
	AssertEqual(0, _RCA_Files(Root))
	_ConfigRegistryCachePending := 1
	_RCA_Refuses(ConfigRegistryCacheFlushPending, "requires an owned pending model")
}
Test("registry cache reports: a cache is read back before it is published",
	_RCA_InFolder.Bind(_RCP_UnreadableEnvelope))





; ==========================
; ==========================
; ======= 4/ Nesting =======
; ==========================
; ==========================

; Maps are as deep as arrays may be: a key counts as a level, like its value.
_RCP_MapDepth() {
	Deepest := ConfigRegistryCodec.Encode(_RCP_Nested(128))
	Value := ConfigRegistryCodec.Decode(Deepest)
	Loop 128
		Value := Value["k"]
	AssertEqual(7, Value)
	_RCA_Refuses(() => ConfigRegistryCodec.Encode(_RCP_Nested(129)), "nesting")
	Hex := ""
	Loop 129
		Hex .= "010100000000" . "04010000006B000000"
	_RCA_Refuses(() => ConfigRegistryCodec.Decode(_RCA_Buffer(Hex . "0300")), "nesting")
	Arrays := ""
	Loop 128
		Arrays .= "0201000000"
	_RCA_Refuses(() => ConfigRegistryCodec.Decode(_RCA_Buffer(Arrays . "010100000000" . "0301" . "0301")),
		"nesting")
}
_RCP_Nested(Levels) {
	Value := 7
	Loop Levels
		Value := Map("k", Value)
	return Value
}
Test("registry cache reports: nested maps stop at the same depth as arrays", _RCP_MapDepth)

; Bytes that stop in the middle of a value, whatever the value.
_RCP_Truncated() {
	for Hex in ["01", "0100000000", "02", "020000", "020100000003", "03", "04", "040100", "0401000000", "04010000004100",
			"05", "0502000000000000", "06"]
		_RCA_Refuses(_RCA_DecodeFn(Hex), "truncated")
	for Row in [[-1, 1], [0, -1], [0, 5], [4, 1], [3, 2]]
		_RCA_Refuses(ConfigRegistryCodec.Need.Bind(ConfigRegistryCodec, Buffer(4, 0), Row*), "truncated")
	for Row in [[0, 0], [0, 4], [4, 0], [3, 1]]
		ConfigRegistryCodec.Need(Buffer(4, 0), Row*)
}
Test("registry cache reports: a value cut short is named as truncated", _RCP_Truncated)

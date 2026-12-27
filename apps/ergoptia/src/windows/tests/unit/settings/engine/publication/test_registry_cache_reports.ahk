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

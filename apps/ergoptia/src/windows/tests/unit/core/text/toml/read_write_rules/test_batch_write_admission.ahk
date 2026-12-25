; tests/unit/core/text/toml/read_write_rules/test_batch_write_admission.ahk

; ==============================================================================
; MODULE: TOML Batch Write Admission
; DESCRIPTION:
; A batch write either publishes one complete image or leaves the file as it
; was and says why. These cases cover its argument contract, each refusal, the
; two unchanged outcomes, the session refusals and the first-use stamp.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\toml_rule_helpers.ahk

_TBWB_File(Folder, Text) {
	static Sequence := 0
	Sequence += 1
	Path := Folder . "\f" . Sequence . ".toml"
	AssertEqual(1, FSWriteCreateDurable(Path, Text))
	return Path
}

; What Callback answers with the TomlWrite lines it logs, for one-line checks.
_TBWB_Refused(Expected, Callback) {
	Answer := "none"
	Run() {
		Answer := Callback()
	}
	Lines := _TFRB_Logged("TomlWrite", Run)
	AssertEqual("i:0", _TLSB_Show(Answer), "the write is refused: " . Expected)
	AssertEqual(1, Lines.Length, "one line says why: " . Expected)
	AssertContains(Lines[1], Expected)
}

_TBWB_Arguments() {
	Path := A_Temp . "\batch-arguments-never-written.toml"
	Row := [_TCWR_Set("a", "x", 1)]
	Mode := "ValueError: TOML_BatchWrite mode must be 'write' or 'build'"
	Prefix := "ValueError: ExactSectionPrefixes must contain non-empty strings"
	Surrogate := "ValueError: The text source contains an unpaired UTF-16 surrogate."
	Delete := "TypeError: Delete must be the Integer 0 or 1"
	Presence := "TypeError: Provided source presence must be Integer 0 or 1"
	Impl := (Rows, Prefixes, ModeName, Present := 0) => _TOML_BatchWriteImpl(Path, Rows, Prefixes, ModeName, "", Present)["content"]
	_TLSB_Rows(Impl, [
		["s:" . Chr(0xFEFF) . "[a]`nx = 1`n", Row, [], "build"], [Mode, Row, [], "other"], [Mode, Row, [], 1],
		["TypeError: ExactSectionPrefixes must be an Array", Row, "p", "build"], [Prefix, Row, [""], "build"], [Prefix, Row, ["p", 5], "build"],
		[Surrogate, Row, [Chr(0xD800)], "build"], [Surrogate, [_TCWR_Set(Chr(0xD800), "x", 1)], [], "build"],
		[Surrogate, [_TCWR_Set("a", Chr(0xDC00), 1)], [], "build"], [Presence, Row, [], "build", 2], [Presence, Row, [], "build", "1"],
		[Delete, [{ Section: "a", Key: "x", Delete: 2 }], [], "build"], [Delete, [{ Section: "a", Key: "x", Delete: "1" }], [], "build"]])
	AssertFalse(FileExist(Path))
	AssertEqual(60000, StaleTempAgeMs(), "an abandoned stage is one minute old")
}
Test("toml batch write: wrong arguments are refused before any file access", _TBWB_Arguments)

_TBWB_EmptyBatch() {
	Path := A_Temp . "\batch-empty-never-written.toml"
	AssertEqual("i:1", _TLSB_Show(TOML_BatchWrite(Path, [])))
	AssertEqual("i:1", _TLSB_Show(TOML_BatchWrite(Path, [], [], () => 1)))
	AssertEqual("i:0", _TLSB_Show(TOML_BatchWrite(Path, [], [], () => 0)), "an empty batch still asks its admission")
	AssertFalse(FileExist(Path), "an empty batch creates nothing")
}
Test("toml batch write: an empty batch only asks its admission", _TBWB_EmptyBatch)

_TBWB_Publication(Folder) {
	global _ParseTomlCache
	Mark := Chr(0xFEFF)
	Path := Folder . "\new.toml"
	AssertEqual("i:1", _TLSB_Show(TOML_Write("v", Path, "a", "x")))
	AssertEqual(Mark . '[a]`nx = "v"`n', FSReadUtf8Exact(Path), "a new file holds the canonical image")
	Cached := ParseTomlFile(Path)
	AssertEqual("i:1", _TLSB_Show(TOML_BatchWrite(Path, [_TCWR_Set("a", "x", 2)])))
	AssertFalse(_ParseTomlCache.Has(Path), "a published write retires the cached parse")
	AssertEqual(Mark . "[a]`nx = 2`n", FSReadUtf8Exact(Path))
	; The image already on disk, then a source kept for its own spelling.
	Kept := _TBWB_File(Folder, "r = 1`n[a]`nx=1`n")
	for Vector in [[Path, 2, "unchanged-image"], [Kept, 1, "unchanged-source"]] {
		; A closure cannot capture the loop's own variable.
		Target := Vector[1], Same := [_TCWR_Set("a", "x", Vector[2])], Before := FSReadUtf8Exact(Target)
		FileSetTime("20010101000000", Target, "M")
		ParseTomlFile(Target)
		AssertEqual("i:1", _TLSB_Show(TOML_BatchWrite(Target, Same)))
		AssertFalse(_ParseTomlCache.Has(Target), "an acknowledged no-op retires the cached parse")
		_TBWB_Refused("Refusing " . Vector[3] . " acknowledgment", () => TOML_BatchWrite(Target, Same, [], () => 0))
		AssertEqual("20010101000000", FileGetTime(Target, "M"), "nothing is written for " . Vector[3])
		AssertEqual(Before, FSReadUtf8Exact(Target))
	}
	_TBWB_Refused("No target was replaced", () => TOML_BatchWrite(Path, [_TCWR_Set("a", "x", 3)], [], () => 0))
	AssertEqual(Mark . "[a]`nx = 2`n", FSReadUtf8Exact(Path), "a refused admission replaces nothing")
	Stages := 0
	loop files, Folder . "\*.tmp"
		Stages += 1
	AssertEqual(0, Stages)
}
Test("toml batch write: a change publishes, a no-op does not, and an admission can stop both",
	() => _TFRB_InFolder(_TBWB_Publication))

_TBWB_SourceProblems(Folder) {
	global _ParseTomlCache, _TomlReadFailures, _TomlUnreadableFiles
	Row := [_TCWR_Set("a", "x", 1)]
	Broken := _TBWB_File(Folder, "[a]`ny = [`n1`n")
	_TBWB_Refused("parsing discarded 1 unterminated array(s)", () => TOML_BatchWrite(Broken, Row))
	Path := _TBWB_File(Folder, "[a]`nx=5`n")
	Cached := ParseTomlFile(Path)
	_TBWB_Refused("the source changed during candidate preparation", () => _TOML_BatchWriteImpl(Path, Row, [], "build", "[a]`n", 1))
	AssertTrue(_ParseTomlCache[Path] == Cached, "a detached build never touches the cache")
	_TBWB_Refused("the source changed during candidate preparation", () => _TOML_BatchWriteImpl(Path, Row, [], "write", "[a]`n", 1))
	AssertFalse(_ParseTomlCache.Has(Path), "a write retires the snapshot it found stale")
	_TBWB_Refused("the source changed during candidate preparation", () => _TOML_BatchWriteImpl(Path, Row, [], "build", "", 0))
	AssertEqual("[a]`nx=5`n", FSReadUtf8Exact(Path))
	Absent := Folder . "\absent.toml"
	_TBWB_Refused("its exact source image could not be read", () => _TOML_BatchWriteImpl(Absent, Row, [], "build", 0, 0))
	AssertTrue(TOML_ReadFailed(Absent) && !TOML_UnreadableFile(Absent), "an absent file is not an unreadable one")
	_TBWB_Refused("its exact source image could not be read", () => _TOML_BatchWriteImpl(Path, Row, [], "build", 0, 1))
	AssertTrue(TOML_ReadFailed(Path) && TOML_UnreadableFile(Path))
	_TLSB_Rows(_TOML_WriteSourceMatches, [["i:1", Path, 1, "[a]`nx=5`n"], ["i:0", Path, 1, "[A]`nx=5`n"], ["i:0", Path, 0, ""],
		["i:1", Absent, 0, ""], ["i:0", Absent, 1, ""]])
	Folder2 := Folder . "\folder.toml"
	DirCreate(Folder2)
	for Build in [TOML_BuildUpdatedContent, TOML_BuildConfigUpdatedContent]
		AssertEqual("{content=s:|kind=s:source_unreadable|status=s:error}", _TLSB_Show(Build(Folder2, Row)))
}
Test("toml batch write: a broken, moved or unreadable source is never rewritten", () => _TFRB_InFolder(_TBWB_SourceProblems))

_TBWB_BuildResults(Folder) {
	Path := _TBWB_File(Folder, "[a]`nx=5`n"), Mark := Chr(0xFEFF)
	Row := [_TCWR_Set("a", "x", 1)]
	AssertEqual("{content=s:" . Mark . "[a]`nx = 1`n|kind=s:rendered|preserve_source=i:0|source_content=s:[a]`nx=5`n|source_present=i:1|status=s:ok}",
		_TLSB_Show(TOML_BuildUpdatedContent(Path, Row)))
	AssertEqual("{content=s:[a]`nx = 1`n|kind=s:rendered|preserve_source=i:0|source_content=s:[a]`nx=5`n|source_present=i:1|status=s:ok}",
		_TLSB_Show(TOML_BuildConfigUpdatedContent(Path, Row)))
	AssertEqual("{content=s:" . Mark . "[a]`nx = 1`n|kind=s:rendered|preserve_source=i:0|source_content=s:|source_present=i:0|status=s:ok}",
		_TLSB_Show(TOML_BuildUpdatedContent(Folder . "\absent.toml", Row)))
	Good(Changes*) {
		Result := Map("status", "ok", "kind", "rendered", "content", "c")
		loop Changes.Length // 2
			Result[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
		return Result
	}
	Failed := "{content=s:|kind=s:render_failed|status=s:error}"
	Rows := [["{content=s:c|kind=s:rendered|source_content=s:old|source_present=i:1|status=s:ok}", Good(), 1, "old"], [Failed, false, 1, "old"],
		[Failed, Good("status", "error"), 1, "old"], [Failed, Good("status", "OK"), 1, "old"], [Failed, Good("status", 1), 1, "old"],
		[Failed, Good("kind", "other"), 1, "old"], [Failed, Good("kind", 1), 1, "old"], [Failed, Good("content", 1), 1, "old"]]
	for Missing in ["status", "kind", "content"] {
		Partial := Good()
		Partial.Delete(Missing)
		Rows.Push([Failed, Partial, 1, "old"])
	}
	_TLSB_Rows(_TOML_FinalizeBuildResult, Rows)
}
Test("toml batch write: a detached build returns its image with the source it saw", () => _TFRB_InFolder(_TBWB_BuildResults))

_TBWB_StageReadback(Folder) {
	Path := _TBWB_File(Folder, "Image")
	Unreadable(Ignored) {
		throw Error("unreadable")
	}
	_TLSB_Rows(_TOML_StageMatches, [["i:1", Path, "Image"], ["i:0", Path, "image"], ["i:0", Path, "Imag"], ["i:0", Folder . "\none", "Image"],
		["i:1", "stage", "x", (Name) => Name == "stage" ? "x" : "y"], ["i:0", "stage", "5", (Name) => 5], ["i:0", "stage", "", Unreadable]])
}
Test("toml batch write: a stage is admitted only when it reads back exactly", () => _TFRB_InFolder(_TBWB_StageReadback))

; Runs Callback and removes every session refusal it left for Path.
_TBWB_ReleasingRefusals(Path, Callback) {
	try Callback()
	finally {
		if _TOML_WriteRefusals().Has(_TOML_WriteRefusalKey(Path))
			_TOML_WriteRefusals().Delete(_TOML_WriteRefusalKey(Path))
	}
}

_TBWB_Flushes(Folder) {
	Path := _TBWB_File(Folder, "[a]`nx=5`n"), Row := [_TCWR_Set("a", "x", 1)]
	Write(Refuse) => _TOML_BatchWriteImpl(Path, Row, [], "write", , , false, 0, (Handle, Phase) => Phase == Refuse ? 0 : 1)
	_TBWB_Refused("No target was replaced", () => Write("stage"))
	AssertEqual("[a]`nx=5`n", FSReadUtf8Exact(Path))
	AssertEqual("", TOML_WriteRefusal(Path), "a write that replaced nothing can be tried again")
	Published() {
		_TBWB_Refused("This session refuses further writes until restart", () => Write("published"))
		AssertEqual(Chr(0xFEFF) . "[a]`nx = 1`n", FSReadUtf8Exact(Path), "the rename did happen")
		AssertTrue(_TOML_SessionHasPartialPublication(Path))
		_TBWB_Refused("writes to it are refused for this session (a native publication in this session was not fully acknowledged",
			() => TOML_BatchWrite(Path, [_TCWR_Set("a", "x", 2)]))
		AssertEqual(Chr(0xFEFF) . "[a]`nx = 1`n", FSReadUtf8Exact(Path))
	}
	_TBWB_ReleasingRefusals(Path, Published)
}
Test("toml batch write: a rename without its flush blocks the session's next writes", () => _TFRB_InFolder(_TBWB_Flushes))

_TBWB_SessionRefusals() {
	Path := "C:\Refusals-Never-Written\A.toml", Alias := "c:/refusals-never-written/a.TOML"
	Partial := "a native publication in this session was not fully acknowledged; restart before further writes"
	Contract := "ValueError: TOML_RefuseWrites needs a path and a reason"
	Receipt := "ValueError: A partial TOML publication requires a real incomplete rename receipt."
	Run() {
		AssertEqual("", TOML_WriteRefusal(Path))
		AssertEqual("i:0", _TLSB_Show(_TOML_SessionHasPartialPublication(Path)))
		_TLSB_Rows(TOML_RefuseWrites, [[Contract, "", "r"], [Contract, 5, "r"], [Contract, Path, ""], [Contract, Path, 5]])
		TOML_RefuseWrites(Path, "first")
		AssertEqual("first", TOML_WriteRefusal(Alias), "one file has one refusal whatever its spelling")
		AssertFalse(_TOML_SessionHasPartialPublication(Path), "a plain refusal is no publication")
		_TBWB_Refused("(first)", () => TOML_BatchWrite(Alias, []))
		TOML_RefuseWrites(Alias, "second")
		AssertEqual("second", TOML_WriteRefusal(Path))
		_TLSB_Rows(_TOML_RecordPartialPublication, [[Receipt, Path, 0], [Receipt, Path, { renamed: false, durable: false }], [Receipt, Path, { renamed: true, durable: true }]])
		AssertEqual("second", TOML_WriteRefusal(Path), "a refused receipt records nothing")
		_TOML_RecordPartialPublication(Path, { renamed: true, durable: false })
		AssertEqual(Partial, TOML_WriteRefusal(Alias))
		AssertEqual("i:1", _TLSB_Show(_TOML_SessionHasPartialPublication(Alias)))
		TOML_RefuseWrites(Path, "third")
		AssertEqual("third", TOML_WriteRefusal(Path))
		AssertEqual("i:1", _TLSB_Show(_TOML_SessionHasPartialPublication(Path)), "a later reason keeps the recorded effect")
	}
	_TBWB_ReleasingRefusals(Path, Run)
	_TLSB_Rows(_TOML_SessionHasPartialPublication, [["i:0", ""], ["i:0", 5]])
}
Test("toml refusals: one file keeps its latest reason and its partial publication", _TBWB_SessionRefusals)

_TBWB_FirstUseStamp() {
	Path := A_Temp . "\batch-first-use-never-written.toml"
	Stamp := "[_meta]`nschema_version = " . ConfigMigrateCurrentVersion() . "`n"
	Image(Rows) {
		Result := _TOML_BatchWriteImpl(Path, Rows, [], "build", "", 0, true)
		return Result["content"] . (Result["preserve_source"] ? "unchanged" : "")
	}
	_TLSB_Rows(Image, [["s:" . Stamp . "[a]`nx = 1`n", [_TCWR_Set("a", "x", 1)]], ["s:unchanged", [_TCWR_Delete("a", "x")]], ["s:unchanged", []],
		["s:" . Stamp . "[a]`nx = 1`n", [{ Section: "a", Key: "x", Value: 1, Delete: 0 }]],
		["s:[_meta]`nschema_version = 1`n[a]`nx = 1`n", [_TCWR_Set("a", "x", 1), _TCWR_Set("_meta", "schema_version", 1)]],
		["s:" . Stamp . "x = 1`n", [_TCWR_Set("_meta", "x", 1)]],
		["s:_meta = {schema_version = 1}`n", [_TCWR_Set("", "_meta", Map("schema_version", 1))]]])
	Rows := [_TCWR_Set("a", "x", 1)]
	Image(Rows)
	AssertEqual(1, Rows.Length, "the caller's rows are not changed")
}
Test("toml config write: a file created by a save carries the current schema once", _TBWB_FirstUseStamp)

_TBWB_TwinCause() {
	Path := A_Temp . "\batch-twin-never-written.toml"
	Build(Value, Source := "X = 1`nx = 2`n") => _TOML_BatchWriteImpl(Path, [_TCWR_Set("", "x", Value)], [], "build", Source, 0, true)
	TOML_TakeCaseTwinRefusal()
	_TBWB_Refused("Case twins in the source leave x without one destination", () => Build(3))
	AssertEqual("x", TOML_TakeCaseTwinRefusal())
	AssertEqual("", TOML_TakeCaseTwinRefusal(), "the cause is read once")
	_TBWB_Refused("Case twins in the source leave x", () => Build(3))
	AssertTrue(Build(2) is Map, "the value the source holds is no change")
	AssertEqual("", TOML_TakeCaseTwinRefusal(), "a later write forgets the cause")
	_TBWB_Refused("Cannot retain an unclassified configuration source record", () => Build(3, "junk`n"))
	AssertEqual("", TOML_TakeCaseTwinRefusal(), "another refusal names no twin")
}
Test("toml config write: the twin that refused a write is told once", _TBWB_TwinCause)

_TBWB_ConfigLease(Folder) {
	Path := _TBWB_File(Folder, _CMJFixtureCurrentSource("[a]`nx = 1`n"))
	AssertEqual("current", ConfigMigrateBoot(Path)["status"])
	AssertEqual("i:1", _TLSB_Show(TOML_ConfigBatchWrite(Path, [_TCWR_Set("a", "x", 2)])))
	AssertFalse(ConfigWriteLeaseBusy(), "the write returns the lease it took")
	Owner := _ConfigWriteLeaseTryAcquire(Path, "toml-batch-test")
	AssertTrue(Owner is Object)
	try {
		AssertEqual("i:1", _TLSB_Show(TOML_ConfigBatchWrite(Path, [_TCWR_Set("a", "x", 3)])))
		AssertTrue(_ConfigWriteLeaseOwns(Owner, Path), "a borrowed lease stays with its owner")
	} finally _ConfigWriteLeaseRelease(Owner)
	AssertFalse(ConfigWriteLeaseBusy())
	AssertEqual("i:0", _TLSB_Show(TOML_ConfigBatchWrite(Path, [_TCWR_Set("a", "x", 4)], [], () => 0)))
	AssertFalse(ConfigWriteLeaseBusy(), "a refused write returns the lease too")
	AssertContains(FSReadUtf8Exact(Path), "[a]`nx = 3`n")
}
Test("toml config write: the write lease is taken, borrowed and returned", () => _TFRB_InFolder(_TBWB_ConfigLease))

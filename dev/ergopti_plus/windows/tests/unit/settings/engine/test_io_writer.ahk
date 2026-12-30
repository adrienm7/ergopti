; tests/unit/settings/engine/test_io_writer.ahk

; ==============================================================================
; MODULE: Durable writer outcome and typed updates
; DESCRIPTION:
; What the real TOML writer leaves on disk through the gateway, the durable
; outcome a caller reads after a success or a refusal, and the Boolean typing
; restored before persistence.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Real writer =======
; ==============================
; ==============================

_TIOW_RealWriterWritesExactlyTheRow() {
	Path := _TIOC_File("[keep]`nvalue = 1`n")
	AssertTrue(ConfigCommitUpdates(Path, [{ Section: "a", Key: "b", Value: "v" }], "real write"))
	Text := StrReplace(FileRead(Path, "UTF-8"), "`r")
	AssertContains(Text, "[keep]`nvalue = 1`n")
	AssertContains(Text, '[a]`nb = "v"`n')
	_TIOC_AssertFree(Path)
	FileDelete(Path)
}
Test("io writer: a commit adds its row and keeps the other settings", _TIOW_RealWriterWritesExactlyTheRow)

_TIOW_GuardedPublication() {
	Path := _TIOC_File()
	Before := FileRead(Path, "RAW").Size
	AssertFalse(ConfigCommitUpdates(Path, _TIOC_Rows("v"), "admission no", 0, _TIOC_Notify, 0, 0, 0, (*) => false))
	AssertEqual(Before, FileRead(Path, "RAW").Size, "a refused admission leaves the file alone")
	Log := _TIOC_Logged(() => AssertFalse(ConfigCommitUpdates(Path, _TIOC_Rows("v"), "admission custom",
		_TIOC_Writer.Bind([true]), _TIOC_Notify, 0, 0, 0, (*) => true)))
	AssertContains(Log, "a guarded publication cannot invoke an unqualified custom writer")
	AssertEqual("", _TIOC_Trace())
	AssertTrue(ConfigCommitUpdates(Path, _TIOC_Rows("v"), "admission yes", 0, _TIOC_Notify, 0, 0, 0, (*) => true))
	AssertContains(FileRead(Path, "UTF-8"), 'b = "v"')
	FileDelete(Path)
}
Test("io writer: an admission predicate guards the publication", _TIOW_GuardedPublication)





; ==================================
; ==================================
; ======= 2/ Durable outcome =======
; ==================================
; ==================================

; Borrowed commit under a real lease, returning the outcome Map it filled.
_TIOW_Outcome(Path, WriterFn, &Result) {
	Outcome := Map()
	Token := _ConfigWriteLeaseTryAcquire(Path, "io-borrowed")
	try Result := ConfigCommitBorrowedUpdates(Token, Path, _TIOC_Rows("v"), "borrowed", WriterFn, _TIOC_Notify, Outcome)
	finally _ConfigWriteLeaseRelease(Token)
	return Outcome
}

_TIOW_Scribble(Answer, Path, Updates) {
	FileAppend("# changed`n", Path, "UTF-8-RAW")
	return Answer
}

_TIOW_OutcomeTellsUnchangedFromUnknown() {
	Result := ""
	Path := _TIOC_File()
	Outcome := _TIOW_Outcome(Path, (*) => true, &Result)
	AssertTrue(Result)
	AssertEqual("committed", Outcome["status"])
	AssertTrue(Outcome["committed"])
	for Writer in [(*) => false, _TIOC_Raise.Bind("disk")] {
		Outcome := _TIOW_Outcome(Path, Writer, &Result)
		AssertFalse(Result)
		AssertEqual("refused", Outcome["status"], "an untouched file is a refusal")
		AssertFalse(Outcome.Has("committed"))
	}
	Outcome := _TIOW_Outcome(Path, _TIOW_Scribble.Bind(false), &Result)
	AssertEqual("unknown", Outcome["status"], "a touched file is not a clean refusal")
	FileDelete(Path)
	Outcome := _TIOW_Outcome(Path, (*) => false, &Result)
	AssertEqual("refused", Outcome["status"], "a file absent before and after is unchanged")
	Outcome := _TIOW_Outcome(Path, _TIOW_Scribble.Bind(false), &Result)
	AssertEqual("unknown", Outcome["status"])
	FileDelete(Path)
}
Test("io writer: the outcome separates a clean refusal from an unknown one", _TIOW_OutcomeTellsUnchangedFromUnknown)

_TIOW_BorrowedOwnerMustOwnThePath() {
	Path := _TIOC_File()
	Token := _ConfigWriteLeaseTryAcquire(Path, "io-borrowed")
	_ConfigWriteLeaseRelease(Token)
	Log := _TIOC_Logged(() => AssertFalse(ConfigCommitBorrowedUpdates(Token, Path, _TIOC_Rows("v"),
		"stale", _TIOC_Writer.Bind([true]), _TIOC_Notify)))
	AssertContains(Log, "the borrowed configuration owner is stale or owns another path")
	AssertEqual("", _TIOC_Trace())
	Token := _ConfigWriteLeaseTryAcquire(Path, "io-borrowed")
	AssertTrue(ConfigCommitBorrowedUpdates(Token, Path, _TIOC_Rows("v"), "live", _TIOC_Writer.Bind([true]), _TIOC_Notify))
	AssertTrue(_ConfigWriteLeaseOwns(Token, Path), "the borrower keeps its lease")
	_ConfigWriteLeaseRelease(Token)
	FileDelete(Path)
}
Test("io writer: a borrowed commit needs a live owner and keeps it", _TIOW_BorrowedOwnerMustOwnThePath)





; ================================
; ================================
; ======= 3/ Typed updates =======
; ================================
; ================================

_TIOW_TypedRowsRestoreBooleans() {
	Source := [
		{ Section: "category_enabled", Key: "layout", Value: 1 },
		{ Section: "category_enabled", Key: "shortcuts", Value: 0 },
		{ Section: "category_enabled", Key: "tap_holds", Value: TOML_Bool(false) },
		{ Section: "script", Key: "locale", Value: "en" },
		{ Section: "category_enabled", Key: "layout", Delete: 1 }]
	Typed := _ConfigPrepareTypedUpdates(Source)
	AssertEqual(5, Typed.Length)
	AssertTrue(Typed[1].Value is TOML_Bool)
	AssertEqual(1, Typed[1].Value.Value)
	AssertEqual(0, Typed[2].Value.Value)
	AssertEqual(0, Typed[3].Value.Value)
	AssertEqual("en", Typed[4].Value)
	AssertEqual(1, Typed[5].Delete)
	AssertEqual(1, Source[1].Value, "the caller's rows are not rewritten")
	AssertFalse(Source[1].Value is TOML_Bool)
}
Test("io writer: schema Booleans are typed on copies only", _TIOW_TypedRowsRestoreBooleans)

_TIOW_TypedRowsRefuseBadValues() {
	AssertThrows(() => _ConfigPrepareTypedUpdates("no"), "a batch is an Array")
	AssertThrows(() => _ConfigPrepareTypedUpdates([{ Section: "category_enabled", Key: "layout", Value: 2 }]))
	AssertThrows(() => _ConfigPrepareTypedUpdates([{ Section: "category_enabled", Key: "layout", Value: "yes" }]))
	Sentinel := TOML_Bool(true)
	Sentinel.Value := 3
	AssertThrows(() => _ConfigPrepareTypedUpdates([{ Section: "category_enabled", Key: "layout", Value: Sentinel }]))
}
Test("io writer: a non-Boolean in a Boolean setting is refused", _TIOW_TypedRowsRefuseBadValues)

; tests/unit/settings/engine/migration/journal_edges/test_records_cleanup_edges.ahk

; ==============================================================================
; MODULE: Migration Record and Cleanup Edges
; DESCRIPTION:
; Corners of the physical record scan, the respeller and the unused-key cleanup:
; where a quoted or nested spelling must not be edited, what the cleanup offers,
; and what it says when it removes nothing.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\long_temp.ahk

_MJR_NewDir() {
	static Seq := 0
	Seq += 1
	Dir := TestLongTemp() . "\driver_test_records_edges_" . A_TickCount . "_" . Seq
	DirCreate(Dir)
	return Dir
}

; Runs Body(Path) over a private file holding Source.
_MJR_With(Source, Body) {
	Dir := _MJR_NewDir(), Path := Dir . "\cleanup.toml"
	try {
		AssertTrue(FSWriteDurable(Path, Source))
		Body(Path)
	} finally DirDelete(Dir, true)
}

; Every line the logger emits while Body runs.
_MJR_Log(Body) {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body()
	finally LoggerClearTestSink()
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}





; ===================================
; ===================================
; ======= 1/ Physical records =======
; ===================================
; ===================================

_MJR_ExtraClosingQuotesStayInTheString() {
	Three := Chr(34) . Chr(34) . Chr(34)
	Scan := _ConfigMigrateRecordScan("values = [ " . Three . "a" . Three . Chr(34) . "]`nnext = 1`n")
	AssertEqual(2, Scan.Records.Length, "a fourth closing quote does not swallow the bracket after it")
	AssertEqual("next", Scan.Records[2].Key)
}
Test("config migrate records: quotes after a multiline string close stay part of it (record-lexer-quote-run)",
	_MJR_ExtraClosingQuotesStayInTheString)

_MJR_BracketInLiteralStringIsText() {
	Scan := _ConfigMigrateRecordScan("open = 'a [ {'`nnext = 1`n")
	AssertEqual(2, Scan.Records.Length, "a bracket inside a literal string opens nothing")
}
Test("config migrate records: a literal string hides its brackets (record-lexer-literal)",
	_MJR_BracketInLiteralStringIsText)

_MJR_KeyEndsAtTheUnquotedEquals() {
	Quote := Chr(34)
	Escaped := Quote . "a\" . Quote . "=b" . Quote
	AssertEqual(Escaped, _ConfigMigrateRecordAssignmentKey(Escaped . " = 1"), "an escaped quote does not close the key")
	AssertEqual("'a=b'", _ConfigMigrateRecordAssignmentKey("'a=b' = 1"), "a literal key holds its equals sign")
	AssertEqual("", _ConfigMigrateRecordAssignmentKey("name # = 2"), "a commented equals sign assigns nothing")
}
Test("config migrate records: an assignment key is cut at its first unquoted equals (record-assignment-key)",
	_MJR_KeyEndsAtTheUnquotedEquals)

_MJR_TablesUnderAnArrayAreNotAddressable() {
	Scan := _ConfigMigrateRecordScan("[[list]]`n[list.sub]`nchoice = 1`n[plain]`nchoice = 2`n")
	AssertFalse(Scan.Records[1].Addressable, "a child table of an array belongs to one element")
	AssertTrue(Scan.Records[2].Addressable)
}
Test("config migrate records: a child table of a table array cannot be edited (record-array-child)",
	_MJR_TablesUnderAnArrayAreNotAddressable)

_MJR_PrefixRenameNeedsAddressableKeys() {
	Registry := ConfigMigrateValidateRegistry(_ConfigMigrateParse('[registry]`ncurrent_version = 2`nunstamped_version = 1`n'
		. '[steps.v1_to_v2]`nfrom = 1`nto = 2`ndrivers = ["ahk"]`nreason = "r"`n'
		. 'ops = [{ op = "rename_prefix", section = "source", prefix = "old_", to_prefix = "new_" }]`n', "prefix registry"))
	Plan := ConfigMigratePlan('[source]`n"old_choice" = 1`n', Registry, "ahk")
	AssertEqual("failed", Plan["outcome"])
	AssertContains(Plan["detail"], "not an addressable physical TOML record", "the source check names the key it cannot move")
}
Test("config migrate records: a prefix rename refuses a quoted source key (record-prefix-source)",
	_MJR_PrefixRenameNeedsAddressableKeys)

_MJR_ATableHeaderOccupiesItsName() {
	AssertThrows(() => _ConfigMigrateRenderRecords("[foo.bar]`n",
		[{ Section: "foo", Key: "bar", Value: 2 }], []), "a new value cannot take the name of an existing table")
}
Test("config migrate records: a new value never takes an existing table name (record-target-header)",
	_MJR_ATableHeaderOccupiesItsName)

_MJR_IdentitiesKeepSectionAndKeyApart() {
	Built := _ConfigMigrateRenderRecords("[ab]`nc = 1`n[a]`nbc = 2`n",
		[{ Section: "ab", Key: "c", Value: 3 }, { Section: "a", Key: "bc", Value: 4 }], [])
	AssertEqual("[ab]`nc = 3`n[a]`nbc = 4`n", Built["content"], "ab.c and a.bc are two different settings")
}
Test("config migrate records: two settings with joined names are both edited (record-identity)",
	_MJR_IdentitiesKeepSectionAndKeyApart)





; ========================================
; ========================================
; ======= 2/ Hand-edited spellings =======
; ========================================
; ========================================

_MJR_RespellRefusesATableInsideAnArray() {
	Addressed := Map("tables", Map("a.b", true), "sources", Map("a.b", true))
	Message := ""
	try ConfigMigrateRespell('[[a]]`n[a."b"]`nk = 1`n', Addressed)
	catch as Err
		Message := Err.Message
	AssertContains(Message, "cannot be respelled", "the refusal names the hand-edited table")
}
Test("config respell: a quoted table inside a table array is refused by name (config-respell-array-child)",
	_MJR_RespellRefusesATableInsideAnArray)





; =====================================
; =====================================
; ======= 3/ Unused key preview =======
; =====================================
; =====================================

_MJR_OnlyTheRetiredRootReceiptAccepts() {
	Entry := Map()
	Entry.CaseSense := "On"
	Entry.Set("section", "layout", "key", "", "kind", "section", "value", "{}")
	Receipt := _ConfigUnusedKeysRetiredRootReceipt(Entry, "C:\x\config.toml", "source")
	Entry["retired_root_receipt"] := Receipt
	AssertFalse(Receipt.Accepts(Entry, "C:\x\config.toml", "source"),
		"a current section is never removed as the whole retired root")
}
Test("unused keys: a receipt for a current section is refused (unused-root-receipt)",
	_MJR_OnlyTheRetiredRootReceiptAccepts)

_MJR_EmptyRetiredArrayIsOfferedWhole() {
	_MJR_With("[[ahk.x]]`n", Body)
	Body(Path) {
		Scan := ConfigUnusedKeysFind(Path)
		AssertEqual("ok", Scan["status"])
		AssertEqual(1, Scan["keys"].Length)
		AssertEqual("ahk", Scan["keys"][1]["section"], "an empty retired table array goes with its whole root")
	}
}
Test("unused keys: an empty retired table array is offered as the whole root (unused-root-array)",
	_MJR_EmptyRetiredArrayIsOfferedWhole)

_MJR_HeaderInsideAStringIsUnsupported() {
	Three := Chr(34) . Chr(34) . Chr(34)
	_MJR_With("[a]`ns = " . Three . "`n[ahk.x]`ny = 1`n" . Three . "`n", Body)
	Body(Path) {
		Scan := ConfigUnusedKeysFind(Path)
		AssertEqual("unsupported", Scan["status"], "text inside a string is not a retired section")
		AssertEqual(0, Scan["keys"].Length)
	}
}
Test("unused keys: a header written inside a string offers nothing (unused-string-header)",
	_MJR_HeaderInsideAStringIsUnsupported)

_MJR_TableArrayOverASettingIsOffered() {
	_MJR_With("[[layout.ergopti_base]]`n", Body)
	Body(Path) {
		Keys := ConfigUnusedKeysFind(Path)["keys"]
		AssertEqual(1, Keys.Length, "a table array where a switch lives is outdated")
		AssertEqual("layout|ergopti_base|leaf", Keys[1]["section"] . "|" . Keys[1]["key"] . "|" . Keys[1]["kind"])
	}
}
Test("unused keys: a table array written over a setting is offered (unused-outdated-array)",
	_MJR_TableArrayOverASettingIsOffered)

_MJR_UnknownChildOfAFeatureIsOffered() {
	_MJR_With('[hotstrings.autocorrection]`nbrands_consumer = { enabled = true, future = "x" }`n', Body)
	Body(Path) {
		Keys := ConfigUnusedKeysFind(Path)["keys"]
		AssertEqual(1, Keys.Length)
		AssertEqual("hotstrings.autocorrection.brands_consumer|future",
			Keys[1]["section"] . "|" . Keys[1]["key"], "the loader ignores this child, so cleanup offers it")
	}
}
Test("unused keys: an unknown child of an inline feature is offered (unused-feature-child)",
	_MJR_UnknownChildOfAFeatureIsOffered)





; =====================================
; =====================================
; ======= 4/ Unused key removal =======
; =====================================
; =====================================

_MJR_RetiredRootPreviewIsUsedOnce() {
	Source := _CUK_CurrentMetadata() . "[[ahk.x]]`n"
	_MJR_With(Source, Body)
	Body(Path) {
		_CUK_AdmitCurrentSource(Path)
		Keys := ConfigUnusedKeysFind(Path)["keys"]
		AssertEqual("removed", ConfigUnusedKeysRemove(Path, Keys, "s1")["status"])
		AssertFalse(Keys[1]["retired_root_receipt"].Accepts(Keys[1], Path, Source), "the removal spends the preview")
		AssertTrue(FSWriteDurable(Path, Source))
		Result := ConfigUnusedKeysRemove(Path, Keys, "s1b")
		AssertTrue(Result["status"] != "removed", "a used preview cannot remove the section a second time")
		AssertEqual(Source, FSReadUtf8Exact(Path))
	}
}
Test("unused keys: a whole-root preview removes once (unused-root-once)",
	_MJR_RetiredRootPreviewIsUsedOnce)

_MJR_ReceiptLostDuringBackupIsNamed() {
	_MJR_With("[[ahk.x]]`n", Body)
	Body(Path) {
		Keys := ConfigUnusedKeysFind(Path)["keys"]
		Backup(Target, Content) {
			Keys[1].Delete("retired_root_receipt")
			return FSWriteCreateDurable(Target, Content)
		}
		Remove() => ConfigUnusedKeysRemove(Path, Keys, "s2", Backup)
		Text := _MJR_Log(Remove)
		AssertContains(Text, "lost its private source receipt", "the log says why nothing was removed")
		AssertEqual("[[ahk.x]]`n", FSReadUtf8Exact(Path))
	}
}
Test("unused keys: a preview that loses its receipt during the backup says so (unused-root-lost)",
	_MJR_ReceiptLostDuringBackupIsNamed)

_MJR_RefusedWriteNamesTheCleanup() {
	_MJR_With("[stale]`nk = 1`n", Body)
	Body(Path) {
		Keys := ConfigUnusedKeysFind(Path)["keys"]
		Remove() => ConfigUnusedKeysRemove(Path, Keys, "s3", 0, (*) => 0)
		AssertContains(_MJR_Log(Remove), "the unused configuration key cleanup",
			"a refused save names the operation that asked for it")
	}
}
Test("unused keys: a refused write names the cleanup in the log (unused-refusal-context)",
	_MJR_RefusedWriteNamesTheCleanup)

_MJR_StalePreviewIsAWarningNotAnError() {
	_MJR_With("[stale]`nk = 1`n", Body)
	Body(Path) {
		Keys := ConfigUnusedKeysFind(Path)["keys"]
		Remove() => ConfigUnusedKeysRemove(Path, Keys, "s4", 0, 0, "another image")
		Text := _MJR_Log(Remove)
		AssertContains(Text, "Cleanup deferred")
		AssertFalse(InStr(Text, "Unused-key cleanup of"), "a file edited meanwhile is not a failed cleanup")
	}
}
Test("unused keys: a stale preview is logged as deferred, not as a failure (unused-stale-log)",
	_MJR_StalePreviewIsAWarningNotAnError)

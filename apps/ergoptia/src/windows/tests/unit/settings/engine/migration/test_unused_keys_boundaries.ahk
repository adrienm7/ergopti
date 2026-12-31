; tests/unit/settings/engine/migration/test_unused_keys_boundaries.ahk

; ==============================================================================
; MODULE: Unused Key Cleanup Boundaries
; DESCRIPTION:
; Edges of the unused-key cleanup: which sections are retired, what a preview
; may claim, how the list is capped, and every refusal that must leave
; config.toml byte for byte as it was.
; ==============================================================================

#Requires AutoHotkey v2.0

_UKB_Row(Section, Key, Value) {
	return Map("section", Section, "key", Key, "kind", "leaf", "value", Value)
}





; ===================================
; ===================================
; ======= 1/ Names and limits =======
; ===================================
; ===================================

_UKB_OnlyTheAhkSegmentIsRetired() {
	for Section in ["ahk", "ahk.layout", '"ahk".x']
		AssertTrue(_ConfigUnusedKeysRetiredSection(Section), "retired: " . Section)
	for Section in ["", "AHK", "ahkx", "x.ahk", "layout"]
		AssertFalse(_ConfigUnusedKeysRetiredSection(Section), "current: " . Section)
}
Test("unused keys boundaries: only the exact ahk segment is retired", _UKB_OnlyTheAhkSegmentIsRetired)

_UKB_UnderSectionIsSegmentExact() {
	AssertTrue(_ConfigUnusedKeysUnderSection("a.b", "a.b"))
	AssertTrue(_ConfigUnusedKeysUnderSection("a.b.c", "a.b"))
	for Name in ["", "a", "a.bc", "a.B", "x.a.b"]
		AssertFalse(_ConfigUnusedKeysUnderSection(Name, "a.b"), "not under: " . Name)
}
Test("unused keys boundaries: a section is under another by whole segments", _UKB_UnderSectionIsSegmentExact)

_UKB_OnlyAnExactMarkerIsSectionOnly() {
	Marker(Section := "ahk.x", Key := "", Kind := "section", Value := 1) {
		return Map("section", Section, "key", Key, "kind", Kind, "section_only", Value)
	}
	AssertFalse(_ConfigUnusedKeysSectionOnly(Map("section", "ahk.x", "key", "", "kind", "section")))
	AssertTrue(_ConfigUnusedKeysSectionOnly(Marker()))
	for Forged in [Marker(, , , "1"), Marker(, , , 2), Marker(, , , 0), Marker(, , "leaf"), Marker(, "k"),
		Marker("layout")]
		AssertThrows(_ConfigUnusedKeysSectionOnly.Bind(Forged), "a forged marker is refused")
}
Test("unused keys boundaries: an empty retired section needs its exact marker", _UKB_OnlyAnExactMarkerIsSectionOnly)

_UKB_BackupSitsBesideTheFile() {
	AssertEqual("C:\d\config.backup-S.toml", ConfigUnusedKeysBackupPath("C:\d\config.toml", "S"))
	AssertEqual("C:\d\config.backup-S", ConfigUnusedKeysBackupPath("C:\d\config", "S"))
	AssertEqual("C:\d\a.b.backup-S.toml", ConfigUnusedKeysBackupPath("C:\d\a.b.toml", "S"))
	; macOS and Linux name it so too. ".backup-S.toml" has no name before ".backup-":
	; it is not known as a copy, and the hotstrings folder would load it as a file.
	Copy := ConfigUnusedKeysBackupPath("C:\d\.toml", "20260922-041500")
	AssertEqual("C:\d\.toml.backup-20260922-041500", Copy)
	AssertEqual("C:\d\.backup-S", ConfigUnusedKeysBackupPath("C:\d\", "S"))
}
Test("unused keys boundaries: the backup keeps the name and extension", _UKB_BackupSitsBesideTheFile)

_UKB_ListIsCappedWithTheRemainder() {
	global CONFIG_UNUSED_KEYS_DISPLAY_LIMIT
	AssertEqual(30, CONFIG_UNUSED_KEYS_DISPLAY_LIMIT)
	AssertEqual("", ConfigUnusedKeysDescribe([]))
	AssertEqual("[a.b] k = 1`nroot = 2", ConfigUnusedKeysDescribe([_UKB_Row("a.b", "k", "1"), _UKB_Row("", "root", "2")]))
	Keys := [], Lines := ""
	loop 30 {
		Keys.Push(_UKB_Row("s", "k" . A_Index, A_Index))
		Lines .= (A_Index > 1 ? "`n" : "") . "[s] k" . A_Index . " = " . A_Index
	}
	AssertEqual(Lines, ConfigUnusedKeysDescribe(Keys), "exactly the limit needs no remainder line")
	Keys.Push(_UKB_Row("s", "k31", 31))
	AssertEqual(Lines . "`n" . Format(t("dialog.unused_keys.more"), 1), ConfigUnusedKeysDescribe(Keys))
	Keys.Push(_UKB_Row("s", "k32", 32))
	AssertEqual(Lines . "`n" . Format(t("dialog.unused_keys.more"), 2), ConfigUnusedKeysDescribe(Keys))
}
Test("unused keys boundaries: the list shows thirty keys and counts the rest", _UKB_ListIsCappedWithTheRemainder)





; ================================
; ================================
; ======= 2/ Scan answers ========
; ================================
; ================================

_UKB_ScanSaysWhyItListsNothing() {
	Dir := _CUK_NewDir()
	try {
		Scan := ConfigUnusedKeysFind(Dir . "\absent.toml")
		AssertEqual("ok", Scan["status"])
		AssertEqual(0, Scan["keys"].Length)
		AssertEqual(0, Scan["source"], "absence is its own source image")
		DirCreate(Dir . "\folder.toml")
		Scan := ConfigUnusedKeysFind(Dir . "\folder.toml")
		AssertEqual("unreadable", Scan["status"])
		AssertEqual(0, Scan["keys"].Length)
		FileAppend("[open`nkey = `n", Dir . "\bad.toml", "UTF-8-RAW")
		Scan := ConfigUnusedKeysFind(Dir . "\bad.toml")
		AssertEqual("malformed", Scan["status"])
		AssertEqual(0, Scan["keys"].Length)
	} finally DirDelete(Dir, true)
}
Test("unused keys boundaries: absent, unreadable and malformed files are told apart", _UKB_ScanSaysWhyItListsNothing)

_UKB_OfferNeedsAGoodScanWithKeys() {
	Shown := [], Scanned := []
	Scan(Status, Keys, Path) {
		Scanned.Push(Path)
		return Map("status", Status, "keys", Keys)
	}
	Show := (Path) => Shown.Push(Path)
	AssertFalse(ConfigUnusedKeysOffer("p", Scan.Bind("unreadable", [1]), Show))
	AssertFalse(ConfigUnusedKeysOffer("p", Scan.Bind("ok", []), Show))
	AssertEqual(0, Shown.Length)
	AssertTrue(ConfigUnusedKeysOffer("q", Scan.Bind("ok", [1]), Show))
	AssertEqual(1, Shown.Length)
	AssertEqual("q", Shown[1])
	AssertEqual("q", Scanned[3])
}
Test("unused keys boundaries: the cleanup is offered only for a good scan with keys", _UKB_OfferNeedsAGoodScanWithKeys)





; ====================================
; ====================================
; ======= 3/ Removal refusals ========
; ====================================
; ====================================

; Runs Body(Path, Keys, Source) on the admitted fixture.
_UKB_WithFixture(Body) {
	Dir := _CUK_NewDir()
	try {
		Path := _CUK_WriteFixture(Dir)
		Body(Path, ConfigUnusedKeysFind(Path)["keys"], FSReadUtf8Exact(Path))
	} finally DirDelete(Dir, true)
}

_UKB_NothingToRemoveIsRefused() {
	for Keys in [[], Map("a", 1), ""]
		AssertThrows(ConfigUnusedKeysRemove.Bind("C:\no\config.toml", Keys))
}
Test("unused keys boundaries: a removal needs at least one listed key", _UKB_NothingToRemoveIsRefused)

_UKB_UnverifiedBackupChangesNothing() {
	_UKB_WithFixture(Body)
	Body(Path, Keys, Source) {
		Text(BackupPath, Content) {
			FSWriteCreateDurable(BackupPath, Content)
			return "1"
		}
		Partial(BackupPath, Content) {
			FSWriteCreateDurable(BackupPath, SubStr(Content, 1, -1))
			return 1
		}
		Writes := 0
		Writer(*) {
			Writes += 1
			return 1
		}
		for Index, Backup in [Text, Partial, (*) => 0] {
			Result := ConfigUnusedKeysRemove(Path, Keys, "20990101-10000" . Index, Backup, Writer)
			AssertEqual("backup_failed", Result["status"])
			AssertEqual(0, Result["removed"])
		}
		AssertEqual(0, Writes, "no write without a verified backup")
		AssertTrue(FSUtf8ExactMatches(Path, Source))
	}
}
Test("unused keys boundaries: an unverified backup leaves the file untouched", _UKB_UnverifiedBackupChangesNothing)

_UKB_ChangedOrMissingSourceIsNamed() {
	_UKB_WithFixture(Body)
	Body(Path, Keys, Source) {
		Result := ConfigUnusedKeysRemove(Path, Keys, "20990101-110000", 0, 0, Source . "x")
		AssertEqual("changed", Result["status"])
		AssertEqual(0, Result["removed"])
		AssertFalse(FileExist(Result["backup"]), "nothing is backed up for a stale preview")
		AssertTrue(FSUtf8ExactMatches(Path, Source))
		Ghost := [Map("section", "metrics", "key", "never_there", "kind", "leaf", "value", "1")]
		Result := ConfigUnusedKeysRemove(Path, Ghost, "20990101-110001")
		AssertEqual("changed", Result["status"], "a key the file does not hold is not reported removed")
		AssertFalse(FileExist(Result["backup"]))
		AssertTrue(FSUtf8ExactMatches(Path, Source))
		Result := ConfigUnusedKeysRemove(Path, Keys, "20990101-110002", 0, 0, Source)
		AssertEqual("removed", Result["status"])
		AssertEqual(Keys.Length, Result["removed"])
		SplitPath(Path, , &Dir)
		AssertEqual(Dir . "\config.backup-20990101-110002.toml", Result["backup"])
		AssertEqual(Source, FSReadUtf8Exact(Result["backup"]))
	}
}
Test("unused keys boundaries: a stale preview removes nothing and says so", _UKB_ChangedOrMissingSourceIsNamed)

_UKB_DefaultStampDatesTheBackup() {
	_UKB_WithFixture(Body)
	Body(Path, Keys, Source) {
		Result := ConfigUnusedKeysRemove(Path, Keys)
		AssertEqual("removed", Result["status"])
		AssertTrue(RegExMatch(Result["backup"], "\\config\.backup-" . FormatTime(A_Now, "yyyy") . "\d{4}-\d{6}\.toml$"),
			Result["backup"])
		AssertEqual(Source, FSReadUtf8Exact(Result["backup"]))
	}
}
Test("unused keys boundaries: an unstamped removal dates its backup", _UKB_DefaultStampDatesTheBackup)

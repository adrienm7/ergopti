; tests/unit/settings/engine/migration/old_folders/test_legacy_folder_entry_edges.ahk

; ==============================================================================
; MODULE: Legacy Folder Entry Edges (Windows)
; DESCRIPTION:
; What the entry moves and the paths.toml rewrite of the legacy folder
; migration ask of the write gate, name in their rows and leave behind when a
; step is refused half way.
; ==============================================================================

#Requires AutoHotkey v2.0

; Records every path the write gate is asked for, by its name below Root.
_LFEE_Watch(Root, Before := 0) {
	Asked := []
	Admit(Path) {
		Asked.Push(StrReplace(Path, Root . "\", ""))
		if Before
			Before(Path)
	}
	FSWriteGate.Fn := Admit
	return Asked
}

_LFEE_Joined(List) {
	Text := ""
	for Item in List
		Text .= Item . "|"
	return Text
}

; Asserts the only kept row of a report.
_LFEE_Kept(Report, From, To, Reason) {
	AssertEqual("0/0/1/0", _LFE_Counts(Report))
	Row := Report["kept"][1]
	AssertEqual(From, Row["from"])
	AssertEqual(To, Row["to"])
	AssertEqual(Reason, Row["reason"])
	return Row
}





; ==============================
; ==============================
; ======= 1/ Entry moves =======
; ==============================
; ==============================

_LFEE_BareDestination() {
	_LFE_WithTree(Body)
	Body(Root) {
		_LFE_Put(Root . "\dir\a", "A")
		Saved := A_WorkingDir
		SetWorkingDir(Root)
		try AssertEqual("", LegacyFolderRenameInto(Root . "\dir", "bare"), "a bare name has no parent to create")
		finally SetWorkingDir(Saved)
		AssertEqual("A", _LFE_Read(Root . "\bare\a"))
	}
}
Test("legacy entry edges: a destination without a folder needs none (legacy-edge-bare-name)",
	_LFEE_BareDestination)

_LFEE_GateSeesEachWriteOnce() {
	_LFE_WithTree(Body)
	Body(Root) {
		_LFE_Put(Root . "\from\a", "OLD")
		_LFE_Put(Root . "\to\b", "NEW")
		_LFE_Put(Root . "\slot", "FIRST")
		Asked := _LFEE_Watch(Root)
		LegacyFolderMoveEntry(Root . "\from", Root . "\to", Root . "\slot", _LFE_Report())
		AssertEqual("", _LFEE_Joined(Asked), "nothing is written while both names are taken")
		LegacyFolderMoveEntry(Root . "\from", Root . "\to", Root . "\bak", _LFE_Report())
		AssertEqual("from|", _LFEE_Joined(Asked), "the old folder is moved once, straight to its backup")
		_LFE_Put(Root . "\from2\a", "OLD")
		DirCreate(Root . "\empty")
		LegacyFolderMoveEntry(Root . "\from2", Root . "\empty", Root . "\bak2", _LFE_Report())
		AssertEqual("from|empty|from2|", _LFEE_Joined(Asked), "removing the empty folder is a write too")
		AssertEqual("OLD", _LFE_Read(Root . "\empty\a"))
	}
}
Test("legacy entry edges: only the folders that change are opened for writing (legacy-edge-gate)",
	_LFEE_GateSeesEachWriteOnce)

_LFEE_LateArrivalInAnEmptyDestination() {
	_LFE_WithTree(Body)
	Body(Root) {
		_LFE_Put(Root . "\from\a", "OLD")
		DirCreate(Root . "\to")
		Arrive(Path) {
			if (Path == Root . "\to")
				_LFE_Put(Root . "\to\late", "LATE")
		}
		_LFEE_Watch(Root, Arrive)
		Report := _LFE_Report()
		LegacyFolderMoveEntry(Root . "\from", Root . "\to", Root . "\bak", Report)
		AssertEqual("LATE", _LFE_Read(Root . "\to\late"), "a folder that filled meanwhile is never deleted")
		AssertEqual("OLD", _LFE_Read(Root . "\bak\a"))
		AssertEqual("0/1/0/0", _LFE_Counts(Report))
	}
}
Test("legacy entry edges: a destination that fills during the move keeps its content (legacy-edge-late-content)",
	_LFEE_LateArrivalInAnEmptyDestination)

_LFEE_KeptRowsNameBothEnds() {
	_LFE_WithTree(Body)
	Body(Root) {
		From := Root . "\from", Slot := Root . "\slot", Blocked := Root . "\file\below"
		_LFE_Put(From, "OLD")
		_LFE_Put(Root . "\file", "F")
		Report := _LFE_Report()
		LegacyFolderMoveEntry(From, Blocked, Slot, Report)
		_LFEE_Kept(Report, From, Blocked, "rename_failed")
		Report := _LFE_Report()
		LegacyFolderBackUpEntry(From, Root . "\file", Blocked, Report)
		_LFEE_Kept(Report, From, Blocked, "rename_failed")
		Fill(Path) {
			if !FileExist(Slot)
				_LFE_Put(Slot, "RACED")
		}
		_LFEE_Watch(Root, Fill)
		Report := _LFE_Report()
		LegacyFolderBackUpEntry(From, Root . "\file", Slot, Report)
		_LFEE_Kept(Report, From, Slot, "backup_exists")
	}
}
Test("legacy entry edges: a kept entry names where it is and where it could not go (legacy-edge-kept-rows)",
	_LFEE_KeptRowsNameBothEnds)

_LFEE_MergeRefusals() {
	_LFE_WithTree(Body)
	Body(Root) {
		_LFE_Put(Root . "\file", "F")
		Report := _LFE_Report()
		LegacyFolderMergeEntries(Root . "\file", Root . "\new", Root . "\bak", Report)
		AssertEqual("0/0/0/0", _LFE_Counts(Report), "a file has no entries to move")
		_LFE_Put(Root . "\old\a", "A")
		; A rights problem cannot be staged on every host, so the listing refuses
		Refuse(*) {
			throw OSError(5, -1, "listing refused")
		}
		FSListDirectoryStrict.DefineProp("Call", {Call: Refuse})
		try LegacyFolderMergeEntries(Root . "\old", Root . "\new", Root . "\bak", Report)
		finally FSListDirectoryStrict.DeleteProp("Call")
		Row := _LFEE_Kept(Report, Root . "\old", Root . "\new", "list_failed")
		AssertTrue(Row["detail"] != "", "the system's own message is kept")
		AssertEqual("A", _LFE_Read(Root . "\old\a"))
		AssertEqual(1, LegacyFolderMigrationFailures(Report).Length, "and the boot stops on it")
	}
}
Test("legacy entry edges: a folder that cannot be listed is a failure, not an empty one (legacy-edge-merge)",
	_LFEE_MergeRefusals)





; ===============================
; ===============================
; ======= 2/ TOML strings =======
; ===============================
; ===============================

_LFEE_Strings() {
	for Text in ['xy"', '=ab"', '"\x00000041"', '"\q00000041"']
		AssertEqual("refused", _LFP_Parse(Text), Text)
	AssertEqual('""', LegacyFolderSpellTomlString("", "basic"))
	AssertEqual("''", LegacyFolderSpellTomlString("", "literal"))
	for Line in ['"open = "x"', 'key "x"', "key = 5", "# ConfigDirPath", ""]
		AssertEqual("", LegacyFolderParseAssignment(Line), "'" . Line . "' assigns no string")
}
Test("legacy entry edges: a line that is no string assignment is refused whole (legacy-edge-strings)",
	_LFEE_Strings)

_LFEE_Rebased() {
	Rule := Map("old", ["C:\Old"], "new", "C:\New")
	AssertEqual("C:\New\", LegacyFolderRebased("C:\Old\\", Rule), "a doubled separator ends as one")
	AssertEqual("C:/New/", LegacyFolderRebased("C:/Old/", Rule))
	AssertEqual("C:/New/sub//", LegacyFolderRebased("C:/Old/sub//", Rule), "forward separators stay as typed")
	for Name in ["elsewhere", "mutated"]
		AssertEqual(Name, LegacyFolderRebased("C:\Old", Map("old", ["C:\Old"], "new", Name)), "any new name is used")
	AssertEqual("", LegacyFolderRebased("", Map("old", [""], "new", "C:\New")), "an empty setting names no folder")
	Renamed := Map("old", ["C:\Old"], "new", "C:\New", "renamed", Map("from", "Former", "to", "Current"))
	AssertEqual("", LegacyFolderRebased("D:\Custom\", Renamed), "a folder no rule names is left alone")
	AssertEqual("D:\Custom\Current\", LegacyFolderRebased("D:\Custom\Former\", Renamed))
}
Test("legacy entry edges: a setting follows its folder and keeps its spelling (legacy-edge-rebased)",
	_LFEE_Rebased)





; ===================================
; ===================================
; ======= 3/ Half-done writes =======
; ===================================
; ===================================

; Rewrites a paths.toml while Before(Path) meddles at each admitted write.
_LFEE_Rewrite(Root, Before) {
	Path := Root . "\paths.toml"
	_LFE_Put(Path, 'ConfigDirPath = "C:/Old/"`n')
	_LFEE_Watch(Root, Before)
	Rules := [Map("key", "ConfigDirPath", "old", ["C:\Old"], "new", "C:\New")]
	try return LegacyFolderRewritePathsFile(Path, Rules)
	finally FSWriteGate.Fn := 0
}

_LFEE_StagesNeverRemain() {
	_LFE_WithTree(TakenBackup)
	TakenBackup(Root) {
		Backup := Root . "\paths.toml" . AppDirsMigrationBackupSuffix()
		Take(Path) {
			if (Path == Backup)
				_LFE_Put(Backup, "RACED")
		}
		AssertEqual("backup_refused", _LFEE_Rewrite(Root, Take))
		AssertEqual("RACED", _LFE_Read(Backup), "the name taken meanwhile is not replaced")
		AssertFalse(FileExist(Backup . LEGACY_FOLDER_STAGE_SUFFIX), "the private copy is removed")
		AssertEqual('ConfigDirPath = "C:/Old/"`n', _LFE_Read(Root . "\paths.toml"))
	}
	_LFE_WithTree(HeldFile)
	HeldFile(Root) {
		File := Root . "\paths.toml", Lock := 0
		Hold(Path) {
			if (Path == File)
				Lock := FileOpen(File, "r -d")
		}
		try Answer := _LFEE_Rewrite(Root, Hold)
		finally {
			if Lock
				Lock.Close()
		}
		AssertEqual("write_refused", Answer, "another program holds the file")
		AssertFalse(FileExist(File . LEGACY_FOLDER_STAGE_SUFFIX), "the private new text is removed")
		AssertEqual('ConfigDirPath = "C:/Old/"`n', _LFE_Read(File))
	}
}
Test("legacy entry edges: a refused rewrite leaves no private copy (legacy-edge-stages)",
	_LFEE_StagesNeverRemain)

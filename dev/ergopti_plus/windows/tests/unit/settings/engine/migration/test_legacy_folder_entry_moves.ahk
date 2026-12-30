; tests/unit/settings/engine/migration/test_legacy_folder_entry_moves.ahk

; ==============================================================================
; MODULE: Legacy Folder Entry Moves (Windows)
; DESCRIPTION:
; Behaviour of the entry moves of the legacy folder migration: every byte of an
; old entry is either at its destination, in the backup slot or still where it
; was, and the report says which. Races and refusals are injected through the
; file write gate on a private tree under TestLongTemp().
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\long_temp.ahk

; Runs Body(Root) on a private tree, with any write gate removed afterwards.
_LFE_WithTree(Body) {
	static Seq := 0
	Seq += 1
	Root := TestLongTemp() . "\driver_test_legacy_entries_" . A_TickCount . "_" . Seq
	DirCreate(Root)
	SavedGate := FSWriteGate.Fn
	try Body(Root)
	finally {
		FSWriteGate.Fn := SavedGate
		DirDelete(Root, true)
	}
}

_LFE_Put(Path, Text) {
	SplitPath(Path, , &Dir)
	DirCreate(Dir)
	FileAppend(Text, Path, "UTF-8-RAW")
}

_LFE_Read(Path) {
	return FileExist(Path) ? FileRead(Path, "UTF-8-RAW") : "<absent>"
}

_LFE_Report() {
	return Map("moved", [], "backed_up", [], "kept", [], "removed", [], "restored", [], "warnings", [])
}

; "moved/backed_up/kept/removed" row counts, to assert a whole report at once.
_LFE_Counts(Report) {
	return Report["moved"].Length . "/" . Report["backed_up"].Length . "/" . Report["kept"].Length . "/"
		. Report["removed"].Length
}





; =======================================
; =======================================
; ======= 1/ Rename and emptiness =======
; =======================================
; =======================================

_LFE_RenameCreatesTheParent() {
	_LFE_WithTree(Body)
	Body(Root) {
		_LFE_Put(Root . "\a.txt", "A-BYTES")
		AssertEqual("", LegacyFolderRenameInto(Root . "\a.txt", Root . "\deep\er\b.txt"))
		AssertEqual("A-BYTES", _LFE_Read(Root . "\deep\er\b.txt"))
		AssertFalse(FileExist(Root . "\a.txt"), "the old name is gone")
		_LFE_Put(Root . "\dir\inner.txt", "INNER")
		AssertEqual("", LegacyFolderRenameInto(Root . "\dir", Root . "\other\dir2"))
		AssertEqual("INNER", _LFE_Read(Root . "\other\dir2\inner.txt"))
		AssertFalse(DirExist(Root . "\dir"))
	}
}
Test("legacy entry moves: a rename creates the missing parent and keeps the bytes", _LFE_RenameCreatesTheParent)

_LFE_RenameRefusalKeepsTheSource() {
	_LFE_WithTree(Body)
	Body(Root) {
		_LFE_Put(Root . "\a.txt", "A")
		_LFE_Put(Root . "\blocker", "B")
		Failure := LegacyFolderRenameInto(Root . "\a.txt", Root . "\blocker\b.txt")
		AssertTrue(Failure != "", "a destination below a file is refused with a message")
		AssertEqual("A", _LFE_Read(Root . "\a.txt"))
		AssertEqual("B", _LFE_Read(Root . "\blocker"))
		_LFE_Put(Root . "\taken.txt", "TAKEN")
		AssertTrue(LegacyFolderRenameInto(Root . "\a.txt", Root . "\taken.txt") != "", "a file is never replaced")
		AssertEqual("TAKEN", _LFE_Read(Root . "\taken.txt"))
		AssertEqual("A", _LFE_Read(Root . "\a.txt"))
	}
}
Test("legacy entry moves: a refused rename says why and keeps both files", _LFE_RenameRefusalKeepsTheSource)

_LFE_OnlyABareFolderIsEmpty() {
	_LFE_WithTree(Body)
	Body(Root) {
		DirCreate(Root . "\empty")
		DirCreate(Root . "\withdir\sub")
		_LFE_Put(Root . "\withfile\zero.txt", "")
		_LFE_Put(Root . "\plain.txt", "")
		AssertTrue(LegacyFolderIsEmptyDir(Root . "\empty"))
		AssertFalse(LegacyFolderIsEmptyDir(Root . "\withdir"), "a subfolder counts")
		AssertFalse(LegacyFolderIsEmptyDir(Root . "\withfile"), "an empty file counts")
		AssertFalse(LegacyFolderIsEmptyDir(Root . "\plain.txt"), "a file is no folder")
		AssertFalse(LegacyFolderIsEmptyDir(Root . "\absent"))
	}
}
Test("legacy entry moves: only a folder that holds nothing is empty", _LFE_OnlyABareFolderIsEmpty)





; ===============================
; ===============================
; ======= 2/ Entry moves ========
; ===============================
; ===============================

_LFE_MoveReportsOldAndNewPaths() {
	_LFE_WithTree(Body)
	Body(Root) {
		Report := _LFE_Report()
		LegacyFolderMoveEntry(Root . "\absent", Root . "\to", Root . "\bak", Report)
		AssertEqual("0/0/0/0", _LFE_Counts(Report), "nothing to move, nothing reported")
		AssertFalse(FileExist(Root . "\to"))
		_LFE_Put(Root . "\from", "F")
		LegacyFolderMoveEntry(Root . "\from", Root . "\to", Root . "\bak", Report)
		AssertEqual("1/0/0/0", _LFE_Counts(Report))
		AssertEqual(Root . "\from", Report["moved"][1]["from"])
		AssertEqual(Root . "\to", Report["moved"][1]["to"])
		AssertEqual("F", _LFE_Read(Root . "\to"))
		AssertFalse(FileExist(Root . "\bak"), "a free destination needs no backup")
	}
}
Test("legacy entry moves: a free destination takes the entry and is reported", _LFE_MoveReportsOldAndNewPaths)

_LFE_TakenDestinationGoesToTheBackup() {
	_LFE_WithTree(Body)
	Body(Root) {
		; A file, even an empty one, and a folder with content never give way.
		for Index, Taken in ["", "NEWER"] {
			_LFE_Put(Root . "\from" . Index, "OLD" . Index)
			_LFE_Put(Root . "\to" . Index, Taken)
			Report := _LFE_Report()
			LegacyFolderMoveEntry(Root . "\from" . Index, Root . "\to" . Index, Root . "\bak\e" . Index, Report)
			AssertEqual("0/1/0/0", _LFE_Counts(Report))
			Row := Report["backed_up"][1]
			AssertEqual(Root . "\from" . Index, Row["from"])
			AssertEqual(Root . "\bak\e" . Index, Row["to"])
			AssertEqual(Root . "\to" . Index, Row["taken"])
			AssertEqual(Taken, _LFE_Read(Root . "\to" . Index), "the newer entry is untouched")
			AssertEqual("OLD" . Index, _LFE_Read(Root . "\bak\e" . Index))
			AssertFalse(FileExist(Root . "\from" . Index))
		}
		_LFE_Put(Root . "\olddir\a", "OLD")
		_LFE_Put(Root . "\newdir\a", "NEW")
		Report := _LFE_Report()
		LegacyFolderMoveEntry(Root . "\olddir", Root . "\newdir", Root . "\bak\dir", Report)
		AssertEqual("NEW", _LFE_Read(Root . "\newdir\a"))
		AssertEqual("OLD", _LFE_Read(Root . "\bak\dir\a"))
	}
}
Test("legacy entry moves: a taken destination sends the old entry to the backup", _LFE_TakenDestinationGoesToTheBackup)

_LFE_TakenBackupSlotKeepsTheEntry() {
	_LFE_WithTree(Body)
	Body(Root) {
		_LFE_Put(Root . "\from", "OLD")
		_LFE_Put(Root . "\to", "NEW")
		_LFE_Put(Root . "\bak", "FIRST")
		Report := _LFE_Report()
		LegacyFolderMoveEntry(Root . "\from", Root . "\to", Root . "\bak", Report)
		AssertEqual("0/0/1/0", _LFE_Counts(Report))
		AssertEqual("backup_exists", Report["kept"][1]["reason"])
		AssertEqual(Root . "\from", Report["kept"][1]["from"])
		AssertEqual(Root . "\bak", Report["kept"][1]["to"])
		AssertEqual("OLD", _LFE_Read(Root . "\from"))
		AssertEqual("NEW", _LFE_Read(Root . "\to"))
		AssertEqual("FIRST", _LFE_Read(Root . "\bak"), "an earlier backup is never replaced")
	}
}
Test("legacy entry moves: a taken backup slot keeps all three entries", _LFE_TakenBackupSlotKeepsTheEntry)

; A destination that appears between the check and the rename, then a backup
; slot that does too: neither is replaced.
_LFE_RacedSlotsAreNeverReplaced() {
	_LFE_WithTree(Body)
	Body(Root) {
		_LFE_Put(Root . "\from", "OLD")
		Appear(Path) {
			if (Path == Root . "\from" && !FileExist(Root . "\to"))
				_LFE_Put(Root . "\to", "RACED")
		}
		FSWriteGate.Fn := Appear
		Report := _LFE_Report()
		LegacyFolderMoveEntry(Root . "\from", Root . "\to", Root . "\bak", Report)
		AssertEqual("0/1/0/0", _LFE_Counts(Report), "the raced destination counts as taken")
		AssertEqual("RACED", _LFE_Read(Root . "\to"))
		AssertEqual("OLD", _LFE_Read(Root . "\bak"))
		_LFE_Put(Root . "\from2", "OLD2")
		_LFE_Put(Root . "\to2", "NEW2")
		Fill(Path) {
			if (Path == Root . "\from2" && !FileExist(Root . "\bak2"))
				_LFE_Put(Root . "\bak2", "RACED2")
		}
		FSWriteGate.Fn := Fill
		Report := _LFE_Report()
		LegacyFolderMoveEntry(Root . "\from2", Root . "\to2", Root . "\bak2", Report)
		AssertEqual("0/0/1/0", _LFE_Counts(Report))
		AssertEqual("backup_exists", Report["kept"][1]["reason"])
		AssertEqual("RACED2", _LFE_Read(Root . "\bak2"))
		AssertEqual("OLD2", _LFE_Read(Root . "\from2"))
	}
}
Test("legacy entry moves: a slot taken during the move is never replaced", _LFE_RacedSlotsAreNeverReplaced)

_LFE_RefusedRenameIsReportedWithItsDetail() {
	_LFE_WithTree(Body)
	Body(Root) {
		_LFE_Put(Root . "\from", "OLD")
		_LFE_Put(Root . "\blocker", "B")
		Report := _LFE_Report()
		LegacyFolderMoveEntry(Root . "\from", Root . "\blocker\to", Root . "\bak", Report)
		AssertEqual("0/0/1/0", _LFE_Counts(Report), "no backup for a destination that is free")
		Row := Report["kept"][1]
		AssertEqual("rename_failed", Row["reason"])
		AssertEqual(Root . "\blocker\to", Row["to"])
		AssertTrue(Row["detail"] != "")
		AssertEqual("OLD", _LFE_Read(Root . "\from"))
		AssertFalse(FileExist(Root . "\bak"))
		; The same refusal of the backup slot itself.
		_LFE_Put(Root . "\to", "NEW")
		Report := _LFE_Report()
		LegacyFolderMoveEntry(Root . "\from", Root . "\to", Root . "\blocker\bak", Report)
		AssertEqual("0/0/1/0", _LFE_Counts(Report))
		AssertEqual("rename_failed", Report["kept"][1]["reason"])
		AssertEqual(Root . "\blocker\bak", Report["kept"][1]["to"])
		AssertTrue(Report["kept"][1]["detail"] != "")
		AssertEqual("OLD", _LFE_Read(Root . "\from"))
		AssertEqual("NEW", _LFE_Read(Root . "\to"))
	}
}
Test("legacy entry moves: a refused rename keeps the entry and says why", _LFE_RefusedRenameIsReportedWithItsDetail)





; ===============================
; ===============================
; ======= 3/ Folder merge =======
; ===============================
; ===============================

_LFE_MergeMovesFilesAndFolders() {
	_LFE_WithTree(Body)
	Body(Root) {
		_LFE_Put(Root . "\old\file.txt", "F")
		_LFE_Put(Root . "\old\sub\deep.txt", "D")
		_LFE_Put(Root . "\old\Profiles\p.txt", "P")
		Report := _LFE_Report()
		; The left name ignores case, as Windows names do.
		LegacyFolderMergeEntries(Root . "\old", Root . "\new", Root . "\bak", Report, ["other", "profiles"])
		AssertEqual("2/0/0/0", _LFE_Counts(Report), "the folder holding the left entry is not removed")
		AssertEqual("F", _LFE_Read(Root . "\new\file.txt"))
		AssertEqual("D", _LFE_Read(Root . "\new\sub\deep.txt"))
		AssertEqual("P", _LFE_Read(Root . "\old\Profiles\p.txt"), "the left entry stays")
		AssertFalse(FileExist(Root . "\new\Profiles"))
		Report := _LFE_Report()
		LegacyFolderMergeEntries(Root . "\old", Root . "\new", Root . "\bak", Report)
		AssertEqual("1/0/0/1", _LFE_Counts(Report))
		AssertEqual(Root . "\old", Report["removed"][1])
		AssertEqual("P", _LFE_Read(Root . "\new\Profiles\p.txt"))
		AssertFalse(DirExist(Root . "\old"))
		Report := _LFE_Report()
		LegacyFolderMergeEntries(Root . "\old", Root . "\new", Root . "\bak", Report)
		AssertEqual("0/0/0/0", _LFE_Counts(Report), "an absent folder reports nothing")
	}
}
Test("legacy entry moves: a merge moves every entry but the left ones", _LFE_MergeMovesFilesAndFolders)

_LFE_RefusedRemovalIsReported() {
	_LFE_WithTree(Body)
	Body(Root) {
		DirCreate(Root . "\old")
		_LFE_Put(Root . "\full\a", "A")
		Report := _LFE_Report()
		LegacyFolderRemoveIfEmpty(Root . "\full", Report)
		LegacyFolderRemoveIfEmpty(Root . "\absent", Report)
		AssertEqual("0/0/0/0", _LFE_Counts(Report), "neither is an emptied folder")
		AssertEqual("A", _LFE_Read(Root . "\full\a"))
		; A file arriving just before the removal makes the system refuse it.
		Arrive(Path) {
			if (Path == Root . "\old")
				_LFE_Put(Root . "\old\late.txt", "LATE")
		}
		FSWriteGate.Fn := Arrive
		LegacyFolderRemoveIfEmpty(Root . "\old", Report)
		AssertEqual("0/0/1/0", _LFE_Counts(Report))
		Row := Report["kept"][1]
		AssertEqual("remove_failed", Row["reason"])
		AssertEqual(Root . "\old", Row["from"])
		AssertEqual(Root . "\old", Row["to"])
		AssertTrue(Row["detail"] != "")
		AssertEqual("LATE", _LFE_Read(Root . "\old\late.txt"), "nothing is deleted with its content")
	}
}
Test("legacy entry moves: a folder the system will not remove is reported, not emptied", _LFE_RefusedRemovalIsReported)

; A destination that holds data is never opened for writing: moving the old
; entry aside works even when that destination is write-protected.
_LFE_HeldDestinationIsNeverWritten() {
	_LFE_WithTree(Body)
	Body(Root) {
		_LFE_Put(Root . "\from\a", "OLD")
		_LFE_Put(Root . "\to\b", "NEW")
		Refuse(Path) {
			if (Path == Root . "\to")
				throw OSError(5, -1, "write refused")
		}
		FSWriteGate.Fn := Refuse
		Report := _LFE_Report()
		LegacyFolderMoveEntry(Root . "\from", Root . "\to", Root . "\bak", Report)
		AssertEqual("0/1/0/0", _LFE_Counts(Report))
		AssertEqual("NEW", _LFE_Read(Root . "\to\b"))
		AssertEqual("OLD", _LFE_Read(Root . "\bak\a"))
	}
}
Test("legacy entry moves: a destination holding data is left untouched", _LFE_HeldDestinationIsNeverWritten)

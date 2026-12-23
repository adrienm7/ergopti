; core/lifecycle/engine/reload/prepared_files.ahk

; ==============================================================================
; MODULE: Reload Prepared Files
; DESCRIPTION:
; A driver prepared beside the previous one reads the user's files before it takes
; the keys. This module keeps the bytes of those files as they were at the first
; read, and says at the take-over whether one of them changed since.
;
; FEATURES & RATIONALE:
; 1. Copied before the first read, so a change at any later point is seen,
;    whichever module read the file and whenever.
; 2. Bytes and names, not times: a file saved with the same content is the same,
;    and a new or a missing file is a change.
; 3. A file AutoHotkey reads before the first statement (the personal shortcuts)
;    cannot be copied first: it must be older than the process.
; 4. A file that cannot be read, or a folder too large to compare, is no error:
;    this boot takes over at once and goes on as an ordinary one.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the copies may hold together. The shipped configuration takes under 1 MB; a
; folder past this holds something else, which is not worth reading twice.
global RELOAD_PREPARED_MAX_BYTES := 8 * 1024 * 1024

class ReloadPreparedFiles {
	; @param MaxBytes {Integer} What the copies may hold together.
	__New(MaxBytes := RELOAD_PREPARED_MAX_BYTES) {
		this.MaxBytes := MaxBytes
		this.Held := 0
		this.Copies := Map()
		this.Copies.CaseSense := "Off"
		this.Folders := []
		; Why this boot cannot be prepared, "" while it can.
		this.Refusal := ""
		; What was already wrong at the copy, "" when nothing was.
		this.Stale := ""
	}

	; Keeps one file, present or not.
	; @param Path {String}
	AddFile(Path) {
		if this.Refusal != ""
			return
		try {
			Bytes := FSStrictExists(Path) ? FSReadBytesStrict(Path) : 0
		} catch as Err {
			this.Refusal := "unreadable (" . Err.Message . "): " . Path
			return
		}
		this.Held += IsObject(Bytes) ? Bytes.Size : 0
		if this.Held > this.MaxBytes {
			this.Refusal := "the files to compare hold more than " . this.MaxBytes . " bytes"
			return
		}
		this.Copies[Path] := Bytes
	}

	; Keeps every file below a folder.
	; @param Folder {String} Without a trailing backslash.
	; @param Excluded {Array} Folders below it that the previous driver goes on writing.
	AddFolder(Folder, Excluded := []) {
		this.Folders.Push(Map("folder", Folder, "excluded", Excluded))
		for Path, Size in ReloadPreparedFiles.List(Folder, Excluded) {
			; Before reading it: one large file must not be loaded to be refused.
			if this.Refusal == "" && this.Held + Size > this.MaxBytes
				this.Refusal := "the files to compare hold more than " . this.MaxBytes . " bytes"
			this.AddFile(Path)
		}
	}

	; Keeps a file AutoHotkey read before the first statement.
	; @param Path {String}
	; @param StartedAt {Integer} The FILETIME of this process's creation.
	AddParsed(Path, StartedAt) {
		this.AddFile(Path)
		if this.Refusal != ""
			this.Stale := this.Refusal
		else if IsObject(this.Copies[Path]) && FSWriteFiletime(Path) >= StartedAt
			this.Stale := "changed while this process loaded it: " . Path
	}

	; The first difference with what was kept. The words come before the path: the log
	; hides the rest of a line from a user's file name on.
	; @returns {String} "" when every file is the same, else what changed.
	Change() {
		if this.Stale != ""
			return this.Stale
		for Entry in this.Folders {
			for Path in ReloadPreparedFiles.List(Entry["folder"], Entry["excluded"]) {
				if !this.Copies.Has(Path)
					return "a new file: " . Path
			}
		}
		for Path, Bytes in this.Copies {
			try Same := IsObject(Bytes) ? FSStrictExists(Path) && FSHoldsBytes(Path, Bytes) : !FSStrictExists(Path)
			catch as Err
				return "unreadable since (" . Err.Message . "): " . Path
			if !Same
				return "a changed file: " . Path
		}
		return ""
	}

	; The files below a folder.
	; @param Folder {String}
	; @param Excluded {Array}
	; @returns {Map} Path to size.
	static List(Folder, Excluded) {
		Found := Map(), Skipped := []
		; The loop below names every folder in its long form, whatever form Folder has
		; (« RUNNER~1 »), so the folders to skip are read the same way.
		for Name in Excluded {
			Loop Files, RTrim(Name, "\/"), "D"
				Skipped.Push(A_LoopFileFullPath . "\")
		}
		Loop Files, Folder . "\*", "FR" {
			for Prefix in Skipped {
				if InStr(A_LoopFileFullPath, Prefix) == 1
					continue 2
			}
			Found[A_LoopFileFullPath] := A_LoopFileSize
		}
		return Found
	}
}

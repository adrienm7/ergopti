; metrics/engine/journal/io.ahk

; ==============================================================================
; MODULE: Keystats Journal File Lifecycle
; DESCRIPTION:
; Owns the persistent UTF-8 journal handle and its durable flush boundary.
; Definitions stay hook-free so native file failures can be exercised directly.
; ==============================================================================

#Include journal.ahk

_KL_TodayFhIsOpen() {
	return Keystats.HasOwnProp("_today_fh") && IsObject(Keystats._today_fh)
}

KL_OpenTodayFh(Token := 0) {
	Scope := _KL_JournalEnter(Token)
	if !IsObject(Scope)
		throw Error("Journal is busy or awaiting compensation.")
	try {
	    ; Open today.log for append with shared-read mode so a tail -f / git diff
	    ; can inspect the file without blocking us. The handle stays open until
	    ; the script exits or the day rolls over.
	    ; Other writers would invalidate its persistent position and rollback boundary.
	    today := KL_Today()
	    if _KL_TodayFhIsOpen() && Keystats._today_fh_date = today
	        return Keystats._today_fh
	    KL_CloseTodayFh(Scope.Token)
	    ; A refusal below releases the handle with this function's variables.
	    fh := FileOpen(Keystats.today_log_path, "a-w", "UTF-8-RAW")
		if fh.Encoding != "UTF-8"
			throw ValueError("Journal append requires UTF-8 encoding.")
		_KL_JournalRequireAppendBoundary(Keystats.today_log_path)
	    Keystats._today_fh      := fh
	    Keystats._today_fh_date := today
	    return fh
	} finally {
		_KL_JournalLeave(Scope)
	}
}

; Admission runs once per writer handle, while its exclusive write sharing
; prevents another writer from changing the tail. Never join a new event onto
; an interrupted JSON fragment: decoding would discard both as one bad record.
_KL_JournalRequireAppendBoundary(Path) {
	Reader := FileOpen(Path, "r")
	; Empty text is valid, including a journal containing only its UTF-8 BOM.
	if Reader.Pos = Reader.Length
		return
	Reader.Pos := Reader.Length - 1
	if Reader.ReadUChar() != 0x0A
		throw ValueError("Journal append refused: incomplete final record requires recovery.")
}

; Native writes already have checked byte receipts; flush proves durability.
KL_FlushTodayFh(fh) {
	if FSFlushFileBuffers(fh)
		return true
	try LoggerWarn("Keystats", "today.log stable-storage flush failed.")
	return false
}

KL_CloseTodayFh(Token := 0) {
	Scope := _KL_JournalEnter(Token)
	if !IsObject(Scope)
		return false
	try {
		if _KL_TodayFhIsOpen() {
			Keystats._today_fh.Close()
			Keystats._today_fh := unset
		}
		return true
	} finally {
		_KL_JournalLeave(Scope)
	}
}

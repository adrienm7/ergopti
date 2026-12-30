; metrics/engine/journal/set_aside.ahk

; ==============================================================================
; MODULE: Journal Rows Set Aside
; DESCRIPTION:
; Keeps the rows of today.log that a closed vault cannot open, in a file next to
; it, so the rows after them reach the statistics. Without it, an account whose
; DPAPI key was reset would never read its journal past the first such row. The
; mirror of macOS's set_aside.lua; Linux writes no journal.
;
; FEATURES & RATIONALE:
; 1. Nothing is lost: a row leaves today.log's reading only once its exact line is
;    in this file, and leaves this file only once the journal took it back.
; 2. No row is kept twice: a tail that is read again finds its lines here.
; 3. A row comes back under a new event id: its former one may have been given
;    again since. A stop between the journal's receipt and the update of this file
;    therefore gives rows back a second time, which is preferred to losing them.
; ==============================================================================

#Requires AutoHotkey v2.0

; Appended to the journal's path.
global KL_SET_ASIDE_SUFFIX := ".sealed"

class KLSetAside {
	; Journal path whose rows were already offered back since others were kept.
	static settled := ""
}

; The lines kept so far, in order.
; @throws {Error} When the file is there but cannot be read.
_KL_SetAside_Lines(JournalPath) {
	Text := _KL_Vault_ReadText(JournalPath . KL_SET_ASIDE_SUFFIX, &Status)
	if Status != "ok" && Status != "absent"
		throw Error("The sealed rows set aside cannot be read (" . Status . ").")
	Lines := []
	for Line in StrSplit(Text, "`n", "`r")
		if Line != ""
			Lines.Push(Line)
	return Lines
}

_KL_SetAside_Write(JournalPath, Lines) {
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	if !_KL_Vault_Replace(JournalPath . KL_SET_ASIDE_SUFFIX, Text, &Detail)
		throw Error("The sealed rows set aside cannot be written (" . Detail . ").")
}

; Keeps the lines that are not kept yet.
; @param Lines {Array} Raw journal lines.
; @throws {Error} When they cannot be kept: the journal's cursor then stays.
KL_SetAside_Keep(JournalPath, Lines) {
	Kept := _KL_SetAside_Lines(JournalPath)
	Known := Map(), Added := 0
	for Line in Kept
		Known[Line] := true
	for Line in Lines {
		if Known.Has(Line)
			continue
		Known[Line] := true, Added += 1
		Kept.Push(Line)
	}
	if !Added
		return
	_KL_SetAside_Write(JournalPath, Kept)
	KLSetAside.settled := ""
	LoggerWarn("Keystats", "{1} sealed row(s) set aside until the metrics vault opens.", Added)
}

; Opens one raw line under an event id of its own.
; @throws {Error} When it cannot be opened yet, or holds no event to give back.
_KL_SetAside_Open(Line) {
	Entry := KL_JournalUnsealEntry(KL_JsonDecode(Line))
	; The decoder answers an empty Map for a damaged line.
	if !(Entry is Map && Entry.Has("type"))
		throw ValueError("The sealed row set aside holds no event.")
	if Entry.Has("_event_id")
		Entry.Delete("_event_id")
	KL_AssignStableEventId(Entry)
	return Entry
}

; Gives back the rows that can be opened now, through the ordinary pending queue.
; After a pass, nothing is tried again until other rows are set aside or the app
; starts again.
; @param JournalFn {Func} Writes the pending queue durably; returns its receipt Map.
KL_SetAside_TakeBack(JournalPath, JournalFn) {
	if !KL_Enc_IsEnabled() || KLSetAside.settled == JournalPath
		return
	Entries := [], Left := []
	for Line in _KL_SetAside_Lines(JournalPath) {
		try Entries.Push(_KL_SetAside_Open(Line))
		catch
			Left.Push(Line)
	}
	if Entries.Length {
		PreviousCritical := Critical("On")
		try Keystats._pending_entries.Push(Entries*)
		finally Critical(PreviousCritical)
		if !JournalFn.Call()["ok"] {
			; Still in the file: they leave the queue, or a retry would write them twice
			_KL_SetAside_Withdraw(Entries)
			return
		}
		_KL_SetAside_Write(JournalPath, Left)
		LoggerInfo("Keystats", "{1} row(s) set aside went back to the journal, {2} kept.", Entries.Length, Left.Length)
	}
	KLSetAside.settled := JournalPath
}

; Removes the rows a purge deletes. A line whose date cannot be read stays only when the
; last dated one before it is later than the purge, as in the history itself.
; @param Asked {String} The instant of the purge (KL_LedgerPurge_Instant).
; @throws {Error} When the file cannot be read or written again.
KL_SetAside_Purge(JournalPath, Asked) {
	Lines := _KL_SetAside_Lines(JournalPath)
	if !Lines.Length
		return
	Limit := StrSplit(Asked, "|")[2], Left := [], Later := false
	for Line in Lines {
		Entry := KL_JsonDecode(Line)
		Ts := Entry is Map ? Entry.Get("timestamp", "") : ""
		if KL_TimestampFields(Ts)
			Later := StrCompare(Ts, Limit, true) > 0
		if Later
			Left.Push(Line)
	}
	if Left.Length = Lines.Length
		return
	if Left.Length
		_KL_SetAside_Write(JournalPath, Left)
	else if !FSDelete(JournalPath . KL_SET_ASIDE_SUFFIX)
		throw Error("The sealed rows set aside cannot be removed.")
}

; Takes these exact entries out of the pending queue.
_KL_SetAside_Withdraw(Entries) {
	Withdrawn := Map(), Retained := []
	for Entry in Entries
		Withdrawn[Entry] := true
	PreviousCritical := Critical("On")
	try {
		for Entry in Keystats._pending_entries
			if !Withdrawn.Has(Entry)
				Retained.Push(Entry)
		Keystats._pending_entries := Retained
	} finally Critical(PreviousCritical)
}

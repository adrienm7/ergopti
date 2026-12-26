; metrics/engine/journal/purge_receipts.ahk

; ==============================================================================
; MODULE: Purges of Other Devices
; DESCRIPTION:
; A purge asked on another device arrives in its ledger, which only the detached
; workers read. Each one writes down which purges the reader image it saved has
; applied; the driver compares that with the ones it knows, and removes this
; computer's saved copies once per purge. Both lists stand beside those copies, in the
; temporary folder: a synchronised metrics folder must not speak for another computer.
; ==============================================================================

#Requires AutoHotkey v2.0

; The list of the purges the saved image has applied, or of those that are dealt with.
; @param Kind {String} "read" or "done".
KLPF_PurgeListPath(metrics_dir, Kind) {
	return RegExReplace(KLPF_PrefetchPath("typing", metrics_dir), "_typing\.json$", "_purges_" . Kind . ".txt")
}

; The purges a store holds, one "device id" line each.
KLPF_PurgesOf(db) {
	Text := ""
	for Row in SQLite_Query(db, "SELECT device_id,id FROM events_system WHERE action="
			. SQLite_Q(KLMaintenance.TOMBSTONE_ACTION) . " ORDER BY device_id,id;")
		Text .= Row["device_id"] . " " . Row["id"] . "`n"
	return Text
}

; A list as it was written; none is an empty one.
KLPF_ReadPurgeList(metrics_dir, Kind) {
	Path := KLPF_PurgeListPath(metrics_dir, Kind)
	return FSExists(Path) ? FSReadStrict(Path) : ""
}

; Removes the saved copies for each purge of another device that was not dealt with yet.
; The reader image stays: it has applied the purge, and leaves nothing of what it deleted.
; @param metrics_dir {String} The store a worker has just read.
; @returns {Boolean} True when there was one.
KL_FinishForeignPurges(metrics_dir) {
	; The purges of this run, by list: one that cannot be written down would otherwise be
	; found again by the read its own removal starts, without end.
	static Seen := Map()
	List := KLPF_PurgeListPath(metrics_dir, "done"), Done := KLPF_ReadPurgeList(metrics_dir, "done")
	Written := Done, Found := false
	for Line in StrSplit(KLPF_ReadPurgeList(metrics_dir, "read"), "`n") {
		if Line == "" || InStr("`n" . Done, "`n" . Line . "`n", true)
			continue
		Written .= Line . "`n"
		; This device's own purges were dealt with when their row was stored
		if !Seen.Has(List . "`n" . Line) && InStr(Line, Keystats.device_id . " ", true) != 1
			Found := true
		Seen[List . "`n" . Line] := true
	}
	if Found {
		LoggerInfo("Keystats", "A metrics purge asked on another device was read; this computer's saved copies are removed.")
		KL_DropPurgedCopies(metrics_dir, true)
	}
	; Only added to: a list that was lost must not make the others forgotten
	if !(Written == Done) && !KLPF_WriteAtomic(List, Written)
		LoggerWarn("Keystats", "The purges that are dealt with could not be written down; the copies are removed again after the next start.")
	return Found
}

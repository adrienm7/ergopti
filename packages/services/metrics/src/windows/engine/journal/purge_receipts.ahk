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

; The purges a store holds, one "device id instant" line each.
KLPF_PurgesOf(db) {
	Text := ""
	for Row in SQLite_Query(db, "SELECT device_id,id,ts,utc_offset_min,json_extract(metadata_json,'$.utc') AS utc FROM events_system WHERE action="
			. SQLite_Q(KLMaintenance.TOMBSTONE_ACTION) . " ORDER BY device_id,id;") {
		LocalTs := Row["utc_offset_min"] is Integer ? KL_TimestampShift(Row["ts"], Row["utc_offset_min"]) : Row["ts"]
		Text .= Row["device_id"] . " " . Row["id"] . " " . KL_LedgerPurge_Instant(Row["utc"] || Row["ts"], LocalTs) . "`n"
	}
	return Text
}

; A list as it was written; none is an empty one.
KLPF_ReadPurgeList(metrics_dir, Kind) {
	Path := KLPF_PurgeListPath(metrics_dir, Kind)
	return FSExists(Path) ? FSReadStrict(Path) : ""
}

; The purges a worker has read that are not written down as dealt with.
; @returns {Array} Their lines.
KLPF_NewPurges(metrics_dir) {
	Done := KLPF_ReadPurgeList(metrics_dir, "done"), New := []
	for Line in StrSplit(KLPF_ReadPurgeList(metrics_dir, "read"), "`n")
		if Line != "" && !InStr("`n" . Done, "`n" . Line . "`n", true)
			New.Push(Line)
	return New
}

; Whether another device than this one asked for a purge.
KLPF_IsForeignPurge(Line, device_id) => InStr(Line, device_id . " ", true) != 1

; Deals with each purge of another device that was not yet: this computer's saved copies
; are removed, and its files cleaned. The reader image stays: it has applied the purge,
; and leaves nothing of what it deleted.
; @param metrics_dir {String} The store a worker has just read.
; @returns {Boolean} True when there was one.
KL_FinishForeignPurges(metrics_dir) {
	; The purges of this run, by list: one that cannot be written down would otherwise be
	; found again by the read its own removal starts, without end.
	static Seen := Map()
	List := KLPF_PurgeListPath(metrics_dir, "done"), Written := KLPF_ReadPurgeList(metrics_dir, "done")
	New := KLPF_NewPurges(metrics_dir), Found := false, Foreign := false
	for Line in New {
		Written .= Line . "`n"
		; This device's own purges were dealt with when their row was stored
		if !KLPF_IsForeignPurge(Line, Keystats.device_id)
			continue
		Foreign := true
		if RegExMatch(Line, "^\S+ \d+ (.+)$", &Purge)
			KL_LedgerPurge_Ask(Purge[1])
		Found := Found || !Seen.Has(List . "`n" . Line), Seen[List . "`n" . Line] := true
	}
	if Found {
		LoggerInfo("Keystats", "A metrics purge asked on another device was read; this computer's saved copies are removed.")
		KL_DropPurgedCopies(metrics_dir, true)
	}
	if !New.Length
		return false
	; Cleaning takes the open journal. With the metrics off it is opened apart, and only then
	; is the purge written down as dealt with.
	if !Keystats.initialized {
		if Found
			KL_LedgerPurge_ArmWhileOff(metrics_dir)
		return Found
	}
	if Foreign {
		; This run removed them when it first read the purge, with the metrics off
		if !Found
			KL_LedgerPurge_CopiesLooked()
		KL_SaveState()
		KL_LedgerPurge_Arm()
	}
	; Only added to: a list that was lost must not make the others forgotten
	if !KLPF_WriteAtomic(List, Written)
		LoggerWarn("Keystats", "The purges that are dealt with could not be written down; the copies are removed again after the next start.")
	return Found
}

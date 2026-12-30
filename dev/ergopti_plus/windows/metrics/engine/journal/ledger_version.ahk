; metrics/engine/journal/ledger_version.ahk

; ==============================================================================
; MODULE: Ledger Version
; DESCRIPTION:
; The Windows mirror of _shared/metrics/engine/journal/ledger_version.lua: the
; version of data.sql, stated by its header, and the admission a reader or a
; writer asks before it touches a ledger.
;
; FEATURES & RATIONALE:
; 1. Nothing read the version the header states. One ledger of a newer app
;    failed the replay on its first unknown column, and with it the dashboards
;    of every other device.
; 2. A newer ledger is refused whole and left as it is, and the log says to
;    update the app.
; 3. A ledger without a version is version 1, the only one that could omit it.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../_generated/ledger_rows.ahk
; The detached projection worker reads ledgers before the timing registry loads.
#Include ../../../_generated/registry_limits.ahk

; The version a ledger states.
; @param Head {String} Its first characters.
; @return {Integer}
KL_LedgerVersionOf(Head) {
	; The byte-order mark of a file opened raw is part of its text.
	return RegExMatch(Head, "^\x{FEFF}?-- ergopti metrics[^\n]* schema_version (\d+)\s*?(?:\n|$)", &Found)
		? Integer(Found[1]) : 1
}

; Whether a newer app wrote this ledger, which this one then leaves alone.
; @param Path {String} A data.sql path.
; @return {Boolean} False for a ledger that cannot be read: its reader reports it.
KL_LedgerIsNewer(Path) {
	static Reported := Map()
	try {
		Ledger := FSOpenRead(Path)
		if !IsObject(Ledger)
			return false
		; Characters, never fewer than the bytes that hold the first line.
		try Head := Ledger.Read(RegistryLimitsCount("limits", "ledger_head_bytes"))
		finally Ledger.Close()
	} catch OSError
		return false
	Version := KL_LedgerVersionOf(Head)
	if Version <= LEDGER_VERSION {
		if Reported.Has(Path)
			Reported.Delete(Path)
		return false
	}
	if !Reported.Has(Path) {
		Reported[Path] := true
		try LoggerWarn("Keystats",
			"A metrics ledger has version {1} and this app reads up to version {2}; it is left alone until the app is updated.",
			Version, LEDGER_VERSION)
	}
	return true
}

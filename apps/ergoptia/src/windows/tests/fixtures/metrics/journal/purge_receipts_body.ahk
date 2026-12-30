; tests/fixtures/metrics/journal/purge_receipts_body.ahk

; ==============================================================================
; MODULE: Purges of Other Devices Cases
; DESCRIPTION:
; What this computer does, in its order, once a purge asked on another device was
; read: the lists stand in memory and the journal is a recorded double here.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/journal/purge_receipts.ahk

class Keystats {
	static device_id := "own"
}

class Disk {
	static files := Map()
}

FSExists(Path) => Disk.files.Has(Path)
FSReadStrict(Path) => Disk.files[Path]
KLPF_PrefetchPath(Which, Folder) => Folder . "_" . Which . ".json"
KLPF_WriteAtomic(Path, Text) {
	if !Called("write", Path)
		return false
	Disk.files[Path] := Text
	return true
}
KL_LedgerPurge_Ask(Instant) => Called("ask", Instant)
KL_LedgerPurge_CopiesLooked() => Called("looked")
KL_LedgerPurge_Arm() => Called("clean-soon")
KL_LedgerPurge_ArmWhileOff(Folder) => Called("clean-while-off", Folder)
KL_DropPurgedCopies(Folder, KeepImage) => Called("copies", Folder, KeepImage)
KL_SaveState() => Called("save")

global OWN := "own 7 2026-01-01 10:00:00.000|2026-01-01 11:00:00.000`n"
global OTHER := "other 3 2026-01-02 10:00:00.000|2026-01-02 11:00:00.000`n"
global ASK := "ask 2026-01-02 10:00:00.000|2026-01-02 11:00:00.000"

; This device's own purge was dealt with when its row was stored: it is written down alone.
Case_Own() {
	Disk.files["own_purges_read.txt"] := OWN
	Same(false, KL_FinishForeignPurges("own"))
	Same("write own_purges_done.txt", Calls())
	Same(OWN, Disk.files["own_purges_done.txt"])
	Same("", Logs())
	Same(false, KL_FinishForeignPurges("own"))
	Same("", Calls(), "nothing is new")
}

Case_Other() {
	Disk.files["other_purges_read.txt"] := OWN . OTHER
	Same(true, KL_FinishForeignPurges("other"))
	Same(ASK . ", copies other 1, save, clean-soon, write other_purges_done.txt", Calls(),
		"written down as dealt with once the state says what is left to clean")
	Same("info Keystats A metrics purge asked on another device was read; this computer's saved copies are removed.", Logs())
	Same(OWN . OTHER, Disk.files["other_purges_done.txt"])
}

; A list that cannot be written: the files are asked for again, the copies are not removed twice.
Case_NotWritten() {
	Disk.files["full_purges_read.txt"] := OTHER, Child.answers["write"] := 0
	Same(true, KL_FinishForeignPurges("full"))
	Logs(), Calls()
	Same(false, KL_FinishForeignPurges("full"))
	Same(ASK . ", looked, save, clean-soon, write full_purges_done.txt", Calls())
	Same("warn Keystats The purges that are dealt with could not be written down; the copies are removed again after the next start.", Logs())
}

; With the metrics off, the journal is opened apart, and only then is it written down.
Case_Off() {
	Keystats.initialized := false, Disk.files["off_purges_read.txt"] := OTHER
	Same(true, KL_FinishForeignPurges("off"))
	Same(ASK . ", copies off 1, clean-while-off off", Calls())
	Same(false, KL_FinishForeignPurges("off"))
	Same(ASK, Calls(), "the cleaning is asked for once")
}

Child_RunCases(() => (Disk.files := Map(), Keystats.initialized := true), Case_Own, Case_Other, Case_NotWritten, Case_Off)

; tests/fixtures/metrics/transfer/copy_refresh_body.ahk

; ==============================================================================
; MODULE: Copy After a Purge Child
; DESCRIPTION:
; Over real files: which file of the copy a purge writes again, when the user is told
; that it still holds the old history, what a restart remembers of it, and from what
; age an import that was cut is removed.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include transfer_doubles.ahk

class Keystats {
	static initialized := false
}

NotifierSend(Message, Options) => Called("told", Message, Options["title"], Options["level"])
t(Key) => Key
KLPF_DeletePrivateStage(Path, DropFn) => (SplitPath(Path, &Name), Called("remove", Name))

global Untouched := KLBackup.told . " " . KLBackup.purges . " " . KLBackup.refreshed_at . " <" . KLBackup.metrics_dir . ">"
global STALE := "warn Keystats The statistics copy still holds the history a purge erased: "
global NOTICE := "told dialog.metrics.backup_purge_pending dialog.metrics.vault_title warning"

Start() {
	Reset()
	Restart()
}
; Only what is on disk is known.
Restart() {
	KLBackup.state := "", KLBackup.refreshed_at := 0, KLBackup.purges := 0, KLBackup.told := false
}

Ledger(Id) => HOME . "\own\metrics\by_device\" . Id . "\data.sql"
Copied(Id) => Read(HOME . "\copy\metrics\by_device\" . Id . "\data.sql")

; Two devices, this computer's own the second one, and a copy of both.
Ready() {
	Folder := Computer("own")
	Device(Folder, "earlier", "old"), Device(Folder, "own", "old")
	KL_Vault_Create()
	DirCreate(HOME . "\copy")
	KL_Backup_SetFolder(HOME . "\copy")
	Same("", KL_Backup_Now(Folder, HOME . "\own")["reason"])
	Logs(), Calls()
	return Folder
}

; What one try says to the user.
Refreshed(Folder) {
	Calls()
	KL_Backup_Refresh(Folder)
	return RegExReplace(Calls(), "enter, leave(, )?")
}

Case_Untouched() {
	Same("0 0 0 <>", Untouched, "nothing was said nor owed when the driver starts")
}

Case_NothingDue() {
	Folder := Ready()
	Put(Ledger("own"), "newer")
	KL_Backup_Refresh(Folder)
	Same("", Calls() . Logs())
	KLBackup.state := Map("folder", "", "copied_at", 0, "purge_due", "own")
	KL_Backup_Refresh(Folder)
	Same("", Calls() . Logs(), "no folder is chosen any more")
	Same("old 0", Copied("own") . " " . KLBackup.refreshed_at)
	Same("KL_Backup_Purged needs a device folder.", Told(KL_Backup_Purged.Bind("..\own")))
}

Case_OwnFile() {
	Folder := Ready()
	Put(Ledger("own"), "purged"), Put(Ledger("earlier"), "newer")
	Same(true, KL_Backup_Purged("own"))
	Same("1 0", KLBackup.purges . " " . KLBackup.refreshed_at, "one purge, to try at once")
	Same("", Refreshed(Folder))
	Same("old purged", Copied("earlier") . " " . Copied("own"))
	Same("info Keystats The statistics copy no longer holds what the purge deleted.", Logs())
}

Case_NoLedger() {
	Folder := Ready()
	FileDelete(HOME . "\own\metrics\by_device\own\device.json")
	KL_Backup_Purged("own")
	Same(NOTICE, Refreshed(Folder))
	Same(STALE . "metrics/vault.key: this computer has no ledger.", Logs())
}

; The folder is changed while the ledger is listed.
Case_OtherFolder() {
	Folder := Ready()
	KL_Backup_Purged("own")
	Child.answers["enter"] := () => KL_Backup_SetFolder(HOME . "\other")
	Same("", Refreshed(Folder))
	Same("0 own", KLBackup.refreshed_at . " " . KLBackup.state["purge_due"], "the new folder is owed the refresh at once")
}

; A copy adds files unless it is told to replace only.
Case_Steps() {
	Folder := Ready(), Copied := []
	DirCreate(HOME . "\new"), Put(HOME . "\source", "text")
	Same("", _KL_Backup_Copy(HOME . "\new", () => [[HOME . "\source", "x/file", -1]], Copied))
	Same("text 1", Read(HOME . "\new\x\file") . " " . Copied.Length)
	Same(-1, _KL_Backup_AllFiles(Folder, HOME . "\own")[1][3], "the whole key")
}

; A drive that is away can leave an empty folder at its place.
Case_EmptyFolder() {
	Folder := Ready()
	DirDelete(HOME . "\copy", true), DirCreate(HOME . "\copy")
	KL_Backup_Purged("own")
	Same(NOTICE, Refreshed(Folder))
	Same(STALE . "copy-failed:folder.", Logs())
	Same("", Below(HOME . "\copy"))
}

Case_ToldAgain() {
	Folder := Ready()
	DirDelete(HOME . "\copy", true)
	KL_Backup_Purged("own")
	Same(NOTICE, Refreshed(Folder))
	Same("", Refreshed(Folder), "said once")
	KL_Backup_Purged("own")
	Same(NOTICE, Refreshed(Folder), "a later purge is another history the copy still holds")
}

Case_Remembered() {
	Folder := Ready()
	DirDelete(HOME . "\copy", true)
	KL_Backup_Purged("own"), Restart()
	Same(NOTICE, Refreshed(Folder), "the driver stopped before it was said")
	loop 2 {
		Restart(), KL_Backup_SetFolder(HOME . "\copy"), Restart()
		Same("", Refreshed(Folder), "said once, whatever else was recorded since")
	}
}

; The ledgers cannot be listed now: the copy stops before its first file.
Case_Busy() {
	Folder := Ready()
	Child.answers["enter"] := 0
	Same("copy-failed:metrics/vault.key", KL_Backup_Now(Folder, HOME . "\own")["reason"])
	Same("error Keystats Statistics copy failed on metrics/vault.key: the journal is busy., "
		. "warn Keystats Statistics copy refused: copy-failed:metrics/vault.key.", Logs())
}

; What Windows refused names the step it stopped.
Case_Refusals() {
	Full := {RawWrite: (This, Bytes, Count) => 0}
	Put(HOME . "\source", "0123456789")
	for Name, Body in Map("KL_TransferFiles_Append", () => KL_TransferFiles_Append(HOME . "\source", Full),
		"KL_TransferFiles_Publish", () => KL_TransferFiles_Publish(HOME . "\missing", HOME . "\source"),
		"_KL_Transfer_Cipher", () => _KL_Transfer_Cipher(HOME . "\source", 0, Full, [Buffer(32, 1), Buffer(16, 2)], true)) {
		Where := ""
		try Body.Call()
		catch OSError as Refusal
			Where := Refusal.What
		Same(Name, Where)
	}
}

Case_CutImports() {
	Folder := Computer("own")
	for Name, Hours in Map("day", 25, "hours", 23) {
		DirCreate(Folder . "\." . Name . ".importing")
		FileSetTime(DateAdd(A_Now, -Hours, "Hours"), Folder . "\." . Name . ".importing", "M", "D")
	}
	KL_Transfer_ReapImports(Folder)
	Same("remove .day.importing", Calls(), "another computer may still be importing")
}

Child_RunCases(Start, Case_Untouched, Case_NothingDue, Case_OwnFile, Case_NoLedger, Case_OtherFolder, Case_Steps, Case_EmptyFolder,
	Case_ToldAgain, Case_Remembered, Case_Busy, Case_Refusals, Case_CutImports)

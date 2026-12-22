; metrics/engine/transfer/backup.ahk

; ==============================================================================
; MODULE: Statistics Backup (Windows)
; DESCRIPTION:
; The Windows mirror of _shared/metrics/engine/transfer/backup_job.lua: copies
; vault.key, every device's data.sql and the personal hotstrings into the folder
; chosen in « Garder une copie de mes statistiques dans… ». The menu, the daily
; copy and the host action `metrics.backup_now` all run KL_Backup_Now.
;
; RESULT:
;   Map("ok", Boolean, "folder", String, "copied", Array, "reason", String)
;   reason: "", "no-backup-folder", "vault-locked" or "copy-failed:<detail>".
;
; FEATURES & RATIONALE:
; The rules are backup_job.lua's: nothing leaves while a stored row is in clear,
; the key goes first, each file is written beside its destination and moved over
; it, nothing is ever deleted there, and the chosen folder is a path of this
; computer, kept in the local app folder.
; ==============================================================================

#Requires AutoHotkey v2.0

global KL_BACKUP_STATE_FILE := "metrics_backup.json"
global KL_BACKUP_NO_FOLDER := "no-backup-folder"
global KL_BACKUP_VAULT_LOCKED := "vault-locked"
global KL_BACKUP_COPY_FAILED := "copy-failed:"

; Seconds between two automatic copies, and before a failed one is tried again.
global KL_BACKUP_INTERVAL_SECONDS := 24 * 60 * 60
global KL_BACKUP_RETRY_SECONDS := 60 * 60

class KLBackup {
	; The remembered Map("folder", String, "copied_at", Integer), "" before its first read.
	static state := ""
	static running := false
	; Time of the last automatic attempt, 0 when none.
	static tried_at := 0
}

; Seconds since 1970, the clock of the two other drivers' state file.
_KL_Backup_Now() {
	return DateDiff(A_NowUTC, "19700101000000", "Seconds")
}

_KL_Backup_StatePath() {
	return AppFoldersRoot() . KL_BACKUP_STATE_FILE
}

_KL_Backup_State() {
	if KLBackup.state is Map
		return KLBackup.state
	KLBackup.state := Map("folder", "", "copied_at", 0)
	if !FileExist(_KL_Backup_StatePath())
		return KLBackup.state
	try {
		Value := JsonParse(FSReadStrict(_KL_Backup_StatePath()))
		if (Value is Map) && Value.Get("folder", "") is String {
			KLBackup.state["folder"] := Value.Get("folder", "")
			if Value.Get("copied_at", 0) is Number
				KLBackup.state["copied_at"] := Integer(Value["copied_at"])
		}
	} catch as Err {
		LoggerWarn("Keystats", "The remembered copy folder is unreadable: {1}.", Err.Message)
	}
	return KLBackup.state
}

_KL_Backup_Remember(Folder, CopiedAt) {
	State := Map("folder", Folder, "copied_at", CopiedAt)
	if !FSWrite(_KL_Backup_StatePath(), KL_JsonEncode(State) . "`n")
		return false
	KLBackup.state := State
	return true
}

; Chooses the folder. The next copy into it is due at once.
KL_Backup_SetFolder(Path) {
	if !(Path is String) || Path == ""
		throw ValueError("KL_Backup_SetFolder needs a folder.")
	return _KL_Backup_Remember(Path, 0)
}

; Whether no stored row of this device is left outside the open vault.
KL_Backup_IsSealed() {
	return KL_VAULT_State == "unlocked" && !KLMigration.active
		&& KL_Mig_ReadMarker() == KL_MIG_VAULT_POSTURE . KL_VAULT_FolderId
}

; Copies everything now.
; @returns {Map} See the header.
KL_Backup_Now(MetricsDir, ConfigDir) {
	Folder := _KL_Backup_State()["folder"], Copied := []
	Finish(Reason) {
		if Reason != ""
			LoggerWarn("Keystats", "Statistics copy refused: {1}.", Reason)
		return Map("ok", Reason == "", "folder", Folder, "copied", Copied, "reason", Reason)
	}
	if Folder == ""
		return Finish(KL_BACKUP_NO_FOLDER)
	if KL_VAULT_State != "unlocked"
		return Finish(KL_BACKUP_VAULT_LOCKED)
	if !KL_Backup_IsSealed()
		return Finish(KL_BACKUP_COPY_FAILED . "ledger-not-sealed")
	if KLBackup.running
		return Finish(KL_BACKUP_COPY_FAILED . "already-running")
	if !DirExist(Folder)
		return Finish(KL_BACKUP_COPY_FAILED . "folder")
	KLBackup.running := true
	Current := "metrics/vault.key"
	try {
		; The key first: a ledger copied without it could be opened by nobody
		Files := [[KL_VAULT_FilePath, Current, -1]]
		for Device in KL_Transfer_Devices(MetricsDir)
			Files.Push([Device["folder"] . "\data.sql", "metrics/by_device/" . Device["id"] . "/data.sql", Device["bytes"]])
		Hotstrings := RTrim(ConfigDir, "\/") . "\hotstrings"
		for Name in KL_TransferFiles_Names(Hotstrings, "F", "*.toml")
			Files.Push([Hotstrings . "\" . Name, "hotstrings/" . Name, -1])
		for Entry in Files {
			Current := Entry[2]
			Target := RTrim(Folder, "\/") . "\" . StrReplace(Current, "/", "\")
			; The configuration folder itself is no copy: the live ledger would be replaced
			if FileExist(Target) && KL_TransferFiles_Same(Entry[1], Target)
				return Finish(KL_BACKUP_COPY_FAILED . "same-folder")
			SplitPath(Target, , &Parent)
			DirCreate(Parent)
			try {
				KL_TransferFiles_Copy(Entry[1], Target . ".part", Entry[3])
				KL_TransferFiles_Publish(Target . ".part", Target)
			} catch as Err {
				KL_TransferFiles_Discard(Target . ".part")
				throw Err
			}
			Copied.Push(Current)
		}
	} catch as Err {
		LoggerError("Keystats", "Statistics copy failed on {1}: {2}.", Current, RTrim(Err.Message, "."))
		return Finish(KL_BACKUP_COPY_FAILED . Current)
	} finally KLBackup.running := false
	return Finish(_KL_Backup_Remember(Folder, _KL_Backup_Now()) ? "" : KL_BACKUP_COPY_FAILED . "state")
}

; The result as the page of a host action reads it: ok is a JSON boolean, which a
; Map cannot hold as one.
KL_Backup_ResultJson(Result) {
	return '{"ok":' . (Result["ok"] ? "true" : "false") . ',"folder":' . KL_JsonEncode(Result["folder"])
		. ',"copied":' . KL_JsonEncode(Result["copied"]) . ',"reason":' . KL_JsonEncode(Result["reason"]) . "}"
}

; Whether an automatic copy is due.
KL_Backup_IsDue(CopiedAt, Now) {
	return !CopiedAt || Now < CopiedAt || Now - CopiedAt >= KL_BACKUP_INTERVAL_SECONDS
}

; Makes the day's copy when it is due. Cheap when it is not.
KL_Backup_Daily(MetricsDir, ConfigDir) {
	State := _KL_Backup_State(), Now := _KL_Backup_Now()
	if State["folder"] == "" || KLBackup.running || !KL_Backup_IsDue(State["copied_at"], Now)
		return
	if KLBackup.tried_at && Now >= KLBackup.tried_at && Now - KLBackup.tried_at < KL_BACKUP_RETRY_SECONDS
		return
	KLBackup.tried_at := Now
	KL_Backup_Now(MetricsDir, ConfigDir)
}

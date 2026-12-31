; settings/engine/backup/backup_job.ahk

; ==============================================================================
; MODULE: Backup Job (Windows)
; DESCRIPTION:
; The Windows mirror of common/settings/engine/backup/backup_job.lua: the settings, the learned
; words and, when asked, the statistics of every computer become one encrypted file,
; and come back. metrics/engine/transfer/transfer.ahk holds the steps that take long.
;
; FEATURES & RATIONALE:
; 1. Nothing changes here before the file proved whole. The settings come last: the
;    program starts again after them.
; 2. What belongs to other parts of the program (the settings, the learned words) comes
;    through Ports, an object with the methods SaveSettings(Folder), RestoreSettings(Folder,
;    System), WordsReady(), Words() and BringWords(Text).
; ==============================================================================

#Requires AutoHotkey v2.0

; The settings' folder in the folder to archive.
_BackupJob_Settings(Work) {
	return Work . "\files\" . BACKUP_SETTINGS_FOLDER
}

; The learned words' file in the folder to archive.
_BackupJob_Words(Work) {
	return Work . "\files\" . BACKUP_WORDS_NAME
}

; Writes one backup file.
; @param Request {Map} "path", "statistics" (Boolean) and "password": "" for a file the
;   recovery code alone opens.
; @returns {Map|String} bytes, computers and words_bytes, or "" with a reason.
Backup_Save(MetricsDir, Request, Ports, &Reason := "") {
	if Request["password"] != "" && !BackupFile_IsLongEnough(Request["password"]) {
		Reason := "short-password"
		return ""
	}
	return _KL_Transfer_WithWork(_Backup_SaveIn.Bind(MetricsDir, Request, Ports), &Reason)
}

_Backup_SaveIn(MetricsDir, Request, Ports, Work) {
	Key := CryptoRandomBytes(KL_VAULT_KEY_BYTES), Parts := Map()
	HasVault := KL_VAULT_State == "unlocked"
	; Their rows are sealed under the vault's key: without it they would never be read again
	if !HasVault && (Request["statistics"] || Request["password"] == "")
		_KL_Transfer_Refuse("vault-locked")
	if HasVault {
		VaultText := KL_Vault_TransferText(&Reason)
		if VaultText == ""
			_KL_Transfer_Refuse(Reason)
		Parts["vault"] := Map("text", VaultText, "envelope", KL_Vault_SealText(KL_Vault_Hex(Key)))
	}
	DirCreate(Work . "\files")
	WordsBytes := _Backup_Gather(Ports, Work)
	Computers := Request["statistics"] ? KL_Transfer_CopyDevices(MetricsDir, Work) : 0
	if Request["password"] != "" {
		Salt := KL_Vault_Hex(CryptoRandomBytes(BACKUP_PASSWORD_SALT_BYTES))
		PasswordKey := BackupFile_PasswordKey(Request["password"], Salt, BACKUP_PASSWORD_ITERATIONS)
		Parts["password"] := Map("salt", Salt, "iterations", BACKUP_PASSWORD_ITERATIONS,
			"envelope", _KL_Vault_Seal(PasswordKey, Key))
	}
	Note := KL_Transfer_Pack(Work)
	Note["system"] := "windows", Note["made_at"] := FormatTime(A_NowUTC, "yyyy-MM-ddTHH:mm:ssZ")
	Note["app_version"] := Ports.AppVersion, Note["computers"] := Computers, Note["words_bytes"] := WordsBytes
	if HasVault
		Note["folder_key"] := KL_Vault_Hex(KL_VAULT_FolderKey)
	Parts["note"] := _KL_Vault_SealText(Key, KL_JsonEncode(Note))
	KL_Transfer_Publish(Work, Request["path"], BackupFile_Header(Parts))
	LoggerSuccess("Backup", "Backup written: {1} byte(s), {2} computer(s).", Note["bytes"], Computers)
	return Map("bytes", Note["bytes"], "computers", Computers, "words_bytes", WordsBytes)
}

; Puts the settings and the words into the folder to archive.
; @returns {Integer} Bytes of the learned words.
_Backup_Gather(Ports, Work) {
	if !Ports.WordsReady()
		_KL_Transfer_Refuse("words-not-ready")
	if !Ports.SaveSettings(_BackupJob_Settings(Work))
		_KL_Transfer_Refuse("settings-failed")
	Words := _KL_Vault_Utf8(Ports.Words())
	if Words.Size
		FSWriteBytesStrict(_BackupJob_Words(Work), Words)
	return Words.Size
}

; Opens a backup with what the user typed: the recovery code when it is one, the password
; otherwise. Nothing is written yet.
; @returns {Map|String} For Backup_Restore, its "note" saying what is in the file, or "" with
;   a reason: "unreadable", "not-a-backup", "newer", "damaged" or "wrong-secret".
Backup_Open(Path, Secret, &Reason := "") {
	Reason := "unreadable"
	; A file that is missing or held by another program throws
	try Head := FSReadRange(Path, 0, Min(FileGetSize(Path), TimingsGet("limits", "transfer_header_bytes")), true)
	catch OSError
		return ""
	if !Head["ok"]
		return ""
	; Latin-1: a character is a byte, whatever the payload holds
	Parts := BackupFile_Parse(StrGet(Head["buffer"], Head["buffer"].Size, "CP28591"), &Reason)
	if !(Parts is Map)
		return ""
	Key := _Backup_OpenKey(Parts, Secret)
	if !(Key is Buffer) {
		Reason := "wrong-secret"
		return ""
	}
	Reason := "damaged"
	try Note := JsonParse(_KL_Vault_OpenText(Key, Parts["note"], &Refusal))
	catch
		return ""
	if !BackupFile_IsNote(Note)
		return ""
	Reason := ""
	return Map("path", Path, "start", Parts["start"], "note", Note,
		"vault_text", Parts.Has("vault") ? Parts["vault"]["text"] : "")
}

; The file key, or "" when the secret opens nothing.
_Backup_OpenKey(Parts, Secret) {
	if Parts.Has("vault") && (KL_Vault_ParseRecoveryCode(Secret) is Buffer) {
		Transfer := KL_Vault_OpenTransfer(Parts["vault"]["text"], Secret)
		Key := (Transfer is Map) ? _Backup_KeyOf(KL_Vault_OpenTransferText(Transfer, Parts["vault"]["envelope"])) : ""
		if Key is Buffer
			return Key
	}
	if !Parts.Has("password")
		return ""
	Password := Parts["password"]
	PasswordKey := BackupFile_PasswordKey(Secret, Password["salt"], Password["iterations"])
	return _Backup_KeyOf(_KL_Vault_OpenText(PasswordKey, Password["envelope"], &Refusal))
}

; A file key read back from its hex text, or "".
_Backup_KeyOf(Text) {
	return StrLen(Text) == KL_VAULT_KEY_BYTES * 2 ? KL_Vault_Unhex(Text) : ""
}

; Brings an opened backup back.
; @param WithCode {Boolean|String} Whether its personal code comes too, "" when nobody was asked.
; @returns {Map|String} asks_code alone (code, elsewhere, launchers) when nothing changed because someone
;   must answer about its code, or computers (added, kept) and words (what BringWords answered, "" when
;   the file holds none) and replaced (the folder of what was replaced), or "" with a reason.
Backup_Restore(MetricsDir, Opened, Ports, &Reason := "", WithCode := "") {
	return _KL_Transfer_WithWork(_Backup_RestoreIn.Bind(MetricsDir, Opened, Ports, WithCode), &Reason)
}

_Backup_RestoreIn(MetricsDir, Opened, Ports, WithCode, Work) {
	if !Ports.WordsReady()
		_KL_Transfer_Refuse("words-not-ready")
	Note := Opened["note"]
	KL_Transfer_Unpack(Work, Opened["path"], Opened["start"], Note)
	; The question waits outside: nothing stays unpacked while someone thinks
	Found := WithCode == "" ? Ports.HoldsCode(_BackupJob_Settings(Work)) : ""
	if Found is Map
		return Map("asks_code", Found)
	Computers := Map("added", 0, "kept", 0), Words := ""
	if DirExist(Work . "\files\by_device") {
		Transfer := Note.Has("folder_key")
			? KL_Vault_OpenTransfer(Opened["vault_text"], "", &Reason, KL_Vault_Unhex(Note["folder_key"])) : ""
		if !(Transfer is Map)
			_KL_Transfer_Refuse("damaged")
		Computers := KL_Transfer_Install(MetricsDir, Work, Transfer)
	}
	if FileExist(_BackupJob_Words(Work)) {
		if FileGetSize(_BackupJob_Words(Work)) > BACKUP_MAX_WORDS_BYTES
			_KL_Transfer_Refuse("damaged")
		Words := Ports.BringWords(FSReadStrict(_BackupJob_Words(Work)))
		if Words.Refusal != ""
			_KL_Transfer_Refuse(Words.Refusal)
	}
	if !Ports.RestoreSettings(_BackupJob_Settings(Work), Note["system"], WithCode)
		_KL_Transfer_Refuse("settings-failed")
	LoggerSuccess("Backup", "Backup restored: {1} computer(s) added.", Computers["added"])
	return Map("computers", Computers, "words", Words, "replaced", Ports.Replaced)
}

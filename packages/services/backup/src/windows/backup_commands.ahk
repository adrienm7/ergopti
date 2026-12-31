; settings/engine/backup/backup_commands.ahk

; ==============================================================================
; MODULE: Backup Commands (Windows)
; DESCRIPTION:
; What the rows « Back up… », « Restore… » and « Keep a daily copy in a folder… » of the
; Configuration menu do: the questions, their order and the sentence of each refusal. The
; mirror of common/settings/engine/backup/backup_commands.lua, whose shared cases it
; follows. The dialogs are the ones of the vault rows (metrics/ui/menu/vault.ahk).
;
; FEATURES & RATIONALE:
; 1. Every question is asked before anything is written, and every refusal says whether
;    something changed.
; 2. The password is asked twice when it is chosen, once when it opens a file, and it is
;    never logged.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Sentences =======
; ============================
; ============================

; A translated sentence with each {name} filled; a name with a dot is a whole key.
_BackupMenu_Text(Name, Values := "") {
	Text := t(InStr(Name, ".") ? Name : "dialog.backup." . Name)
	if Values is Map
		for Key, Value in Values
			Text := StrReplace(Text, "{" . Key . "}", Value)
	return Text
}

; A size as people read it: never « 0 MB » for something that is there.
_BackupMenu_Size(Bytes) {
	static BYTES_PER_MB := 1024 ** 2, BYTES_PER_GB := 1024 ** 3
	if Bytes >= BYTES_PER_GB
		return _BackupMenu_Text("size_gb", Map("n", Format("{:.1f}", Bytes / BYTES_PER_GB)))
	return _BackupMenu_Text("size_mb", Map("n", Max(1, Round(Bytes / BYTES_PER_MB))))
}

; Logs a refusal's code and shows its sentence. The daily copy puts its own word before the
; cause: « copy-failed:words-not-ready ».
; @param Fallback {String} The sentence of a reason nobody can act on.
_BackupMenu_Refuse(Title, Reason, Fallback) {
	LoggerWarn("Backup", "Backup command refused: {1}.", Reason)
	Cause := SubStr(Reason, InStr(Reason, ":", , -1) + 1)
	Name := InStr(" " . BACKUP_REASONS_SAID . " ", " " . Cause . " ") ? StrReplace(Cause, "-", "_")
		: InStr(Cause, "not-sealed") ? "dialog.metrics.vault_sealing"
		: InStr(Cause, "locked") ? "dialog.metrics.vault_unavailable" : Fallback
	KL_VaultMenu_Port("refuse", _BackupMenu_Text(Title), _BackupMenu_Text(Name, Map("n", BACKUP_PASSWORD_SHORTEST)))
	return false
}

_BackupMenu_MetricsDir() {
	global _ConfigDir
	return KL_MetricsDirFor(_ConfigDir)
}





; =======================
; =======================
; ======= 2/ Save =======
; =======================
; =======================

; Reads the vault of this computer: with the statistics off nothing opened it.
_BackupMenu_OpenVault() {
	if !KL_Vault_IsInitialized()
		KL_Vault_Init(_BackupMenu_MetricsDir(), AppFoldersRoot())
	if KL_VAULT_State == "" || KL_VAULT_State == "locked"
		KL_Vault_Load()
}

; Asks for a new password, twice.
; @returns {String} It, or "" when a question is closed or refused.
_BackupMenu_ChoosePassword() {
	Title := _BackupMenu_Text("save_title")
	Warning := KL_VAULT_State == "unlocked" ? "save_warning_code" : "save_warning"
	Password := KL_VaultMenu_Port("ask_secret", Title, _BackupMenu_Text("save_intro") . "`n`n"
		. _BackupMenu_Text(Warning) . "`n`n" . _BackupMenu_Text("password"))
	if Password == ""
		return ""
	if !BackupFile_IsLongEnough(Password) {
		_BackupMenu_Refuse("save_title", "short-password", "save_failed")
		return ""
	}
	Again := KL_VaultMenu_Port("ask_secret", Title, _BackupMenu_Text("confirm_password"))
	if Again == ""
		return ""
	if !(Again == Password) {
		_BackupMenu_Refuse("save_title", "mismatch", "save_failed")
		return ""
	}
	return Password
}

; « Back up… »
BackupMenu_Save() {
	if !LearnedWords_IsReady()
		return _BackupMenu_Refuse("save_title", "words-not-ready", "save_failed")
	_BackupMenu_OpenVault()
	Password := _BackupMenu_ChoosePassword()
	if Password == ""
		return false
	try Bytes := KL_Transfer_Size(_BackupMenu_MetricsDir())
	catch as Err
		return _BackupMenu_Refuse("save_title", RTrim(Err.Message, "."), "save_failed")
	if !Bytes
		return _BackupMenu_Write(Password, false)
	KL_VaultMenu_Port("choose", _BackupMenu_Text("save_title"),
		_BackupMenu_Text("ask_statistics", Map("size", _BackupMenu_Size(Bytes))), _BackupMenu_Text("with_statistics"),
		_BackupMenu_Text("without_statistics"), _BackupMenu_Write.Bind(Password))
	return true
}

; Why the statistics cannot leave now, or "". Only an open journal answers, the metrics
; on or off.
_BackupMenu_StatisticsRefusal() {
	return KL_VAULT_State != "unlocked" ? "vault-locked" : KL_Backup_IsSealed() ? "" : "not-sealed"
}

; Asks for the file's place, then writes it.
_BackupMenu_Write(Password, Statistics) {
	if Statistics {
		Refusal := KL_LedgerPurge_WithJournal(_BackupMenu_MetricsDir(), _BackupMenu_StatisticsRefusal)
		; Anything but a text: the journal could not be opened
		if !(Refusal is String)
			Refusal := "journal-busy"
		if Refusal != ""
			return _BackupMenu_Refuse("save_title", Refusal, "save_failed")
	}
	Title := _BackupMenu_Text("save_title")
	Path := KL_VaultMenu_Port("choose_save", Title,
		StrLower(Identifiers.App.NAME) . "-" . FormatTime(, "yyyy-MM-dd") . "." . BACKUP_EXTENSION)
	if Path == ""
		return false
	KL_VaultMenu_Port("busy", Title, _BackupMenu_Text("saving"))
	Saved := Backup_Save(_BackupMenu_MetricsDir(), Map("path", Path, "password", Password, "statistics", Statistics),
		BackupDriver(), &Reason)
	if !(Saved is Map)
		return _BackupMenu_Refuse("save_title", Reason, "save_failed")
	KL_VaultMenu_Port("inform", Title, _BackupMenu_Text("saved", Map("file", Path, "size", _BackupMenu_Size(Saved["bytes"]))))
	return true
}





; ==========================
; ==========================
; ======= 3/ Restore =======
; ==========================
; ==========================

; A system as people read it.
_BackupMenu_SystemName(System) {
	return System == "windows" ? BACKUP_SYSTEM_WINDOWS : System == "macos" ? BACKUP_SYSTEM_MACOS
		: System == "linux" ? BACKUP_SYSTEM_LINUX : System
}

; What a file holds, and what becomes of what is here.
_BackupMenu_Contents(Note) {
	Text := _BackupMenu_Text("made", Map("date", SubStr(Note["made_at"], 1, 10), "system", _BackupMenu_SystemName(Note["system"])))
		. "`n• " . _BackupMenu_Text("has_settings")
	if Note.Get("words_bytes", 0)
		Text .= "`n• " . _BackupMenu_Text("has_words")
	if Note["computers"]
		Text .= "`n• " . _BackupMenu_Text("has_statistics")
	return Text . "`n`n" . _BackupMenu_Text("replaces")
}

; « Restore… »
BackupMenu_Restore() {
	if !LearnedWords_IsReady()
		return _BackupMenu_Refuse("restore_title", "words-not-ready", "restore_failed")
	Title := _BackupMenu_Text("restore_title")
	Path := KL_VaultMenu_Port("choose_open", Title)
	if Path == ""
		return false
	Secret := KL_VaultMenu_Port("ask_secret", Title, _BackupMenu_Text("ask_secret"))
	if Secret == ""
		return false
	; The vault of this computer seals what comes in
	_BackupMenu_OpenVault()
	Opened := Backup_Open(Path, Secret, &Reason)
	if !(Opened is Map)
		return _BackupMenu_Refuse("restore_title", Reason, "restore_failed")
	if Opened["note"]["computers"] && KL_VAULT_State == "locked"
		return _BackupMenu_Refuse("restore_title", "vault-locked", "restore_failed")
	KL_VaultMenu_Port("choose", Title, _BackupMenu_Contents(Opened["note"]), Title, t("common.cancel"),
		_BackupMenu_Bring.Bind(Opened))
	return true
}

; What the file would run, here or on another system: the first sentence asks, the others add.
; @param Found {Map} code (Boolean), elsewhere (Array of systems) and launchers, how many keys start a program.
_BackupMenu_CodeQuestion(Found) {
	static SYSTEM_SEPARATOR := " / "
	Names := "", Said := ""
	for _, System in Found["elsewhere"]
		Names .= (Names == "" ? "" : SYSTEM_SEPARATOR) . _BackupMenu_SystemName(System)
	for _, Part in [[Found["code"], "asks_code", "", ""],
		[Names != "", "asks_code_elsewhere", "also_code_elsewhere", Map("systems", Names)],
		[Found["launchers"], "asks_launchers", "also_launchers", Map("n", Found["launchers"])]]
		if Part[1]
			Said .= Said == "" ? _BackupMenu_Text(Part[2], Part[4]) : "`n`n" . _BackupMenu_Text(Part[3], Part[4])
	return Said
}

; Brings an opened file in, then starts the program again with its settings.
; @param WithCode {Boolean|String} The answer about its personal code, "" while nobody was asked.
_BackupMenu_Bring(Opened, Accepted, WithCode := "") {
	if !Accepted
		return false
	Title := _BackupMenu_Text("restore_title"), Driver := BackupDriver()
	KL_VaultMenu_Port("busy", Title, _BackupMenu_Text("restoring"))
	Result := Backup_Restore(_BackupMenu_MetricsDir(), Opened, Driver, &Reason, WithCode)
	if !(Result is Map)
		return _BackupMenu_Refuse("restore_title", Reason, "restore_failed")
	if Result.Has("asks_code") {
		KL_VaultMenu_Port("choose_among", Title, _BackupMenu_CodeQuestion(Result["asks_code"]),
			[_BackupMenu_Text("without_code"), _BackupMenu_Text("with_code")], t("common.cancel"),
			(Choice) => _BackupMenu_Bring(Opened, Choice > 0, Choice == 2))
		return true
	}
	; The old settings cannot be written meanwhile: ConfigRestore_Run holds them until the restart
	KL_VaultMenu_Port("inform", Title,
		_BackupMenu_Text("restored", Map("words", IsObject(Result["words"]) ? Result["words"].Added : 0))
		. (Result["replaced"] != "" ? "`n`n" . _BackupMenu_Text("kept_in", Map("folder", Result["replaced"])) : ""))
	return Driver.Restart() || _BackupMenu_Refuse("restore_title", "restart-refused", "restart_failed")
}





; ==================================
; ==================================
; ======= 4/ A Copy Each Day =======
; ==================================
; ==================================

; Chooses the folder and writes the first copy. It opens with the recovery code alone, so
; there is one, noted or shown now, before the folder is asked for.
_BackupMenu_StartCopy() {
	return KL_VaultMenu_WithCode(_BackupMenu_ChooseCopyFolder)
}

_BackupMenu_ChooseCopyFolder() {
	Title := _BackupMenu_Text("copy_title"), Failed := "dialog.metrics.backup_failed"
	Path := KL_VaultMenu_Port("choose_folder", Title)
	if Path == ""
		return false
	if !KL_Backup_SetFolder(Path)
		return _BackupMenu_Refuse("copy_title", "folder-not-saved", Failed)
	Result := KL_Backup_Now(_BackupMenu_MetricsDir())
	KL_VaultMenu_Port("changed")
	if !Result["ok"]
		return _BackupMenu_Refuse("copy_title", Result["reason"], Failed)
	KL_VaultMenu_Port("inform", Title, _BackupMenu_Text("copied", Map("folder", Result["folder"])))
	return true
}

; « Keep a daily copy in a folder… », ticked while there is one.
BackupMenu_KeepCopy() {
	Folder := KL_Backup_Folder()
	if Folder == ""
		return _BackupMenu_StartCopy()
	KL_VaultMenu_Port("choose", _BackupMenu_Text("copy_title"), _BackupMenu_Text("copy_stop", Map("folder", Folder)),
		_BackupMenu_Text("stop"), t("common.cancel"), _BackupMenu_StopCopy)
	return true
}

_BackupMenu_StopCopy(Accepted) {
	if !Accepted
		return false
	if !KL_Backup_Stop()
		return _BackupMenu_Refuse("copy_title", "state-not-saved", "dialog.metrics.backup_failed")
	KL_VaultMenu_Port("changed")
	return true
}

; Offers that copy, once per computer: the answer is remembered before it is acted on.
BackupMenu_OfferCopy() {
	if KL_Backup_Folder() != "" || KL_Backup_WasOffered() || !KL_Backup_SetOffered()
		return false
	KL_VaultMenu_Port("choose", _BackupMenu_Text("copy_title"), _BackupMenu_Text("copy_offer"),
		_BackupMenu_Text("choose_folder"), _BackupMenu_Text("no_thanks"),
		(Accepted) => Accepted && _BackupMenu_StartCopy())
	return true
}





; =============================
; =============================
; ======= 5/ The Driver =======
; =============================
; =============================

; What the backup jobs ask the other parts of the driver (backup_job.ahk).
class BackupDriver {
	AppVersion => Updater_CurrentVersion()

	; The restart that waits for the message of a restore, 0 when none does.
	Reload := 0

	; The folder that keeps the settings a restore replaced, "" before one.
	Replaced := ""

	SaveSettings(Folder) {
		global _ConfigDir
		return ConfigBackup_CopyOut(_ConfigDir, Folder)
	}

	HoldsCode(Folder) {
		global _ConfigDir
		return ConfigBackup_HoldsCode(_ConfigDir, Folder)
	}

	RestoreSettings(Folder, System, WithCode) {
		global _ConfigDir
		return ConfigRestore_Run(() => ConfigBackup_BringIn(_ConfigDir, Folder, , , WithCode), ObjBindMethod(this, "_Note"), ObjBindMethod(this, "_Keep"))
	}

	_Note(Phase) {
		this.Replaced := Phase.Get("backup_path", "")
	}

	_Keep(Reload) {
		this.Reload := Reload
		return 1
	}

	; @returns {Boolean} Whether the program is starting again.
	Restart() => IsObject(this.Reload) && this.Reload.Call()

	WordsReady() => LearnedWords_IsReady()
	Words() => LearnedWords_Text()
	BringWords(Text) => LearnedWords_Bring(Text)
}

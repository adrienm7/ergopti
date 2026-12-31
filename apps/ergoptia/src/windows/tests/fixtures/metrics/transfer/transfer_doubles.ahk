; tests/fixtures/metrics/transfer/transfer_doubles.ahk

; ==============================================================================
; MODULE: Backup File Doubles
; DESCRIPTION:
; Loads the vault, the backup file and the daily copy over real files, with a tar of
; its own and the settings and the learned words of a made-up program: the archive is a list of names and texts, so that a computer without the
; system's tar runs every step.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../core/logger/engine/tick_count.ahk
#Include ../../../../core/crypto/crypto.ahk
#Include ../../../../core/fs/adapters/file_system.ahk
#Include ../../../../core/text/engine/json.ahk
#Include ../../../../metrics/engine/json.ahk
#Include ../../../../metrics/engine/privacy/vault.ahk
#Include ../../../../metrics/adapters/transfer_files.ahk
#Include ../../../../metrics/engine/transfer/transfer.ahk
#Include ../../../../metrics/engine/transfer/backup.ahk
#Include ../../../../_generated/identifiers.ahk
#Include ../../../../_generated/registry_limits.ahk
#Include ../../../../settings/engine/backup/backup_file.ahk
#Include ../../../../settings/engine/backup/backup_job.ahk
#Include ../../../../settings/engine/backup/backup_commands.ahk

global HOME := A_Temp . "\ergopti_transfer_child_" . DllCall("GetCurrentProcessId")
global KL_MIG_VAULT_POSTURE := "vault:"
global _ConfigDir := HOME . "\config\"
global BACKUP_PASSWORD_ITERATIONS := 4

class KLMigration {
	static active := false
}

AppFoldersRoot() => HOME . "\local\"
KL_MetricsDirFor(Folder) => RTrim(Folder, "\") . "\metrics"
KL_LedgerPurge_WithJournal(MetricsDir, Body) => Called("journal") ? Body.Call() : 0
Updater_CurrentVersion() => "2.0.0"
TimingsGet(Section, Key) => RegistryLimitsCount(Section, Key)
LearnedWords_IsReady() => Child.answers.Get("words ready", true)
LearnedWords_Text() => Child.answers.Get("words", "ergoptique")
LearnedWords_Bring(Text) => (Called("words", Text), {Refusal: Child.answers.Get("words refusal", ""), Added: 7})
ConfigBackup_CopyOut(ConfigDir, Folder) => (Called("settings of", ConfigDir), Put(Folder . "\config.toml", "a = 1"), 1)
ConfigBackup_HoldsCode(ConfigDir, Folder) => Child.answers.Get("code", "")
ConfigBackup_BringIn(ConfigDir, Folder, Rules?, ClockFn?, WithCode := "") => (Called("settings to", ConfigDir, Read(Folder . "\config.toml"), "code:" . WithCode), Map("ok", Child.answers.Get("settings", true)))
; The transaction of updater/engine/config_restore.ahk: the reload is handed over once the files are there.
ConfigRestore_Run(Replace, Report, Schedule) => Replace.Call()["ok"] && (Report.Call(Map("phase", "restored", "backup_path", "D:\kept")), true) && Schedule.Call(Called.Bind("reload")) == 1
KL_Mig_ReadMarker() => Child.answers.Get("marker", "vault:" . KL_VAULT_FolderId)
_KL_JournalEnter() => Called("enter") ? Map() : 0
_KL_JournalLeave(Scope) => Called("leave")
ShellRunner_SystemProgramCommand(Program, Arguments) => Program . "|" . Arguments

; The tar's own work, by its arguments; Child.answers["tar"] can answer in its place.
RunWait(Command, Folder, Options) {
	if InStr(Command, "cmd.exe") {
		Kinds := InStr(Command, "-tvf") > 0
		Put(Folder . "\entries.txt", Child.answers.Get(Kinds ? "kinds" : "entries", Kinds ? "drwx a/`r`n-rw- a/b" : "a/`r`na/..b"))
		return Child.answers.Get("listing", 0)
	}
	Called("run", Command, Options)
	if Child.answers.Has("tar")
		return Child.answers["tar"]
	if InStr(Command, "-czf") {
		Packed := Map()
		loop files Folder . "\files\*", "FR"
			Packed[SubStr(A_LoopFilePath, StrLen(Folder . "\files\") + 1)] := FileRead(A_LoopFilePath, "UTF-8-RAW")
		if Child.answers.Has("after tar")
			Child.answers["after tar"].Call()
		FileAppend(KL_JsonEncode(Packed), Folder . "\files.tar.gz", "UTF-8-RAW")
		return 0
	}
	; The system's tar makes no folder of its own
	if !DirExist(Folder . "\files")
		return 1
	for Name, Text in JsonParse(FileRead(Folder . "\files.tar.gz", "UTF-8-RAW"))
		Put(Folder . "\files\" . Name, Text)
	return 0
}

; Writes a file, its folders included.
Put(Path, Text) {
	SplitPath(Path, , &Parent)
	DirCreate(Parent)
	if FileExist(Path)
		FileDelete(Path)
	FileAppend(Text, Path, "UTF-8-RAW")
}

Read(Path) => FileExist(Path) ? FileRead(Path, "UTF-8-RAW") : "no file"

Device(Folder, Id, Ledger, Host := "host") {
	Put(Folder . "\by_device\" . Id . "\data.sql", Ledger)
	Put(Folder . "\by_device\" . Id . "\device.json", '{"device_id":"' . Id . '","host_signature":"' . Host . '"}')
}

; The names below a folder, one space between two. A_LoopFilePath begins with the
; folder as it is given; the full path spells a short one (RUNNER~1) in full.
Below(Folder) {
	Text := ""
	loop files Folder . "\*", "FR"
		Text .= (Text == "" ? "" : " ") . SubStr(A_LoopFilePath, StrLen(Folder) + 2)
	return Text
}

; Another computer: its own metrics folder and account folder, and no vault.
Computer(Name) {
	global KL_VAULT_RECOVERY_ITERATIONS := 4
	KL_Vault_ResetForTest()
	DirCreate(HOME . "\" . Name . "\metrics"), DirCreate(HOME . "\" . Name . "\local"), DirCreate(HOME . "\local")
	KL_Vault_Init(HOME . "\" . Name . "\metrics", HOME . "\" . Name . "\local")
	KL_Vault_Load()
	Logs(), Calls()
	return HOME . "\" . Name . "\metrics"
}

Reset() {
	if DirExist(HOME)
		DirDelete(HOME, true)
	DirCreate(HOME . "\local")
	KLBackup.state := "", KLBackup.running := false, KLBackup.tried_at := 0, KLMigration.active := false
}

; The message Body ends with, or its answer.
Told(Body) {
	try return Body.Call()
	catch Error as Failure
		return Failure.Message
}

OnExit((*) => (DirExist(HOME) ? DirDelete(HOME, true) : 0, 0))

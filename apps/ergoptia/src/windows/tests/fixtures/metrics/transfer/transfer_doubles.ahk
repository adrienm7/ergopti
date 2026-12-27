; tests/fixtures/metrics/transfer/transfer_doubles.ahk

; ==============================================================================
; MODULE: Statistics Transfer Doubles
; DESCRIPTION:
; Loads the vault, the transfer and the daily copy over real files, with a tar of
; its own: the archive is a list of names and texts, so that a computer without the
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

global HOME := A_Temp . "\ergopti_transfer_child_" . DllCall("GetCurrentProcessId")
global KL_MIG_VAULT_POSTURE := "vault:"

class KLMigration {
	static active := false
}

AppFoldersRoot() => HOME . "\local\"
TimingsGet(Section, Key) => Section == "limits" && Key == "transfer_header_bytes" ? 65536 : 0
KL_Mig_ReadMarker() => Child.answers.Get("marker", "vault:" . KL_VAULT_FolderId)
_KL_JournalEnter() => Called("enter") ? Map() : 0
_KL_JournalLeave(Scope) => Called("leave")
ShellRunner_SystemProgramCommand(Program, Arguments) => Program . "|" . Arguments

; The tar's own work, by its arguments; Child.answers["tar"] can answer in its place.
RunWait(Command, Folder, Options) {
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

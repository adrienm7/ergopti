; tests/unit/backup/engine/test_backup_job.ahk

; ==============================================================================
; MODULE: Backup Job Tests (Windows)
; DESCRIPTION:
; Opens the backup file of common/tests/corpus/backup/backup_vectors.json, made by
; tar, gzip and openssl as macOS and Linux make theirs, then saves and restores real
; folders through CNG, DPAPI and the system's tar. The Lua drivers run the same cases
; in backup_job_contract.lua.
; ==============================================================================

; What the program's other parts answer.
class _BkJ_Ports {
	AppVersion := "2.0.0", Ready := true, Text := "# learned words, version 1`nergoptique`t4`n"
	Brought := "", Replaced := "", Settings := "", System := "", Order := ""
	SaveSettings(Folder) {
		DirCreate(Folder . "\config")
		FileAppend("[a]`nb = 1`n", Folder . "\config\config.toml", "UTF-8-RAW")
		return true
	}
	HoldsCode(Folder) => ""
	RestoreSettings(Folder, System, WithCode) {
		this.Settings := _KLT_Text(Folder . "\config\config.toml"), this.System := System, this.Order .= "settings "
		return true
	}
	WordsReady() => this.Ready
	Words() => this.Text
	BringWords(Text) {
		this.Brought := Text, this.Order .= "words "
		return {Refusal: "", Added: 1}
	}
}

; Runs Body(Root) with short derivations.
_BkJ_With(Body) {
	global BACKUP_PASSWORD_ITERATIONS
	Saved := BACKUP_PASSWORD_ITERATIONS
	BACKUP_PASSWORD_ITERATIONS := 4
	try _KLT_With(Body)
	finally BACKUP_PASSWORD_ITERATIONS := Saved
}

_BkJ_Vectors() {
	return JsonParse(FileRead(A_ScriptDir . "\..\..\common\tests\corpus\backup\backup_vectors.json", "UTF-8"))
}

_BkJ_Vector(Root) {
	Vector := _BkJ_Vectors(), Path := Root . "\vector"
	FSWriteBytesStrict(Path, CryptoBase64Decode(Vector["file_base64"]))
	for Index, Secret in [Vector["password"], Vector["recovery_code"]] {
		MetricsDir := _KLT_Computer(Root, "new" . Index), Ports := _BkJ_Ports()
		Opened := Backup_Open(Path, Secret, &Reason)
		AssertTrue(Opened is Map, Reason)
		for Name, Value in Vector["note"]
			AssertEqual(Value, Opened["note"][Name], Name)
		Back := Backup_Restore(MetricsDir, Opened, Ports, &Reason)
		AssertTrue(Back is Map, Reason)
		AssertEqual(1, Back["computers"]["added"])
		AssertEqual(Vector["words"], Ports.Brought)
		AssertEqual(Vector["settings"], Ports.Settings)
		AssertEqual("linux", Ports.System)
		AssertEqual("words settings ", Ports.Order, "the settings start the program again: last")
		AssertEqual(Vector["data_sql"], _KLT_Text(MetricsDir . "\by_device\" . Vector["device"] . "\data.sql"))
		AssertEqual(Vector["folder_key"], KL_Vault_Hex(KL_VAULT_FolderKey), "the statistics can be read here")
	}
}
Test("backup file: the file of another system opens with the password and with the code",
	(*) => _BkJ_With(_BkJ_Vector))

_BkJ_Refused(Root) {
	Vector := _BkJ_Vectors()
	for Row in Vector["refused"] {
		AssertFalse(BackupFile_Parse(Row["head"], &Reason) is Map, Row["name"])
		AssertEqual(Row["reason"], Reason, Row["name"])
	}
	Bytes := CryptoBase64Decode(Vector["file_base64"]), Path := Root . "\vector"
	FSWriteBytesStrict(Path, Bytes)
	AssertFalse(Backup_Open(Path, "another password", &Reason) is Map)
	AssertEqual("wrong-secret", Reason)
	AssertFalse(Backup_Open(Root . "\nowhere", "x", &Reason) is Map)
	AssertEqual("unreadable", Reason)
	NumPut("UChar", NumGet(Bytes, Bytes.Size - 1, "UChar") ^ 1, Bytes, Bytes.Size - 1)
	FSWriteBytesStrict(Path, Bytes)
	MetricsDir := _KLT_Computer(Root, "new"), Ports := _BkJ_Ports()
	AssertFalse(Backup_Restore(MetricsDir, Backup_Open(Path, Vector["password"]), Ports, &Reason) is Map)
	AssertEqual("damaged", Reason)
	AssertEqual("", Ports.Order, "a damaged file changes nothing")
	AssertEqual("absent", KL_VAULT_State)
	Ports.Ready := false
	AssertFalse(Backup_Restore(MetricsDir, Backup_Open(Path, Vector["password"]), Ports, &Reason) is Map)
	AssertEqual("words-not-ready", Reason)
}
; A copy that stops in the middle, as on a full disk: here a program holds the file.
_BkJ_CutInstall(Root) {
	Vector := _BkJ_Vectors(), Path := Root . "\vector", Work := Root . "\work"
	FSWriteBytesStrict(Path, CryptoBase64Decode(Vector["file_base64"]))
	MetricsDir := _KLT_Computer(Root, "new"), Opened := Backup_Open(Path, Vector["password"])
	Folder := Work . "\files\by_device\" . Vector["device"]
	DirCreate(Folder)
	FileAppend(Vector["data_sql"], Folder . "\data.sql", "UTF-8-RAW")
	FileAppend('{"host_signature": "other"}', Folder . "\device.json", "UTF-8-RAW")
	Transfer := KL_Vault_OpenTransfer(Opened["vault_text"], "", &Reason, KL_Vault_Unhex(Opened["note"]["folder_key"]))
	Held := FileOpen(Folder . "\data.sql", "r-rwd")
	AssertThrows(() => KL_Transfer_Install(MetricsDir, Work, Transfer))
	Held.Close()
	loop files MetricsDir . "\*", "D"
		AssertEqual("by_device", A_LoopFileName, "the half-made folder gives its room back")
	AssertEqual(1, KL_Transfer_Install(MetricsDir, Work, Transfer)["added"], "then it comes back whole")
}
Test("backup file: a restore that is cut leaves no half-made folder", (*) => _BkJ_With(_BkJ_CutInstall))

; The sentences of the question, for the cases both Lua ports replay.
_BkJ_Questions() {
	Asked := 0
	for _, Row in JsonParse(FileRead(_SharedDir . "\tests\corpus\backup\code_question_vectors.json", "UTF-8"))["cases"] {
		if !(Row["found"] is Map)
			continue
		Expected := "", Asked += 1
		for _, Name in Row["said"]
			Expected .= (Expected == "" ? "" : "`n`n") . StrReplace(StrReplace(t("dialog.backup." . Name), "{systems}", Row["systems"]), "{n}", Row["found"]["launchers"])
		Said := _BackupMenu_CodeQuestion(Row["found"])
		AssertEqual(Expected, Said, Row["id"])
		AssertFalse(InStr(Said, "{"), "every name is filled: " . Said)
		AssertTrue(Row["systems"] == "" || InStr(Said, Row["systems"]), Row["id"])
	}
	AssertTrue(Asked > 0)
}
Test("backup file: the question says which systems would run the code (config-code-here)", _BkJ_Questions)

_BkJ_Lengths() {
	for Row in [["12345678", true], ["1234567", false], ["été été", false], ["étéétéét", true], ["😀😀😀😀", false], ["", false]]
		AssertEqual(Row[2], BackupFile_IsLongEnough(Row[1]) ? true : false, Row[1])
}
Test("backup file: a password counts its characters", _BkJ_Lengths)
Test("backup file: what is damaged, later or another file changes nothing", (*) => _BkJ_With(_BkJ_Refused))

_BkJ_RoundTrip(Root) {
	Code := KL_Vault_Create()
	MetricsDir := Root . "\old\config\metrics", Path := Root . "\été.backup", Ports := _BkJ_Ports()
	_KLT_AddDevice(MetricsDir, _KLT_DEVICE, _KLT_LEDGER, "old-host")
	OldKey := KL_Vault_Hex(KL_VAULT_FolderKey)
	Password := "l'été, 100 % 😀"
	Request := Map("path", Path, "password", Password, "statistics", true)
	Result := Backup_Save(MetricsDir, Request, Ports, &Reason)
	AssertTrue(Result is Map, Reason)
	AssertEqual(1, Result["computers"])
	Raw := FileRead(Path, "CP28591")
	for Clear in ["ergoptique", "by_device", "Vieil ordinateur", "config.toml"]
		AssertFalse(InStr(Raw, Clear), Clear . " is not readable")
	for Index, Secret in [Password, Code] {
		NewDir := _KLT_Computer(Root, "new" . Index), Back := _BkJ_Ports()
		Opened := Backup_Open(Path, Secret, &Reason)
		AssertTrue(Opened is Map, Reason)
		AssertEqual("windows", Opened["note"]["system"])
		AssertTrue(Backup_Restore(NewDir, Opened, Back, &Reason) is Map, Reason)
		AssertEqual(Ports.Text, Back.Brought)
		AssertEqual(_KLT_LEDGER, _KLT_Text(NewDir . "\by_device\" . _KLT_DEVICE . "\data.sql"))
		AssertEqual(OldKey, KL_Vault_Hex(KL_VAULT_FolderKey))
	}
}
Test("backup file: what is saved here comes back with either secret", (*) => _BkJ_With(_BkJ_RoundTrip))

_BkJ_Rules(Root) {
	MetricsDir := Root . "\old\config\metrics", Path := Root . "\file", Ports := _BkJ_Ports()
	Request := Map("path", Path, "password", "", "statistics", false)
	Refused(Reason) {
		AssertFalse(Backup_Save(MetricsDir, Request, Ports, &Said) is Map, Reason)
		AssertEqual(Reason, Said)
		AssertFalse(FileExist(Path), Reason)
	}
	Refused("vault-locked")
	Request["password"] := "été été"
	Refused("short-password")
	Request["password"] := "a long password", Request["statistics"] := true
	Refused("vault-locked")
	Request["statistics"] := false, Ports.Ready := false
	Refused("words-not-ready")
	Ports.Ready := true, Ports.Text := ""
	AssertTrue(Backup_Save(MetricsDir, Request, Ports, &Reason) is Map, Reason)
	_KLT_Computer(Root, "new")
	Back := _BkJ_Ports()
	AssertTrue(Backup_Restore(Root . "\new\config\metrics", Backup_Open(Path, "a long password"), Back, &Reason) is Map, Reason)
	AssertEqual("settings ", Back.Order, "no word to bring")
	AssertEqual("absent", KL_VAULT_State, "no key nothing here needs")
	Code := KL_Vault_Create(), Request["password"] := ""
	AssertTrue(Backup_Save(MetricsDir, Request, Ports, &Reason) is Map, Reason)
	AssertTrue(Backup_Open(Path, Code) is Map, "a daily copy opens with the recovery code")
}
Test("backup file: without a vault the password is enough, and each refusal has its reason",
	(*) => _BkJ_With(_BkJ_Rules))

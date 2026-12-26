; tests/unit/metrics/engine/privacy/test_transfer_refusals.ahk

; ==============================================================================
; MODULE: Transfer Refusal Tests (Windows)
; DESCRIPTION:
; What a transfer refuses before the system's tar runs: which folders are one
; device's, why a file does not open, and that a refused import leaves this
; computer as it was. No archive is made here.
; ==============================================================================

#Include ../../../../support/metrics/vault_home.ahk





; =================================
; =================================
; ======= 1/ Device folders =======
; =================================
; =================================

_KLTR_IsDeviceFolder() {
	Long := Format("{:0128}", 0)
	for Name in ["a", "linux-tour", "f3c1a8e0-9b3d", "A.b_c-1", Long]
		AssertTrue(KL_Transfer_IsDeviceFolder(Name), Name)
	for Name in ["", ".", "..", "a..b", "a.", ".a", "-a", "_a", "a b", "a\b", "a/b", "a:b", "é", "a`n", Long . "0", 12, Map()]
		AssertFalse(KL_Transfer_IsDeviceFolder(Name), "item " . A_Index)
}
Test("Transfer folders: no name that could leave the folder is a device's (transfer-device-folder)", _KLTR_IsDeviceFolder)

_KLTR_AddDevice(Home, Id, Ledger := "ledger") {
	Folder := Home.Metrics . "\by_device\" . Id
	DirCreate(Folder)
	VaultHome_Put(Folder . "\data.sql", Ledger)
	VaultHome_Put(Folder . "\device.json", '{"device_id":"' . Id . '"}')
	return Folder
}

_KLTR_Devices(Home) {
	AssertEqual(0, KL_Transfer_Devices(Home.Metrics).Length)
	Folder := _KLTR_AddDevice(Home, "device-a", "12345")
	FileDelete(_KLTR_AddDevice(Home, "device-b") . "\data.sql")
	FileDelete(_KLTR_AddDevice(Home, "device-c") . "\device.json")
	_KLTR_AddDevice(Home, "device d")
	Previous := Critical("On")
	try {
		Devices := KL_Transfer_Devices(Home.Metrics)
		AssertTrue(A_IsCritical, "the caller's Critical is put back")
	} finally Critical(Previous)
	AssertEqual(1, Devices.Length, "a folder without a ledger or a name is not a device's")
	AssertEqual("device-a|" . Folder . "|5", Devices[1]["id"] . "|" . Devices[1]["folder"] . "|" . Devices[1]["bytes"])
	Scope := _KL_JournalEnter()
	try AssertContains(VaultHome_Thrown(() => KL_Transfer_Devices(Home.Metrics)).Message, "the journal is busy")
	finally _KL_JournalLeave(Scope)
	AssertEqual(1, KL_Transfer_Devices(Home.Metrics).Length, "the journal is free again after each call")
}
Test("Transfer folders: every whole device folder is listed while the journal is still (transfer-device-folder)",
	VaultHome_Run.Bind(_KLTR_Devices))





; ===================================
; ===================================
; ======= 2/ Work and refusal =======
; ===================================
; ===================================

; How many work folders are left.
_KLTR_WorkFolders() {
	Count := 0
	loop files AppFoldersRoot() . "transfer-*", "D"
		Count += 1
	return Count
}

_KLTR_WithWork(Home) {
	Reason := "stale", Seen := []
	Body(Work) {
		AssertTrue(DirExist(Work), "the work folder is there")
		Seen.Push(Work)
		VaultHome_Put(Work . "\file", "text")
		return "done"
	}
	AssertEqual("done", _KL_Transfer_WithWork(Body, &Reason))
	AssertEqual("", Reason)
	_KL_Transfer_WithWork(Body, &Reason)
	AssertTrue(Seen[1] != Seen[2], "two jobs never share a folder")
	AssertTrue(InStr(Seen[1], AppFoldersRoot() . "transfer-") == 1, "in the folder of this account")
	AssertEqual("", _KL_Transfer_WithWork((Work) => _KL_Transfer_Refuse("damaged"), &Reason))
	AssertEqual("damaged", Reason)
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [Keystats] Statistics transfer refused (damaged): damaged."))
	Fail(Work) {
		Body(Work)
		throw Error("the disk is gone.")
	}
	AssertEqual("", _KL_Transfer_WithWork(Fail, &Reason))
	AssertEqual("failed", Reason)
	AssertEqual(1, JournalHome_Logged(Home, "Statistics transfer refused (failed): the disk is gone."))
	AssertEqual(0, JournalHome_Logged(Home, "gone.."), "one full stop ends the line")
	AssertEqual(0, _KLTR_WorkFolders(), "nothing in clear is left behind")
}
Test("Transfer work: its folder is removed whatever happened, and the reason kept (transfer-work)",
	VaultHome_Run.Bind(_KLTR_WithWork))

; A driver stopped in the middle of a transfer leaves its folder: the next one knows it.
_KLTR_LeftWork(Home) {
	static GONE := 4294967280 ; no process of Windows has a number this high
	global _KLPF_CLEANUP_DEBTS
	Reason := ""
	Name := _KL_Transfer_WithWork((Work) => SubStr(Work, StrLen(AppFoldersRoot()) + 1), &Reason)
	Left := AppFoldersRoot() . StrReplace(Name, "transfer-" . ProcessExist(), "transfer-" . GONE)
	AssertTrue(InStr(Left, GONE), "the name says which driver made the folder")
	DirCreate(Left . "\files")
	VaultHome_Put(Left . "\files\data.sql", "statistics in clear")
	KL_Transfer_ReapLeft()
	AssertFalse(DirExist(Left), "nothing in clear outlives the driver that was stopped")
	AssertFalse(_KLPF_CLEANUP_DEBTS.Has(Left), "a removed folder is not tried again")
	AssertTrue(KLPF_DeletePrivateStage(Left, _KL_Transfer_DropWork), "a folder removed in between is done")
}
Test("Transfer work: the folder of a stopped driver is removed by the next one (transfer-work)",
	VaultHome_Run.Bind(_KLTR_LeftWork))

_KLTR_Export(Home) {
	Path := Home.Root . "\export"
	VaultHome_Put(Path, "a former export")
	Refused(Expected, Message) {
		Reason := "stale"
		AssertEqual("", KL_Transfer_Export(Home.Metrics, Path, &Reason), Message)
		AssertEqual(Expected, Reason, Message)
		AssertEqual("a former export", VaultHome_Text(Path), Message)
	}
	KL_Vault_Load()
	_KLTR_AddDevice(Home, "device-a")
	Refused("locked", "without an open vault")
	KL_Vault_Create()
	Scope := _KL_JournalEnter()
	try Refused("failed", "while the journal writes")
	finally _KL_JournalLeave(Scope)
	DirDelete(Home.Metrics . "\by_device\device-a", true)
	Refused("nothing-to-transfer", "without a ledger")
	AssertEqual(0, _KLTR_WorkFolders())
	AssertFalse(FileExist(Path . ".part"))
}
Test("Transfer export: a refusal leaves the former file (transfer-export)", VaultHome_Run.Bind(_KLTR_Export))





; ==========================
; ==========================
; ======= 3/ Opening =======
; ==========================
; ==========================

; A transfer file of the open vault whose payload is no archive, and its parts.
_KLTR_MakeFile(Home, Code, Note := "") {
	Payload := Home.Root . "\payload", Password := Format("{:064}", 7)
	VaultHome_Put(Home.Root . "\plain", "no archive")
	_KL_Transfer_Encrypt(Home.Root . "\plain", Payload, Password)
	Sha := KL_Vault_Hex(CryptoSha256Digest(FileRead(Payload, "RAW"))), Vault := KL_Vault_TransferText()
	Sealed := KL_Vault_SealText(Note == "" ? Password . ":" . Sha . ":" . FileGetSize(Payload) : Note)
	Header := KL_TRANSFER_HEADER . "`n" . Vault . "payload:" . Sealed . "`n`n"
	Path := Home.Root . "\transfer"
	VaultHome_Put(Path, Header)
	Handle := FileOpen(Path, "a")
	Handle.RawWrite(FileRead(Payload, "RAW"))
	Handle.Close()
	return {Path: Path, Code: Code, Password: Password, Sha: Sha, Start: StrLen(Header), Vault: Vault, Sealed: Sealed}
}

_KLTR_AssertUnopened(Path, Code, Expected, Message) {
	Reason := "stale"
	AssertEqual("", KL_Transfer_Open(Path, Code, &Reason), Message)
	AssertEqual(Expected, Reason, Message)
}

_KLTR_Open(Home) {
	Made := _KLTR_MakeFile(Home, KL_Vault_Create()), Reason := "stale"
	Opened := KL_Transfer_Open(Made.Path, Made.Code, &Reason)
	AssertEqual("", Reason)
	AssertEqual(Made.Path . "|" . Made.Start . "|" . Made.Password . "|" . Made.Sha . "|32", Opened["path"] . "|"
		. Opened["start"] . "|" . Opened["password"] . "|" . Opened["sha256"] . "|" . Opened["bytes"])
	AssertEqual(KL_Vault_Hex(KL_VAULT_FolderKey), KL_Vault_Hex(Opened["transfer"]["key"]))
	_KLTR_AssertUnopened(Made.Path, KL_Vault_RecoveryCode(Buffer(20, 0x33)), "wrong-code", "another vault's code")
	_KLTR_AssertUnopened(Made.Path, "typed", "malformed", "a text that is no code")
	_KLTR_AssertUnopened(Home.Root . "\missing", Made.Code, "unreadable", "no file")
	for Note in ["text", Made.Password . ":" . Made.Sha, Made.Password . ":" . Made.Sha . ":x", "0" . Made.Password . ":" . Made.Sha . ":32",
		Made.Password . ":" . Made.Sha . ":32 "]
		_KLTR_AssertUnopened(_KLTR_MakeFile(Home, Made.Code, Note).Path, Made.Code, "damaged", "note " . A_Index)
}
Test("Transfer file: it opens with its code and names its payload (transfer-open)", VaultHome_Run.Bind(_KLTR_Open))

_KLTR_OpenDamaged(Home) {
	Made := _KLTR_MakeFile(Home, KL_Vault_Create()), Path := Home.Root . "\changed"
	Payload := "payload:" . Made.Sealed . "`n", Head := KL_TRANSFER_HEADER . "`n"
	for Row in [["", "not-a-transfer"], [KL_TRANSFER_HEADER, "not-a-transfer"], [KL_TRANSFER_HEADER . "2`n`n", "not-a-transfer"],
		[StrUpper(KL_TRANSFER_HEADER), "not-a-transfer"], [" " . Head . Made.Vault . Payload . "`n", "not-a-transfer"],
		[Head, "damaged"], [Head . Made.Vault . Payload, "damaged"], [Head . Made.Vault . "`n", "damaged"],
		[Head . "`n" . Made.Vault . Payload . "`n", "damaged"], [Head . Payload . "`n", "damaged"],
		[Head . Made.Vault . Payload . "more`n`n", "damaged"], [Head . "unknown`n" . Payload . "`n", "unknown-format"],
		[Head . Made.Vault . "payload:" . _KL_Vault_SealText(Buffer(32, 9), "text") . "`n`n", "damaged"]] {
		VaultHome_Put(Path, Row[1])
		_KLTR_AssertUnopened(Path, Made.Code, Row[2], "file " . A_Index)
	}
}
Test("Transfer file: a cut or foreign file is told from a wrong code (transfer-open)", VaultHome_Run.Bind(_KLTR_OpenDamaged))





; =========================
; =========================
; ======= 4/ Import =======
; =========================
; =========================

_KLTR_Import(Home) {
	Made := _KLTR_MakeFile(Home, KL_Vault_Create()), Reason := ""
	Opened := KL_Transfer_Open(Made.Path, Made.Code, &Reason)
	KL_Vault_ResetForTest()
	KL_Vault_Init(Home.Root . "\new", Home.Root . "\new")
	KL_Vault_Load()
	Refused(Key, Value, Expected, Message) {
		Changed := Opened.Clone(), Reason := "stale"
		Changed[Key] := Value
		AssertEqual("", KL_Transfer_Import(Home.Root . "\new", Changed, &Reason), Message)
		AssertEqual(Expected, Reason, Message)
		AssertEqual("absent", KL_VAULT_State, Message)
		AssertFalse(DirExist(Home.Root . "\new"), "nothing is written before the archive is whole")
		AssertEqual(0, _KLTR_WorkFolders(), Message)
	}
	Refused("bytes", 31, "damaged", "a payload longer than its note")
	Refused("bytes", 33, "damaged", "a payload that was cut")
	Refused("sha256", Format("{:064}", 1), "damaged", "changed bytes of the same length")
	Refused("start", Opened["start"] + 1, "damaged", "a payload that starts elsewhere")
	Refused("path", Made.Path, "failed", "a whole payload that is no archive")
	Refused("path", Home.Root . "\missing", "failed", "a file that is gone")
}
Test("Transfer import: a damaged payload changes nothing on this computer (transfer-import)",
	VaultHome_Run.Bind(_KLTR_Import))

_KLTR_Detach(Home) {
	Path := Home.Root . "\device.json"
	for Row in [['"old-host"', "transferred:old-host"], ['"transferred:old-host"', "transferred:old-host"],
		['""', "transferred:"], ["12", "transferred:"], ['"transferred"', "transferred:transferred"]] {
		VaultHome_Put(Path, '{"device_id":"a","name":"é","host_signature":' . Row[1] . "}")
		_KL_Transfer_Detach(Path)
		Text := VaultHome_Text(Path), Device := JsonParse(Text)
		AssertEqual(Row[2], Device["host_signature"], "the folder claims no computer")
		AssertEqual("a é", Device["device_id"] . " " . Device["name"], "and keeps its name")
		AssertEqual("}`n", SubStr(Text, -2))
	}
	VaultHome_Put(Path, '{"device_id":"a"}')
	_KL_Transfer_Detach(Path)
	AssertEqual("transferred:", JsonParse(VaultHome_Text(Path))["host_signature"], "a folder that named no host names none")
	VaultHome_Put(Path, "[1]")
	Failure := VaultHome_Thrown(() => _KL_Transfer_Detach(Path))
	AssertEqual("damaged", Failure.Reason)
	AssertEqual("[1]", VaultHome_Text(Path))
}
Test("Transfer import: an imported folder no longer claims its computer (transfer-import)",
	VaultHome_Run.Bind(_KLTR_Detach))

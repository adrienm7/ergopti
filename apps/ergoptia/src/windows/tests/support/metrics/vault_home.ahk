; tests/support/metrics/vault_home.ahk

; ==============================================================================
; MODULE: Vault Home Fixture
; DESCRIPTION:
; Runs a test body on a computer of its own: a metrics folder, a local folder, a
; keyring that was never loaded, a short derivation and the log lines written so
; far. The keyring, the keeper, the backup and the cipher are put back afterwards,
; and the folder is removed.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../filesystem_write_lock.ahk
#Include journal_home.ahk

; @param Body {Func} Called with a Home: Root, Metrics, Config and Local {String},
;   and Lines {Array}.
VaultHome_Run(Body) {
	global KL_VAULT_RECOVERY_ITERATIONS, KL_ENC_KDF_ITERATIONS, KL_ENC_KeyBuffer, KL_ENC_DerivationFailed
	global KL_ENC_MachineIdOverride, KL_ENC_MachineIdOverrideActive, _LOGGER_DEDUP_KEY
	Saved := {Recovery: KL_VAULT_RECOVERY_ITERATIONS, Kdf: KL_ENC_KDF_ITERATIONS, Key: KL_ENC_KeyBuffer,
		Failed: KL_ENC_DerivationFailed, Id: KL_ENC_MachineIdOverride, IdActive: KL_ENC_MachineIdOverrideActive,
		NeverClear: MetricsFilters.never_clear, Initialized: Keystats.initialized, Devices: Keystats.by_device_dir,
		Local: EnvGet(AppDirsWindowsSupportBaseEnv())}
	Root := _FSWL_Path() . "-vault"
	EnvSet(AppDirsWindowsSupportBaseEnv(), Root . "\local")
	Home := {Root: Root, Metrics: Root . "\config\metrics", Config: Root . "\config", Local: AppFoldersRoot(), Lines: []}
	try {
		for Folder in [Home.Metrics . "\by_device", Home.Config . "\hotstrings", Home.Local]
			DirCreate(Folder)
		KL_VAULT_RECOVERY_ITERATIONS := 4, KL_ENC_KDF_ITERATIONS := 4
		KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-000000000001")
		MetricsFilters.never_clear := false
		Keystats.by_device_dir := Home.Metrics . "\by_device\own\"
		_VaultHome_Forget()
		_LOGGER_DEDUP_KEY := ""
		LoggerSetTestSink((Line) => Home.Lines.Push(Line))
		KL_Vault_Init(Home.Metrics, Home.Local)
		Body.Call(Home)
	} finally {
		LoggerClearTestSink()
		_VaultHome_Forget()
		EnvSet(AppDirsWindowsSupportBaseEnv(), Saved.Local)
		KL_VAULT_RECOVERY_ITERATIONS := Saved.Recovery, KL_ENC_KDF_ITERATIONS := Saved.Kdf
		KL_ENC_KeyBuffer := Saved.Key, KL_ENC_DerivationFailed := Saved.Failed
		KL_ENC_MachineIdOverride := Saved.Id, KL_ENC_MachineIdOverrideActive := Saved.IdActive
		MetricsFilters.never_clear := Saved.NeverClear
		Keystats.initialized := Saved.Initialized, Keystats.by_device_dir := Saved.Devices
		DirDelete(Root, true)
	}
}

; Nothing is remembered: no keyring, no keeper, no backup folder.
_VaultHome_Forget() {
	KL_Vault_ResetForTest()
	KLVaultKeeper.ports := Map(), KLVaultKeeper.next_attempt := 0, KLVaultKeeper.refused := ""
	KLVaultKeeper.noted := 0
	KLBackup.state := "", KLBackup.running := false, KLBackup.tried_at := 0
	KLBackup.refreshed_at := 0, KLBackup.purges := 0, KLBackup.told := false
	KLBackup.save := _KL_Backup_Save
}

; Writes the copy each day in place of the archive (KLBackup.save): the ledgers by device,
; read and put in place as the real one, without the system's tar.
VaultHome_SaveCopy(MetricsDir, Path) {
	Ledgers := Map()
	try {
		for Device in KL_Transfer_Devices(MetricsDir)
			Ledgers[Device["id"]] := FSReadStrict(Device["folder"] . "\data.sql")
		FileAppend(KL_JsonEncode(Ledgers), Path . ".part", "UTF-8-RAW")
		KL_TransferFiles_Publish(Path . ".part", Path)
	} catch {
		KL_TransferFiles_Discard(Path . ".part")
		return "failed"
	}
	return ""
}

; What VaultHome_SaveCopy kept of a device in the chosen folder, "none" without a copy.
VaultHome_Copied(Id, Folder := "") {
	Path := (Folder == "" ? KL_Backup_Folder() : Folder) . "\" . _KL_Backup_State()["name"]
	return FileExist(Path) ? JsonParse(VaultHome_Text(Path))[Id] : "none"
}

; Starts the process again, as the device whose local folder is Name.
; @returns {String} What KL_Vault_Load answered.
VaultHome_Restart(Home, Name := "", ReadOnly := false) {
	Local_ := Name == "" ? Home.Local : Home.Root . "\" . Name
	DirCreate(Local_)
	KL_Vault_ResetForTest()
	KL_Vault_Init(Home.Metrics, Local_)
	return KL_Vault_Load(ReadOnly)
}

VaultHome_Text(Path) {
	return FileRead(Path, "UTF-8-RAW")
}

; Replaces a file's text exactly.
VaultHome_Put(Path, Text) {
	if FileExist(Path)
		FileDelete(Path)
	FileAppend(Text, Path, "UTF-8-RAW")
}

; Puts a folder where a file is expected: it exists, and cannot be read as one.
VaultHome_Block(Path) {
	if FileExist(Path)
		FileDelete(Path)
	DirCreate(Path)
}

; What names the file itself, not its path: another one once it was replaced.
VaultHome_Identity(Path) {
	Handle := FileOpen(Path, "r")
	try Snapshot := FSHandleSnapshot(Handle.Handle)
	finally Handle.Close()
	return Snapshot["index_high"] . ":" . Snapshot["index_low"]
}

; What Callback throws, "" when it does not.
VaultHome_Thrown(Callback) {
	try Callback.Call()
	catch as Err
		return Err
	return ""
}

; metrics/engine/transfer/transfer.ahk

; ==============================================================================
; MODULE: Archive Steps (Windows)
; DESCRIPTION:
; The Windows mirror of common/metrics/engine/transfer/transfer_file.lua and
; transfer_steps.lua: what the backup file (settings/engine/backup/backup_job.ahk)
; does to the ledgers of every device of the metrics folder, which become one
; compressed, encrypted payload and come back on another computer.
;
; FEATURES & RATIONALE:
; 1. The payload is encrypted here through CNG, slice by slice, exactly as
;    `openssl enc -aes-256-cbc -md sha256` does on macOS and Linux: Windows
;    ships no openssl, and no key leaves this process.
; 2. The import changes nothing before the file proved whole. A device folder
;    that already exists is kept as it is.
; 3. An imported device.json no longer claims its host, and a half-made folder
;    stays beside by_device: KL_ResolveDevice refuses to start on either.
; ==============================================================================

#Requires AutoHotkey v2.0

; The KL_TRANSFER_* constants.
#Include ../../../_generated/metrics_vault.ahk





; ==========================
; ==========================
; ======= 1/ Payload =======
; ==========================
; ==========================

; The key and IV openssl derives with -md sha256: SHA-256 of the previous block,
; the password and the salt.
; @returns {Array} [key (32 bytes), iv (16 bytes)]
_KL_Transfer_Derive(PasswordHex, Salt) {
	Secret := _KL_Vault_Concat(_KL_Vault_Utf8(PasswordHex), Salt)
	Key := CryptoSha256Digest(Secret)
	Iv := CryptoSha256Digest(_KL_Vault_Concat(Key, Secret))
	Iv.Size := 16
	return [Key, Iv]
}

; Encrypts a file into an openssl payload.
_KL_Transfer_Encrypt(Source, Destination, PasswordHex) {
	Salt := CryptoRandomBytes(8)
	Derived := _KL_Transfer_Derive(PasswordHex, Salt)
	KL_TransferFiles_Write(Destination, Sealed)
	Sealed(Target) {
		return Target.RawWrite(_KL_Vault_Utf8(KL_TRANSFER_SALT_MARK)) + Target.RawWrite(Salt)
			+ _KL_Transfer_Cipher(Source, 0, Target, Derived, true)
	}
}

; Decrypts an openssl payload that starts at Start into a file.
_KL_Transfer_Decrypt(Source, Start, Destination, PasswordHex) {
	Head := FSReadRange(Source, Start, 16)
	if !Head["ok"] || StrGet(Head["buffer"], 8, "UTF-8") != KL_TRANSFER_SALT_MARK
		throw Error("the payload has no salt")
	Salt := Buffer(8)
	FSBufferMove(Salt.Ptr, Head["buffer"].Ptr + 8, 8)
	Derived := _KL_Transfer_Derive(PasswordHex, Salt)
	KL_TransferFiles_Write(Destination, (Target) => _KL_Transfer_Cipher(Source, Start + 16, Target, Derived, false))
}

; Runs AES-256-CBC over a file from Start to its end. Each slice starts from the
; last ciphertext block of the one before; only the last one is padded.
; @returns {Integer} The number of bytes written.
_KL_Transfer_Cipher(Source, Start, Target, Derived, Encrypt) {
	Handle := KL_TransferFiles_Open(Source)
	try {
		Handle.Pos := Start
		Left := Handle.Length - Start, Iv := Derived[2], Slice := Buffer(KL_TRANSFER_SLICE_BYTES), Total := 0
		loop {
			Count := Min(Left, KL_TRANSFER_SLICE_BYTES)
			if Count && Handle.RawRead(Slice, Count) != Count
				throw Error("'" . Source . "' ended early")
			Left -= Count
			Out := CryptoAesCbc(Derived[1], Iv, Slice.Ptr, Count, Encrypt, Left == 0)
			if !(Out is Buffer)
				throw Error("AES refused")
			if Out.UsedSize && Target.RawWrite(Out, Out.UsedSize) != Out.UsedSize
				throw OSError(A_LastError, -1, "short write")
			Total += Out.UsedSize
			if Left == 0
				return Total
			Iv := Buffer(16)
			FSBufferMove(Iv.Ptr, (Encrypt ? Out.Ptr : Slice.Ptr) + Count - 16, 16)
		}
	} finally Handle.Close()
}





; =========================
; =========================
; ======= 2/ Folder =======
; =========================
; =========================

; Whether a folder name is one device's; nothing that could leave the folder passes.
KL_Transfer_IsDeviceFolder(Name) {
	return (Name is String) && StrLen(Name) <= 128 && RegExMatch(Name, "\A[0-9A-Za-z][0-9A-Za-z._-]*\z")
		&& !InStr(Name, "..") && SubStr(Name, -1) != "."
}

; Every device folder that holds a ledger, this device's included.
; @returns {Array} Maps with id, folder and bytes. Appends are whole batches and
;   none runs inside the journal's scope, so that size ends a batch.
KL_Transfer_Devices(MetricsDir) {
	Scope := _KL_JournalEnter()
	if !IsObject(Scope)
		throw Error("the journal is busy")
	try {
		Devices := []
		for Id in KL_TransferFiles_Names(MetricsDir . "\by_device", "D") {
			Folder := MetricsDir . "\by_device\" . Id
			if KL_Transfer_IsDeviceFolder(Id) && FileExist(Folder . "\data.sql") && FileExist(Folder . "\device.json")
				Devices.Push(Map("id", Id, "folder", Folder, "bytes", FileGetSize(Folder . "\data.sql")))
		}
		return Devices
	} finally _KL_JournalLeave(Scope)
}

; The bytes of every computer's ledger.
KL_Transfer_Size(MetricsDir) {
	Total := 0
	for Device in KL_Transfer_Devices(MetricsDir)
		Total += Device["bytes"]
	return Total
}

; Runs Body(Work) over a new folder of this account and always removes it.
; @returns What Body returned, or "" with a reason when it threw.
_KL_Transfer_WithWork(Body, &Reason) {
	Work := AppFoldersRoot() . "transfer-" . ProcessExist() . "-" . KL_Vault_Hex(CryptoRandomBytes(8))
	Reason := ""
	try {
		DirCreate(Work)
		return Body(Work)
	} catch as Err {
		Reason := HasProp(Err, "Reason") ? Err.Reason : "failed"
		LoggerError("Keystats", "Backup refused ({1}): {2}.", Reason, RTrim(Err.Message, "."))
		return ""
	} finally {
		KL_TransferFiles_RemoveFolder(Work)
	}
}

; Removes the work folders of drivers that were stopped in the middle of a transfer:
; they hold the ledgers and the archive in clear. A name without a process was given by
; a version that did not write it, and no such driver runs beside this one.
KL_Transfer_ReapLeft() {
	loop files AppFoldersRoot() . "transfer-*", "D" {
		if InStr(A_LoopFileAttrib, "L") || !RegExMatch(A_LoopFileName, "^transfer-(?:([1-9]\d{0,9})-)?[0-9a-f]{16}$", &Owner)
			continue
		if Owner[1] = "" || KL_LeftFiles_OwnerIsGone(A_LoopFileFullPath, Integer(Owner[1]))
			KLPF_DeletePrivateStage(A_LoopFileFullPath, _KL_Transfer_DropWork)
	}
	return true
}

; One attempt: what is held is tried again later.
_KL_Transfer_DropWork(Work) {
	if DirExist(Work)
		DirDelete(Work, true)
	return true
}

; Removes the folders an import that was cut left beside the devices. The metrics folder
; may be synchronized, and another computer may be importing: only an old one is left.
KL_Transfer_ReapImports(MetricsDir) {
	static LEFT_AFTER_DAYS := 1
	loop files MetricsDir . "\.*.importing", "D" {
		if InStr(A_LoopFileAttrib, "L") || DateDiff(A_Now, A_LoopFileTimeModified, "Days") < LEFT_AFTER_DAYS
			continue
		KLPF_DeletePrivateStage(A_LoopFileFullPath, _KL_Transfer_DropWork)
	}
}

; Stops a job for a reason the menu can explain.
_KL_Transfer_Refuse(Reason) {
	Refusal := Error(Reason)
	Refusal.Reason := Reason
	throw Refusal
}





; ========================
; ========================
; ======= 3/ Steps =======
; ========================
; ========================

; Copies the ledgers of every computer into the folder to archive.
; @returns {Integer} The number of computers.
KL_Transfer_CopyDevices(MetricsDir, Work) {
	Devices := KL_Transfer_Devices(MetricsDir)
	for Device in Devices {
		Folder := Work . "\files\by_device\" . Device["id"]
		DirCreate(Folder)
		KL_TransferFiles_Copy(Device["folder"] . "\device.json", Folder . "\device.json")
		KL_TransferFiles_Copy(Device["folder"] . "\data.sql", Folder . "\data.sql", Device["bytes"])
	}
	return Devices.Length
}

; Archives, compresses and encrypts Work\files into Work\payload.
; @returns {Map} password, sha256 and bytes of the payload.
KL_Transfer_Pack(Work) {
	Names := ""
	for Name in KL_TransferFiles_Names(Work . "\files", "FD")
		Names .= " " . Name
	KL_TransferFiles_Tar(Work, "-czf files.tar.gz -C files" . Names)
	DirDelete(Work . "\files", true)
	Password := KL_Vault_Hex(CryptoRandomBytes(32))
	_KL_Transfer_Encrypt(Work . "\files.tar.gz", Work . "\payload", Password)
	return Map("password", Password, "sha256",
		KL_Vault_Hex(CryptoSha256File(Work . "\payload", 0, KL_TRANSFER_SLICE_BYTES)), "bytes", FileGetSize(Work . "\payload"))
}

; Puts a header and the packed payload in place as one file.
KL_Transfer_Publish(Work, Path, Header) {
	Stage := Path . ".part"
	try {
		KL_TransferFiles_Write(Stage, (Target) =>
			Target.RawWrite(_KL_Vault_Utf8(Header)) + KL_TransferFiles_Append(Work . "\payload", Target))
		KL_TransferFiles_Publish(Stage, Path)
	} catch as Err {
		KL_TransferFiles_Discard(Stage)
		throw Err
	}
}

; Refuses an archive that would write outside the folder it is unpacked in, or that holds
; anything but files and folders. It is asked before anything is unpacked.
_KL_Transfer_RequireInside(Work) {
	for Entry in KL_TransferFiles_List(Work, "-tf", "files.tar.gz", "entries.txt") {
		Path := "\" . StrReplace(Entry, "/", "\") . "\"
		if SubStr(Path, 1, 2) == "\\" || SubStr(Path, 3, 1) == ":" || InStr(Path, "\..\")
			_KL_Transfer_Refuse("damaged")
	}
	for Entry in KL_TransferFiles_List(Work, "-tvf", "files.tar.gz", "entries.txt") {
		Kind := SubStr(Entry, 1, 1)
		if !(Kind == "-" || Kind == "d")
			_KL_Transfer_Refuse("damaged")
	}
}

; Proves a file's payload whole, then decrypts it into Work\files.
; @param Start {Integer} Bytes before the payload.
; @param Note {Map} password, sha256 and bytes of the payload.
KL_Transfer_Unpack(Work, Path, Start, Note) {
	if FileGetSize(Path) - Start != Note["bytes"]
		|| KL_Vault_Hex(CryptoSha256File(Path, Start, KL_TRANSFER_SLICE_BYTES)) != Note["sha256"]
		_KL_Transfer_Refuse("damaged")
	_KL_Transfer_Decrypt(Path, Start, Work . "\files.tar.gz", Note["password"])
	_KL_Transfer_RequireInside(Work)
	DirCreate(Work . "\files")
	KL_TransferFiles_Tar(Work, "-xzf files.tar.gz -C files")
}

; Moves the unpacked device folders into this computer's.
; @param Transfer {Map} The opened vault part: its key makes their rows readable here.
; @returns {Map} added and kept computers.
KL_Transfer_Install(MetricsDir, Work, Transfer) {
	Ids := []
	for Id in KL_TransferFiles_Names(Work . "\files\by_device", "D") {
		Folder := Work . "\files\by_device\" . Id
		if KL_TransferFiles_Names(Folder, "F", "data.sql").Length != 1
			|| KL_TransferFiles_Names(Folder, "F", "device.json").Length != 1
			continue
		if !KL_Transfer_IsDeviceFolder(Id)
			_KL_Transfer_Refuse("damaged")
		_KL_Transfer_Detach(Folder . "\device.json")
		Ids.Push(Id)
	}
	if !Ids.Length
		_KL_Transfer_Refuse("nothing-to-transfer")
	; The key first: a stop after this point leaves nothing unreadable
	if !KL_Vault_Adopt(Transfer, &Reason)
		_KL_Transfer_Refuse(Reason)
	Added := 0
	DirCreate(MetricsDir . "\by_device")
	for Id in Ids {
		if FileExist(MetricsDir . "\by_device\" . Id)
			continue
		Stage := MetricsDir . "\." . Id . ".importing"
		if DirExist(Stage)
			DirDelete(Stage, true)
		try {
			DirCreate(Stage)
			for Name in ["device.json", "data.sql"]
				KL_TransferFiles_Copy(Work . "\files\by_device\" . Id . "\" . Name, Stage . "\" . Name)
			DirMove(Stage, MetricsDir . "\by_device\" . Id, "R")
		} catch as Err {
			; A full disk needs its room back
			KL_TransferFiles_RemoveFolder(Stage)
			throw Err
		}
		Added += 1
	}
	LoggerSuccess("Keystats", "Statistics imported: {1} computer(s) added, {2} already there.", Added, Ids.Length - Added)
	return Map("added", Added, "kept", Ids.Length - Added)
}

; Drops the claim of an imported device.json on the computer it came from: after
; a reinstall the same one would otherwise find two folders that say they are it.
_KL_Transfer_Detach(Path) {
	static MARK := "transferred:"
	Device := JsonParse(FSReadStrict(Path))
	if !(Device is Map)
		_KL_Transfer_Refuse("damaged")
	Host := Device.Get("host_signature", "")
	; Never left empty: KL_ResolveDevice refuses a folder that names no host
	if !(Host is String) || SubStr(Host, 1, StrLen(MARK)) != MARK
		Device["host_signature"] := MARK . ((Host is String) ? Host : "")
	FSWriteBytesStrict(Path, _KL_Vault_Utf8(KL_JsonEncode(Device) . "`n"))
}

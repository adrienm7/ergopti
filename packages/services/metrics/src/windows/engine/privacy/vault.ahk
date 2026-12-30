; metrics/engine/privacy/vault.ahk

; ==============================================================================
; MODULE: Metrics Vault (Windows)
; DESCRIPTION:
; The Windows mirror of the shared vault codec and keyring
; (common/metrics/engine/privacy/vault_codec.lua and vault_keyring.lua): the
; version 2 envelope with its HMAC, the key ids, the recovery code, and the
; keys of option « Coffre + code ». One random folder key seals the ledger;
; vault.key, at the root of the metrics folder, holds it wrapped by a PBKDF2
; key from the recovery code and once per device by that device's random key,
; which DPAPI seals to the Windows account in the local app folder.
;
; FEATURES & RATIONALE:
; 1. Byte-for-byte the shared format: the same envelope, key ids, recovery
;    code, PBKDF2 count and file lines, so a folder synced between a Mac, a
;    Linux machine and a Windows PC opens on all three. The AHK suite replays
;    common/tests/corpus/keystats/vault_vectors.json on these functions.
; 2. The device key never leaves DPAPI unprotected on disk and never enters
;    the synced folder: a copied folder opens only with the recovery code.
; 3. A vault file that exists but does not open here leaves the keyring locked, and
;    KL_Enc_Encrypt then stores the rows in clear until it opens (vault_keeper.ahk).
; 4. vault.key is replaced whole and flushed (FSWriteReplaceOwned), and a write
;    counts only once it reads back. This device keeps its own copy of the last
;    file it opened in the local app folder and heals a lost file or line from
;    it; two vaults created before a sync keep both keys (`former` lines). The
;    rules are vault_keyring.lua's, sections FEATURES & RATIONALE 5 to 7.
; 5. No DllCall here: CNG and DPAPI stay in core/crypto/crypto.ahk and file
;    access in core/fs/adapters, per the OS-purity ratchet.
; ==============================================================================





; ============================
; ============================
; ======= 1/ Constants =======
; ============================
; ============================

; Formats, sizes and file names: the shared catalog's, generated for every driver.
#Include ../../../_generated/metrics_vault.ahk

; Keyring state: "" before KL_Vault_Load, then "absent", "locked" or "unlocked".
global KL_VAULT_State := ""
global KL_VAULT_LockedReason := ""
global KL_VAULT_FolderKey := ""
global KL_VAULT_FolderId := ""
; Every folder key this device opened: key id -> Map("key", Buffer, "mac", Buffer).
global KL_VAULT_Known := Map()
global KL_VAULT_FilePath := ""
global KL_VAULT_DeviceKeyPath := ""
global KL_VAULT_CopyPath := ""
; The file that names the vault whose recovery code was noted (vault_keeper.ahk).
global KL_VAULT_NotedPath := ""





; =============================
; =============================
; ======= 2/ Primitives =======
; =============================
; =============================

; Lowercase hex of a Buffer.
KL_Vault_Hex(Bytes) {
	Out := ""
	loop Bytes.Size
		Out .= Format("{:02x}", NumGet(Bytes, A_Index - 1, "UChar"))
	return Out
}

; A Buffer back from hex, or "" when the text is not even-length hex.
KL_Vault_Unhex(Hex) {
	if !(Hex is String) || Mod(StrLen(Hex), 2) || !RegExMatch(Hex, "\A[0-9a-fA-F]*\z")
		return ""
	Bytes := Buffer(StrLen(Hex) // 2, 0)
	loop Bytes.Size
		NumPut("UChar", Integer("0x" . SubStr(Hex, A_Index * 2 - 1, 2)), Bytes, A_Index - 1)
	return Bytes
}

; The exact UTF-8 bytes of a string, without a NUL.
_KL_Vault_Utf8(Text) {
	Count := StrPut(Text, "UTF-8") - 1
	Bytes := Buffer(Count, 0)
	if Count > 0
		StrPut(Text, Bytes, Count, "UTF-8")
	return Bytes
}

; Two Buffers end to end.
_KL_Vault_Concat(A, B) {
	Out := Buffer(A.Size + B.Size, 0)
	loop A.Size
		NumPut("UChar", NumGet(A, A_Index - 1, "UChar"), Out, A_Index - 1)
	loop B.Size
		NumPut("UChar", NumGet(B, A_Index - 1, "UChar"), Out, A.Size + A_Index - 1)
	return Out
}

; Compares two strings in time independent of where they first differ.
_KL_Vault_Same(A, B) {
	if StrLen(A) != StrLen(B)
		return false
	Differs := 0
	loop StrLen(A)
		Differs |= Ord(SubStr(A, A_Index, 1)) ^ Ord(SubStr(B, A_Index, 1))
	return Differs == 0
}

; HMAC-SHA256 of a Buffer under a Buffer key.
KL_Vault_Hmac(Key, Message) {
	return CryptoHmacSha256(Key, Message.Ptr, Message.Size)
}

; The MAC key of a 32-byte data key.
KL_Vault_MacKey(DataKey) {
	if DataKey.Size != KL_VAULT_KEY_BYTES
		throw ValueError("KL_Vault_MacKey: a data key is 32 bytes")
	return KL_Vault_Hmac(DataKey, _KL_Vault_Utf8(KL_VAULT_MAC_CONTEXT))
}

; The 16-hex identifier of a 32-byte data key.
KL_Vault_KeyId(DataKey) {
	if DataKey.Size != KL_VAULT_KEY_BYTES
		throw ValueError("KL_Vault_KeyId: a data key is 32 bytes")
	return SubStr(KL_Vault_Hex(KL_Vault_Hmac(DataKey, _KL_Vault_Utf8(KL_VAULT_KEY_ID_CONTEXT))), 1,
		KL_VAULT_KEY_ID_HEX_LENGTH)
}

; PBKDF2-HMAC-SHA256, one 32-byte block, through CNG.
KL_Vault_Pbkdf2(Secret, Salt, Iterations) {
	Key := CryptoPbkdf2Sha256(Secret.Ptr, Secret.Size, Salt.Ptr, Salt.Size, Iterations, KL_VAULT_KEY_BYTES)
	if !(Key is Buffer)
		throw OSError(0, -1, "PBKDF2 refused")
	return Key
}





; ===========================
; ===========================
; ======= 3/ Envelope =======
; ===========================
; ===========================

; Whether a stored value is a version 2 envelope (by its marker only).
KL_Vault_IsEnvelope(Value) {
	return (Value is String) && SubStr(Value, 1, StrLen(KL_VAULT_MARKER) + 1) == KL_VAULT_MARKER . ":"
}

; Whether a value has the four whole fields of an envelope; nothing is authenticated.
KL_Vault_IsWholeEnvelope(Value) {
	return (Value is String)
		&& RegExMatch(Value, "\Aergopti-enc-v2:[0-9a-fA-F]{16}:[0-9a-fA-F]{32}:[A-Za-z0-9+/]+=*:[0-9a-fA-F]{64}\z") > 0
}

; Seals the fields of one encrypted value into its envelope.
KL_Vault_Wrap(KeyId, IvHex, CipherB64, MacKey) {
	if !RegExMatch(KeyId, "\A[0-9a-fA-F]{16}\z") || !RegExMatch(IvHex, "\A[0-9a-fA-F]{32}\z")
		|| !RegExMatch(CipherB64, "\A[A-Za-z0-9+/]+=*\z")
		throw ValueError("KL_Vault_Wrap: invalid field")
	Body := KL_VAULT_MARKER . ":" . KeyId . ":" . IvHex . ":" . CipherB64
	return Body . ":" . KL_Vault_Hex(KL_Vault_Hmac(MacKey, _KL_Vault_Utf8(Body)))
}

; Opens an envelope's fields after checking its MAC.
; @param MacKeyFor {Func} KeyId -> MAC key Buffer, or "" when unknown.
; @param Reason {VarRef} "not-envelope", "malformed", "unknown-key" or "mac-mismatch".
; @return {Map|String} key_id, iv_hex, ciphertext_b64, or "".
KL_Vault_Unwrap(Value, MacKeyFor, &Reason := "") {
	Reason := ""
	if !KL_Vault_IsEnvelope(Value) {
		Reason := "not-envelope"
		return ""
	}
	if !RegExMatch(Value, "\Aergopti-enc-v2:([0-9a-fA-F]+):([0-9a-fA-F]+):([A-Za-z0-9+/]+=*):([0-9a-fA-F]+)\z", &M)
		|| StrLen(M[1]) != KL_VAULT_KEY_ID_HEX_LENGTH || StrLen(M[2]) != 32 || StrLen(M[4]) != 64 {
		Reason := "malformed"
		return ""
	}
	MacKey := MacKeyFor(M[1])
	if !(MacKey is Buffer) {
		Reason := "unknown-key"
		return ""
	}
	Body := KL_VAULT_MARKER . ":" . M[1] . ":" . M[2] . ":" . M[3]
	if !_KL_Vault_Same(KL_Vault_Hex(KL_Vault_Hmac(MacKey, _KL_Vault_Utf8(Body))), StrLower(M[4])) {
		Reason := "mac-mismatch"
		return ""
	}
	return Map("key_id", M[1], "iv_hex", M[2], "ciphertext_b64", M[3])
}





; ================================
; ================================
; ======= 4/ Recovery code =======
; ================================
; ================================

; Crockford base32 of a Buffer, most significant bit first, unpadded.
_KL_Vault_Base32(Bytes) {
	Out := "", Acc := 0, Bits := 0
	loop Bytes.Size {
		Acc := (Acc << 8) | NumGet(Bytes, A_Index - 1, "UChar"), Bits += 8
		while Bits >= 5 {
			Bits -= 5
			Out .= SubStr(KL_VAULT_ALPHABET, ((Acc >> Bits) & 31) + 1, 1)
		}
		Acc &= (1 << Bits) - 1
	}
	if Bits > 0
		Out .= SubStr(KL_VAULT_ALPHABET, ((Acc << (5 - Bits)) & 31) + 1, 1)
	return Out
}

; Exactly Length bytes back from Crockford base32, or "".
_KL_Vault_Unbase32(Text, Length) {
	Bytes := Buffer(Length, 0), Count := 0, Acc := 0, Bits := 0
	loop parse Text {
		Position := InStr(KL_VAULT_ALPHABET, A_LoopField, true)
		if !Position
			return ""
		Acc := (Acc << 5) | (Position - 1), Bits += 5
		if Bits >= 8 {
			Bits -= 8
			if Count >= Length
				return ""
			NumPut("UChar", (Acc >> Bits) & 255, Bytes, Count), Count += 1
			Acc &= (1 << Bits) - 1
		}
	}
	return (Count == Length && Acc == 0) ? Bytes : ""
}

; The check group of a recovery secret: 20 bits of its SHA-256.
_KL_Vault_CheckGroup(Secret) {
	Digest := CryptoSha256Digest(_KL_Vault_Concat(_KL_Vault_Utf8(KL_VAULT_RECOVERY_CHECK_CONTEXT), Secret))
	Head := Buffer(3, 0)
	loop 3
		NumPut("UChar", NumGet(Digest, A_Index - 1, "UChar"), Head, A_Index - 1)
	return SubStr(_KL_Vault_Base32(Head), 1, 4)
}

; Formats a 20-byte recovery secret as nine groups of four characters.
KL_Vault_RecoveryCode(Secret) {
	if Secret.Size != KL_VAULT_RECOVERY_BYTES
		throw ValueError("KL_Vault_RecoveryCode: a secret is 20 bytes")
	Text := _KL_Vault_Base32(Secret) . _KL_Vault_CheckGroup(Secret)
	Groups := ""
	loop StrLen(Text) // 4
		Groups .= (A_Index > 1 ? "-" : "") . SubStr(Text, A_Index * 4 - 3, 4)
	return Groups
}

; Reads a recovery code as typed back; forgives case, spaces, dashes, O, I, L.
; @param Reason {VarRef} "malformed" or "check-mismatch".
; @return {Buffer|String} The 20-byte secret, or "".
KL_Vault_ParseRecoveryCode(Code, &Reason := "") {
	Reason := "malformed"
	if !(Code is String)
		return ""
	Text := RegExReplace(StrUpper(Code), "[\s\-]")
	Text := StrReplace(StrReplace(StrReplace(Text, "O", "0"), "I", "1"), "L", "1")
	if StrLen(Text) != 36
		return ""
	Secret := _KL_Vault_Unbase32(SubStr(Text, 1, 32), KL_VAULT_RECOVERY_BYTES)
	if !(Secret is Buffer)
		return ""
	if !_KL_Vault_Same(_KL_Vault_CheckGroup(Secret), SubStr(Text, 33, 4)) {
		Reason := "check-mismatch"
		return ""
	}
	Reason := ""
	return Secret
}





; ==========================
; ==========================
; ======= 5/ Keyring =======
; ==========================
; ==========================

; Wraps the folder key under a wrapping key as one envelope of its hex text.
_KL_Vault_Seal(WrapKey, FolderKey) {
	return _KL_Vault_SealText(WrapKey, KL_Vault_Hex(FolderKey))
}

; Seals one short text under a 32-byte key.
_KL_Vault_SealText(WrapKey, Text) {
	Iv := CryptoRandomBytes(KL_VAULT_IV_BYTES)
	Plain := _KL_Vault_Utf8(Text)
	Cipher := CryptoAesCbc(WrapKey, Iv, Plain.Ptr, Plain.Size, true)
	if !(Cipher is Buffer)
		throw OSError(0, -1, "AES refused")
	Cipher.Size := Cipher.UsedSize
	return KL_Vault_Wrap(KL_Vault_KeyId(WrapKey), KL_Vault_Hex(Iv), CryptoBase64Encode(Cipher), KL_Vault_MacKey(WrapKey))
}

; Opens what _KL_Vault_SealText sealed; "" with a reason when it cannot.
_KL_Vault_OpenText(WrapKey, Envelope, &Reason) {
	WrapId := KL_Vault_KeyId(WrapKey), MacKey := KL_Vault_MacKey(WrapKey)
	Fields := KL_Vault_Unwrap(Envelope, (Id) => Id == WrapId ? MacKey : "", &Reason)
	if !(Fields is Map)
		return ""
	Cipher := CryptoBase64Decode(Fields["ciphertext_b64"])
	Plain := Cipher.Size ? CryptoAesCbc(WrapKey, KL_Vault_Unhex(Fields["iv_hex"]), Cipher.Ptr, Cipher.Size, false) : ""
	if !(Plain is Buffer) || !Plain.UsedSize {
		Reason := "decrypt-failed"
		return ""
	}
	return StrGet(Plain.Ptr, Plain.UsedSize, "UTF-8")
}

; Opens one wrapped copy of the folder key; "" with a reason when it cannot.
_KL_Vault_Open(WrapKey, Envelope, FolderId, &Reason) {
	Text := _KL_Vault_OpenText(WrapKey, Envelope, &Reason)
	if Text == ""
		return ""
	Key := StrLen(Text) == KL_VAULT_KEY_BYTES * 2 ? KL_Vault_Unhex(Text) : ""
	if !(Key is Buffer) {
		Reason := "decrypt-failed"
		return ""
	}
	if KL_Vault_KeyId(Key) != FolderId {
		Reason := "key-mismatch"
		return ""
	}
	return Key
}

; Parses a vault file into a Map, or "" with a reason. A cut line refuses the
; whole file: publishing it again would make the loss of a recovery code permanent.
KL_Vault_ParseFile(Text, &Reason := "") {
	Reason := "malformed"
	Lines := []
	for Line in StrSplit(StrReplace(Text, "`r`n", "`n"), "`n")
		if Line != ""
			Lines.Push(Line)
	if !Lines.Length
		return ""
	if Lines[1] !== KL_VAULT_FILE_HEADER {
		Reason := "unknown-format"
		return ""
	}
	VaultFile := _KL_Vault_NewFile("")
	loop Lines.Length - 1 {
		Line := Lines[A_Index + 1]
		if RegExMatch(Line, "\Afolder:([0-9a-fA-F]{16})\z", &M) && VaultFile["folder_id"] == ""
			VaultFile["folder_id"] := M[1]
		else if RegExMatch(Line, "\Arecovery:([0-9a-fA-F]{32}):(\d{1,9}):(.+)\z", &M) && KL_Vault_IsWholeEnvelope(M[3])
			&& !(VaultFile["recovery"] is Map)
			VaultFile["recovery"] := Map("salt", M[1], "iterations", Integer(M[2]), "envelope", M[3])
		else if RegExMatch(Line, "\Adevice:([0-9a-fA-F]{16}):(.+)\z", &M) && KL_Vault_IsWholeEnvelope(M[2])
			&& !VaultFile["devices"].Has(M[1])
			_KL_Vault_AddLine(VaultFile, "devices", "order", M[1], M[2])
		else if RegExMatch(Line, "\Aformer:([0-9a-fA-F]{16}):(.+)\z", &M) && KL_Vault_IsWholeEnvelope(M[2])
			&& !VaultFile["former"].Has(M[1])
			_KL_Vault_AddLine(VaultFile, "former", "former_order", M[1], M[2])
		else
			return ""
	}
	if VaultFile["folder_id"] == "" || !(VaultFile["recovery"] is Map) || VaultFile["recovery"]["iterations"] < 1
		|| VaultFile["recovery"]["iterations"] > KL_VAULT_MAX_RECOVERY_ITERATIONS
		return ""
	Reason := ""
	return VaultFile
}

; An empty parsed file of one folder key.
_KL_Vault_NewFile(FolderId) {
	return Map("folder_id", FolderId, "recovery", "", "devices", Map(), "order", [], "former", Map(), "former_order", [])
}

; Sets one keyed line of a parsed file and keeps the first-seen order.
_KL_Vault_AddLine(VaultFile, Kind, OrderKind, Id, Envelope) {
	if !VaultFile[Kind].Has(Id)
		VaultFile[OrderKind].Push(Id)
	VaultFile[Kind][Id] := Envelope
}

; Serializes a parsed vault file; device and former lines keep their first-seen order.
KL_Vault_SerializeFile(VaultFile) {
	Text := KL_VAULT_FILE_HEADER . "`nfolder:" . VaultFile["folder_id"] . "`nrecovery:" . VaultFile["recovery"]["salt"] . ":"
		. VaultFile["recovery"]["iterations"] . ":" . VaultFile["recovery"]["envelope"] . "`n"
	for Id in VaultFile["order"]
		Text .= "device:" . Id . ":" . VaultFile["devices"][Id] . "`n"
	for Id in VaultFile["former_order"]
		Text .= "former:" . Id . ":" . VaultFile["former"][Id] . "`n"
	return Text
}

; Points the keyring at its three files. Once per process.
; @param MetricsDir {String} The metrics folder (vault.key lives at its root).
; @param LocalDir {String} This device's own folder, never the synced one: the
;   DPAPI blob of its key and its copy of the vault file.
KL_Vault_Init(MetricsDir, LocalDir) {
	global KL_VAULT_FilePath, KL_VAULT_DeviceKeyPath, KL_VAULT_CopyPath, KL_VAULT_NotedPath
	if KL_VAULT_FilePath != ""
		throw Error("KL_Vault_Init: the metrics vault is already initialized")
	KL_VAULT_FilePath := RTrim(MetricsDir, "\/") . "\" . KL_VAULT_FILE_NAME
	KL_VAULT_DeviceKeyPath := RTrim(LocalDir, "\/") . "\" . KL_VAULT_DEVICE_FILE_NAME
	KL_VAULT_CopyPath := RTrim(LocalDir, "\/") . "\" . KL_VAULT_COPY_FILE_NAME
	KL_VAULT_NotedPath := RTrim(LocalDir, "\/") . "\" . KL_VAULT_NOTED_FILE_NAME
	LoggerInfo("Keystats", "Metrics vault: file {1}.", KL_VAULT_FilePath)
}

; Whether KL_Vault_Init named the vault's files in this process.
KL_Vault_IsInitialized() {
	return KL_VAULT_FilePath != ""
}

; Reads a small text file.
; @param Status {VarRef} "ok", "absent", or why an existing file cannot be read.
; @return {String} Its text; "" unless Status is "ok".
_KL_Vault_ReadText(Path, &Status) {
	try {
		if !FSStrictExists(Path) {
			Status := "absent"
			return ""
		}
		Text := FSReadStrict(Path)
		Status := "ok"
		return Text
	} catch as Err {
		Status := "unreadable: " . Err.Message
		return ""
	}
}

; This device's copy of the vault file: a Map, or "" with a Reason unless there is none.
_KL_Vault_OwnCopy(&Reason) {
	Reason := ""
	Text := _KL_Vault_ReadText(KL_VAULT_CopyPath, &Status)
	if Status == "absent"
		return ""
	if Status != "ok" {
		Reason := Status
		return ""
	}
	return KL_Vault_ParseFile(Text, &Reason)
}

; The vault file, or this device's copy when the file was lost or damaged. A file
; of a later format is neither: it stays locked and untouched.
; @param Lost {VarRef} True when the copy answered.
_KL_Vault_CurrentFile(&Reason, &Lost) {
	Lost := false
	Text := _KL_Vault_ReadText(KL_VAULT_FilePath, &Status)
	if Status != "ok" && Status != "absent" {
		Reason := Status
		return ""
	}
	if Status == "ok" {
		VaultFile := KL_Vault_ParseFile(Text, &Reason)
		if (VaultFile is Map) || Reason != "malformed"
			return VaultFile
	}
	Copy := _KL_Vault_OwnCopy(&CopyReason)
	if Copy is Map {
		Lost := true, Reason := ""
		return Copy
	}
	Reason := CopyReason != "" ? CopyReason : Status == "absent" ? "absent" : "malformed"
	return ""
}

; Replaces one of the keyring's files whole and flushed. The stage name is this
; process's own: a stage left by a crash must not refuse every later write.
_KL_Vault_Replace(Path, Text, &Detail) {
	static Sequence := 0
	Sequence += 1
	return FSWriteReplaceOwned(Path, Text, "." . A_ScriptHwnd . "-" . Sequence . ".tmp", &Detail)
}

; Keeps this device's copy equal to the vault file.
_KL_Vault_KeepCopy(Text) {
	Kept := _KL_Vault_ReadText(KL_VAULT_CopyPath, &Status)
	if Status == "ok" && Kept == Text
		return
	if !_KL_Vault_Replace(KL_VAULT_CopyPath, Text, &Detail)
		LoggerWarn("Keystats", "This device's copy of the vault file could not be written ({1}).", Detail)
}

; Publishes a vault file; it counts only once it reads back.
_KL_Vault_Publish(VaultFile, &Reason) {
	Text := KL_Vault_SerializeFile(VaultFile)
	if !_KL_Vault_Replace(KL_VAULT_FilePath, Text, &Detail) {
		LoggerWarn("Keystats", "The vault file could not be written ({1}).", Detail)
		Reason := "write-failed"
		return false
	}
	Written := _KL_Vault_ReadText(KL_VAULT_FilePath, &Status)
	if Status != "ok" || !(Written == Text) {
		Reason := "write-not-verified"
		return false
	}
	_KL_Vault_KeepCopy(Text)
	return true
}

; This device's wrapping key, created and stored when Create is true.
_KL_Vault_DeviceKey(Create, &Reason) {
	Reason := ""
	Stored := _KL_Vault_ReadText(KL_VAULT_DeviceKeyPath, &Status)
	if Status == "ok" {
		Key := CryptoDpapiUnprotect(CryptoBase64Decode(Trim(Stored, " `t`r`n")), KL_VAULT_DPAPI_ENTROPY)
		if !(Key is Buffer) || Key.Size != KL_VAULT_KEY_BYTES {
			Reason := "store-corrupt"
			return ""
		}
		return Key
	}
	if Status != "absent" {
		Reason := Status
		return ""
	}
	if !Create {
		Reason := "needs-recovery"
		return ""
	}
	Key := CryptoRandomBytes(KL_VAULT_KEY_BYTES)
	Blob := CryptoDpapiProtect(Key, KL_VAULT_DPAPI_ENTROPY)
	if !(Blob is Buffer) {
		Reason := "store-failed"
		return ""
	}
	if !_KL_Vault_Replace(KL_VAULT_DeviceKeyPath, CryptoBase64Encode(Blob), &Detail) {
		LoggerWarn("Keystats", "This device's vault key could not be stored ({1}).", Detail)
		Reason := "store-failed"
		return ""
	}
	return Key
}

; The key that seals former folder keys, so a folder key never seals a key directly.
_KL_Vault_FormerKey(Key) {
	return KL_Vault_Hmac(Key, _KL_Vault_Utf8(KL_VAULT_FORMER_CONTEXT))
}

_KL_Vault_Learn(Key) {
	KL_VAULT_Known[KL_Vault_KeyId(Key)] := Map("key", Key, "mac", KL_Vault_MacKey(Key))
}

; Takes the folder key and every former key its file carries.
_KL_Vault_Unlock(Key, VaultFile) {
	global KL_VAULT_State, KL_VAULT_LockedReason, KL_VAULT_FolderKey, KL_VAULT_FolderId, KL_VAULT_Known
	KL_VAULT_FolderKey := Key, KL_VAULT_FolderId := KL_Vault_KeyId(Key), KL_VAULT_Known := Map()
	_KL_Vault_Learn(Key)
	for Id in VaultFile["former_order"] {
		Former := _KL_Vault_Open(_KL_Vault_FormerKey(Key), VaultFile["former"][Id], Id, &Reason)
		if Former is Buffer
			_KL_Vault_Learn(Former)
		else
			LoggerWarn("Keystats", "The former folder key {1} could not be opened ({2}).", Id, Reason)
	}
	KL_VAULT_State := "unlocked", KL_VAULT_LockedReason := ""
}

_KL_Vault_Lock(Reason) {
	global KL_VAULT_State, KL_VAULT_LockedReason, KL_VAULT_FolderKey, KL_VAULT_FolderId, KL_VAULT_Known
	KL_VAULT_FolderKey := "", KL_VAULT_FolderId := "", KL_VAULT_Known := Map()
	KL_VAULT_State := Reason == "absent" ? "absent" : "locked", KL_VAULT_LockedReason := Reason == "absent" ? "" : Reason
	return KL_VAULT_State
}

; A new recovery wrapping of the folder key: [Map, code].
_KL_Vault_NewRecovery(Key) {
	Secret := CryptoRandomBytes(KL_VAULT_RECOVERY_BYTES), Salt := CryptoRandomBytes(KL_VAULT_SALT_BYTES)
	WrapKey := KL_Vault_Pbkdf2(Secret, Salt, KL_VAULT_RECOVERY_ITERATIONS)
	return [Map("salt", KL_Vault_Hex(Salt), "iterations", KL_VAULT_RECOVERY_ITERATIONS,
		"envelope", _KL_Vault_Seal(WrapKey, Key)), KL_Vault_RecoveryCode(Secret)]
}

; Opens this device's line of a parsed file.
_KL_Vault_OpenLine(VaultFile, Wrapping, &Reason) {
	Id := KL_Vault_KeyId(Wrapping)
	if !VaultFile["devices"].Has(Id) {
		Reason := "needs-recovery"
		return ""
	}
	return _KL_Vault_Open(Wrapping, VaultFile["devices"][Id], VaultFile["folder_id"], &Reason)
}

; The folder key another vault's file holds for this device, then its former ones.
; @return {Array|String} [id, key] pairs, or "" with a reason.
_KL_Vault_KeysOf(VaultFile, Wrapping, &Reason) {
	Key := _KL_Vault_OpenLine(VaultFile, Wrapping, &Reason)
	if !(Key is Buffer)
		return ""
	Keys := [[VaultFile["folder_id"], Key]]
	for Id in VaultFile["former_order"] {
		Former := _KL_Vault_Open(_KL_Vault_FormerKey(Key), VaultFile["former"][Id], Id, &Reason)
		if !(Former is Buffer)
			return ""
		Keys.Push([Id, Former])
	}
	return Keys
}

; Adds the former keys of this device's copy that a synced file lacks: the lines
; of the same vault as they are, and the key of another vault this device created
; or used before, sealed under the current one.
; @param Changed {VarRef} Whether a line was added.
; @return {Boolean} False with a Reason when the other vault could not be carried over.
_KL_Vault_KeepFormer(VaultFile, Key, Copy, Wrapping, &Changed, &Reason) {
	Changed := false, Reason := ""
	if !(Copy is Map)
		return true
	Carried := []
	if Copy["folder_id"] == VaultFile["folder_id"] {
		for Id in Copy["former_order"]
			Carried.Push([Id, Copy["former"][Id]])
	} else {
		Keys := _KL_Vault_KeysOf(Copy, Wrapping, &Reason)
		if !(Keys is Array)
			return false
		for Entry in Keys
			Carried.Push([Entry[1], _KL_Vault_Seal(_KL_Vault_FormerKey(Key), Entry[2])])
	}
	for Entry in Carried {
		if Entry[1] == VaultFile["folder_id"] || VaultFile["former"].Has(Entry[1])
			continue
		_KL_Vault_AddLine(VaultFile, "former", "former_order", Entry[1], Entry[2])
		Changed := true
	}
	return true
}

; Reads the vault file, opens it with this device's key when it can and heals what
; a sync lost from this device's copy.
; @param ReadOnly {Boolean} True in the process that builds a dashboard: it opens
;   the vault to read rows and writes no file, the driver being their one owner.
; @return {String} "absent", "locked" or "unlocked" (KL_VAULT_LockedReason says why).
KL_Vault_Load(ReadOnly := false) {
	if KL_VAULT_FilePath == ""
		throw Error("KL_Vault_Load: call KL_Vault_Init first")
	VaultFile := _KL_Vault_CurrentFile(&Reason, &Healed)
	if !(VaultFile is Map)
		return _KL_Vault_Lock(Reason)
	Wrapping := _KL_Vault_DeviceKey(false, &Reason)
	if !(Wrapping is Buffer)
		return _KL_Vault_Lock(Reason)
	Copy := _KL_Vault_OwnCopy(&CopyReason)
	if CopyReason != ""
		LoggerWarn("Keystats", "This device's copy of the vault file is unusable ({1}).", CopyReason)
	Key := _KL_Vault_OpenLine(VaultFile, Wrapping, &Reason)
	if !(Key is Buffer) && (Copy is Map) && Copy["folder_id"] == VaultFile["folder_id"] {
		Key := _KL_Vault_OpenLine(Copy, Wrapping, &CopyReason)
		if Key is Buffer {
			Id := KL_Vault_KeyId(Wrapping)
			_KL_Vault_AddLine(VaultFile, "devices", "order", Id, Copy["devices"][Id])
			Healed := true
		}
	}
	if !(Key is Buffer) {
		_KL_Vault_Lock(Reason)
		; Another vault took this one's place in the synced folder: the rows this
		; device sealed before stay readable here until the code is entered.
		if Copy is Map
			for Entry in _KL_Vault_KeysOf(Copy, Wrapping, &CopyReason) || []
				_KL_Vault_Learn(Entry[2])
		return KL_VAULT_State
	}
	Kept := _KL_Vault_KeepFormer(VaultFile, Key, Copy, Wrapping, &Changed, &Reason)
	if !Kept
		LoggerWarn("Keystats", "The former vault of this device could not be carried over ({1}).", Reason)
	_KL_Vault_Unlock(Key, VaultFile)
	if ReadOnly
		return KL_VAULT_State
	if Healed || Changed {
		if _KL_Vault_Publish(VaultFile, &Reason)
			LoggerWarn("Keystats", "The vault file had lost entries of this device; they were restored from its copy.")
		else
			LoggerWarn("Keystats", "The vault file could not be healed ({1}).", Reason)
	} else if Kept {
		; A copy whose key could not be carried over is the last trace of that
		; key: it is never overwritten.
		_KL_Vault_KeepCopy(KL_Vault_SerializeFile(VaultFile))
	}
	LoggerSuccess("Keystats", "Metrics vault unlocked.")
	return KL_VAULT_State
}

; Creates a vault and returns the recovery code to show once, or "" with a reason.
KL_Vault_Create(&Reason := "") {
	_KL_Vault_ReadText(KL_VAULT_FilePath, &Status)
	if Status != "absent" {
		Reason := Status == "ok" ? "exists" : Status
		return ""
	}
	Copy := _KL_Vault_OwnCopy(&Reason)
	if (Copy is Map) || Reason != "" {
		Reason := Reason != "" ? Reason : "exists"
		return ""
	}
	Key := CryptoRandomBytes(KL_VAULT_KEY_BYTES)
	Recovery := _KL_Vault_NewRecovery(Key)
	VaultFile := _KL_Vault_NewFile(KL_Vault_KeyId(Key))
	VaultFile["recovery"] := Recovery[1]
	Wrapping := _KL_Vault_DeviceKey(true, &Reason)
	if !(Wrapping is Buffer)
		return ""
	_KL_Vault_AddLine(VaultFile, "devices", "order", KL_Vault_KeyId(Wrapping), _KL_Vault_Seal(Wrapping, Key))
	if !_KL_Vault_Publish(VaultFile, &Reason)
		return ""
	_KL_Vault_Unlock(Key, VaultFile)
	LoggerSuccess("Keystats", "Metrics vault created.")
	return Recovery[2]
}

; The folder key of a parsed file, opened with a recovery code, or "" with a reason.
_KL_Vault_Recover(VaultFile, Code, &Reason) {
	Secret := KL_Vault_ParseRecoveryCode(Code, &Reason)
	if !(Secret is Buffer)
		return ""
	WrapKey := KL_Vault_Pbkdf2(Secret, KL_Vault_Unhex(VaultFile["recovery"]["salt"]), VaultFile["recovery"]["iterations"])
	Key := _KL_Vault_Open(WrapKey, VaultFile["recovery"]["envelope"], VaultFile["folder_id"], &Reason)
	if !(Key is Buffer) && Reason == "unknown-key"
		Reason := "wrong-code"
	return Key
}

; Opens the vault with a recovery code and adds this device's copy.
; @param Reason {VarRef} Why not: "malformed", "check-mismatch", "wrong-code", …
KL_Vault_UnlockWithRecovery(Code, &Reason := "") {
	VaultFile := _KL_Vault_CurrentFile(&Reason, &Lost)
	if !(VaultFile is Map)
		return false
	Key := _KL_Vault_Recover(VaultFile, Code, &Reason)
	if !(Key is Buffer)
		return false
	Wrapping := _KL_Vault_DeviceKey(true, &Reason)
	if !(Wrapping is Buffer)
		return false
	Copy := _KL_Vault_OwnCopy(&Reason)
	; A copy that cannot be read may still hold another vault's key; a damaged
	; one holds nothing any more.
	if Reason != "" && Reason != "malformed"
		return false
	; Without this device's key the copy opens nothing any more: its other vault,
	; if any, was already lost with that key.
	Id := KL_Vault_KeyId(Wrapping)
	if (Copy is Map) && !Copy["devices"].Has(Id)
		Copy := ""
	if !_KL_Vault_KeepFormer(VaultFile, Key, Copy, Wrapping, &Changed, &Reason)
		return false
	_KL_Vault_AddLine(VaultFile, "devices", "order", Id, _KL_Vault_Seal(Wrapping, Key))
	if !_KL_Vault_Publish(VaultFile, &Reason)
		return false
	_KL_Vault_Unlock(Key, VaultFile)
	LoggerSuccess("Keystats", "Metrics vault opened with the recovery code.")
	return true
}

; Replaces the recovery wrapping and returns the new code; the old one stops working.
KL_Vault_RenewRecovery(&Reason := "") {
	if KL_VAULT_State != "unlocked" {
		Reason := "locked"
		return ""
	}
	VaultFile := _KL_Vault_CurrentFile(&Reason, &Lost)
	if !(VaultFile is Map)
		return ""
	if VaultFile["folder_id"] != KL_VAULT_FolderId {
		Reason := "key-mismatch"
		return ""
	}
	Recovery := _KL_Vault_NewRecovery(KL_VAULT_FolderKey)
	VaultFile["recovery"] := Recovery[1]
	if !_KL_Vault_Publish(VaultFile, &Reason)
		return ""
	LoggerSuccess("Keystats", "Metrics vault: a new recovery code replaces the previous one.")
	return Recovery[2]
}

; The part of the vault file that travels with a transfer: everything but the
; device lines, which open nothing on another computer. "" with a reason.
KL_Vault_TransferText(&Reason := "") {
	if KL_VAULT_State != "unlocked" {
		Reason := "locked"
		return ""
	}
	VaultFile := _KL_Vault_CurrentFile(&Reason, &Lost)
	if !(VaultFile is Map)
		return ""
	if VaultFile["folder_id"] != KL_VAULT_FolderId {
		Reason := "key-mismatch"
		return ""
	}
	VaultFile["devices"] := Map(), VaultFile["order"] := []
	return KL_Vault_SerializeFile(VaultFile)
}

; Seals one short text under the folder key, or "" with a reason.
KL_Vault_SealText(Text, &Reason := "") {
	if KL_VAULT_State != "unlocked" {
		Reason := "locked"
		return ""
	}
	return _KL_Vault_SealText(KL_VAULT_FolderKey, Text)
}

; Opens the vault part of a transfer with its recovery code. Nothing changes on
; this device until KL_Vault_Adopt.
; @param Key {Buffer|String} The folder key instead of the code, when the file was
;   opened another way (a backup's password).
; @return {Map|String} file and key, or "" with a reason.
KL_Vault_OpenTransfer(Text, Code, &Reason := "", Key := "") {
	VaultFile := KL_Vault_ParseFile(Text, &Reason)
	if !(VaultFile is Map) {
		; "malformed" is kept for a mistyped code
		if Reason == "malformed"
			Reason := "damaged"
		return ""
	}
	if Key is Buffer {
		if KL_Vault_KeyId(Key) != VaultFile["folder_id"] {
			Reason := "damaged"
			return ""
		}
	} else Key := _KL_Vault_Recover(VaultFile, Code, &Reason)
	return (Key is Buffer) ? Map("file", VaultFile, "key", Key) : ""
}

; What KL_Vault_SealText sealed on the computer of an opened transfer, or "".
KL_Vault_OpenTransferText(Transfer, Envelope, &Reason := "") {
	return _KL_Vault_OpenText(Transfer["key"], Envelope, &Reason)
}

; Makes the transferred rows readable here: the transferred vault becomes this
; device's when it has none, otherwise its key joins this vault as a former key.
; @return {Boolean} False with a reason.
KL_Vault_Adopt(Transfer, &Reason := "") {
	Reason := ""
	if KL_VAULT_State == "locked" {
		Reason := "locked"
		return false
	}
	Wrapping := _KL_Vault_DeviceKey(true, &Reason)
	if !(Wrapping is Buffer)
		return false
	VaultFile := Transfer["file"], Key := Transfer["key"], Id := KL_Vault_KeyId(Wrapping)
	_KL_Vault_AddLine(VaultFile, "devices", "order", Id, _KL_Vault_Seal(Wrapping, Key))
	if KL_VAULT_State == "unlocked" {
		Own := _KL_Vault_CurrentFile(&Reason, &Lost)
		if !(Own is Map)
			return false
		if Own["folder_id"] != KL_VAULT_FolderId {
			Reason := "key-mismatch"
			return false
		}
		if !_KL_Vault_KeepFormer(Own, KL_VAULT_FolderKey, VaultFile, Wrapping, &Changed, &Reason)
			return false
		if !Changed
			return true
		VaultFile := Own, Key := KL_VAULT_FolderKey
	}
	if !_KL_Vault_Publish(VaultFile, &Reason)
		return false
	_KL_Vault_Unlock(Key, VaultFile)
	return true
}

; The MAC key of a folder key this device opened, else "".
KL_Vault_MacKeyFor(Id) {
	return KL_VAULT_Known.Has(Id) ? KL_VAULT_Known[Id]["mac"] : ""
}

; The AES key of a folder key this device opened, else "".
KL_Vault_KeyFor(Id) {
	return KL_VAULT_Known.Has(Id) ? KL_VAULT_Known[Id]["key"] : ""
}

; The ids of every folder key this device opened, as one comparable text: a row
; that could not be read is worth another look only when this changes.
KL_Vault_KnownIds() {
	Ids := ""
	; A Map enumerates its string keys in order
	for Id in KL_VAULT_Known
		Ids .= (Ids == "" ? "" : ",") . Id
	return Ids
}

; Forgets the keyring and its files (test seam: KL_Vault_Init is once per process).
KL_Vault_ResetForTest() {
	global KL_VAULT_FilePath, KL_VAULT_DeviceKeyPath, KL_VAULT_CopyPath, KL_VAULT_NotedPath, KL_VAULT_State
	_KL_Vault_Lock("absent")
	KL_VAULT_State := ""
	KL_VAULT_FilePath := "", KL_VAULT_DeviceKeyPath := "", KL_VAULT_CopyPath := "", KL_VAULT_NotedPath := ""
}

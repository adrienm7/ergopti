; metrics/engine/privacy/vault.ahk

; ==============================================================================
; MODULE: Metrics Vault (Windows)
; DESCRIPTION:
; The Windows mirror of the shared vault codec and keyring
; (_shared/metrics/engine/privacy/vault_codec.lua and vault_keyring.lua): the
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
;    _shared/tests/corpus/keystats/vault_vectors.json on these functions.
; 2. The device key never leaves DPAPI unprotected on disk and never enters
;    the synced folder: a copied folder opens only with the recovery code.
; 3. Fail closed: a vault file that exists but does not open here leaves the
;    keyring locked, and KL_Enc_Encrypt then refuses to store typed text.
; 4. No DllCall here: CNG and DPAPI stay in core/crypto/crypto.ahk and file
;    access in core/fs/adapters, per the OS-purity ratchet.
; ==============================================================================





; ============================
; ============================
; ======= 1/ Constants =======
; ============================
; ============================

global KL_VAULT_MARKER := "ergopti-enc-v2"
global KL_VAULT_MAC_CONTEXT := "ergopti-vault-mac-v1"
global KL_VAULT_KEY_ID_CONTEXT := "ergopti-vault-key-id-v1"
global KL_VAULT_RECOVERY_CHECK_CONTEXT := "ergopti-recovery-check-v1"
global KL_VAULT_KEY_ID_HEX_LENGTH := 16
global KL_VAULT_KEY_BYTES := 32
global KL_VAULT_RECOVERY_BYTES := 20
global KL_VAULT_ALPHABET := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

global KL_VAULT_FILE_HEADER := "ergopti-vault-v1"
global KL_VAULT_FILE_NAME := "vault.key"
global KL_VAULT_DEVICE_FILE_NAME := "vault_device.key"
global KL_VAULT_DPAPI_ENTROPY := "ergopti-metrics-vault-device"
global KL_VAULT_RECOVERY_ITERATIONS := 2048
global KL_VAULT_SALT_BYTES := 16

; Keyring state: "" before KL_Vault_Load, then "absent", "locked" or "unlocked".
global KL_VAULT_State := ""
global KL_VAULT_LockedReason := ""
global KL_VAULT_FolderKey := ""
global KL_VAULT_FolderId := ""
global KL_VAULT_MacKeyBuf := ""
global KL_VAULT_FilePath := ""
global KL_VAULT_DeviceKeyPath := ""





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
	Iv := CryptoRandomBytes(16)
	Plain := _KL_Vault_Utf8(KL_Vault_Hex(FolderKey))
	Cipher := CryptoAesCbc(WrapKey, Iv, Plain.Ptr, Plain.Size, true)
	if !(Cipher is Buffer)
		throw OSError(0, -1, "AES refused")
	Cipher.Size := Cipher.UsedSize
	return KL_Vault_Wrap(KL_Vault_KeyId(WrapKey), KL_Vault_Hex(Iv), CryptoBase64Encode(Cipher), KL_Vault_MacKey(WrapKey))
}

; Opens one wrapped copy of the folder key; "" with a reason when it cannot.
_KL_Vault_Open(WrapKey, Envelope, FolderId, &Reason) {
	WrapId := KL_Vault_KeyId(WrapKey), MacKey := KL_Vault_MacKey(WrapKey)
	Fields := KL_Vault_Unwrap(Envelope, (Id) => Id == WrapId ? MacKey : "", &Reason)
	if !(Fields is Map)
		return ""
	Cipher := CryptoBase64Decode(Fields["ciphertext_b64"])
	Plain := Cipher.Size ? CryptoAesCbc(WrapKey, KL_Vault_Unhex(Fields["iv_hex"]), Cipher.Ptr, Cipher.Size, false) : ""
	Key := (Plain is Buffer && Plain.UsedSize == KL_VAULT_KEY_BYTES * 2)
		? KL_Vault_Unhex(StrGet(Plain.Ptr, Plain.UsedSize, "UTF-8")) : ""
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

; Parses a vault file into a Map, or "" with a reason.
KL_Vault_ParseFile(Text, &Reason := "") {
	Lines := []
	for Line in StrSplit(StrReplace(Text, "`r`n", "`n"), "`n")
		if Line != ""
			Lines.Push(Line)
	if !Lines.Length || Lines[1] !== KL_VAULT_FILE_HEADER {
		Reason := "unknown-format"
		return ""
	}
	File := Map("folder_id", "", "recovery", "", "devices", Map(), "order", [])
	loop Lines.Length - 1 {
		Line := Lines[A_Index + 1]
		if RegExMatch(Line, "\Afolder:([0-9a-fA-F]{16})\z", &M) && File["folder_id"] == ""
			File["folder_id"] := M[1]
		else if RegExMatch(Line, "\Arecovery:([0-9a-fA-F]{32}):(\d+):(.+)\z", &M) && KL_Vault_IsEnvelope(M[3])
			&& !(File["recovery"] is Map)
			File["recovery"] := Map("salt", M[1], "iterations", Integer(M[2]), "envelope", M[3])
		else if RegExMatch(Line, "\Adevice:([0-9a-fA-F]{16}):(.+)\z", &M) && KL_Vault_IsEnvelope(M[2])
			&& !File["devices"].Has(M[1]) {
			File["devices"][M[1]] := M[2]
			File["order"].Push(M[1])
		} else {
			Reason := "malformed"
			return ""
		}
	}
	if File["folder_id"] == "" || !(File["recovery"] is Map) || File["recovery"]["iterations"] < 1 {
		Reason := "malformed"
		return ""
	}
	Reason := ""
	return File
}

; Serializes a parsed vault file; device lines keep their first-seen order.
KL_Vault_SerializeFile(File) {
	Text := KL_VAULT_FILE_HEADER . "`nfolder:" . File["folder_id"] . "`nrecovery:" . File["recovery"]["salt"] . ":"
		. File["recovery"]["iterations"] . ":" . File["recovery"]["envelope"] . "`n"
	for Id in File["order"]
		Text .= "device:" . Id . ":" . File["devices"][Id] . "`n"
	return Text
}

; Points the keyring at its two files. Once per process.
; @param MetricsDir {String} The metrics folder (vault.key lives at its root).
; @param DeviceKeyPath {String} The DPAPI blob of this device's key, outside the synced folder.
KL_Vault_Init(MetricsDir, DeviceKeyPath) {
	global KL_VAULT_FilePath, KL_VAULT_DeviceKeyPath
	if KL_VAULT_FilePath != ""
		throw Error("KL_Vault_Init: the metrics vault is already initialized")
	KL_VAULT_FilePath := RTrim(MetricsDir, "\/") . "\" . KL_VAULT_FILE_NAME
	KL_VAULT_DeviceKeyPath := DeviceKeyPath
	LoggerInfo("Keystats", "Metrics vault: file {1}.", KL_VAULT_FilePath)
}

_KL_Vault_ReadFile() {
	return FSExists(KL_VAULT_FilePath) ? FSReadStrict(KL_VAULT_FilePath) : ""
}

; This device's wrapping key, created and stored when Create is true.
_KL_Vault_DeviceKey(Create, &Reason) {
	Reason := ""
	if FSExists(KL_VAULT_DeviceKeyPath) {
		Key := CryptoDpapiUnprotect(CryptoBase64Decode(Trim(FSReadStrict(KL_VAULT_DeviceKeyPath))), KL_VAULT_DPAPI_ENTROPY)
		if !(Key is Buffer) || Key.Size != KL_VAULT_KEY_BYTES {
			Reason := "store-corrupt"
			return ""
		}
		return Key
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
	FSWriteDurable(KL_VAULT_DeviceKeyPath, CryptoBase64Encode(Blob))
	return Key
}

_KL_Vault_Unlock(Key) {
	global KL_VAULT_State, KL_VAULT_LockedReason, KL_VAULT_FolderKey, KL_VAULT_FolderId, KL_VAULT_MacKeyBuf
	KL_VAULT_FolderKey := Key, KL_VAULT_FolderId := KL_Vault_KeyId(Key), KL_VAULT_MacKeyBuf := KL_Vault_MacKey(Key)
	KL_VAULT_State := "unlocked", KL_VAULT_LockedReason := ""
}

_KL_Vault_Lock(Reason) {
	global KL_VAULT_State, KL_VAULT_LockedReason, KL_VAULT_FolderKey, KL_VAULT_FolderId, KL_VAULT_MacKeyBuf
	KL_VAULT_FolderKey := "", KL_VAULT_FolderId := "", KL_VAULT_MacKeyBuf := ""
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

; Adds or replaces this device's wrapped copy in a parsed file.
_KL_Vault_AddDevice(File, Key, &Reason) {
	Wrapping := _KL_Vault_DeviceKey(true, &Reason)
	if !(Wrapping is Buffer)
		return false
	Id := KL_Vault_KeyId(Wrapping)
	if !File["devices"].Has(Id)
		File["order"].Push(Id)
	File["devices"][Id] := _KL_Vault_Seal(Wrapping, Key)
	return true
}

; Reads the vault file and opens it with this device's key when it can.
; @return {String} "absent", "locked" or "unlocked" (KL_VAULT_LockedReason says why).
KL_Vault_Load() {
	if KL_VAULT_FilePath == ""
		throw Error("KL_Vault_Load: call KL_Vault_Init first")
	Text := _KL_Vault_ReadFile()
	if Text == ""
		return _KL_Vault_Lock("absent")
	File := KL_Vault_ParseFile(Text, &Reason)
	if !(File is Map)
		return _KL_Vault_Lock(Reason)
	Wrapping := _KL_Vault_DeviceKey(false, &Reason)
	if !(Wrapping is Buffer)
		return _KL_Vault_Lock(Reason)
	Id := KL_Vault_KeyId(Wrapping)
	if !File["devices"].Has(Id)
		return _KL_Vault_Lock("needs-recovery")
	Key := _KL_Vault_Open(Wrapping, File["devices"][Id], File["folder_id"], &Reason)
	if !(Key is Buffer)
		return _KL_Vault_Lock(Reason)
	_KL_Vault_Unlock(Key)
	LoggerSuccess("Keystats", "Metrics vault unlocked.")
	return KL_VAULT_State
}

; Creates a vault and returns the recovery code to show once, or "" with a reason.
KL_Vault_Create(&Reason := "") {
	if _KL_Vault_ReadFile() != "" {
		Reason := "exists"
		return ""
	}
	Key := CryptoRandomBytes(KL_VAULT_KEY_BYTES)
	Recovery := _KL_Vault_NewRecovery(Key)
	File := Map("folder_id", KL_Vault_KeyId(Key), "recovery", Recovery[1], "devices", Map(), "order", [])
	if !_KL_Vault_AddDevice(File, Key, &Reason)
		return ""
	FSWriteDurable(KL_VAULT_FilePath, KL_Vault_SerializeFile(File))
	_KL_Vault_Unlock(Key)
	LoggerSuccess("Keystats", "Metrics vault created.")
	return Recovery[2]
}

; Opens the vault with a recovery code and adds this device's copy.
; @param Reason {VarRef} Why not: "malformed", "check-mismatch", "wrong-code", …
KL_Vault_UnlockWithRecovery(Code, &Reason := "") {
	File := KL_Vault_ParseFile(_KL_Vault_ReadFile(), &Reason)
	if !(File is Map)
		return false
	Secret := KL_Vault_ParseRecoveryCode(Code, &Reason)
	if !(Secret is Buffer)
		return false
	WrapKey := KL_Vault_Pbkdf2(Secret, KL_Vault_Unhex(File["recovery"]["salt"]), File["recovery"]["iterations"])
	Key := _KL_Vault_Open(WrapKey, File["recovery"]["envelope"], File["folder_id"], &Reason)
	if !(Key is Buffer) {
		Reason := Reason == "unknown-key" ? "wrong-code" : Reason
		return false
	}
	if !_KL_Vault_AddDevice(File, Key, &Reason)
		return false
	FSWriteDurable(KL_VAULT_FilePath, KL_Vault_SerializeFile(File))
	_KL_Vault_Unlock(Key)
	LoggerSuccess("Keystats", "Metrics vault opened with the recovery code.")
	return true
}

; Replaces the recovery wrapping and returns the new code; the old one stops working.
KL_Vault_RenewRecovery(&Reason := "") {
	if KL_VAULT_State != "unlocked" {
		Reason := "locked"
		return ""
	}
	File := KL_Vault_ParseFile(_KL_Vault_ReadFile(), &Reason)
	if !(File is Map)
		return ""
	if File["folder_id"] != KL_VAULT_FolderId {
		Reason := "key-mismatch"
		return ""
	}
	Recovery := _KL_Vault_NewRecovery(KL_VAULT_FolderKey)
	File["recovery"] := Recovery[1]
	FSWriteDurable(KL_VAULT_FilePath, KL_Vault_SerializeFile(File))
	LoggerSuccess("Keystats", "Metrics vault: a new recovery code replaces the previous one.")
	return Recovery[2]
}

; The MAC key of a key id while unlocked, else "".
KL_Vault_MacKeyFor(Id) {
	return (KL_VAULT_State == "unlocked" && Id = KL_VAULT_FolderId) ? KL_VAULT_MacKeyBuf : ""
}

; Forgets the keyring and its files (test seam: KL_Vault_Init is once per process).
KL_Vault_ResetForTest() {
	global KL_VAULT_FilePath, KL_VAULT_DeviceKeyPath, KL_VAULT_State
	_KL_Vault_Lock("absent")
	KL_VAULT_State := ""
	KL_VAULT_FilePath := "", KL_VAULT_DeviceKeyPath := ""
}

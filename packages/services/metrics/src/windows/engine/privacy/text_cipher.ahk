; metrics/engine/privacy/text_cipher.ahk

; ==============================================================================
; MODULE: Typed-Text Cipher (AutoHotkey)
; DESCRIPTION:
; Windows counterpart of linux/metrics/engine/privacy/text_cipher.lua and
; macos/metrics/engine/privacy/text_cipher.lua. Encrypts the columns that hold
; literal text under the folder key of the open metrics vault (vault.ahk). The key
; derived once from this machine's GUID only reads the rows a former version
; wrote with it.
;
; WHY CNG RATHER THAN A SUBPROCESS:
; The other two drivers shell out to openssl. Windows has no openssl by default,
; so the AES and PBKDF2 primitives come from bcrypt.dll — wrapped in
; core/crypto/crypto.ahk, since the OS-purity ratchet keeps every DllCall inside
; adapters/. That spawns no process at all, which makes this the fastest of the
; three — and it produces the SAME bytes: PBKDF2 with a 32-byte output is exactly
; the first block openssl derives, so the same machine id yields the same key,
; and AES-256-CBC with PKCS7 padding is what `openssl enc -aes-256-cbc` writes.
; The stored envelope is therefore identical in format across the three drivers,
; which the parity gate pins.
;
; PERFORMANCE:
; The key derivation runs 600 000 PBKDF2 iterations, so it is done ONCE and the
; 32-byte key is cached for the session. Every per-value call reuses it and costs
; only the AES itself — no derivation, no process.
;
; WHAT IS NEVER REFUSED:
; Without an open vault a value is stored in clear, never dropped: the statistics
; come first, and the posture pass seals the row once the vault opens.
; ==============================================================================

; ==============================================================================
; ==============================================================================
; ======= 1/ Constants =========================================================
; ==============================================================================
; ==============================================================================

; Envelope format. MUST match common/metrics/engine/privacy/text_crypto.lua; the parity
; gate {tools.test}/test-text-crypto-envelope-parity.cjs fails if they drift.
global KL_ENC_MARKER      := "ergopti-enc-v1"
global KL_ENC_SEPARATOR   := ":"

; PBKDF2 parameters. The salt is the ASCII of "ergopti-metrics1" (16 bytes); a
; fixed salt because a stored one could be lost, which is the whole point.
global KL_ENC_KDF_ITERATIONS := 600000
global KL_ENC_KDF_SALT_HEX   := "6572676f7074692d6d65747269637331"

; AES-256 sizes, in bytes.
global KL_ENC_KEY_BYTES := 32
global KL_ENC_IV_BYTES  := 16




; ==============================================================================
; ==============================================================================
; ======= 2/ State =============================================================
; ==============================================================================
; ==============================================================================

; Cached 32-byte key as a Buffer, and a flag so a failed derivation is not
; retried (600 000 iterations) on every flush.
global KL_ENC_KeyBuffer := ""
global KL_ENC_DerivationFailed := false

; Test seam: forces the machine id. A separate "active" flag is required so the
; empty string can be forced too — otherwise "" would be indistinguishable from
; "no override" and fall back to the registry.
global KL_ENC_MachineIdOverride := ""
global KL_ENC_MachineIdOverrideActive := false




; ==============================================================================
; ==============================================================================
; ======= 3/ Byte / Hex Helpers ================================================
; ==============================================================================
; ==============================================================================

; Converts a hex string to a Buffer of its bytes.
_KL_Enc_HexToBuffer(hex) {
		n := StrLen(hex) // 2
		buf := Buffer(n, 0)
		loop n {
				byte := ("0x" . SubStr(hex, (A_Index - 1) * 2 + 1, 2)) + 0
				NumPut("UChar", byte, buf, A_Index - 1)
		}
		return buf
}

; UTF-8 bytes of a string, WITHOUT the terminating NUL, as a Buffer whose
; .UsedSize is the byte length.
_KL_Enc_Utf8Buffer(text) {
		n := StrPut(text, "UTF-8") - 1
		buf := Buffer(n < 1 ? 1 : n, 0)
		if (n > 0)
				StrPut(text, buf, n, "UTF-8")
		buf.UsedSize := n
		return buf
}




; ==============================================================================
; ==============================================================================
; ======= 4/ Key Derivation ====================================================
; ==============================================================================
; ==============================================================================

; Reads this machine's GUID. Stable across reboots and OS upgrades.
_KL_Enc_MachineId() {
		if (KL_ENC_MachineIdOverrideActive)
				return KL_ENC_MachineIdOverride
		try {
				return RegRead("HKLM\SOFTWARE\Microsoft\Cryptography", "MachineGuid")
		} catch {
				return ""
		}
}

; Derives the 32-byte key with PBKDF2-HMAC-SHA256, ONCE, and caches it.
; @return Buffer|"" The key, or "" when it cannot be derived.
_KL_Enc_EnsureKey() {
		global KL_ENC_KeyBuffer, KL_ENC_DerivationFailed
		if (KL_ENC_KeyBuffer != "")
				return KL_ENC_KeyBuffer
		if (KL_ENC_DerivationFailed)
				return ""

		machineId := _KL_Enc_MachineId()
		if (machineId = "") {
				KL_ENC_DerivationFailed := true
				LoggerError("Keystats", "At-rest encryption: no MachineGuid available - former rows stay sealed.")
				return ""
		}

		pass := _KL_Enc_Utf8Buffer(machineId)
		salt := _KL_Enc_HexToBuffer(KL_ENC_KDF_SALT_HEX)
		key  := CryptoPbkdf2Sha256(pass.Ptr, pass.UsedSize, salt.Ptr, salt.Size,
				KL_ENC_KDF_ITERATIONS, KL_ENC_KEY_BYTES)
		if (key = "") {
				KL_ENC_DerivationFailed := true
				LoggerError("Keystats", "At-rest key derivation failed - former rows stay sealed.")
				return ""
		}

		KL_ENC_KeyBuffer := key
		return key
}




; ==============================================================================
; ==============================================================================
; ======= 5/ Envelope ==========================================================
; ==============================================================================
; ==============================================================================

; True when a stored value is a version 1 envelope, under the machine's own key.
KL_Enc_IsVersion1(value) {
		if (Type(value) != "String")
				return false
		return RegExMatch(value, "\A" . KL_ENC_MARKER . KL_ENC_SEPARATOR . "[0-9a-fA-F]{" . KL_ENC_IV_BYTES * 2 . "}"
				. KL_ENC_SEPARATOR) > 0
}

; True when a stored value is an envelope of either version.
KL_Enc_IsEncrypted(value) {
		return KL_Enc_IsVersion1(value) || KL_Vault_IsEnvelope(value)
}





; ==============================================================================
; ==============================================================================
; ======= 6/ Public API ========================================================
; ==============================================================================
; ==============================================================================

; Whether what is written now is sealed: the metrics vault is open.
KL_Enc_IsEnabled() {
		return KL_VAULT_State == "unlocked"
}

; Whether what is written now is sealed, by the vault or under the former key for
; whoever may never be written in clear (MetricsFilters.never_clear).
KL_Enc_IsSealing() {
		return KL_Enc_IsEnabled() || MetricsFilters.never_clear
}

; Whether the rows a former version wrote can be opened on this machine.
KL_Enc_LegacyAvailable() {
		return _KL_Enc_EnsureKey() != ""
}

; Encrypts one raw value for storage. Typed text may begin with the marker or
; copy a whole envelope, so a content prefix proves nothing about provenance:
; every nonempty raw value is sealed. Skipping an already stored envelope is the
; migration's job, the one caller that reads stored values.
; @return String The envelope, or the untouched value when nothing can seal it: a
;   row is recorded in clear rather than lost.
; @throws {Error} When it cannot be sealed and may not be written in clear: the
;   journal keeps its rows for the next attempt.
KL_Enc_Encrypt(plaintext) {
		if (!KL_Enc_IsSealing() || Type(plaintext) != "String" || StrLen(plaintext) = 0)
				return plaintext
		if KL_Enc_IsEnabled() {
				try return _KL_Enc_EncryptV2(plaintext)
				catch as err
						LoggerError("Keystats", "The vault could not seal a text ({1}).", err.Message)
		}
		return MetricsFilters.never_clear ? _KL_Enc_EncryptV1(plaintext) : plaintext
}

; Decrypts one stored value. A value that is not an envelope is returned
; unchanged, so databases written before the feature still read.
; @param quiet {Boolean} True for a reader of many rows, which counts the values
;   it cannot open instead of logging a line per row.
KL_Enc_Decrypt(value, quiet := false) {
		if (KL_Vault_IsEnvelope(value))
				return _KL_Enc_DecryptV2(value, quiet)
		if (!KL_Enc_IsVersion1(value))
				return value

		rest   := SubStr(value, StrLen(KL_ENC_MARKER) + StrLen(KL_ENC_SEPARATOR) + 1)
		ivHex  := SubStr(rest, 1, KL_ENC_IV_BYTES * 2)
		b64    := SubStr(rest, StrLen(ivHex) + StrLen(KL_ENC_SEPARATOR) + 1)

		key := _KL_Enc_EnsureKey()
		if (key = "") {
				if !quiet
						LoggerWarn("Keystats", "Encrypted row cannot be read: no key on this machine.")
				return ""
		}

		ivBuf  := _KL_Enc_HexToBuffer(ivHex)
		cipher := CryptoBase64Decode(b64)
		if (cipher.Size = 0)
				return ""
		plain := CryptoAesCbc(key, ivBuf, cipher.Ptr, cipher.Size, false)
		if (plain = "")
				return ""
		; Negative length decodes the exact byte image, including embedded NUL.
		return StrGet(plain.Ptr, -plain.UsedSize, "UTF-8")
}

; Test seam: forces the machine id and clears the cached key. Pass "" to force
; the "no machine id" failure path.
KL_Enc_SetMachineIdOverride(id) {
		global KL_ENC_MachineIdOverride, KL_ENC_MachineIdOverrideActive
		global KL_ENC_KeyBuffer, KL_ENC_DerivationFailed
		KL_ENC_MachineIdOverride := id
		KL_ENC_MachineIdOverrideActive := true
		KL_ENC_KeyBuffer := ""
		KL_ENC_DerivationFailed := false
}

; Seals one value as a version 2 envelope under the vault's folder key.
; @throws {Error} When it cannot be sealed.
_KL_Enc_EncryptV2(plaintext) {
		encoded := _KL_Enc_Aes(KL_VAULT_FolderKey, plaintext, &ivHex)
		return KL_Vault_Wrap(KL_VAULT_FolderId, ivHex, encoded, KL_Vault_MacKeyFor(KL_VAULT_FolderId))
}

; Seals one value as a version 1 envelope, under the former key.
_KL_Enc_EncryptV1(plaintext) {
		key := _KL_Enc_EnsureKey()
		if (key = "")
				throw Error("A text could not be sealed, and may not be written in clear.")
		encoded := _KL_Enc_Aes(key, plaintext, &ivHex)
		return KL_ENC_MARKER . KL_ENC_SEPARATOR . ivHex . KL_ENC_SEPARATOR . encoded
}

; Encrypts one text under a random IV: the former hash of the row id repeats when a
; row is written again with another text (vault_keyring.lua, RATIONALE 7).
; @return String The ciphertext in Base64; ivHex receives the IV.
_KL_Enc_Aes(key, plaintext, &ivHex) {
		iv := CryptoRandomBytes(KL_ENC_IV_BYTES)
		data := _KL_Enc_Utf8Buffer(plaintext)
		cipher := CryptoAesCbc(key, iv, data.Ptr, data.UsedSize, true)
		if !(cipher is Buffer)
				throw OSError(0, -1, "AES refused")
		cipher.Size := cipher.UsedSize
		ivHex := KL_Vault_Hex(iv)
		return CryptoBase64Encode(cipher)
}

; Opens one version 2 envelope; "" when its MAC fails or its key is not here.
_KL_Enc_DecryptV2(value, quiet := false) {
		fields := KL_Vault_Unwrap(value, KL_Vault_MacKeyFor, &reason)
		if !(fields is Map) {
				if quiet
						return ""
				if (reason == "mac-mismatch" || reason == "malformed")
						LoggerError("Keystats", "A vault value failed its integrity check ({1}) - refused.", reason)
				else
						LoggerWarn("Keystats", "A vault value cannot be read here: its key is not unlocked on this device.")
				return ""
		}
		cipher := CryptoBase64Decode(fields["ciphertext_b64"])
		if (cipher.Size = 0)
				return ""
		plain := CryptoAesCbc(KL_Vault_KeyFor(fields["key_id"]), _KL_Enc_HexToBuffer(fields["iv_hex"]), cipher.Ptr,
				cipher.Size, false)
		if (plain = "")
				return ""
		return StrGet(plain.Ptr, -plain.UsedSize, "UTF-8")
}

; core/crypto/crypto.ahk

; ==============================================================================
; MODULE: Crypto Adapter (AutoHotkey)
; DESCRIPTION:
; AHK v2 implementation of the Crypto port contract defined in
; apps/ergoptia/src/_shared/core/ports/Crypto.spec.js. Provides a single canonical
; SHA-256 function backed by Windows CNG (bcrypt.dll) so domain modules can
; produce privacy hashes without coupling to AHK-specific plumbing.
;
; NAMING CONVENTION:
; Port method → AHK function name
;   sha256(data) → CryptoSha256(Data)
;
; RETURN:
; CryptoSha256() returns a 64-character lowercase hex string. If CNG is
; unavailable it logs an ERROR and returns the port's explicit failure sentinel
; "". It never substitutes a weaker algorithm for a cryptographic digest.
;
; FAIL-SAFE:
; The provider boundary converts failures to "" without throwing, and the CNG
; implementation releases both native handles on every exit path.
;
; HISTORY:
; This adapter previously used ADODB.Stream + the .NET COM class SHA256Managed
; and could never once succeed — ADODB only allows a Type switch while Position
; is 0, so `Position := 3` before `Type := 1` threw 0x800A0C93 on every call and
; every "hash" in the product was really the 8-char DJB2 fallback.
; ==============================================================================

#Requires Autohotkey v2.0+

; DllCall loads a library that is not in the process, then unloads it as soon as
; the call returns. One digest makes seven bcrypt calls and one Base64 text two
; Crypt32 calls, and the boot hashes some thirty texts: kept loaded, both are read
; once per process.
#DllLoad "bcrypt.dll"
#DllLoad "Crypt32.dll"

; CNG algorithm identifier and the two property names used to size the hash
; object and its digest. Named because a typo in any of them must fail through
; the port's empty-string sentinel rather than silently changing algorithms.
global CRYPTO_BCRYPT_SHA256_ALG        := "SHA256"
global CRYPTO_BCRYPT_PROP_OBJECT_LENGTH := "ObjectLength"
global CRYPTO_BCRYPT_PROP_DIGEST_LENGTH := "HashDigestLength"




; =========================================
; =========================================
; ======= 1/ Crypto port implementation ===
; =========================================
; =========================================

; Computes the SHA-256 digest of a UTF-8 string and returns a 64-character
; lowercase hexadecimal string.
;
; Implementation notes:
;   - Uses Windows CNG (bcrypt.dll), a core OS component since Vista. The
;     previous implementation went through ADODB.Stream + the .NET COM class
;     System.Security.Cryptography.SHA256Managed and could NEVER succeed: ADODB
;     only permits a Type switch while Position is 0, so setting Position := 3
;     before Type := 1 raised 0x800A0C93 ("operation is not allowed in this
;     context") on every single call. Every digest silently came from the DJB2
;     fallback below — an 8-character, collision-prone hash standing in for a
;     privacy-preserving one. SHA256Managed is also absent unless .NET 3.5 COM
;     registration is enabled, so fixing only the ADODB order would still have
;     degraded on a default Windows install. CNG removes both dependencies.
;   - The input is hashed as UTF-8 WITHOUT a terminating NUL, which is what makes
;     the output match the canonical digest of the same string everywhere else.
CryptoSha256(Data) {
	return _CryptoSha256WithProvider(Data, _CryptoSha256Cng)
}

; Windows-only binary hashing for exact executable identity. The shared text
; port remains UTF-8; raw bytes must never pass through a string conversion.
CryptoSha256Bytes(Data) {
	if !(Data is Buffer)
		throw TypeError("Binary SHA-256 requires a Buffer")
	return _CryptoSha256WithProvider(Data, _CryptoSha256Cng)
}

_CryptoSha256WithProvider(Data, ProviderFn) {
	try return ProviderFn.Call(Data)
	catch as Err {
		LoggerError("Crypto", "CryptoSha256: CNG SHA-256 unavailable ({1}).",
			Err.Message)
		return ""
	}
}

_CryptoSha256Cng(Data) {
		hAlg := 0, hHash := 0
		try {
				if (DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &hAlg,
						"Str", CRYPTO_BCRYPT_SHA256_ALG, "Ptr", 0, "UInt", 0, "UInt") != 0)
						throw Error("BCryptOpenAlgorithmProvider(SHA256) failed")

				Discarded := 0, ObjectLength := 0, DigestLength := 0
				ObjectStatus := DllCall("bcrypt\BCryptGetProperty", "Ptr", hAlg,
						"Str", CRYPTO_BCRYPT_PROP_OBJECT_LENGTH, "UInt*", &ObjectLength,
						"UInt", 4, "UInt*", &Discarded, "UInt", 0, "UInt")
				DigestStatus := DllCall("bcrypt\BCryptGetProperty", "Ptr", hAlg,
						"Str", CRYPTO_BCRYPT_PROP_DIGEST_LENGTH, "UInt*", &DigestLength,
						"UInt", 4, "UInt*", &Discarded, "UInt", 0, "UInt")
				if ObjectStatus != 0 || DigestStatus != 0
						throw Error("BCryptGetProperty failed")
				if !ObjectLength || DigestLength != 32
						throw Error("BCryptGetProperty returned invalid SHA-256 buffer sizes")

				HashObject := Buffer(ObjectLength, 0)
				Digest     := Buffer(DigestLength, 0)
				if (DllCall("bcrypt\BCryptCreateHash", "Ptr", hAlg, "Ptr*", &hHash, "Ptr", HashObject,
						"UInt", ObjectLength, "Ptr", 0, "UInt", 0, "UInt", 0, "UInt") != 0)
						throw Error("BCryptCreateHash failed")

				; StrPut counts the terminating NUL; hashing it would change every digest.
				if (Data is Buffer) {
						ByteCount := Data.Size
						Utf8 := Data
				} else {
						ByteCount := StrPut(Data, "UTF-8") - 1
						Utf8 := Buffer(ByteCount < 1 ? 1 : ByteCount, 0)
						if (ByteCount > 0)
								StrPut(Data, Utf8, ByteCount, "UTF-8")
				}
				HashStatus := DllCall("bcrypt\BCryptHashData", "Ptr", hHash,
						"Ptr", Utf8, "UInt", ByteCount, "UInt", 0, "UInt")
				if HashStatus != 0
						throw Error("BCryptHashData failed")
				FinishStatus := DllCall("bcrypt\BCryptFinishHash", "Ptr", hHash,
						"Ptr", Digest, "UInt", DigestLength, "UInt", 0, "UInt")
				if FinishStatus != 0
						throw Error("BCryptFinishHash failed")

				out := ""
				loop DigestLength
						out .= Format("{:02x}", NumGet(Digest, A_Index - 1, "UChar"))
				return out
		} finally {
				; Both handles are OS resources; leaking one per hash would bleed the
				; process. Ordered child-then-parent, and each guarded because the throw
				; may have happened before either existed.
				if hHash
						DllCall("bcrypt\BCryptDestroyHash", "Ptr", hHash)
				if hAlg
						DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", hAlg, "UInt", 0)
		}
}






; ==========================================
; ==========================================
; ======= 2/ AES + PBKDF2 primitives =======
; ==========================================
; ==========================================

; These back the keystats's at-rest encryption. They live here, in the crypto
; adapter, because the OS-purity ratchet requires every DllCall to sit inside
; adapters/ — and CNG is exactly the kind of OS primitive an adapter exists to
; wrap. The envelope format and the orchestration live in
; metrics/engine/privacy/text_cipher.ahk, which calls these and holds no
; DllCall of its own.

; BCRYPT_ALG_HANDLE_HMAC_FLAG — the SHA-256 provider must be opened with this to
; drive PBKDF2.
global CRYPTO_BCRYPT_HMAC_FLAG := 0x8

; BCRYPT_BLOCK_PADDING — PKCS7, matching `openssl enc -aes-256-cbc`.
global CRYPTO_BCRYPT_BLOCK_PADDING := 0x1

; Derives bytes with PBKDF2-HMAC-SHA256. With dkLen = 32 the output is exactly
; the first block openssl derives, so the same password yields the same AES-256
; key across the three drivers.
; @param passPtr   Ptr    Password bytes (UTF-8, no NUL).
; @param passLen   UInt   Password length in bytes.
; @param saltPtr   Ptr    Salt bytes.
; @param saltLen   UInt   Salt length in bytes.
; @param iterations Integer Iteration count.
; @param dkLen     UInt   Desired key length in bytes.
; @return Buffer|"" The derived bytes, or "" on failure.
CryptoPbkdf2Sha256(passPtr, passLen, saltPtr, saltLen, iterations, dkLen) {
		hAlg := 0
		try {
				if (DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &hAlg,
						"Str", "SHA256", "Ptr", 0, "UInt", CRYPTO_BCRYPT_HMAC_FLAG, "UInt") != 0)
						throw Error("BCryptOpenAlgorithmProvider(SHA256, HMAC) failed")
				out := Buffer(dkLen, 0)
				status := DllCall("bcrypt\BCryptDeriveKeyPBKDF2", "Ptr", hAlg,
						"Ptr", passPtr, "UInt", passLen,
						"Ptr", saltPtr, "UInt", saltLen,
						"Int64", iterations,
						"Ptr", out.Ptr, "UInt", dkLen, "UInt", 0)
				if (status != 0)
						throw Error("BCryptDeriveKeyPBKDF2 failed (" . status . ")")
				return out
		} catch as Err {
				LoggerError("Crypto", "CryptoPbkdf2Sha256 failed: {1}", Err.Message)
				return ""
		} finally {
				if (hAlg)
						DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", hAlg, "UInt", 0)
		}
}

; Runs AES-256-CBC, with PKCS7 padding unless Padding is false.
; @param keyBuf  Buffer 32 bytes.
; @param ivBuf   Buffer 16 bytes (not modified: a private copy is used).
; @param dataPtr Ptr    Input bytes.
; @param dataLen UInt   Input length.
; @param encrypt Bool   True to encrypt, false to decrypt.
; @param padding Bool   False for a slice of a longer message: whole blocks only.
; @return Buffer|"" Output bytes with a .UsedSize field, or "" on failure.
CryptoAesCbc(keyBuf, ivBuf, dataPtr, dataLen, encrypt, padding := true) {
		hAlg := 0, hKey := 0
		try {
				if (DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &hAlg,
						"Str", "AES", "Ptr", 0, "UInt", 0, "UInt") != 0)
						throw Error("BCryptOpenAlgorithmProvider(AES) failed")

				mode := "ChainingModeCBC"
				modeBuf := Buffer((StrLen(mode) + 1) * 2, 0)
				StrPut(mode, modeBuf, "UTF-16")
				if (DllCall("bcrypt\BCryptSetProperty", "Ptr", hAlg, "Str", "ChainingMode",
						"Ptr", modeBuf.Ptr, "UInt", modeBuf.Size, "UInt", 0, "UInt") != 0)
						throw Error("BCryptSetProperty(CBC) failed")

				objLen := 0, discarded := 0
				DllCall("bcrypt\BCryptGetProperty", "Ptr", hAlg, "Str", "ObjectLength",
						"UInt*", &objLen, "UInt", 4, "UInt*", &discarded, "UInt", 0)
				keyObj := Buffer(objLen, 0)

				if (DllCall("bcrypt\BCryptGenerateSymmetricKey", "Ptr", hAlg, "Ptr*", &hKey,
						"Ptr", keyObj.Ptr, "UInt", objLen, "Ptr", keyBuf.Ptr, "UInt", keyBuf.Size,
						"UInt", 0, "UInt") != 0)
						throw Error("BCryptGenerateSymmetricKey failed")

				fn := encrypt ? "BCryptEncrypt" : "BCryptDecrypt"
				paddingFlag := padding ? CRYPTO_BCRYPT_BLOCK_PADDING : 0
				; An empty plaintext still seals one padding block, but CNG refuses a
				; NULL input address even for zero bytes; an empty Buffer has none.
				if (dataLen == 0) {
						emptyInput := Buffer(1, 0)
						dataPtr := emptyInput.Ptr
				}

				; BCrypt updates the IV in place for chaining, so a fresh copy is passed —
				; and re-copied before the second call, since the sizing call touches it.
				ivWork := Buffer(ivBuf.Size, 0)
				DllCall("RtlMoveMemory", "Ptr", ivWork.Ptr, "Ptr", ivBuf.Ptr, "UPtr", ivBuf.Size)

				outLen := 0
				if (DllCall("bcrypt\" . fn, "Ptr", hKey, "Ptr", dataPtr, "UInt", dataLen,
						"Ptr", 0, "Ptr", ivWork.Ptr, "UInt", ivBuf.Size,
						"Ptr", 0, "UInt", 0, "UInt*", &outLen, "UInt", paddingFlag, "UInt") != 0)
						throw Error(fn . " sizing failed")

				out := Buffer(outLen, 0)
				DllCall("RtlMoveMemory", "Ptr", ivWork.Ptr, "Ptr", ivBuf.Ptr, "UPtr", ivBuf.Size)
				result := 0
				if (DllCall("bcrypt\" . fn, "Ptr", hKey, "Ptr", dataPtr, "UInt", dataLen,
						"Ptr", 0, "Ptr", ivWork.Ptr, "UInt", ivBuf.Size,
						"Ptr", out.Ptr, "UInt", outLen, "UInt*", &result, "UInt", paddingFlag, "UInt") != 0)
						throw Error(fn . " failed")

				out.UsedSize := result
				return out
		} catch as Err {
				LoggerError("Crypto", "CryptoAesCbc failed: {1}", Err.Message)
				return ""
		} finally {
				if (hKey)
						DllCall("bcrypt\BCryptDestroyKey", "Ptr", hKey, "UInt", 0)
				if (hAlg)
						DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", hAlg, "UInt", 0)
		}
}

; Draws an integer in [Low, High] from the system's cryptographic generator
; (BCryptGenRandom), for the texts nobody may guess. A draw past the largest
; multiple of the range is thrown away, so every value has the same chance.
; @param Low Integer
; @param High Integer
; @return Integer, or "" when Windows gives no random bytes: there is no weaker fallback.
CryptoRandomInteger(Low, High) {
	static ByteCount := 6, Range := 1 << 48
	if (High < Low)
		throw ValueError("CryptoRandomInteger needs a range that is not empty")
	Span := High - Low + 1
	; A wider range leaves no draw to keep: the loop below would never end. The width
	; of the widest ones wraps to zero or below.
	if (Span < 1 || Span > Range)
		throw ValueError("CryptoRandomInteger needs a range no wider than its random bits")
	Limit := Range - Mod(Range, Span)
	Bytes := Buffer(8, 0)
	Loop {
		; 2 is BCRYPT_USE_SYSTEM_PREFERRED_RNG.
		if DllCall("bcrypt\BCryptGenRandom", "Ptr", 0, "Ptr", Bytes, "UInt", ByteCount, "UInt", 2, "UInt") != 0
			return ""
		Value := NumGet(Bytes, 0, "Int64")
		if (Value < Limit)
			return Low + Mod(Value, Span)
	}
}

; Base64-encodes a Buffer, single line (no CR/LF), matching openssl -base64 -A.
; @param buf Buffer
; @return String
CryptoBase64Encode(buf) {
		flags := 0x40000001   ; CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF
		required := 0
		DllCall("Crypt32\CryptBinaryToStringW", "Ptr", buf.Ptr, "UInt", buf.Size,
				"UInt", flags, "Ptr", 0, "UInt*", &required)
		if (required <= 0)
				return ""
		out := Buffer(required * 2, 0)
		DllCall("Crypt32\CryptBinaryToStringW", "Ptr", buf.Ptr, "UInt", buf.Size,
				"UInt", flags, "Ptr", out.Ptr, "UInt*", &required)
		return StrGet(out.Ptr, required, "UTF-16")
}

; Encodes a string as UTF-8 without a terminating NUL, then Base64-encodes the
; exact bytes. Keeping both conversions here prevents transport code from
; reaching around the crypto adapter for WideCharToMultiByte.
CryptoBase64EncodeUtf8(Text) {
		if !(Text is String)
				throw TypeError("CryptoBase64EncodeUtf8 requires a String")
		ByteCount := StrPut(Text, "UTF-8") - 1
		if (ByteCount <= 0)
				return ""
		Utf8 := Buffer(ByteCount, 0)
		StrPut(Text, Utf8, ByteCount, "UTF-8")
		return CryptoBase64Encode(Utf8)
}

; Base64-decodes to a Buffer.
; Windows stops at the first character that is no Base64 and answers the bytes before
; it: a damaged secret then came back cut, as if it were whole. The text is checked first;
; line breaks are allowed, as a PEM body has them.
; @param b64 String
; @return Buffer (size 0 on failure).
CryptoBase64Decode(b64) {
	if !RegExMatch(b64, "^[A-Za-z0-9+/\s]*(?:=\s*){0,2}$")
		return Buffer(0, 0)
		flags := 0x1   ; CRYPT_STRING_BASE64
		required := 0
		DllCall("Crypt32\CryptStringToBinaryW", "WStr", b64, "UInt", StrLen(b64),
				"UInt", flags, "Ptr", 0, "UInt*", &required, "Ptr", 0, "Ptr", 0)
		if (required <= 0)
				return Buffer(0, 0)
		out := Buffer(required, 0)
		ok := DllCall("Crypt32\CryptStringToBinaryW", "WStr", b64, "UInt", StrLen(b64),
				"UInt", flags, "Ptr", out.Ptr, "UInt*", &required, "Ptr", 0, "Ptr", 0)
		return ok ? out : Buffer(0, 0)
}


; Verifies an ECDSA P-256 / SHA-256 signature with CNG. The caller owns the
; policy and the key encoding; the OS handles, the BCRYPT_ECCKEY_BLOB layout and
; their release stay at this boundary.
; @param {Buffer} Spki - DER SubjectPublicKeyInfo holding the uncompressed point.
; @param {Integer} PointOffset - Offset of the X coordinate inside Spki.
; @param {Integer} ComponentBytes - Size of X, Y and of each signature half.
; @param {String} Message - Text signed, hashed as UTF-8 without a NUL.
; @param {Buffer} Signature - IEEE P1363 r||s signature.
; @return {String} "" when it verifies, otherwise "bad_key", "no_native" or "mismatch".
CryptoEcdsaP256Verify(Spki, PointOffset, ComponentBytes, Message, Signature) {
	; BCRYPT_ECCKEY_BLOB: magic 'ECS1', the component size, then X and Y
	Blob := Buffer(8 + 2 * ComponentBytes)
	NumPut("UInt", 0x31534345, Blob, 0)
	NumPut("UInt", ComponentBytes, Blob, 4)
	DllCall("RtlMoveMemory", "Ptr", Blob.Ptr + 8, "Ptr", Spki.Ptr + PointOffset,
		"UPtr", 2 * ComponentBytes)
	KeyAlg := 0, HashAlg := 0, Key := 0
	Reason := "no_native"
	try {
		if DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &KeyAlg, "WStr", "ECDSA_P256", "Ptr", 0, "UInt", 0, "UInt")
			throw Error("no ECDSA provider")
		if DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &HashAlg, "WStr", CRYPTO_BCRYPT_SHA256_ALG, "Ptr", 0, "UInt", 0, "UInt")
			throw Error("no SHA-256 provider")
		Reason := "bad_key"
		if DllCall("bcrypt\BCryptImportKeyPair", "Ptr", KeyAlg, "Ptr", 0, "WStr", "ECCPUBLICBLOB", "Ptr*", &Key,
			"Ptr", Blob, "UInt", Blob.Size, "UInt", 0, "UInt")
			throw Error("key refused")
		Data := Buffer(StrPut(Message, "UTF-8") - 1)
		StrPut(Message, Data, Data.Size, "UTF-8")
		Hash := Buffer(32)
		Reason := "no_native"
		if DllCall("bcrypt\BCryptHash", "Ptr", HashAlg, "Ptr", 0, "UInt", 0, "Ptr", Data, "UInt", Data.Size,
			"Ptr", Hash, "UInt", Hash.Size, "UInt")
			throw Error("hash refused")
		Status := DllCall("bcrypt\BCryptVerifySignature", "Ptr", Key, "Ptr", 0, "Ptr", Hash, "UInt", Hash.Size,
			"Ptr", Signature, "UInt", Signature.Size, "UInt", 0, "UInt")
		Reason := (Status == 0) ? "" : "mismatch"
	} catch as Err {
		; Reason keeps the stage that refused; the caller turns it into a closed refusal.
		LoggerError("Crypto", "CryptoEcdsaP256Verify refused ({1}): {2}", Reason, Err.Message)
	}
	if Key
		DllCall("bcrypt\BCryptDestroyKey", "Ptr", Key, "UInt")
	if KeyAlg
		DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", KeyAlg, "UInt", 0, "UInt")
	if HashAlg
		DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", HashAlg, "UInt", 0, "UInt")
	return Reason
}


; The SHA-256 digest of some bytes, through CNG's one-shot hash.
; @param {Buffer} Data The bytes.
; @return {Buffer} 32 bytes; throws when CNG refuses.
CryptoSha256Digest(Data) {
	HashAlg := 0
	try {
		if DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &HashAlg, "WStr", CRYPTO_BCRYPT_SHA256_ALG, "Ptr", 0, "UInt", 0, "UInt")
			throw Error("no SHA-256 provider")
		Digest := Buffer(32)
		if DllCall("bcrypt\BCryptHash", "Ptr", HashAlg, "Ptr", 0, "UInt", 0, "Ptr", Data.Ptr, "UInt", Data.Size,
				"Ptr", Digest, "UInt", Digest.Size, "UInt")
			throw Error("hash refused")
		return Digest
	} finally {
		if HashAlg
			DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", HashAlg, "UInt", 0, "UInt")
	}
}

; The SHA-256 digest of a file's bytes from one position to its end, in slices:
; a statistics transfer can be larger than what a Buffer should hold.
; @param {String} Path The file.
; @param {Integer} Start Position of the first byte.
; @param {Integer} SliceBytes Bytes read at a time.
; @return {Buffer} 32 bytes; throws when the file or CNG refuses.
CryptoSha256File(Path, Start, SliceBytes) {
	HashAlg := 0, Hash := 0, Handle := FileOpen(Path, "r")
	if !IsObject(Handle)
		throw OSError(A_LastError, -1, "cannot open '" . Path . "'")
	try {
		if DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &HashAlg, "Str", CRYPTO_BCRYPT_SHA256_ALG,
				"Ptr", 0, "UInt", 0, "UInt") != 0
			|| DllCall("bcrypt\BCryptCreateHash", "Ptr", HashAlg, "Ptr*", &Hash, "Ptr", 0, "UInt", 0, "Ptr", 0,
				"UInt", 0, "UInt", 0, "UInt") != 0
			throw Error("hash refused")
		Slice := Buffer(SliceBytes)
		Handle.Pos := Start
		while Count := Handle.RawRead(Slice, SliceBytes)
			if DllCall("bcrypt\BCryptHashData", "Ptr", Hash, "Ptr", Slice, "UInt", Count, "UInt", 0, "UInt") != 0
				throw Error("hash refused")
		Digest := Buffer(32, 0)
		if DllCall("bcrypt\BCryptFinishHash", "Ptr", Hash, "Ptr", Digest, "UInt", Digest.Size, "UInt", 0, "UInt") != 0
			throw Error("hash refused")
		return Digest
	} finally {
		Handle.Close()
		if Hash
			DllCall("bcrypt\BCryptDestroyHash", "Ptr", Hash, "UInt")
		if HashAlg
			DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", HashAlg, "UInt", 0, "UInt")
	}
}

; The HMAC-SHA256 of some bytes, through CNG's one-shot keyed hash.
; @param {Buffer} Key The secret key (any length; CNG hashes one above 64 bytes).
; @param {Integer} DataPtr The bytes' address.
; @param {Integer} DataLen The byte count.
; @return {Buffer} 32 bytes; throws when CNG refuses.
CryptoHmacSha256(Key, DataPtr, DataLen) {
	HashAlg := 0
	try {
		if DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &HashAlg, "WStr", CRYPTO_BCRYPT_SHA256_ALG, "Ptr", 0,
				"UInt", CRYPTO_BCRYPT_HMAC_FLAG, "UInt")
			throw OSError(0, -1, "no HMAC-SHA256 provider")
		; CNG refuses a NULL input address even for zero bytes
		if DataLen == 0 {
			Empty := Buffer(1, 0)
			DataPtr := Empty.Ptr
		}
		; An empty key (a vector of the metrics vault's corpus) is, by RFC 2104's
		; zero padding, the same HMAC as a block of zero bytes, which CNG accepts
		if Key.Size == 0
			Key := Buffer(64, 0)
		Digest := Buffer(32)
		if DllCall("bcrypt\BCryptHash", "Ptr", HashAlg, "Ptr", Key, "UInt", Key.Size, "Ptr", DataPtr, "UInt", DataLen,
				"Ptr", Digest, "UInt", Digest.Size, "UInt")
			throw OSError(0, -1, "HMAC-SHA256 refused")
		return Digest
	} finally {
		if HashAlg
			DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", HashAlg, "UInt", 0, "UInt")
	}
}

; What CryptoRsaPkcs1SignSha256 answers instead of a signature.
global CRYPTO_RSA_NO_PROVIDER := "no_provider"
global CRYPTO_RSA_KEY_REFUSED := "key_refused"
; BCRYPT_RSAFULLPRIVATE_BLOB and BCRYPT_PAD_PKCS1
global CRYPTO_RSA_FULL_PRIVATE_BLOB := "RSAFULLPRIVATEBLOB"
global CRYPTO_RSA_PAD_PKCS1 := 2

; Signs a SHA-256 digest with RSASSA-PKCS1-v1_5 and opens the signature again. The
; caller owns the key blob and wipes it; this boundary owns the OS handles.
; @param {Buffer} Blob BCRYPT_RSAKEY_BLOB of a full private key.
; @param {Buffer} Digest The SHA-256 digest.
; @param {Integer} SignatureBytes The size of the modulus.
; @return {Buffer|String} The signature, else a CRYPTO_RSA_* refusal.
CryptoRsaPkcs1SignSha256(Blob, Digest, SignatureBytes) {
	KeyAlg := 0, Key := 0
	try {
		if DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &KeyAlg, "WStr", "RSA", "Ptr", 0, "UInt", 0, "UInt")
			return CRYPTO_RSA_NO_PROVIDER
		if DllCall("bcrypt\BCryptImportKeyPair", "Ptr", KeyAlg, "Ptr", 0, "WStr", CRYPTO_RSA_FULL_PRIVATE_BLOB,
				"Ptr*", &Key, "Ptr", Blob, "UInt", Blob.Size, "UInt", 0, "UInt")
			return CRYPTO_RSA_KEY_REFUSED
		; BCRYPT_PKCS1_PADDING_INFO names the digest the padding wraps
		AlgName := Buffer(StrPut(CRYPTO_BCRYPT_SHA256_ALG, "UTF-16"), 0)
		StrPut(CRYPTO_BCRYPT_SHA256_ALG, AlgName, "UTF-16")
		Padding := Buffer(A_PtrSize, 0)
		NumPut("Ptr", AlgName.Ptr, Padding, 0)
		Signature := Buffer(SignatureBytes, 0)
		Written := 0
		if DllCall("bcrypt\BCryptSignHash", "Ptr", Key, "Ptr", Padding, "Ptr", Digest, "UInt", Digest.Size,
				"Ptr", Signature, "UInt", Signature.Size, "UInt*", &Written, "UInt", CRYPTO_RSA_PAD_PKCS1, "UInt")
				|| Written != Signature.Size
				|| DllCall("bcrypt\BCryptVerifySignature", "Ptr", Key, "Ptr", Padding, "Ptr", Digest, "UInt", Digest.Size,
					"Ptr", Signature, "UInt", Signature.Size, "UInt", CRYPTO_RSA_PAD_PKCS1, "UInt")
			return CRYPTO_RSA_KEY_REFUSED
		return Signature
	} finally {
		if Key
			DllCall("bcrypt\BCryptDestroyKey", "Ptr", Key, "UInt")
		if KeyAlg
			DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", KeyAlg, "UInt", 0, "UInt")
	}
}

; Bytes from the system's preferred random generator (BCRYPT_USE_SYSTEM_PREFERRED_RNG).
; @param {Integer} Count The byte count, at least 1.
; @return {Buffer} Count random bytes; throws when CNG refuses.
CryptoRandomBytes(Count) {
	if !(Count is Integer) || Count < 1
		throw ValueError("CryptoRandomBytes needs a positive byte count")
	Bytes := Buffer(Count, 0)
	if DllCall("bcrypt\BCryptGenRandom", "Ptr", 0, "Ptr", Bytes, "UInt", Count, "UInt", 2, "UInt") != 0
		throw OSError(0, -1, "BCryptGenRandom refused")
	return Bytes
}

; Seals bytes to the current Windows account with DPAPI (CRYPTPROTECT_UI_FORBIDDEN).
; @param {Buffer} Plain The bytes to protect.
; @param {String} Entropy A purpose string mixed into the protection.
; @return {Buffer|String} The protected blob, or "" when DPAPI refuses.
CryptoDpapiProtect(Plain, Entropy) {
	return _CryptoDpapi(true, Plain, Entropy)
}

; Opens a DPAPI blob sealed by CryptoDpapiProtect under the same entropy.
; @param {Buffer} Blob The protected bytes.
; @param {String} Entropy The purpose string it was sealed with.
; @return {Buffer|String} The plain bytes, or "" when DPAPI refuses.
CryptoDpapiUnprotect(Blob, Entropy) {
	return _CryptoDpapi(false, Blob, Entropy)
}

; One DPAPI call over DATA_BLOBs (cbData, then pbData at pointer alignment).
_CryptoDpapi(Protect, Input, Entropy) {
	if Input.Size == 0
		return ""
	InBlob := Buffer(A_PtrSize * 2, 0)
	NumPut("UInt", Input.Size, InBlob, 0)
	NumPut("Ptr", Input.Ptr, InBlob, A_PtrSize)
	EntropyBytes := Buffer(StrPut(Entropy, "UTF-8"), 0)
	StrPut(Entropy, EntropyBytes, "UTF-8")
	EntropyBlob := Buffer(A_PtrSize * 2, 0)
	NumPut("UInt", EntropyBytes.Size - 1, EntropyBlob, 0)
	NumPut("Ptr", EntropyBytes.Ptr, EntropyBlob, A_PtrSize)
	OutBlob := Buffer(A_PtrSize * 2, 0)
	Ok := DllCall(Protect ? "Crypt32\CryptProtectData" : "Crypt32\CryptUnprotectData",
		"Ptr", InBlob.Ptr, "Ptr", 0, "Ptr", EntropyBlob.Ptr, "Ptr", 0, "Ptr", 0, "UInt", 0x1, "Ptr", OutBlob.Ptr, "Int")
	if !Ok {
		LoggerError("Crypto", "DPAPI {1} refused (error {2}).", Protect ? "protection" : "unprotection", A_LastError)
		return ""
	}
	OutSize := NumGet(OutBlob, 0, "UInt"), OutPtr := NumGet(OutBlob, A_PtrSize, "Ptr")
	if OutSize == 0 || OutPtr == 0
		return ""
	Owned := Buffer(OutSize, 0)
	DllCall("RtlMoveMemory", "Ptr", Owned.Ptr, "Ptr", OutPtr, "UPtr", OutSize)
	if !Protect
		DllCall("Kernel32\RtlZeroMemory", "Ptr", OutPtr, "UPtr", OutSize)
	DllCall("Kernel32\LocalFree", "Ptr", OutPtr)
	return Owned
}

; RtlZeroMemory as a call the compiler of this script cannot drop.
; @param {Buffer} Bytes Key material to wipe.
CryptoWipe(Bytes) {
	if (Bytes.Size > 0)
		DllCall("Kernel32\RtlZeroMemory", "Ptr", Bytes.Ptr, "UPtr", Bytes.Size)
}




; Port dispatch map (ADAPTER_CRYPTO) — the single-source-of-truth contract
; surface, verified against _shared/core/ports/contracts.json by
; tools/test/test-port-compliance.cjs.
global ADAPTER_CRYPTO := Map(
		"sha256", CryptoSha256
)

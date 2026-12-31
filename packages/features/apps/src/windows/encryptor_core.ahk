; apps/encryptor_core.ahk

; ==============================================================================
; MODULE: Encryptor Core (Windows)
; DESCRIPTION:
; The Windows Encryptor's container and conversion: the port of macOS's
; encryptor_convert.sh. The container is common/apps/data/encryptor/format.json
; (docs/security/encryptor_format.md): a header, OpenSSL's enc envelope and an
; HMAC-SHA256 tag, so a file encrypted here opens with the macOS and Linux
; Encryptors, and the other way round.
;
; FEATURES & RATIONALE:
; 1. CNG through core/crypto/crypto.ahk (PBKDF2, AES-CBC and HMAC): no OpenSSL
;    to ship, and the password never leaves this process, so no command line
;    or file ever holds it.
; 2. Every constant is read from the shared format file.
; 3. The tag is checked before anything is decrypted or written. The CBC
;    padding alone let about one wrong password in 256 through, and the
;    garbage it decoded replaced the user's file.
; 4. The result is written next to the destination and renamed over it only
;    once complete. A file in the former, untagged container still opens, but
;    its result never replaces an existing file, as nothing proves its password.
; ==============================================================================

#Requires AutoHotkey v2.0+




; ==================================
; ==================================
; ======= 1/ Format ================
; ==================================
; ==================================

/**
 * Reads the shared container format.
 * @param {String} SharedDir The common folder.
 * @returns {Map}
 */
Encryptor_LoadFormat(SharedDir) {
	Envelope := JsonParse(FileRead(SharedDir . "\apps\data\encryptor\format.json", "UTF-8"))
	for Key in ["magic", "version", "kdf_id", "envelope_magic", "salt_bytes", "cipher", "kdf", "kdf_digest",
			"iterations", "key_bytes", "iv_bytes", "mac", "mac_bytes", "mac_key_info", "encrypted_extension",
			"decrypted_fallback_suffix"] {
		if !Envelope.Has(Key)
			throw ValueError("The shared Encryptor format lacks " . Key . ".")
	}
	; CNG is driven for exactly this cipher, digest and MAC; any other format is refused.
	if Envelope["cipher"] != "aes-256-cbc" || Envelope["kdf"] != "pbkdf2" || Envelope["kdf_digest"] != "sha256"
			|| Envelope["mac"] != "hmac-sha256" || Envelope["mac_bytes"] != 32
		throw ValueError("The shared Encryptor format names a cipher this driver does not implement.")
	return Envelope
}

/**
 * The conversion a source path gets and where its result goes, as macOS's
 * main.applescript decides it (the extension test ignores case).
 * @param {Map} Envelope The shared container format (format.json).
 * @param {String} Source
 * @returns {Map} mode ("encrypt" or "decrypt") and destination.
 */
Encryptor_Destination(Envelope, Source) {
	Ext := Envelope["encrypted_extension"]
	if StrLen(Source) < StrLen(Ext) || SubStr(Source, -StrLen(Ext)) != Ext
		return Map("mode", "encrypt", "destination", Source . Ext)
	Stripped := SubStr(Source, 1, StrLen(Source) - StrLen(Ext))
	Last := SubStr(Stripped, -1)
	if Stripped == "" || Last == "\" || Last == "/"
		return Map("mode", "decrypt", "destination", Source . Envelope["decrypted_fallback_suffix"])
	return Map("mode", "decrypt", "destination", Stripped)
}




; ==================================
; ==================================
; ======= 2/ Container =============
; ==================================
; ==================================

/**
 * The header that starts a current container: the magic, the version, the KDF
 * identifier and the iteration count as 4 big-endian bytes.
 * @param {Map} Envelope The shared container format (format.json).
 * @returns {Buffer}
 */
_Encryptor_Header(Envelope) {
	Magic := Envelope["magic"]
	Out := Buffer(StrLen(Magic) + 6)
	loop parse Magic
		NumPut("UChar", Ord(A_LoopField), Out, A_Index - 1)
	Offset := StrLen(Magic)
	NumPut("UChar", Envelope["version"], "UChar", Envelope["kdf_id"], Out, Offset)
	Iterations := Envelope["iterations"]
	loop 4
		NumPut("UChar", (Iterations >> (8 * (4 - A_Index))) & 0xFF, Out, Offset + 1 + A_Index)
	return Out
}

/**
 * Whether the bytes at Ptr spell Expected (a Buffer or an ASCII string).
 */
_Encryptor_Matches(Ptr, Available, Expected) {
	Size := Expected is Buffer ? Expected.Size : StrLen(Expected)
	if Available < Size
		return false
	loop Size {
		Want := Expected is Buffer ? NumGet(Expected, A_Index - 1, "UChar") : Ord(SubStr(Expected, A_Index, 1))
		if NumGet(Ptr, A_Index - 1, "UChar") != Want
			return false
	}
	return true
}

/**
 * Which container some bytes are.
 * @param {Map} Envelope The shared container format (format.json).
 * @param {Buffer} Container
 * @returns {String} "current", "legacy" (the former bare OpenSSL envelope) or "foreign".
 */
Encryptor_Kind(Envelope, Container) {
	if _Encryptor_Matches(Container.Ptr, Container.Size, _Encryptor_Header(Envelope))
		return "current"
	if _Encryptor_Matches(Container.Ptr, Container.Size, Envelope["envelope_magic"])
		return "legacy"
	return "foreign"
}

/**
 * Derives the key, the IV and the tag key from a password and a salt.
 * @returns {Map} key, iv and mac_key Buffers; the caller wipes key and mac_key.
 */
_Encryptor_Derive(Envelope, Password, SaltPtr) {
	if !(Password is String) || Password == "" || RegExMatch(Password, "[\r\n]")
		throw ValueError("An Encryptor password is one non-empty line.")
	Length := StrPut(Password, "UTF-8") - 1
	Bytes := Buffer(Length, 0)
	StrPut(Password, Bytes, Length, "UTF-8")
	Material := CryptoPbkdf2Sha256(Bytes.Ptr, Length, SaltPtr, Envelope["salt_bytes"], Envelope["iterations"],
		Envelope["key_bytes"] + Envelope["iv_bytes"])
	CryptoWipe(Bytes)
	if !(Material is Buffer)
		throw Error("The Encryptor key could not be derived.")
	Key := Buffer(Envelope["key_bytes"])
	Iv := Buffer(Envelope["iv_bytes"])
	BundledAppsNative_Copy(Key.Ptr, Material.Ptr, Key.Size)
	BundledAppsNative_Copy(Iv.Ptr, Material.Ptr + Key.Size, Iv.Size)
	; HKDF-Expand-SHA256 with one block: HMAC(key || iv, info || 0x01)
	Info := Envelope["mac_key_info"]
	Label := Buffer(StrLen(Info) + 1)
	loop parse Info
		NumPut("UChar", Ord(A_LoopField), Label, A_Index - 1)
	NumPut("UChar", 1, Label, StrLen(Info))
	MacKey := CryptoHmacSha256(Material, Label.Ptr, Label.Size)
	CryptoWipe(Material)
	return Map("key", Key, "iv", Iv, "mac_key", MacKey)
}

/**
 * Wipes the secrets _Encryptor_Derive returned.
 */
_Encryptor_Forget(Secret) {
	for Name in ["key", "iv", "mac_key"]
		CryptoWipe(Secret[Name])
}

/**
 * Seals plaintext bytes into a current container.
 * @param {Map} Envelope The shared container format (format.json).
 * @param {Buffer} Plain
 * @param {String} Password
 * @param {Buffer} Salt Optional fixed salt (the vectors); random otherwise.
 * @returns {Buffer}
 */
Encryptor_Seal(Envelope, Plain, Password, Salt := "") {
	if !(Salt is Buffer)
		Salt := BundledAppsNative_RandomBytes(Envelope["salt_bytes"])
	if Salt.Size != Envelope["salt_bytes"]
		throw ValueError("The Encryptor salt has the wrong size.")
	Secret := _Encryptor_Derive(Envelope, Password, Salt.Ptr)
	try {
		Cipher := CryptoAesCbc(Secret["key"], Secret["iv"], Plain.Ptr, Plain.Size, true)
		if !(Cipher is Buffer)
			throw Error("The Encryptor could not encrypt.")
		Header := _Encryptor_Header(Envelope)
		Magic := Envelope["envelope_magic"]
		Signed := Header.Size + StrLen(Magic) + Salt.Size + Cipher.UsedSize
		Out := Buffer(Signed + Envelope["mac_bytes"])
		BundledAppsNative_Copy(Out.Ptr, Header.Ptr, Header.Size)
		loop parse Magic
			NumPut("UChar", Ord(A_LoopField), Out, Header.Size + A_Index - 1)
		BundledAppsNative_Copy(Out.Ptr + Header.Size + StrLen(Magic), Salt.Ptr, Salt.Size)
		BundledAppsNative_Copy(Out.Ptr + Signed - Cipher.UsedSize, Cipher.Ptr, Cipher.UsedSize)
		Tag := CryptoHmacSha256(Secret["mac_key"], Out.Ptr, Signed)
		BundledAppsNative_Copy(Out.Ptr + Signed, Tag.Ptr, Tag.Size)
		return Out
	} finally _Encryptor_Forget(Secret)
}

/**
 * Decrypts an OpenSSL envelope's ciphertext; "" when the CBC padding is invalid.
 */
_Encryptor_Decrypt(Envelope, Secret, Ptr, Size) {
	; AES-CBC output is whole blocks, and an AES block is the IV's size.
	if Size <= 0 || Mod(Size, Envelope["iv_bytes"]) != 0
		return ""
	Plain := CryptoAesCbc(Secret["key"], Secret["iv"], Ptr, Size, false)
	if !(Plain is Buffer)
		return ""
	Out := Buffer(Plain.UsedSize)
	BundledAppsNative_Copy(Out.Ptr, Plain.Ptr, Plain.UsedSize)
	CryptoWipe(Plain)
	return Out
}

/**
 * Opens a current or legacy container. A current one is decrypted only once
 * its tag matched, so a wrong password is always refused; a legacy one has
 * only its CBC padding to refuse it.
 * @param {Map} Envelope The shared container format (format.json).
 * @param {Buffer} Container
 * @param {String} Password
 * @returns {Buffer|String} The plaintext, or "" for a wrong password, a corrupted or a foreign file.
 */
Encryptor_Open(Envelope, Container, Password) {
	Kind := Encryptor_Kind(Envelope, Container)
	if Kind == "foreign"
		return ""
	Magic := StrLen(Envelope["envelope_magic"])
	Start := Kind == "current" ? _Encryptor_Header(Envelope).Size : 0
	End := Kind == "current" ? Container.Size - Envelope["mac_bytes"] : Container.Size
	Body := End - Start - Magic - Envelope["salt_bytes"]
	if Body <= 0 || !_Encryptor_Matches(Container.Ptr + Start, End - Start, Envelope["envelope_magic"])
		return ""
	Secret := _Encryptor_Derive(Envelope, Password, Container.Ptr + Start + Magic)
	try {
		if Kind == "current" {
			Tag := CryptoHmacSha256(Secret["mac_key"], Container.Ptr, End)
			if !_Encryptor_Matches(Container.Ptr + End, Container.Size - End, Tag)
				return ""
		}
		return _Encryptor_Decrypt(Envelope, Secret, Container.Ptr + End - Body, Body)
	} finally _Encryptor_Forget(Secret)
}




; ==================================
; ==================================
; ======= 3/ Conversion ============
; ==================================
; ==================================

; Win32 errors MoveFileExW answers when the target of a no-replace move exists.
global ENCRYPTOR_ERROR_FILE_EXISTS := 80
global ENCRYPTOR_ERROR_ALREADY_EXISTS := 183

/**
 * Converts one file, replacing Output only once the result is complete and,
 * for a decryption, authenticated.
 * @param {Map} Envelope The shared container format (format.json).
 * @param {String} Mode "encrypt" or "decrypt".
 * @param {String} Input
 * @param {String} Output
 * @param {String} Password
 * @param {Func} Write (Handle, Buffer) => bytes written; the stage write (tests).
 * @returns {String} "converted"; "refused" for a wrong password, a corrupted or a
 *   foreign file; "legacy_keeps_destination" for a file in the former container
 *   whose Output exists. Output is untouched unless "converted".
 */
Encryptor_ConvertFile(Envelope, Mode, Input, Output, Password,
	Write := (Handle, Bytes) => Handle.RawWrite(Bytes, Bytes.Size)) {
	if Mode != "encrypt" && Mode != "decrypt"
		throw ValueError("Unknown Encryptor mode: " . Mode)
	Source := FileRead(Input, "RAW")
	if !(Source is Buffer)
		Source := Buffer(0)
	Legacy := Mode == "decrypt" && Encryptor_Kind(Envelope, Source) == "legacy"
	if Legacy && FileExist(Output)
		return "legacy_keeps_destination"
	Result := Mode == "encrypt" ? Encryptor_Seal(Envelope, Source, Password) : Encryptor_Open(Envelope, Source, Password)
	if !(Result is Buffer)
		return "refused"
	SplitPath(Output, &Name, &Folder)
	Stage := (Folder == "" ? "" : Folder . "\") . "." . Name . "." . A_TickCount . ".tmp"
	Status := "converted"
	try {
		; While decrypting, the stage is clear text: a driver ended here leaves none.
		Native := BundledAppsNative_OpenStage(Stage)
		try {
			Handle := FileOpen(Native, "h")
			; An empty file decrypts to nothing, and the native write refuses no bytes.
			try Written := Result.Size ? Write(Handle, Result) : 0
			finally Handle.Close()
			; A full disk can write part of the bytes without raising: a truncated
			; stage must never replace the output.
			if Written != Result.Size
				throw Error("Only " . Written . " of " . Result.Size . " bytes were written.")
			BundledAppsNative_KeepStage(Native)
		} finally BundledAppsNative_CloseStage(Native)
		if Legacy {
			; Nothing proves a former container's password: its result never
			; replaces a file, even one created since the check above.
			if !BundledAppsNative_PublishNew(Stage, Output) {
				LastError := A_LastError
				if LastError != ENCRYPTOR_ERROR_FILE_EXISTS && LastError != ENCRYPTOR_ERROR_ALREADY_EXISTS
					throw Error("Cannot publish the converted file: " . OSError(LastError).Message)
				Status := "legacy_keeps_destination"
			}
		} else if !BundledAppsNative_ReplaceFile(Stage, Output)
			throw Error("Cannot publish the converted file: " . OSError(A_LastError).Message)
	} catch as Err {
		if FileExist(Stage)
			FileDelete(Stage)
		throw Err
	}
	if FileExist(Stage)
		FileDelete(Stage)
	if Mode == "decrypt"
		CryptoWipe(Result)
	return Status
}

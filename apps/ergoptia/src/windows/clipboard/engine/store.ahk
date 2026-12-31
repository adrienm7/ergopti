; clipboard/engine/store.ahk

; ==============================================================================
; MODULE: Clipboard History Store (Windows)
; DESCRIPTION:
; The real ports of ClipboardHistoryService: the clock, the timers, the key and
; the encrypted files, in the application's own folder of this computer
; (%LOCALAPPDATA%), never in the configuration folder, which is synchronized,
; backed up and exported.
;
; FEATURES & RATIONALE:
; 1. One random key encrypts everything. DPAPI seals it to the Windows account
;    in the file « key », so a copied folder opens nowhere else.
; 2. Each copy is one envelope of the metrics vault (AES-256-CBC, then
;    HMAC-SHA256), written as one line of the file « history ».
; 3. A picture is cut into chunks, each encrypted and authenticated with its
;    place in the file, one per timer turn: a picture of several megabytes never
;    holds the keyboard, and a cut or reordered file does not open.
; 4. Every file is written whole beside its target, then renamed over it. The
;    stage of a picture holds the same encrypted bytes, never the picture.
; ==============================================================================

#Requires AutoHotkey v2.0

; The moment of 1970 in the unit of FILETIME (100 ns since 1601).
global CLIPBOARD_STORE_EPOCH_100NS := 116444736000000000 ; system-api: FILETIME





; =========================
; =========================
; ======= 1/ Cipher =======
; =========================
; =========================

/**
 * Encrypts and opens the lines of the history under one key.
 */
class ClipboardCipher {
	/** @param {Buffer} Key The 32-byte key. */
	__New(Key) {
		this.Key := Key
		this.KeyId := KL_Vault_KeyId(Key)
		this.MacKey := KL_Vault_MacKey(Key)
	}

	/**
	 * @param {String} Text
	 * @returns {String} One line without a line break.
	 */
	Seal(Text) {
		global KL_VAULT_IV_BYTES
		Iv := CryptoRandomBytes(KL_VAULT_IV_BYTES)
		Plain := Buffer(StrPut(Text, "UTF-8"))
		StrPut(Text, Plain, "UTF-8")
		Sealed := CryptoAesCbc(this.Key, Iv, Plain.Ptr, Plain.Size - 1, true)
		CryptoWipe(Plain)
		if !(Sealed is Buffer)
			throw Error("A copy could not be encrypted.")
		Sealed.Size := Sealed.UsedSize
		return KL_Vault_Wrap(this.KeyId, KL_Vault_Hex(Iv), CryptoBase64Encode(Sealed), this.MacKey)
	}

	/**
	 * @param {String} Line
	 * @returns {String} The text, "" when the line is not one this key sealed.
	 */
	Open(Line) {
		Fields := KL_Vault_Unwrap(Line, (Id) => Id = this.KeyId ? this.MacKey : "")
		if !(Fields is Map)
			return ""
		Sealed := CryptoBase64Decode(Fields["ciphertext_b64"])
		if !Sealed.Size
			return ""
		Plain := CryptoAesCbc(this.Key, KL_Vault_Unhex(Fields["iv_hex"]), Sealed.Ptr, Sealed.Size, false)
		return (Plain is Buffer) && Plain.UsedSize ? StrGet(Plain.Ptr, Plain.UsedSize, "UTF-8") : ""
	}
}





; ===================================
; ===================================
; ======= 2/ A picture's file =======
; ===================================
; ===================================

/**
 * Encrypts one picture to its file, or opens one, a chunk at a time. The file
 * is a run of records: the size of the encrypted part, its IV, the encrypted
 * part, and an HMAC over the picture's id, the place of the record, whether it
 * is the last, the IV and the encrypted part.
 */
class ClipboardPictureFile {
	/**
	 * @param {String} Path The picture's file.
	 * @param {Integer} Id
	 * @param {Buffer} Key The history's key.
	 */
	__New(Path, Id, Key) {
		this.Path := Path, this.Stage := Path . ".stage", this.Id := Id
		; Its own copy: the history's key is wiped when everything is forgotten.
		this.Key := Buffer(Key.Size)
		DllCall("RtlMoveMemory", "Ptr", this.Key, "Ptr", Key, "UPtr", Key.Size)
		this.MacKey := KL_Vault_MacKey(this.Key)
		this.Index := 0, this.File := 0, this.Writes := false
	}

	; The HMAC of one record; Record holds its size, its IV and its encrypted part.
	_Mac(Record, Used, Last) {
		Message := Buffer(12 + Used)
		NumPut("Int64", this.Id, "UInt", this.Index * 2 + (Last ? 1 : 0), Message)
		DllCall("RtlMoveMemory", "Ptr", Message.Ptr + 12, "Ptr", Record, "UPtr", Used)
		return CryptoHmacSha256(this.MacKey, Message.Ptr, Message.Size)
	}

	/**
	 * Encrypts and writes the next chunk; the last one publishes the file.
	 * @param {Buffer} Bytes The whole picture.
	 * @returns {Boolean} Whether the file is complete.
	 */
	SealNext(Bytes) {
		global KL_VAULT_IV_BYTES, KL_VAULT_MAC_BYTES, KL_TRANSFER_SLICE_BYTES
		Block := KL_TRANSFER_SLICE_BYTES
		if !this.File {
			FSAdmitWrite(this.Path)
			this.File := FSOpenStrict(this.Stage, "w")
			this.Writes := true
		}
		From := this.Index * Block
		Size := Min(Block, Bytes.Size - From), Last := From + Size >= Bytes.Size
		Iv := CryptoRandomBytes(KL_VAULT_IV_BYTES)
		Sealed := CryptoAesCbc(this.Key, Iv, Bytes.Ptr + From, Size, true)
		if !(Sealed is Buffer)
			throw Error("A picture could not be encrypted.")
		Used := 4 + Iv.Size + Sealed.UsedSize
		Record := Buffer(Used)
		NumPut("UInt", Sealed.UsedSize, Record)
		DllCall("RtlMoveMemory", "Ptr", Record.Ptr + 4, "Ptr", Iv, "UPtr", Iv.Size)
		DllCall("RtlMoveMemory", "Ptr", Record.Ptr + 4 + Iv.Size, "Ptr", Sealed, "UPtr", Sealed.UsedSize)
		Mac := this._Mac(Record, Used, Last)
		if this.File.RawWrite(Record) != Used || this.File.RawWrite(Mac) != Mac.Size
			throw OSError(A_LastError, A_ThisFunc, "Short write of a picture.")
		this.Index += 1
		if !Last
			return false
		this.File.Close(), this.File := 0
		if !FSAtomicMoveReplace(this.Stage, this.Path, &NativeError)
			throw OSError(NativeError, A_ThisFunc, "A picture's file could not take its place.")
		return true
	}

	/**
	 * Reads and decrypts the next chunk.
	 * @param {Buffer} Bytes The buffer the picture is written to.
	 * @param {VarRef} At The bytes of it already written.
	 * @returns {Boolean} Whether it was the last.
	 */
	OpenNext(Bytes, &At) {
		global KL_VAULT_IV_BYTES, KL_VAULT_MAC_BYTES, KL_TRANSFER_SLICE_BYTES
		Block := KL_TRANSFER_SLICE_BYTES
		if !this.File
			this.File := FSOpenStrict(this.Path, "r-w")
		Size := this.File.ReadUInt()
		if !(Size is Integer) || Size <= 0 || Size > Block + KL_VAULT_IV_BYTES
			throw Error("A picture's record has no size.")
		Used := 4 + KL_VAULT_IV_BYTES + Size
		Record := Buffer(Used), Mac := Buffer(KL_VAULT_MAC_BYTES)
		NumPut("UInt", Size, Record)
		if this.File.RawRead(Record.Ptr + 4, Used - 4) != Used - 4 || this.File.RawRead(Mac) != Mac.Size
			throw Error("A picture's file is cut.")
		Last := this.File.AtEOF ? true : false
		if KL_Vault_Hex(this._Mac(Record, Used, Last)) != KL_Vault_Hex(Mac)
			throw Error("A picture's record is not one this key sealed.")
		Iv := Buffer(KL_VAULT_IV_BYTES)
		DllCall("RtlMoveMemory", "Ptr", Iv, "Ptr", Record.Ptr + 4, "UPtr", Iv.Size)
		Plain := CryptoAesCbc(this.Key, Iv, Record.Ptr + 4 + Iv.Size, Size, false)
		if !(Plain is Buffer) || At + Plain.UsedSize > Bytes.Size
			throw Error("A picture's record does not open.")
		DllCall("RtlMoveMemory", "Ptr", Bytes.Ptr + At, "Ptr", Plain, "UPtr", Plain.UsedSize)
		At += Plain.UsedSize, this.Index += 1
		return Last
	}

	/** Closes the file, wipes the key and leaves no stage behind. */
	Close() {
		if this.File
			this.File.Close()
		this.File := 0
		CryptoWipe(this.Key), CryptoWipe(this.MacKey)
		if this.Writes && !FSDelete(this.Stage)
			LoggerWarn("ClipboardHistory", "The unfinished file of a picture could not be deleted.")
	}
}





; ============================
; ============================
; ======= 3/ The store =======
; ============================
; ============================

/**
 * The ports of one history, on one folder.
 */
class ClipboardStore {
	/** @param {String} Folder An absolute folder, made at the first write. */
	__New(Folder) {
		this.Folder := RTrim(Folder, "\")
		this.HistoryPath := this.Folder . "\history"
		this.KeyPath := this.Folder . "\key"
		this.PictureFolder := this.Folder . "\pictures"
		; The pictures being encrypted: id => { file, bytes, done, timer }.
		this.Sealing := Map()
	}

	; The Windows clock, in milliseconds since 1970.
	Now() {
		global CLIPBOARD_STORE_EPOCH_100NS
		DllCall("Kernel32\GetSystemTimeAsFileTime", "Int64*", &Time := 0)
		return (Time - CLIPBOARD_STORE_EPOCH_100NS) // 10000
	}

	; A one-shot timer that also runs while the driver is paused: a copy still
	; leaves on time then. The callback is its own handle.
	After(Seconds, Fn) {
		Handle := (*) => Fn.Call()
		TimerSetCallback(Handle, -Max(1, Ceil(Seconds * 1000)))
		return Handle
	}

	Cancel(Handle) => TimerSetCallback(Handle, 0)

	RandomBytes(Count) => CryptoRandomBytes(Count)

	Digest(Bytes) => KL_Vault_Hex(CryptoSha256Digest(Bytes))

	Cipher(Key) => ClipboardCipher(Key)

	; "" without a file, false when it is there and cannot be read.
	Read() {
		Source := FSReadWithStatus(this.HistoryPath)
		return Source["status"] == FS_STATUS_ERROR ? false : Source["content"]
	}

	Write(Text) => this._Replace(this.HistoryPath, Text)

	Delete() => FSDelete(this.HistoryPath)

	_Replace(Path, Text) {
		static Sequence := 0
		Sequence += 1
		try FSEnsureDirectoryStrict(this.Folder)
		catch as Err {
			LoggerError("ClipboardHistory", "The history's folder could not be made: {1}.", Err.Message)
			return false
		}
		Written := FSWriteReplaceOwned(Path, Text, "." . A_ScriptHwnd . "-" . Sequence . ".tmp", &Detail)
		if !Written
			LoggerError("ClipboardHistory", "A file of the history was not written ({1}).", Detail)
		return Written
	}

	KeyGet(&Reason) {
		global KL_VAULT_KEY_BYTES
		Source := FSReadWithStatus(this.KeyPath)
		if Source["status"] != FS_STATUS_OK {
			Reason := Source["status"] == FS_STATUS_ABSENT ? "absent" : "unreadable"
			return ""
		}
		Blob := CryptoBase64Decode(Trim(Source["content"], " `t`r`n"))
		Key := Blob.Size ? CryptoDpapiUnprotect(Blob, Identifiers.ClipboardHistory.WINDOWS_KEY_PURPOSE) : ""
		if !(Key is Buffer) || Key.Size != KL_VAULT_KEY_BYTES {
			Reason := "refused"
			return ""
		}
		Reason := ""
		return Key
	}

	KeySet(Key) {
		Blob := CryptoDpapiProtect(Key, Identifiers.ClipboardHistory.WINDOWS_KEY_PURPOSE)
		return (Blob is Buffer) && this._Replace(this.KeyPath, CryptoBase64Encode(Blob))
	}

	KeyForget() => FSDelete(this.KeyPath)

	; The ids of the pictures on the disk. A stage no writer holds is what a crash
	; left: it goes with the first look.
	PictureList() {
		Ids := []
		try Paths := FSListDirectoryStrict(this.PictureFolder)
		catch as Err {
			LoggerError("ClipboardHistory", "The pictures' folder could not be read: {1}.", Err.Message)
			return Ids
		}
		for Path in Paths {
			SplitPath(Path, &Name)
			if IsDigit(Name)
				Ids.Push(Integer(Name))
			else if !this.Sealing.Count && !FSDelete(Path)
				LoggerWarn("ClipboardHistory", "A file left in the pictures' folder could not be deleted.")
		}
		return Ids
	}

	PictureDelete(Id) {
		this._Drop(Id)
		return FSDelete(this.PictureFolder . "\" . Id)
	}

	PictureSeal(Id, Bytes, Key, Done) {
		try FSEnsureDirectoryStrict(this.PictureFolder)
		catch as Err {
			LoggerError("ClipboardHistory", "The pictures' folder could not be made: {1}.", Err.Message)
			Done.Call(false)
			return
		}
		this._Drop(Id)
		this.Sealing[Id] := { file: ClipboardPictureFile(this.PictureFolder . "\" . Id, Id, Key), bytes: Bytes,
			done: Done, timer: 0 }
		this._SealLater(Id)
	}

	_SealLater(Id) {
		this.Sealing[Id].timer := this.After(TimingsGetSec("adapters", "clipboard_history_slice_pause_ms"), () => this._SealTurn(Id))
	}

	_SealTurn(Id) {
		if !this.Sealing.Has(Id)
			return
		if !this._SealStep(Id)
			this._SealLater(Id)
	}

	; One chunk of a picture.
	; @returns {Boolean} Whether its file is done with.
	_SealStep(Id) {
		Job := this.Sealing[Id], Ok := false
		try {
			if !Job.file.SealNext(Job.bytes)
				return false
			Ok := true
		} catch as Err {
			LoggerError("ClipboardHistory", "The file of a picture was not written: {1}.", Err.Message)
		}
		this._Drop(Id)
		Job.done.Call(Ok)
		return true
	}

	; Lets go of a picture being encrypted, whose file is then as it was before.
	_Drop(Id) {
		if !this.Sealing.Has(Id)
			return
		Job := this.Sealing.Delete(Id)
		if Job.timer
			this.Cancel(Job.timer)
		Job.file.Close()
	}

	; Ends the pictures being encrypted at once: the driver stops.
	Finish() {
		for Id in this.Sealing.Clone() {
			while !this._SealStep(Id)
				continue
		}
	}

	Abandon() {
		for Id in this.Sealing.Clone()
			this._Drop(Id)
	}

	PictureOpen(Id, Key, Done) {
		Path := this.PictureFolder . "\" . Id, Size := FSSize(Path)
		if Size <= 0 {
			Done.Call(0)
			return
		}
		this._OpenTurn({ file: ClipboardPictureFile(Path, Id, Key), bytes: Buffer(Size), at: 0, done: Done })
	}

	; One chunk of a picture that is read; the encrypted file is longer than what
	; it holds, so its size bounds the picture's.
	_OpenTurn(Job) {
		Bytes := Job.bytes, At := Job.at
		try Last := Job.file.OpenNext(Bytes, &At)
		catch as Err {
			LoggerWarn("ClipboardHistory", "The file of a picture did not open: {1}.", Err.Message)
			Last := true, Bytes := 0
		}
		Job.at := At
		if !Last {
			this.After(TimingsGetSec("adapters", "clipboard_history_slice_pause_ms"), () => this._OpenTurn(Job))
			return
		}
		Job.file.Close()
		if Bytes
			Bytes.Size := At
		Job.done.Call(Bytes)
	}
}

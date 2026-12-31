; clipboard/engine/service.ahk

; ==============================================================================
; MODULE: Clipboard History Service (Windows)
; DESCRIPTION:
; Keeps the history of copies alive: records what the watcher saw, forgets each
; copy on time, writes the history encrypted shortly after a change, and reads
; it back at the start. The Windows port of
; common/clipboard/engine/service.lua, over ports so that the tests hold the
; disk, the clock and the key store in memory (ClipboardStore is the real one).
;
; FEATURES & RATIONALE:
; 1. Nothing is written in clear: without a key from the system's store the
;    history stays in memory, and the page says why.
; 2. A key store that does not answer is not one without a key: the file is
;    then left alone, and asked again when the window opens.
; 3. The file is read in slices, so thousands of copies never hold the driver.
; 4. Logs carry counts and reasons, never what was copied nor where.
; ==============================================================================

#Requires AutoHotkey v2.0

; What is decrypted before the driver breathes, in characters.





; ================================
; ================================
; ======= 1/ A copy's line =======
; ================================
; ================================

; The fields of a line that hold a text, a number and a yes or no; a field at
; its usual value is not written.
_ClipboardLine_Fields() {
	static Fields := Map("text", "", "name", "", "group", "", "app", "", "label", "",
		"rank", 0, "pinned", false, "sensitive", false)
	return Fields
}

/**
 * What a line of the file says of a copy, before it is encrypted.
 * @param {Object} Clip See ClipboardHistory.
 * @returns {String} A JSON object.
 */
ClipboardLine_Encode(Clip) {
	Line := '{"id":' . Clip.id . ',"at":' . Clip.at
	for Name, Usual in _ClipboardLine_Fields() {
		Value := Clip.%Name%
		if Usual is String {
			if Value != ""
				Line .= ',"' . Name . '":' . JsonStringLiteral(Value)
		} else if Value != Usual {
			Line .= ',"' . Name . '":' . (Name == "rank" ? Value : "true")
		}
	}
	if Clip.picture
		Line .= ',"picture":{"mime":' . JsonStringLiteral(Clip.picture.mime) . ',"bytes":' . Clip.picture.bytes
			. ',"digest":' . JsonStringLiteral(Clip.picture.digest) . "}"
	return Line . "}"
}

/**
 * The copy a decrypted line tells.
 * @param {String} Line
 * @returns {Object|Integer} 0 when it is not one.
 */
ClipboardLine_Decode(Line) {
	try Told := JsonParse(Line)
	catch
		return 0
	if !(Told is Map) || !(Told.Get("id", "") is Integer) || !(Told.Get("at", "") is Integer)
		return 0
	Clip := { id: Told["id"], at: Told["at"], picture: 0 }
	for Name, Usual in _ClipboardLine_Fields() {
		Value := Told.Get(Name, Usual)
		if (Usual is String) != (Value is String) || IsObject(Value)
			return 0
		Clip.%Name% := Value
	}
	Clip.length := ClipboardHistory_Length(Clip.text)
	if Told.Has("picture") {
		Picture := Told["picture"]
		if !(Picture is Map) || !(Picture.Get("bytes", "") is Integer) || !(Picture.Get("mime", 0) is String)
				|| !(Picture.Get("digest", 0) is String)
			return 0
		Clip.picture := { mime: Picture["mime"], bytes: Picture["bytes"], digest: Picture["digest"] }
	}
	return Clip
}





; ==============================
; ==============================
; ======= 2/ The service =======
; ==============================
; ==============================

/**
 * The history, its timers and its files.
 */
class ClipboardHistoryService {
	/**
	 * Opens the service; nothing is read before Start.
	 * @param {Object} Ports The methods of ClipboardStore: Now() => milliseconds
	 *   since 1970; After(Seconds, Fn) => handle; Cancel(Handle); RandomBytes(Count)
	 *   => Buffer; Digest(Buffer) => String; Read() => String, "" without a file
	 *   and false when it cannot be read; Write(Text) => Boolean; Delete() =>
	 *   Boolean; PictureList() => Array of ids; PictureSeal(Id, Bytes, Key,
	 *   Done(Ok)); PictureOpen(Id, Key, Done(Bytes|0)); PictureDelete(Id) =>
	 *   Boolean; Finish(), which ends the pictures being written, and Abandon(),
	 *   which drops them; KeyGet(&Reason)
	 *   => Buffer, or "" with "absent" when the store holds none; KeySet(Key) =>
	 *   Boolean; KeyForget() => Boolean; Cipher(Key) => { Seal(Text), Open(Line) }.
	 * @param {Map} Rules Decoded clipboard.json.
	 * @param {Boolean} Enabled
	 * @param {Map} Settings See ClipboardHistory.
	 */
	__New(Ports, Rules, Enabled, Settings) {
		if !IsObject(Ports)
			throw TypeError("The clipboard history needs its ports.")
		this.Ports := Ports
		this.Enabled := Enabled ? true : false
		; Told that what the menu says of the history may be different.
		this.ChangedFn := (*) => 0
		this.Undo := []
		this.Started := false
		this.Generation := 0
		this.Saving := 0, this.Waiting := 0
		; Whether the last write failed; and whether the file holds copies the user had forgotten.
		this.Unwritten := false, this.Leftover := false
		this._Lock("")
		this.Lines := Map(), this.Bytes := Map()
		this.History := ClipboardHistory(Rules, Settings, (Clip) => this._Forgotten(Clip))
	}

	; A copy changed or left: its encrypted line is no longer its own.
	_Forgotten(Clip) {
		if this.Lines.Has(Clip)
			this.Lines.Delete(Clip)
	}

	; Without a key nothing is read nor written.
	_Lock(Reason) {
		this.Key := 0, this.Cipher := 0, this.Loaded := false, this.Reason := Reason
	}

	/** Reads the history back. A second start is a defect of the caller. */
	Start() {
		if this.Started
			throw Error("The clipboard history is already started.")
		this.Started := true
		if this.Enabled
			return this.Unlock()
		; Turned off while the driver was not running: what is left is forgotten now.
		Text := this.Ports.Read()
		if !(Text is String) || Text != "" || this.Ports.PictureList().Length
			this.Forget()
	}

	/** Asks the system's store for the key, and makes one when it holds none. */
	Unlock() {
		global KL_VAULT_KEY_BYTES
		if this.Key || !this.Enabled
			return
		Key := this.Ports.KeyGet(&Reason)
		if !(Key is Buffer) && Reason == "absent" {
			Key := this.Ports.RandomBytes(KL_VAULT_KEY_BYTES)
			if !this.Ports.KeySet(Key)
				Key := "", Reason := "refused"
		}
		; What a deletion left behind is never read back: the next write takes its place.
		Text := (Key is Buffer) && !this.Leftover ? this.Ports.Read() : ""
		if !(Text is String)
			Key := "", Reason := "unreadable"
		if !(Key is Buffer) {
			this._Lock(Reason)
			LoggerWarn("ClipboardHistory", "The history stays in memory: the store answered « {1} ».", Reason)
			return
		}
		this.Key := Key, this.Cipher := this.Ports.Cipher(Key), this.Reason := ""
		this._Load(Text)
	}

	; Decrypts the file, then puts its copies under those made since.
	_Load(Text) {
		this._LoadSlice({ generation: this.Generation, lines: StrSplit(Text, "`n"), at: 1, found: [], read: Map(), refused: 0 })
	}

	; One slice of the file, and the next one after a pause.
	_LoadSlice(Run) {
		Most := TimingsGet("adapters", "clipboard_history_slice")
		if Run.generation != this.Generation
			return
		Done := 0
		while Run.at <= Run.lines.Length && Done < Most {
			Line := Run.lines[Run.at]
			Run.at += 1, Done += StrLen(Line)
			if Line == ""
				continue
			Plain := this.Cipher.Open(Line)
			Clip := Plain == "" ? 0 : ClipboardLine_Decode(Plain)
			if Clip
				Run.found.Push(Clip), Run.read[Clip] := Line
			else
				Run.refused += 1
		}
		if Run.at <= Run.lines.Length
			this.Ports.After(TimingsGetSec("adapters", "clipboard_history_slice_pause_ms"), () => this._LoadSlice(Run))
		else
			this._Merge(Run.found, Run.read, Run.refused)
	}

	_Merge(Found, Read, Refused) {
		Earlier := []
		for Clip in Found {
			Again := false
			for Recent in this.History.Clips {
				if !ClipboardHistory.Same(Clip, Recent)
					continue
				; Copied again while the file was read: it keeps what the user made of it.
				Again := true
				Recent.pinned := Recent.pinned || Clip.pinned
				Recent.sensitive := Recent.sensitive || Clip.sensitive
				if Recent.name == ""
					Recent.name := Clip.name
				if Recent.group == ""
					Recent.group := Clip.group
				this._Forgotten(Recent)
			}
			if !Again
				Earlier.Push(Clip)
		}
		this.History.Restore(Earlier)
		; A copy read back is written again as it was, not encrypted again.
		for Clip in Earlier
			this.Lines[Clip] := Read[Clip]
		this.Loaded := true
		if Refused
			LoggerWarn("ClipboardHistory", "{1} line(s) of the history did not open and were dropped.", Refused)
		LoggerInfo("ClipboardHistory", "History read: {1} copies.", Earlier.Length)
		; What was copied before the key came has its picture still to write.
		for Id, Bytes in this.Bytes.Clone()
			this._SealPicture(Id, Bytes)
		this.Changed()
	}

	; The encrypted line of a copy, kept until the copy changes.
	_Line(Clip) {
		if !this.Lines.Has(Clip)
			this.Lines[Clip] := this.Cipher.Seal(ClipboardLine_Encode(Clip))
		return this.Lines[Clip]
	}

	/**
	 * Writes the history now, when it can be written at all.
	 * @returns {Boolean} Whether it was written.
	 */
	Save() {
		this._Cancel("Saving")
		if !this.Loaded
			return false
		Text := "", Named := Map()
		for Clip in this.History.Clips {
			Text .= (A_Index == 1 ? "" : "`n") . this._Line(Clip)
			if Clip.picture
				Named[Clip.id] := true
		}
		for Clip in this.Undo
			Named[Clip.id] := true
		Written := this.Ports.Write(Text)
		this.Unwritten := !Written
		if Written
			this.Leftover := false
		else
			LoggerError("ClipboardHistory", "The history could not be written.")
		; A picture no copy names is not kept, on the disk nor in memory.
		for Id in this.Ports.PictureList() {
			if !Named.Has(Id)
				this.Ports.PictureDelete(Id)
		}
		return Written
	}

	; Cancels one of the two timers.
	_Cancel(Name) {
		if this.%Name%
			this.Ports.Cancel(this.%Name%)
		this.%Name% := 0
	}

	; Waits for the next copy to leave, no longer.
	_Wait() {
		global CLIPBOARD_HISTORY_FOREVER
		this._Cancel("Waiting")
		Ends := this.History.NextEnd()
		if Ends == CLIPBOARD_HISTORY_FOREVER
			return
		Seconds := Min(Max((Ends - this.Ports.Now()) / 1000, TimingsGetSec("adapters", "clipboard_history_slice_pause_ms")),
			TimingsGetSec("adapters", "clipboard_history_longest_wait_ms"))
		this.Waiting := this.Ports.After(Seconds, () => (this.Waiting := 0, this.Tidy()))
	}

	/** Forgets what is past its time. */
	Tidy() {
		if this.History.Tidy(this.Ports.Now()).Length
			this.Changed()
		else
			this._Wait()
	}

	/** Something changed: it is written soon. */
	Changed() {
		this.History.Tidy(this.Ports.Now())
		this.History.Bound()
		if this.Bytes.Count {
			Kept := Map()
			for Clips in [this.History.Clips, this.Undo] {
				for Clip in Clips
					Kept[Clip.id] := true
			}
			for Id in this.Bytes.Clone() {
				if !Kept.Has(Id)
					this.Bytes.Delete(Id)
			}
		}
		if this.Loaded && !this.Saving
			this.Saving := this.Ports.After(TimingsGetSec("adapters", "clipboard_history_save_delay_ms"), () => (this.Saving := 0, this.Save()))
		this._Wait()
		this.ChangedFn.Call()
	}

	/** Writes what is left and stops the timers. */
	Stop() {
		this.Ports.Finish()
		if this.Saving || this.Unwritten
			this.Save()
		this._Cancel("Waiting")
		this.Started := false
		this.Generation += 1
	}

	; Encrypts a picture to its file; its bytes stay in memory until they are there.
	_SealPicture(Id, Bytes) {
		if !this.Loaded
			return
		Generation := this.Generation
		Done(Ok) {
			if Generation != this.Generation {
				; Everything was forgotten meanwhile: this file must not outlive it.
				this.Ports.PictureDelete(Id)
				return
			}
			if !Ok
				LoggerError("ClipboardHistory", "A copied picture could not be written; it stays in memory.")
			else if this.Bytes.Has(Id)
				this.Bytes.Delete(Id)
		}
		this.Ports.PictureSeal(Id, Bytes, this.Key, Done)
	}

	/**
	 * Gives the bytes of a picture.
	 * @param {Integer} Id
	 * @param {Func} Done Receives the Buffer, or 0.
	 */
	Picture(Id, Done) {
		if this.Bytes.Has(Id)
			return Done.Call(this.Bytes[Id])
		Clip := this.History.Find(Id)
		if !Clip || !Clip.picture || !this.Key
			return Done.Call(0)
		Opened(Bytes) {
			if !Bytes
				LoggerWarn("ClipboardHistory", "A copied picture did not open.")
			Done.Call(Bytes)
		}
		this.Ports.PictureOpen(Id, this.Key, Opened)
	}

	/**
	 * Records a text the watcher saw.
	 * @param {String} Text
	 * @param {Map} Place See ClipboardHistory.Takes.
	 * @returns {Boolean} Whether it is kept.
	 */
	Copied(Text, Place) {
		if !this.Enabled || !this.History.Copy(Text, Place, this.Ports.Now())
			return false
		this.Changed()
		return true
	}

	/**
	 * Records a picture the watcher saw.
	 * @param {String} Mime
	 * @param {Buffer} Bytes
	 * @param {Map} Place See ClipboardHistory.Takes.
	 * @returns {Boolean} Whether it is kept.
	 */
	CopiedPicture(Mime, Bytes, Place) {
		if !this.Enabled || !this.History.Takes(Place)
			return false
		Clip := this.History.CopyPicture({ mime: Mime, bytes: Bytes.Size, digest: this.Ports.Digest(Bytes) },
			Place, this.Ports.Now())
		if !Clip
			return false
		this.Bytes[Clip.id] := Bytes
		this._SealPicture(Clip.id, Bytes)
		this.Changed()
		return true
	}

	/**
	 * Applies the user's settings; turned off, the history is forgotten.
	 * @param {Boolean} Enabled
	 * @param {Map} Settings See ClipboardHistory.
	 */
	Configure(Enabled, Settings) {
		this.History.Configure(Settings)
		Was := this.Enabled
		this.Enabled := Enabled ? true : false
		if !this.Enabled {
			if Was
				this.Forget()
			return
		}
		this.Unlock()
		this.Changed()
	}

	/**
	 * Changes one copy (see ClipboardHistory.Patch).
	 * @returns {Boolean} Whether it is still there.
	 */
	Patch(Id, Changes) {
		if !this.History.Patch(Id, Changes)
			return false
		this.Changed()
		return true
	}

	/**
	 * Removes copies, which Restore can put back until the next removal.
	 * @param {Array} Ids
	 */
	Remove(Ids) {
		this.Undo := this.History.Remove(Ids)
		this.Changed()
	}

	/** Removes all but the pinned copies. */
	Clear() {
		this.Undo := this.History.Clear()
		this.Changed()
	}

	/** Puts back what was removed last. */
	Restore() {
		Removed := this.Undo
		this.Undo := []
		this.History.Restore(Removed)
		this.Changed()
	}

	/** The window closed: what was removed is gone for good. */
	Settle() {
		if !this.Undo.Length
			return
		this.Undo := []
		this.Changed()
	}

	/** Forgets everything, the pinned copies and the key included. */
	Forget() {
		this.Generation += 1
		this._Cancel("Saving"), this._Cancel("Waiting")
		this.History.Clips := [], this.Undo := []
		this.Lines := Map(), this.Bytes := Map()
		this.Ports.Abandon()
		if this.Key is Buffer
			CryptoWipe(this.Key)
		this._Lock("")
		Gone := this.Ports.Delete(), this.Leftover := !Gone, this.Unwritten := false
		for Id in this.Ports.PictureList()
			Gone := this.Ports.PictureDelete(Id) && Gone
		if !Gone
			LoggerError("ClipboardHistory", "A file of the forgotten history could not be deleted.")
		if !this.Ports.KeyForget()
			LoggerWarn("ClipboardHistory", "The key of the forgotten history could not be removed from its store.")
		LoggerInfo("ClipboardHistory", "The clipboard history was forgotten.")
		this.Unlock()
		this.ChangedFn.Call()
	}

	/**
	 * What the page and the menu say of the history.
	 * @returns {Map} ClipboardHistory.Usage's, with stored, whether it is written,
	 *   and reason, why it is not.
	 */
	Usage() {
		Usage := this.History.Usage()
		Usage["stored"] := this.Key ? true : false
		Usage["reason"] := this.Reason
		return Usage
	}
}

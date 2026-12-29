; clipboard/engine/watcher.ahk

; ==============================================================================
; MODULE: Clipboard Watcher
; DESCRIPTION:
; Tells the clipboard history what the user copied. Windows announces every
; change of the clipboard; the watcher notes at once where the copy was made,
; then reads it a moment later, outside the notification.
;
; FEATURES & RATIONALE:
; 1. Never what must not be kept: a copy its application excludes from clipboard
;    monitors, one made while a password manager or a window of the driver is in
;    front, or by one of their processes, and anything the driver puts on the
;    clipboard itself.
; 2. The place is the one of the notification, the content the one of the read.
;    When the clipboard changed in between, the read waits for the notification
;    of that change instead of keeping a copy under the wrong place.
; 3. Neither a reader that holds the clipboard nor a large picture stops the
;    keyboard: a refused read is tried again by timer, and a bitmap becomes a
;    PNG band by band.
; ==============================================================================

#Requires AutoHotkey v2.0

; Readers woken by a change hold the clipboard for some milliseconds, and an
; application may write it twice in a row.
global CLIPBOARD_WATCHER_MOST_TRIES := 20

/**
 * Whether the window in front, and the one that owns the clipboard, may be
 * watched, and where the copy was made.
 * @returns {Map|String} { app, label, locked, password, private }, or "" when
 *   nothing copied there is ever kept.
 */
ClipboardWatch_Place() {
	global MF_PRIVATE_TITLE_PATTERNS
	if SFD_IsInputDesktopLocked()
		return ""
	Hwnd := WIGetForegroundHwnd()
	App := Hwnd ? WIGetProcessName(Hwnd) : ""
	Owner := CB_OwnerWindow()
	if (Hwnd && WMHandleOwnedByThisProcess(Hwnd)) || SFD_IsSecureApp(App)
			|| (Owner && SFD_IsSecureApp(WIGetProcessName(Owner)))
		return ""
	Title := Hwnd ? WMGetTitle(Hwnd) : "", Private := false
	for Pattern in MF_PRIVATE_TITLE_PATTERNS {
		if RegExMatch(Title, Pattern)
			Private := true
	}
	return Map("app", App, "label", ClipboardWatch_Label(Hwnd, App), "locked", false,
		"password", SFD_WithholdsExpansion() ? true : false, "private", Private)
}

/**
 * The name of an application as Windows shows it, or its file's without a
 * description. Read once for each application.
 * @param {Integer} Hwnd One of its windows, 0 when there is none.
 * @param {String} App Its file.
 * @returns {String}
 */
ClipboardWatch_Label(Hwnd, App) {
	static Labels := Map()
	if App == ""
		return ""
	if !Labels.Has(App) {
		Label := ""
		try Label := AppPicker_FileDescription(WinGetProcessPath("ahk_id " . Hwnd))
		catch as Err
			LoggerDebug("ClipboardHistory", "An application has no readable name: {1}.", Err.Message)
		Labels[App] := Label != "" ? Label : RegExReplace(App, "i)\.exe$")
	}
	return Labels[App]
}

/**
 * The watcher of one history.
 */
class ClipboardWatcher {
	; The name of this observer of the driver's own clipboard changes.
	static Observer := "clipboard_history"

	/** @param {ClipboardHistoryService} Service What the copies are given to. */
	__New(Service) {
		this.Service := Service
		this.Change := ObjBindMethod(this, "OnChange")
		this.ReadTurn := ObjBindMethod(this, "Read")
		this.EncodeTurn := ObjBindMethod(this, "Encode")
		this.Place := "", this.Sequence := 0, this.Tries := 0
		; The service's generation at the notification: what was copied before
		; everything was forgotten is not kept after it.
		this.Generation := 0
		; The bitmaps being turned into PNGs, the oldest first: { encoder, place, generation }.
		this.Encoding := []
	}

	/** Starts hearing the clipboard; what it holds now was copied before. */
	Start() {
		CB_OpenOwnedObserver(ClipboardWatcher.Observer)
		CB_Listen(this.Change)
	}

	/** Stops hearing it, and lets go of what was being read. */
	Stop() {
		CB_Listen(this.Change, 0)
		CB_CloseOwnedObserver(ClipboardWatcher.Observer)
		TimerSetCallback(this.ReadTurn, 0), TimerSetCallback(this.EncodeTurn, 0)
		this.Place := "", this.Encoding := []
	}

	/**
	 * One change of the clipboard.
	 * @param {Integer} Kind OnClipboardChange's: 0 when it was emptied.
	 */
	OnChange(Kind) {
		; Counted before anything else: the next change must meet its own record.
		Own := CB_ConsumeOwnedChangeFor(ClipboardWatcher.Observer)
		this.Place := ""
		TimerSetCallback(this.ReadTurn, 0)
		if Own || !Kind || A_IsSuspended || !this.Service.Enabled || CB_IsOwnContent()
			return
		Place := ClipboardWatch_Place()
		if !(Place is Map) || !this.Service.History.Takes(Place)
			return
		this.Place := Place, this.Sequence := CB_GetSequenceNumber(), this.Tries := 0
		this.Generation := this.Service.Generation
		TimerSetCallback(this.ReadTurn, -TimingsGet("adapters", "clipboard_history_settle_ms"))
	}

	; Tries the read again, for a while.
	_Again() {
		global CLIPBOARD_WATCHER_MOST_TRIES
		this.Tries += 1
		if this.Tries < CLIPBOARD_WATCHER_MOST_TRIES
			return TimerSetCallback(this.ReadTurn, -TimingsGet("adapters", "clipboard_history_settle_ms"))
		this.Place := ""
		LoggerWarn("ClipboardHistory", "A copy was not kept: the clipboard stayed busy.")
	}

	/** Reads the copy that was announced. */
	Read() {
		if !(this.Place is Map)
			return
		Sequence := CB_GetSequenceNumber()
		if Sequence != this.Sequence {
			; The notification of the later change comes before the next turn.
			this.Sequence := Sequence
			return this._Again()
		}
		if CB_IsOwnContent() || this.Generation != this.Service.Generation {
			this.Place := ""
			return
		}
		Settings := this.Service.History.Settings
		Found := CB_TakeCopied(Settings["longest"] * 2 + 1, Settings["pictures"] ? TimingsGet("limits", "clipboard_picture_bytes") : 0)
		if !(Found is Map)
			return this._Again()
		Place := this.Place, this.Place := ""
		; The field in front may have been read as a password one since.
		if SFD_WithholdsExpansion()
			Place["password"] := true
		switch Found["kind"] {
			case "text": this.Service.Copied(Found["text"], Place)
			case "png": this.Service.CopiedPicture("image/png", Found["bytes"], Place)
			case "bitmap":
				try this.Encoding.Push({ encoder: ClipboardPngEncoder(Found["bytes"]), place: Place,
					generation: this.Generation })
				catch as Err {
					LoggerWarn("ClipboardHistory", "A copied bitmap could not be read: {1}.", Err.Message)
					return
				}
				TimerSetCallback(this.EncodeTurn, -TimingsGet("adapters", "clipboard_history_slice_pause_ms"))
		}
	}

	/** Encodes one band of the oldest copied bitmap. */
	Encode() {
		if !this.Encoding.Length
			return
		Job := this.Encoding[1], Png := 0, Over := Job.generation != this.Service.Generation
		try Png := Over ? 0 : Job.encoder.Next()
		catch as Err {
			LoggerWarn("ClipboardHistory", "A copied bitmap could not be turned into a PNG: {1}.", Err.Message)
			Over := true
		}
		if Over || Png
			this.Encoding.RemoveAt(1)
		if this.Encoding.Length
			TimerSetCallback(this.EncodeTurn, -TimingsGet("adapters", "clipboard_history_slice_pause_ms"))
		if Png
			this.Service.CopiedPicture("image/png", Png, Job.place)
	}
}

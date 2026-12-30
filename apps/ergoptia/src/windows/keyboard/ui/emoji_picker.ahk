; keyboard/ui/emoji_picker.ahk

; ==============================================================================
; MODULE: Emoji Picker Window
; DESCRIPTION:
; The emoji picker on Windows: the shared page (_shared/ui/emoji_picker) in a
; WebView2 window. The emoji picked is typed into the window the user came
; from, once the picker closed and that window is active again. The macOS and
; Linux hosts answer the same messages through
; _shared/keyboard/engine/emoji_picker_session.lua; this port keeps the same
; state file and the same admissions, held to it by the vectors
; _shared/tests/corpus/emoji_picker/session_vectors.json.
; ==============================================================================

#Include %A_LineFile%\..\..\..\core\ui\engine\webview\availability.ahk
#Include %A_LineFile%\..\..\..\core\ui\engine\webview\utils.ahk

global EMOJI_PICKER_STATE_VERSION := 1
; The skin tones of Unicode; 0 is none.
global EMOJI_PICKER_LAST_TONE := 5
; An emoji holds no ASCII, but for the digit or the sign a keycap starts with.
global EMOJI_PICKER_SHAPE := "^[0-9#*]?[^\x00-\x7F]+\z"

/**
 * Whether a value has the shape of one emoji.
 * @param {Any} Text
 * @returns {Boolean}
 */
EmojiPicker_IsEmoji(Text) {
	return (Text is String) && StrLen(Text) <= TimingsGet("ui", "emoji_picker_emoji_length")
		&& RegExMatch(Text, EMOJI_PICKER_SHAPE) > 0
}

/**
 * Whether a value is a skin tone.
 * @param {Any} Tone
 * @returns {Boolean}
 */
EmojiPicker_IsTone(Tone) {
	return (Tone is Integer) && Tone >= 0 && Tone <= EMOJI_PICKER_LAST_TONE
}

/**
 * The recent emojis, when they are a list the host may keep.
 * @param {Any} Recents
 * @returns {Array|String} The kept list, or "" when malformed.
 */
EmojiPicker_AdmittedRecents(Recents) {
	if !(Recents is Array) || Recents.Length > TimingsGet("ui", "emoji_picker_recents")
		return ""
	for Emoji in Recents
		if !EmojiPicker_IsEmoji(Emoji)
			return ""
	return Recents.Clone()
}

/**
 * The state a file holds.
 * @param {String} Text The content of the state file, "" without one.
 * @returns {Map} { recents, tone }, empty for a file that does not hold one.
 */
EmojiPicker_DecodeState(Text) {
	Empty := Map("recents", [], "tone", 0)
	if Text == ""
		return Empty
	try Root := JsonParse(Text)
	catch
		Root := ""
	if (Root is Map) && Root.Get("version", "") == EMOJI_PICKER_STATE_VERSION {
		Recents := EmojiPicker_AdmittedRecents(Root.Get("recents", ""))
		if (Recents is Array) && EmojiPicker_IsTone(Root.Get("tone", ""))
			return Map("recents", Recents, "tone", Root["tone"])
	}
	LoggerWarn("EmojiPicker", "The emoji picker's state file does not read: it starts without recent emojis.")
	return Empty
}

/**
 * The content of the state file.
 * @param {Map} State { recents, tone }
 * @returns {String}
 */
EmojiPicker_EncodeState(State) {
	return "{" . JsonStringLiteral("version") . ":" . EMOJI_PICKER_STATE_VERSION . "," . _EmojiPicker_Members(State) . "}`n"
}

; The members « recents » and « tone » of a JSON object.
_EmojiPicker_Members(State) {
	List := ""
	for Emoji in State["recents"]
		List .= (List == "" ? "" : ",") . JsonStringLiteral(Emoji)
	return JsonStringLiteral("recents") . ":[" . List . "]," . JsonStringLiteral("tone") . ":" . State["tone"]
}

/**
 * The page contract of one emoji picker window.
 */
class EmojiPickerSession {
	static Sequence := 0
	Closed := false
	Busy := false
	Kept := 0

	/**
	 * @param {Map} Ports Func values: read_state () => the state file's text or "";
	 *   write_state (Text) => written; names () => the text of the emojis' names in
	 *   the user's language; insert (Emoji) => committed: typed where the user was,
	 *   once the window closed.
	 */
	__New(Ports) {
		for Name in ["read_state", "write_state", "names", "insert"]
			if !(Ports is Map) || !Ports.Has(Name) || !HasMethod(Ports[Name], "Call")
				throw TypeError("The emoji picker needs its " . Name . " port.")
		EmojiPickerSession.Sequence += 1
		this.Token := "emoji-picker-" . EmojiPickerSession.Sequence
		this.Ports := Ports
	}

	/**
	 * Handles one page message.
	 * @param {String|Map} Message "ready", or { action: pick|tone|close, session, emoji?, recents?, tone? }.
	 * @returns {Map} { reply: the page state as JSON or "", close: whether the window closes }.
	 */
	Handle(Message) {
		if this.Closed || this.Busy
			return this.Answer()
		if (Message is String) {
			if Message != "ready"
				return this.Answer()
			this.Kept := EmojiPicker_DecodeState(this.Ports["read_state"].Call())
			return this.Answer(this.Json(""))
		}
		if !(Message is Map)
			return this.Answer()
		Action := Message.Get("action", ""), Token := Message.Get("session", "")
		; The page may close before its state arrived: it has no token yet.
		if Action == "close" && (Token == this.Token || Token == "") {
			this.Closed := true
			return this.Answer("", true)
		}
		if Token !== this.Token || !(this.Kept is Map)
			return this.Answer()
		if Action == "pick"
			return this.Pick(Message)
		return Action == "tone" ? this.ChooseTone(Message) : this.Answer()
	}

	/** What the host carries out: the state to send, and whether the window closes. */
	Answer(Reply := "", Close := false) => Map("reply", Reply, "close", Close)

	/**
	 * Types the emoji picked, then keeps the recent ones: a list that could not be
	 * written costs less than an emoji that was not typed.
	 * @param {Map} Message { emoji, recents }
	 * @returns {Map} As Handle.
	 */
	Pick(Message) {
		Emoji := Message.Get("emoji", ""), Recents := EmojiPicker_AdmittedRecents(Message.Get("recents", ""))
		if !(Recents is Array) || !EmojiPicker_IsEmoji(Emoji)
			return this.Answer()
		this.Busy := true
		try Committed := this.Ports["insert"].Call(Emoji)
		finally this.Busy := false
		if Committed != true
			return this.Answer(this.Json("emoji_picker.refused"))
		this.Keep(Map("recents", Recents, "tone", this.Kept["tone"]))
		this.Closed := true
		return this.Answer("", true)
	}

	/**
	 * Keeps the skin tone chosen for all.
	 * @param {Map} Message { tone }
	 * @returns {Map} As Handle.
	 */
	ChooseTone(Message) {
		Tone := Message.Get("tone", "")
		if !EmojiPicker_IsTone(Tone) || this.Keep(Map("recents", this.Kept["recents"], "tone", Tone))
			return this.Answer()
		return this.Answer(this.Json("emoji_picker.tone_refused"))
	}

	/**
	 * Keeps a new state once the file has it.
	 * @param {Map} State { recents, tone }
	 * @returns {Boolean} Whether it is written.
	 */
	Keep(State) {
		if this.Ports["write_state"].Call(EmojiPicker_EncodeState(State)) != true {
			LoggerWarn("EmojiPicker", "The emoji picker's state file could not be written.")
			return false
		}
		this.Kept := State
		return true
	}

	/** Ends the session: later messages are refused. */
	Close() {
		this.Closed := true
	}

	/**
	 * The state the page receives, as JSON.
	 * @param {String} Notice A locale key the page announces, or "".
	 * @returns {String}
	 */
	Json(Notice) {
		return "{" . JsonStringLiteral("session") . ":" . JsonStringLiteral(this.Token)
			. "," . _EmojiPicker_Members(this.Kept)
			. "," . JsonStringLiteral("most") . ":" . TimingsGet("ui", "emoji_picker_recents")
			. "," . JsonStringLiteral("names") . ":" . JsonStringLiteral(this.Ports["names"].Call())
			. (Notice == "" ? "" : "," . JsonStringLiteral("notice") . ":" . JsonStringLiteral(Notice)) . "}"
	}
}

_EmojiPicker_StatePath() => AppFoldersRoot() . Identifiers.EmojiPicker.STATE_FILE

; The names of the emojis in the user's language.
_EmojiPicker_Names() => FSReadStrict(_SharedDir . "\ui\emoji_picker\data\locales\" . I18nGetLocale() . ".txt")

; The state file's text, "" without one.
_EmojiPicker_ReadState() {
	Path := _EmojiPicker_StatePath()
	return FileExist(Path) ? FSRead(Path) || "" : ""
}

/**
 * Opens the emoji picker, or brings forward the one already open.
 * @param {Func} OpenFn Test seam: OpenFn(Opts) with WebViewHost.TryOpen's result.
 * @returns {Boolean} Whether a window is open.
 */
EmojiPicker_Open(OpenFn := 0) {
	if !HasMethod(OpenFn, "Call")
		OpenFn := (Opts) => WebViewHost.TryOpen("emoji_picker", Opts)
	; The window the user typed in, retained before the picker takes the focus.
	Previous := WIGetForegroundHwnd()
	Session := EmojiPickerSession(Map(
		"read_state", _EmojiPicker_ReadState,
		"write_state", (Text) => FSWrite(_EmojiPicker_StatePath(), Text),
		"names", _EmojiPicker_Names,
		"insert", (Emoji) => _EmojiPicker_InsertLater(Previous, Emoji)))
	LoggerInfo("EmojiPicker", "Opening the emoji picker.")
	Host := OpenFn.Call(Map("RunsWhilePaused", true,
		"OnReady", (ReadyHost) => EmojiPicker_Deliver(ReadyHost, Session, "ready"),
		"OnMessage", (MessageHost, Message) => EmojiPicker_Deliver(MessageHost, Session, Message)))
	return IsObject(Host)
}

/**
 * Hands one page message to its session and carries out the answer.
 * @param {Object} Host The window's WebViewHost.
 * @param {EmojiPickerSession} Session
 * @param {String|Map} Message
 */
EmojiPicker_Deliver(Host, Session, Message) {
	Result := Session.Handle(Message)
	if Result["close"] {
		Host.Close()
		LoggerInfo("EmojiPicker", "Emoji picker window closed.")
		return
	}
	if Result["reply"] != ""
		Host.Eval("window.receiveEmojiPicker(" . Result["reply"] . ")")
}

; Types an emoji into the window the picker was opened from, once it is active
; again: the picker has closed by then.
_EmojiPicker_InsertLater(Previous, Emoji) {
	if !Previous || !WMHandleExists(Previous) {
		LoggerWarn("EmojiPicker", "Insertion refused: the window the picker was opened from is gone.")
		return false
	}
	TimerSetCallback(_EmojiPicker_Insert.Bind(Previous, Emoji), -TimingsGet("ui", "hotstring_palette_insert_delay_ms"))
	return true
}

; Types the emoji in the window the user came from.
_EmojiPicker_Insert(Previous, Emoji) {
	if !_HSP_ActivatePrevious(Previous)
		return
	LoggerInfo("EmojiPicker", "Typing the emoji picked.")
	SendFinalResult(Emoji, true, true)
}

; clipboard/ui/clipboard_history.ahk

; ==============================================================================
; MODULE: Clipboard History Window (Windows)
; DESCRIPTION:
; The window that lists what was copied: the shared page
; (_shared/ui/clipboard_history) in a WebView2 window, and the menu of its
; settings. The page chooses and shows; the service owns the copies, and this
; host pastes, copies and closes. The macOS and Linux hosts answer the same
; messages through _shared/clipboard/engine/page_session.lua
; (design page clipboard-history.md).
;
; FEATURES & RATIONALE:
; 1. A session is one window: a message with another token is refused.
; 2. The page holds at most the beginning of a long copy: it asks for a whole
;    one by its id, and only a part or a cleaned link comes back as text.
; 3. A locked session is given nothing: the window closes.
; ==============================================================================

#Requires AutoHotkey v2.0






; ===================================
; ===================================
; ======= 1/ The page's state =======
; ===================================
; ===================================

; One "key":"text", "key":number or "key":true JSON pair.
_ClipboardPage_Text(Key, Value) => '"' . Key . '":' . JsonStringLiteral(Value)
_ClipboardPage_Number(Key, Value) => '"' . Key . '":' . Value
_ClipboardPage_Flag(Key, Value) => '"' . Key . '":' . (Value ? "true" : "false")

; One copy as the page shows it.
_ClipboardPage_Clip(Clip, MostText) {
	Json := "{" . _ClipboardPage_Number("id", Clip.id) . "," . _ClipboardPage_Number("at", Clip.at)
		. "," . _ClipboardPage_Flag("pinned", Clip.pinned) . "," . _ClipboardPage_Text("name", Clip.name)
		. "," . _ClipboardPage_Text("group", Clip.group) . "," . _ClipboardPage_Number("rank", Clip.rank)
		. "," . _ClipboardPage_Flag("sensitive", Clip.sensitive) . "," . _ClipboardPage_Text("app", Clip.app)
		. "," . _ClipboardPage_Text("label", Clip.label) . "," . _ClipboardPage_Number("length", Clip.length)
		. "," . _ClipboardPage_Text("text", Clip.length > MostText ? ClipboardHistory_Head(Clip.text, MostText) : Clip.text)
	if Clip.picture
		Json .= ',"picture":{' . _ClipboardPage_Text("mime", Clip.picture.mime) . ","
			. _ClipboardPage_Number("bytes", Clip.picture.bytes) . "}"
	return Json . "}"
}





; ==============================
; ==============================
; ======= 2/ One session =======
; ==============================
; ==============================

/**
 * The page contract of one window.
 */
class ClipboardHistorySession {
	static Sequence := 0

	/**
	 * @param {Map} Ports service: the ClipboardHistoryService; rules: clipboard.json
	 *   as written; partsUpTo: the longest text the page is given; clean: whether
	 *   links lose their trackers; locked() => Boolean; paste(Content) and
	 *   copy(Content) => committed, with Content { text } or { picture: Buffer };
	 *   send(Json), for an answer that comes later; cancel().
	 */
	__New(Ports) {
		; A port left out throws here, not at the first message.
		this.Ports := Map("service", Ports["service"], "rules", Ports["rules"], "partsUpTo", Ports["partsUpTo"],
			"clean", Ports["clean"], "locked", Ports["locked"], "paste", Ports["paste"], "copy", Ports["copy"],
			"send", Ports["send"], "cancel", Ports["cancel"])
		ClipboardHistorySession.Sequence += 1
		this.Token := "clipboard_history-" . ClipboardHistorySession.Sequence
		this.Closed := false
	}

	/**
	 * The state the page receives.
	 * @param {String} Notice The locale key of a sentence to say, or "".
	 * @param {Boolean} WithRules The page reads its own rules from the same file, handed once.
	 * @returns {String} JSON.
	 */
	State(Notice := "", WithRules := false) {
		Service := this.Ports["service"], Clips := "", Usage := Service.Usage()
		for Clip in Service.History.Clips
			Clips .= (A_Index == 1 ? "" : ",") . _ClipboardPage_Clip(Clip, this.Ports["partsUpTo"])
		return "{" . _ClipboardPage_Text("session", this.Token) . ',"clips":[' . Clips . '],"usage":{'
			. _ClipboardPage_Number("count", Usage["count"]) . "," . _ClipboardPage_Number("letters", Usage["letters"])
			. "," . _ClipboardPage_Number("pictures", Usage["pictures"]) . "," . _ClipboardPage_Number("bytes", Usage["bytes"])
			. "," . _ClipboardPage_Flag("stored", Usage["stored"])
			. (Usage["reason"] == "" ? "" : "," . _ClipboardPage_Text("reason", Usage["reason"])) . "},"
			. _ClipboardPage_Flag("clean", this.Ports["clean"]) . "," . _ClipboardPage_Number("undo", Service.Undo.Length)
			. ',"keys":{' . _ClipboardPage_Text("modifier", "ctrl") . "," . _ClipboardPage_Text("modifier_label", HSP_MODIFIER_LABEL)
			. "}" . (Notice == "" ? "" : "," . _ClipboardPage_Text("notice", Notice))
			. (WithRules ? ',"rules":' . this.Ports["rules"] : "") . "}"
	}

	; An answer: the state to push to the page, and whether the host closes the window.
	static Answer(Reply := "", Close := false) => Map("reply", Reply, "close", Close)

	/**
	 * Handles one page message.
	 * @param {String|Map} Message "ready", or { action, session, … }.
	 * @returns {Map} { reply: JSON or "", close: Boolean }.
	 */
	Handle(Message) {
		if this.Closed
			return ClipboardHistorySession.Answer()
		if this.Ports["locked"].Call() {
			this.Closed := true
			return ClipboardHistorySession.Answer(, true)
		}
		Service := this.Ports["service"]
		if (Message is String) && Message == "ready" {
			Service.Unlock(), Service.Tidy()
			return ClipboardHistorySession.Answer(this.State(, true))
		}
		if !(Message is Map)
			return ClipboardHistorySession.Answer()
		Action := Message.Get("action", ""), Token := Message.Get("session", "")
		if !(Action is String) || !(Token is String)
			return ClipboardHistorySession.Answer()
		; The page may close before its first state arrived: it has no token yet.
		if Action == "cancel" && (Token == this.Token || Token == "") {
			this.Closed := true
			return ClipboardHistorySession.Answer(, true)
		}
		if Token !== this.Token
			return ClipboardHistorySession.Answer()
		switch Action, true {
			case "paste", "copy": return this._Give(Message, Action)
			case "picture": return this._ShowPicture(Message)
			case "patch": Service.Patch(Message.Get("id", 0), this._Changes(Message))
			case "remove":
				if !(Message.Get("ids", 0) is Array)
					return ClipboardHistorySession.Answer()
				Service.Remove(this._Ids(Message["ids"]))
			case "clear": Service.Clear()
			case "undo": Service.Restore()
			case "forget":
				Service.Forget()
				return ClipboardHistorySession.Answer(this.State("clipboard_history.forgotten"))
			default: return ClipboardHistorySession.Answer()
		}
		return ClipboardHistorySession.Answer(this.State())
	}

	; The ids of a message that are numbers.
	_Ids(Told) {
		Ids := []
		for Id in Told {
			if Id is Integer
				Ids.Push(Id)
		}
		return Ids
	}

	; The changes a message may ask of a copy.
	_Changes(Message) {
		Changes := Map()
		if Message.Get("pinned", "") is Integer
			Changes["pinned"] := Message["pinned"]
		for Name in ["name", "group"] {
			if Message.Get(Name, 0) is String
				Changes[Name] := Message[Name]
		}
		return Changes
	}

	; What the chosen copies are together, once every one is still there.
	; @param {Func} Done Receives { text } or { picture }, or 0.
	_Content(Message, Done) {
		Items := Message.Get("items", 0), Join := Message.Get("join", 0), Text := ""
		if !(Items is Array) || !Items.Length || !(Join is String)
			return Done.Call(0)
		for Item in Items {
			if !(Item is Map)
				return Done.Call(0)
			Piece := Item.Get("text", 0)
			if !(Piece is String) {
				Clip := this.Ports["service"].History.Find(Item.Get("id", 0))
				if !Clip
					return Done.Call(0)
				if Clip.picture {
					; A picture is given alone: no text can join it to another.
					if Items.Length > 1
						return Done.Call(0)
					return this.Ports["service"].Picture(Clip.id, (Bytes) => Done.Call(Bytes ? { picture: Bytes } : 0))
				}
				Piece := Clip.text
			}
			Text .= (A_Index == 1 ? "" : Join) . Piece
		}
		Done.Call({ text: Text })
	}

	; Pastes or copies, then closes the window.
	_Give(Message, Action) {
		Waiting := true
		Given(Content) {
			if this.Closed
				return
			if !Content || this.Ports[Action].Call(Content) != true {
				this.Ports["send"].Call(this.State("clipboard_history.refused"))
				return
			}
			this.Closed := true
			; An answer that comes later (a picture read from the disk) closes the window itself.
			if !Waiting
				this.Ports["cancel"].Call()
		}
		this._Content(Message, Given)
		Waiting := false
		return ClipboardHistorySession.Answer(, this.Closed)
	}

	_ShowPicture(Message) {
		Id := Message.Get("id", 0), Clip := this.Ports["service"].History.Find(Id)
		if Clip && Clip.picture {
			Mime := Clip.picture.mime
			this.Ports["service"].Picture(Id, (Bytes) => this._SendPicture(Id, Mime, Bytes))
		}
		return ClipboardHistorySession.Answer()
	}

	_SendPicture(Id, Mime, Bytes) {
		if this.Closed || this.Ports["locked"].Call()
			return
		Url := Bytes ? "data:" . Mime . ";base64," . CryptoBase64Encode(Bytes) : ""
		this.Ports["send"].Call("{" . _ClipboardPage_Text("session", this.Token) . ',"picture":{'
			. _ClipboardPage_Number("id", Id) . "," . _ClipboardPage_Text("url", Url) . "}}")
	}

	/** Ends the session: later messages are refused, and what was removed is gone. */
	Close() {
		this.Closed := true
		this.Ports["service"].Settle()
	}
}





; =============================
; =============================
; ======= 3/ The window =======
; =============================
; =============================

/**
 * The window open now, if any.
 */
class ClipboardHistoryWindow {
	static Host := 0

	/** Closes it; nothing when none is open. */
	static Close() {
		Host := ClipboardHistoryWindow.Host
		ClipboardHistoryWindow.Host := 0
		if Host
			Host.Close()
	}

	/** Gives the page a state, when the window is still there. */
	static Send(Json) {
		if ClipboardHistoryWindow.Host
			ClipboardHistoryWindow.Host.Eval("window.receiveClipboardHistory(" . Json . ")")
	}
}

/**
 * Opens the clipboard history, or brings forward the window already open.
 * @param {Func} OpenFn Test seam: OpenFn(Opts) with WebViewHost.TryOpen's result.
 * @returns {Boolean} Whether a window is open.
 */
ClipboardHistory_Open(OpenFn := 0) {
	Runtime := ClipboardHistoryRuntime
	if !Runtime.Service {
		LoggerWarn("ClipboardHistory", "The window was asked for before the history started.")
		return false
	}
	if SFD_IsInputDesktopLocked()
		return false
	if !HasMethod(OpenFn, "Call")
		OpenFn := (Opts) => WebViewHost.TryOpen("clipboard_history", Opts)
	; The window the user came from, retained before this one takes the focus.
	Previous := WIGetForegroundHwnd()
	Session := ClipboardHistorySession(Map(
		"service", Runtime.Service, "rules", Runtime.RulesJson, "partsUpTo", JsonParseShared("clipboard_history",
			Runtime.RulesJson)["partsUpTo"], "clean", Runtime.Clean,
		"locked", SFD_IsInputDesktopLocked,
		"paste", (Content) => _ClipboardHistory_PasteLater(Previous, Content),
		"copy", _ClipboardHistory_CopyBack,
		"send", (Json) => ClipboardHistoryWindow.Send(Json),
		"cancel", () => ClipboardHistoryWindow.Close()))
	LoggerInfo("ClipboardHistory", "Opening the clipboard history.")
	; It opens while the driver is paused, as the hotstring palette does (EDD-1).
	Host := OpenFn.Call(Map("RunsWhilePaused", true,
		"OnReady", (ReadyHost) => ClipboardHistory_Deliver(ReadyHost, Session, "ready"),
		"OnMessage", (MessageHost, Message) => ClipboardHistory_Deliver(MessageHost, Session, Message),
		"OnClosed", (*) => (ClipboardHistoryWindow.Host := 0, Session.Close())))
	if IsObject(Host)
		ClipboardHistoryWindow.Host := Host
	return IsObject(Host)
}

/**
 * Hands one page message to its session and carries out the answer.
 * @param {Object} Host The window's WebViewHost.
 * @param {ClipboardHistorySession} Session
 * @param {String|Map} Message
 */
ClipboardHistory_Deliver(Host, Session, Message) {
	ClipboardHistoryWindow.Host := Host
	Result := Session.Handle(Message)
	if Result["reply"] != ""
		ClipboardHistoryWindow.Send(Result["reply"])
	if Result["close"] {
		ClipboardHistoryWindow.Close()
		LoggerInfo("ClipboardHistory", "Clipboard history window closed.")
	}
}

; Puts what was chosen on the clipboard.
; @param Content {Object} { text } or { picture }.
; @returns {Boolean}
_ClipboardHistory_CopyBack(Content) {
	if Content.HasOwnProp("text")
		return CB_Write(Content.text) ? true : false
	try Dib := ClipboardCodec_Dib(Content.picture)
	catch as Err {
		LoggerWarn("ClipboardHistory", "A kept picture could not be read: {1}.", Err.Message)
		return false
	}
	return CB_WritePicture(Content.picture, Dib)
}

; Pastes into the window the user came from, once it is active again: this
; window has closed by then.
_ClipboardHistory_PasteLater(Previous, Content) {
	if !Previous || !WMHandleExists(Previous) {
		LoggerWarn("ClipboardHistory", "Paste refused: the window the history was opened from is gone.")
		return false
	}
	TimerSetCallback(() => _ClipboardHistory_Paste(Previous, Content),
		-TimingsGet("ui", "hotstring_palette_insert_delay_ms"))
	return true
}

_ClipboardHistory_Paste(Previous, Content) {
	if !_HSP_ActivatePrevious(Previous)
		return
	LoggerInfo("ClipboardHistory", "Pasting what was chosen in the clipboard history.")
	if Content.HasOwnProp("text") {
		TextSend(Content.text, 0, _ClipboardHistory_Pasted)
		return
	}
	; The picture stays on the clipboard: only the application knows when it has read it.
	if _ClipboardHistory_CopyBack(Content)
		TextSender_SendBatch("^v")
}

_ClipboardHistory_Pasted(Ok, Detail := "") {
	if !Ok
		LoggerWarn("ClipboardHistory", "The chosen copy was not pasted: {1}.", Detail)
}





; ===========================
; ===========================
; ======= 4/ The menu =======
; ===========================
; ===========================

; The submenu of the last tray build: { menu, build }, 0 before the first.
global _ClipboardHistoryMenu := 0

/**
 * The « Clipboard history » group of the Shortcuts menu, built at its first open.
 * @returns {Menu}
 */
ClipboardHistory_BuildMenu() {
	global _ClipboardHistoryMenu
	Built := MenuDeferOrBuild(_ClipboardHistory_FillMenu, "clipboard_history_menu")
	_ClipboardHistoryMenu := Built
	return Built
}

_ClipboardHistory_FillMenu(Target) {
	Commands := Map(
		MenuCommand.CLIPBOARD_HISTORY_OPEN, (*) => ClipboardHistory_Open(),
		MenuCommand.CLIPBOARD_HISTORY_FORGET, (*) => ClipboardHistory_AskForget())
	Getters := Map()
	for Command, Path in Map(
			MenuCommand.CLIPBOARD_DAYS, ConfigKey.CLIPBOARD_DAYS,
			MenuCommand.CLIPBOARD_MOST, ConfigKey.CLIPBOARD_MOST,
			MenuCommand.CLIPBOARD_LONGEST, ConfigKey.CLIPBOARD_LONGEST,
			MenuCommand.CLIPBOARD_HEAVIEST, ConfigKey.CLIPBOARD_HEAVIEST,
			MenuCommand.CLIPBOARD_CODE_MINUTES, ConfigKey.CLIPBOARD_CODE_MINUTES,
			MenuCommand.CLIPBOARD_SENSITIVE_MINUTES, ConfigKey.CLIPBOARD_SENSITIVE_MINUTES,
			MenuCommand.CLIPBOARD_PICTURES_MOST, ConfigKey.CLIPBOARD_PICTURES_MOST,
			MenuCommand.CLIPBOARD_PICTURES_DAYS, ConfigKey.CLIPBOARD_PICTURES_DAYS,
			MenuCommand.CLIPBOARD_PICTURE_MEGABYTES, ConfigKey.CLIPBOARD_PICTURE_MEGABYTES,
			MenuCommand.CLIPBOARD_PICTURES_MEGABYTES, ConfigKey.CLIPBOARD_PICTURES_MEGABYTES) {
		Commands[Command] := _ClipboardHistory_Choose.Bind(Path)
		Getters[Path] := _ClipboardHistory_Setting.Bind(Path)
	}
	return MenuRenderer_Build("clipboard_history_menu", "Shortcuts", "", "",
		Map("clipboard_history_usage", ClipboardHistory_UsageRows), Commands, Getters, Target)
}

_ClipboardHistory_Choose(Path, Value, *) => ClipboardHistory_StoreChoice(Path, Value)

/**
 * The line that says what the history holds.
 * @returns {Array} One grayed row.
 */
ClipboardHistory_UsageRows(*) {
	Service := ClipboardHistoryRuntime.Service
	Usage := Service ? Service.Usage() : Map("count", 0, "letters", 0, "bytes", 0)
	return [Map("label", ClipboardHistory_UsageText(Usage, t("menu.clipboard_history.usage")), "disabled", true)]
}

/**
 * The menu says how much is kept: once built, it is built again at its next
 * open. An open menu is left as it is.
 */
ClipboardHistory_MenuStale() {
	global _ClipboardHistoryMenu
	if _ClipboardHistoryMenu && !WIThreadInMenuMode()
		MenuDeferred_Rearm(_ClipboardHistoryMenu, _ClipboardHistory_FillMenu, "clipboard_history_menu")
}

/**
 * Forgets everything once the user confirmed it.
 * @returns {Boolean} Whether it was forgotten.
 */
ClipboardHistory_AskForget() {
	Service := ClipboardHistoryRuntime.Service
	if !Service || Ui_MsgBox(t("clipboard_history.forget_question"), t("clipboard_history.title"),
			"YesNo Default2 Icon!") != "Yes" ; system-api: MsgBox options
		return false
	ClipboardHistoryWindow.Close()
	Service.Forget()
	return true
}

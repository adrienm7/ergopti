;  hotstrings/ui/hotstring_palette.ahk

; ==============================================================================
; MODULE: Hotstring Palette Window
; DESCRIPTION:
; The quick search over the user's hotstrings on Windows: the shared page
; (_shared/ui/hotstring_palette) in a WebView2 window. The page lists the live
; hotstrings; a chosen one is typed into the window the user came from, once
; the palette closed and that window is active again. New and Edit open the
; personal editor on the hotstring; « pause 15 » pauses for that long. The
; macOS and Linux hosts answer the same messages through
; _shared/hotstrings/engine/catalogue/palette_session.lua, whose limits and
; « Share » line this port keeps (pinned by the palette limits
; single-source test and the shared
; vectors _shared/tests/corpus/hotstring_palette/share_vectors.json).
; ==============================================================================

#Include %A_LineFile%\..\..\..\core\ui\engine\webview\availability.ahk
#Include %A_LineFile%\..\..\..\core\ui\engine\webview\utils.ahk
#Include %A_LineFile%\..\..\..\shortcuts\engine\timed_pause.ahk

; What a private output (personal information) shows in the window.
global HSP_PRIVATE_MASK := "••••••"
; The keys the page binds to 1 to 9: Ctrl on Windows.
global HSP_MODIFIER_LABEL := "Ctrl+"
; The searches the up arrow recalls, for the driver's life.
global _HSP_History := []

/**
 * The line of a personal hotstrings file a shared hotstring is.
 * @param {String} Trigger
 * @param {String} Output
 * @returns {String}
 */
HSP_ShareLine(Trigger, Output) {
	return '"' . TOML_EscapeBasicStringContents(Trigger) . '" = { output = "' . TOML_EscapeBasicStringContents(Output) . '" }'
}

/**
 * The history the page sent, when it is one the host may keep.
 * @param {Any} History
 * @returns {Array|String} The kept list, or "" when malformed.
 */
HSP_AdmittedHistory(History) {
	if !(History is Array) || History.Length > TimingsGet("ui", "hotstring_palette_history_searches")
		return ""
	Kept := []
	for Past in History {
		if !(Past is String) || Past == "" || StrLen(Past) > TimingsGet("ui", "hotstring_palette_history_search_length")
			return ""
		Kept.Push(Past)
	}
	return Kept
}

/**
 * Builds the palette rows from the live hotstrings: one per hotstring (its
 * case and no-break-space variants are left out), a private output masked, and
 * no row for an output that types no text (an action, a template).
 * @param {Map} RegistryByGroup Group -> Array of Specs (HSE_RegistryByGroup).
 * @param {Map} DisabledGroups Group -> true (HSE_DisabledGroups).
 * @returns {Map} { entries: Array of Maps, records: Map id -> Map }.
 */
HSP_BuildCatalogue(RegistryByGroup, DisabledGroups) {
	Entries := [], Records := Map(), Seen := Map()
	for Group, Specs in RegistryByGroup {
		if DisabledGroups.Has(Group)
			continue
		for Spec in Specs {
			; The names _HSE_WithPreviewOutput gives an action and a template entry.
			if Spec.HasOwnProp("EntryAction") || Spec.HasOwnProp("EntryTemplate")
				continue
			Category := Spec.HasOwnProp("Category") ? Spec.Category : Group
			Section := Spec.HasOwnProp("Section") ? Spec.Section : ""
			Trigger := Spec.HasOwnProp("SourceTrigger") && Spec.SourceTrigger != "" ? Spec.SourceTrigger : Spec.Trigger
			Key := Category . Chr(31) . Section . Chr(31) . StrLower(StrReplace(StrReplace(Trigger, Chr(0xA0), " "), Chr(0x202F), " "))
			if Seen.Has(Key)
				continue
			Seen[Key] := Key
			OnlyText := !Spec.HasOwnProp("OnlyText") || Spec.OnlyText
			Typed := !OnlyText && Spec.HasOwnProp("PreviewOutput") ? Spec.PreviewOutput : Spec.PlainRepl
			Private := Spec.HasOwnProp("IsPrivate") && Spec.IsPrivate
			Id := "h" . (Entries.Length + 1)
			Entries.Push(Map("id", Id, "trigger", Trigger, "output", Private ? HSP_PRIVATE_MASK : Typed,
				"category", Category, "category_label", _HSP_CategoryLabel(Category),
				"personal", Category == "personal" || (Spec.HasOwnProp("PersonalSource") && Spec.PersonalSource != "")))
			Records[Id] := Map("trigger", Trigger, "output", Typed, "send", Spec.Repl, "only_text", OnlyText,
				"section", Section, "private", Private)
		}
	}
	return Map("entries", Entries, "records", Records)
}

; The display name of a category, in the user's language.
_HSP_CategoryLabel(Category) {
	Label := I18nLookup("category." . Category)
	return Label != "" ? Label : Category
}

/**
 * The clipboard as the New form may show it: never a password manager's item,
 * which carries the format that tells monitors to skip it.
 * @returns {Map} { text? } or { concealed: true }.
 */
HSP_ClipboardPreview() {
	Reason := ""
	Text := CB_ReadForDisplay(&Reason)
	if Reason == "concealed"
		return Map("concealed", true)
	return Text == "" ? Map() : Map("text", Text)
}

/**
 * The page contract of one palette window.
 */
class HotstringPaletteSession {
	static Sequence := 0
	Closed := false
	Busy := false
	Catalogue := 0
	First := true

	/**
	 * @param {Map} Ports Func values: entries () => Map{entries, records},
	 *   insert(Record), copy(Text), share(Line), edit(Trigger), create(Trigger,
	 *   Output), pause(Minutes), each => committed; clipboard () => Map; keys
	 *   () => Map. Optional "query": the opening filter.
	 */
	__New(Ports) {
		for Name in ["entries", "insert", "copy", "share", "edit", "create", "pause", "clipboard", "keys"]
			if !(Ports is Map) || !Ports.Has(Name) || !HasMethod(Ports[Name], "Call")
				throw TypeError("The hotstring palette needs its " . Name . " port.")
		HotstringPaletteSession.Sequence += 1
		this.Token := "hotstring-palette-" . HotstringPaletteSession.Sequence
		this.Ports := Ports
	}

	/**
	 * Handles one page message.
	 * @param {String|Map} Message "ready", or { action, session, id?, trigger?, output?, minutes?, history? }.
	 * @returns {Map} { reply: the page state as JSON or "", close: whether the window closes }.
	 */
	Handle(Message) {
		global _HSP_History
		Ignored := Map("reply", "", "close", false)
		if this.Closed || this.Busy
			return Ignored
		if (Message is String) {
			if Message != "ready"
				return Ignored
			this.Catalogue := this.Ports["entries"].Call()
			return Map("reply", this.Json(""), "close", false)
		}
		if !(Message is Map)
			return Ignored
		Action := Message.Get("action", ""), Token := Message.Get("session", "")
		History := HSP_AdmittedHistory(Message.Get("history", ""))
		if Action == "cancel" && (Token == this.Token || Token == "") {
			if History is Array
				_HSP_History := History
			this.Closed := true
			return Map("reply", "", "close", true)
		}
		if Token !== this.Token || !(this.Catalogue is Map)
			return Ignored
		if History is Array
			_HSP_History := History
		Records := this.Catalogue["records"]
		if (Action == "insert" || Action == "copy" || Action == "edit" || Action == "share") {
			Id := Message.Get("id", "")
			if !(Id is String) || !Records.Has(Id)
				return Ignored
			Record := Records[Id]
			switch Action {
				case "insert": Committed := this.CallPort("insert", Record)
				case "copy": Committed := this.CallPort("copy", Record["output"])
				case "share": Committed := this.CallPort("share", HSP_ShareLine(Record["trigger"], Record["output"]))
				default: Committed := this.CallPort("edit", Record["trigger"])
			}
		} else if (Action == "pause") {
			Minutes := Message.Get("minutes", "")
			if !TimedPause_Admits(Minutes)
				return Ignored
			Committed := this.CallPort("pause", Minutes)
		} else if (Action == "create") {
			Trigger := Message.Get("trigger", ""), Output := Message.Get("output", "")
			if !(Trigger is String) || !(Output is String) || Trim(Trigger) == "" || Trim(Output, " `t`r`n") == ""
				return Ignored
			Committed := this.CallPort("create", Trim(Trigger), Output)
			if Committed != true
				return Map("reply", this.Json("hotstring_palette.new.refused"), "close", false)
		} else {
			return Ignored
		}
		if Committed == true {
			this.Closed := true
			return Map("reply", "", "close", true)
		}
		return Map("reply", this.Json("hotstring_palette.refused"), "close", false)
	}

	; Runs one port while the session refuses every other message.
	CallPort(Name, Args*) {
		this.Busy := true
		try Committed := this.Ports[Name].Call(Args*)
		finally this.Busy := false
		return Committed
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
		global _HSP_History
		Rows := "", Categories := "", SeenCategory := Map()
		for Entry in this.Catalogue["entries"] {
			Rows .= (Rows == "" ? "" : ",") . "{" . _HSP_Pair("id", Entry["id"]) . "," . _HSP_Pair("trigger", Entry["trigger"])
				. "," . _HSP_Pair("output", Entry["output"]) . "," . _HSP_Pair("category", Entry["category"])
				. "," . _HSP_Pair("category_label", Entry["category_label"])
				. (Entry["personal"] ? "," . JsonStringLiteral("personal") . ":true" : "") . "}"
			if !SeenCategory.Has(Entry["category"]) {
				SeenCategory[Entry["category"]] := Entry["category"]
				Categories .= (Categories == "" ? "" : ",") . "{" . _HSP_Pair("id", Entry["category"]) . ","
					. _HSP_Pair("label", Entry["category_label"]) . "}"
			}
		}
		Keys := this.Ports["keys"].Call()
		Clip := this.Ports["clipboard"].Call()
		ClipJs := Clip.Has("concealed") ? "{" . JsonStringLiteral("concealed") . ":true}"
			: Clip.Has("text") ? "{" . _HSP_Pair("text", Clip["text"]) . "}" : "{}"
		Json := "{" . _HSP_Pair("session", this.Token) . "," . JsonStringLiteral("entries") . ":[" . Rows . "]"
			. "," . JsonStringLiteral("categories") . ":[" . Categories . "]"
			. "," . JsonStringLiteral("keys") . ":{" . _HSP_Pair("modifier", Keys["modifier"]) . ","
			. _HSP_Pair("modifier_label", Keys["modifier_label"]) . "}"
			. "," . JsonStringLiteral("clipboard") . ":" . ClipJs
		if this.First {
			this.First := false
			History := ""
			for Past in _HSP_History
				History .= (History == "" ? "" : ",") . JsonStringLiteral(Past)
			Json .= "," . JsonStringLiteral("history") . ":[" . History . "]"
			if this.Ports.Has("query") && this.Ports["query"] != ""
				Json .= "," . _HSP_Pair("query", this.Ports["query"])
		}
		if Notice != ""
			Json .= "," . _HSP_Pair("notice", Notice)
		return Json . "}"
	}
}

; One "key":"value" JSON pair.
_HSP_Pair(Key, Value) {
	return JsonStringLiteral(Key) . ":" . JsonStringLiteral(String(Value))
}

/**
 * The hotstrings the palette lists now.
 * @returns {Map} { entries, records } from HSP_BuildCatalogue.
 */
HotstringPalette_Catalogue() {
	global HSE_RegistryByGroup, HSE_DisabledGroups
	return HSP_BuildCatalogue(HSE_RegistryByGroup, HSE_DisabledGroups)
}

; The ports of one palette session, for the window the user typed in.
_HSP_Ports(Previous, Query) {
	return Map(
		"entries", HotstringPalette_Catalogue,
		"insert", (Record) => _HSP_InsertLater(Previous, Record),
		"copy", (Text) => CB_Write(Text),
		"share", (Line) => CB_Write(Line),
		"edit", (Trigger) => HsEdWeb_OpenWithIntent("{" . _HSP_Pair("kind", "edit") . "," . _HSP_Pair("trigger", Trigger) . "}"),
		"create", (Trigger, Output) => HsEdWeb_OpenWithIntent("{" . _HSP_Pair("kind", "create") . ","
			. _HSP_Pair("trigger", Trigger) . "," . _HSP_Pair("output", Output) . "}"),
		"pause", (Minutes) => TimedPause_Start(Minutes),
		"clipboard", HSP_ClipboardPreview,
		"keys", () => Map("modifier", "ctrl", "modifier_label", HSP_MODIFIER_LABEL),
		"query", Query)
}

/**
 * Opens the palette, or brings forward the one already open.
 * @param {String} Query The opening filter (« #category »), or "".
 * @param {Func} OpenFn Test seam: OpenFn(Opts) with WebViewHost.TryOpen's result.
 * @returns {Boolean} Whether a window is open.
 */
HotstringPalette_Open(Query := "", OpenFn := 0) {
	if !HasMethod(OpenFn, "Call")
		OpenFn := (Opts) => WebViewHost.TryOpen("hotstring_palette", Opts)
	; The window the user typed in, retained before the palette takes the focus.
	Session := HotstringPaletteSession(_HSP_Ports(WIGetForegroundHwnd(), Query))
	LoggerInfo("HotstringPalette", "Opening the hotstring palette.")
	; A search window opens while paused, as the editor does (EDD-1).
	Host := OpenFn.Call(Map("RunsWhilePaused", true,
		"OnReady", (ReadyHost) => HotstringPalette_Deliver(ReadyHost, Session, "ready"),
		"OnMessage", (MessageHost, Message) => HotstringPalette_Deliver(MessageHost, Session, Message)))
	return IsObject(Host)
}

/**
 * Hands one page message to its session and carries out the answer.
 * @param {Object} Host The window's WebViewHost.
 * @param {HotstringPaletteSession} Session
 * @param {String|Map} Message
 */
HotstringPalette_Deliver(Host, Session, Message) {
	Result := Session.Handle(Message)
	if Result["close"] {
		Host.Close()
		LoggerInfo("HotstringPalette", "Hotstring palette window closed.")
		return
	}
	if Result["reply"] != ""
		Host.Eval("window.receiveHotstringPalette(" . Result["reply"] . ")")
}

; Types one hotstring into the window the palette was opened from, once it is
; active again: the palette has closed by then.
_HSP_InsertLater(Previous, Record) {
	if !Previous || !WMHandleExists(Previous) {
		LoggerWarn("HotstringPalette", "Insertion refused: the window the palette was opened from is gone.")
		return false
	}
	TimerSetCallback(_HSP_Insert.Bind(Previous, Record), -TimingsGet("ui", "hotstring_palette_insert_delay_ms"))
	return true
}

; Activates the window the user came from.
; @returns {Boolean} Whether it is active.
_HSP_ActivatePrevious(Previous) {
	if !Previous || !WMHandleExists(Previous) {
		LoggerWarn("HotstringPalette", "The window the palette was opened from closed before the insertion.")
		return false
	}
	WMActivate(Previous)
	if WMWaitActive(Previous, TimingsGet("ui", "hotstring_palette_insert_delay_ms") / 1000)
		return true
	LoggerWarn("HotstringPalette", "The window the palette was opened from did not come back: nothing typed.")
	return false
}

; Types the hotstring in the window the user came from.
_HSP_Insert(Previous, Record) {
	if !_HSP_ActivatePrevious(Previous)
		return
	LoggerInfo("HotstringPalette", "Typing the hotstring chosen in the palette.")
	SendFinalResult(Record["only_text"] ? Record["output"] : Record["send"], Record["only_text"], true)
}

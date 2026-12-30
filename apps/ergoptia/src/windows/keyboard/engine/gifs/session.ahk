; keyboard/engine/gifs/session.ahk

; ==============================================================================
; MODULE: GIF Search Session (Windows)
; DESCRIPTION:
; The page contract of the search of GIFs and memes (common/ui/gif_search): the search
; turned on or off, the site chosen, the user's own key of a site, a search, and a
; picture taken to the clipboard. The twin of common/keyboard/engine/gifs/session.lua,
; over the same vectors (common/tests/corpus/keyboard/gif_session_vectors.json).
;
; FEATURES & RATIONALE:
; 1. Off until the user turns it on: nothing goes on the network before.
; 2. A key is sealed for the Windows account of the user (DPAPI). The page may give one
;    and never gets one back.
; 3. The page reads the answers of the sites: this module forwards them with their HTTP
;    status, so the three systems share one reader. Imgflip is never told the words.
; 4. Neither the words searched, nor a key, nor an address is ever logged.
; ==============================================================================

#Requires AutoHotkey v2.0

/**
 * One window of the GIF search.
 */
class GifSearchSession {
	static Sequence := 0
	; What this computer gives, and how many values each takes.
	static PORTS := Map("Load", 0, "Save", 1, "Seal", 1, "Open", 1, "Search", 2, "Take", 2, "Visit", 1, "Language", 0,
		"Push", 1)
	Closed := false

	/**
	 * @param {Map} Ports Catalog (gif_sites.json); Load () → Map or 0, what the file of the
	 *   choices holds; Save (Json) → Boolean; Seal (Key) → its reference or false; Open
	 *   (Reference) → the key or ""; Search (Address, Done (Status, Body)), 0 for no answer;
	 *   Take (Address, Done (Copied)) brings a picture to the clipboard; Visit (Address);
	 *   Language () → String; Push (Json) hands the page a state later.
	 */
	__New(Ports) {
		for Name, Values in GifSearchSession.PORTS
			if !HasMethod(Ports[Name], "Call", Values)
				throw TypeError("The GIF search needs its " . Name . " port.")
		GifSearchSession.Sequence += 1
		this.Token := "gif_search-" . GifSearchSession.Sequence
		this.Ports := Ports
		this.ReadChoices(Ports["Load"].Call(), Ports["Catalog"]["defaults"])
	}

	; What the user chose, over the defaults of the catalog.
	ReadChoices(Kept, Defaults) {
		Kept := Kept is Map ? Kept : Map()
		Flag(Name) {
			Value := Kept.Get(Name, "")
			return (Value is Integer && (Value == 0 || Value == 1) ? Value : Defaults[Name]) ? true : false
		}
		this.On := Flag("on"), this.Safe := Flag("safe")
		this.Site := Kept.Get("site", "") is String ? Kept.Get("site", "") : ""
		this.Keys := Map()
		if Kept.Get("keys", 0) is Map
			for Name, Reference in Kept["keys"]
				if Reference is String
					this.Keys[Name] := Reference
	}

	; Whether a page names one whole address a picture may be taken from.
	IsWholeAddress(Address) {
		Scheme := this.Ports["Catalog"]["picture_scheme"]
		return StrLen(Address) > StrLen(Scheme) && SubStr(Address, 1, StrLen(Scheme)) == Scheme
			&& StrSplit(Address, [A_Space, "`t", "`r", "`n"]).Length == 1
	}

	/**
	 * Handles one page message.
	 * @param {String|Map} Message "ready", or { action, session, … }.
	 * @returns {Map} { reply: the page's next state as JSON or "", close: whether the window closes }.
	 */
	Handle(Message) {
		Answer := Map("reply", "", "close", false)
		if this.Closed
			return Answer
		if Message is String {
			if Message == "ready"
				Answer["reply"] := this.State()
			return Answer
		}
		if !(Message is Map)
			return Answer
		Action := Message.Get("action", ""), Token := Message.Get("session", "")
		; A page that never received its token may still close.
		if Action == "cancel" && (Token == this.Token || Token == "") {
			this.Closed := true
			Answer["close"] := true
		} else if Token == this.Token
			Answer["reply"] := this.Act(Action, Message, this.SiteOf(Message.Get("site", "")))
		return Answer
	}

	; Carries out one request: the page's next state, or "".
	Act(Action, Message, Site) {
		Text(Name) => Message.Get(Name, 0) is String ? Message[Name] : ""
		On := Message.Get("on", ""), IsSwitch := On is Integer && (On == 0 || On == 1)
		switch Action {
			case "turn", "safe":
				if !IsSwitch
					return ""
				if Action == "turn"
					this.On := On
				else
					this.Safe := On
				return this.Keep()
			case "site":
				if !Site
					return ""
				this.Site := Site["id"]
				return this.Keep()
			case "key":
				if Site && Site.Has("key") && Message.Get("key", 0) is String
					this.GiveKey(Site, Trim(Message["key"], " `t`r`n"))
			case "search":
				if this.On && Site && this.IsReady(Site) && Message.Get("words", 0) is String
					this.Search(Site, Message["words"], Message.Get("number", 0))
			case "take":
				if this.On && this.IsWholeAddress(Text("address"))
					this.Take(Message["address"], Message.Get("number", 0))
			case "visit":
				Page := Text("page") == "key" ? "key_page" : "home"
				if Site && Site.Has(Page)
					this.Ports["Visit"].Call(Site[Page])
		}
		return ""
	}

	; The site of an id, or 0.
	SiteOf(Id) {
		for Site in this.Ports["Catalog"]["sites"]
			if Site["id"] == Id
				return Site
		return 0
	}

	; Whether a site may be asked: it needs no key, or the user gave one.
	IsReady(Site) {
		return !Site.Has("key") || this.Keys.Has(Site["key"])
	}

	; Gives a site the key of the user, or takes it away with "".
	GiveKey(Site, Key) {
		Name := Site["key"]
		if Key == "" {
			if this.Keys.Has(Name)
				this.Keys.Delete(Name)
			this.Tell(this.Keep("key_removed"))
			return
		}
		Reference := this.Ports["Seal"].Call(Key)
		if !(Reference is String) || Reference == "" {
			this.Tell(this.State("key_refused"))
			return
		}
		this.Keys[Name] := Reference
		this.Tell(this.Keep("key_kept"))
	}

	; Asks a site, and forwards its answer.
	Search(Site, Words, Number) {
		Key := Site.Has("key") ? this.Ports["Open"].Call(this.Keys[Site["key"]]) : ""
		if Site.Has("key") && Key == "" {
			this.Tell(this.Answer(Number, 0, "", true))
			return
		}
		Answered(Status, Body) {
			if Status != this.Ports["Catalog"]["answered"]
				LoggerInfo("Gifs", "{1} answered a search with HTTP {2}.", Site["name"], Status)
			this.Tell(this.Answer(Number, Status, Status == this.Ports["Catalog"]["answered"] ? Body : ""))
		}
		this.Ports["Search"].Call(this.Address(Site, Key, Words), Answered)
	}

	; The address of a search, or of what is liked now when nothing is asked.
	Address(Site, Key, Words) {
		Address := Site[Words == "" ? "liked" : "search"]
		for Name, Value in Map("{key}", Key, "{words}", Words, "{language}", this.Ports["Language"].Call(),
				"{rating}", Site["rating"][this.Safe ? "safe" : "open"])
			Address := StrReplace(Address, Name, UriEncode(Value), true)
		return Address
	}

	; Brings a picture to the clipboard.
	Take(Address, Number) {
		Taken(Copied) {
			this.Tell("{" . this.Pair("session", this.Token) . "," . JsonStringLiteral("taken") . ":{"
				. JsonStringLiteral("number") . ":" . Integer(Number) . "," . this.Flag("ok", Copied) . "}}")
		}
		this.Ports["Take"].Call(Address, Taken)
	}

	; Hands the page something later, unless its window closed meanwhile.
	Tell(Json) {
		if !this.Closed
			this.Ports["Push"].Call(Json)
	}

	; Keeps the choices, and answers the state that says what became of them.
	Keep(Notice := "") {
		Keys := ""
		for Name, Reference in this.Keys
			Keys .= (Keys == "" ? "" : ",") . this.Pair(Name, Reference)
		if this.Ports["Save"].Call("{" . this.Flag("on", this.On) . "," . this.Flag("safe", this.Safe) . ","
				. this.Pair("site", this.Site) . "," . JsonStringLiteral("keys") . ":{" . Keys . "}}")
			return this.State(Notice)
		LoggerWarn("Gifs", "The choices of the GIF search could not be written: they last until the window closes.")
		return this.State("not_kept")
	}

	; The state the page draws, as JSON.
	State(Notice := "") {
		Sites := "", Chosen := this.SiteOf(this.Site)
		for Site in this.Ports["Catalog"]["sites"] {
			; Without a choice, the first site that answers without a key.
			if !Chosen && !Site.Has("key")
				Chosen := Site
			Sites .= (Sites == "" ? "" : ",") . "{" . this.Pair("id", Site["id"]) . "," . this.Pair("name", Site["name"])
				. "," . this.Pair("kind", Site["kind"]) . "," . this.Pair("credit", Site["credit"]) . ","
				. this.Pair("hint", Site.Get("hint", "")) . "," . this.Flag("rated", Site["rating"]["safe"] != "") . ","
				. this.Flag("needs_key", Site.Has("key")) . "," . this.Flag("ready", this.IsReady(Site)) . "}"
		}
		return "{" . this.Pair("session", this.Token) . "," . this.Flag("on", this.On) . ","
			. this.Flag("safe", this.Safe) . "," . this.Pair("site", Chosen["id"]) . "," . JsonStringLiteral("sites")
			. ":[" . Sites . "]" . (Notice == "" ? "" : "," . this.Pair("notice", Notice)) . "}"
	}

	; The answer of a site, as JSON.
	Answer(Number, Status, Body, KeyLost := false) {
		return "{" . this.Pair("session", this.Token) . "," . JsonStringLiteral("answer") . ":{"
			. JsonStringLiteral("number") . ":" . Integer(Number) . "," . JsonStringLiteral("status") . ":" . Status
			. "," . this.Pair("body", Body) . (KeyLost ? "," . this.Flag("key_lost", true) : "") . "}}"
	}

	; One "key":"value" JSON pair.
	Pair(Key, Value) {
		return JsonStringLiteral(Key) . ":" . JsonStringLiteral(Value)
	}

	; One "key":true or "key":false JSON pair.
	Flag(Key, Value) {
		return JsonStringLiteral(Key) . ":" . (Value ? "true" : "false")
	}
}

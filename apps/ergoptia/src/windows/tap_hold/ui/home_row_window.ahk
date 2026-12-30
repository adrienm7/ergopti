; tap_hold/ui/home_row_window.ahk

; ==============================================================================
; MODULE: Home Row Window (WebView2 host)
; DESCRIPTION:
; The window of the home row modifiers on Windows: the shared page
; (_shared/ui/home_row) in a WebView2 window. Each message replaces the
; [home_row] table of tap_hold.toml, which the driver then reads again. Port of
; the session macOS and Linux share (_shared/tap_hold/engine/home_row_editor.lua,
; whose header holds the rules).
;
; FEATURES & RATIONALE:
; 1. The driver tells its own decisions while the test field has the focus, so
;    this session decides nothing itself.
; 2. The letters' hotkeys are created at boot alone, and only when the setting is
;    on: turned on since, it waits for a restart, which the page offers.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\core\ui\engine\webview\availability.ahk
#Include %A_LineFile%\..\..\..\core\ui\engine\webview\utils.ahk





; ============================
; ============================
; ======= 1/ The table =======
; ============================
; ============================

; The switches of the table, which TOML and JSON write true and false.
_HomeRowWindowSwitches() {
	static Names := ["enabled", "layer_one_shots", "opposite_hand"]
	return Names
}

/**
 * The [home_row] table the page sends as the parser's sections.
 * @param {Map} Table - Values by name, and the "keys" and "hands" maps.
 * @returns {Map|String} "" for a table of another shape.
 */
HomeRowWindowSections(Table) {
	Sections := Map("home_row", Map()), Switches := _HomeRowSetOf(_HomeRowWindowSwitches())
	for Name, Value in Table {
		if (Name == "keys" || Name == "hands") {
			if !(Value is Map)
				return ""
			Sections["home_row." . Name] := Value
		} else if IsObject(Value)
			return ""
		else
			; The page's JSON reads true and false as 1 and 0.
			Sections["home_row"][Name] := Switches.Has(Name) && (Value is Integer) && (Value == 0 || Value == 1)
				? TOML_Bool(Value) : Value
	}
	return Sections
}

/**
 * The changes that make the file's [home_row] table the given one: only the
 * leaves that differ, so the rest of the file keeps its bytes. A table that goes
 * away goes whole: an empty [home_row.keys] would mean that no key holds anything.
 * @param {String} Content - The file as it is.
 * @param {Map} Sections - HomeRowWindowSections' result.
 * @returns {Map} "rows" and "drops", as TOML_BuildConfigDocumentCandidate takes them.
 */
HomeRowWindowChanges(Content, Sections) {
	Root := TOML_ParseDocument(Content).Get("home_row", Map())
	Root := Root is Map ? Root : Map()
	if (Sections.Count == 1 && Sections["home_row"].Count == 0)
		return Map("rows", [], "drops", ["home_row"])
	Rows := []
	for Section in ["home_row", "home_row.keys", "home_row.hands"] {
		Name := StrReplace(Section, "home_row.")
		Old := Section == "home_row" ? Root : Root.Get(Name, Map())
		New := Sections.Get(Section, Map())
		for Key, Value in New
			Rows.Push({ Section: Section, Key: Key, Value: Value })
		; The two inner tables are leaves of the first pass: gone, they leave whole.
		if !(Old is Map) || (Section != "home_row" && !Sections.Has(Section))
			continue
		for Key, Value in Old
			if !New.Has(Key) && !(Section == "home_row" && Sections.Has("home_row." . Key))
				Rows.Push({ Section: Section, Key: Key, Delete: 1 })
	}
	return Map("rows", Rows, "drops", [])
}

; The bytes to write: the current source with the table replaced.
_HomeRowWindowContent(Sections, Path, Data) {
	global _SharedDir
	Source := _TH_CaptureDurationSource(Path)
	if !(Source is Map)
		return false
	Changes := HomeRowWindowChanges(Source["source_content"], Sections)
	Image := _TH_BuildSemanticImage(Path, Source["source_content"], Source["source_present"],
		Changes["rows"], _SharedDir . "\tap_hold\data\defaults.toml", Changes["drops"])
	Source["content"] := Image["content"]
	return Source
}

; Writes the table, then puts it in force.
_HomeRowWindowWrite(Sections) {
	if _TH_CommitTapHoldMutation("home-row", (Candidate) => 1, , , , , _HomeRowWindowContent.Bind(Sections)) != 1
		return false
	HomeRowLoad(_TH_TapHoldConfigPath())
	return true
}





; ==============================
; ==============================
; ======= 2/ The session =======
; ==============================
; ==============================

/**
 * The page contract of one window (home_row_editor.lua Session).
 */
class HomeRowWindowSession {
	static Sequence := 0
	Closed := false
	Busy := false
	Ready := false

	/**
	 * @param {Map} Ports - Func values: read () => the home row tables of the file;
	 *   write(Sections) => saved; board () => the parsed shared home_row.toml;
	 *   layout () => Map("layout", "levels"); push(Message); fingering () => the
	 *   stored profile or ""; reason () => a locale key or ""; needs_restart () =>
	 *   Boolean; restart (); watch(Fn) has the driver tell its decisions, ends that with 0.
	 */
	__New(Ports) {
		for Name in ["read", "write", "board", "layout", "push", "fingering", "needs_restart", "restart", "watch", "reason"]
			if !(Ports is Map) || !Ports.Has(Name) || !HasMethod(Ports[Name], "Call")
				throw TypeError("The home row window needs its " . Name . " port.")
		HomeRowWindowSession.Sequence += 1
		this.Token := "home-row-" . HomeRowWindowSession.Sequence
		this.Ports := Ports
	}

	Settings(Sections, Report := (*) => 0) => HomeRowReadSettings(Sections, this.Ports["board"].Call(), "windows", Report)

	/**
	 * What the page draws.
	 * @param {String} Notice - "saved", "write_refused" or "".
	 * @returns {Map}
	 */
	State(Notice := "") {
		Settings := this.Settings(this.Ports["read"].Call()), Board := this.Ports["board"].Call().Clone()
		Board["defaults"] := Board["defaults"].Clone()
		for Name in _HomeRowWindowSwitches() {
			Settings[Name] := LayMgrJsonBool_Of(Settings[Name])
			Board["defaults"][Name] := LayMgrJsonBool_Of(Board["defaults"][Name])
		}
		Layout := this.Ports["layout"].Call()
		State := Map("session", this.Token, "platform", "windows", "settings", Settings, "board", Board,
			"layout", Layout["layout"], "levels", Layout["levels"],
			"needs_restart", LayMgrJsonBool_Of(this.Ports["needs_restart"].Call()))
		for Name, Value in Map("fingering", this.Ports["fingering"].Call(), "reason", this.Ports["reason"].Call(), "notice", Notice)
			if (Value != "")
				State[Name] := Value
		return State
	}

	; Writes the table the page sends, empty for the defaults.
	OnSet(Message) {
		Table := Message.Get("home_row", "")
		if !(Table is Map)
			return ""
		Refused := []
		Sections := HomeRowWindowSections(Table)
		if (Sections is Map)
			this.Settings(Sections, (Path, Detail) => Refused.Push(Path))
		if !(Sections is Map) || Refused.Length
			return this.State("write_refused")
		this.Busy := true
		try Saved := this.Ports["write"].Call(Sections)
		finally this.Busy := false
		return this.State(Saved ? "saved" : "write_refused")
	}

	; The page's test field takes or loses the focus.
	OnTest(Message) {
		this.Ports["watch"].Call(Message.Get("on", 0) ? (Decision*) => this.Tell(Decision*) : 0)
		return ""
	}

	; Sends the page what became of a letter.
	Tell(Code, Became, Why, WaitedMs) {
		if this.Closed
			return
		Decision := Map("code", Code, "became", Became, "why", Why, "waited", Round(WaitedMs))
		Modifier := this.Settings(this.Ports["read"].Call())["keys"].Get(Code, "")
		if (Modifier != "")
			Decision["modifier"] := Modifier
		this.Ports["push"].Call(Map("session", this.Token, "decision", Decision))
	}

	OnRestart(Message) {
		if this.Ports["needs_restart"].Call()
			this.Ports["restart"].Call()
		return ""
	}

	/**
	 * Handles one page message.
	 * @param {String|Map} Message - "ready", or { action, session, … }.
	 * @returns {Map} "reply", the state or "", and "close", whether the window closes.
	 */
	Handle(Message) {
		static Handlers := Map("set", "OnSet", "test", "OnTest", "restart", "OnRestart")
		Ignored := Map("reply", "", "close", false)
		if this.Closed || this.Busy
			return Ignored
		if (Message is String) {
			if !(Message == "ready")
				return Ignored
			this.Ready := true
			return Map("reply", this.State(), "close", false)
		}
		if !(Message is Map)
			return Ignored
		Action := Message.Get("action", ""), Token := Message.Get("session", "")
		; The page may close before its state arrived: it has no token yet.
		if (Action == "cancel" && (Token == this.Token || Token == "")) {
			this.Close()
			return Map("reply", "", "close", true)
		}
		if !(Token == this.Token) || !this.Ready || !(Action is String) || !Handlers.Has(Action)
			return Ignored
		return Map("reply", this.%Handlers[Action]%(Message), "close", false)
	}

	/** Ends the session: later messages are refused and the driver tells nobody. */
	Close() {
		if this.Closed
			return
		this.Closed := true
		this.Ports["watch"].Call(0)
	}
}





; =============================
; =============================
; ======= 3/ The window =======
; =============================
; =============================

; Has the driver tell its decisions by the keys' physical names, 0 to end it. The
; page is told after the key: a key never waits for a window.
_HomeRowWindowWatch(TellFn) {
	State := _HomeRowState()
	if !HasMethod(TellFn, "Call") {
		State["trace"] := 0
		return
	}
	Names := Map(), Waiting := []
	for Hand, Codes in ParseTomlFile(_HomeRowWindowBoardPath())["hands"]
		for Code in Codes
			Names[_HomeRowScanCode(Code)] := Code
	Flush() {
		while Waiting.Length
			TellFn.Call(Waiting.RemoveAt(1)*)
	}
	State["trace"] := (Key, Rest*) => (Waiting.Push([Names[Key], Rest*]), TimerArmOneShotMs(Flush, 1))
}

_HomeRowWindowBoardPath() {
	global _SharedDir
	return _SharedDir . "\tap_hold\data\home_row.toml"
}

; The fingering profile the Studio stored, "" when there is none.
_HomeRowWindowFingering() {
	global _ConfigDir
	Result := StudioStore_ProfileLoad(StudioStore_SharedSettings(), _ConfigDir)
	return Result["ok"] ? Result["profile"] : ""
}

/**
 * Opens the window, or brings forward the one already open.
 * @param {Func} OpenFn - Test seam: OpenFn(Opts) with WebViewHost.TryOpen's result.
 * @returns {Boolean} Whether a window is open.
 */
HomeRowWindow_Open(OpenFn := 0) {
	if !HasMethod(OpenFn, "Call")
		OpenFn := (Opts) => WebViewHost.TryOpen(WindowApp.HOME_ROW, Opts)
	Window := { Host: 0 }
	Session := HomeRowWindowSession(Map(
		"read", () => HomeRowReadFile(_TH_TapHoldConfigPath()),
		"write", _HomeRowWindowWrite,
		"board", () => ParseTomlFile(_HomeRowWindowBoardPath()),
		"layout", () => Map("layout", LayoutManager_ActiveId(), "levels", _KeyboardMap_Levels()),
		"fingering", _HomeRowWindowFingering,
		"reason", () => IsCategoryGated("TapHolds") ? "" : "home_row.off_reason",
		"needs_restart", HomeRowKeysNeedReload,
		"restart", () => ReloadPreservingSuspend(),
		"watch", _HomeRowWindowWatch,
		"push", (Message) => _HomeRowWindowPush(Window.Host, Message)))
	LoggerInfo("HomeRow", "Opening the home row window.")
	; A configuration window opens while paused, as the menu does (EDD-1).
	Host := OpenFn.Call(Map("Title", t("home_row.title"), "RunsWhilePaused", true,
		"OnReady", (ReadyHost) => (Window.Host := ReadyHost, HomeRowWindow_Deliver(ReadyHost, Session, "ready")),
		"OnMessage", (MessageHost, Message) => (Window.Host := MessageHost, HomeRowWindow_Deliver(MessageHost, Session, Message)),
		"OnClosed", (*) => Session.Close()))
	return IsObject(Host)
}

; Hands a message to the page.
_HomeRowWindowPush(Host, Message) {
	Host.Eval("if(window.receiveHomeRow)window.receiveHomeRow(" . _LayMgrWeb_Json(Message) . ")")
}

/**
 * Hands one page message to its session and carries out the answer.
 * @param {Object} Host - The window's WebViewHost.
 * @param {HomeRowWindowSession} Session
 * @param {String|Map} Message
 */
HomeRowWindow_Deliver(Host, Session, Message) {
	Result := Session.Handle(Message)
	if Result["close"] {
		Host.Close()
		LoggerInfo("HomeRow", "Home row window closed.")
	} else if (Result["reply"] is Map)
		_HomeRowWindowPush(Host, Result["reply"])
}

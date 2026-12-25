; layouts/engine/keylayout/game_chat.ahk

; ==============================================================================
; MODULE: Game Chat
; DESCRIPTION:
; Game mode and chat mode (maintainer decision of 2026-12-07). In a game
; listed in layout.game_keys_apps the keyboard is plain QWERTY at its physical
; places, Ergopti off (game mode), until the game's chat key opens its chat:
; Ergopti then types (chat mode) until Enter sends or Escape cancels, or the
; focus moves. The Windows twin of _shared/layouts/engine/emulation/
; game_chat.lua: both replay _shared/tests/corpus/layouts/game_chat_vectors.json.
;
; FEATURES & RATIONALE:
; 1. One source for the settings: layout.game_chat_default_keys,
;    layout.game_chat_keys (executable to its chat keys, case ignored) and
;    layout.game_chat_resync_key, W3C codes of the vocabulary GameKeysName.ChatKeys
;    (_generated/game_keys_names.ahk, from _shared/layouts/data/game_keys.json).
; 2. One state machine: focus, key and resync events in, the mode that
;    governs the event out. The key that changes the mode belongs to the mode
;    it was pressed in, and so does its release.
; 3. One gate for what runs: Ergopti outside game mode only, the hotstrings
;    also off in hotstrings.disabled_apps.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\..\_generated\game_keys_names.ahk
#Include %A_LineFile%\..\game_keys.ahk





; ==========================================
; ==========================================
; ======= 1/ Vocabulary and settings =======
; ==========================================
; ==========================================

/**
 * The code of every label and code a person may type, lower case, and the
 * label of every code.
 * @returns {Map} "typed" (lower-case label or code -> code) and "label" (code -> label).
 */
_GameChat_Tables() {
	static Cached := 0
	if IsObject(Cached)
		return Cached
	Typed := Map(), Labels := Map()
	for Pair in GameKeysName.ChatKeys {
		Labels[Pair[1]] := Pair[2]
		Typed[StrLower(Pair[2])] := Pair[1]
		Typed[StrLower(Pair[1])] := Pair[1]
	}
	Cached := Map("typed", Typed, "label", Labels)
	return Cached
}

/**
 * Whether a value is a code a chat key or the resync key may name.
 * @param {Any} Code
 * @returns {Boolean}
 */
GameChat_ValidKey(Code) {
	return (Code is String) && _GameChat_Tables()["label"].Has(Code)
}

/**
 * Whether a value is a non-empty list of distinct chat-key codes.
 * @param {Any} Value
 * @returns {Boolean}
 */
GameChat_ValidKeys(Value) {
	if !(Value is Array) || !Value.Length
		return false
	Seen := Map()
	for Code in Value {
		if !GameChat_ValidKey(Code) || Seen.Has(Code)
			return false
		Seen[Code] := true
	}
	return true
}

/**
 * The label a person reads for a code ("T", "/", "Enter").
 * @param {String} Code
 * @returns {String}
 */
GameChat_Label(Code) {
	if !GameChat_ValidKey(Code)
		throw ValueError("Not a chat key: " . String(Code))
	return _GameChat_Tables()["label"][Code]
}

/**
 * The chat keys as a person reads and types them: "Enter, T".
 * @param {Array} Codes
 * @returns {String}
 */
GameChat_Format(Codes) {
	Text := ""
	for Code in Codes
		Text .= (Text == "" ? "" : ", ") . GameChat_Label(Code)
	return Text
}

/**
 * The chat keys a person typed: labels or codes, any case, separated by commas
 * or spaces (a lone "," is the Comma key).
 * @param {Any} Text
 * @returns {Map} "codes" (an Array, 0 when a token names no chat key or none
 *   is given) and "bad" (the first such token, "" for none given).
 */
GameChat_Parse(Text) {
	if !(Text is String)
		return Map("codes", 0, "bad", "")
	Typed := _GameChat_Tables()["typed"]
	Padded := " " . RegExReplace(Text, "[\t\r\n]", " ") . " "
	Padded := StrReplace(Padded, " , ", " `n ")
	Padded := StrReplace(Padded, ",", " ")
	Codes := [], Seen := Map()
	for Token in StrSplit(Padded, " ") {
		if Token == ""
			continue
		Token := Token == "`n" ? "," : Token
		Lower := StrLower(Token)
		if !Typed.Has(Lower)
			return Map("codes", 0, "bad", Token)
		Code := Typed[Lower]
		if !Seen.Has(Code) {
			Seen[Code] := true
			Codes.Push(Code)
		}
	}
	return Codes.Length ? Map("codes", Codes, "bad", "") : Map("codes", 0, "bad", "")
}

; A copy of a list of codes.
_GameChat_Copy(Codes) {
	Copy := []
	for Code in Codes
		Copy.Push(Code)
	return Copy
}

/**
 * The chat settings of a Features map. A value in another shape is outdated
 * configuration: it reads as its default, reported once per leaf.
 * @param {Map} FeaturesSource Feature preferences.
 * @returns {Map} "default_keys", "apps" (a new Map) and "resync_key".
 */
GameChat_Resolve(FeaturesSource) {
	static Reported := Map()
	Report(Leaf) {
		if Reported.Has(Leaf)
			return
		Reported[Leaf] := true
		try LoggerWarn("Layout", "layout.{1} is not in the shape of chat keys — read as its default.", Leaf)
	}
	Layout := FeaturesSource.Has("layout") && FeaturesSource["layout"] is Map ? FeaturesSource["layout"] : Map()
	Defaults := Layout.Get(ConfigLeaf.GAME_CHAT_DEFAULT_KEYS, "")
	if Defaults == "" || !GameChat_ValidKeys(Defaults) {
		if Defaults != ""
			Report(ConfigLeaf.GAME_CHAT_DEFAULT_KEYS)
		Defaults := ManifestDefaultFor(ConfigKey.LAYOUT_GAME_CHAT_DEFAULT_KEYS)
	}
	if !GameChat_ValidKeys(Defaults)
		throw Error("The manifest default of layout.game_chat_default_keys is invalid.")
	Apps := Layout.Get(ConfigLeaf.GAME_CHAT_KEYS, Map())
	Valid := Apps is Map
	if Valid
		for App, Codes in Apps
			if !(App is String) || App == "" || !GameChat_ValidKeys(Codes)
				Valid := false
	if !Valid {
		Report(ConfigLeaf.GAME_CHAT_KEYS)
		Apps := Map()
	}
	Resync := Layout.Get(ConfigLeaf.GAME_CHAT_RESYNC_KEY, "")
	if Resync == "" || !GameChat_ValidKey(Resync) {
		if Resync != ""
			Report(ConfigLeaf.GAME_CHAT_RESYNC_KEY)
		Resync := ManifestDefaultFor(ConfigKey.LAYOUT_GAME_CHAT_RESYNC_KEY)
	}
	if !GameChat_ValidKey(Resync)
		throw Error("The manifest default of layout.game_chat_resync_key is invalid.")
	Copy := Map()
	for App, Codes in Apps
		Copy[App] := _GameChat_Copy(Codes)
	return Map("default_keys", _GameChat_Copy(Defaults), "apps", Copy, "resync_key", Resync)
}

; The stored key of a game, whatever case it was written in off macOS; "" for none.
_GameChat_StoredKey(Settings, Platform, Key) {
	if Settings["apps"].Has(Key)
		return Key
	if Platform == "macos"
		return ""
	for App in Settings["apps"]
		if StrLower(App) == Key
			return App
	return ""
}

/**
 * The chat keys of a game.
 * @param {Map} Settings GameChat_Resolve's result.
 * @param {String} Platform "windows", "macos" or "linux".
 * @param {Any} App The game's identity.
 * @returns {Map} "codes" and "own" (true when the game has its own keys).
 */
GameChat_KeysFor(Settings, Platform, App) {
	Key := GameKeys_AppKey(Platform, App)
	if Key != "" {
		Stored := _GameChat_StoredKey(Settings, Platform, Key)
		if Stored != ""
			return Map("codes", Settings["apps"][Stored], "own", true)
	}
	return Map("codes", Settings["default_keys"], "own", false)
}

/**
 * The game table after a game's chat keys are set.
 * @param {Map} Settings GameChat_Resolve's result.
 * @param {String} Platform
 * @param {String} App
 * @param {Array|Integer} Codes Its own keys; 0 to use the default keys again.
 * @returns {Map} A new table.
 */
GameChat_AppsWith(Settings, Platform, App, Codes) {
	Key := GameKeys_AppKey(Platform, App)
	if Key == ""
		throw ValueError("A game identity is required to set its chat keys.")
	if IsObject(Codes) && !GameChat_ValidKeys(Codes)
		throw ValueError("Not a list of chat keys.")
	; Every spelling this OS takes for the application goes with it.
	Apps := Map()
	for Name, Value in Settings["apps"]
		if GameKeys_AppKey(Platform, Name) !== Key
			Apps[Name] := Value
	if IsObject(Codes)
		Apps[Key] := _GameChat_Copy(Codes)
	return Apps
}

/**
 * Whether an application is in an array of identities, case ignored off
 * macOS (hotstrings.disabled_apps and its siblings).
 * @param {Any} List
 * @param {String} Platform
 * @param {Any} App
 * @returns {Boolean}
 */
GameChat_AppListed(List, Platform, App) {
	Key := GameKeys_AppKey(Platform, App)
	if Key == "" || !(List is Array)
		return false
	for Entry in List
		if (Entry is String) && GameKeys_AppKey(Platform, Entry) == Key
			return true
	return false
}





; ====================================
; ====================================
; ======= 2/ The state machine =======
; ====================================
; ====================================

/**
 * A new state machine: no game in front.
 * @returns {Map} "state", "app", "keys" (code -> true) and "held" (code -> the mode of its press).
 */
GameChat_New() {
	return Map("state", GameKeysName.ChatState.NONE, "app", "", "keys", Map(), "held", Map())
}

_GameChat_Set(Machine, State) {
	if Machine["state"] == State
		return false
	try LoggerDebug("Layout", "Game chat: {1} -> {2} ({3}).", Machine["state"], State, Machine["app"])
	Machine["state"] := State
	return true
}

/**
 * The application in front changed (or its settings did): a game starts in
 * game mode, anything else is no game.
 * @param {Map} Machine
 * @param {String} App Its identity, "" for none.
 * @param {Boolean} Game Whether it is a listed game.
 * @param {Array} Keys Its chat keys (GameChat_KeysFor), required for a game.
 * @returns {Boolean} Whether the state changed.
 */
GameChat_Focus(Machine, App, Game, Keys := 0) {
	if Game && !GameChat_ValidKeys(Keys)
		throw ValueError("A game needs its chat keys.")
	Same := Machine["app"] == App && (Machine["state"] != GameKeysName.ChatState.NONE) == (Game ? true : false)
	Machine["app"] := App
	Machine["keys"] := Map()
	if Game
		for Code in Keys
			Machine["keys"][Code] := true
	if Same
		return false
	return _GameChat_Set(Machine, Game ? GameKeysName.ChatState.GAME : GameKeysName.ChatState.NONE)
}

; Whether a code is in a list.
_GameChat_In(List, Code) {
	for Item in List
		if Item == Code
			return true
	return false
}

/**
 * One key event.
 * @param {Map} Machine
 * @param {String} Code The key's W3C code ("" for a key outside the vocabulary).
 * @param {Boolean} Down A press (auto-repeat included) or a release.
 * @param {Map} Mods "shift", "ctrl", "alt", "meta" booleans, absent false.
 * @returns {Map} "mode" (the mode that governs this event) and "changed".
 */
GameChat_Key(Machine, Code, Down, Mods := 0) {
	if !(Mods is Map)
		Mods := Map()
	if Code == ""
		return Map("mode", Machine["state"], "changed", false)
	Held := Machine["held"]
	if !Down {
		Mode := Held.Has(Code) ? Held[Code] : Machine["state"]
		if Held.Has(Code)
			Held.Delete(Code)
		return Map("mode", Mode, "changed", false)
	}
	if Held.Has(Code)
		return Map("mode", Held[Code], "changed", false)
	Mode := Machine["state"]
	Held[Code] := Mode
	Chord := Mods.Get("ctrl", false) || Mods.Get("alt", false) || Mods.Get("meta", false)
	if Mode == GameKeysName.ChatState.GAME && Machine["keys"].Has(Code) && !Chord
		return Map("mode", Mode, "changed", _GameChat_Set(Machine, GameKeysName.ChatState.CHAT))
	if Mode == GameKeysName.ChatState.CHAT && (_GameChat_In(GameKeysName.ChatCancel, Code)
			|| (_GameChat_In(GameKeysName.ChatSend, Code) && !Mods.Get("shift", false)))
		return Map("mode", Mode, "changed", _GameChat_Set(Machine, GameKeysName.ChatState.GAME))
	return Map("mode", Mode, "changed", false)
}

/**
 * The resync shortcut: a game goes back to game mode.
 * @param {Map} Machine
 * @returns {Boolean} Whether the state changed.
 */
GameChat_Resync(Machine) {
	if Machine["state"] == GameKeysName.ChatState.NONE
		return false
	return _GameChat_Set(Machine, GameKeysName.ChatState.GAME)
}

/**
 * What the screen shows (game_chat_vision.ahk, after its confirmations): the
 * chat box seen in game mode opens chat mode, gone in chat mode gives game
 * mode back. Outside a game it changes nothing.
 * @param {Map} Machine
 * @param {Boolean} Visible
 * @returns {Boolean} Whether the state changed.
 */
GameChat_Vision(Machine, Visible) {
	if Machine["state"] == GameKeysName.ChatState.GAME && Visible
		return _GameChat_Set(Machine, GameKeysName.ChatState.CHAT)
	if Machine["state"] == GameKeysName.ChatState.CHAT && !Visible
		return _GameChat_Set(Machine, GameKeysName.ChatState.GAME)
	return false
}

/**
 * Whether Ergopti remaps, emulates and runs its typing layers in a state.
 * @param {String} State
 * @returns {Boolean}
 */
GameChat_ErgoptiOn(State) => State != GameKeysName.ChatState.GAME

/**
 * Whether the hotstrings run for the application in front.
 * @param {String} State
 * @param {Any} DisabledApps hotstrings.disabled_apps.
 * @param {String} Platform
 * @param {Any} App
 * @returns {Boolean}
 */
GameChat_HotstringsOn(State, DisabledApps, Platform, App) {
	return GameChat_ErgoptiOn(State) && !GameChat_AppListed(DisabledApps, Platform, App)
}

/**
 * Whether the game window should type with a QWERTY layout: game mode only.
 * @param {String} State
 * @returns {Boolean}
 */
GameChat_WantsQwerty(State) => State == GameKeysName.ChatState.GAME

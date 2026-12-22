; layouts/engine/keylayout/game_chat_mode.ahk

; ==============================================================================
; MODULE: Game Chat Mode (Windows controller)
; DESCRIPTION:
; Drives the GameChat state machine (game_chat.ahk, the twin of the shared
; _shared/layouts/engine/emulation/game_chat.lua) on this driver. In a game
; listed in layout.game_keys_apps the keyboard is plain QWERTY at its physical
; places with Ergopti off (game mode); the game's chat key opens its chat and
; Ergopti types (chat mode) until Enter sends or Escape cancels, a focus change,
; or the resync chord (AltGr + layout.game_chat_resync_key).
;
; FEATURES & RATIONALE:
; 1. One owner, initialized once (GameChatMode_Init refuses a second call). The
;    driver's one foreground-change owner (keyboard/engine/keys/altgr_family.ahk) tells it the
;    window changed; GameKeys_Invalidate tells it the settings did.
; 2. The keys are observed, never taken: the HookDispatcher's single visible
;    InputHook reports each down and up, so the chat key, Enter and Escape reach
;    the game in both modes. No global Suspend: it would stop the AI servers and
;    every subsystem on each chat line.
; 3. One cheap query gates Ergopti in game mode (GameChatMode_InGameMode): the
;    layout rows (LayoutRowIsEmulated, every remap, AltGr and control layer),
;    the emulation's dead keys, the number row, and the hotstring watcher with
;    its AI mirror and dictionary layer (GameChatMode_TypingOn). The hotstrings
;    also stay off in hotstrings.disabled_apps (GameChatMode_HotstringsOn), and
;    all but the user's own in hotstrings.personal_only_apps: a focus change
;    publishes that scope (hotstrings/engine/matcher/app_scope.ahk).
; 4. The window layout has one owner while a game is in front: game mode asks
;    for an installed QWERTY layout when the active one is not QWERTY; chat mode
;    gives the user's layout back, or the installed Ergopti layout when the
;    game's « physical » route switches to it (GameKeys_PassThrough defers here).
; 5. Chat mode shows on its own notice banner (core/ui/adapters/notice_banner.ahk),
;    centred at the top of the game's monitor for the whole chat, beside the
;    hotstring preview and the AI tooltip, never in their place. A pause takes
;    it down and the resume shows it again. The resync chord forces game mode
;    back when a chat closed without Ergopti seeing it.
; 6. The OS and binding calls live in platform/system/game_chat_ports.ahk.
;    The modifiers a chat decision reads (Shift+Enter) are the ones the same
;    key observer saw go down and not yet up, so a decision follows the event
;    order, not a state polled later. What the observer cannot see is
;    forgotten: on a focus change, a session lock or unlock (Win+L) and a
;    pause or resume, whose key releases never reach it.
;
; 7. A game with a chat reference (layout.game_chat_vision) is also looked at
;    (game_chat_vision_loop.ahk): its open chat box seen or gone corrects the
;    mode; a key-driven change starts the looks' grace.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\game_chat.ahk
#Include %A_LineFile%\..\..\..\..\platform\system\game_chat_ports.ahk
#Include %A_LineFile%\..\game_chat_vision_loop.ahk





; ====================================
; ====================================
; ======= 1/ State and queries =======
; ====================================
; ====================================

; The controller once GameChatMode_Init ran, 0 before (and in a test harness
; that never initializes it: every query then answers as if no game were in front).
global _GCM := 0

/**
 * Whether the application in front is a game in game mode: Ergopti stays off.
 * Read on every press by the layout criteria, so it reads one Map.
 * @returns {Boolean}
 */
GameChatMode_InGameMode() {
	global _GCM
	return IsObject(_GCM) && _GCM["machine"]["state"] == GameKeysName.ChatState.GAME
}

/**
 * Whether Ergopti's typing layers (hotstring watcher, AI mirror, dictionary)
 * run for the window in front.
 * @returns {Boolean}
 */
GameChatMode_TypingOn() {
	global _GCM
	return !IsObject(_GCM) || GameChat_ErgoptiOn(_GCM["machine"]["state"])
}

/**
 * Whether the hotstrings fire for the window in front: not in game mode, not
 * in an application of hotstrings.disabled_apps.
 * @returns {Boolean}
 */
GameChatMode_HotstringsOn() {
	global _GCM
	if !IsObject(_GCM)
		return true
	return GameChat_HotstringsOn(_GCM["machine"]["state"], _GCM[ConfigLeaf.DISABLED_APPS], "windows", _GCM["app"])
}

/**
 * The state of the machine ("none", "game" or "chat"), "none" before init.
 * @returns {String}
 */
GameChatMode_State() {
	global _GCM
	return IsObject(_GCM) ? _GCM["machine"]["state"] : GameKeysName.ChatState.NONE
}

/**
 * Whether no QWERTY layout is installed for this user (the menu's reason row);
 * decided at the last game mode, false before any.
 * @returns {Boolean}
 */
GameChatMode_LacksQwerty() {
	global _GCM
	return IsObject(_GCM) && _GCM["no_qwerty"]
}

/**
 * GameKeys_PassThrough's question while a listed game is in front: this
 * controller owns the window layout then, and the keys pass through to the
 * installed Ergopti layout only in chat mode once it switched to it.
 * @param {VarRef} Passing Set to whether the keys pass through.
 * @returns {Boolean} True when this controller owns the answer.
 */
GameChatMode_OwnsPassThrough(&Passing) {
	global _GCM
	Passing := false
	if !IsObject(_GCM) || _GCM["machine"]["state"] == GameKeysName.ChatState.NONE
		return false
	Passing := _GCM["machine"]["state"] == GameKeysName.ChatState.CHAT
		&& _GCM["switched"] != "" && _GCM["switched"] == _GCM["installed"]
	return true
}





; ===========================================
; ===========================================
; ======= 2/ Initialization and focus =======
; ===========================================
; ===========================================

/**
 * Starts the controller once.
 * @param {Map} Ports Test seams, each a callable: "app" (the foreground
 *   executable, lower case), "features" (the feature Map), "choices" (installed
 *   layouts as KLS_Choices gives them), "active" (the active KLID), "select"
 *   (KLID -> truthy once requested), "qwerty" (HKL -> whether it types QWERTY
 *   letters), "installed" (the installed Ergopti KLID, "" for none), "route"
 *   (App, InstalledKlid -> GameKeys_EmulationRoute's Map), "indicator" (Visible,
 *   Hwnd -> shows the chat indicator on the game window's monitor or hides it),
 *   "subscribe" (registers the key observer), "lock" (Callback -> calls it on a
 *   session lock or unlock), "register" (Sc -> registers the resync hotkey),
 *   "hwnd" (the foreground window), "vision" (the ports of GameChatVisionLoop_Init).
 */
GameChatMode_Init(Ports := 0) {
	global _GCM
	if IsObject(_GCM)
		throw Error("The game chat mode is already initialized.")
	if !(Ports is Map)
		Ports := Map()
	Defaults := Map(
		"app", _GCM_ForegroundApp,
		"features", _GCM_Features,
		"choices", () => KLS_Choices(),
		"active", () => KLS_ActiveId(),
		"select", (Klid) => KLS_Select(Klid),
		"qwerty", GameChatMode_IsQwerty,
		"installed", () => GameKeys_InstalledKlid(),
		"route", (App, Klid) => GameKeys_EmulationRoute(App, Klid),
		"indicator", _GCM_ShowIndicator,
		"subscribe", _GCM_Subscribe,
		"lock", GameChatPorts_WatchSessionLock,
		"register", _GCM_RegisterResync,
		"hwnd", () => WIGetForegroundHwnd())
	for Name, Default in Defaults
		if !Ports.Has(Name)
			Ports[Name] := Default
	try LoggerStart("GameChat", "Starting the game and chat modes…")
	_GCM := Map("ports", Ports, "machine", GameChat_New(), "app", "", "chat", 0, "games", 0,
		ConfigLeaf.DISABLED_APPS, [], ConfigLeaf.PERSONAL_ONLY_APPS, [], "previous", "", "switched", "", "installed", "", "no_qwerty", false,
		"no_qwerty_logged", false, "resync_scans", Map(), "indicator", false, "hwnd", 0, "game_hwnd", 0,
		"game_app", "", "held", Map(), "paused", false)
	GameChatVisionLoop_Init(Ports.Has("vision") ? Ports["vision"] : 0)
	Ports["subscribe"].Call()
	; Without the lock notice a Win+L leaves Win held until its next release.
	try Ports["lock"].Call(() => GameChatMode_ForgetModifiers("session lock"))
	catch as Err
		LoggerError("GameChat", "The session lock is not watched; a lock may leave a modifier held until its release: {1}.", Err.Message)
	GameChatMode_Refresh()
	try LoggerSuccess("GameChat", "Game and chat modes started.")
}

/**
 * Reads the settings again and decides the window in front again: a chat
 * open in a game that stays listed stays open.
 */
GameChatMode_Refresh() {
	global _GCM
	if !IsObject(_GCM)
		return
	FeaturesSource := _GCM["ports"]["features"].Call()
	_GCM["chat"] := GameChat_Resolve(FeaturesSource)
	_GCM["games"] := GameKeys_Resolve(FeaturesSource)
	Hotstrings := (FeaturesSource.Has("hotstrings") && (FeaturesSource["hotstrings"] is Map)) ? FeaturesSource["hotstrings"] : Map()
	Disabled := Hotstrings.Get(ConfigLeaf.DISABLED_APPS, [])
	_GCM[ConfigLeaf.DISABLED_APPS] := (Disabled is Array) ? Disabled : []
	PersonalOnly := Hotstrings.Get(ConfigLeaf.PERSONAL_ONLY_APPS, [])
	_GCM[ConfigLeaf.PERSONAL_ONLY_APPS] := (PersonalOnly is Array) ? PersonalOnly : []
	GameChatVisionLoop_Settings(FeaturesSource)
	ResyncSc := GameKeysName.ChatScans[_GCM["chat"]["resync_key"]]
	if !_GCM["resync_scans"].Has(ResyncSc) {
		_GCM["ports"]["register"].Call(ResyncSc)
		_GCM["resync_scans"][ResyncSc] := true
	}
	_GCM_Focus(_GCM["ports"]["app"].Call())
}

/**
 * The foreground window changed (keyboard/engine/keys/altgr_family.ahk's hook calls it).
 */
GameChatMode_OnForeground() {
	global _GCM
	if !IsObject(_GCM)
		return
	; The releases made in the previous window may never come back to the observer.
	GameChatMode_ForgetModifiers("focus change")
	try _GCM_Focus(_GCM["ports"]["app"].Call())
	catch as Err
		LoggerError("GameChat", "The game chat mode could not follow the foreground window: {1}.", Err.Message)
}

; Feeds the machine the application in front and applies a change.
_GCM_Focus(App) {
	global _GCM
	Game := App != "" && GameKeys_IsGame(_GCM["games"], "windows", App)
	Keys := Game ? GameChat_KeysFor(_GCM["chat"], "windows", App)["codes"] : 0
	_GCM["app"] := App
	HotstringScopePublish(HotstringAppScope(_GCM[ConfigLeaf.DISABLED_APPS], _GCM[ConfigLeaf.PERSONAL_ONLY_APPS], "windows", App))
	_GCM["hwnd"] := _GCM["ports"]["hwnd"].Call()
	; The last game in front, for the menu: opening the tray takes the focus.
	if Game
		_GCM["game_hwnd"] := _GCM["hwnd"], _GCM["game_app"] := App
	if GameChat_Focus(_GCM["machine"], App, Game, Keys)
		_GCM_Apply()
	GameChatVisionLoop_Sync(_GCM["machine"]["state"], App, _GCM["hwnd"])
}

/**
 * The last listed game that was in front and its window, for the menu.
 * @returns {Map} "app" and "hwnd" ("" and 0 before any).
 */
GameChatMode_LastGame() {
	global _GCM
	if !IsObject(_GCM)
		return Map("app", "", "hwnd", 0)
	return Map("app", _GCM["game_app"], "hwnd", _GCM["game_hwnd"])
}

; The foreground executable, lower case, "" when unreadable.
_GCM_ForegroundApp() {
	Hwnd := WIGetForegroundHwnd()
	return Hwnd ? StrLower(WIGetProcessName(Hwnd)) : ""
}

_GCM_Features() {
	global Features
	return IsSet(Features) && Features is Map ? Features : Map()
}





; ================================
; ================================
; ======= 3/ Keys observed =======
; ================================
; ================================

; The W3C code of a scan code the vocabulary names, "" for any other key.
_GCM_CodeOf(Sc) {
	static Codes := 0
	if !IsObject(Codes) {
		Codes := Map()
		for Code, Name in GameKeysName.ChatScans
			Codes[Integer("0x" . SubStr(Name, 3))] := Code
	}
	return Codes.Get(Sc, "")
}

/**
 * One key event from the observer (or a test).
 * @param {Integer} Sc The scan code (0x11C for the numpad Enter).
 * @param {Boolean} Down
 * @returns {String} The mode that governed the event.
 */
GameChatMode_OnKey(Sc, Down) {
	global _GCM
	if !IsObject(_GCM)
		return GameKeysName.ChatState.NONE
	Machine := _GCM["machine"]
	if Machine["state"] == GameKeysName.ChatState.NONE
		return GameKeysName.ChatState.NONE
	if _GCM_IsModifier(Sc) {
		if Down
			_GCM["held"][Sc] := true
		else if _GCM["held"].Has(Sc)
			_GCM["held"].Delete(Sc)
	}
	Result := GameChat_Key(Machine, _GCM_CodeOf(Sc), Down, GameChatMode_HeldMods())
	if Result["changed"] {
		GameChatVisionLoop_KeyChanged()
		_GCM_Apply()
	}
	return Result["mode"]
}

; The modifier scan codes the observer tracks: both Shifts, both Ctrls, both
; Alts and both Win keys.
_GCM_IsModifier(Sc) {
	static Scans := Map(0x2A, true, 0x36, true, 0x1D, true, 0x11D, true, 0x38, true, 0x138, true,
		0x15B, true, 0x15C, true)
	return Scans.Has(Sc)
}

/**
 * The modifiers the observer saw go down and not yet up, as GameChat_Key
 * reads them. Right Alt counts as no Ctrl (the left Ctrl Windows adds to AltGr)
 * and as no Alt: in game mode the window types QWERTY, in chat mode it is AltGr.
 * @returns {Map} "shift", "ctrl", "alt", "meta"; all false before init.
 */
GameChatMode_HeldMods() {
	global _GCM
	Held := IsObject(_GCM) ? _GCM["held"] : Map()
	AltGr := Held.Has(0x138)
	return Map("shift", Held.Has(0x2A) || Held.Has(0x36),
		"ctrl", (Held.Has(0x1D) || Held.Has(0x11D)) && !AltGr,
		"alt", Held.Has(0x38),
		"meta", Held.Has(0x15B) || Held.Has(0x15C))
}

/**
 * Forgets every modifier the observer saw go down: the releases it cannot see
 * (another window, the lock screen, a pause) must not leave one held.
 * @param {String} Reason What made the releases unseen, for the log.
 */
GameChatMode_ForgetModifiers(Reason) {
	global _GCM
	if !IsObject(_GCM) || _GCM["held"].Count == 0
		return
	_GCM["held"] := Map()
	try LoggerDebug("GameChat", "Held modifiers forgotten after a {1}.", Reason)
}

/**
 * The driver pauses or resumes: the observer is deaf while paused, so the
 * modifiers are forgotten both ways, and the chat indicator is down for the pause.
 * @param {Boolean} Paused
 */
GameChatMode_OnPause(Paused) {
	global _GCM
	if !IsObject(_GCM)
		return
	GameChatMode_ForgetModifiers(Paused ? "pause" : "resume")
	_GCM["paused"] := Paused ? true : false
	_GCM_SyncIndicator()
}

; The HookDispatcher's single visible InputHook sees every key, hotkeys
; included, and lets it through.
_GCM_Subscribe() {
	HookDispatcher.Register(HookDispatcherConst.EVT_KB_DOWN, (Ih, Vk, Sc) => GameChatMode_OnKey(Sc, true), "GameChatMode")
	HookDispatcher.Register(HookDispatcherConst.EVT_KB_UP, (Ih, Vk, Sc) => GameChatMode_OnKey(Sc, false), "GameChatMode")
}

/**
 * The resync chord: a game goes back to game mode.
 * @returns {Boolean} Whether the state changed.
 */
GameChatMode_Resync() {
	global _GCM
	if !IsObject(_GCM)
		return false
	Changed := GameChat_Resync(_GCM["machine"])
	if Changed {
		try LoggerInfo("GameChat", "Game mode forced back in {1}.", _GCM["app"])
		GameChatVisionLoop_KeyChanged()
		_GCM_Apply()
	}
	return Changed
}

/**
 * Whether an AltGr chord on Sc is the resync chord of a listed game in front:
 * the AltGr layer's dispatcher asks it first, so the chord is the resync's in
 * chat mode too, where the layer's own variant of the hotkey may win.
 * @param {String} Sc "SC029".
 * @returns {Boolean} True when it resynced (the caller types nothing).
 */
GameChatMode_TryResyncChord(Sc) {
	global _GCM
	if !IsObject(_GCM) || _GCM["machine"]["state"] == GameKeysName.ChatState.NONE
		return false
	if GameKeysName.ChatScans[_GCM["chat"]["resync_key"]] != Sc
		return false
	GameChatMode_Resync()
	return true
}

; The resync hotkey's criterion: a listed game in front, this key the resync
; key, AltGr physically held. Read from the key state, not from the observer:
; the hook asks before the observer's callback for the AltGr press may have run.
_GCM_ResyncCriterion(Sc, *) {
	global _GCM
	return IsObject(_GCM) && _GCM["machine"]["state"] != GameKeysName.ChatState.NONE
		&& GameKeysName.ChatScans[_GCM["chat"]["resync_key"]] == Sc && KS_IsDown("SC138")
}

_GCM_RegisterResync(Sc) {
	GameChatPorts_BindAltGrChord(Sc, _GCM_ResyncCriterion.Bind(Sc), (*) => GameChatMode_Resync())
}





; ==============================================
; ==============================================
; ======= 4/ Window layout and indicator =======
; ==============================================
; ==============================================

/**
 * Whether a layout types QWERTY letters: Q, W and Y at their QWERTY scan codes.
 * @param {Integer} Hkl
 * @returns {Boolean}
 */
GameChatMode_IsQwerty(Hkl) {
	if !Hkl
		return false
	return GameChatPorts_ScanToVk(Hkl, 0x10) == 0x51 && GameChatPorts_ScanToVk(Hkl, 0x11) == 0x57
		&& GameChatPorts_ScanToVk(Hkl, 0x15) == 0x59
}

; The layout the window should type with now, "" for the user's own.
_GCM_TargetKlid() {
	global _GCM
	Ports := _GCM["ports"]
	State := _GCM["machine"]["state"]
	if GameChat_WantsQwerty(State) {
		Choices := Ports["choices"].Call()
		Active := _GCM["switched"] != "" ? _GCM["previous"] : Ports["active"].Call()
		Qwerty := ""
		for Choice in Choices {
			if !Ports["qwerty"].Call(Choice["hkl"])
				continue
			if Choice["id"] == Active
				return ""
			if Qwerty == ""
				Qwerty := Choice["id"]
		}
		_GCM["no_qwerty"] := Qwerty == ""
		if Qwerty == "" && !_GCM["no_qwerty_logged"] {
			_GCM["no_qwerty_logged"] := true
			try LoggerWarn("GameChat", "No QWERTY layout is installed: game mode keeps the keys at their physical place on the current layout.")
		}
		return Qwerty
	}
	if State == GameKeysName.ChatState.CHAT {
		_GCM["installed"] := Ports["installed"].Call()
		Route := Ports["route"].Call(_GCM["app"], _GCM["installed"])
		if Route["strategy"] == GameKeysName.Strategy.SWITCH_TO_INSTALLED
			return _GCM["installed"]
	}
	return ""
}

; Applies the state: the window layout, then the indicator.
_GCM_Apply() {
	global _GCM
	Ports := _GCM["ports"]
	try {
		Target := _GCM_TargetKlid()
		if Target != "" && Target != _GCM["switched"] {
			Previous := _GCM["switched"] == "" ? Ports["active"].Call() : _GCM["previous"]
			if Ports["select"].Call(Target) {
				_GCM["previous"] := Previous, _GCM["switched"] := Target
				try LoggerInfo("GameChat", "{1} in {2}: layout {3}.", _GCM["machine"]["state"], _GCM["app"], Target)
			}
		} else if Target == "" && _GCM["switched"] != "" {
			Previous := _GCM["previous"]
			_GCM["switched"] := "", _GCM["previous"] := ""
			if Previous != "" && !Ports["select"].Call(Previous)
				try LoggerWarn("GameChat", "The layout {1} could not be given back after game mode.", Previous)
		}
	} catch as Err {
		LoggerError("GameChat", "The game window's layout could not be switched: {1}.", Err.Message)
	}
	_GCM_SyncIndicator()
	GameChatVisionLoop_OnMode(_GCM["machine"]["state"], _GCM["app"])
}

; Shows the chat indicator in chat mode, unless paused, and hides it otherwise;
; a state already shown is not drawn again.
_GCM_SyncIndicator() {
	global _GCM
	Visible := _GCM["machine"]["state"] == GameKeysName.ChatState.CHAT && !_GCM["paused"]
	if Visible == _GCM["indicator"]
		return
	_GCM["indicator"] := Visible
	try _GCM["ports"]["indicator"].Call(Visible, _GCM["hwnd"])
	catch as Err
		LoggerError("GameChat", "The chat indicator could not be updated: {1}.", Err.Message)
}

; The chat indicator on its own notice banner, centred at the top of the game
; window's monitor; no auto-hide, as it lasts the chat.
_GCM_ShowIndicator(Visible, Hwnd) {
	GameChatPorts_Badge(Visible, Visible ? t("menu.layout.game_chat_indicator") : "", Hwnd)
}

/** Forgets the controller (test seam). */
_GameChatMode_ResetForTest() {
	global _GCM
	_GCM := 0
	HotstringScopePublish(HotstringScope.ALL)
	_GameChatVisionLoop_ResetForTest()
}

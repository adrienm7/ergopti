; tests/unit/hotstrings/engine/expander/test_game_chat_mode.ahk

; ==============================================================================
; MODULE: Game Chat Mode Tests (Windows)
; DESCRIPTION:
; Drives the Windows controller (layouts/engine/keylayout/game_chat_mode.ahk)
; through its ports: a listed game in front enters game mode (Ergopti's rows
; off, a QWERTY layout asked for), its chat key opens chat mode (the user's
; layout back, the indicator shown), Enter, the resync chord and a focus change
; give game mode or no game back, and hotstrings.disabled_apps turns the
; hotstrings off in any application. Then proves the gates sit where the keys
; and the watcher read them.
; ==============================================================================

#Requires AutoHotkey v2.0

; A world of fakes: the application in front, the installed layouts, the
; active one, the requests and the indicator.
class _GCMT_World {
	__New(Choices := 0) {
		this.App := "notepad.exe"
		this.Active := "0000040C"
		this.Selected := []
		this.Shown := []
		this.Registered := []
		this.Lock := 0
		this.Route := "held_base_key"
		this.Installed := ""
		this.Choices := IsObject(Choices) ? Choices : [Map("id", "0000040C", "hkl", 0x040C040C),
			Map("id", "00000409", "hkl", 0x04090409)]
		this.Features := Map("layout", Map(ConfigLeaf.GAME_KEYS_APPS, Map("game.exe", "physical"),
			ConfigLeaf.GAME_CHAT_KEYS, Map("game.exe", ["KeyT", "Enter"])), "hotstrings", Map())
	}
	Ports() {
		World := this
		return Map(
			"app", () => World.App,
			"features", () => World.Features,
			"choices", () => World.Choices,
			"active", () => World.Active,
			"select", (Klid) => (World.Selected.Push(Klid), World.Active := Klid, 1),
			"qwerty", (Hkl) => Hkl == 0x04090409,
			"installed", () => World.Installed,
			"route", (App, Klid) => Map("strategy", World.Route),
			"indicator", (Visible, Hwnd) => World.Shown.Push(Visible),
			"subscribe", () => 0,
			"lock", (Callback) => World.Lock := Callback,
			"register", (Sc) => World.Registered.Push(Sc))
	}
	Focus(App) {
		this.App := App
		GameChatMode_OnForeground()
	}
}

_GCMT_Last(List) => List.Length ? List[List.Length] : ""

_GCMT_GameAndChat() {
	World := _GCMT_World()
	_GameChatMode_ResetForTest()
	try {
		GameChatMode_Init(World.Ports())
		AssertThrows(() => GameChatMode_Init(World.Ports()), "a second initialization is refused")
		AssertEqual("SC029", _GCMT_Last(World.Registered), "the resync chord registers AltGr + Backquote")
		AssertEqual("none", GameChatMode_State(), "notepad is no game")
		AssertFalse(GameChatMode_InGameMode())
		World.Focus("game.exe")
		AssertEqual("game", GameChatMode_State(), "a listed game starts in game mode")
		AssertTrue(GameChatMode_InGameMode())
		AssertEqual("00000409", _GCMT_Last(World.Selected), "game mode asks for the installed QWERTY layout")
		AssertFalse(LayoutRowIsEmulated("SC010"), "no row is Ergopti's in game mode")
		AssertFalse(GameChatMode_TypingOn(), "no hotstring watcher, AI mirror or dictionary in game mode")
		AssertFalse(GameChatMode_HotstringsOn())
		AssertEqual("game", GameChatMode_OnKey(0x11, true), "W reaches the game in game mode")
		GameChatMode_OnKey(0x11, false)
		AssertEqual("game", GameChatMode_OnKey(0x14, true), "the chat key itself reaches the game")
		AssertEqual("chat", GameChatMode_State(), "the chat key opens chat mode")
		AssertEqual("0000040C", _GCMT_Last(World.Selected), "chat mode gives the user's layout back")
		AssertEqual(true, _GCMT_Last(World.Shown), "the chat indicator shows")
		ShownBefore := World.Shown.Length
		AssertTrue(GameChatMode_TypingOn() && GameChatMode_HotstringsOn(), "Ergopti types in the chat")
		AssertEqual("game", GameChatMode_OnKey(0x14, false), "its release belongs to game mode")
		AssertEqual(ShownBefore, World.Shown.Length, "the indicator's own surface is drawn once for the chat")
		GameChatMode_OnKey(0x14, true), GameChatMode_OnKey(0x14, false)
		AssertEqual("chat", GameChatMode_State(), "typing T in the chat stays in the chat")
		GameChatMode_OnKey(0x2A, true)
		AssertEqual("chat", GameChatMode_OnKey(0x1C, true), "Shift+Enter is a new line")
		GameChatMode_OnKey(0x1C, false), GameChatMode_OnKey(0x2A, false)
		AssertEqual("chat", GameChatMode_State())
		AssertEqual("chat", GameChatMode_OnKey(0x1C, true), "Enter is typed by Ergopti")
		AssertEqual("game", GameChatMode_State(), "Enter sends and gives game mode back")
		AssertEqual("00000409", _GCMT_Last(World.Selected), "QWERTY again")
		AssertEqual(false, _GCMT_Last(World.Shown), "the indicator hides")
		GameChatMode_OnKey(0x1C, false)
		GameChatMode_OnKey(0x14, true), GameChatMode_OnKey(0x14, false)
		AssertEqual("chat", GameChatMode_State())
		AssertFalse(GameChatMode_TryResyncChord("SC010"), "another AltGr chord is the layer's")
		AssertTrue(GameChatMode_TryResyncChord("SC029"), "AltGr + Backquote is the resync")
		AssertEqual("game", GameChatMode_State(), "the resync forces game mode back")
		GameChatMode_OnKey(0x14, true), GameChatMode_OnKey(0x14, false)
		World.Focus("discord.exe")
		AssertEqual("none", GameChatMode_State(), "another window is no game")
		AssertEqual("0000040C", _GCMT_Last(World.Selected), "the user's layout comes back")
		AssertEqual(false, _GCMT_Last(World.Shown))
		AssertFalse(GameChatMode_TryResyncChord("SC029"), "no resync outside a game")
		World.Focus("game.exe")
		AssertEqual("game", GameChatMode_State(), "back in the game: game mode, the chat assumed closed")
		World.Features["layout"][ConfigLeaf.GAME_KEYS_APPS] := Map()
		GameChatMode_Refresh()
		AssertEqual("none", GameChatMode_State(), "a game taken off the list is no game at once")
		AssertEqual("0000040C", _GCMT_Last(World.Selected))
	} finally {
		_GameChatMode_ResetForTest()
	}
}
Test("game chat mode: a listed game switches between game mode and chat mode (game-chat-mode-controller)",
	_GCMT_GameAndChat)

; Opens the chat in game.exe and holds Shift through the observer.
_GCMT_ChatWithShiftHeld(World) {
	World.Focus("game.exe")
	GameChatMode_OnKey(0x14, true), GameChatMode_OnKey(0x14, false)
	AssertEqual("chat", GameChatMode_State())
	GameChatMode_OnKey(0x36, true)
	AssertTrue(GameChatMode_HeldMods()["shift"], "the observer saw Right Shift go down")
}

_GCMT_ModifiersFromEvents() {
	World := _GCMT_World()
	_GameChatMode_ResetForTest()
	try {
		GameChatMode_Init(World.Ports())
		Assert(IsObject(World.Lock), "the controller watches the session lock")
		_GCMT_ChatWithShiftHeld(World)
		GameChatMode_OnKey(0x1C, true)
		AssertEqual("chat", GameChatMode_State(), "Shift+Enter seen through the events stays in the chat")
		GameChatMode_OnKey(0x1C, false), GameChatMode_OnKey(0x36, false)
		AssertFalse(GameChatMode_HeldMods()["shift"], "its release is seen too")
		; AltGr is no Ctrl and no Alt: the left Ctrl Windows adds to it is ignored.
		GameChatMode_OnKey(0x138, true), GameChatMode_OnKey(0x1D, true)
		Mods := GameChatMode_HeldMods()
		AssertFalse(Mods["ctrl"] || Mods["alt"], "AltGr holds neither Ctrl nor Alt")
		GameChatMode_OnKey(0x1D, false), GameChatMode_OnKey(0x138, false)
		GameChatMode_OnKey(0x1C, true)
		AssertEqual("game", GameChatMode_State(), "Enter alone sends")
		GameChatMode_OnKey(0x1C, false)
		; In game mode a chord on the chat key is the game's, not the chat.
		GameChatMode_OnKey(0x15C, true)
		AssertTrue(GameChatMode_HeldMods()["meta"], "Right Win is meta")
		GameChatMode_OnKey(0x14, true), GameChatMode_OnKey(0x14, false), GameChatMode_OnKey(0x15C, false)
		AssertEqual("game", GameChatMode_State(), "Win+T opens no chat")
		GameChatMode_OnKey(0x11D, true)
		GameChatMode_OnKey(0x14, true), GameChatMode_OnKey(0x14, false), GameChatMode_OnKey(0x11D, false)
		AssertEqual("game", GameChatMode_State(), "Right Ctrl+T opens no chat")

		; A focus change: the release happens in another window, unseen.
		_GCMT_ChatWithShiftHeld(World)
		World.Focus("discord.exe")
		AssertFalse(GameChatMode_HeldMods()["shift"], "a focus change forgets the held modifiers")
		World.Focus("game.exe")
		GameChatMode_OnKey(0x14, true), GameChatMode_OnKey(0x14, false)
		GameChatMode_OnKey(0x1C, true)
		AssertEqual("game", GameChatMode_State(), "back in the game, Enter sends: no Shift stuck")
		GameChatMode_OnKey(0x1C, false)

		; Win+L: the lock screen takes Win's release.
		GameChatMode_OnKey(0x14, true), GameChatMode_OnKey(0x14, false)
		GameChatMode_OnKey(0x15B, true), GameChatMode_OnKey(0x26, true)
		World.Lock.Call()
		AssertFalse(GameChatMode_HeldMods()["meta"], "a session lock forgets Win")
		GameChatMode_OnKey(0x1C, true)
		AssertEqual("game", GameChatMode_State(), "after the unlock, Enter sends")
		GameChatMode_OnKey(0x1C, false)

		; A pause: the observer is deaf, and the indicator is down meanwhile.
		_GCMT_ChatWithShiftHeld(World)
		AssertEqual(true, _GCMT_Last(World.Shown))
		GameChatMode_OnPause(true)
		AssertFalse(GameChatMode_HeldMods()["shift"], "a pause forgets the held modifiers")
		AssertEqual(false, _GCMT_Last(World.Shown), "the indicator is down for the pause")
		GameChatMode_OnKey(0x2A, true)
		GameChatMode_OnPause(false)
		AssertFalse(GameChatMode_HeldMods()["shift"], "a resume forgets what the pause hid")
		AssertEqual(true, _GCMT_Last(World.Shown), "the resume shows the chat indicator again")
		GameChatMode_OnKey(0x1C, true)
		AssertEqual("game", GameChatMode_State(), "Enter sends after the resume")
		AssertEqual(false, _GCMT_Last(World.Shown))
	} finally {
		_GameChatMode_ResetForTest()
	}
}
Test("game chat mode: the modifiers come from the observed key events (game-chat-mode-modifiers)",
	_GCMT_ModifiersFromEvents)

; The indicator has its own surface: the shared typing tooltip stays the
; hotstring preview's and the AI's. Source scans, guarded against a rename.
_GCMT_IndicatorSurface() {
	Body := _DriverFuncBody("_GCM_ShowIndicator")
	Assert(Body != "", "_GCM_ShowIndicator exists")
	AssertTrue(InStr(Body, "GameChatPorts_Badge(") > 0, "the indicator is the chat badge")
	AssertFalse(InStr(Body, "Tooltip") > 0, "the indicator never takes the typing tooltip")
	Badge := _DriverFuncBody("GameChatPorts_Badge")
	Assert(Badge != "", "GameChatPorts_Badge exists")
	AssertTrue(InStr(Badge, "NoticeBanner()") > 0, "the badge is a notice banner")
	; Centered at the top of the work area, inside it.
	At := NoticeBanner_Place(200, 40, 0, 0, 1920, 1040, 8)
	AssertEqual(860, At.X, "centred")
	AssertEqual(8, At.Y, "the shared margin below the top")
	At := NoticeBanner_Place(200, 40, 1920, 100, 3840, 1180, 8)
	AssertEqual(2780, At.X, "on the game's own monitor")
	AssertEqual(108, At.Y)
	At := NoticeBanner_Place(3000, 40, 0, 0, 1920, 1040, 8)
	AssertEqual(0, At.X, "a line wider than the screen starts at its left edge")
	Hold := _DriverFuncBody("GameChatMode_HeldMods")
	Assert(Hold != "", "GameChatMode_HeldMods exists")
	AssertFalse(InStr(Hold, "KS_IsDown") > 0, "the chat decisions read no polled key state")
}
Test("game chat mode: the chat indicator has its own centered banner (game-chat-mode-indicator)",
	_GCMT_IndicatorSurface)

_GCMT_DisabledApps() {
	World := _GCMT_World()
	_GameChatMode_ResetForTest()
	try {
		World.Features["hotstrings"][ConfigLeaf.DISABLED_APPS] := ["Notepad.exe"]
		GameChatMode_Init(World.Ports())
		AssertFalse(GameChatMode_HotstringsOn(), "no hotstring in a listed application, any case")
		AssertTrue(GameChatMode_TypingOn(), "the rest of Ergopti still types there")
		World.Focus("code.exe")
		AssertTrue(GameChatMode_HotstringsOn(), "another application keeps its hotstrings")
		World.Features["layout"][ConfigLeaf.GAME_KEYS_APPS] := Map("code.exe", "letters")
		GameChatMode_Refresh()
		AssertEqual("game", GameChatMode_State(), "a game added to the list enters game mode at once")
		AssertEqual("00000409", _GCMT_Last(World.Selected))
	} finally {
		_GameChatMode_ResetForTest()
	}
}
Test("game chat mode: hotstrings.disabled_apps turns the hotstrings off per application (game-chat-mode-disabled-apps)",
	_GCMT_DisabledApps)

_GCMT_PersonalOnlyApps() {
	global HSE_PersonalOnly
	World := _GCMT_World()
	_GameChatMode_ResetForTest()
	try {
		World.Features["hotstrings"][ConfigLeaf.PERSONAL_ONLY_APPS] := ["Notepad.exe"]
		GameChatMode_Init(World.Ports())
		AssertTrue(HSE_PersonalOnly, "the matcher is told at start")
		AssertTrue(GameChatMode_HotstringsOn(), "the watcher keeps matching: the personal ones fire")
		World.Focus("code.exe")
		AssertFalse(HSE_PersonalOnly, "another application runs every hotstring")
		World.Focus("notepad.exe")
		AssertTrue(HSE_PersonalOnly, "a focus change is enough")
		World.Features["hotstrings"][ConfigLeaf.DISABLED_APPS] := ["notepad.exe"]
		GameChatMode_Refresh()
		AssertFalse(HSE_PersonalOnly, "in both lists nothing runs: the stricter one decides")
		AssertFalse(GameChatMode_HotstringsOn())
	} finally {
		_GameChatMode_ResetForTest()
	}
	AssertFalse(HSE_PersonalOnly, "a reset leaves no scope behind")
}
Test("game chat mode: hotstrings.personal_only_apps follows the window in front (hotstrings-personal-only-apps)",
	_GCMT_PersonalOnlyApps)

_GCMT_Layouts() {
	; No QWERTY layout installed: the layout stays, the menu says why.
	World := _GCMT_World([Map("id", "0000040C", "hkl", 0x040C040C)])
	_GameChatMode_ResetForTest()
	try {
		GameChatMode_Init(World.Ports())
		World.Focus("game.exe")
		AssertEqual("game", GameChatMode_State())
		AssertEqual(0, World.Selected.Length, "no QWERTY layout to switch to")
		AssertTrue(GameChatMode_LacksQwerty(), "the menu's reason row shows")
	} finally {
		_GameChatMode_ResetForTest()
	}
	; Already QWERTY: nothing to switch.
	World := _GCMT_World()
	World.Active := "00000409"
	_GameChatMode_ResetForTest()
	try {
		GameChatMode_Init(World.Ports())
		World.Focus("game.exe")
		AssertEqual(0, World.Selected.Length, "a QWERTY window keeps its layout")
		AssertFalse(GameChatMode_LacksQwerty())
	} finally {
		_GameChatMode_ResetForTest()
	}
	; « physical » with the installed Ergopti layout: chat mode switches to it
	; and the emulation lets its keys through (GameKeys_PassThrough defers here).
	World := _GCMT_World()
	World.Route := GameKeysName.Strategy.SWITCH_TO_INSTALLED, World.Installed := "A000040C"
	_GameChatMode_ResetForTest()
	try {
		GameChatMode_Init(World.Ports())
		World.Focus("game.exe")
		AssertTrue(GameChatMode_OwnsPassThrough(&Passing) && !Passing, "game mode lets nothing through")
		GameChatMode_OnKey(0x1C, true)
		AssertEqual("chat", GameChatMode_State())
		AssertEqual("A000040C", _GCMT_Last(World.Selected), "chat mode types with the installed Ergopti layout")
		AssertTrue(GameChatMode_OwnsPassThrough(&Passing) && Passing, "its keys pass through")
		World.Focus("discord.exe")
		AssertEqual("0000040C", _GCMT_Last(World.Selected), "the user's own layout comes back, not QWERTY")
		AssertFalse(GameChatMode_OwnsPassThrough(&Passing), "no game in front: the game keys decide")
	} finally {
		_GameChatMode_ResetForTest()
	}
}
Test("game chat mode: the game window's layout has one owner (game-chat-mode-layouts)", _GCMT_Layouts)

; The gates sit where every press reads them. Source scans, each guarded
; against a renamed function that would make them pass vacuously.
_GCMT_GatesAreWired() {
	Checks := [
		["LayoutRowIsEmulated", "GameChatMode_InGameMode()"],
		["_KLE_BaseCriterion", "GameChatMode_InGameMode()"],
		["NumberRowEffectiveMode", "GameChatMode_InGameMode()"],
		["_OnPrefixChar", "GameChatMode_TypingOn()"],
		["_OnPrefixChar", "GameChatMode_HotstringsOn()"],
		["HotstringEndKeyCompletes", "GameChatMode_HotstringsOn()"],
		["DictionaryLayer_HoldsEndKey", "GameChatMode_HotstringsOn()"],
		["AltGrShiftDispatch", "GameChatMode_TryResyncChord(SC)"],
		["_AltGrFamilyOnForeground", "GameChatMode_OnForeground()"],
		["GameKeys_PassThrough", "GameChatMode_OwnsPassThrough(&Owned)"],
		["GameKeys_Invalidate", "GameChatMode_Refresh()"]]
	for Check in Checks {
		Body := _DriverFuncBody(Check[1])
		Assert(Body != "", Check[1] . " exists")
		AssertTrue(InStr(Body, Check[2]) > 0, Check[1] . " reads " . Check[2])
	}
	; Read through the production census, which holds the entry point, so a move
	; of this test or of the boot file cannot break the check.
	AssertTrue(InStr(_DriverSourceConcat(), "`nGameChatMode_Init()") > 0, "the boot starts the controller")
}
Test("game chat mode: Ergopti's layers read the game mode gates (game-chat-mode-gates)", _GCMT_GatesAreWired)

_GCMT_MenuRows() {
	Written := []
	Write := (Path, Value) => (Written.Push([Path, Value]), true)
	Source := Map("layout", Map(ConfigLeaf.GAME_KEYS_APPS, Map("game.exe", "physical"),
		ConfigLeaf.GAME_CHAT_KEYS, Map("game.exe", ["KeyT"])))
	Answers := [{Result: "OK", Value: "T, Ctrl"}, {Result: "OK", Value: "t, /"}]
	Prompts := []
	Prompt := (Text, Title, Default) => (Prompts.Push([Text, Default]), Answers.RemoveAt(1))
	Rows := _LAY_GameKeysRows(Source, Write, "game.exe", "emulation", "", Prompt, true)
	Items := Rows[1]["items"]
	AssertEqual(t("platform_reason.game_chat_no_qwerty_layout"), Items[5]["label"], "no QWERTY layout: the reason row")
	Own := Items[6]["items"]
	AssertTrue(Own[4].Get("separator", false), "the chat keys follow a separator in a game's submenu")
	AssertEqual(Format(t("menu.layout.game_chat_app_keys"), "T"), Own[5]["label"], "the game's own chat keys")
	Own[5]["action"].Call()
	AssertEqual("T", Prompts[1][2], "the prompt starts from the game's own keys")
	AssertTrue(InStr(Prompts[2][1], Format(t("menu.layout.game_chat_invalid"), "Ctrl")) == 1,
		"a token that names no key is refused with the reason")
	AssertEqual(ConfigKey.LAYOUT_GAME_CHAT_KEYS, Written[1][1])
	AssertEqual("KeyT,Slash", Written[1][2]["game.exe"][1] . "," . Written[1][2]["game.exe"][2])
	NotGame := _LAY_GameKeysRows(Map("layout", Map()), Write, "notepad.exe", "emulation", "", Prompt, false)
	AppRows := NotGame[1]["items"][NotGame[1]["items"].Length]["items"]
	AssertEqual(3, AppRows.Length, "an application that is no game has no chat keys row")
}
Test("game chat mode: the menu edits a game's chat keys (game-chat-mode-menu)", _GCMT_MenuRows)

_GCMT_HotstringAppRows() {
	Opened := 0
	Rows := _HS_DisabledAppRows([], () => Opened++)
	AssertEqual(t("menu.hotstrings.disabled_apps"), Rows[1]["label"], "no application yet")
	Rows := _HS_DisabledAppRows(["a.exe", "b.exe"], () => Opened++)
	AssertEqual(StrReplace(StrReplace(t("menu.metrics.disabled_in_label"), "%d", 2), "%s", "s"), Rows[1]["label"])
	Rows[1]["action"].Call()
	AssertEqual(1, Opened, "the row opens the application picker")
	Rows := _HS_PersonalOnlyAppRows([], () => Opened++)
	AssertEqual(t("menu.hotstrings.personal_only_apps"), Rows[1]["label"], "the second list has its own title")
	Rows := _HS_PersonalOnlyAppRows(["a.exe"], () => Opened++)
	AssertEqual(StrReplace(StrReplace(t("menu.hotstrings.personal_only_in_label"), "%d", 1), "%s", ""), Rows[1]["label"])
	Written := []
	AssertTrue(_HS_AppListWrite(ConfigLeaf.PERSONAL_ONLY_APPS, ["Code.exe"], (Path, Value) => (Written.Push([Path, Value]), true)))
	AssertEqual(ConfigKey.HOTSTRINGS_PERSONAL_ONLY_APPS, Written[1][1], "each list writes its own leaf")
	Written := []
	AssertTrue(_HS_AppListWrite(ConfigLeaf.DISABLED_APPS, [" Game.EXE ", ""], (Path, Value) => (Written.Push([Path, Value]), true)))
	AssertEqual(ConfigKey.HOTSTRINGS_DISABLED_APPS, Written[1][1])
	AssertEqual(1, Written[1][2].Length, "an empty name is dropped")
	AssertEqual("game.exe", Written[1][2][1], "identities are stored lower case")
	; A refused commit publishes nothing: the controller keeps the old list.
	World := _GCMT_World()
	_GameChatMode_ResetForTest()
	try {
		GameChatMode_Init(World.Ports())
		World.Features["hotstrings"][ConfigLeaf.DISABLED_APPS] := ["notepad.exe"]
		AssertFalse(_HS_AppListWrite(ConfigLeaf.DISABLED_APPS, ["notepad.exe"], (Path, Value) => false), "a refused write reports it")
		AssertTrue(GameChatMode_HotstringsOn(), "a refused write does not refresh the game chat mode")
	} finally {
		_GameChatMode_ResetForTest()
	}
}
Test("game chat mode: the hotstrings menu lists the applications without hotstrings (game-chat-mode-hotstring-apps)",
	_GCMT_HotstringAppRows)

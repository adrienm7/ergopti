; tests/unit/hotstrings/engine/expander/test_game_chat_mode.ahk

; ==============================================================================
; MODULE: Game Chat Mode Tests (Windows)
; DESCRIPTION:
; Drives the Windows controller (modules/keymap/keylayout/game_chat_mode.ahk)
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
			"indicator", (Visible) => World.Shown.Push(Visible),
			"subscribe", () => 0,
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
		AssertEqual("game", GameChatMode_OnKey(0x11, true, Map()), "W reaches the game in game mode")
		GameChatMode_OnKey(0x11, false, Map())
		AssertEqual("game", GameChatMode_OnKey(0x14, true, Map()), "the chat key itself reaches the game")
		AssertEqual("chat", GameChatMode_State(), "the chat key opens chat mode")
		AssertEqual("0000040C", _GCMT_Last(World.Selected), "chat mode gives the user's layout back")
		AssertEqual(true, _GCMT_Last(World.Shown), "the chat indicator shows")
		ShownBefore := World.Shown.Length
		AssertTrue(GameChatMode_TypingOn() && GameChatMode_HotstringsOn(), "Ergopti types in the chat")
		AssertEqual("game", GameChatMode_OnKey(0x14, false, Map()), "its release belongs to game mode")
		AssertEqual(ShownBefore + 1, World.Shown.Length, "a key release in the chat shows the indicator again")
		AssertEqual(true, _GCMT_Last(World.Shown), "the indicator stays for the whole chat")
		GameChatMode_OnKey(0x14, true, Map()), GameChatMode_OnKey(0x14, false, Map())
		AssertEqual("chat", GameChatMode_State(), "typing T in the chat stays in the chat")
		AssertEqual("chat", GameChatMode_OnKey(0x1C, true, Map("shift", true)), "Shift+Enter is a new line")
		GameChatMode_OnKey(0x1C, false, Map())
		AssertEqual("chat", GameChatMode_State())
		AssertEqual("chat", GameChatMode_OnKey(0x1C, true, Map()), "Enter is typed by Ergopti")
		AssertEqual("game", GameChatMode_State(), "Enter sends and gives game mode back")
		AssertEqual("00000409", _GCMT_Last(World.Selected), "QWERTY again")
		AssertEqual(false, _GCMT_Last(World.Shown), "the indicator hides")
		GameChatMode_OnKey(0x1C, false, Map())
		GameChatMode_OnKey(0x14, true, Map()), GameChatMode_OnKey(0x14, false, Map())
		AssertEqual("chat", GameChatMode_State())
		AssertFalse(GameChatMode_TryResyncChord("SC010"), "another AltGr chord is the layer's")
		AssertTrue(GameChatMode_TryResyncChord("SC029"), "AltGr + Backquote is the resync")
		AssertEqual("game", GameChatMode_State(), "the resync forces game mode back")
		GameChatMode_OnKey(0x14, true, Map()), GameChatMode_OnKey(0x14, false, Map())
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
		GameChatMode_OnKey(0x1C, true, Map())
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
	Written := []
	AssertTrue(_HS_DisabledAppsWrite([" Game.EXE ", ""], (Path, Value) => (Written.Push([Path, Value]), true)))
	AssertEqual(ConfigKey.HOTSTRINGS_DISABLED_APPS, Written[1][1])
	AssertEqual(1, Written[1][2].Length, "an empty name is dropped")
	AssertEqual("game.exe", Written[1][2][1], "identities are stored lower case")
	; A refused commit publishes nothing: the controller keeps the old list.
	World := _GCMT_World()
	_GameChatMode_ResetForTest()
	try {
		GameChatMode_Init(World.Ports())
		World.Features["hotstrings"][ConfigLeaf.DISABLED_APPS] := ["notepad.exe"]
		AssertFalse(_HS_DisabledAppsWrite(["notepad.exe"], (Path, Value) => false), "a refused write reports it")
		AssertTrue(GameChatMode_HotstringsOn(), "a refused write does not refresh the game chat mode")
	} finally {
		_GameChatMode_ResetForTest()
	}
}
Test("game chat mode: the hotstrings menu lists the applications without hotstrings (game-chat-mode-hotstring-apps)",
	_GCMT_HotstringAppRows)

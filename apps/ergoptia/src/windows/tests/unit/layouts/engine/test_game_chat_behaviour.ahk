; tests/unit/layouts/engine/test_game_chat_behaviour.ahk

; ==============================================================================
; MODULE: Game Chat Behaviour Tests (Windows)
; DESCRIPTION:
; What the shared vectors and the controller scenario leave out of
; layouts/engine/keylayout/game_chat.ahk and game_chat_mode.ahk: the refused
; chat keys, the chords and the keys that open or close nothing, the settings
; given as copies, the controller before its start, the layout chosen among
; several, a refused or failing layout switch, the resync key following its
; setting, and what the indicator and the menu are told.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_GCB_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index == 1 ? "" : "|") . Item
	return Text
}

; A machine in a game whose chat keys are T and Enter.
_GCB_Game() {
	Machine := GameChat_New()
	GameChat_Focus(Machine, "game.exe", true, ["KeyT", "Enter"])
	return Machine
}

; Presses and releases a key of the machine; returns whether the press changed the mode.
_GCB_Tap(Machine, Code, Mods := 0) {
	Changed := GameChat_Key(Machine, Code, true, Mods)["changed"]
	GameChat_Key(Machine, Code, false, Mods)
	return Changed
}

; Runs Body(World, Ports) on a controller started with fakes, then forgets it.
_GCB_WithController(World, Body, Change := 0) {
	Ports := World.Ports()
	if IsObject(Change)
		Change.Call(Ports)
	_GameChatMode_ResetForTest()
	try {
		GameChatMode_Init(Ports)
		Body.Call(World, Ports)
	} finally _GameChatMode_ResetForTest()
}

_GCB_TapKey(Sc) {
	GameChatMode_OnKey(Sc, true)
	GameChatMode_OnKey(Sc, false)
}





; ================================
; ================================
; ======= 2/ The chat keys =======
; ================================
; ================================

_GCB_ChatKeyValues() {
	AssertTrue(GameChat_ValidKey("KeyT") && GameChat_ValidKey("NumpadEnter"))
	AssertFalse(GameChat_ValidKey("keyt"), "a stored code is exact")
	AssertFalse(GameChat_ValidKey("Escape"), "Escape closes the chat, it opens none")
	AssertFalse(GameChat_ValidKey(1), "a number is no code")
	AssertTrue(GameChat_ValidKeys(["KeyT", "Enter"]))
	AssertFalse(GameChat_ValidKeys([]), "a game needs one chat key")
	AssertFalse(GameChat_ValidKeys("KeyT"), "a text is no list")
	AssertFalse(GameChat_ValidKeys(["KeyT", "Enter", "KeyT"]), "a key is named once")
	AssertFalse(GameChat_ValidKeys(["KeyT", "Escape"]), "every key of the list is checked")
	AssertEqual("T", GameChat_Label("KeyT"))
	AssertEqual("/", GameChat_Label("Slash"))
	AssertThrows(() => GameChat_Label("Escape"), "a code without a label is refused")
	AssertEqual("", GameChat_Format([]))
}
Test("game chat behaviour: a chat key is one of the vocabulary's codes, named once", _GCB_ChatKeyValues)

_GCB_TypedKeys() {
	AssertEqual(0, GameChat_Parse(7)["codes"], "a number was not typed")
	AssertEqual("KeyT|Enter", _GCB_Join(GameChat_Parse("t`tENTER`r`n")["codes"]), "tabs and line breaks separate")
	AssertEqual("Comma", _GCB_Join(GameChat_Parse(",")["codes"]), "a lone comma is the Comma key")
	AssertEqual("KeyT|KeyY", _GCB_Join(GameChat_Parse("t,y")["codes"]), "a comma between keys separates them")
	AssertEqual("Backquote", _GCB_Join(GameChat_Parse("BACKQUOTE")["codes"]), "a code is read in any case")
	Parsed := GameChat_Parse("T, Ctrl, Alt")
	AssertEqual(0, Parsed["codes"], "one wrong key refuses the whole line")
	AssertEqual("Ctrl", Parsed["bad"], "the first wrong key is named as typed")
	AssertEqual("", GameChat_Parse("t")["bad"])
}
Test("game chat behaviour: the typed chat keys are read or the first wrong one is named", _GCB_TypedKeys)

_GCB_SettingsCopies() {
	Own := ["KeyT"], Default := ["Enter", "KeyY"]
	Settings := GameChat_Resolve(Map("layout", Map(ConfigLeaf.GAME_CHAT_KEYS, Map("Game.exe", Own),
		ConfigLeaf.GAME_CHAT_DEFAULT_KEYS, Default)))
	Settings["apps"]["Game.exe"].Push("KeyU"), Settings["default_keys"].Push("KeyU")
	AssertEqual("KeyT", _GCB_Join(Own), "a game's keys are read as a copy")
	AssertEqual("Enter|KeyY", _GCB_Join(Default), "so are the default ones")
	AssertEqual("Enter", _GCB_Join(GameChat_Resolve(Map("layout", 3))["default_keys"]), "no layout section: the default")
	for Outdated in [["KeyT"], Map("", ["KeyT"]), Map(4, ["KeyT"]), Map("game.exe", "KeyT")]
		AssertEqual(0, GameChat_Resolve(Map("layout", Map(ConfigLeaf.GAME_CHAT_KEYS, Outdated)))["apps"].Count,
			"outdated game table #" . A_Index)
	Keys := GameChat_KeysFor(Settings, "windows", "GAME.EXE")
	AssertTrue(Keys["own"], "a game stored in another case")
	AssertEqual("KeyT|KeyU", _GCB_Join(Keys["codes"]))
	AssertFalse(GameChat_KeysFor(Settings, "macos", "game.exe")["own"], "a macOS identity is exact")
	AssertFalse(GameChat_KeysFor(Settings, "windows", "")["own"], "no application has no keys of its own")
	AssertThrows(() => GameChat_AppsWith(Settings, "windows", " ", ["KeyT"]), "keys need a game")
	AssertThrows(() => GameChat_AppsWith(Settings, "windows", "game.exe", ["Escape"]), "wrong keys are refused")
	Chosen := ["KeyI"]
	Apps := GameChat_AppsWith(Settings, "windows", "GAME.exe", Chosen)
	Chosen.Push("KeyO")
	AssertEqual(1, Apps.Count, "the entry in another case is replaced")
	AssertEqual("KeyI", _GCB_Join(Apps["game.exe"]), "with a copy of the chosen keys")
	AssertEqual("KeyT|KeyU", _GCB_Join(Settings["apps"]["Game.exe"]), "the settings read are not modified")
}
Test("game chat behaviour: the settings are copies, a wrong table reads as none", _GCB_SettingsCopies)

_GCB_ListedApps() {
	AssertTrue(GameChat_AppListed([3, "a.exe", " Game.exe "], "windows", "game.EXE"), "past other entries, trimmed")
	AssertFalse(GameChat_AppListed([3, ""], "windows", ""), "no application matches no entry")
	AssertFalse(GameChat_AppListed(Map("game.exe", true), "windows", "game.exe"), "only a list lists")
	AssertFalse(GameChat_AppListed(["game"], "windows", "game.exe"), "the whole name is compared")
	AssertTrue(GameChat_AppListed(["com.a.Game"], "macos", "com.a.Game"))
}
Test("game chat behaviour: an application is listed by its whole identity", _GCB_ListedApps)





; ====================================
; ====================================
; ======= 3/ The state machine =======
; ====================================
; ====================================

_GCB_Chords() {
	for Modifier in ["ctrl", "alt", "meta"] {
		Machine := _GCB_Game()
		AssertFalse(_GCB_Tap(Machine, "KeyT", Map(Modifier, true)), Modifier . "+T is the game's shortcut")
		AssertEqual("game", Machine["state"])
		AssertTrue(_GCB_Tap(Machine, "KeyT"), "T alone opens the chat")
		AssertEqual("chat", Machine["state"])
	}
	Machine := _GCB_Game()
	AssertFalse(_GCB_Tap(Machine, "Escape"), "Escape in the game closes no chat")
	AssertFalse(_GCB_Tap(Machine, "NumpadEnter"), "a send key that is not the game's chat key opens nothing")
	AssertTrue(_GCB_Tap(Machine, "Enter", Map("shift", true)), "Shift is no chord on the chat key")
	AssertFalse(_GCB_Tap(Machine, "Space"), "a typed key keeps the chat open")
	AssertFalse(_GCB_Tap(Machine, "NumpadEnter", Map("shift", true)), "Shift+NumpadEnter is a new line too")
	AssertTrue(_GCB_Tap(Machine, "Escape", Map("shift", true)), "Escape closes the chat even with Shift")
	AssertEqual("game", Machine["state"])
}
Test("game chat behaviour: only the chat key alone opens, a send or cancel key closes", _GCB_Chords)

_GCB_FocusKeys() {
	Machine := GameChat_New()
	AssertThrows(() => GameChat_Focus(Machine, "game.exe", true), "a game needs its chat keys")
	AssertEqual("none", Machine["state"], "a refused focus changes nothing")
	AssertFalse(GameChat_Focus(Machine, "", false), "from no game to no game")
	Machine := _GCB_Game()
	_GCB_Tap(Machine, "KeyT")
	AssertFalse(GameChat_Focus(Machine, "game.exe", true, ["KeyY"]), "new chat keys in the same game")
	AssertEqual("chat", Machine["state"], "keep its chat open")
	_GCB_Tap(Machine, "Escape")
	AssertFalse(_GCB_Tap(Machine, "KeyT"), "the old chat key is a game key again")
	AssertTrue(_GCB_Tap(Machine, "KeyY"), "the new one opens the chat")
	AssertTrue(GameChat_Focus(Machine, "second.exe", true, ["KeyY"]), "another game starts in game mode")
	AssertEqual("game", Machine["state"])
	AssertEqual("second.exe", Machine["app"])
	AssertTrue(GameChat_Focus(Machine, "second.exe", false), "the same application taken off the list")
	AssertEqual("none", Machine["state"])
	AssertEqual(0, Machine["keys"].Count, "no chat key is left outside a game")
	AssertEqual("none", GameChat_Key(Machine, "KeyY", false)["mode"], "a release without its press follows the state")
}
Test("game chat behaviour: a focus takes the game's keys and keeps its own open chat", _GCB_FocusKeys)





; =================================
; =================================
; ======= 4/ The controller =======
; =================================
; =================================

_GCB_BeforeStart() {
	_GameChatMode_ResetForTest()
	AssertFalse(GameChatMode_InGameMode(), "no game before the start")
	AssertTrue(GameChatMode_TypingOn() && GameChatMode_HotstringsOn(), "Ergopti types before the start")
	AssertEqual("none", GameChatMode_State())
	AssertFalse(GameChatMode_LacksQwerty())
	Passing := true
	AssertFalse(GameChatMode_OwnsPassThrough(&Passing), "the game keys decide alone before the start")
	AssertFalse(Passing)
	AssertEqual("none", GameChatMode_OnKey(0x14, true))
	AssertFalse(GameChatMode_Resync())
	AssertFalse(GameChatMode_TryResyncChord("SC029"))
	Last := GameChatMode_LastGame()
	AssertEqual("", Last["app"]), AssertEqual(0, Last["hwnd"])
	for Name, Held in GameChatMode_HeldMods()
		AssertFalse(Held, Name . " is held by nobody")
}
Test("game chat behaviour: a controller not started leaves Ergopti typing", _GCB_BeforeStart)

_GCB_Modifiers() => _GCB_WithController(_GCMT_World(), _GCB_ModifiersBody)
_GCB_ModifiersBody(World, Ports) {
	GameChatMode_OnKey(0x2A, true)
	AssertFalse(GameChatMode_HeldMods()["shift"], "outside a game no key is followed")
	World.Focus("game.exe")
	for Expected in [[0x2A, "shift"], [0x36, "shift"], [0x1D, "ctrl"], [0x11D, "ctrl"], [0x38, "alt"],
			[0x15B, "meta"], [0x15C, "meta"]] {
		GameChatMode_OnKey(Expected[1], true)
		for Name, Held in GameChatMode_HeldMods()
			AssertEqual(Name == Expected[2], Held ? true : false, Format("SC{:03X} down: {}", Expected[1], Name))
		GameChatMode_OnKey(Expected[1], false)
		AssertFalse(GameChatMode_HeldMods()[Expected[2]], Format("SC{:03X} up", Expected[1]))
	}
	GameChatMode_OnKey(0x138, true)
	for Name, Held in GameChatMode_HeldMods()
		AssertFalse(Held, "AltGr is no " . Name)
	GameChatMode_OnKey(0x38, true)
	AssertTrue(GameChatMode_HeldMods()["alt"], "left Alt with AltGr is Alt")
	GameChatMode_OnKey(0x138, false), GameChatMode_OnKey(0x38, false)
	GameChatMode_OnKey(0x1E, true)
	for Name, Held in GameChatMode_HeldMods()
		AssertFalse(Held, "a letter is no " . Name)
}
Test("game chat behaviour: each modifier key is followed in a game by its scan code", _GCB_Modifiers)

_GCB_LastGame() => _GCB_WithController(_GCMT_World(), _GCB_LastGameBody, (Ports) => Ports["hwnd"] := () => 0x77)
_GCB_LastGameBody(World, Ports) {
	AssertEqual(0, GameChatMode_LastGame()["hwnd"], "notepad was no game")
	World.Focus("game.exe")
	Ports["hwnd"] := () => 0x88
	World.Focus("notepad.exe")
	Last := GameChatMode_LastGame()
	AssertEqual("game.exe", Last["app"], "the menu keeps the last game after the focus left it")
	AssertEqual(0x77, Last["hwnd"])
}
Test("game chat behaviour: the menu remembers the last game in front and its window", _GCB_LastGame)

_GCB_QwertyChoice() {
	Choices := [Map("id", "0000040C", "hkl", 1), Map("id", "00000409", "hkl", 0x04090409),
		Map("id", "00000809", "hkl", 0x04090409)]
	_GCB_WithController(_GCMT_World(Choices), (World, Ports) => (World.Focus("game.exe"),
		AssertEqual("00000409", _GCB_Join(World.Selected), "the first installed QWERTY layout"),
		World.Focus("game.exe"),
		AssertEqual(1, World.Selected.Length, "the same game asks for nothing more")))
	World := _GCMT_World(Choices)
	World.Active := "00000809"
	_GCB_WithController(World, (World, Ports) => (World.Focus("game.exe"),
		AssertEqual(0, World.Selected.Length, "a window already on any QWERTY layout keeps it"),
		AssertFalse(GameChatMode_LacksQwerty()),
		World.Focus("notepad.exe"),
		AssertEqual(0, World.Selected.Length, "nothing switched: nothing given back")))
}
Test("game chat behaviour: game mode takes the first QWERTY layout, or keeps the active one", _GCB_QwertyChoice)

_GCB_RefusedSwitch() {
	Accepts := false, Asked := []
	Refusing := (Ports) => Ports["select"] := (Klid) => (Asked.Push(Klid), Accepts)
	_GCB_WithController(_GCMT_World(), _GCB_RefusedSwitchBody.Bind(Asked, () => Accepts := true), Refusing)
}
_GCB_RefusedSwitchBody(Asked, Accept, World, Ports) {
	World.Focus("game.exe")
	AssertEqual("00000409", _GCB_Join(Asked))
	_GCB_TapKey(0x14)
	AssertEqual("chat", GameChatMode_State(), "a refused layout does not stop the mode")
	AssertEqual("00000409", _GCB_Join(Asked), "nothing was switched: the chat gives nothing back")
	Accept.Call()
	_GCB_TapKey(0x1C)
	AssertEqual("00000409|00000409", _GCB_Join(Asked), "the next game mode asks again")
	_GCB_TapKey(0x14)
	AssertEqual("0000040C", Asked[3], "and the user's layout comes back for the chat")
}
Test("game chat behaviour: a refused layout is not taken as switched", _GCB_RefusedSwitch)

_GCB_FailingPorts() {
	Fail(*) {
		throw Error("refused")
	}
	FailPorts(Ports) {
		Ports["choices"] := Fail, Ports["lock"] := Fail
	}
	_GCB_WithController(_GCMT_World(), _GCB_FailingPortsBody.Bind(Fail), FailPorts)
}
_GCB_FailingPortsBody(Fail, World, Ports) {
	World.Focus("game.exe")
	AssertEqual("game", GameChatMode_State(), "unreadable layouts do not stop game mode")
	_GCB_TapKey(0x14)
	AssertEqual(true, _GCMT_Last(World.Shown), "nor the chat indicator")
	Ports["app"] := Fail
	GameChatMode_OnForeground()
	AssertEqual("chat", GameChatMode_State(), "an unreadable foreground keeps the last decision")
}
Test("game chat behaviour: a failing layout, lock or foreground read keeps the modes working", _GCB_FailingPorts)

_GCB_InstalledRoute() {
	World := _GCMT_World()
	World.Installed := "A000040C"
	_GCB_WithController(World, _GCB_InstalledRouteBody)
}
_GCB_InstalledRouteBody(World, Ports) {
	Asked := []
	Ports["route"] := (App, Klid) => (Asked.Push(App . " " . Klid), Map("strategy", World.Route))
	World.Focus("game.exe")
	_GCB_TapKey(0x14)
	AssertEqual("game.exe A000040C", _GCB_Join(Asked), "the route is the game's with its installed layout")
	AssertEqual("0000040C", _GCMT_Last(World.Selected), "a route that types letters keeps the user's layout")
	AssertTrue(GameChatMode_OwnsPassThrough(&Passing))
	AssertFalse(Passing, "Ergopti emulates in the chat: no key passes through")
}
Test("game chat behaviour: the chat switches to the installed layout only on that route", _GCB_InstalledRoute)

_GCB_ResyncKey() => _GCB_WithController(_GCMT_World(), _GCB_ResyncKeyBody)
_GCB_ResyncKeyBody(World, Ports) {
	Registered := Map()
	for Key, Code in Map("F12", "SC058", "Backquote", "SC029") {
		World.Features["layout"][ConfigLeaf.GAME_CHAT_RESYNC_KEY] := Key
		GameChatMode_Refresh()
		GameChatMode_Refresh()
	}
	for Sc in World.Registered
		Registered[Sc] := Registered.Get(Sc, 0) + 1
	AssertEqual(2, Registered.Count, "one chord per resync key ever chosen")
	AssertEqual(1, Registered["SC058"]), AssertEqual(1, Registered["SC029"], "registered once however often it is chosen")
	World.Features["layout"][ConfigLeaf.GAME_CHAT_RESYNC_KEY] := "F12"
	GameChatMode_Refresh()
	World.Focus("game.exe")
	_GCB_TapKey(0x14)
	AssertFalse(GameChatMode_TryResyncChord("SC029"), "the former resync key is a layer key again")
	AssertEqual("chat", GameChatMode_State())
	AssertTrue(GameChatMode_TryResyncChord("SC058"))
	AssertEqual("game", GameChatMode_State())
	AssertTrue(GameChatMode_TryResyncChord("SC058"), "in game mode the chord is still the resync's")
	AssertFalse(GameChatMode_Resync(), "with nothing left to change")
}
Test("game chat behaviour: the resync chord follows its setting", _GCB_ResyncKey)

_GCB_IndicatorCalls() {
	Calls := []
	_GCB_WithController(_GCMT_World(), _GCB_IndicatorCallsBody.Bind(Calls), (Ports) => (Ports["hwnd"] := () => 0x55,
		Ports["indicator"] := (Visible, Hwnd) => Calls.Push((Visible ? "show " : "hide ") . Hwnd)))
}
_GCB_IndicatorCallsBody(Calls, World, Ports) {
	GameChatMode_OnPause(true)
	World.Focus("game.exe")
	_GCB_TapKey(0x14)
	AssertEqual("", _GCB_Join(Calls), "a chat opened while paused shows nothing")
	GameChatMode_OnPause(false)
	AssertEqual("show 85", _GCB_Join(Calls), "the resume shows it on the game's window")
	World.Focus("game.exe")
	AssertEqual(1, Calls.Length, "the chat still open is not drawn again")
	Ports["indicator"] := (*) => _GCB_Fail()
	World.Focus("notepad.exe")
	AssertEqual("none", GameChatMode_State(), "an indicator that fails does not keep the mode")
}
_GCB_Fail() {
	throw Error("refused")
}
Test("game chat behaviour: the indicator is drawn once per change, never while paused", _GCB_IndicatorCalls)

_GCB_HotstringSettings() => _GCB_WithController(_GCMT_World(), _GCB_HotstringSettingsBody)
_GCB_HotstringSettingsBody(World, Ports) {
	World.Features["hotstrings"] := Map(ConfigLeaf.DISABLED_APPS, "notepad.exe")
	GameChatMode_Refresh()
	AssertTrue(GameChatMode_HotstringsOn(), "a text in place of the list disables nothing")
	World.Features["hotstrings"] := 3
	GameChatMode_Refresh()
	AssertTrue(GameChatMode_HotstringsOn(), "neither does an outdated section")
	World.Features["hotstrings"] := Map(ConfigLeaf.DISABLED_APPS, ["notepad.exe"])
	GameChatMode_Refresh()
	AssertFalse(GameChatMode_HotstringsOn())
}
Test("game chat behaviour: an outdated list of applications disables no hotstring", _GCB_HotstringSettings)

; Q, W and Y of the real layouts decide, not the language of the layout.
_GCB_QwertyLetters() {
	AssertFalse(GameChatMode_IsQwerty(0), "no layout is no QWERTY")
	Checked := 0
	for Klid, Expected in Map("00000409", true, "0000040C", false, "00000407", false) {
		Hkl := _GKB_Layout(Klid)
		; A host may answer another layout for one it does not have: its language tells.
		if !Hkl || (Hkl & 0xFFFF) != Integer("0x" . SubStr(Klid, 5))
			continue
		AssertEqual(Expected, GameChatMode_IsQwerty(Hkl) ? true : false, Klid)
		Checked += 1
	}
	if !Checked
		TestNotExecuted("This host loads none of the US, French and German layouts; install one.")
}
Test("game chat behaviour: a layout is QWERTY by its letters, neither AZERTY nor QWERTZ", _GCB_QwertyLetters)

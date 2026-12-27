; tests/unit/layouts/engine/test_game_keys_behaviour.ahk

; ==============================================================================
; MODULE: Game Keys Behavior Tests (Windows)
; DESCRIPTION:
; The parts of layouts/engine/keylayout/game_keys.ahk the shared vectors do not
; reach: the refused values and identities, the exact limits of the held-key
; rule, the keystroke Windows names for a character, the up owed to every down
; when the held identity changes, and the layout a game window is given and
; gives back when Windows refuses, when it is still in front, or when there is
; nothing to give back.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body(Sent) with the release hotkeys registered on a recorder and every
; send recorded, then restores the feature settings, the emulation and the hook.
_GKB_WithKeys(Choice, Apps, Body) {
	global _SendHook, Features, KLE_Model, KLE_Ergopti, _Stub_LastChars
	Saved := [_SendHook, Features, KLE_Model, KLE_Ergopti, _Stub_LastChars]
	Sent := []
	_GameKeys_ResetForTest()
	try {
		GameKeys_RegisterReleases((*) => 0, (*) => 0)
		_SendHook := (Fn, Keys) => (Sent.Push(Fn . " " . Keys), true)
		_Stub_LastChars := []
		KLE_Model := Map(), KLE_Ergopti := true
		Features := Map("layout", Map(ConfigLeaf.GAME_KEYS, Choice, ConfigLeaf.GAME_KEYS_APPS, Apps))
		Body.Call(Sent)
	} finally {
		_SendHook := Saved[1], Features := Saved[2], KLE_Model := Saved[3], KLE_Ergopti := Saved[4]
		_Stub_LastChars := Saved[5]
		_GameKeys_ResetForTest()
	}
}

; TryHold's ports: a layout typing Char with Vk unshifted, nothing held.
_GKB_Ports(Vk, App := "game.exe", Klid := "") {
	return Map("step", (Text) => Map("vk", Vk, "mods", []), "held", () => Map(),
		"app", () => App, "klid", () => Klid)
}

_GKB_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index == 1 ? "" : "|") . Item
	return Text
}





; ===========================
; ===========================
; ======= 2/ Settings =======
; ===========================
; ===========================

_GKB_RefusedValues() {
	AssertTrue(GameKeys_ValidChoice("physical") && GameKeys_ValidChoice("letters"), "both choices of the manifest")
	AssertFalse(GameKeys_ValidChoice("Letters"), "the stored spelling is exact")
	AssertFalse(GameKeys_ValidChoice(""), "nothing is no choice")
	AssertFalse(GameKeys_ValidChoice(0), "a number is no choice")
	AssertTrue(GameKeys_ValidApps(Map()), "an empty table holds no wrong entry")
	AssertTrue(GameKeys_ValidApps(Map("a.exe", "physical", "b.exe", "letters")))
	AssertFalse(GameKeys_ValidApps(["a.exe"]), "a list is no table")
	AssertFalse(GameKeys_ValidApps(Map("", "physical")), "an entry needs an application")
	AssertFalse(GameKeys_ValidApps(Map(7, "physical")), "a number names no application")
	AssertFalse(GameKeys_ValidApps(Map("a.exe", "physical", "b.exe", "wasd")), "one wrong choice refuses the table")
}
Test("game keys behavior: only the manifest's choices and named applications are settings", _GKB_RefusedValues)

_GKB_Identities() {
	AssertEqual("game.exe", GameKeys_AppKey("windows", " `t`r`nGame.EXE`n "), "Windows: trimmed, case ignored")
	AssertEqual("unciv", GameKeys_AppKey("linux", "Unciv"), "Linux: case ignored")
	AssertEqual("com.a.Game", GameKeys_AppKey("macos", " com.a.Game "), "macOS: trimmed, case kept")
	AssertEqual("", GameKeys_AppKey("windows", 0), "a number is no identity")
	AssertThrows(() => GameKeys_AppKey("android", "game"), "an unknown platform is a programming error")
	Settings := Map("choice", "physical", "apps", Map("Game.exe", "letters", "other.exe", "physical"))
	AssertTrue(GameKeys_IsGame(Settings, "windows", "GAME.exe"), "a listed application is a game, whatever its case")
	AssertTrue(GameKeys_IsGame(Settings, "windows", "other.exe"), "even when its choice is the global one")
	AssertFalse(GameKeys_IsGame(Settings, "windows", "notepad.exe"), "an unlisted one is not")
	AssertFalse(GameKeys_IsGame(Settings, "windows", ""), "no application is no game")
	AssertFalse(GameKeys_IsGame(Settings, "macos", "game.exe"), "a macOS identity is exact")
	AssertThrows(() => GameKeys_AppsWith(Settings, "windows", "  ", "letters"), "a choice needs an application")
	AssertThrows(() => GameKeys_AppsWith(Settings, "windows", "game.exe", "wasd"), "an unknown choice is refused")
	Apps := GameKeys_AppsWith(Settings, "windows", "GAME.EXE", "physical")
	AssertEqual(2, Apps.Count, "the other spelling is replaced, the other game kept")
	AssertEqual("physical", Apps["game.exe"])
	AssertEqual("physical", Apps["other.exe"])
	AssertEqual("letters", Settings["apps"]["Game.exe"], "the settings read are not modified")
}
Test("game keys behavior: an application is matched and stored by its identity", _GKB_Identities)

_GKB_ResolveCopies() {
	Stored := Map("game.exe", "letters")
	Settings := GameKeys_Resolve(Map("layout", Map(ConfigLeaf.GAME_KEYS_APPS, Stored)))
	Settings["apps"]["added.exe"] := "physical"
	AssertEqual(1, Stored.Count, "the resolved table is a copy of the stored one")
	for Source in [Map(), Map("layout", "outdated")] {
		Settings := GameKeys_Resolve(Source)
		AssertEqual("physical", Settings["choice"], "no layout section reads as the default")
		AssertEqual(0, Settings["apps"].Count)
	}
	AssertEqual("physical", GameKeys_Resolve(Map("layout", Map(ConfigLeaf.GAME_KEYS, 3)))["choice"],
		"a number reads as the default")
}
Test("game keys behavior: the settings are a copy, an absent section reads as the defaults", _GKB_ResolveCopies)

_GKB_RouteRefusals() {
	AssertThrows(() => GameKeys_Route("android", "emulation", "letters", Map()), "unknown platform")
	AssertThrows(() => GameKeys_Route("windows", "emulation", "wasd", Map()), "unknown choice")
	AssertThrows(() => GameKeys_Route("windows", "typing", "letters", Map()), "unknown mode")
	AssertThrows(() => GameKeys_Route("macos", "typing", "letters", Map()), "unknown mode, on every platform")
	AssertEqual("split_event", GameKeys_Route("windows", "emulation", "physical", 0)["strategy"],
		"capabilities not given are absent")
	AssertEqual("split_event", GameKeys_Route("windows", "emulation", "physical", Map("game", true))["strategy"],
		"a game without the installed layout has nothing to switch to")
}
Test("game keys behavior: a route is refused for an unknown platform, choice or mode", _GKB_RouteRefusals)





; ================================
; ================================
; ======= 3/ The held rule =======
; ================================
; ================================

_GKB_HeldLimits() {
	Plain := Map("mods", [])
	AssertTrue(GameKeys_HeldAdmissible(Chr(0x1F600), Plain, Map()), "a surrogate pair is one character")
	AssertFalse(GameKeys_HeldAdmissible(Chr(0x1F600) . "a", Plain, Map()), "a pair and a letter are two")
	AssertFalse(GameKeys_HeldAdmissible("ab", Plain, Map()), "two letters are two")
	AssertFalse(GameKeys_HeldAdmissible("", Plain, Map()), "no text")
	AssertFalse(GameKeys_HeldAdmissible(5, Plain, Map()), "a number is no text")
	AssertFalse(GameKeys_HeldAdmissible("a", Map("vk", 65), Map()), "a step that names no modifiers")
	AssertFalse(GameKeys_HeldAdmissible("a", Map("mods", "shift"), Map()), "modifiers are a list")
	AssertTrue(GameKeys_HeldAdmissible("a", Plain, 0), "nothing known held is nothing held")
	AssertFalse(GameKeys_HeldAdmissible("a", Map("mods", ["other"]), Map()), "a modifier the hold cannot reproduce")
	Both := Map("mods", ["shift", "altgr"])
	AssertTrue(GameKeys_HeldAdmissible("a", Both, Map("shift", true, "altgr", true)))
	AssertFalse(GameKeys_HeldAdmissible("a", Both, Map("shift", true)), "AltGr missing")
	AssertFalse(GameKeys_HeldAdmissible("a", Both, Map("altgr", true)), "Shift missing")
	AssertFalse(GameKeys_HeldAdmissible("a", Plain, Map("altgr", true)), "AltGr held in excess")
	AssertFalse(GameKeys_HeldAdmissible("a", Plain, Map("caps_lock", true)), "Caps Lock would change it")
	AssertFalse(GameKeys_HeldAdmissible("a", Plain, Map("virtual", true)), "Ctrl, Alt or Win would change it")
}
Test("game keys behavior: one character typed with exactly the held modifiers goes out held", _GKB_HeldLimits)

; A layout of this Windows, 0 when it cannot load it.
_GKB_Layout(Klid) {
	return DllCall("LoadKeyboardLayoutW", "Str", Klid, "UInt", 0x80, "Ptr")
}

_GKB_WindowsStep() {
	Hkl := _GKB_Layout("00000409")
	if !Hkl
		TestNotExecuted("This host cannot load the US keyboard layout (00000409); install it.")
	Step := GameKeys_WindowsStep("e", Hkl)
	AssertEqual(0x45, Step["vk"], "e is the E key")
	AssertEqual("", _GKB_Join(Step["mods"]), "typed without a modifier")
	Step := GameKeys_WindowsStep("E", Hkl)
	AssertEqual(0x45, Step["vk"])
	AssertEqual("shift", _GKB_Join(Step["mods"]), "E is Shift and the E key")
	AssertEqual("other", _GKB_Join(GameKeys_WindowsStep(Chr(5), Hkl)["mods"]),
		"Ctrl+E alone is no AltGr level: the hold cannot reproduce it")
	AssertEqual(0, GameKeys_WindowsStep("★", Hkl), "no US key types ★")
	AssertEqual(0, GameKeys_WindowsStep("e", 0), "no layout, no key")
	AssertEqual(0, GameKeys_WindowsStep("", Hkl), "no character, no key")
	AssertEqual(0, GameKeys_WindowsStep(Chr(0x10065), Hkl),
		"a character past the BMP is not the key of its low 16 bits")
}
Test("game keys behavior: Windows names the key and the level of a character", _GKB_WindowsStep)





; ============================
; ============================
; ======= 4/ Held keys =======
; ============================
; ============================

_GKB_IdentityChange() => _GKB_WithKeys("letters", Map(), _GKB_IdentityChangeBody)
_GKB_IdentityChangeBody(Sent) {
	global _GK_Held
	AssertTrue(GameKeys_TryHold("SC012", "e", _GKB_Ports(0x45)))
	AssertEqual("e", _GK_Held["SC012"]["char"], "the held character is kept with its key")
	AssertTrue(GameKeys_TryHold("SC012", "a", _GKB_Ports(0x41)), "the physical key now types another letter")
	AssertEqual("SendEvent {Blind}{vk45 down}|SendEvent {Blind}{vk45 up}|SendEvent {Blind}{vk41 down}", _GKB_Join(Sent),
		"the first key gets its up before the second goes down")
	AssertTrue(GameKeys_TryHold("SC013", "i", _GKB_Ports(0x09)), "a second physical key")
	AssertEqual("SendEvent {Blind}{vk09 down}", Sent[4], "a virtual key is written on two digits")
	AssertTrue(_GameKeys_HeldCriterion("SC012") && _GameKeys_HeldCriterion("SC013"), "both releases are the driver's")
	Sent.Length := 0
	AssertEqual(2, GameKeys_ReleaseAll(), "a suspend counts every key it releases")
	AssertEqual("SendEvent {Blind}{vk41 up}|SendEvent {Blind}{vk09 up}", _GKB_Join(Sent))
	AssertFalse(_GameKeys_HeldCriterion("SC012"), "a released key's release is its own again")
	AssertEqual(0, GameKeys_ReleaseAll(), "nothing is left to release")
	AssertEqual(2, Sent.Length)
}
Test("game keys behavior: every down gets its up when the held identity changes", _GKB_IdentityChange)

_GKB_LastCharacter() => _GKB_WithKeys("letters", Map(), _GKB_LastCharacterBody)
_GKB_LastCharacterBody(Sent) {
	; layout.ahk, which owns this function, registers hotkeys: the suite loads without it.
	global _Stub_LastChars, _EmitReachedScreen
	Reached := true
	try {
		_EmitReachedScreen := () => Reached
		GameKeys_TryHold("SC012", "e", _GKB_Ports(0x45))
		AssertEqual("e", _GKB_Join(_Stub_LastChars), "a character on screen is the last one sent")
		Reached := false
		AssertTrue(GameKeys_TryHold("SC013", "a", _GKB_Ports(0x41)), "the key still goes out held")
		AssertEqual("e", _GKB_Join(_Stub_LastChars), "but one an armed dead key took is not the last one")
	} finally _EmitReachedScreen := unset
}
Test("game keys behavior: a held character is recorded only when it reached the screen", _GKB_LastCharacter)

_GKB_ReleaseRoster() {
	Names := [], Callbacks := Map(), Criteria := []
	_GameKeys_ResetForTest()
	try {
		Count := GameKeys_RegisterReleases(
			(Name, Callback, Options) => (Names.Push(Name), Callbacks[Name] := Callback),
			(Criterion := 0) => (Criterion ? Criteria.Push(Criterion) : 0))
		; SC002 to SC035 is 52 keys, less the five excluded, plus the ISO key.
		AssertEqual(48, Count)
		AssertEqual("*SC002 Up", Names[1], "from the 1 key")
		AssertEqual("*SC035 Up", Names[47], "to the last key of the bottom row")
		AssertEqual("*SC056 Up", Names[48], "then the ISO key")
		for Excluded in ["SC00E", "SC00F", "SC01C", "SC01D", "SC02A"]
			AssertFalse(Callbacks.Has("*" . Excluded . " Up"), Excluded . " keeps its own release")
		AssertThrows(() => GameKeys_RegisterReleases((*) => 0, (*) => 0), "registered once")
		_GKB_CheckReleaseHotkey(Callbacks["*SC012 Up"], Criteria)
	} finally _GameKeys_ResetForTest()
}

; The registered hotkey of SC012 releases SC012, under SC012's own criterion.
_GKB_CheckReleaseHotkey(Callback, Criteria) {
	global _GK_Held, _SendHook
	Saved := _SendHook, Sent := []
	try {
		_SendHook := (Fn, Keys) => (Sent.Push(Keys), true)
		_GK_Held["SC012"] := Map("keys", "vk45", "char", "e")
		Live := 0
		for Criterion in Criteria
			Live += Criterion.Call("*SC012 Up") ? 1 : 0
		AssertEqual(1, Live, "one held key makes one release hotkey live")
		Callback.Call("*SC012 Up")
		AssertEqual("{Blind}{vk45 up}", _GKB_Join(Sent))
		AssertEqual(0, _GK_Held.Count)
	} finally _SendHook := Saved
}
Test("game keys behavior: the release hotkeys cover the typing keys and nothing else", _GKB_ReleaseRoster)





; ==================================
; ==================================
; ======= 5/ The game window =======
; ==================================
; ==================================

_GKB_EmulatesErgopti() {
	global KLE_Model, KLE_Ergopti, Features
	Saved := [KLE_Model, KLE_Ergopti, Features]
	try {
		KLE_Model := Map(), KLE_Ergopti := true
		Features := Map("layout", Map(ConfigLeaf.ERGOPTI_BASE, false))
		AssertTrue(GameKeys_EmulatesErgopti(), "a registry layout of the Ergopti family")
		KLE_Ergopti := false
		Features := Map("layout", Map(ConfigLeaf.ERGOPTI_BASE, true))
		AssertFalse(GameKeys_EmulatesErgopti(), "another registry layout, whatever the built-in switch says")
		KLE_Model := 0
		AssertTrue(GameKeys_EmulatesErgopti(), "no registry layout: the built-in base")
		Features := Map("layout", Map(ConfigLeaf.ERGOPTI_BASE, false))
		AssertFalse(GameKeys_EmulatesErgopti(), "nothing is emulated")
		Features := Map()
		AssertFalse(GameKeys_EmulatesErgopti(), "settings without a layout section")
		; The installed Ergopti layout types what an Ergopti emulation types, no other one.
		Features := Map("layout", Map(ConfigLeaf.GAME_KEYS_APPS, Map("game.exe", "physical"), ConfigLeaf.ERGOPTI_BASE, true))
		AssertEqual("switch_to_installed", GameKeys_EmulationRoute("game.exe", "A000040C")["strategy"])
		AssertEqual("split_event", GameKeys_EmulationRoute("game.exe", "")["strategy"], "not installed")
		AssertEqual("split_event", GameKeys_EmulationRoute("notepad.exe", "A000040C")["strategy"], "not a game")
		Features["layout"][ConfigLeaf.ERGOPTI_BASE] := false
		AssertEqual("split_event", GameKeys_EmulationRoute("game.exe", "A000040C")["strategy"], "not Ergopti's letters")
	} finally KLE_Model := Saved[1], KLE_Ergopti := Saved[2], Features := Saved[3]
}
Test("game keys behavior: a game switches to the installed layout only for an Ergopti emulation", _GKB_EmulatesErgopti)

; A world of windows: the one in front, its executable, and the layouts asked for.
class _GKB_Window {
	Hwnd := 1
	App := "game.exe"
	Klid := "A000040C"
	Active := "0000040C"
	Accepts := true
	Selected := []
	Ports() {
		World := this
		return Map("hwnd", () => World.Hwnd, "app", () => World.App, "klid", () => World.Klid,
			"active", () => World.Active, "select", (Klid) => (World.Selected.Push(Klid), World.Accepts),
			"defer", () => 0)
	}
	Front(Hwnd, App) {
		this.Hwnd := Hwnd, this.App := App
		return GameKeys_PassThroughDecide(this.Ports())
	}
}

_GKB_WindowLayouts() => _GKB_WithKeys("physical", Map("game.exe", "physical", "second.exe", "physical"), _GKB_WindowLayoutsBody)
_GKB_WindowLayoutsBody(Sent) {
	World := _GKB_Window()
	AssertTrue(World.Front(1, "game.exe"))
	AssertTrue(World.Front(1, "notepad.exe"), "a decided window is not decided again")
	AssertTrue(World.Front(2, "second.exe"), "a second game right after the first")
	AssertEqual("A000040C", _GKB_Join(World.Selected), "the layout already given is not asked for again")
	AssertFalse(World.Front(3, "notepad.exe"))
	AssertEqual("A000040C|0000040C", _GKB_Join(World.Selected), "the user's layout comes back")
	AssertFalse(World.Front(4, "code.exe"))
	AssertEqual(2, World.Selected.Length, "and only once")
	AssertFalse(GameKeys_PassThrough(World.Ports()), "the criterion reads the last decision")
}
Test("game keys behavior: consecutive games share one switch, given back once", _GKB_WindowLayouts)

_GKB_RefusedSwitch() => _GKB_WithKeys("physical", Map("game.exe", "physical"), _GKB_RefusedSwitchBody)
_GKB_RefusedSwitchBody(Sent) {
	World := _GKB_Window()
	World.Accepts := false
	AssertFalse(World.Front(1, "game.exe"), "a refused switch leaves the emulation typing")
	AssertFalse(GameKeys_PassThrough(World.Ports()))
	AssertFalse(World.Front(2, "notepad.exe"))
	AssertEqual("A000040C", _GKB_Join(World.Selected), "nothing was switched: nothing is given back")
	World.Accepts := true
	; The user already typed with the Ergopti layout, then with an unreadable one.
	for Active in ["A000040C", ""] {
		World.Selected := [], World.Active := Active
		AssertTrue(World.Front(10 + A_Index * 2, "game.exe"))
		AssertFalse(World.Front(11 + A_Index * 2, "notepad.exe"))
		AssertEqual("A000040C", _GKB_Join(World.Selected), "no other layout to give back after « " . Active . " »")
	}
}
Test("game keys behavior: a refused switch and an absent previous layout give nothing back", _GKB_RefusedSwitch)

_GKB_UndecidedWindow() => _GKB_WithKeys("physical", Map("game.exe", "physical"), _GKB_UndecidedWindowBody)
_GKB_UndecidedWindowBody(Sent) {
	global _GK_Pass, _GK_Game, _GK_ReleaseScans
	World := _GKB_Window()
	Deferred := 0
	Ports := World.Ports()
	Ports["defer"] := () => Deferred += 1
	World.Front(1, "game.exe")
	AssertTrue(GameKeys_PassThrough(Ports))
	AssertEqual(0, Deferred, "a decided window defers nothing")
	GameKeys_Invalidate()
	AssertFalse(GameKeys_PassThrough(Ports), "a settings change forgets the decision")
	AssertEqual(1, Deferred)
	AssertEqual("physical", _GK_Game["settings"]["choice"], "and publishes the settings")
	; Before the release hotkeys exist no window is decided, asked for or deferred.
	Scans := _GK_ReleaseScans
	try {
		_GK_ReleaseScans := Map()
		AssertFalse(GameKeys_PassThrough(Ports))
		AssertEqual(1, Deferred, "nothing is deferred before registration")
		AssertFalse(GameKeys_PassThroughDecide(Ports))
		AssertEqual(-1, _GK_Pass["hwnd"], "no decision is recorded before registration")
		World.Hwnd := 9
		GameKeys_OnForeground(Ports)
		AssertEqual(9, _GK_Game["hwnd"], "the published settings still decide whether it is a game")
		AssertTrue(_GK_Game["game"])
		AssertEqual(-1, _GK_Pass["hwnd"])
		_GK_Game := Map("hwnd", -1, "game", false, "settings", 0)
		GameKeys_OnForeground(Ports)
		AssertEqual(-1, _GK_Game["hwnd"], "with neither settings nor hotkeys nothing is decided")
	} finally _GK_ReleaseScans := Scans
	GameKeys_OnForeground(Ports)
	AssertEqual(-1, _GK_Game["hwnd"], "without settings no window is a game")
	AssertEqual(9, _GK_Pass["hwnd"], "with the hotkeys its layout is decided")
}
Test("game keys behavior: a window is decided from what is published, and again after a change", _GKB_UndecidedWindow)

_GKB_InstalledLayoutTrust() {
	AssertTrue(GameKeys_InstalledKlidCurrent(0xFFFFFF00, -1, -1, 0x10, 0x111), "the tick wrap is 0x110 ms, not a jump back")
	AssertFalse(GameKeys_InstalledKlidCurrent(0xFFFFFF00, -1, -1, 0x10, 0x110))
	AssertTrue(GameKeys_InstalledKlidCurrent(1000, 0, 0, 9000, 1), "a count of zero is a running watch")
	AssertFalse(GameKeys_InstalledKlidCurrent(1000, -1, 0, 9000, 8000), "read before the watch: its trust period")
	AssertTrue(GameKeys_InstalledKlidCurrent(1000, -1, 0, 8999, 8000))
	AssertFalse(GameKeys_InstalledKlidCurrent(0, 4, 4, 9000, 8000), "a lookup never made is not current")
}
Test("game keys behavior: a lookup stays current by the watch's count, else by its age", _GKB_InstalledLayoutTrust)

; A held key's send was no segment: Windows held one for 4 s, and the stall alarm
; could only say « a call the profiler does not see » (held-send-segment).
_GKB_HeldSendIsTimed() {
	global _SendHook
	Saved := IsSet(_SendHook) ? _SendHook : 0
	SlowMs := 60
	_HotPathResetForTest()
	LoggerSetTestSink((*) => 0)
	try {
		_SendHook := (*) => _GKB_HoldThread(SlowMs)
		_GameKeys_Send("{Blind}{vk49 down}")
		Culprit := HotPath_TakeStallCulprit()
		Assert(IsObject(Culprit), "a slow send is offered to the stall alarm")
		AssertEqual("GameKeys.Send", Culprit.Segment)
		AssertTrue(Culprit.OwnMs >= SlowMs, "with the time it held the thread: " . Culprit.OwnMs)
	} finally {
		_SendHook := Saved
		LoggerClearTestSink()
		_HotPathResetForTest()
	}
}
_GKB_HoldThread(Ms) {
	Started := PerfClockTicks()
	while (PerfClockTicks() - Started) * 1000 / PerfClockFrequency() < Ms
		continue
}
Test("game keys: the send of a held key is timed, so a stall names it (held-send-segment)", _GKB_HeldSendIsTimed)

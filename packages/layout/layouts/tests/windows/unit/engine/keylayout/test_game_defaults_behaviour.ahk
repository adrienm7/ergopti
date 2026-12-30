; tests/unit/layouts/engine/keylayout/test_game_defaults_behaviour.ahk

; ==============================================================================
; MODULE: Game Keys and Chat Defaults Behavior Tests
; DESCRIPTION:
; The game keys, the game chat mode and its chat detection as the driver starts
; them, with no port given: which Windows owner each step really asks, what
; stays still before they started, and what is refused. The owners are watched
; in their place (_LMDB_Watching), so no layout is switched and nothing is seen.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Game keys =======
; ============================
; ============================

; Runs Body() on game keys that hold one key's release, with no window decided.
_GDB_WithKeys(Body) {
	global _GK_ReleaseScans, _GK_Pass, _GK_Switched, _GK_InstalledKlid, _GK_Foreground, _GK_Held, _GK_EarlyReleases
	global Features
	Saved := [_GK_ReleaseScans, _GK_Pass, _GK_Switched, _GK_InstalledKlid, _GK_Foreground, _GK_Held, _GK_EarlyReleases, Features]
	try {
		_GK_ReleaseScans := Map(0x11, true), _GK_Pass := Map("hwnd", -1, "passing", false)
		_GK_Switched := Map("active", false, "previous", ""), _GK_Foreground := Map("hwnd", -1, "app", "")
		_GK_Held := Map(), _GK_EarlyReleases := Map()
		Body.Call()
	} finally {
		_GK_ReleaseScans := Saved[1], _GK_Pass := Saved[2], _GK_Switched := Saved[3], _GK_InstalledKlid := Saved[4]
		_GK_Foreground := Saved[5], _GK_Held := Saved[6], _GK_EarlyReleases := Saved[7], Features := Saved[8]
	}
}

_GDB_Unstarted() => _GDB_WithKeys(_GDB_UnstartedBody)
_GDB_UnstartedBody() {
	global _GK_Foreground, _GK_Game, _GK_ReleaseScans
	Saved := IsSet(_GK_Game) ? _GK_Game : unset
	try {
		_GK_Foreground := unset, _GK_Game := unset
		AssertEqual("", GameKeys_ForegroundApp(), "no application is known while the driver starts")
		AssertFalse(GameKeys_ForegroundIsGame(), "and none is a game")
	} finally _GK_Game := IsSet(Saved) ? Saved : unset
	_GK_ReleaseScans := Map()
	AssertFalse(GameKeys_TryHold("SC011", "z"), "without release hotkeys no key is held")
	AssertFalse(GameKeys_PassThrough(), "and no window passes its keys")
	AssertFalse(GameKeys_PassThroughDecide())
}
Test("game keys defaults: nothing is a game while the driver starts", _GDB_Unstarted)

_GDB_Unreadable() => _GDB_WithKeys(_GDB_UnreadableBody)
_GDB_UnreadableBody() {
	_LMDB_Watching(Map("WIGetForegroundHwnd", () => 77, "WIGetProcessName", (*) => ""), (Log) => (
		AssertEqual("", GameKeys_ForegroundApp(), "an executable Windows does not name has no game keys of its own"),
		AssertEqual("", GameKeys_ForegroundApp()),
		AssertEqual("WIGetForegroundHwnd:|WIGetProcessName:77|WIGetForegroundHwnd:", _LMDB_Take(Log), "and is asked once per window")))
}
Test("game keys defaults: an unreadable application is asked once and has no name", _GDB_Unreadable)

; The installed Ergopti layout: read again whenever the registry watch says so.
_GDB_Installed() {
	Changes := 1000, Answer := Map("status", "installed", "klid", "a000040c"), Listed := [Map("id", "0000040c"), Map("id", "a000040c")]
	_LMDB_Watching(Map("LayoutRegistryWatch_ChangeCount", () => ++Changes, "SystemLayout_Spec", (*) => Map(),
		"SystemLayout_Status", (*) => Answer is Map ? Answer : _LMDB_Fails(), "KLS_Choices", (Pinned, Forced, Name) => Listed is Array ? Listed : [Map("id", Name.Call(Listed))]), Body)
	Body(Log) {
		AssertEqual("a000040c", GameKeys_InstalledKlid(), "installed and listed for this user")
		Listed := "a000040c"
		AssertEqual("a000040c", GameKeys_InstalledKlid(), "listed by its identifier, whatever its label")
		Listed := [Map("id", "0000040c")]
		AssertEqual("", GameKeys_InstalledKlid(), "installed, but not among this user's layouts")
		Answer := Map("status", "absent")
		AssertEqual("", GameKeys_InstalledKlid(), "not installed")
		Answer := 0
		Lines := _LSR_Logged("could not be looked up for the game keys", () => AssertEqual("", GameKeys_InstalledKlid()))
		AssertEqual(1, Lines.Length, "a lookup that fails is reported, and no layout is switched to")
	}
}
Test("game keys defaults: the installed Ergopti layout is the one this user can switch to", _GDB_Installed)

_GDB_AltGrLevel() {
	Answer := 0
	_LMDB_Watching(Map("KS_KeyScanForChar", (*) => Answer), Body)
	Body(Log) {
		for Row in [[0x0032, "50:"], [0x0132, "50:shift"], [0x0632, "50:altgr"], [0x0732, "50:shift altgr"], [0x0232, "50:other"], [0x0832, "50:other"]] {
			Answer := Row[1]
			Step := GameKeys_WindowsStep("x", 1)
			Out := Step["vk"] . ":"
			for Mod in Step["mods"]
				Out .= (A_Index > 1 ? " " : "") . Mod
			AssertEqual(Row[2], Out)
		}
		Answer := -1
		AssertEqual(0, GameKeys_WindowsStep("x", 1), "a character the layout does not type")
	}
}
Test("game keys defaults: a character's key and level are read from the Windows layout", _GDB_AltGrLevel)

_GDB_Hold() => _GDB_WithKeys(_GDB_HoldBody)
_GDB_HoldBody() {
	global Features, _SendHook
	Features := _LMDB_GameFeatures("game.exe")
	Saved := IsSet(_SendHook) ? _SendHook : unset
	Sent := []
	try {
		_SendHook := (Kind, Keys) => Sent.Push(Keys)
		_LMDB_Watching(Map("WIGetForegroundHwnd", () => 77, "WIGetProcessName", (*) => "game.exe",
			"KS_KeyScanForChar", (*) => 0x5A, "_GameKeys_HeldState", (*) => Map(), "GameChatMode_OwnsPassThrough", (*) => false), (Log) => (
			AssertTrue(GameKeys_TryHold("SC011", "z", Map("held", () => [], "down", (*) => true)), "the key is held in the game"),
			AssertContains(_LMDB_Take(Log), "WIGetProcessName:77", "decided for the application in front")))
	} finally _SendHook := IsSet(Saved) ? Saved : unset
	AssertContains(Sent.Length ? Sent[1] : "", "{Blind}{vk5A", "with the Windows key of its letter")
}
Test("game keys defaults: a held key asks which application is in front", _GDB_Hold)

_GDB_Untypable() => _GDB_WithKeys(() => _LMDB_Watching(Map("KS_KeyScanForChar", (*) => -1, "WIGetForegroundHwnd", () => 77,
	"GetForegroundKeyboardLayout", (*) => 1), (Log) => (
	AssertFalse(GameKeys_TryHold("SC011", "z"), "a character Windows' layout does not type is not held"),
	AssertFalse(InStr(_LMDB_Take(Log), "WIGetForegroundHwnd"), "and no application is asked for"))))
Test("game keys defaults: a character without a Windows key keeps the text route", _GDB_Untypable)

; The chat mode decides for the window of a listed game, whatever was decided before it.
_GDB_ChatOwns() => _GDB_WithKeys(_GDB_ChatOwnsBody)
_GDB_ChatOwnsBody() {
	Passing := true
	Owns(This, &Answer) {
		Answer := Passing
		return true
	}
	GameChatMode_OwnsPassThrough.DefineProp("Call", {call: Owns})
	try _LMDB_Watching(Map("WIGetForegroundHwnd", () => 77), Body)
	finally GameChatMode_OwnsPassThrough.DeleteProp("Call")
	Body(Log) {
		AssertTrue(GameKeys_PassThrough(), "chat mode on the installed layout lets the keys through")
		Passing := false
		AssertFalse(GameKeys_PassThrough(), "game mode does not")
		AssertFalse(InStr(_LMDB_Take(Log), "WIGetForegroundHwnd"), "and the window is not asked for on a press")
	}
}
Test("game keys defaults: the chat mode decides for a listed game's window", _GDB_ChatOwns)

_GDB_Sends() {
	global _SendHook
	Saved := IsSet(_SendHook) ? _SendHook : unset
	try {
		_SendHook := unset
		_LMDB_Watching(Map("SendEvent", (*) => 0), (Log) => (
			_GameKeys_Send("{Blind}{vk5A down}"),
			AssertEqual("SendEvent:{Blind}{vk5A down}", _LMDB_Take(Log), "the driver itself gives the key to Windows")))
	} finally _SendHook := IsSet(Saved) ? Saved : unset
}
Test("game keys defaults: a held key is sent as one Windows event", _GDB_Sends)

_GDB_Decide() => _GDB_WithKeys(_GDB_DecideBody)
_GDB_DecideBody() {
	global Features, _GK_Pass, _GK_Switched
	Features := _LMDB_GameFeatures("game.exe")
	Hwnd := 77, App := "game.exe", Accepts := true, Strategy := GameKeysName.Strategy.SWITCH_TO_INSTALLED
	_LMDB_Watching(Map("WIGetForegroundHwnd", () => Hwnd, "WIGetProcessName", (*) => App, "GameChatMode_OwnsPassThrough", (*) => false,
		"GameKeys_InstalledKlid", () => "a000040c", "KLS_ActiveId", () => "0000040c", "KLS_Select", (*) => Accepts,
		"GameKeys_EmulationRoute", (Name, *) => Map("strategy", Name == "game.exe" ? Strategy : GameKeysName.Strategy.NATIVE),
		"_GameKeys_DecideLater", (*) => 0), Body)
	Body(Log) {
		AssertFalse(GameKeys_PassThrough(), "a window not decided yet is still emulated")
		AssertContains(_LMDB_Take(Log), "|_GameKeys_DecideLater:", "and its decision is asked for later")
		AssertTrue(GameKeys_PassThroughDecide(), "the game gets the Ergopti system layout")
		AssertContains(_LMDB_Take(Log), "KLS_Select:a000040c")
		AssertTrue(GameKeys_PassThrough(), "and its keys pass")
		_LMDB_Take(Log)
		Hwnd := 78, App := "editor.exe", Accepts := false
		Lines := _LSR_Logged("could not be given back after a game", () => AssertFalse(GameKeys_PassThroughDecide()))
		AssertContains(_LMDB_Take(Log), "KLS_Select:0000040c", "the user's layout is given back after it")
		AssertEqual(1, Lines.Length, "a refusal is reported")
	}
}
Test("game keys defaults: a game gets the installed layout and the next window its own back", _GDB_Decide)





; ============================
; ============================
; ======= 2/ Chat mode =======
; ============================
; ============================

; Runs Body() with the chat mode and its detection as before the driver started.
_GDB_WithChat(Body) {
	global _GCM, _GCVL
	Saved := [_GCM, _GCVL]
	_GCM := 0, _GCVL := 0
	try Body.Call()
	finally _GCM := Saved[1], _GCVL := Saved[2]
}

_GDB_ChatDefaults() => _GDB_WithChat(_GDB_ChatDefaultsBody)
_GDB_ChatDefaultsBody() {
	global _GCM
	Accepts := false
	_LMDB_Watching(Map("KLS_Choices", (*) => [], "KLS_ActiveId", (*) => "0000040c", "KLS_Select", (*) => Accepts,
		"GameKeys_InstalledKlid", () => "a000040c", "GameKeys_EmulationRoute", (*) => Map("strategy", ""),
		"_GCM_TargetKlid", () => "", "GameChatPorts_BindAltGrChord", (*) => 0), Body)
	Body(Log) {
		GameChatMode_Refresh()
		GameChatMode_OnForeground()
		AssertEqual(0, _GCM, "neither a settings change nor a new window starts it")
		GameChatMode_Init(Map("app", () => "", "features", () => Map(), "indicator", (*) => 0, "subscribe", () => 0, "lock", (*) => 0,
			"vision", _GDB_StillVision()))
		_LMDB_Take(Log)
		Ports := _GCM["ports"]
		Ports["choices"].Call(), Ports["active"].Call(), Ports["select"].Call("0000040c"), Ports["installed"].Call()
		Ports["route"].Call("game.exe", "a000040c")
		AssertEqual("KLS_Choices:|KLS_ActiveId:|KLS_Select:0000040c|GameKeys_InstalledKlid:|GameKeys_EmulationRoute:game.exe,a000040c",
			_LMDB_Take(Log), "the layouts are Windows' own")
		_GCM["switched"] := "a000040c", _GCM["previous"] := "0000040c"
		Lines := _LSR_Logged("could not be given back after game mode", _GCM_Apply)
		AssertEqual(1, Lines.Length, "a layout Windows does not give back is reported")
		AssertContains(Lines[1], "0000040c")
		AssertEqual("", _GCM["switched"], "and not asked for again")
	}
}
_GDB_StillVision() => Map("arm", (*) => 0, "disarm", (*) => 0, "notify", (*) => 0, "now", () => 0, "suspended", () => false)
Test("game chat defaults: the chat mode switches Windows' own layouts and reports a refusal", _GDB_ChatDefaults)





; =================================
; =================================
; ======= 3/ Chat detection =======
; =================================
; =================================

_GDB_VisionDefaults() => _GDB_WithChat(_GDB_VisionDefaultsBody)
_GDB_VisionDefaultsBody() {
	global _GCVL
	GameChatVisionLoop_Settings(Map())
	GameChatVisionLoop_Sync("chat", "game.exe", 77)
	GameChatVisionLoop_KeyChanged(), GameChatVisionLoop_OnMode("chat", "game.exe"), _GCVL_SelectRegion()
	AssertEqual("0  0 0", _GCVL . " " . GameChatVisionLoop_Refused("game.exe") . " " . GameChatVisionLoop_Running() . " "
		. GameChatVisionLoop_BeginCapture("game.exe", 77, (*) => 0), "before its start the detection looks at nothing")
	_LMDB_Watching(Map("ScreenVisionCaptureRegion", (*) => 1, "ScreenVisionMatch", (*) => 1, "AutoClickVision", () => 1,
		"_AutoClickShared", (*) => 1, "NotifierSend", (*) => 1, "RegionSelect", (*) => 1, "FSDelete", (*) => 1), Body)
	Body(Log) {
		GameChatVisionLoop_Init()
		Ports := _GCVL["ports"]
		Ports["capture"].Call("rect", "done"), Ports["match"].Call("image", "looks", "options", "done")
		Ports["start"].Call(), Ports["defaults"].Call(), Ports["notify"].Call("common.error_title"), Ports["select"].Call("chosen")
		Ports["remove"].Call("C:\looks\game.png")
		AssertEqual("ScreenVisionCaptureRegion:rect,done|ScreenVisionMatch:image,looks,options,done|AutoClickVision:"
			. "|_AutoClickShared:shortcuts\data\auto_click_defaults.json|NotifierSend:" . t("common.error_title") . ",Map"
			. "|RegionSelect:chosen|FSDelete:C:\looks\game.png", _LMDB_Take(Log), "each step asks its one owner")
		Before := A_TickCount
		Now := Ports["now"].Call()
		AssertTrue(Now >= Before && Now <= A_TickCount, "time is the system's")
		AssertTrue(Ports["limits"].Call()["max_interval_ms"] > 0, "the limits are the shared ones")
		AssertEqual(false, Ports["suspended"].Call())
		Suspend(true)
		try AssertEqual(true, Ports["suspended"].Call(), "a paused driver looks at nothing")
		finally Suspend(false)
	}
}
Test("game chat defaults: the chat detection uses the driver's screen vision", _GDB_VisionDefaults)

_GDB_Capture() => _GDB_WithChat(_GDB_CaptureBody)
_GDB_CaptureBody() {
	global _GCVL
	GameChatVisionLoop_Init(_GDB_StillVision())
	_LMDB_Watching(Map("GameChatPorts_Activate", (*) => true), (Log) => (
		AssertTrue(GameChatVisionLoop_BeginCapture("game.exe", 77, (*) => true)),
		AssertEqual("GameChatPorts_Activate:77", _LMDB_Take(Log), "the game comes back to the front")))
	_GCVL_Look(_GCVL["generation"])
	AssertFalse(GameChatVisionLoop_Running(), "a look that fires once the detection stopped looks at nothing")
	; A reference removed while a look was due.
	_GCVL["app"] := "game.exe", _GCVL["tracker"] := GameChatVision_New(200)
	Generation := _GCVL["generation"]
	_GCVL_Look(Generation)
	AssertFalse(GameChatVisionLoop_Running(), "the detection ends with its reference")
	AssertTrue(_GCVL["generation"] > Generation, "and an answer still on its way is dropped")
}
Test("game chat defaults: a capture brings the game to the front, a removed reference ends the looks", _GDB_Capture)

; The screen shows the chat closed, and leaving chat mode ends the detection.
_GDB_LastLook() => _GDB_WithChat(_GDB_LastLookBody)
_GDB_LastLookBody() {
	global _GCM, _GCVL
	Armed := [], Vision := _GDB_StillVision()
	Vision["arm"] := (Delay, *) => Armed.Push(Delay)
	GameChatVisionLoop_Init(Vision)
	_GCM := Map("machine", Map("state", "chat"))
	_GCVL["app"] := "game.exe", _GCVL["tracker"] := GameChatVision_New(200)
	Ends := true
	_LMDB_Watching(Map("GameChatVision_Observe", (*) => Map("visible", false), "GameChat_Vision", (*) => true,
		"_GCM_Apply", (*) => Ends ? _GCVL_Stop() : 0, "GameChatVision_NextDelay", (*) => 200), Body)
	Body(Log) {
		_GCVL_Done(_GCVL["generation"], Map("visible", false), 5)
		AssertEqual(0, Armed.Length, "no other look is planned")
		AssertFalse(InStr(_LMDB_Take(Log), "GameChatVision_NextDelay"))
		_GCVL["app"] := "game.exe", _GCVL["tracker"] := GameChatVision_New(200), Ends := false
		_GCVL_Done(_GCVL["generation"], Map("visible", false), 5)
		AssertEqual(1, Armed.Length, "a detection that goes on looks again")
	}
}
Test("game chat defaults: a look that ends the chat mode is the last one", _GDB_LastLook)

_GDB_BadManifest() {
	Defaults := Map(), Entry := 0
	_LMDB_Watching(Map("ManifestDefaultFor", (Path) => Defaults.Get(Path, 0), "ManifestFindEntryByPath", (*) => Entry), Body)
	Body(Log) {
		AssertEqual("The manifest default of layout.game_chat_default_keys is invalid.", _EKT_Thrown(() => GameChat_Resolve(Map())).Message)
		Defaults[ConfigKey.LAYOUT_GAME_CHAT_DEFAULT_KEYS] := ["Enter"]
		AssertEqual("The manifest declares no layout.game_chat_vision_interval_ms presets.",
			_EKT_Thrown(() => GameChatVision_Resolve(Map())).Message)
	}
	Tree := Map("layout", Map("game_chat_default_keys", ManifestDefaultFor(ConfigKey.LAYOUT_GAME_CHAT_DEFAULT_KEYS)))
	_LMDB_Watching(Map("ManifestDefaultFor", (*) => ""), (Log) => AssertEqual(
		"The manifest default of layout.game_chat_resync_key is invalid.", _EKT_Thrown(() => GameChat_Resolve(Tree)).Message))
}
Test("game chat defaults: a manifest without usable chat keys is refused by name", _GDB_BadManifest)

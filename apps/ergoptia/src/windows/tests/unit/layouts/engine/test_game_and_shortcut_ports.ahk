; tests/unit/layouts/engine/test_game_and_shortcut_ports.ahk

; ==============================================================================
; MODULE: Game Keys, Game Chat and Accented Shortcut Ports
; DESCRIPTION:
; What the layout engine reads from the keyboard and hands to Windows when no
; test seam is given: the modifiers the hand holds, the deferred decision of
; the window in front, the resync chord and the chat badge, the chat
; references' folder and the key typing an accented shortcut's letter.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body with each named function answering through its replacement, then
; gives every function back its own code.
_GSP_WithPorts(Ports, Body) {
	Replaced := []
	try {
		for Function, Replacement in Ports {
			Function.DefineProp("Call", { call: Replacement })
			Replaced.Push(Function)
		}
		Body.Call()
	} finally {
		for Function in Replaced
			Function.DeleteProp("Call")
	}
}





; =====================================
; =====================================
; ======= 2/ The held modifiers =======
; =====================================
; =====================================

_GSP_Held(Down, Shift := 0, Caps := false) {
	Result := 0
	_GSP_WithPorts(Map(
		KS_IsDown, (This, Name) => (Down.Has(Name) ? 1 : 0),
		KS_ShiftIsHeld, (*) => Shift,
		KS_CapsLockToggleState, (*) => Caps),
		() => (Result := _GameKeys_HeldState()))
	return Result["shift"] . "," . Result["altgr"] . "," . Result["caps_lock"] . "," . Result["virtual"]
}

_GSP_HeldState() {
	AssertEqual("0,0,0,0", _GSP_Held(Map()), "nothing held")
	AssertEqual("1,0,0,0", _GSP_Held(Map(), 1), "Shift")
	AssertEqual("0,0,1,0", _GSP_Held(Map(), 0, true), "Caps Lock")
	AssertEqual("0,1,0,0", _GSP_Held(Map("SC138", true)), "AltGr")
	AssertEqual("0,1,0,0", _GSP_Held(Map("SC138", true, "Ctrl", true, "Alt", true)),
		"the Ctrl and Alt of AltGr are no chord")
	for Name in ["LWin", "RWin", "Ctrl", "Alt"]
		AssertEqual("0,0,0,1", _GSP_Held(Map(Name, true)), Name . " alone is a chord")
	for Name in ["LWin", "RWin"]
		AssertEqual("0,1,0,1", _GSP_Held(Map("SC138", true, Name, true)), Name . " stays a chord under AltGr")
}
Test("game keys ports: the hand's Shift, AltGr, Caps Lock and chord modifiers are read apart", _GSP_HeldState)





; ========================================
; ========================================
; ======= 3/ The deferred decision =======
; ========================================
; ========================================

_GSP_DeferredDecision() {
	Asked := []
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		_GSP_WithPorts(Map(GameKeys_OnForeground, (*) => Asked.Push(1)), () => _GameKeys_DecideNow())
		AssertEqual(1, Asked.Length, "the armed decision decides the window in front")
		AssertEqual(0, Lines.Length, "a decision that succeeds says nothing")
		_GSP_WithPorts(Map(GameKeys_OnForeground, _GSP_Refuse), () => _GameKeys_DecideNow())
	} finally LoggerClearTestSink()
	Reported := ""
	for Line in Lines
		Reported .= Line . "`n"
	AssertTrue(InStr(Reported, "the foreground is gone"), "a failed decision is reported with its cause: " . Reported)
}
_GSP_Refuse(*) {
	throw Error("the foreground is gone")
}
Test("game keys ports: the deferred decision runs, and a failure is reported instead of raised", _GSP_DeferredDecision)





; =======================================================
; =======================================================
; ======= 4/ The resync chord and the chat badge ========
; =======================================================
; =======================================================

; The controller with every port inert, in State, its resync key on "SC029".
_GSP_Controller(State, ResyncKey) {
	return Map("machine", Map("state", State), "chat", Map("resync_key", ResyncKey))
}

_GSP_ResyncCriterion() {
	global _GCM
	Saved := _GCM
	Held := true
	Answers := []
	Key := "Backquote"
	Sc := GameKeysName.ChatScans[Key]
	try {
		_GSP_WithPorts(Map(KS_IsDown, (This, Name) => (Held && Name == "SC138" ? 1 : 0)), Ask)
	} finally _GCM := Saved
	Ask() {
		global _GCM
		_GCM := _GSP_Controller(GameKeysName.ChatState.GAME, Key)
		AssertTrue(_GCM_ResyncCriterion(Sc), "AltGr and the resync key in a listed game")
		_GCM := _GSP_Controller(GameKeysName.ChatState.CHAT, Key)
		AssertTrue(_GCM_ResyncCriterion(Sc), "in chat mode too")
		AssertFalse(_GCM_ResyncCriterion("SC010"), "another key is not the chord")
		Held := false
		AssertFalse(_GCM_ResyncCriterion(Sc), "without AltGr the key is the game's")
		Held := true
		_GCM := _GSP_Controller(GameKeysName.ChatState.NONE, Key)
		AssertFalse(_GCM_ResyncCriterion(Sc), "outside a listed game the chord is no resync")
		_GCM := 0
		AssertFalse(_GCM_ResyncCriterion(Sc), "nothing before the controller exists")
	}
}
Test("game chat ports: the resync chord is live only for AltGr and its key in a listed game", _GSP_ResyncCriterion)

_GSP_ResyncBinding() {
	Bound := []
	Resyncs := []
	Asked := []
	_GSP_WithPorts(Map(
		GameChatPorts_BindAltGrChord, (This, Sc, Criterion, Callback) => Bound.Push([Sc, Criterion, Callback]),
		_GCM_ResyncCriterion, (This, Sc, *) => (Asked.Push(Sc), true),
		GameChatMode_Resync, (*) => Resyncs.Push(1)),
		Bind)
	Bind() {
		_GCM_RegisterResync("SC029")
		AssertEqual(1, Bound.Length, "one chord")
		AssertEqual("SC029", Bound[1][1], "on the resync key")
		AssertTrue(Bound[1][2].Call("SC138 & SC029"))
		Bound[1][3].Call("SC138 & SC029")
	}
	AssertEqual("SC029", Asked[1], "the criterion asks about the key that was bound")
	AssertEqual(1, Resyncs.Length, "the chord forces game mode back")
}
Test("game chat ports: the resync key is bound as an AltGr chord that resyncs", _GSP_ResyncBinding)

_GSP_Badge() {
	Shown := []
	_GSP_WithPorts(Map(GameChatPorts_Badge, (This, Visible, Text := "", Hwnd := 0) => Shown.Push([Visible, Text, Hwnd])),
		Both)
	Both() {
		_GCM_ShowIndicator(true, 41)
		_GCM_ShowIndicator(false, 42)
	}
	Line := t("menu.layout.game_chat_indicator")
	AssertTrue(Line != "" && Line != t(""), "the badge has a translated line")
	AssertEqual(2, Shown.Length)
	AssertTrue(Shown[1][1])
	AssertEqual(Line, Shown[1][2], "chat mode names itself")
	AssertEqual(41, Shown[1][3], "on the game window's monitor")
	AssertFalse(Shown[2][1])
	AssertEqual("", Shown[2][2], "taking it down shows no line")
	AssertEqual(42, Shown[2][3])
}
Test("game chat ports: chat mode shows its badge on the game's monitor and takes it down", _GSP_Badge)





; ======================================
; ======================================
; ======= 5/ The chat references =======
; ======================================
; ======================================

_GSP_ReferenceFolder() {
	global _ConfigDir
	Saved := IsSet(_ConfigDir) ? _ConfigDir : unset
	try {
		_ConfigDir := A_Temp . "\ergoptia-settings"
		AssertEqual(A_Temp . "\ergoptia-settings\game_chat", _GCVL_Folder())
		_ConfigDir := A_Temp . "\ergoptia-settings\"
		AssertEqual(A_Temp . "\ergoptia-settings\game_chat", _GCVL_Folder(), "one separator, not two")
	} finally _ConfigDir := IsSet(Saved) ? Saved : unset
}
Test("game chat ports: the chat references live in game_chat in the configuration folder", _GSP_ReferenceFolder)





; ========================================
; ========================================
; ======= 6/ The accented shortcut =======
; ========================================
; ========================================

; A layout typing, on its unshifted level: a dead key spelled é, then e, then é.
_GSP_Resolve(This, Model, Level, Code) {
	if Level != 1
		return Map("Kind", "text", "Text", "è")
	if Code == 10
		return Map("Kind", "dead", "Text", "é")
	if Code == 11
		return Map("Kind", "text", "Text", "e")
	return Map("Kind", "text", "Text", "é")
}

_GSP_AccentedScan() {
	global KLE_Model, KLE_KeyCodes, KLE_LevelIndex
	Saved := [KLE_Model, KLE_KeyCodes, KLE_LevelIndex]
	Levels := Map()
	for Shift in [false, true]
		for Caps in [false, true]
			for Option in [false, true]
				Levels[_KLE_ComboKey(Shift, Caps, Option)] := (Shift || Caps || Option) ? 2 : 1
	try {
		_GSP_WithPorts(Map(Keylayout_Resolve, _GSP_Resolve), Ask)
	} finally KLE_Model := Saved[1], KLE_KeyCodes := Saved[2], KLE_LevelIndex := Saved[3]
	Ask() {
		global KLE_Model, KLE_KeyCodes, KLE_LevelIndex
		KLE_Model := Map(), KLE_LevelIndex := Levels
		KLE_KeyCodes := Map("SC010", 10, "SC011", 11, "SC012", 12)
		AssertEqual("SC012", KeylayoutEmulation_AccentedScan("e_acute"),
			"the key whose unshifted text is the letter, not a dead key of the same name")
		KLE_KeyCodes := Map("SC010", 10, "SC011", 11)
		AssertEqual("", KeylayoutEmulation_AccentedScan("e_acute"), "a layout without the letter")
		KLE_Model := 0
		KLE_KeyCodes := Map("SC012", 12)
		AssertEqual("", KeylayoutEmulation_AccentedScan("e_acute"), "no layout is emulated")
	}
}
Test("game keys ports: an accented shortcut sits on the key typing its letter unshifted", _GSP_AccentedScan)

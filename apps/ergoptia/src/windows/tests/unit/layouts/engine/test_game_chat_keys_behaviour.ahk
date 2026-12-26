; tests/unit/layouts/engine/test_game_chat_keys_behaviour.ahk

; ==============================================================================
; MODULE: Game Chat Keyboard Entry Points Behaviour
; DESCRIPTION:
; What feeds the game chat mode from the keyboard and the window in front: the
; two keyboard subscriptions, the resync chord of the AltGr layer and the
; executable read for the foreground window.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body with a fresh game chat state and the keyboard subscribers restored.
_GCKB_Run(Body) {
	Saved := Map()
	for Event in [HookDispatcherConst.EVT_KB_DOWN, HookDispatcherConst.EVT_KB_UP]
		Saved[Event] := HookDispatcher._subscribers.Has(Event) ? HookDispatcher._subscribers[Event].Clone() : []
	_GameChatMode_ResetForTest()
	try Body.Call()
	finally {
		_GameChatMode_ResetForTest()
		for Event, Subscribers in Saved
			HookDispatcher._subscribers[Event] := Subscribers
	}
}

; The subscribers Fn added for one event.
_GCKB_Added(Event, Before) {
	Added := []
	for Index, Subscriber in HookDispatcher._subscribers[Event]
		if Index > Before
			Added.Push(Subscriber)
	return Added
}

_GCKB_Count(Event) => HookDispatcher._subscribers.Has(Event) ? HookDispatcher._subscribers[Event].Length : 0





; ===========================
; ===========================
; ======= 2/ Keyboard =======
; ===========================
; ===========================

_GCKB_Subscriptions() {
	World := _GCMT_World()
	GameChatMode_Init(World.Ports())
	World.Focus("game.exe")
	Down := _GCKB_Count(HookDispatcherConst.EVT_KB_DOWN), Up := _GCKB_Count(HookDispatcherConst.EVT_KB_UP)
	_GCM_Subscribe()
	Downs := _GCKB_Added(HookDispatcherConst.EVT_KB_DOWN, Down), Ups := _GCKB_Added(HookDispatcherConst.EVT_KB_UP, Up)
	AssertEqual(1, Downs.Length)
	AssertEqual(1, Ups.Length)
	; 0x14 is T, the game's chat key: a press opens the chat, a release does not.
	Ups[1].Call(0, 0x54, 0x14)
	AssertEqual("game", GameChatMode_State(), "the release observer feeds a release")
	Downs[1].Call(0, 0x54, 0x14)
	AssertEqual("chat", GameChatMode_State(), "the press observer feeds a press")
}
Test("game chat keyboard: every key press and release reaches the chat state",
	() => _GCKB_Run(_GCKB_Subscriptions))

_GCKB_Resync() {
	AssertFalse(GameChatMode_TryResyncChord("SC029"), "nothing to resync before the mode exists")
	World := _GCMT_World()
	GameChatMode_Init(World.Ports())
	AssertFalse(GameChatMode_TryResyncChord("SC029"), "no game in front")
	World.Focus("game.exe")
	GameChatMode_OnKey(0x14, true), GameChatMode_OnKey(0x14, false)
	AssertEqual("chat", GameChatMode_State())
	AssertFalse(GameChatMode_TryResyncChord("SC010"), "another key is not the resync chord")
	AssertEqual("chat", GameChatMode_State())
	AssertTrue(GameChatMode_TryResyncChord("SC029"))
	AssertEqual("game", GameChatMode_State(), "the chord goes back to game mode")
}
Test("game chat keyboard: the resync chord forces game mode back", () => _GCKB_Run(_GCKB_Resync))





; =============================
; =============================
; ======= 3/ Foreground =======
; =============================
; =============================

_GCKB_Foreground() {
	Window := Gui()
	try {
		Window.Show("w120 h60")
		WinActivate("ahk_id " . Window.Hwnd)
		AssertTrue(WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000) != 0)
		SplitPath(A_AhkPath, &Own)
		AssertEqual(StrLower(Own), _GCM_ForegroundApp(), "the executable in front, in lower case")
	} finally Window.Destroy()
}
Test("game chat keyboard: the application in front is named by its executable", _GCKB_Foreground)

_GCKB_Features() {
	global Features
	Saved := Features
	try {
		Own := Map("layout", Map())
		Features := Own
		AssertTrue(_GCM_Features() == Own)
		Features := ""
		AssertTrue(_GCM_Features() is Map && !_GCM_Features().Count, "no tree reads as an empty one")
	} finally Features := Saved
}
Test("game chat keyboard: the settings read are the live feature tree", _GCKB_Features)

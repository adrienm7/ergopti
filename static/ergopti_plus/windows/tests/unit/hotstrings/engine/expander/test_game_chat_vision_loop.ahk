; tests/unit/hotstrings/engine/expander/test_game_chat_vision_loop.ahk

; ==============================================================================
; MODULE: Game Chat Vision Loop Tests (Windows)
; DESCRIPTION:
; Drives the look loop (modules/keymap/keylayout/game_chat_vision_loop.ahk)
; through the controller with fake captures and a fake matcher: two looks in a
; row that see the chat open chat mode, two that miss it give game mode back,
; the screen is not trusted right after a key changed the mode, a refusal
; stops the looks and is shown in the menu, a slow look backs off, and only the
; region of the game window is ever captured. Then the menu captures and
; removes a game's reference.
; ==============================================================================

#Requires AutoHotkey v2.0

; The screen: whether the chat box shows, how long a look takes, the refusal
; the capture answers, and every rectangle captured.
class _GCVLT_Screen {
	__New() {
		this.Visible := false
		this.Cost := 10
		this.Reason := ""
		this.Now := 100000
		this.Rects := []
		this.Armed := []
		this.Notified := []
		this.Saved := []
		this.Removed := []
		this.Selection := 0
		this.Fullscreen := false
		this.Frame := Map("x", 0, "y", 0, "width", 1600, "height", 1000)
	}
	Ports() {
		Screen := this
		return Map(
			"capture", (Rect, Callback) => (Screen.Rects.Push(Rect), Screen.Now += Screen.Cost,
				Screen.Reason != "" ? Callback.Call(0, Screen.Reason) : Callback.Call(Map("source", "look.png"), "")),
			"match", (Image, Templates, Options, Callback) => Callback.Call(Screen.Visible
				? [Map("id", Templates[1]["id"], "score", 0.97)] : [], Map()),
			"frame", (Hwnd) => Screen.Frame,
			"now", () => Screen.Now,
			"arm", (DelayMs, Fn) => Screen.Armed.Push(Map("delay", DelayMs, "fn", Fn)),
			"disarm", (Fn) => 0,
			"suspended", () => false,
			"start", () => true,
			"folder", () => "C:\fake\game_chat",
			"defaults", () => Map("threshold", 0.92),
			"limits", () => Map("budget_ms", 60, "max_interval_ms", 2000, "grace_ms", 800,
				"confirmations", 2, "max_region_px", 200000),
			"notify", (Key) => Screen.Notified.Push(Key),
			"select", (Callback) => (Screen.Selection := Callback, true),
			"save", (Source, Target) => (Screen.Saved.Push(Target), true),
			"remove", (Path) => Screen.Removed.Push(Path),
			"fullscreen", (Hwnd) => Screen.Fullscreen)
	}
	; Runs the look armed last, after its wait.
	Look() {
		Armed := this.Armed[this.Armed.Length]
		this.Now += Armed["delay"]
		Armed["fn"].Call()
		return Armed["delay"]
	}
}

; A listed game with a reference at the bottom of its window, in front.
_GCVLT_Start(Screen, Ref := 0) {
	World := _GCMT_World()
	World.Features["layout"][ConfigLeaf.GAME_CHAT_VISION] := Map("game.exe",
		IsObject(Ref) ? Ref : Map("image", "game.exe.png", "x", 0.125, "y", 0.75, "width", 0.5, "height", 0.05))
	Ports := World.Ports()
	Ports["hwnd"] := () => 0x1234
	Ports["vision"] := Screen.Ports()
	_GameChatMode_ResetForTest()
	GameChatMode_Init(Ports)
	World.Focus("game.exe")
	return World
}

_GCVLT_SeesTheChat() {
	Screen := _GCVLT_Screen()
	try {
		World := _GCVLT_Start(Screen)
		AssertTrue(GameChatVisionLoop_Running(), "a listed game with a reference is looked at")
		AssertEqual("game", GameChatMode_State())
		Screen.Visible := true
		Screen.Look()
		AssertEqual("game", GameChatMode_State(), "one look is not enough")
		Screen.Look()
		AssertEqual("chat", GameChatMode_State(), "two looks that see the chat open chat mode (opened with the mouse)")
		AssertEqual(true, _GCMT_Last(World.Shown), "the indicator shows as for the chat key")
		Screen.Visible := false
		Screen.Look(), Screen.Look()
		AssertEqual("game", GameChatMode_State(), "the chat closed by the game gives game mode back")
		for Rect in Screen.Rects {
			AssertTrue(Rect["x"] >= 0 && Rect["y"] >= 0 && Rect["x"] + Rect["width"] <= 1600
				&& Rect["y"] + Rect["height"] <= 1000, "only the game window is captured")
			AssertEqual(1200 * 76, Rect["width"] * Rect["height"], "only the drawn region, with its margin")
		}
		World.Focus("notepad.exe")
		AssertFalse(GameChatVisionLoop_Running(), "no look outside the game")
	} finally _GameChatMode_ResetForTest()
}
Test("game chat vision loop: looks open and close the chat the keys missed (game-chat-vision-loop)", _GCVLT_SeesTheChat)

_GCVLT_GraceAfterKeys() {
	Screen := _GCVLT_Screen()
	try {
		_GCVLT_Start(Screen)
		GameChatMode_OnKey(0x14, true, Map()), GameChatMode_OnKey(0x14, false, Map())
		AssertEqual("chat", GameChatMode_State(), "T opens the chat")
		; The game has not drawn its chat box yet: two misses must not close it.
		Screen.Visible := false
		Screen.Look(), Screen.Look()
		AssertEqual("chat", GameChatMode_State(), "the screen is not trusted right after the chat key")
		Screen.Now += 1000
		Screen.Look(), Screen.Look()
		AssertEqual("game", GameChatMode_State(), "after the grace, misses close it")
	} finally _GameChatMode_ResetForTest()
}
Test("game chat vision loop: the screen waits out the grace after a key (game-chat-vision-loop-grace)", _GCVLT_GraceAfterKeys)

_GCVLT_RefusalAndBackoff() {
	Screen := _GCVLT_Screen()
	try {
		_GCVLT_Start(Screen)
		Screen.Cost := 90
		First := Screen.Look()
		AssertEqual(400, Screen.Armed[Screen.Armed.Length]["delay"], "a slow look doubles the wait")
		Screen.Cost := 10
		Screen.Look()
		AssertEqual(200, Screen.Armed[Screen.Armed.Length]["delay"], "a cheap look brings it back")
		Screen.Reason := "capture_empty"
		Screen.Fullscreen := true
		Armed := Screen.Armed.Length
		Screen.Look()
		AssertFalse(GameChatVisionLoop_Running(), "a refusal stops the looks")
		AssertEqual(Armed, Screen.Armed.Length, "no look is armed after a refusal")
		AssertEqual("capture_fullscreen", GameChatVisionLoop_Refused("game.exe"),
			"an empty capture of a window covering its monitor is the exclusive fullscreen's refusal")
		Rows := _LAY_GameChatVisionRows(Map("layout", Map(ConfigLeaf.GAME_CHAT_VISION, Map("game.exe",
			Map("image", "game.exe.png", "x", 0.1, "y", 0.8, "width", 0.3, "height", 0.05)))), "game.exe", (*) => true)
		AssertTrue(Rows[1].Get("disabled", false) && InStr(Rows[1]["label"], t("platform_reason.game_chat_vision_fullscreen")),
			"the menu says why, greyed")
		Screen3 := _GCVLT_Screen()
		_GCVLT_Start(Screen3)
		Screen3.Reason := "capture_empty"
		Screen3.Look()
		AssertEqual("capture_empty", GameChatVisionLoop_Refused("game.exe"), "a windowed game's empty capture keeps its own reason")
		Screen2 := _GCVLT_Screen()
		_GCVLT_Start(Screen2, Map("image", "game.exe.png", "x", 0, "y", 0, "width", 1, "height", 1))
		AssertFalse(GameChatVisionLoop_Running() && Screen2.Rects.Length, "a region past the cap is never captured")
		if Screen2.Armed.Length
			Screen2.Look()
		AssertEqual(0, Screen2.Rects.Length, "the whole window is too large to look at")
		AssertEqual("region_too_large", GameChatVisionLoop_Refused("game.exe"))
	} finally _GameChatMode_ResetForTest()
}
Test("game chat vision loop: a refusal stops the looks, a slow look backs off (game-chat-vision-loop-refusal)", _GCVLT_RefusalAndBackoff)

_GCVLT_MenuCapture() {
	Screen := _GCVLT_Screen()
	Written := []
	Write := (Path, Value) => (Written.Push(Map("path", Path, "value", Value)), true)
	try {
		_GCVLT_Start(Screen, Map("image", "other.png", "x", 0, "y", 0, "width", 0.1, "height", 0.1))
		Features := Map("layout", Map(ConfigLeaf.GAME_KEYS_APPS, Map("game.exe", "physical")))
		Rows := _LAY_GameChatVisionRows(Features, "game.exe", Write)
		AssertEqual(t("menu.layout.game_chat_vision_capture"), Rows[1]["label"], "a game without a reference offers the capture")
		AssertFalse(Rows[1].Get("disabled", false), "its window is known")
		Activated := []
		AssertTrue(GameChatVisionLoop_BeginCapture("game.exe", 0x1234, Write, (H) => Activated.Push(H)))
		AssertEqual("menu.layout.game_chat_vision_hint", _GCMT_Last(Screen.Notified), "the user is told to open the chat")
		AssertEqual(0x1234, _GCMT_Last(Activated), "the game comes back to the front")
		AssertFalse(IsObject(Screen.Selection), "no selection before the chat opens")
		GameChatMode_OnKey(0x14, true, Map())
		Screen.Look()
		AssertTrue(IsObject(Screen.Selection), "the chat key opened it: the region selection starts after the grace")
		Screen.Selection.Call(Map("x", 1700, "y", 700, "width", 100, "height", 40), "")
		AssertEqual("menu.layout.game_chat_vision_outside", _GCMT_Last(Screen.Notified), "a region past the window is refused")
		AssertEqual(0, Written.Length)
		GameChatVisionLoop_BeginCapture("game.exe", 0x1234, Write, (H) => 0)
		GameChatMode_OnKey(0x14, false, Map())
		GameChatMode_OnKey(0x1C, true, Map()), GameChatMode_OnKey(0x1C, false, Map())
		GameChatMode_OnKey(0x14, true, Map())
		Screen.Look()
		Screen.Selection.Call(Map("x", 200, "y", 750, "width", 800, "height", 50), "")
		AssertEqual("C:\fake\game_chat\game.exe.png", _GCMT_Last(Screen.Saved), "the captured box is kept as the game's PNG")
		AssertEqual(ConfigKey.LAYOUT_GAME_CHAT_VISION, Written[1]["path"])
		Ref := Written[1]["value"]["game.exe"]
		AssertEqual("0.1250 0.7500 0.5000 0.0500", Format("{:.4f} {:.4f} {:.4f} {:.4f}", Ref["x"], Ref["y"], Ref["width"], Ref["height"]),
			"the region is stored as fractions of the window")
		Kept := Map("layout", Map(ConfigLeaf.GAME_CHAT_VISION, Written[1]["value"]))
		Rows := _LAY_GameChatVisionRows(Kept, "game.exe", Write)
		AssertEqual(t("menu.layout.game_chat_vision_remove"), Rows[1]["label"], "a game with a reference can stop it")
		AssertEqual(1, Rows.Length, "the interval is set in config.toml only")
		GameChatMode_Refresh()
		AssertTrue(GameChatVisionLoop_Remove("game.exe", Write))
		AssertEqual("C:\fake\game_chat\other.png", _GCMT_Last(Screen.Removed), "removing deletes the PNG")
		AssertEqual(0, _GCMT_Last(Written)["value"].Count, "and the setting")
	} finally _GameChatMode_ResetForTest()
}
Test("game chat vision loop: the menu captures and removes a game's reference (game-chat-vision-menu)", _GCVLT_MenuCapture)

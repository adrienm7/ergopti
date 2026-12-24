; tests/unit/layouts/engine/test_game_chat_vision_behaviour.ahk

; ==============================================================================
; MODULE: Game Chat Vision Behaviour Tests (Windows)
; DESCRIPTION:
; The limits and the refusals of the chat detection that the shared vectors and
; the loop scenario leave out: the exact edges of a reference, of its interval
; and of the region looked at (game_chat_vision.ahk), then the looks that must
; not happen or must not count (paused, no window, an answer come too late, a
; capture or a match that fails) and every way the capture of a reference is
; abandoned (game_chat_vision_loop.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_GCVB_Ref(Changes := 0) {
	Ref := Map("image", "game.exe.png", "x", 0.125, "y", 0.75, "width", 0.5, "height", 0.05)
	if IsObject(Changes)
		for Key, Value in Changes
			Ref[Key] := Value
	return Ref
}

_GCVB_Rect(X, Y, Width, Height) => Map("x", X, "y", Y, "width", Width, "height", Height)

_GCVB_Show(Rect) => IsObject(Rect) ? Rect["x"] . "," . Rect["y"] . "," . Rect["width"] . "," . Rect["height"] : "none"

_GCVB_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index == 1 ? "" : "|") . Item
	return Text
}

; Runs Body(Screen, World, LoopPorts) with game.exe in front, looked at through fakes.
_GCVB_WithLoop(Body, Ref := 0) {
	global _GCVL
	Screen := _GCVLT_Screen()
	try {
		World := _GCVLT_Start(Screen, Ref)
		Body.Call(Screen, World, _GCVL["ports"])
	} finally _GameChatMode_ResetForTest()
}

_GCVB_Fail(*) {
	throw Error("refused")
}





; ==============================
; ==============================
; ======= 2/ A reference =======
; ==============================
; ==============================

_GCVB_ReferenceEdges() {
	AssertTrue(GameChatVision_ValidRef(_GCVB_Ref()))
	for Good in [Map("threshold", 0.5), Map("threshold", 1), Map("x", 0.5), Map("y", 0.95), Map("detector", "other")]
		AssertTrue(GameChatVision_ValidRef(_GCVB_Ref(Good)), "accepted #" . A_Index)
	for Bad in [Map("threshold", 0.499), Map("threshold", 1.001), Map("threshold", "high"), Map("detector", 3),
			Map("x", 0.501), Map("y", 0.951), Map("x", -0.001), Map("y", -0.001), Map("x", "left"),
			Map("width", 0), Map("height", 0), Map("width", -0.1), Map("x", 0, "width", 1.001),
			Map("image", "game.jpg"), Map("image", "a\game.png"), Map("image", ".png.exe"), Map("image", 4),
			Map("image", "gamepng")]
		AssertFalse(GameChatVision_ValidRef(_GCVB_Ref(Bad)), "refused #" . A_Index)
	for Field in ["image", "x", "y", "width", "height"] {
		Ref := _GCVB_Ref()
		Ref.Delete(Field)
		AssertFalse(GameChatVision_ValidRef(Ref), "a reference needs its " . Field)
	}
}
Test("game chat vision behaviour: a reference is a PNG and a region inside the window", _GCVB_ReferenceEdges)

_GCVB_Resolve(Vision, Interval := "") {
	Layout := Map(ConfigLeaf.GAME_CHAT_VISION, Vision)
	if Interval !== ""
		Layout[ConfigLeaf.GAME_CHAT_VISION_INTERVAL_MS] := Interval
	return GameChatVision_Resolve(Map("layout", Layout))
}

_GCVB_SettingsEdges() {
	; The schema's bounds are 100 and 1000 ms; 200 is the default.
	for Pair in [[100, 100], [1000, 1000], [250, 250], [300.0, 300], [99, 200], [1001, 200], [250.5, 200], ["fast", 200]]
		AssertEqual(Pair[2], _GCVB_Resolve(Map(), Pair[1])["interval_ms"], "interval " . Pair[1])
	Stored := Map("Game.exe", _GCVB_Ref())
	Settings := _GCVB_Resolve(Stored)
	Settings["apps"]["Game.exe"]["x"] := 0.3
	AssertEqual(0.125, Stored["Game.exe"]["x"], "the references are copies")
	for Outdated in [Map("", _GCVB_Ref()), Map(3, _GCVB_Ref()), Map("game.exe", "game.png"), [_GCVB_Ref()]]
		AssertEqual(0, _GCVB_Resolve(Outdated)["apps"].Count, "outdated references #" . A_Index)
	AssertEqual(0, GameChatVision_Resolve(Map("layout", 1))["apps"].Count, "no layout section, no reference")
	AssertEqual(0.3, GameChatVision_RefFor(Settings, "windows", "GAME.exe")["x"], "found whatever its stored case")
	AssertEqual(0, GameChatVision_RefFor(Settings, "windows", "other.exe"))
	AssertEqual(0, GameChatVision_RefFor(Settings, "windows", ""), "no game has no reference")
	Limits := GameChatVision_Limits()
	AssertEqual(5, Limits.Count)
	for Name, Value in Limits
		AssertEqual(TimingsGet("screen_vision", "game_chat_vision_" . Name), Value, Name)
}
Test("game chat vision behaviour: the interval stays between the presets, the references are copies", _GCVB_SettingsEdges)

_GCVB_StoringReferences() {
	Settings := Map("apps", Map("Game.exe", _GCVB_Ref(), "other.exe", _GCVB_Ref()))
	AssertThrows(() => GameChatVision_AppsWith(Settings, "windows", " ", _GCVB_Ref()), "a reference needs its game")
	AssertThrows(() => GameChatVision_AppsWith(Settings, "windows", "a.exe", Map("image", "a.png")), "a whole reference")
	AssertThrows(() => GameChatVision_ImageName("windows", ""), "a file name needs its game")
	Ref := _GCVB_Ref(Map("x", 0.25))
	Apps := GameChatVision_AppsWith(Settings, "windows", "GAME.exe", Ref)
	Ref["x"] := 0
	AssertEqual(2, Apps.Count, "the other case is replaced, the other game kept")
	AssertEqual(0.25, Apps["game.exe"]["x"], "with a copy")
	AssertEqual(2, Settings["apps"].Count, "the settings read are not modified")
	AssertTrue(Settings["apps"].Has("Game.exe"))
	AssertEqual("other.exe", _GCVB_Keys(GameChatVision_AppsWith(Settings, "windows", "game.exe", 0)), "removed")
	AssertEqual("Game.exe|other.exe", _GCVB_Keys(GameChatVision_AppsWith(Settings, "macos", "game.exe", 0)),
		"a macOS identity is exact")
}
_GCVB_Keys(Table) {
	Keys := []
	for Key in Table
		Keys.Push(Key)
	return _GCVB_Join(Keys)
}
Test("game chat vision behaviour: a reference is stored once under its game", _GCVB_StoringReferences)





; ===============================
; ===============================
; ======= 3/ The geometry =======
; ===============================
; ===============================

_GCVB_SelectionEdges() {
	Frame := _GCVB_Rect(100, 50, 800, 400)
	Whole := GameChatVision_RefOfSelection(Frame, Frame, "g.png")
	AssertEqual("0,0,1,1", Format("{:g},{:g},{:g},{:g}", Whole["ref"]["x"], Whole["ref"]["y"], Whole["ref"]["width"],
		Whole["ref"]["height"]), "the whole window is inside it")
	AssertEqual("g.png", Whole["ref"]["image"]), AssertEqual("", Whole["reason"])
	for Outside in [_GCVB_Rect(99, 50, 800, 400), _GCVB_Rect(100, 49, 800, 400), _GCVB_Rect(100, 50, 801, 400),
			_GCVB_Rect(100, 50, 800, 401), _GCVB_Rect(200, 60, 0, 10), _GCVB_Rect(200, 60, 10, 0), "drawn"] {
		Result := GameChatVision_RefOfSelection(Outside, Frame, "g.png")
		AssertEqual(0, Result["ref"], "refused selection #" . A_Index)
		AssertEqual("outside_window", Result["reason"])
	}
	for NoWindow in [0, _GCVB_Rect(0, 0, 0, 400), _GCVB_Rect(0, 0, 800, 0)]
		AssertEqual(0, GameChatVision_RefOfSelection(_GCVB_Rect(0, 0, 10, 10), NoWindow, "g.png")["ref"],
			"a minimized window #" . A_Index)
}
Test("game chat vision behaviour: a selection one pixel past the window is refused", _GCVB_SelectionEdges)

_GCVB_RegionEdges() {
	Limits := Map("max_region_px", 200000)
	Whole := Map("x", 0, "y", 0, "width", 1, "height", 1)
	Frame := _GCVB_Rect(-1000, 20, 400, 500)
	AssertEqual("-1000,20,400,500", _GCVB_Show(GameChatVision_Region(Whole, Frame, Limits)["rect"]),
		"a region of exactly the cap, on a monitor left of the first")
	Refused := GameChatVision_Region(Whole, Frame, Map("max_region_px", 199999))
	AssertEqual("none", _GCVB_Show(Refused["rect"])), AssertEqual("region_too_large", Refused["reason"])
	; A quarter of 200x80 is 50x20 on each side; the window is far enough on every side.
	Inside := Map("x", 0.25, "y", 0.5, "width", 0.25, "height", 0.1)
	AssertEqual("1150,480,300,120", _GCVB_Show(GameChatVision_Region(Inside, _GCVB_Rect(1000, 100, 800, 800), Limits)["rect"]))
	for NoWindow in [0, _GCVB_Rect(0, 0, 0, 5), _GCVB_Rect(0, 0, 5, 0), _GCVB_Rect(0, 0, 1, 1)] {
		Refused := GameChatVision_Region(Map("x", 0.2, "y", 0.2, "width", 0.1, "height", 0.1), NoWindow, Limits)
		AssertEqual("none", _GCVB_Show(Refused["rect"]), "no region #" . A_Index)
		AssertEqual("outside_window", Refused["reason"])
	}
}
Test("game chat vision behaviour: the region looked at has its margin, up to the cap", _GCVB_RegionEdges)

_GCVB_TrackerEdges() {
	Limits := Map("budget_ms", 60, "max_interval_ms", 2000, "grace_ms", 800, "confirmations", 3)
	for Wrong in [0, -200, "200 ms"]
		AssertThrows(((Value) => GameChatVision_New(Value)).Bind(Wrong), "an interval is above zero")
	Tracker := GameChatVision_New(300)
	AssertThrows(() => GameChatVision_Observe(Tracker, "game", 0, 0, Limits), "a look has an outcome")
	See := (Now, State := "game", Visible := true) => GameChatVision_Observe(Tracker, State, Map("visible", Visible, "reason", ""), Now, Limits)
	See(1000), See(1100)
	AssertTrue(See(1200)["visible"], "the third look confirms")
	GameChatVision_KeyChanged(Tracker, 1200, Limits)
	See(1300), See(1400)
	AssertFalse(See(1999).Has("visible"), "confirmed, but still in the grace")
	AssertTrue(See(2000)["visible"], "trusted again from the end of the grace")
	GameChatVision_KeyChanged(Tracker, 2000, Limits)
	AssertFalse(See(2800).Has("visible"), "a key starts the count again")
	AssertFalse(See(2900, "chat").Has("visible"), "a chat seen in chat mode changes nothing")
	See(3000, "chat", false), See(3100, "chat", false)
	AssertFalse(See(3200, "game", false).Has("visible"), "nor does one unseen in game mode")
	AssertEqual(300, GameChatVision_NextDelay(Tracker, 60, Limits), "a look of exactly the budget is not slow")
	AssertEqual(600, GameChatVision_NextDelay(Tracker, 61, Limits))
	AssertEqual(300, GameChatVision_NextDelay(Tracker, 60, Limits))
	AssertEqual(300, GameChatVision_NextDelay(Tracker, 0, Limits), "never below the chosen interval")
}
Test("game chat vision behaviour: looks confirm after the grace and slow down past the budget", _GCVB_TrackerEdges)





; ============================
; ============================
; ======= 4/ The looks =======
; ============================
; ============================

_GCVB_LoopBeforeStart() {
	_GameChatMode_ResetForTest()
	AssertFalse(GameChatVisionLoop_Running())
	AssertEqual("", GameChatVisionLoop_Refused("game.exe"))
	AssertFalse(GameChatVisionLoop_BeginCapture("game.exe", 1, (*) => true, (*) => 0), "no capture before the start")
	Written := 0
	AssertFalse(GameChatVisionLoop_Remove("game.exe", (*) => Written += 1))
	AssertEqual(0, Written, "nothing is written before the start")
	try {
		GameChatVisionLoop_Init(_GCVLT_Screen().Ports())
		AssertThrows(() => GameChatVisionLoop_Init(), "started once")
		AssertFalse(GameChatVisionLoop_Running(), "started, with no game in front")
	} finally _GameChatMode_ResetForTest()
}
Test("game chat vision behaviour: a loop not started looks at nothing", _GCVB_LoopBeforeStart)

_GCVB_OneLoopPerWindow() => _GCVB_WithLoop(_GCVB_OneLoopPerWindowBody)
_GCVB_OneLoopPerWindowBody(Screen, World, Ports) {
	Disarmed := []
	Ports["disarm"] := (Fn) => Disarmed.Push(Fn)
	AssertEqual(1, Screen.Armed.Length, "the game in front arms one look")
	AssertEqual(200, Screen.Armed[1]["delay"], "after the chosen interval")
	World.Focus("game.exe")
	AssertEqual(1, Screen.Armed.Length, "the same window keeps its loop")
	GameChatVisionLoop_Sync("game", "GAME.exe", 0x9999)
	AssertEqual(2, Screen.Armed.Length, "another window of the game starts again")
	AssertTrue(Disarmed.Length == 1 && Disarmed[1] == Screen.Armed[1]["fn"], "after the first look is cancelled")
	Screen.Armed[1]["fn"].Call()
	AssertEqual(0, Screen.Rects.Length, "a cancelled look that still runs captures nothing")
	GameChatVisionLoop_Sync("none", "game.exe", 0x9999)
	AssertFalse(GameChatVisionLoop_Running(), "no game, no look")
	AssertEqual(2, Disarmed.Length)
	GameChatVisionLoop_Sync("game", "second.exe", 1)
	AssertFalse(GameChatVisionLoop_Running(), "a game without a reference is not looked at")
	AssertEqual(2, Screen.Armed.Length)
}
Test("game chat vision behaviour: one look is armed per game window", _GCVB_OneLoopPerWindow)

_GCVB_NoCapture() => _GCVB_WithLoop(_GCVB_NoCaptureBody)
_GCVB_NoCaptureBody(Screen, World, Ports) {
	Ports["suspended"] := () => true
	Screen.Look()
	AssertEqual(0, Screen.Rects.Length, "nothing is captured while paused")
	AssertEqual(2000, Screen.Armed[2]["delay"], "the next look waits the longest interval")
	Ports["suspended"] := () => false
	Frame := Screen.Frame
	Screen.Frame := 0
	Screen.Look()
	AssertEqual(0, Screen.Rects.Length, "nor without a window rectangle")
	AssertEqual(2000, Screen.Armed[3]["delay"])
	Screen.Frame := Frame
	Screen.Look()
	AssertEqual(1, Screen.Rects.Length, "the loop is still alive")
	AssertEqual(200, Screen.Armed[4]["delay"])
}
Test("game chat vision behaviour: a pause or a missing window only delays the looks", _GCVB_NoCapture)

_GCVB_LateAnswers() => _GCVB_WithLoop(_GCVB_LateAnswersBody)
_GCVB_LateAnswersBody(Screen, World, Ports) {
	Captured := 0, Matched := 0, Matches := 0
	Ports["capture"] := (Rect, Callback) => Captured := Callback
	Ports["match"] := (Image, Templates, Options, Callback) => (Matches += 1, Matched := Callback)
	Screen.Look()
	AssertEqual(1, Screen.Armed.Length, "no second look before the answer")
	World.Focus("notepad.exe"), World.Focus("game.exe")
	Armed := Screen.Armed.Length
	Captured.Call(Map("source", "look.png"), "")
	AssertEqual(0, Matches, "a capture of the former focus is not matched")
	Captured.Call(0, "capture_refused")
	AssertEqual("", GameChatVisionLoop_Refused("game.exe"), "nor does its refusal stop the new looks")
	Screen.Look()
	Captured.Call(Map("source", "look.png"), "")
	World.Focus("notepad.exe"), World.Focus("game.exe")
	Matched.Call([], Map("game_chat", "capture_unavailable"))
	AssertEqual("", GameChatVisionLoop_Refused("game.exe"), "a match of the former focus counts for nothing")
	AssertTrue(GameChatVisionLoop_Running())
	AssertEqual(Armed + 1, Screen.Armed.Length, "only the new focus armed a look")
}
Test("game chat vision behaviour: an answer of a former focus is dropped", _GCVB_LateAnswers)

; Runs one look with one port replaced; returns the refusal it leaves.
_GCVB_RefusalOf(Port, Value, Fullscreen := false) {
	Reason := ""
	Body(Screen, World, Ports) {
		Ports[Port] := Value
		Screen.Fullscreen := Fullscreen
		Screen.Look()
		Reason := GameChatVisionLoop_Refused("GAME.exe")
		AssertEqual(Reason == "", GameChatVisionLoop_Running(), "a refusal alone stops the looks")
	}
	_GCVB_WithLoop(Body)
	return Reason
}

_GCVB_Refusals() {
	Answer := (Reason) => ((Rect, Callback) => Callback.Call(0, Reason))
	AssertEqual("capture_unavailable", _GCVB_RefusalOf("capture", _GCVB_Fail), "a capture that throws")
	AssertEqual("capture_unavailable", _GCVB_RefusalOf("start", _GCVB_Fail), "a service that does not start")
	AssertEqual("capture_unavailable", _GCVB_RefusalOf("match", _GCVB_Fail), "a match that throws")
	AssertEqual("capture_unavailable", _GCVB_RefusalOf("capture", Answer("")), "no image and no reason")
	AssertEqual("capture_refused", _GCVB_RefusalOf("capture", Answer("capture_refused")), "a windowed game")
	AssertEqual("capture_fullscreen", _GCVB_RefusalOf("capture", Answer("capture_refused"), true))
	AssertEqual("capture_permission_missing", _GCVB_RefusalOf("capture", Answer("capture_permission_missing"), true),
		"the fullscreen explains no other refusal")
	AssertEqual("bad_template", _GCVB_RefusalOf("match",
		(Image, Templates, Options, Callback) => Callback.Call([], Map("game_chat", "bad_template"))), "a refused reference")
	AssertEqual("", _GCVB_RefusalOf("match",
		(Image, Templates, Options, Callback) => Callback.Call([], Map("another", "bad_template"))), "another's refusal")
}
Test("game chat vision behaviour: each failed look names why the game is no longer looked at", _GCVB_Refusals)

_GCVB_RefusalForgotten() => _GCVB_WithLoop(_GCVB_RefusalForgottenBody)
_GCVB_RefusalForgottenBody(Screen, World, Ports) {
	Screen.Reason := "capture_empty"
	Screen.Look()
	World.Focus("notepad.exe"), World.Focus("game.exe")
	AssertFalse(GameChatVisionLoop_Running(), "a refused game is not looked at again on the next focus")
	AssertEqual("", GameChatVisionLoop_Refused("other.exe"), "the refusal is that game's")
	GameChatMode_Refresh()
	AssertEqual("", GameChatVisionLoop_Refused("game.exe"), "a settings change forgets it")
	AssertTrue(GameChatVisionLoop_Running(), "and looks again")
}
Test("game chat vision behaviour: a refusal lasts until the settings change", _GCVB_RefusalForgotten)

_GCVB_UnknownDetector() => _GCVB_WithLoop(_GCVB_UnknownDetectorBody, _GCVB_Ref(Map("detector", "ocr")))
_GCVB_UnknownDetectorBody(Screen, World, Ports) {
	AssertFalse(GameChatVisionLoop_Running())
	AssertEqual("detector_unavailable", GameChatVisionLoop_Refused("game.exe"))
	AssertEqual(0, Screen.Armed.Length)
}
Test("game chat vision behaviour: a reference of an unknown detector is never looked at", _GCVB_UnknownDetector)

_GCVB_Template() {
	Seen := []
	Record(Screen, World, Ports) {
		Ports["match"] := (Image, Templates, Options, Callback) => (Seen.Push([Image, Templates, Options]), Callback.Call([], 0))
		Screen.Look()
	}
	_GCVB_WithLoop(Record)
	_GCVB_WithLoop(Record, _GCVB_Ref(Map("threshold", 0.6)))
	AssertEqual("look.png", Seen[1][1]["source"], "the captured image is matched")
	AssertEqual(1, Seen[1][2].Length)
	AssertEqual("C:\fake\game_chat\game.exe.png", Seen[1][2][1]["path"], "against the game's own PNG")
	AssertEqual(0.92, Seen[1][2][1]["threshold"], "at the shared threshold")
	AssertEqual(0.92, Seen[1][3]["threshold"], "with the shared options")
	AssertEqual(0.6, Seen[2][2][1]["threshold"], "unless the reference has its own")
}
Test("game chat vision behaviour: the look is matched against the game's reference", _GCVB_Template)





; ========================================
; ========================================
; ======= 5/ Capturing a reference =======
; ========================================
; ========================================

; Opens the chat of the game in front, then runs the selection armed for it.
_GCVB_OpenChat(Screen) {
	GameChatMode_OnKey(0x14, true), GameChatMode_OnKey(0x14, false)
	Armed := Screen.Armed[Screen.Armed.Length]
	Armed["fn"].Call()
	return Armed["delay"]
}

_GCVB_CaptureWaits() => _GCVB_WithLoop(_GCVB_CaptureWaitsBody, _GCVB_Ref(Map("detector", "ocr")))
_GCVB_CaptureWaitsBody(Screen, World, Ports) {
	Write := (*) => true
	AssertFalse(GameChatVisionLoop_BeginCapture("game.exe", 0, Write, (*) => 0), "no window, no capture")
	AssertEqual(0, Screen.Notified.Length)
	AssertTrue(GameChatVisionLoop_BeginCapture("other.exe", 1, Write, _GCVB_Fail),
		"a game that does not come to the front is still waited for")
	GameChatMode_OnKey(0x14, true), GameChatMode_OnKey(0x14, false)
	AssertEqual(0, Screen.Armed.Length, "the chat of another game starts no selection")
	GameChatMode_Resync()
	GameChatVisionLoop_BeginCapture("GAME.exe", 1, Write, (*) => 0)
	Limit := TimingsGet("screen_vision", "region_select_timeout_ms")
	Screen.Now += Limit
	AssertEqual(800, _GCVB_OpenChat(Screen), "the chat opened at the deadline is drawn within the grace")
	AssertTrue(IsObject(Screen.Selection), "then the selection starts")
	Screen.Selection.Call(0, "cancelled")
	AssertEqual(1 + 1, Screen.Notified.Length, "a cancelled selection says nothing more than the two hints")
	GameChatMode_Resync()
	GameChatVisionLoop_BeginCapture("game.exe", 1, Write, (*) => 0)
	Screen.Now += Limit + 1
	Armed := Screen.Armed.Length
	GameChatMode_OnKey(0x14, true), GameChatMode_OnKey(0x14, false)
	AssertEqual(Armed, Screen.Armed.Length, "past the deadline the capture is abandoned")
}
Test("game chat vision behaviour: a capture waits for its own game's chat, up to the deadline", _GCVB_CaptureWaits)

; Captures a reference of game.exe with some ports replaced; returns what the
; user is told after the hint, and Written gets each write.
_GCVB_CaptureWith(Changes, Written) {
	Told := []
	Body(Screen, World, Ports) {
		for Name, Port in Changes
			Ports[Name] := Port
		Write := (Path, Value) => (Written.Push(Value), true)
		GameChatVisionLoop_BeginCapture("game.exe", 0x1234, Write, (*) => 0)
		_GCVB_OpenChat(Screen)
		if IsObject(Screen.Selection)
			Screen.Selection.Call(_GCVB_Rect(200, 750, 800, 50), "")
		Told := Screen.Notified
		Told.RemoveAt(1)
	}
	_GCVB_WithLoop(Body, _GCVB_Ref(Map("detector", "ocr")))
	return _GCVB_Join(Told)
}

_GCVB_CaptureRefusals() {
	Written := []
	Unavailable := "keepawake.reason.capture_unavailable"
	AssertEqual(Unavailable, _GCVB_CaptureWith(Map("select", (Callback) => false), Written), "no selection can start")
	AssertEqual("menu.layout.game_chat_vision_reason.capture_empty", _GCVB_CaptureWith(
		Map("capture", (Rect, Callback) => Callback.Call(0, "capture_empty")), Written), "the refusal is named")
	AssertEqual(Unavailable, _GCVB_CaptureWith(Map("capture", (Rect, Callback) => Callback.Call(0, "")), Written))
	AssertEqual(Unavailable, _GCVB_CaptureWith(Map("save", _GCVB_Fail), Written), "a PNG that is not kept")
	AssertEqual("menu.layout.game_chat_vision_outside", _GCVB_CaptureWith(
		Map("frame", (Hwnd) => _GCVB_Rect(0, 0, 999, 1000)), Written), "a region past the window")
	AssertEqual(0, Written.Length, "a refused capture stores no reference")
	AssertEqual("", _GCVB_CaptureWith(Map(), Written), "a kept capture is told by the menu")
	AssertEqual(1, Written.Length)
	AssertEqual("game.exe.png", Written[1]["game.exe"]["image"])
}
Test("game chat vision behaviour: a refused capture says why and stores nothing", _GCVB_CaptureRefusals)

_GCVB_Removal() => _GCVB_WithLoop(_GCVB_RemovalBody)
_GCVB_RemovalBody(Screen, World, Ports) {
	Written := []
	AssertTrue(GameChatVisionLoop_Remove("second.exe", (Path, Value) => (Written.Push(Value), true)))
	AssertEqual(1, Written[1].Count, "the other game keeps its reference")
	AssertEqual(0, Screen.Removed.Length, "a game without a reference has no PNG to delete")
	AssertFalse(GameChatVisionLoop_Remove("GAME.exe", (*) => false), "a refused write is reported")
	AssertFalse(GameChatVisionLoop_Remove("game.exe", (*) => "1"), "only true is a write")
	AssertEqual("C:\fake\game_chat\game.exe.png", Screen.Removed[1])
	Ports["remove"] := _GCVB_Fail
	AssertTrue(GameChatVisionLoop_Remove("game.exe", (*) => true), "a PNG that stays does not undo the setting")
}
Test("game chat vision behaviour: removing a reference reports its write", _GCVB_Removal)

; modules/keymap/keylayout/game_chat_vision_loop.ahk

; ==============================================================================
; MODULE: Game Chat Vision Loop (Windows)
; DESCRIPTION:
; Phase 2 of game mode and chat mode: while a listed game with a chat
; reference (layout.game_chat_vision) is in front, look at the drawn region of
; its window every layout.game_chat_vision_interval_ms (paced by the shared
; tracker) and let what is on screen correct
; the chat state the keys lost (the chat closed by the game itself, opened with
; the mouse). The policy is game_chat_vision.ahk (the twin of the shared
; game_chat_vision.lua); the capture and the match are the screen vision
; service's (platform/system/vision/screen_vision.ahk), started once through
; AutoClickVision. The menu captures and removes a game's reference.
;
; FEATURES & RATIONALE:
; 1. Only the region of the game window is captured (GameChatVision_Region
;    keeps it inside the window); nothing is looked at outside a listed game
;    with a reference, while the driver is paused, or once a game's looks were
;    refused (the reason is shown in the menu, the chat key keeps working).
; 2. One look at a time, re-armed with GameChatVision_NextDelay: a look past
;    the budget doubles the wait up to the cap. An answer from a look the loop
;    no longer owns (focus moved, settings changed) is dropped by generation.
; 3. A key-driven change of mode starts the grace (GameChatVision_KeyChanged):
;    the game draws or erases its chat box late.
; 4. Every side effect is a port (capture, match, frame, timer, clock), so the
;    tests drive the loop with fake captures.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\game_chat_vision.ahk





; =====================================
; =====================================
; ======= 1/ State and settings =======
; =====================================
; =====================================

; The loop once GameChatVisionLoop_Init ran, 0 before.
global _GCVL := 0

; The service's refusals a game in exclusive fullscreen gives (DXGI hands GDI
; nothing): the capture is refused or comes back empty. With the game's window
; covering its whole monitor they are named "capture_fullscreen".
global GAME_CHAT_VISION_FULLSCREEN_REASONS := Map("capture_empty", true, "capture_refused", true)

/**
 * Starts the loop once (GameChatMode_Init calls it).
 * @param {Map} Ports Test seams, each a callable: "capture" (Rect, Callback(Image, Reason)),
 *   "match" (Image, Templates, Options, Callback(Hits, Refused)), "frame" (Hwnd -> Map x, y,
 *   width, height, or 0), "now" (milliseconds), "arm" (DelayMs, Fn -> schedules Fn once),
 *   "disarm" (Fn), "suspended" (-> Boolean), "start" (starts the screen vision service),
 *   "folder" (-> the references' folder), "defaults" (-> auto_click_defaults.json's Map),
 *   "limits" (-> GameChatVision_Limits's Map), "notify" (Key -> tells the user),
 *   "select" (Callback(Rect, Reason) -> starts the region selection, false when it cannot),
 *   "save" (SourcePng, TargetPng -> true once copied), "remove" (Path), "fullscreen" (Hwnd ->
 *   whether the window covers its whole monitor).
 */
GameChatVisionLoop_Init(Ports := 0) {
	global _GCVL
	if IsObject(_GCVL)
		throw Error("The game chat vision loop is already initialized.")
	if !(Ports is Map)
		Ports := Map()
	Defaults := Map(
		"capture", (Rect, Callback) => ScreenVisionCaptureRegion(Rect, Callback),
		"match", (Image, Templates, Options, Callback) => ScreenVisionMatch(Image, Templates, Options, Callback),
		"frame", GameChatPorts_WindowFrame,
		"now", () => A_TickCount,
		"arm", (DelayMs, Fn) => SetTimer(Fn, -Max(1, DelayMs)),
		"disarm", (Fn) => SetTimer(Fn, 0),
		"suspended", () => A_IsSuspended ? true : false,
		"start", () => AutoClickVision(),
		"folder", _GCVL_Folder,
		"defaults", () => _AutoClickShared("shortcuts\data\auto_click_defaults.json"),
		"limits", () => GameChatVision_Limits(),
		"notify", (Key) => NotifierSend(t(Key), Map("level", "info")),
		"select", (Callback) => RegionSelect(Callback),
		"save", GameChatPorts_SaveReference,
		"remove", (Path) => FSDelete(Path),
		"fullscreen", GameChatPorts_CoversMonitor)
	for Name, Default in Defaults
		if !Ports.Has(Name)
			Ports[Name] := Default
	_GCVL := Map("ports", Ports, "settings", Map("apps", Map(), "interval_ms", 0), "limits", 0,
		"app", "", "hwnd", 0, "tracker", 0, "generation", 0, "timer", 0, "busy", false,
		"refused", Map(), "pending", 0, "interval_logged", 0)
}

; The references' folder: game_chat\ in the configuration folder.
_GCVL_Folder() {
	global _ConfigDir
	return RTrim(_ConfigDir, "\") . "\game_chat"
}

/**
 * Reads the vision settings again (GameChatMode_Refresh): a game whose
 * reference changed is looked at again, its old refusal forgotten.
 * @param {Map} FeaturesSource
 */
GameChatVisionLoop_Settings(FeaturesSource) {
	global _GCVL
	if !IsObject(_GCVL)
		return
	_GCVL["settings"] := GameChatVision_Resolve(FeaturesSource)
	_GCVL["refused"] := Map()
	_GCVL_Stop()
}

/**
 * The refusal that stopped a game's looks, "" for none (the menu's row).
 * @param {String} App
 * @returns {String}
 */
GameChatVisionLoop_Refused(App) {
	global _GCVL
	if !IsObject(_GCVL)
		return ""
	return _GCVL["refused"].Get(GameKeys_AppKey("windows", App), "")
}

/**
 * Whether the loop is looking at a game now (tests and the menu).
 * @returns {Boolean}
 */
GameChatVisionLoop_Running() {
	global _GCVL
	return IsObject(_GCVL) && IsObject(_GCVL["tracker"])
}





; =================================
; =================================
; ======= 2/ Start and stop =======
; =================================
; =================================

/**
 * Starts or stops the looks for the window in front: a listed game (the
 * machine in game or chat mode) with a reference whose detector exists and
 * whose looks were not refused. Called after every focus, key and settings
 * change; a loop already looking at that game keeps its streaks.
 * @param {String} State The machine's state.
 * @param {String} App The executable in front.
 * @param {Integer} Hwnd Its window.
 */
GameChatVisionLoop_Sync(State, App, Hwnd) {
	global _GCVL
	if !IsObject(_GCVL)
		return
	Ref := State == GameKeysName.ChatState.NONE ? 0 : GameChatVision_RefFor(_GCVL["settings"], "windows", App)
	Key := GameKeys_AppKey("windows", App)
	Wanted := IsObject(Ref) && !_GCVL["refused"].Has(Key)
	if Wanted && !GameChatVision_DetectorOk(Ref)["ok"] {
		_GCVL_Refuse(Key, GameChatVision_DetectorOk(Ref)["reason"])
		Wanted := false
	}
	if !Wanted
		return _GCVL_Stop()
	if IsObject(_GCVL["tracker"]) && _GCVL["app"] == Key && _GCVL["hwnd"] == Hwnd
		return
	_GCVL_Stop()
	if !IsObject(_GCVL["limits"])
		_GCVL["limits"] := _GCVL["ports"]["limits"].Call()
	_GCVL["app"] := Key, _GCVL["hwnd"] := Hwnd
	_GCVL["tracker"] := GameChatVision_New(_GCVL["settings"]["interval_ms"])
	_GCVL["generation"] += 1
	try LoggerInfo("GameChat", "Looking for the chat of {1} every {2} ms.", Key, _GCVL["settings"]["interval_ms"])
	_GCVL_Arm(_GCVL["settings"]["interval_ms"])
}

/**
 * The keys changed the mode: the screen is not trusted for the grace.
 */
GameChatVisionLoop_KeyChanged() {
	global _GCVL
	if !IsObject(_GCVL) || !IsObject(_GCVL["tracker"])
		return
	GameChatVision_KeyChanged(_GCVL["tracker"], _GCVL["ports"]["now"].Call(), _GCVL["limits"])
}

; Stops the looks; an answer still on its way is dropped by generation.
_GCVL_Stop() {
	global _GCVL
	if IsObject(_GCVL["timer"])
		_GCVL["ports"]["disarm"].Call(_GCVL["timer"])
	_GCVL["timer"] := 0, _GCVL["tracker"] := 0, _GCVL["busy"] := false
	_GCVL["generation"] += 1
}

_GCVL_Arm(DelayMs) {
	global _GCVL
	Fn := _GCVL_Look.Bind(_GCVL["generation"])
	_GCVL["timer"] := Fn
	_GCVL["ports"]["arm"].Call(DelayMs, Fn)
}

; Stops a game's looks for good (until its settings change) and says why once.
_GCVL_Refuse(Key, Reason) {
	global _GCVL
	if !_GCVL["refused"].Has(Key)
		try LoggerWarn("GameChat", "Chat detection stopped for {1}: {2}. The chat key alone switches the mode.", Key, Reason)
	_GCVL["refused"][Key] := Reason
}





; ===========================
; ===========================
; ======= 3/ One look =======
; ===========================
; ===========================

; Captures the region, matches the reference, then decides.
_GCVL_Look(Generation) {
	global _GCVL
	if !IsObject(_GCVL) || Generation != _GCVL["generation"] || !IsObject(_GCVL["tracker"])
		return
	_GCVL["timer"] := 0
	Ports := _GCVL["ports"]
	; Paused: no capture; look again later, at the longest wait.
	if Ports["suspended"].Call()
		return _GCVL_Arm(_GCVL["limits"]["max_interval_ms"])
	Ref := GameChatVision_RefFor(_GCVL["settings"], "windows", _GCVL["app"])
	if !IsObject(Ref)
		return _GCVL_Stop()
	Frame := Ports["frame"].Call(_GCVL["hwnd"])
	if !IsObject(Frame)
		return _GCVL_Arm(_GCVL["limits"]["max_interval_ms"])
	Region := GameChatVision_Region(Ref, Frame, _GCVL["limits"])
	if !IsObject(Region["rect"])
		return _GCVL_Done(Generation, Map("reason", Region["reason"]), 0)
	Started := Ports["now"].Call()
	_GCVL["busy"] := true
	try {
		Ports["start"].Call()
		Ports["capture"].Call(Region["rect"], _GCVL_Captured.Bind(Generation, Started, Ref))
	} catch as Err {
		LoggerError("GameChat", "The chat region could not be captured: {1}.", Err.Message)
		_GCVL_Done(Generation, Map("reason", "capture_unavailable"), 0)
	}
}

_GCVL_Captured(Generation, Started, Ref, Image, Reason := "") {
	global _GCVL, GAME_CHAT_VISION_FULLSCREEN_REASONS
	if !IsObject(_GCVL) || Generation != _GCVL["generation"]
		return
	if !IsObject(Image) {
		Reason := Reason != "" ? Reason : "capture_unavailable"
		if GAME_CHAT_VISION_FULLSCREEN_REASONS.Has(Reason) && _GCVL["ports"]["fullscreen"].Call(_GCVL["hwnd"])
			Reason := "capture_fullscreen"
		return _GCVL_Done(Generation, Map("reason", Reason), _GCVL["ports"]["now"].Call() - Started)
	}
	Defaults := _GCVL["ports"]["defaults"].Call()
	Template := Map("id", "game_chat", "path", _GCVL["ports"]["folder"].Call() . "\" . Ref["image"],
		"threshold", Ref.Has("threshold") ? Ref["threshold"] : Defaults["threshold"])
	try _GCVL["ports"]["match"].Call(Image, [Template], Defaults, _GCVL_Matched.Bind(Generation, Started))
	catch as Err {
		LoggerError("GameChat", "The chat reference could not be matched: {1}.", Err.Message)
		_GCVL_Done(Generation, Map("reason", "capture_unavailable"), _GCVL["ports"]["now"].Call() - Started)
	}
}

_GCVL_Matched(Generation, Started, Hits, Refused) {
	global _GCVL
	if !IsObject(_GCVL) || Generation != _GCVL["generation"]
		return
	Elapsed := _GCVL["ports"]["now"].Call() - Started
	if (Refused is Map) && Refused.Has("game_chat")
		return _GCVL_Done(Generation, Map("reason", Refused["game_chat"]), Elapsed)
	_GCVL_Done(Generation, Map("visible", (Hits is Array) && Hits.Length > 0), Elapsed)
}

; One look's outcome: the mode the screen asks for, a refusal, the next wait.
_GCVL_Done(Generation, Look, Elapsed) {
	global _GCVL, _GCM
	_GCVL["busy"] := false
	Tracker := _GCVL["tracker"]
	State := IsObject(_GCM) ? _GCM["machine"]["state"] : GameKeysName.ChatState.NONE
	Outcome := GameChatVision_Observe(Tracker, State, Look, _GCVL["ports"]["now"].Call(), _GCVL["limits"])
	try LoggerDebug("GameChat", "Chat look in {1}: {2} in {3} ms.", _GCVL["app"],
		Look.Has("reason") ? Look["reason"] : (Look["visible"] ? "visible" : "hidden"), Elapsed)
	if Outcome.Has("stop") {
		_GCVL_Refuse(_GCVL["app"], Outcome["stop"])
		return _GCVL_Stop()
	}
	if Outcome.Has("visible") && IsObject(_GCM) && GameChat_Vision(_GCM["machine"], Outcome["visible"]) {
		try LoggerInfo("GameChat", "{1} in {2}: the screen shows the chat {3}.", _GCM["machine"]["state"],
			_GCVL["app"], Outcome["visible"] ? "open" : "closed")
		_GCM_Apply()
	}
	if Generation != _GCVL["generation"] || !IsObject(_GCVL["tracker"])
		return
	Wait := GameChatVision_NextDelay(Tracker, Elapsed, _GCVL["limits"])
	if Wait != _GCVL["interval_logged"] {
		if _GCVL["interval_logged"] != 0 || Wait != _GCVL["settings"]["interval_ms"]
			try LoggerInfo("GameChat", "Chat looks in {1} now every {2} ms (the last took {3} ms).", _GCVL["app"], Wait, Elapsed)
		_GCVL["interval_logged"] := Wait
	}
	_GCVL_Arm(Wait)
}





; ========================================
; ========================================
; ======= 4/ Capturing a reference =======
; ========================================
; ========================================

/**
 * Captures a game's chat reference: the user is told to open the chat, the
 * game comes back to the front, and once the chat key opened chat mode in it
 * the region selection starts; the drawn region must lie inside the game
 * window. Writes the reference through WriteFn.
 * @param {String} App The game's executable.
 * @param {Integer} Hwnd Its window.
 * @param {Func} WriteFn WriteFn(Path, Value) persists one leaf.
 * @param {Func} Activate Port: brings the game to the front (WinActivate by default).
 * @returns {Boolean} Whether the capture waits for the chat.
 */
GameChatVisionLoop_BeginCapture(App, Hwnd, WriteFn, Activate := 0) {
	global _GCVL
	if !IsObject(_GCVL) || !Hwnd
		return false
	_GCVL["pending"] := Map("app", GameKeys_AppKey("windows", App), "hwnd", Hwnd, "write", WriteFn,
		"deadline", _GCVL["ports"]["now"].Call() + TimingsGet("screen_vision", "region_select_timeout_ms"))
	_GCVL["ports"]["notify"].Call("menu.layout.game_chat_vision_hint")
	if !HasMethod(Activate, "Call")
		Activate := (H) => WinActivate("ahk_id " . H)
	try Activate.Call(Hwnd)
	return true
}

/**
 * The machine changed: a capture waiting for its game's chat starts its
 * region selection once the grace let the game draw its chat box.
 * @param {String} State
 * @param {String} App
 */
GameChatVisionLoop_OnMode(State, App) {
	global _GCVL
	if !IsObject(_GCVL) || !IsObject(_GCVL["pending"])
		return
	Pending := _GCVL["pending"]
	if _GCVL["ports"]["now"].Call() > Pending["deadline"] {
		_GCVL["pending"] := 0
		return
	}
	if State != GameKeysName.ChatState.CHAT || GameKeys_AppKey("windows", App) != Pending["app"]
		return
	if !IsObject(_GCVL["limits"])
		_GCVL["limits"] := _GCVL["ports"]["limits"].Call()
	_GCVL["ports"]["arm"].Call(_GCVL["limits"]["grace_ms"], _GCVL_SelectRegion)
}

_GCVL_SelectRegion(*) {
	global _GCVL
	if !IsObject(_GCVL) || !IsObject(_GCVL["pending"])
		return
	Pending := _GCVL["pending"]
	_GCVL["ports"]["start"].Call()
	if !_GCVL["ports"]["select"].Call(_GCVL_Selected.Bind(Pending)) {
		_GCVL["pending"] := 0
		_GCVL["ports"]["notify"].Call("keepawake.reason.capture_unavailable")
	}
}

_GCVL_Selected(Pending, Rect, Reason := "") {
	global _GCVL
	_GCVL["pending"] := 0
	if !IsObject(Rect)
		return
	Frame := _GCVL["ports"]["frame"].Call(Pending["hwnd"])
	Image := GameChatVision_ImageName("windows", Pending["app"])
	Made := GameChatVision_RefOfSelection(Rect, Frame, Image)
	if !IsObject(Made["ref"])
		return _GCVL["ports"]["notify"].Call("menu.layout.game_chat_vision_outside")
	_GCVL["ports"]["capture"].Call(Rect, _GCVL_Kept.Bind(Pending, Made["ref"]))
}

_GCVL_Kept(Pending, Ref, Image, Reason := "") {
	global _GCVL
	if !IsObject(Image)
		return _GCVL["ports"]["notify"].Call(GameChatVision_ReasonKey(Reason != "" ? Reason : "capture_unavailable"))
	try _GCVL["ports"]["save"].Call(Image["source"], _GCVL["ports"]["folder"].Call() . "\" . Ref["image"])
	catch as Err {
		LoggerError("GameChat", "The chat reference could not be kept: {1}.", Err.Message)
		return _GCVL["ports"]["notify"].Call("keepawake.reason.capture_unavailable")
	}
	Apps := GameChatVision_AppsWith(_GCVL["settings"], "windows", Pending["app"], Ref)
	Pending["write"].Call(ConfigKey.LAYOUT_GAME_CHAT_VISION, Apps)
	try LoggerInfo("GameChat", "Chat reference of {1} kept ({2}).", Pending["app"], Ref["image"])
}

/**
 * Removes a game's chat reference: its setting and its PNG.
 * @param {String} App
 * @param {Func} WriteFn WriteFn(Path, Value) persists one leaf.
 * @returns {Boolean} Whether it was written.
 */
GameChatVisionLoop_Remove(App, WriteFn) {
	global _GCVL
	if !IsObject(_GCVL)
		return false
	Ref := GameChatVision_RefFor(_GCVL["settings"], "windows", App)
	Written := WriteFn.Call(ConfigKey.LAYOUT_GAME_CHAT_VISION, GameChatVision_AppsWith(_GCVL["settings"], "windows", App, 0))
	if IsObject(Ref)
		try _GCVL["ports"]["remove"].Call(_GCVL["ports"]["folder"].Call() . "\" . Ref["image"])
	return (Written is Integer) && Written == true
}

/** Forgets the loop (test seam). */
_GameChatVisionLoop_ResetForTest() {
	global _GCVL
	if IsObject(_GCVL)
		try _GCVL_Stop()
	_GCVL := 0
}

; layouts/engine/keylayout/game_chat_vision.ahk

; ==============================================================================
; MODULE: Game Chat Vision
; DESCRIPTION:
; The chat detection of game mode and chat mode (maintainer idea of 2026-12-07): seeing a
; game's open chat box corrects a chat state the keys lost, the chat closed by
; the game itself or opened with the mouse. The chat key stays the instant
; trigger; a look only corrects. The Windows twin of _shared/layouts/engine/
; emulation/game_chat_vision.lua: both replay
; _shared/tests/corpus/layouts/game_chat_vision_vectors.json.
;
; FEATURES & RATIONALE:
; 1. One reference per game (layout.game_chat_vision): a PNG of its open chat
;    box and the region of the game window it was drawn in, as fractions of
;    the window. Only that region of the game window is ever captured.
; 2. A deterministic template match; the detector is named in the reference so
;    another one can be added later, and an unknown one is refused.
; 3. A bounded cost: a look slower than the budget doubles the wait up to a
;    cap, cheap looks bring it back; a region past the pixel cap is refused; a
;    refusal stops the looks for that game, the chat key keeps working.
; 4. No flicker: several looks in a row must agree, and the screen is not
;    trusted for a grace period after the keys changed the mode.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\..\_generated\game_keys_names.ahk
#Include %A_LineFile%\..\game_keys.ahk





; ================================================
; ================================================
; ======= 1/ References and their settings =======
; ================================================
; ================================================

; The detectors a reference may name; the template match is the only one built.
global GAME_CHAT_VISION_DETECTORS := Map("template", true)

/**
 * The limits of the looks, from the timings registry ([screen_vision]).
 * @returns {Map} budget_ms, max_interval_ms, grace_ms, confirmations, max_region_px.
 */
GameChatVision_Limits() {
	return Map("budget_ms", TimingsGet("screen_vision", "game_chat_vision_budget_ms"),
		"max_interval_ms", TimingsGet("screen_vision", "game_chat_vision_max_interval_ms"),
		"grace_ms", TimingsGet("screen_vision", "game_chat_vision_grace_ms"),
		"confirmations", TimingsGet("screen_vision", "game_chat_vision_confirmations"),
		"max_region_px", TimingsGet("screen_vision", "game_chat_vision_max_region_px"))
}

; Whether a value is a fraction of the window (Positive: above 0 too).
_GameChatVision_Fraction(Value, Positive := false) {
	if !(Value is Number) || Value < 0 || Value > 1
		return false
	return !Positive || Value > 0
}

/**
 * Whether a value is a game's reference.
 * @param {Any} Ref
 * @returns {Boolean}
 */
GameChatVision_ValidRef(Ref) {
	if !(Ref is Map)
		return false
	Image := Ref.Get("image", "")
	if !(Image is String) || !RegExMatch(Image, "D)^[A-Za-z0-9._-]+\.png$")
		return false
	for Field in ["x", "y"]
		if !_GameChatVision_Fraction(Ref.Get(Field, ""))
			return false
	for Field in ["width", "height"]
		if !_GameChatVision_Fraction(Ref.Get(Field, ""), true)
			return false
	if Ref["x"] + Ref["width"] > 1 + 1e-9 || Ref["y"] + Ref["height"] > 1 + 1e-9
		return false
	if Ref.Has("threshold") && (!(Ref["threshold"] is Number) || Ref["threshold"] < 0.5 || Ref["threshold"] > 1)
		return false
	if Ref.Has("detector") && !(Ref["detector"] is String)
		return false
	return true
}

; A copy of a reference.
_GameChatVision_Copy(Ref) {
	Copy := Map()
	for Field, Value in Ref
		Copy[Field] := Value
	return Copy
}

/**
 * The vision settings of a Features map. A value in another shape is outdated
 * configuration: it reads as its default, reported once per leaf.
 * @param {Map} FeaturesSource
 * @returns {Map} "apps" (game -> reference, a new Map) and "interval_ms".
 */
GameChatVision_Resolve(FeaturesSource) {
	static Reported := Map()
	Report(Leaf) {
		if Reported.Has(Leaf)
			return
		Reported[Leaf] := true
		try LoggerWarn("Layout", "layout.{1} is not in the shape of the chat detection — read as its default.", Leaf)
	}
	Layout := FeaturesSource.Has("layout") && FeaturesSource["layout"] is Map ? FeaturesSource["layout"] : Map()
	Apps := Layout.Get(ConfigLeaf.GAME_CHAT_VISION, Map())
	Valid := Apps is Map
	if Valid
		for App, Ref in Apps
			if !(App is String) || App == "" || !GameChatVision_ValidRef(Ref)
				Valid := false
	if !Valid {
		Report(ConfigLeaf.GAME_CHAT_VISION)
		Apps := Map()
	}
	Entry := ManifestFindEntryByPath(ConfigKey.LAYOUT_GAME_CHAT_VISION_INTERVAL_MS)
	if !(Entry is Map) || !Entry.Has("preset_values") || !(Entry["preset_values"] is Array)
		throw Error("The manifest declares no layout.game_chat_vision_interval_ms presets.")
	Presets := Entry["preset_values"]
	Interval := Layout.Get(ConfigLeaf.GAME_CHAT_VISION_INTERVAL_MS, "")
	; Any whole number between the menu's first and last presets.
	Allowed := Interval is Number && Interval == Floor(Interval)
		&& Interval >= Presets[1] && Interval <= Presets[Presets.Length]
	if !Allowed {
		if Interval != ""
			Report(ConfigLeaf.GAME_CHAT_VISION_INTERVAL_MS)
		Interval := ManifestDefaultFor(ConfigKey.LAYOUT_GAME_CHAT_VISION_INTERVAL_MS)
	}
	Copy := Map()
	for App, Ref in Apps
		Copy[App] := _GameChatVision_Copy(Ref)
	return Map("apps", Copy, "interval_ms", Integer(Interval))
}

/**
 * The reference of a game, whatever case it was stored in off macOS.
 * @param {Map} Settings GameChatVision_Resolve's result (only "apps" is read).
 * @param {String} Platform
 * @param {Any} App
 * @returns {Map|Integer} The reference, 0 for none.
 */
GameChatVision_RefFor(Settings, Platform, App) {
	Key := GameKeys_AppKey(Platform, App)
	if Key == ""
		return 0
	if Settings["apps"].Has(Key)
		return Settings["apps"][Key]
	if Platform == "macos"
		return 0
	for Name, Ref in Settings["apps"]
		if StrLower(Name) == Key
			return Ref
	return 0
}

/**
 * The game table after a game's reference is set or removed.
 * @param {Map} Settings
 * @param {String} Platform
 * @param {String} App
 * @param {Map|Integer} Ref 0 removes the game's reference.
 * @returns {Map} A new table.
 */
GameChatVision_AppsWith(Settings, Platform, App, Ref) {
	Key := GameKeys_AppKey(Platform, App)
	if Key == ""
		throw ValueError("A game identity is required to set its chat reference.")
	if IsObject(Ref) && !GameChatVision_ValidRef(Ref)
		throw ValueError("Not a chat reference.")
	Apps := Map()
	for Name, Value in Settings["apps"]
		if (Platform == "macos" ? Name !== Key : StrLower(Name) != Key)
			Apps[Name] := Value
	if IsObject(Ref)
		Apps[Key] := _GameChatVision_Copy(Ref)
	return Apps
}

/**
 * The PNG file name of a game's reference: its identity with every character
 * outside letters, digits, dot, dash and underscore replaced.
 * @param {String} Platform
 * @param {String} App
 * @returns {String}
 */
GameChatVision_ImageName(Platform, App) {
	Key := GameKeys_AppKey(Platform, App)
	if Key == ""
		throw ValueError("A game identity is required to name its chat reference.")
	return RegExReplace(Key, "[^A-Za-z0-9._-]", "_") . ".png"
}





; =======================================
; =======================================
; ======= 2/ The region looked at =======
; =======================================
; =======================================

/**
 * The reference of a region the user drew over the game window.
 * @param {Map} Selection x, y, width, height in screen pixels.
 * @param {Map} Frame The game window x, y, width, height in screen pixels.
 * @param {String} Image The PNG file name.
 * @returns {Map} "ref" (0 when the region is not inside the window) and "reason".
 */
GameChatVision_RefOfSelection(Selection, Frame, Image) {
	Outside := Map("ref", 0, "reason", "outside_window")
	if !(Selection is Map) || !(Frame is Map) || Frame["width"] <= 0 || Frame["height"] <= 0
			|| Selection["width"] <= 0 || Selection["height"] <= 0
		return Outside
	if Selection["x"] < Frame["x"] || Selection["y"] < Frame["y"]
			|| Selection["x"] + Selection["width"] > Frame["x"] + Frame["width"]
			|| Selection["y"] + Selection["height"] > Frame["y"] + Frame["height"]
		return Outside
	return Map("ref", Map("image", Image,
		"x", (Selection["x"] - Frame["x"]) / Frame["width"],
		"y", (Selection["y"] - Frame["y"]) / Frame["height"],
		"width", Selection["width"] / Frame["width"],
		"height", Selection["height"] / Frame["height"]), "reason", "")
}

/**
 * The screen rectangle of a reference's region in the game window as it is
 * now, enlarged by a quarter of its size on each side and kept inside the window.
 * @param {Map} Ref
 * @param {Map} Frame The game window x, y, width, height in screen pixels.
 * @param {Map} Limits GameChatVision_Limits's result.
 * @returns {Map} "rect" (x, y, width, height; 0 when refused) and "reason".
 */
GameChatVision_Region(Ref, Frame, Limits) {
	if !(Frame is Map) || Frame["width"] <= 0 || Frame["height"] <= 0
		return Map("rect", 0, "reason", "outside_window")
	MarginX := Floor(Ref["width"] * Frame["width"] * 0.25 + 0.5)
	MarginY := Floor(Ref["height"] * Frame["height"] * 0.25 + 0.5)
	Left := Max(Frame["x"], Floor(Frame["x"] + Ref["x"] * Frame["width"] + 0.5) - MarginX)
	Top := Max(Frame["y"], Floor(Frame["y"] + Ref["y"] * Frame["height"] + 0.5) - MarginY)
	Right := Min(Frame["x"] + Frame["width"], Floor(Frame["x"] + (Ref["x"] + Ref["width"]) * Frame["width"] + 0.5) + MarginX)
	Bottom := Min(Frame["y"] + Frame["height"], Floor(Frame["y"] + (Ref["y"] + Ref["height"]) * Frame["height"] + 0.5) + MarginY)
	Rect := Map("x", Left, "y", Top, "width", Right - Left, "height", Bottom - Top)
	if Rect["width"] <= 0 || Rect["height"] <= 0
		return Map("rect", 0, "reason", "outside_window")
	if Rect["width"] * Rect["height"] > Limits["max_region_px"]
		return Map("rect", 0, "reason", "region_too_large")
	return Map("rect", Rect, "reason", "")
}

/**
 * Whether a reference's detector exists here.
 * @param {Map} Ref
 * @returns {Map} "ok" and "reason" ("" when ok).
 */
GameChatVision_DetectorOk(Ref) {
	global GAME_CHAT_VISION_DETECTORS
	Detector := Ref.Get("detector", "template")
	if GAME_CHAT_VISION_DETECTORS.Has(Detector)
		return Map("ok", true, "reason", "")
	return Map("ok", false, "reason", "detector_unavailable")
}





; ==============================
; ==============================
; ======= 3/ The tracker =======
; ==============================
; ==============================

; The text of each refusal the menu shows (game_chat_vision.lua REASON_KEYS);
; any other reads as the screen being unreadable.
global GAME_CHAT_VISION_REASON_KEYS := Map(
	"capture_permission_missing", "keepawake.reason.capture_permission_missing",
	"capture_unavailable", "keepawake.reason.capture_unavailable",
	"capture_fullscreen", "platform_reason.game_chat_vision_fullscreen",
	"capture_refused", "menu.layout.game_chat_vision_reason.capture_refused",
	"capture_empty", "menu.layout.game_chat_vision_reason.capture_empty",
	"capture_wayland_region", "menu.layout.game_chat_vision_reason.capture_wayland_region",
	"region_too_large", "menu.layout.game_chat_vision_reason.region_too_large",
	"detector_unavailable", "menu.layout.game_chat_vision_reason.detector_unavailable",
	"outside_window", "menu.layout.game_chat_vision_outside"
)

/**
 * The locale key of a refusal's text.
 * @param {String} Reason
 * @returns {String}
 */
GameChatVision_ReasonKey(Reason) {
	global GAME_CHAT_VISION_REASON_KEYS
	return GAME_CHAT_VISION_REASON_KEYS.Get(Reason, GAME_CHAT_VISION_REASON_KEYS["capture_unavailable"])
}

/**
 * A new tracker for the game in front.
 * @param {Integer} IntervalMs The chosen interval.
 * @returns {Map}
 */
GameChatVision_New(IntervalMs) {
	if !(IntervalMs is Number) || IntervalMs <= 0
		throw ValueError("The game chat vision needs its interval.")
	return Map("base_ms", IntervalMs, "interval_ms", IntervalMs, "seen", 0, "unseen", 0, "quiet_until", 0, "refused", "")
}

/**
 * The keys changed the mode: the screen is not trusted for the grace.
 * @param {Map} Tracker
 * @param {Integer} Now Milliseconds.
 * @param {Map} Limits
 */
GameChatVision_KeyChanged(Tracker, Now, Limits) {
	Tracker["quiet_until"] := Now + Limits["grace_ms"]
	Tracker["seen"] := 0, Tracker["unseen"] := 0
}

/**
 * One look's outcome.
 * @param {Map} Tracker
 * @param {String} State The machine's state.
 * @param {Map} Look "visible" (Boolean) or "reason" (a refusal).
 * @param {Integer} Now Milliseconds.
 * @param {Map} Limits
 * @returns {Map} "visible" (the mode the screen asks for, absent for none) or "stop" (a reason).
 */
GameChatVision_Observe(Tracker, State, Look, Now, Limits) {
	if !(Look is Map)
		throw ValueError("A look needs its outcome.")
	if Look.Has("reason") && Look["reason"] != "" {
		Tracker["refused"] := Look["reason"]
		return Map("stop", Look["reason"])
	}
	if Look.Get("visible", false)
		Tracker["seen"] += 1, Tracker["unseen"] := 0
	else
		Tracker["seen"] := 0, Tracker["unseen"] += 1
	if Now < Tracker["quiet_until"] || (State != GameKeysName.ChatState.GAME && State != GameKeysName.ChatState.CHAT)
		return Map()
	if State == GameKeysName.ChatState.GAME && Tracker["seen"] >= Limits["confirmations"]
		return Map("visible", true)
	if State == GameKeysName.ChatState.CHAT && Tracker["unseen"] >= Limits["confirmations"]
		return Map("visible", false)
	return Map()
}

/**
 * The wait before the next look, after one that took ElapsedMs.
 * @param {Map} Tracker
 * @param {Number} ElapsedMs
 * @param {Map} Limits
 * @returns {Integer}
 */
GameChatVision_NextDelay(Tracker, ElapsedMs, Limits) {
	if ElapsedMs > Limits["budget_ms"]
		Tracker["interval_ms"] := Min(Tracker["interval_ms"] * 2, Limits["max_interval_ms"])
	else if Tracker["interval_ms"] > Tracker["base_ms"]
		Tracker["interval_ms"] := Max(Tracker["base_ms"], Floor(Tracker["interval_ms"] / 2))
	return Tracker["interval_ms"]
}

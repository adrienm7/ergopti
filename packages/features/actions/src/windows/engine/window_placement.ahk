; gestures/engine/window_placement.ahk

; ==============================================================================
; MODULE: Window Placement (Windows)
; DESCRIPTION:
; The window actions of the shared catalogue that Windows has no shortcut for on
; every supported version: minimize the active window, put it in the top or
; bottom half or in a quarter of its screen, centre it, and keep it above the
; others. Win+Left, Win+Right and Win+Shift+Arrow stay plain keystrokes
; generated from the catalogue.
;
; FEATURES & RATIONALE:
; 1. The zones are a port of _shared/shortcuts/engine/actions/window_zones.lua, pinned by
;    _shared/tests/corpus/window_zones/vectors.json.
; 2. The visible frame fills the zone. A window's rectangle counts an invisible
;    resize border on three sides, which left a gap between two snapped windows.
; 3. Native calls go through SystemControl (platform/system/control.ahk), and the
;    actions are registered deferred like every other system action.
; ==============================================================================

#Requires AutoHotkey v2.0




; =================================
; =================================
; ======= 1/ Pure Geometry ========
; =================================
; =================================

; The part of the usable screen each action fills, as fractions.
; @returns {Map} Action id -> { X, Y, W, H }.
GestureWindowZones() {
	return Map(
		"snap_top", { X: 0, Y: 0, W: 1, H: 0.5 },
		"snap_bottom", { X: 0, Y: 0.5, W: 1, H: 0.5 },
		"snap_top_left", { X: 0, Y: 0, W: 0.5, H: 0.5 },
		"snap_top_right", { X: 0.5, Y: 0, W: 0.5, H: 0.5 },
		"snap_bottom_left", { X: 0, Y: 0.5, W: 0.5, H: 0.5 },
		"snap_bottom_right", { X: 0.5, Y: 0.5, W: 0.5, H: 0.5 })
}

; The rectangle a zone covers. Its edges are rounded, not its size, so two
; neighbouring zones share their edge.
; @param {Object} Area The usable screen { X, Y, W, H }.
; @param {Object} Zone A GestureWindowZones entry.
; @returns {Object} { X, Y, W, H } in whole pixels.
GestureWindowZoneRect(Area, Zone) {
	Left := Floor(Area.X + Area.W * Zone.X)
	Top := Floor(Area.Y + Area.H * Zone.Y)
	Right := Floor(Area.X + Area.W * (Zone.X + Zone.W))
	Bottom := Floor(Area.Y + Area.H * (Zone.Y + Zone.H))
	return { X: Left, Y: Top, W: Right - Left, H: Bottom - Top }
}

; Where a window goes to be centred, its size kept. One larger than the screen
; keeps its top-left corner in reach.
; @param {Object} Area The usable screen { X, Y, W, H }.
; @returns {Object} { X, Y, W, H }.
GestureWindowCentered(Area, Width, Height) {
	return { X: Floor(Area.X + Max(0, Area.W - Width) / 2), Y: Floor(Area.Y + Max(0, Area.H - Height) / 2),
		W: Width, H: Height }
}





; ============================
; ============================
; ======= 2/ Actions =========
; ============================
; ============================

; The active window an action may change, or 0 with the reason logged.
; @returns {Integer} Its handle.
_GestureActiveUserWindow(Action, Sys) {
	global GESTURE_SYS_SHELL_CLASSES
	Active := Sys.ActiveWindow()
	if IsObject(Active) && !GESTURE_SYS_SHELL_CLASSES.Has(Active.Class)
		return Active.Hwnd
	LoggerWarn("gestures", "{1} refused: {2}.", Action,
		IsObject(Active) ? "it is the Windows shell" : "there is no active window")
	return 0
}

; Puts the active window where Compute says.
; @param {String} Action The action id, for the log.
; @param {Func} Compute (Area, Frame) -> the visible rectangle wanted.
_GesturePlaceWindow(Action, Compute, Sys) {
	Sys := _GestureSys(Sys)
	Hwnd := _GestureActiveUserWindow(Action, Sys)
	if !Hwnd
		return false
	Placement := Sys.WindowPlacement(Hwnd)
	if !IsObject(Placement) {
		LoggerError("gestures", "{1}: the active window could not be measured.", Action)
		return false
	}
	if !Sys.PlaceWindow(Hwnd, Compute(Placement.Area, Placement.Frame), Placement.Border) {
		LoggerError("gestures", "{1} was refused by Windows (a window of a higher privilege?).", Action)
		return false
	}
	LoggerInfo("gestures", "{1}: the active window was placed.", Action)
	return true
}

GestureSysSnapWindow(Action, Sys := 0) {
	Zone := GestureWindowZones()[Action]
	return _GesturePlaceWindow(Action, (Area, *) => GestureWindowZoneRect(Area, Zone), Sys)
}

GestureSysCenterWindow(Sys := 0) {
	return _GesturePlaceWindow("center_window",
		(Area, Frame) => GestureWindowCentered(Area, Frame.W, Frame.H), Sys)
}

GestureSysMinimizeWindow(Sys := 0) {
	Sys := _GestureSys(Sys)
	Hwnd := _GestureActiveUserWindow("minimize_window", Sys)
	if !Hwnd
		return false
	if !Sys.MinimizeWindow(Hwnd) {
		LoggerError("gestures", "minimize_window was refused by Windows (a window of a higher privilege?).")
		return false
	}
	LoggerInfo("gestures", "The active window was minimized.")
	return true
}

; Keeps the active window above the others, or gives it back its place. Never
; one of the driver's own, which are only ever shown and focused.
GestureSysAlwaysOnTopToggle(Sys := 0) {
	Sys := _GestureSys(Sys)
	Hwnd := _GestureActiveUserWindow("always_on_top_toggle", Sys)
	if !Hwnd
		return false
	Active := Sys.ActiveWindow()
	if !IsObject(Active) || Active.Hwnd != Hwnd || Active.Pid == Sys.OwnPid() {
		LoggerWarn("gestures", "always_on_top_toggle refused: the window is the driver's own, or no longer active.")
		return false
	}
	Topmost := !Sys.WindowIsTopmost(Hwnd)
	if !Sys.SetWindowTopmost(Hwnd, Topmost) {
		LoggerError("gestures", "always_on_top_toggle was refused by Windows (a window of a higher privilege?).")
		return false
	}
	LoggerInfo("gestures", Topmost ? "The active window stays on top." : "The active window no longer stays on top.")
	return true
}

GESTURE_ACTIONS["minimize_window"] := { Fn: _GestureMakeSystemRunner("minimize_window", GestureSysMinimizeWindow) }
GESTURE_ACTIONS["center_window"] := { Fn: _GestureMakeSystemRunner("center_window", GestureSysCenterWindow) }
GESTURE_ACTIONS["always_on_top_toggle"] := { Fn: _GestureMakeSystemRunner("always_on_top_toggle",
	GestureSysAlwaysOnTopToggle) }
for _ZoneActionId in GestureWindowZones()
	GESTURE_ACTIONS[_ZoneActionId] := { Fn: _GestureMakeSystemRunner(_ZoneActionId,
		GestureSysSnapWindow.Bind(_ZoneActionId)) }

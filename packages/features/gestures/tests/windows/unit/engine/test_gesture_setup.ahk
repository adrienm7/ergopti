; tests/unit/gestures/engine/test_gesture_setup.ahk

; ==============================================================================
; MODULE: Gesture Setup Data And Start (Windows)
; DESCRIPTION:
; The data a user needs to bind the touchpad by hand or automatically (slot
; order, shortcut of each slot, registry names and values), the start-up flag
; the first-run wizard leaves behind, and what the start of the module arms.
;
; FEATURES & RATIONALE:
; 1. The n-th slot is bound to Ctrl+Win+Shift+Fn: the shortcut the tutorial
;    shows and the KeyParams written to the registry must both say so.
; 2. The start is run for real: the window hook it arms must report the window
;    that comes to the front, and is released afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the module holds once loaded, read before any test runs.
global _GSU_AtLoad := _GSU_ReadAtLoad()

_GSU_ReadAtLoad() {
	global _GestureWinOrder, _GestureWinHook, _GestureCallbackPtr, _GestureRawTouchpad
	return {Order: IsSet(_GestureWinOrder) && _GestureWinOrder is Array && _GestureWinOrder.Length = 0,
		Hook: IsSet(_GestureWinHook) ? _GestureWinHook : "unset",
		Callback: IsSet(_GestureCallbackPtr) ? _GestureCallbackPtr : "unset",
		Raw: IsSet(_GestureRawTouchpad) ? _GestureRawTouchpad : "unset"}
}





; ===========================
; ===========================
; ======= 1/ Data ===========
; ===========================
; ===========================

_GSU_Slots() => ["tap_3", "swipe_3_up", "swipe_3_down", "swipe_3_left", "swipe_3_right",
	"tap_4", "swipe_4_up", "swipe_4_down", "swipe_4_left", "swipe_4_right"]

_GSU_Shortcuts() {
	global GESTURE_SHORTCUT_LABELS, GESTURE_REG_KEY_PARAMS, GESTURE_SLOTS, GESTURE_SLOT_LABELS
	Expected := _GSU_Slots()
	AssertEqual(10, GestureSlotIds().Length, "ten slots")
	AssertEqual(10, GestureShortcutLabels().Count, "ten shortcuts")
	for Index, Slot in Expected {
		AssertEqual(Slot, GestureSlotIds()[Index], "slot " . Index . " in menu order")
		AssertEqual(Slot, GESTURE_SLOTS[Index], "the alias " . Index)
		Shortcut := "ctrl+win+shift+F" . Index
		AssertEqual(Shortcut, GestureShortcutLabels()[Slot], Slot . " shortcut")
		AssertEqual(Shortcut, GESTURE_SHORTCUT_LABELS[Slot], Slot . " shortcut shown")
		; (virtual key of Fn << 16) | Ctrl+Shift+Win.
		AssertEqual(((0x6F + Index) << 16) | 7, GESTURE_REG_KEY_PARAMS[Slot], Slot . " registry KeyParams")
		AssertEqual(t("gesture.slots." . Slot), GESTURE_SLOT_LABELS[Slot], Slot . " label")
		AssertTrue(GESTURE_SLOT_LABELS[Slot] != "gesture.slots." . Slot, Slot . " has a translation")
		AssertEqual(ManifestRecommendedFor("gestures." . Slot), GestureRecommendedActions()[Slot], Slot . " recommendation")
	}
	AssertEqual(10, GestureRecommendedActions().Count, "a recommendation per slot")
}
Test("gesture setup: the n-th slot is Ctrl+Win+Shift+Fn everywhere", _GSU_Shortcuts)

_GSU_Registry() {
	global GESTURE_REG_PATH, GESTURE_REG_ACTIONS, GESTURE_REG_CUSTOM_VALUE, GESTURE_REG_KEY_PARAMS_NAMES
	global GESTURE_REG_ENABLE_NAMES, GESTURE_REG_CUSTOM_TAP_NAMES, GESTURE_REG_CUSTOM_TAP_VALUE
	global GESTURE_REG_FAMILY_ENABLES, GESTURE_REG_MASTER_ENABLES
	AssertEqual("HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\PrecisionTouchPad", GESTURE_REG_PATH)
	AssertEqual(65535, GESTURE_REG_CUSTOM_VALUE, "custom shortcut value")
	AssertEqual(7, GESTURE_REG_CUSTOM_TAP_VALUE, "custom tap value")
	AssertEqual(10, GESTURE_REG_ACTIONS.Count)
	AssertEqual(10, GESTURE_REG_KEY_PARAMS_NAMES.Count)
	AssertEqual(8, GESTURE_REG_ENABLE_NAMES.Count, "swipes only have a direction enable")
	AssertEqual(2, GESTURE_REG_CUSTOM_TAP_NAMES.Count, "taps only have a custom tap")
	AssertEqual(10, GESTURE_REG_FAMILY_ENABLES.Count)
	AssertEqual(4, GESTURE_REG_MASTER_ENABLES.Length)
	AssertEqual("ThreeFingerSlideUpAction", GESTURE_REG_ACTIONS["swipe_3_up"])
	AssertEqual("ThreeFingerUpKeyParams", GESTURE_REG_KEY_PARAMS_NAMES["swipe_3_up"])
	AssertEqual("ThreeFingerUp", GESTURE_REG_ENABLE_NAMES["swipe_3_up"])
	AssertEqual("CustomFourFingerTap", GESTURE_REG_CUSTOM_TAP_NAMES["tap_4"])
	AssertEqual("FourFingerTapEnabled", GESTURE_REG_FAMILY_ENABLES["tap_4"])
}
Test("gesture setup: the registry names are those Windows reads", _GSU_Registry)





; ===============================
; ===============================
; ======= 2/ Start-up ===========
; ===============================
; ===============================

_GSU_Loaded() {
	global _GSU_AtLoad
	AssertTrue(_GSU_AtLoad.Order, "no window is remembered yet")
	AssertEqual("0", String(_GSU_AtLoad.Hook), "no hook")
	AssertEqual("0", String(_GSU_AtLoad.Callback), "no callback")
	AssertEqual("0", String(_GSU_AtLoad.Raw), "no raw input")
}
Test("gesture setup: loading arms nothing", _GSU_Loaded)

_GSU_AutoConfigureFlag() {
	global GESTURE_AUTO_CONFIGURE_BOOT_DELAY_MS
	AssertEqual(2000, GESTURE_AUTO_CONFIGURE_BOOT_DELAY_MS, "the wait before the first auto-configuration")
	AssertTrue(_GestureAutoConfigureFlagEnabled(1), "asked")
	AssertFalse(_GestureAutoConfigureFlagEnabled(0), "not asked")
	AssertFalse(_GestureAutoConfigureFlagEnabled("_"), "absent")
	for _, Bad in [2, -1, 1.5, "1", "true", ""] {
		Raised := ""
		try _GestureAutoConfigureFlagEnabled(Bad)
		catch as Err
			Raised := Err
		AssertTrue(IsObject(Raised), "[" . Bad . "] is no TOML boolean")
		AssertEqual("TypeError", Type(Raised))
		AssertContains(Raised.Message, "auto_configure_on_next_start must be a TOML boolean")
	}
}
Test("gesture setup: the wizard's auto-configure flag is a TOML boolean", _GSU_AutoConfigureFlag)

; Runs the module's start and answers the lines it logged.
_GSU_Start() {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try _GestureStartWatching()
	finally LoggerClearTestSink()
	Text := ""
	for _, Line in Lines
		Text .= Line . "`n"
	return Text
}

_GSU_StartHeadless() {
	global _AHK_DRY_RUN, _GestureWinHook, _GestureRawTouchpad, Features
	AssertTrue(IsSet(_AHK_DRY_RUN), "the suite is headless")
	Was := Features["gestures"]["enabled"]
	Features["gestures"]["enabled"] := true
	RawTouchpadStart.DefineProp("Call", {Call: (*) => true})
	try {
		Text := _GSU_Start()
		AssertEqual(0, _GestureWinHook, "no hook is armed headless")
		AssertFalse(_GestureRawTouchpad, "nor raw input")
		AssertContains(Text, "Initialising gestures module", "the start is logged")
		AssertContains(Text, "window hook: unavailable, raw touchpad: unavailable", "and what was achieved")
	} finally {
		RawTouchpadStart.DeleteProp("Call")
		Features["gestures"]["enabled"] := Was
	}
}
Test("gesture setup: a headless start arms nothing", _GSU_StartHeadless)

; Raises the system's own « foreground changed » event for a window.
_GSU_Activate(Window) => DllCall("User32\NotifyWinEvent", "UInt", 0x0003, "Ptr", Window.Hwnd, "Int", 0, "Int", 0)

_GSU_Listed(Hwnd) {
	global _GestureWinOrder
	for _, Listed in _GestureWinOrder {
		if (Listed = Hwnd)
			return true
	}
	return false
}

_GSU_StartLive() {
	global _AHK_DRY_RUN, _GestureWinHook, _GestureCallbackPtr, _GestureRawTouchpad, _GestureWinOrder, Features
	Saved := {Dry: _AHK_DRY_RUN, Enabled: Features["gestures"]["enabled"], Order: _GestureWinOrder}
	First := Gui("+AlwaysOnTop", "Ergopti gesture first"), Second := Gui("+AlwaysOnTop", "Ergopti gesture second")
	First.Show("w300 h200"), Second.Show("w300 h200")
	try {
		_AHK_DRY_RUN := unset
		Features["gestures"]["enabled"] := false
		_GestureWinOrder := []
		Text := _GSU_Start()
		AssertTrue(_GestureWinHook != 0, "the foreground hook is armed")
		AssertFalse(_GestureRawTouchpad, "gestures off own no raw input")
		AssertContains(Text, "window hook: active, raw touchpad: unavailable")
		_GSU_Activate(First)
		Started := A_TickCount
		; Another event (0x0004, a menu opening) is not a window coming to the front.
		DllCall("User32\NotifyWinEvent", "UInt", 0x0004, "Ptr", Second.Hwnd, "Int", 0, "Int", 0)
		while !_GSU_Listed(First.Hwnd) && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10) ; host-bound: the window event is delivered on this thread's message queue
		AssertTrue(_GSU_Listed(First.Hwnd), "a window brought to the front is remembered")
		AssertFalse(_GSU_Listed(Second.Hwnd), "no other event counts")
		AssertFalse(InStr(Text, "SetWinEventHook failed"), "no failure is reported")
	} finally {
		_GestureReleaseWinHook()
		_AHK_DRY_RUN := Saved.Dry
		Features["gestures"]["enabled"] := Saved.Enabled
		_GestureWinOrder := Saved.Order
		First.Destroy(), Second.Destroy()
	}
}
Test("gesture setup: the start follows the windows brought to the front", _GSU_StartLive)

_GSU_StartWithGesturesOn() {
	global _AHK_DRY_RUN, _GestureWinHook, _GestureRawTouchpad, Features
	Saved := {Dry: _AHK_DRY_RUN, Enabled: Features["gestures"]["enabled"]}
	Started := 0
	try {
		_AHK_DRY_RUN := unset
		Features["gestures"]["enabled"] := true
		RawTouchpadStart.DefineProp("Call", {Call: (*) => ++Started})
		Text := _GSU_Start()
		AssertEqual(1, Started, "gestures on start the raw touchpad reader")
		AssertContains(Text, "window hook: active, raw touchpad: active")
	} finally {
		RawTouchpadStart.DeleteProp("Call")
		_GestureReleaseWinHook()
		_GestureRawTouchpad := false
		_AHK_DRY_RUN := Saved.Dry
		Features["gestures"]["enabled"] := Saved.Enabled
	}
}
Test("gesture setup: a start with gestures on follows the touchpad too", _GSU_StartWithGesturesOn)

; tests/unit/platform/system/test_notifier_notices.ahk

; ==============================================================================
; MODULE: Notifier Notices Tests
; DESCRIPTION:
; What platform/system/notifier.ahk shows and logs: the desktop balloon and its
; flags, the display's answer, each switch, pause and refusal notice, and the
; one notice per repeat window of a refused click. TrayTip, the catalogue and
; the clock are recorded in a child process
; (fixtures/platform_child_notifier.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_NTN_Shown(Level, Sound := "off") => "debug Notifier Notification shown (level {1}, sound {2}). | "
	. Level . " | " . Sound

; The product name of the port contract, the default title.
_NTN_Tray(Flag, Title := "") => "tray m | " . (Title == "" ? Identifiers.App.DISPLAY_NAME : Title) . " | " . Flag

_NTN_DesktopBalloon() {
	PlatformChildExpect("notifier.ahk", "desktop", _NTN_Tray(17), _NTN_Shown("info"), "1", _NTN_Tray(17), _NTN_Shown("info"), "1",
		_NTN_Tray(3, "T"), _NTN_Shown("error", "on"), "1", _NTN_Tray(17), _NTN_Shown("info"), "1",
		_NTN_Tray(2), _NTN_Shown("warning", "on"), "1", _NTN_Tray(17), _NTN_Shown("success"), "1",
		_NTN_Tray(17), _NTN_Shown("info"), "1", _NTN_Shown("info"), "1",
		"error Notifier Tray notification failed: {1}. | os", "0")
}
Test("notifier: the balloon carries its title and flags, CI shows none, a refusal is false", _NTN_DesktopBalloon)

_NTN_DisplayAnswersDecide() {
	Refused := "warn Notifier The notification display refused the notice (level {1}). | info"
	PlatformChildExpect("notifier.ahk", "displays", "own 17", _NTN_Shown("info"), "1", "own 17", _NTN_Shown("info"), "1",
		"own 17", Refused, "0", "own 17", Refused, "0", "sink 17", _NTN_Shown("info"), "1",
		"own 17", _NTN_Shown("info"), "1", "1 1")
}
Test("notifier: only a non-zero integer answer is shown, and a call's display beats the sink",
	_NTN_DisplayAnswersDecide)

_NTN_FeatureSwitches() {
	Lines := []
	for Vector in [["enabled", "success"], ["enabled", "success"], ["enabled", "success"],
			["disabled", "error"], ["disabled", "error"], ["disabled", "error"]]
		Lines.Push("info Menu Feature toggled from the menu: '{1}' " . Chr(0x2192) . " {2}. | Gestures | " . Vector[1],
			"send Gestures " . Vector[2] . " 1")
	Enabled := "info Menu Feature toggled from the menu: '{1}' " . Chr(0x2192) . " {2}. | Gestures | enabled"
	Lines.Push(Enabled, "send Gestures success 1", "warn Notifier {1} notification was not shown. | Feature toggle",
		Enabled, "warn Notifier {1} notification failed: {2}. | Feature toggle | gone",
		"info Menu Feature toggled from the menu: '{1}' " . Chr(0x2192) . " {2}. | Gestures | disabled",
		"tray Gestures | " . Identifiers.App.DISPLAY_NAME . " | 19", _NTN_Shown("error"))
	PlatformChildExpect("notifier.ahk", "features", Lines*)
}
Test("notifier: a feature switch is logged and told, and a failing notice is only logged", _NTN_FeatureSwitches)

_NTN_StartAtLoginSwitch() {
	Lines := []
	for Vector in [["enabled", "success"], ["enabled", "success"], ["disabled", "error"], ["disabled", "error"],
			["disabled", "error"]]
		Lines.Push("info Startup Start at login changed from the menu: {1}. | " . Vector[1],
			"send <notify.start_at_login." . Vector[1] . "> " . Vector[2] . " 1")
	Lines.Push("info Startup Start at login changed from the menu: {1}. | enabled",
		"warn Notifier Start at login notification failed: {1}. | no string")
	PlatformChildExpect("notifier.ahk", "startup", Lines*)
}
Test("notifier: the start at login change is told, a missing string is only logged", _NTN_StartAtLoginSwitch)

_NTN_QuitAndPauseNotices() {
	Refused := "warn Notifier Quit was refused; the user is notified."
	PlatformChildExpect("notifier.ahk", "notices", Refused, "send <notify.quit_refused> error 1", "send <script_control.paused> warning 1",
		"send <script_control.resumed> success 1", Refused,
		"warn Notifier {1} notification failed: {2}. | Quit refusal | gone",
		"warn Notifier {1} notification failed: {2}. | Pause | gone",
		"send <script_control.resumed> success 1", "warn Notifier {1} notification was not shown. | Resume")
}
Test("notifier: a refused quit, a pause and a resume are told at their levels", _NTN_QuitAndPauseNotices)

_NTN_PausedRefusalOncePerWindow() {
	Reload := "warn Notifier {1} was refused while paused. | Reload"
	Told := "send <notify.paused_refused> warning 1"
	PlatformChildExpect("notifier.ahk", "paused", Reload, Told, "1", Reload, "0",
		"warn Notifier {1} was refused while paused. | Update", Told, "1", Reload, Told, "1")
}
Test("notifier: a refused click is told once per action and repeat window", _NTN_PausedRefusalOncePerWindow)

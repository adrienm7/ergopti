; tests/unit/shortcuts/engine/test_auto_click_unnamed_app.ahk

; ==============================================================================
; MODULE: Auto-Click, Unnamed Foreground App (Windows)
; DESCRIPTION:
; A foreground window whose app cannot be named is judged as the empty identity,
; which no allowed list holds: a made-up name could be one the user allowed.
; ==============================================================================

#Requires AutoHotkey v2.0

_TAUA_Session() {
	World := _TACN_World()
	Session := World.Session()
	AssertEqual("", Session._State(Map("window", 11), Map())["app_id"], "a window that names no app")
	AssertEqual("", Session._State("", Map())["app_id"], "no window at all")
}
Test("auto-click: a window naming no app has the empty identity (auto-click-unnamed-session)", _TAUA_Session)

_TAUA_Policy() {
	Judged := []
	AutoClickAppAllowed.DefineProp("Call", {Call: (Self, AppId, Allowed) => (Judged.Push(AppId), false)})
	try {
		Reason := ""
		AssertFalse(AutoClickMayCapture(Map("has_window", 1, "allowed_apps", ["a.exe"]), &Reason))
		AssertEqual("app_not_allowed", Reason)
		AssertEqual(1, Judged.Length)
		AssertEqual("", Judged[1], "a state naming no app")
	} finally AutoClickAppAllowed.DeleteProp("Call")
}
Test("auto-click: a state naming no app is judged as the empty identity (auto-click-unnamed-policy)", _TAUA_Policy)

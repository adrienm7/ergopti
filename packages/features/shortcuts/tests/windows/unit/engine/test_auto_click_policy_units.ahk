; tests/unit/shortcuts/engine/test_auto_click_policy_units.ahk

; ==============================================================================
; MODULE: Auto-Click Policy (Windows), refusal by refusal
; DESCRIPTION:
; What shortcuts/engine/auto_click_policy.ahk answers for one state: each
; refusal, their order, the edges of the captured window and of the cooldown,
; and the states it cannot decide on.
;
; ROOT CAUSE ENCODED:
; This is the only gate between a match and a real click: a locked session, a
; pause, a password field, another app or a second press of the same prompt
; must each stop it on its own.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; A state everything allows, with the given fields changed; "-" removes one.
_TACP_State(Changes := 0) {
	State := Map("app_id", "Code.exe", "allowed_apps", ["code.EXE"], "has_window", 1, "locked", 0, "paused", 0,
		"secure_field", 0, "window", Map("width", 100, "height", 50),
		"match", Map("x", 10, "y", 5, "width", 20, "height", 10), "image_id", "ok", "now_ms", 10000,
		"cooldown_ms", 3000, "last_clicks", Map())
	if Changes is Map {
		for Key, Value in Changes {
			if Value is String && Value == "-"
				State.Delete(Key)
			else
				State[Key] := Value
		}
	}
	return State
}

; "true:click", "false:paused" ... of one state.
_TACP_May(Fn, Changes := 0) {
	Reason := ""
	Allowed := Fn.Call(_TACP_State(Changes), &Reason)
	return (Allowed ? "true:" : "false:") . Reason
}

_TACP_Capture(Changes := 0) {
	return _TACP_May(AutoClickMayCapture, Changes)
}

_TACP_Click(Changes := 0) {
	return _TACP_May(AutoClickMayClick, Changes)
}

_TACP_Error(Fn) {
	try Fn.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}





; ===============================
; ===============================
; ======= 2/ Allowed apps =======
; ===============================
; ===============================

_TACP_Apps() {
	AssertTrue(AutoClickAppAllowed("anything.exe", []), "an empty list allows every app")
	AssertTrue(AutoClickAppAllowed("", []))
	AssertTrue(AutoClickAppAllowed("CODE.exe", ["notepad.exe", "Code.exe"]), "case does not matter")
	AssertFalse(AutoClickAppAllowed("Code", ["Code.exe"]), "the whole name")
	AssertFalse(AutoClickAppAllowed("", [""]), "no app is allowed by an empty name")
	AssertFalse(AutoClickAppAllowed(5, ["5"]), "an identity that is not text")
	AssertFalse(AutoClickAppAllowed("5", [5]), "an entry that is not text is skipped")
	AssertTrue(AutoClickAppAllowed("a.exe", [Map(), "a.exe"]), "and does not end the search")
	AssertEqual("TypeError: The allowed apps are a list.", _TACP_Error(() => AutoClickAppAllowed("a", "a")))
}
Test("auto-click policy: an app is allowed by its whole name without case, an empty list allows all", _TACP_Apps)





; ==========================
; ==========================
; ======= 3/ Capture =======
; ==========================
; ==========================

_TACP_EachRefusal() {
	AssertEqual("true:click", _TACP_Capture())
	AssertEqual("false:screen_locked", _TACP_Capture(Map("locked", 1)))
	AssertEqual("false:paused", _TACP_Capture(Map("paused", 1)))
	AssertEqual("false:secure_field", _TACP_Capture(Map("secure_field", 1)))
	AssertEqual("false:no_foreground_window", _TACP_Capture(Map("has_window", 0)))
	AssertEqual("false:no_foreground_window", _TACP_Capture(Map("has_window", "-")), "not said is no window")
	AssertEqual("false:app_not_allowed", _TACP_Capture(Map("app_id", "other.exe")))
	AssertEqual("false:app_not_allowed", _TACP_Capture(Map("app_id", "-")))
	AssertEqual("false:app_not_allowed", _TACP_Capture(Map("app_id", 7)))
	AssertEqual("false:app_not_allowed", _TACP_Capture(Map("app_id", 7, "allowed_apps", ["mutated"])),
		"an unreadable identity matches no entry")
	AssertEqual("true:click", _TACP_Capture(Map("app_id", "-", "allowed_apps", [])))
}
Test("auto-click policy: each guard refuses the capture on its own", _TACP_EachRefusal)

_TACP_Order() {
	All := Map("locked", 1, "paused", 1, "secure_field", 1, "has_window", 0, "app_id", "x")
	AssertEqual("false:screen_locked", _TACP_Capture(All))
	All["locked"] := 0
	AssertEqual("false:paused", _TACP_Capture(All))
	All["paused"] := 0
	AssertEqual("false:secure_field", _TACP_Capture(All))
	All["secure_field"] := 0
	AssertEqual("false:no_foreground_window", _TACP_Capture(All))
}
Test("auto-click policy: the first guard in order names the refusal", _TACP_Order)

_TACP_Flags() {
	; A flag is a whole number; JSON null, text or an absent field read false.
	for Value in ["-", JSON_NULL, "1", 1.5]
		AssertEqual("true:click", _TACP_Capture(Map("locked", Value, "paused", Value, "secure_field", Value)),
			"flag " . A_Index)
	AssertEqual("false:screen_locked", _TACP_Capture(Map("locked", -1)))
	AssertEqual("TypeError: The policy needs the session state.",
		_TACP_Error(() => AutoClickMayCapture("state", &Reason)))
}
Test("auto-click policy: only a non-zero whole number sets a flag", _TACP_Flags)





; ========================
; ========================
; ======= 4/ Click =======
; ========================
; ========================

_TACP_Window() {
	AssertEqual("true:click", _TACP_Click())
	AssertEqual("false:paused", _TACP_Click(Map("paused", 1)), "the capture guards apply to the click")
	Inside := [[0, 0], [80, 40], [0, 40], [80, 0]]
	for Place in Inside
		AssertEqual("true:click", _TACP_Click(Map("match", Map("x", Place[1], "y", Place[2], "width", 20, "height", 10))),
			"a corner " . A_Index)
	for Place in [[-1, 0], [0, -1], [81, 0], [0, 41]]
		AssertEqual("false:outside_window",
			_TACP_Click(Map("match", Map("x", Place[1], "y", Place[2], "width", 20, "height", 10))), "outside " . A_Index)
}
Test("auto-click policy: a match is clicked only when it lies inside the captured window", _TACP_Window)

_TACP_Cooldown() {
	AssertEqual("false:cooldown", _TACP_Click(Map("last_clicks", Map("ok", 7001))), "2999 ms ago")
	AssertEqual("true:click", _TACP_Click(Map("last_clicks", Map("ok", 7000))), "3000 ms ago")
	AssertEqual("true:click", _TACP_Click(Map("last_clicks", Map("other", 9999))), "another image")
	AssertEqual("true:click", _TACP_Click(Map("last_clicks", "-")))
	AssertEqual("true:click", _TACP_Click(Map("last_clicks", "never")), "not a history")
}
Test("auto-click policy: one image is not clicked again inside its cooldown", _TACP_Cooldown)

_TACP_Undecidable() {
	AssertEqual("TypeError: A click decision needs the image id.",
		_TACP_Error(() => _TACP_Click(Map("image_id", 3))))
	for Changes in [Map("now_ms", "now"), Map("cooldown_ms", "long")]
		AssertEqual("TypeError: A click decision needs the time and the cooldown.",
			_TACP_Error(_TACP_Click.Bind(Changes)), "value " . A_Index)
}
Test("auto-click policy: a click without an image id, a time or a cooldown is an error", _TACP_Undecidable)

_TACP_Vocabulary() {
	Expected := "click,app_not_allowed,no_foreground_window,screen_locked,paused,secure_field,outside_window,cooldown"
	Got := ""
	for Word in AutoClickReasons()
		Got .= (A_Index = 1 ? "" : ",") . Word
	AssertEqual(Expected, Got)
}
Test("auto-click policy: the reasons are the shared closed vocabulary", _TACP_Vocabulary)

; tests/unit/shortcuts/engine/sequences/test_sequences_scoped_prefix.ahk

; ==============================================================================
; MODULE: A Longer Sequence of Another Application (Windows)
; DESCRIPTION:
; A sequence fires at its last key where the longer one that starts with it does
; not apply: only a continuation of this application is worth waiting for.
; ==============================================================================

#Requires AutoHotkey v2.0

; « k s » in code.exe, « k s t » in term.exe.
_SQSP_Engine() {
	return ShortcutSequenceEngine(Map("double_window_ms", 300, "step_wait_ms", 1500, "unknown", "pass", "bindings", [
		Map("trigger", "seq-primary_k-s", "action", "short", "scope", "only", "apps", ["code.exe"]),
		Map("trigger", "seq-primary_k-s-t", "action", "long", "scope", "only", "apps", ["term.exe"])]))
}

_SQSP_Fires() {
	Engine := _SQSP_Engine()
	AssertEqual(0, Engine.Problems().Length, "scopes apart do not conflict")
	Engine.Press("primary_k", 1000, "code.exe")
	Hints := Engine.Hints("code.exe")
	AssertEqual("short", Hints[1].Get("action", ""), "the list names the action, not a group")
	Decision := Engine.Press("s", 1100, "code.exe")
	AssertTrue(Decision.Has("fire"), "nothing longer applies here: it fires at once")
	AssertEqual("short", Decision["fire"]["action"])
	AssertFalse(Engine.Waiting())
}
Test("shortcut sequences: a longer sequence of another application delays nothing (sequences-scoped-prefix)", _SQSP_Fires)

_SQSP_Longer() {
	Engine := _SQSP_Engine()
	Engine.Press("primary_k", 1000, "term.exe")
	AssertEqual("seq-primary_k-s", Engine.Hints("term.exe")[1].Get("prefix", ""))
	AssertTrue(Engine.Press("s", 1100, "term.exe").Get("waiting", false), "here the longer one is waited for")
	AssertEqual("long", Engine.Press("t", 1200, "term.exe")["fire"]["action"])
}
Test("shortcut sequences: the longer sequence is waited for in its own application (sequences-scoped-prefix)", _SQSP_Longer)

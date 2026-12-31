; tests/unit/metrics/engine/privacy/test_private_window_titles.ahk

; ==============================================================================
; MODULE: Private Window Titles (Windows)
; DESCRIPTION:
; Replays private_window_vectors.json, the titles of private and ordinary windows by
; language and browser that macOS and Linux replay too. Windows once kept a shorter list
; of its own, and recorded what was typed in a private window in Spanish or in Russian.
; ==============================================================================

#Requires AutoHotkey v2.0

_PWT_Replay() {
	Cases := JsonParse(FileRead(A_ScriptDir . "\..\..\common\tests\corpus\metrics\private_window_vectors.json", "UTF-8"))["cases"]
	Wrong := ""
	for Case_ in Cases {
		if (MF_IsPrivateTitle(Case_["title"]) != Case_["private"])
			Wrong .= Case_["language"] . " " . Case_["browser"] . ": " . Case_["title"] . "`n"
	}
	AssertEqual("", Wrong)
}
Test("private windows: the titles of the shared cases (metrics-private-titles-2026-12-31)", _PWT_Replay)

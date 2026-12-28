; tests/unit/core/lifecycle/engine/steps/test_lifecycle_words.ahk

; ==============================================================================
; MODULE: Lifecycle Words
; DESCRIPTION:
; The exact words the lifecycle matches and the transition a refused pause
; leaves (tests/fixtures/core/lifecycle/moments).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

_LifecycleWords_Exact() {
	AssertChildReport([
		"a pause its first owner refuses", "0 finished=1 |",
		"a reload reason in another case", "0 pending=0 |",
		"an exit reason in another case", "1 exits=0 |"
	], TestReportOfChild("fixtures\core\lifecycle\moments\lifecycle_word_moments_body.ahk"))
}
Test("lifecycle: an exit reason is matched exactly and a refused pause ends its transition (lifecycle-words)", _LifecycleWords_Exact)

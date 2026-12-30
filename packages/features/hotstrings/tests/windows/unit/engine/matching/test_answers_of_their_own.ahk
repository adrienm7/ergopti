; tests/unit/hotstrings/engine/matching/test_answers_of_their_own.ahk

; ==============================================================================
; MODULE: Answers That Keep Nothing Of Another
; DESCRIPTION:
; Each hotstring that hides another names the one it hides itself, the answer to
; « what would the next key do » is written in one piece, and a preview switch
; nobody published is what the manifest says, off included.
; ==============================================================================

#Requires AutoHotkey v2.0

; The second mask hides a hotstring that loses against the first one's.
_AOO_Masks() {
	Masks := HSE_CollisionDetect([_CLR_Record("ab", "ab", "A"), _CLR_Record("b", "x", "B", Map("priority", 20)),
		_CLR_Record("cd", "cd", "C"), _CLR_Record("d", "y", "D", Map("priority", 5)),
		_CLR_Record("ef", "ef", "E"), _CLR_Record("f", "f", "F")])["masks"]
	Named := ""
	for Mask in Masks
		Named .= Mask["trigger"] . " hides " . Mask["hidden"] . " of " . Mask["hidden_label"] . "|"
	AssertExact("ab hides b of B|cd hides d of D|", Named, "each its own, and one that hides nothing is not named")
}
Test("collision rules: each mask names the hotstring it hides itself (own-answers)", _AOO_Masks)

_AOO_Decision() {
	_HTT_With(Body)
	Body() {
		Reads := []
		Own := { Trigger: "own", Length: 3, Replacement: "mine", OnlyText: true, TransientKind: "code" }
		Own.DefineProp("UserCodeGeneration", { Get: (*) => (Reads.Push(A_IsCritical ? "held" : "free"), 7) })
		Before := Critical("Off")
		try {
			Decision := _HUI_With([[UserHotstringsPreviewSpec, (*) => Own]], () => HSE_PreviewNextDecision("own", "★"))
			After := A_IsCritical
		} finally Critical(Before)
		AssertExact(7, Decision.UserCodeGeneration)
		AssertExact("held", Reads[Reads.Length], "no other thread can change the registry while the answer is written")
		AssertExact(0, After, "and the threads run again once it is")
	}
}
Test("typed events: what the next key would do is written in one piece (own-answers)", _AOO_Decision)

_AOO_Switches() {
	global HSE_PreviewSwitches
	Saved := HSE_PreviewSwitches
	Of(Default) => _HUI_With([[ManifestDefaultFor, (Path) => Default]], () => HSE_PreviewSwitchCurrent(HSE_PreviewSwitchKeys()[1]))
	try {
		HSE_PreviewSwitches := Map()
		AssertExact(0, Of(false), "off in the manifest, off before the settings are read")
		AssertExact(1, Of(true), "on in the manifest, on before the settings are read")
	} finally HSE_PreviewSwitches := Saved
}
Test("preview switches: one nobody published is the manifest's (own-answers)", _AOO_Switches)

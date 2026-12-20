; static/ergopti_plus/windows/tests/unit/shortcuts/engine/test_wrap_symbol_add_dialog.ahk

; ==============================================================================
; MODULE: Wrap-symbol add dialog regression
; DESCRIPTION:
; Two characters typed in the « add a symbol » dialog never reach the add path
; (wrap-symbol-two-chars-2026-12-20): InputBox let OK through with any text,
; and the pair was refused only afterwards. The dialog's answer is checked
; again by the same rule that keeps its OK disabled.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs the add path with scripted dialog answers; returns every add and refusal.
_WSAD_Run(Answers) {
	Seen := {adds: [], refusals: 0, queue: Answers.Clone()}
	Prompt(Text, Title, AllowEmpty) {
		AssertTrue(Seen.queue.Length > 0, "the add path asked one dialog too many")
		return {Result: "OK", Value: Seen.queue.RemoveAt(1)}
	}
	Add(Left, Right) {
		Seen.adds.Push([Left, Right])
		return false
	}
	Refuse(Message, Title) {
		Seen.refusals += 1
	}
	_WS_MenuAddCustom(Prompt, Add, Refuse)
	return Seen
}

_WSAD_TwoCharactersNeverAdd() {
	Seen := _WSAD_Run(["ab"])
	AssertEqual(0, Seen.adds.Length, "two opening characters must never reach WrapSymbols_AddCustom")
	AssertEqual(1, Seen.refusals, "the refusal is shown")
	Seen := _WSAD_Run(["(", "))"])
	AssertEqual(0, Seen.adds.Length, "two closing characters must never reach WrapSymbols_AddCustom")
	AssertEqual(1, Seen.refusals)
}
Test("WrapSymbols add dialog: two characters never reach the add path (wrap-symbol-two-chars-2026-12-20)",
	_WSAD_TwoCharactersNeverAdd)

_WSAD_OneCharacterAdds() {
	Seen := _WSAD_Run(["(", ""])
	AssertEqual(1, Seen.adds.Length, "one opening character and an empty closing one add a pair")
	AssertEqual("(", Seen.adds[1][1])
	AssertEqual("(", Seen.adds[1][2], "an empty closing symbol means symmetric")
	Emoji := Chr(0x1F44D) . Chr(0x1F3FD)
	Seen := _WSAD_Run([Emoji, "]"])
	AssertEqual(1, Seen.adds.Length, "an emoji with its skin tone is one character")
	AssertEqual(Emoji, Seen.adds[1][1])
	AssertEqual(0, Seen.refusals)
}
Test("WrapSymbols add dialog: one user-perceived character is added (wrap-symbol-two-chars-2026-12-20)",
	_WSAD_OneCharacterAdds)

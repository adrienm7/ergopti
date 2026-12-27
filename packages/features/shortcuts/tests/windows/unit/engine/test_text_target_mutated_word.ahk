; tests/unit/shortcuts/engine/test_text_target_mutated_word.ahk

; ==============================================================================
; MODULE: Text Targets — One-Word Captions
; DESCRIPTION:
; shortcuts/engine/text_target.ahk counts the words of a caption from its
; content only: any non-empty word, whatever it says, is one word and is found.
; ==============================================================================

#Requires AutoHotkey v2.0

_TTMW_Found() {
	Words := [Map("text", "Mutated", "x", 3, "y", 4, "width", 20, "height", 9, "line", 1)]
	for Caption in ["mutated", "MUTATED"] {
		Hit := TextTargetFind(Words, Map("id", "word", "variants", [Caption], "max_distance", 0))
		AssertTrue(IsObject(Hit), Caption . " is a caption like any other")
		AssertEqual("mutated", Hit["text"])
		AssertEqual(3, Hit["x"])
	}
}
Test("text target words: a one-word caption is found whatever the word", _TTMW_Found)

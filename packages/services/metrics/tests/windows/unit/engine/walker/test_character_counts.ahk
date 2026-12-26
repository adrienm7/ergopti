; tests/unit/metrics/engine/walker/test_character_counts.ahk

; ==============================================================================
; MODULE: Typed Character Count Tests
; DESCRIPTION:
; What one typed character counts as: a repeat of the one before, and a letter, a
; digit, a sign or something else, as the walker macOS and Linux share counts it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk

; The counts of one typing entry, from a batch and a context of its own.
_KCC_Count(Events) {
	KLW.ctx := Map()
	KLW_ResetBatch()
	KLW_WalkTypingEntry(Map("app", "editor.exe", "timestamp", "2026-03-04 09:37:12.345", "events", Events))
	return KLW.batch
}

_KCC_Repeats(Home) {
	Delay := KLWConst.AUTO_REPEAT_MAX_DELAY_MS
	for Case_ in [["a", "a", 1], ["a", "A", 0], ["é", "É", 0], ["A", "A", 1], ["a", "b", 0]] {
		for , Row in _KCC_Count([[Case_[1], Delay], [Case_[2], Delay]])["ergo"]
			AssertEqual(Case_[3], Row["auto_repeat_count"], Case_[1] . " then " . Case_[2])
	}
}
Test("Character counts: a letter and its capital are not one held key (character-counts)",
	JournalHome_Run.Bind(_KCC_Repeats))

_KCC_Classes(Home) {
	Classes := Map("letter", ["a", "É", "я", "α", "א"], "punct", ["[", "]", "(", "!", "+"], "digit", ["7"],
		"space", [" ", Chr(0xA0)], "other", ["€", "漢"])
	for Class_, Characters in Classes {
		for Character in Characters {
			for , Row in _KCC_Count([[Character, 100]])["chars_class"]
				for Name in ["letter", "digit", "punct", "space", "other"]
					AssertEqual(Name = Class_ ? 1 : 0, Row[Name], "<" . Character . "> as " . Name)
		}
	}
}
Test("Character counts: every alphabet's letter is a letter, and a bracket a sign (character-counts)",
	JournalHome_Run.Bind(_KCC_Classes))

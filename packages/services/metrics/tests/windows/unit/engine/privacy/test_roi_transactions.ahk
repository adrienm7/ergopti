; tests/unit/metrics/engine/privacy/test_roi_transactions.ahk

; ==============================================================================
; MODULE: Word Count Transactions and Hotstring Family Tests
; DESCRIPTION:
; Which counted words survive a prune at each boundary, that a count and a
; publication give the caller its Critical back, and that a hotstring group the
; user named is only ever stored as the user's own.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Transactions =======
; ===============================
; ===============================

; Runs Body with Critical on, then off: it must come back as it was each time.
_KLRT_KeepsCritical(Body) {
	Previous := Critical("On")
	try {
		for Mode in ["On", "Off"] {
			Critical(Mode)
			Before := A_IsCritical
			Body.Call()
			AssertEqual(Before, A_IsCritical, "Critical " . Mode)
		}
	} finally Critical(Previous)
}

_KLRT_Increment() {
	State := {word_counts: Map(), word_counts_generation: 5}, Count := 0
	AssertEqual(1, KL_Roi_IncrementWordCount(State, "hello", &Count))
	AssertEqual("1 1 6", Count . " " . State.word_counts["hello"] . " " . State.word_counts_generation)
	AssertEqual(1, KL_Roi_IncrementWordCount(State, "hello", &Count))
	AssertEqual("2 2 7", Count . " " . State.word_counts["hello"] . " " . State.word_counts_generation)
	AssertEqual(2, KL_Roi_IncrementWordCount(State, "world", &Count), "the answer is how many words are tracked")
	AssertEqual("1 2", Count . " " . State.word_counts["hello"])
	_KLRT_KeepsCritical(() => KL_Roi_IncrementWordCount(State, "hello", &Count))
	AssertEqual(4, Count)
}
Test("Word counts: each word is counted once and every change is numbered (roi-count)", _KLRT_Increment)

_KLRT_Snapshot() {
	State := {word_counts: Map("hello", 3), word_counts_generation: 5}, Generation := 0
	Snapshot := KL_Roi_SnapshotWordCounts(State, &Generation)
	AssertEqual("5 3", Generation . " " . Snapshot["hello"])
	State.word_counts["hello"] := 4
	AssertEqual(3, Snapshot["hello"], "a word typed meanwhile does not change it")
	_KLRT_KeepsCritical(() => KL_Roi_SnapshotWordCounts(State, &Generation))
	for Expected in [0, 5]
		_KLRT_KeepsCritical(KL_Roi_TryPublishPrunedCounts.Bind(State, Expected, Map()))
	AssertEqual("0 6", State.word_counts.Count . " " . State.word_counts_generation, "one of the four was current")
}
Test("Word counts: a snapshot is a copy with its number (roi-count)", _KLRT_Snapshot)





; ============================
; ============================
; ======= 2/ Survivors =======
; ============================
; ============================

; The survivors of a prune in their order, then the visits it took.
_KLRT_Survivors(Source, Target) {
	Text := "", Operations := "stale"
	for Key, Frequency in KL_Roi_SelectWordCountSurvivors(Source, Target, &Operations)
		Text .= Key . Frequency . " "
	return Text . "/" . Operations
}

_KLRT_Select() {
	Source := Map("a", 9, "b", 10, "c", 1, "d", 10, "e", 2)
	for Row in [[-1, "/0"], [0, "/0"], [1, "d10 /11"], [2, "b10 d10 /12"], [3, "a9 b10 d10 /13"], [4, "a9 b10 d10 e2 /10"],
		[5, "a9 b10 d10 e2 /10"]]
		AssertEqual(Row[2], _KLRT_Survivors(Source, Row[1]), "target " . Row[1])
	AssertEqual("/6", _KLRT_Survivors(Map("a", 1, "b", 1, "c", 1), 2), "a word typed once is noise")
	AssertEqual("/0", _KLRT_Survivors(Map(), 2))
	AssertEqual("b3 c3 /7", _KLRT_Survivors(Map("a", 3, "b", 3, "c", 3), 2), "the last ones of a tie stay")
	AssertEqual(5, Source.Count, "the counts it reads are not changed")
}
Test("Word counts: the most typed words survive, to the exact target (roi-survivors)", _KLRT_Select)





; ===================================
; ===================================
; ======= 3/ Hotstring family =======
; ===================================
; ===================================

_KLRT_Family() {
	for Row in [["", "unknown"], [12, "unknown"], [Map(), "unknown"], ["EXT:Demo", "extensions"], ["Ext.demo", "extensions"],
		["ext:", "extensions"], ["ext", "personal"], ["my.ext:demo", "personal"], ["_Magic_Key_", "magickey"], ["My patients", "personal"]]
		AssertEqual(Row[2], KL_HotstringFamily(Row[1]), "group " . A_Index)
}
Test("Hotstring family: a name the user chose is never stored (hotstring-family)", _KLRT_Family)

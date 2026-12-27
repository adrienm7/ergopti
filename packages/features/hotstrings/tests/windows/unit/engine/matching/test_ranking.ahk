; tests/unit/hotstrings/engine/matching/test_ranking.ahk

; ==============================================================================
; MODULE: Which Hotstring Wins
; DESCRIPTION:
; Two hotstrings end at the caret: the longer trigger wins, then the higher
; priority, then the earlier group, then the first one registered.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Ranking =======
; ==========================
; ==========================

; A hotstring as Length, Priority, group and rank; "" leaves the property out.
_RNK_Spec(Length, Priority := "", Group := "", Seq := "") {
	Spec := { Length: Length }
	for Name, Value in Map("Priority", Priority, "GroupOrder", Group, "Seq", Seq)
		if Value !== ""
			Spec.%Name% := Value
	return Spec
}

_RNK_SameKind() {
	AssertTrue(_HSE_Beats(_RNK_Spec(1), ""), "anything beats nothing")
	for Row in [
		[[3, 1, 9, 9], [2, 90, 1, 1], "the longer one, whatever its priority"],
		[[3, 20, 9, 9], [3, 10, 1, 1], "the higher priority"],
		[[3, 10, 1, 9], [3, 10, 2, 1], "the earlier group"],
		[[3, 10, 2, 1], [3, 10, 2, 2], "the first registered"],
		[[3, 10, "", 1], [3, 10, "", 2], "the first registered, no group known"],
		[[3, 10, 0, 1], [3, 10, "", 2], "no group is the group 0"],
		[[3, 10, "", 1], [3, 10, 0, 2], "no group is the group 0, the other way"],
		[[3, 10, 2, ""], [3, 10, 2, 1], "no rank is the rank 0"],
		[[3, HSE_PRIORITY_COMMON + 1], [3], "no priority is the common one"],
		[[3], [3, HSE_PRIORITY_COMMON - 1], "no priority is the common one, the other way"]
	] {
		First := _RNK_Spec(Row[1]*), Second := _RNK_Spec(Row[2]*)
		AssertTrue(_HSE_Beats(First, Second) == true, Row[3])
		AssertTrue(_HSE_Beats(Second, First) == false, "not the reverse: " . Row[3])
	}
	for Row in [[3, 10, 2, 5], [3, 10, 2, ""], [3]]
		AssertFalse(_HSE_Beats(_RNK_Spec(Row*), _RNK_Spec(Row*)), "an equal one does not replace the first")
}
Test("hotstring ranking: length, priority, group, then order (hotstring-ranking)", _RNK_SameKind)

; An immediate hotstring already matched; another waits for the end character.
_RNK_AgainstImmediate() {
	AssertTrue(_HSE_EndCharBeats(_RNK_Spec(1), "", false), "anything beats nothing")
	Best := _RNK_Spec(3, 10, 5, 5)
	for Row in [
		[[4, 1, 9, 9], true, "a longer trigger wins"], [[2, 90, 1, 1], false, "a shorter one never does"],
		[[3, 11, 9, 9], true, "as long, a higher priority wins"], [[3, 9, 1, 1], false, "a lower one does not"],
		[[3, 10, 1, 1], false, "the immediate one keeps a full tie"]
	]
		AssertTrue(_HSE_EndCharBeats(_RNK_Spec(Row[1]*), Best, false) == Row[2], Row[3])
	AssertTrue(_HSE_EndCharBeats(_RNK_Spec(3, 10, 1, 1), Best, true), "between two that wait, the group decides")
}
Test("hotstring ranking: an immediate hotstring keeps a tie (hotstring-ranking)", _RNK_AgainstImmediate)

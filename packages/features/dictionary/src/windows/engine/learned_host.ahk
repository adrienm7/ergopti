; dictionary/engine/learned_host.ahk

; ==============================================================================
; MODULE: Learned Words, What AutoHotkey Provides
; DESCRIPTION:
; What learned.ahk, learned_share.ahk and written.ahk, generated from the Lua of the same names in
; _shared/dictionary/engine/, take from the language. Each function answers as the one of the same name in
; _shared/dictionary/engine/learned_host.lua: a list counts from 1, and Letters
; is the charset Dictionary_LoadCharset reads.
;
; FEATURES & RATIONALE:
; 1. The letters come from charset.txt, not from StrLower: the three systems
;    answer the same, whatever the language of Windows.
; 2. Sorting builds one text and gives it to Sort: calling a function for each
;    comparison would hold the keyboard for a noticeable time on thousands of
;    words.
; ==============================================================================

#Requires AutoHotkey v2.0

; Above every count and day, and of as many digits once one is taken away: the
; largest count sorts first.
global LEARNED_HOST_ABOVE := 19999999999





; =============================
; =============================
; ======= 1/ Texts ============
; =============================
; =============================

_LearnedHost_Length(Text) {
	return StrLen(Text)
}

_LearnedHost_First(Text, Count) {
	return SubStr(Text, 1, Count)
}

_LearnedHost_Rest(Text, Count) {
	return SubStr(Text, Count + 1)
}

_LearnedHost_Lower(Letters, Text) {
	Out := ""
	loop parse Text
		Out .= Letters.ToLower.Get(A_LoopField, A_LoopField)
	return Out
}

_LearnedHost_Upper(Letters, Text) {
	Out := ""
	loop parse Text
		Out .= Letters.ToUpper.Get(A_LoopField, A_LoopField)
	return Out
}

_LearnedHost_Fold(Letters, Text) {
	Out := ""
	loop parse Text {
		Char := A_LoopField == "'" ? "’" : A_LoopField
		Out .= Letters.Folds.Get(Letters.ToLower.Get(Char, Char), Char)
	}
	return Out
}

_LearnedHost_Starts(Text, Start) {
	return SubStr(Text, 1, StrLen(Start)) == Start
}

_LearnedHost_Find(Text, Piece) {
	return InStr(Text, Piece, true)
}

_LearnedHost_HasAny(Text, Chars) {
	loop parse Chars {
		if InStr(Text, A_LoopField, true)
			return true
	}
	return false
}

_LearnedHost_TrimEnd(Text, Chars) {
	return RTrim(Text, Chars)
}

_LearnedHost_PlainText(Text) {
	return RegExReplace(StrReplace(LTrim(Text, Chr(0xFEFF)), "`r"),
		"[\x00-\x08\x0B-\x1F\x7F\x{A0}\x{2000}-\x{200F}\x{2028}\x{2029}\x{202F}]", " ")
}

_LearnedHost_Split(Text, Separator) {
	; StrSplit answers no part at all for an empty text.
	return Text == "" ? [""] : StrSplit(Text, Separator)
}

_LearnedHost_Join(Parts, Separator) {
	Out := ""
	for Index, Part in Parts
		Out .= (Index == 1 ? "" : Separator) . Part
	return Out
}

_LearnedHost_ToText(Number) {
	return String(Number)
}

_LearnedHost_Divide(Number, By) {
	return Number // By
}

_LearnedHost_ToNumber(Text) {
	return RegExMatch(Text, "^[0-9]{1,9}$") ? Integer(Text) : -1
}





; =============================
; =============================
; ======= 2/ Lists ============
; =============================
; =============================

_LearnedHost_Item(List, At) {
	return List[At]
}

_LearnedHost_Add(List, Item) {
	List.Push(Item)
}

_LearnedHost_AddNew(List, Text) {
	for Known in List {
		if Known == Text
			return
	}
	List.Push(Text)
}

_LearnedHost_Insert(List, At, Item) {
	List.InsertAt(At, Item)
}

_LearnedHost_RemoveAt(List, At) {
	List.RemoveAt(At)
}

_LearnedHost_Values(Entries) {
	Out := []
	for , Value in Entries
		Out.Push(Value)
	return Out
}

; The most typed first, then the latest, then by code point.
_LearnedHost_Sort(Entries) {
	Lines := ""
	for Index, Entry in Entries
		Lines .= (LEARNED_HOST_ABOVE - Entry.Times) . (LEARNED_HOST_ABOVE - Entry.Day) . Entry.Word . "`t"
			. Entry.Before . "`t" . Index . "`n"
	Sorted := []
	loop parse Sort(RTrim(Lines, "`n"), "C"), "`n"
		Sorted.Push(Entries[Integer(SubStr(A_LoopField, InStr(A_LoopField, "`t", , -1) + 1))])
	for Index, Entry in Sorted
		Entries[Index] := Entry
}

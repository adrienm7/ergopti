; ai/engine/api/parser_overlap.ahk

; ==============================================================================
; MODULE: Words A Reply Repeats (AHK)
; DESCRIPTION:
; An untagged reply often starts by repeating the end of the typed text. This
; finds what it repeats, so only the new words are typed. Mirrors the shared
; parser_overlap.lua.
; Words are compared whatever blanks and punctuation surround them: French
; typography puts no-break spaces where the person typed plain ones, so the same
; « Bonjour » is one run of characters in the reply and three in the text.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Runs Of Characters =======
; =====================================
; =====================================

; Characters that tell no word from another, for a class of a pattern.
_LLM_Overlap_Marks() => "[:punct:][:cntrl:]«»"

; Every blank, no-break ones included, for a class of a pattern.
_LLM_Overlap_Blanks() => "\s" . Chr(0x00A0) . Chr(0x202F)

/**
 * Cuts a text at its blanks, no-break ones included.
 * @param {String} Text
 * @returns {Array} Maps { word, head, tail, last }: the lowercase word without its
 *     marks, the marks before and after it, and the position of its last character.
 *     A run of marks alone has no word and is all head.
 */
_LLM_Overlap_Runs(Text) {
	Marks := _LLM_Overlap_Marks()
	Runs := []
	Position := 1
	while RegExMatch(Text, "[^" . _LLM_Overlap_Blanks() . "]+", &Found, Position) {
		RegExMatch(Found[0], "^([" . Marks . "]*)(.*?)([" . Marks . "]*)$", &Parts)
		Runs.Push(Map("word", StrLower(RegExReplace(Parts[2], "[" . Marks . "]", "")),
			"head", Parts[1], "tail", Parts[3], "last", Found.Pos + Found.Len - 1))
		Position := Found.Pos + Found.Len
	}
	return Runs
}

; Indexes of the runs that hold a word.
_LLM_Overlap_Words(Runs) {
	Indexes := []
	for Index, Piece in Runs
		if Piece["word"] != ""
			Indexes.Push(Index)
	return Indexes
}

/**
 * Tells which marks end a text after its last word.
 * @param {Array} Runs
 * @param {Integer} Last Index of the last run holding a word, 0 without any.
 * @returns {String}
 */
_LLM_Overlap_ClosingMarks(Runs, Last) {
	Marks := Last > 0 ? Runs[Last]["tail"] : ""
	loop Runs.Length - Last
		Marks .= Runs[Last + A_Index]["head"]
	return Marks
}





; =========================================
; =========================================
; ======= 2/ What The Reply Repeats =======
; =========================================
; =========================================

/**
 * Finds the last run a reply repeats, its closing marks included.
 * @param {Array} Typed Runs of the text.
 * @param {Integer} Last Index of the last typed word.
 * @param {Array} Reply Runs of the reply.
 * @param {Integer} Index Run of the reply that repeats that word.
 * @returns {Integer} 0 when the text went on with marks the reply does not repeat.
 */
_LLM_Overlap_RepeatedEnd(Typed, Last, Reply, Index) {
	Missing := _LLM_Overlap_ClosingMarks(Typed, Last)
	Own := Reply[Index]["tail"]
	if SubStr(Missing, 1, StrLen(Own)) == Own
		Missing := SubStr(Missing, StrLen(Own) + 1)
	Seen := ""
	At := Index
	while !(Seen == Missing) && At < Reply.Length && Reply[At + 1]["word"] == "" {
		At += 1
		Seen .= Reply[At]["head"]
	}
	if Seen == Missing
		return At
	; « chat ! » then « chat noir »: the reply starts a sentence of its own
	return Last < Typed.Length ? 0 : Index
}

/**
 * @param {Array} Typed Runs of the text.
 * @param {Array} Reply Runs of the reply.
 * @param {Integer} Limit Words of the text a reply may repeat.
 * @returns {Integer} Index of the last repeated run of the reply, 0 without any.
 */
_LLM_Overlap_RepeatedWords(Typed, Reply, Limit) {
	TypedWords := _LLM_Overlap_Words(Typed)
	ReplyWords := _LLM_Overlap_Words(Reply)
	Count := Min(TypedWords.Length, ReplyWords.Length, Limit)
	while Count > 0 {
		Same := true
		loop Count {
			Mine := Typed[TypedWords[TypedWords.Length - Count + A_Index]]["word"]
			if !(Mine == Reply[ReplyWords[A_Index]]["word"]) {
				Same := false
				break
			}
		}
		if Same
			return _LLM_Overlap_RepeatedEnd(Typed, TypedWords[TypedWords.Length], Reply, ReplyWords[Count])
		Count -= 1
	}
	return 0
}

; Whether the text ends on a guillemet the reply opens again.
_LLM_Overlap_RepeatsOpening(Typed, Reply) {
	Words := _LLM_Overlap_Words(Typed)
	Marks := _LLM_Overlap_ClosingMarks(Typed, Words.Length ? Words[Words.Length] : 0)
	return Reply.Length > 0 && Reply[1]["head"] == "«" && SubStr(Marks, -1) == "«"
}

/**
 * Removes from a reply what the end of the text already holds.
 * @param {String} Text Typed text.
 * @param {String} Reply Untagged reply, without blanks at its ends.
 * @param {Integer} Limit Words of the text a reply may repeat.
 * @returns {String} What is new. It starts with a no-break space only when French
 *     typography wants one after what was typed.
 */
LLM_Parser_StripRepeated(Text, Reply, Limit) {
	Typed := _LLM_Overlap_Runs(Text)
	Answered := _LLM_Overlap_Runs(Reply)
	if Last := _LLM_Overlap_RepeatedWords(Typed, Answered, Limit)
		From := Answered[Last]["last"] + 1
	else if _LLM_Overlap_RepeatsOpening(Typed, Answered)
		From := InStr(Reply, "«", true) + 1
	else
		return Reply
	Rest := RegExReplace(SubStr(Reply, From), "\s+", " ")
	if SubStr(Rest, 1, 1) == " " || RegExMatch(Text, "[" . _LLM_Overlap_Blanks() . "]$")
		Rest := RegExReplace(Rest, "^[" . _LLM_Overlap_Blanks() . "]+", "")
	return Rest
}

; hotstrings/engine/expander/sentence_language.ahk

; ==============================================================================
; MODULE: Language Of The Sentence Being Typed
; DESCRIPTION:
; An entry kept out because an English word fires it (« Je tape aussi en
; anglais », language_conflicts.ahk) fires again where the words already typed
; rule English out: « même » in a French sentence. The Windows twin of
; _shared/hotstrings/engine/matcher/sentence_language.lua, which states the rule;
; both replay _shared/tests/corpus/hotstrings/language_conflicts_vectors.json.
;
; FEATURES & RATIONALE:
; 1. Asked only of a Spec that matched and that a typed language keeps out: an
;    ordinary key never reaches this module.
; 2. Languages are the bits of LanguageConflicts_Bit, as in Spec.ConflictMask.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\_generated\function_words_data.ahk

/**
 * The words that say which language a sentence is in, and the rule's counts.
 * @returns {Object} {Owners: Map(word, mask), Masks: Array, Context, Evidence}
 */
_SentenceLanguage_Table() {
	static Table := 0
	if IsObject(Table)
		return Table
	Data := FunctionWordsData()
	Owners := Map(), Masks := []
	for Language, Words in Data["languages"] {
		Bit := LanguageConflicts_Bit(Language)
		if !Bit
			throw Error("function_words.json names a language the typed languages lack: " . Language)
		Masks.Push(Bit)
		loop parse Words, " "
			Owners[A_LoopField] := Owners.Get(A_LoopField, 0) | Bit
	}
	Table := {Owners: Owners, Masks: Masks, Context: Data["context_words"], Evidence: Data["evidence_words"]}
	return Table
}

/**
 * The whole words of the sentence before the trigger, the last ones.
 * @param {String} Before The text before the trigger.
 * @param {Integer} Count The most words returned.
 * @returns {Array} The words as typed, in order.
 */
_SentenceLanguage_Context(Before, Count) {
	; More characters than Count long words take.
	static TailUnits := 400, Letters := "[A-Za-z\x{C0}-\x{D6}\x{D8}-\x{F6}\x{F8}-\x{7FF}]+"
	Tail := SubStr(Before, -TailUnits)
	; The first word of a clipped text may lack its start.
	if StrLen(Before) > TailUnits
		Tail := RegExReplace(Tail, "^" . Letters)
	; A quotation opens a sentence of its own, whose language may differ.
	Sentence := RegExReplace(Tail, 's)^.*[.!?…:;()«»“”"\r\n\t]')
	; Letters left over belong to the word the trigger ends.
	Sentence := RegExReplace(Sentence, Letters . "$")
	Words := [], Position := 1
	while Position := RegExMatch(Sentence, Letters, &Match, Position) {
		Words.Push(Match[0])
		Position += Match.Len
	}
	while Words.Length > Count
		Words.RemoveAt(1)
	return Words
}

/**
 * Whether the sentence is in a language where no word fires the entry.
 * @param {String} Before The text before the trigger.
 * @param {Integer} ConflictMask The languages with a word that fires it.
 * @returns {Boolean}
 */
SentenceLanguage_Releases(Before, ConflictMask) {
	Table := _SentenceLanguage_Table()
	Words := _SentenceLanguage_Context(Before, Table.Context)
	Evidence := Map(), RuledOut := 0, Seen := Map(), Beside := 0
	for Index, Typed in Words {
		Word := StrLower(Typed)
		Owners := Table.Owners.Get(Word, 0)
		if Owners & ConflictMask {
			RuledOut |= ~Owners
			continue
		}
		; A word in capitals speaks for no language: « UN » is no French article.
		if !Owners || (StrLen(Typed) > 1 && Typed == StrUpper(Typed))
			continue
		; One word is enough right before the trigger (« le meme »).
		if Index == Words.Length
			Beside := Owners
		if Seen.Has(Word)
			continue
		Seen[Word] := true
		for Bit in Table.Masks
			if Owners & Bit
				Evidence[Bit] := Evidence.Get(Bit, 0) + 1
	}
	for Bit, Count in Evidence
		if !(RuledOut & Bit) && (Count >= Table.Evidence || Beside & Bit)
			return true
	return false
}

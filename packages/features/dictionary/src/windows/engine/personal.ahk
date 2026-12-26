; dictionary/engine/personal.ahk

; ==============================================================================
; MODULE: The User's Own Words In Completions
; DESCRIPTION:
; Weighs the words the user types often, gathered by Learned_Gather from the
; statistics while they are on, against those of the dictionary. The Windows
; port of the « personal » functions of _shared/dictionary/engine/init.lua, held
; to the same vectors.
; ==============================================================================

#Requires AutoHotkey v2.0

/**
 * What Learned decides with here, from [personal].
 * @param {Object} Engine Dictionary_New's result.
 * @returns {Object}
 */
DictionaryPersonal_Limits(Engine) {
	C := Engine.Constants["personal"]
	return { Times: C["min_times"], Shortest: Engine.Constants["completion"]["min_prefix_length"],
		Longest: C["longest"], MostWords: C["most_words"], MostPairs: 0, MostAddresses: 0 }
}

/**
 * How often a word is expected: the times the user typed it, plus those it would
 * come up in [personal] prior_words words of everyone.
 * @param {Object} Engine Dictionary_New's result.
 * @param {Integer|String} Z Its zipf10, or "" for a word that is not frequent.
 * @param {Integer} Times
 * @returns {Number}
 */
DictionaryPersonal_Expected(Engine, Z, Times) {
	return Times + (Z == "" ? 0 : Engine.Constants["personal"]["prior_words"] * 10 ** (Z / 10 - 9))
}

; The times the user typed exactly this word.
_DictionaryPersonal_Times(Memory, Word) {
	return Memory.Words.Has(Word) ? Memory.Words[Word].Times : 0
}

; Whether a word the user types is one to offer: written in letters, and no likely
; mistake, since the statistics count what the keys wrote.
_DictionaryPersonal_IsOffered(Engine, Word, Active) {
	Read := _Dictionary_Read(Engine, Word, &Reason)
	if !IsObject(Read)
		return false
	if _Dictionary_Exists(Engine, Read, Active.Guards)
		return true
	Correction := Dictionary_Correct(Engine, Word, Active, &Reason)
	return !IsObject(Correction) && Reason != "ambiguous" && Reason != "unfinished"
}

/**
 * The word of the user's own that is expected most, when it is expected more than
 * what the dictionary offers.
 * @param {Object} Engine Dictionary_New's result.
 * @param {String} Typed The letters typed so far.
 * @param {String} Key Their folded form.
 * @param {Object} Memory Learned memory.
 * @param {Object} Active Dictionary_ActiveLanguages's result.
 * @param {String} Best The word of the dictionary, or "".
 * @param {Integer|String} BestZ Its zipf10, or "".
 * @param {VarRef} Most How often the answer is expected.
 * @returns {String} The word, or "".
 */
DictionaryPersonal_Best(Engine, Typed, Key, Memory, Active, Best, BestZ, &Most) {
	C := Engine.Constants["personal"]
	Limits := DictionaryPersonal_Limits(Engine)
	Chosen := "", Most := 0
	if Best != "" {
		Times := _DictionaryPersonal_Times(Memory, Best)
		Most := DictionaryPersonal_Expected(Engine, BestZ, Times >= Limits.Times ? Times : 0)
	}
	MinLength := StrLen(Key) + Engine.Constants["completion"]["min_extra_letters"]
	for Entry in Learned_Counted(Memory, Limits, Engine.Charset, Typed, C["candidates"]) {
		Lower := _LearnedHost_Lower(Engine.Charset, Entry.Word)
		Score := DictionaryPersonal_Expected(Engine, _Dictionary_Frequency(Engine, Lower, Active.Candidates), Entry.Times)
		if Score > Most && StrLen(Entry.Fold) >= MinLength && _DictionaryPersonal_IsOffered(Engine, Entry.Word, Active)
			Chosen := Entry.Word, Most := Score
	}
	return Chosen
}

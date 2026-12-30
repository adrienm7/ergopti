; dictionary/engine/learned_words.ahk

; ==============================================================================
; MODULE: Learned Words, Owned By The Windows Driver
; DESCRIPTION:
; What Windows holds of the words the user types often (learned.ahk): the dictionary
; layer teaches it each word left as typed, asks it for the end of a word and leaves the
; user's own words alone; its page lists, adds and forgets them. The twin of
; _shared/dictionary/engine/learned_owner.lua, over the same vectors
; (_shared/tests/corpus/dictionary/learned_typing_vectors.json).
;
; FEATURES & RATIONALE:
; 1. What a person types is never written in clear: the file is sealed by the data
;    protection of the user's account (DPAPI), as the key of the metrics vault is.
; 2. A file that cannot be read is kept as it is and the words of the session last until
;    the driver stops, unless the user forgets them all.
; 3. Written once the user stops typing: sealing thousands of words takes longer than a
;    key may wait.
; 4. A word is never logged. The caller asks nothing in a password field, a private
;    window or an application left out.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\learned_host.ahk
#Include %A_LineFile%\..\learned.ahk
#Include %A_LineFile%\..\learned_share.ahk
#Include %A_LineFile%\..\written.ahk

; What ends a sentence, so that the next word takes a capital of its own.
global LEARNED_WORDS_SENTENCE_ENDS := ".!?…`n`r"

; The owner once LearnedWords_Init ran, 0 before.
global _LearnedWords := 0

; What the user chose: how many times a word is typed before it is offered, 0 for constants.toml's, and the words never
; offered, in lower case.
global _LearnedWordsChosen := { Times: 0, Hidden: Map() }

; Told what the user forgets: the word, "" for every one. 0 for nobody.
global _LearnedWordsForgotten := 0





; ===================================
; ===================================
; ======= 1/ Lifecycle ==============
; ===================================
; ===================================

/**
 * Reads the words kept. Called once, from the timer the boot arms after ready.
 * @param {Object} Ports { Letters (Dictionary_LoadCharset), Limits (constants.toml
 *   [learned]), Day() → Integer, Read(&Status) → String, Write(Text) → Boolean,
 *   Remove() → Boolean, Later(Callback, DelayMs) }
 */
LearnedWords_Init(Ports) {
	global _LearnedWords, _LearnedWordsChosen
	if IsObject(_LearnedWords)
		throw Error("The learned words are already initialized.")
	Table := Ports.Limits
	Limits := { Times: _LearnedWordsChosen.Times ? _LearnedWordsChosen.Times : Table["times"],
		Shortest: Table["shortest"], Longest: Table["longest"], MostWords: Table["most_words"], MostPairs: Table["most_pairs"], MostAddresses: Table["most_addresses"] }
	LoggerStart("Dictionary", "Learned words loading…")
	Text := Ports.Read.Call(&Status)
	Memory := Status == "ok" ? Learned_Load(Ports.Letters, Text) : 0
	Owner := { Ports: Ports, Letters: Ports.Letters, Limits: Limits, SaveAfterMs: Table["save_after_ms"],
		Memory: IsObject(Memory) ? Memory : Learned_Create(), SessionOnly: false, Unreadable: false, Unsaved: false }
	_LearnedWords := Owner
	if IsObject(Memory) || Status == "absent" {
		LoggerSuccess("Dictionary", "Learned words loaded ({1}).", Learned_Known(Owner.Memory, Limits).Length)
		return
	}
	Owner.Unreadable := true
	LoggerError("Dictionary", "The learned words kept could not be read ({1}): the file stays, nothing is written over it.",
		Status == "ok" ? "damaged" : Status)
}

/**
 * Applies the choices of the user, before LearnedWords_Init too.
 * @param {Integer} Times How many times a word is typed before it is offered.
 * @param {Map} Hidden The words never offered though the user typed them, in lower case.
 */
LearnedWords_Choose(Times, Hidden) {
	global _LearnedWords, _LearnedWordsChosen
	_LearnedWordsChosen := { Times: Times, Hidden: Hidden }
	if IsObject(_LearnedWords)
		_LearnedWords.Limits.Times := Times
}

/**
 * Names the one listener of what the user forgets.
 * @param {Func} OnForgotten (Word) → told the word, "" for every one.
 */
LearnedWords_Follow(OnForgotten) {
	global _LearnedWordsForgotten
	if !HasMethod(OnForgotten, "Call")
		throw TypeError("The learned words need their listener.")
	_LearnedWordsForgotten := OnForgotten
}

; Tells the listener, if there is one.
_LearnedWords_Tell(Word) {
	global _LearnedWordsForgotten
	if IsObject(_LearnedWordsForgotten)
		_LearnedWordsForgotten.Call(Word)
}

/** Whether LearnedWords_Init ran. */
LearnedWords_IsReady() {
	global _LearnedWords
	return IsObject(_LearnedWords)
}

/** What becomes of the words, as the page tells it: "kept", "session_only" or "unreadable". */
LearnedWords_State() {
	global _LearnedWords
	return _LearnedWords.Unreadable ? "unreadable" : _LearnedWords.SessionOnly ? "session_only" : "kept"
}

/** What a word may be: constants.toml [learned]. */
LearnedWords_Limits() {
	global _LearnedWords
	return _LearnedWords.Ports.Limits
}

/** Writes the words now, when some are not written. */
LearnedWords_Save() {
	global _LearnedWords
	Owner := _LearnedWords
	if !IsObject(Owner) || !Owner.Unsaved || Owner.Unreadable
		return
	Owner.Unsaved := false
	Learned_Trim(Owner.Memory, Owner.Limits)
	if Owner.Ports.Write.Call(Learned_Save(Owner.Memory)) {
		Owner.SessionOnly := false
		return
	}
	if !Owner.SessionOnly
		LoggerWarn("Dictionary", "The learned words are not written: they last until the driver stops.")
	Owner.SessionOnly := true
}

; Writes the words once nothing changed for a moment: arming the same callback again
; starts the wait again.
_LearnedWords_SaveLater() {
	global _LearnedWords
	_LearnedWords.Unsaved := true
	_LearnedWords.Ports.Later.Call(LearnedWords_Save, _LearnedWords.SaveAfterMs)
}





; ===================================
; ===================================
; ======= 2/ Words ==================
; ===================================
; ===================================

/**
 * The word before the one typed, and whether that one starts a sentence.
 * @param {String} Text What comes before the word.
 * @param {VarRef} StartsSentence
 * @returns {String} "" when no word is tied to it.
 */
LearnedWords_ContextOf(Text, &StartsSentence) {
	global _LearnedWords
	Kept := RTrim(Text, " ")
	StartsSentence := Kept == "" || InStr(LEARNED_WORDS_SENTENCE_ENDS, SubStr(Kept, -1), true)
	; Only a space joins two words: « (word » and « word, word » are no pair.
	if StartsSentence || StrLen(Text) - StrLen(Kept) != 1
		return ""
	At := StrLen(Kept)
	while At > 0 && _LearnedWords.Letters.ToLower.Has(SubStr(Kept, At, 1))
		At -= 1
	return SubStr(Kept, At + 1)
}

/**
 * A word was left as typed: at an end of word, where learning is allowed.
 * @param {String} Text What comes before the word.
 * @param {String} Word
 */
LearnedWords_Learn(Text, Word) {
	global _LearnedWords
	if !IsObject(_LearnedWords)
		return
	Before := LearnedWords_ContextOf(Text, &StartsSentence)
	Learned_Learn(_LearnedWords.Memory, _LearnedWords.Limits, _LearnedWords.Letters, Before, Word, StartsSentence,
		_LearnedWords.Ports.Day.Call())
	_LearnedWords_SaveLater()
}

/**
 * Keeps a word the user chose: a correction taken back, or a word added on the page.
 * @param {String} Word
 * @returns {Boolean} False for what cannot be a word.
 */
LearnedWords_Keep(Word) {
	global _LearnedWords
	if !IsObject(_LearnedWords)
		return false
	Learned_Keep(_LearnedWords.Memory, _LearnedWords.Limits, _LearnedWords.Letters, Word, _LearnedWords.Ports.Day.Call())
	; The user's own choice of the word: it may be proposed again.
	LearnedShare_Allow(_LearnedWords.Memory, _LearnedWords.Letters, Word)
	if !LearnedWords_Owns(Word)
		return false
	_LearnedWords_SaveLater()
	return true
}

/**
 * Forgets one word.
 * @param {String} Word
 */
LearnedWords_Forget(Word) {
	global _LearnedWords
	Learned_Forget(_LearnedWords.Memory, _LearnedWords.Letters, Word)
	_LearnedWords.Unsaved := true
	LearnedWords_Save()
	_LearnedWords_Tell(Word)
}

/**
 * Forgets every word and deletes their file, one that could not be read too.
 * @returns {Boolean} False when the file could not be deleted: nothing is forgotten then.
 */
LearnedWords_ForgetAll() {
	global _LearnedWords
	if !IsObject(_LearnedWords)
		return false
	if !_LearnedWords.Ports.Remove.Call() {
		LoggerError("Dictionary", "The file of the learned words could not be deleted: nothing is forgotten.")
		return false
	}
	_LearnedWords.Memory := Learned_Create(), _LearnedWords.Unsaved := false, _LearnedWords.SessionOnly := _LearnedWords.Unreadable := false
	LoggerInfo("Dictionary", "Every learned word was forgotten.")
	_LearnedWords_Tell("")
	return true
}

/** Whether a word is the user's own: it is never corrected. */
LearnedWords_Owns(Word) {
	global _LearnedWords
	return IsObject(_LearnedWords) && Learned_Owns(_LearnedWords.Memory, _LearnedWords.Limits, _LearnedWords.Letters, Word)
}

/**
 * The learned word that finishes the one being typed.
 * @param {String} Typed
 * @param {Map} Constants constants.toml: its [completion] and [ledger].
 * @returns {Object|String} { Output, Suffix, Category, Section } as Dictionary_Complete, or "".
 */
LearnedWords_Ending(Typed, Constants) {
	global _LearnedWords
	if !IsObject(_LearnedWords)
		return ""
	Best := _LearnedWords_FirstShown(Learned_Starting, Typed), Rules := Constants["completion"]
	if Best == "" || StrLen(Typed) < Rules["min_prefix_length"] || StrLen(Best) < StrLen(Typed) + Rules["min_extra_letters"]
		return ""
	return { Output: Best, Suffix: SubStr(Best, 1, StrLen(Typed)) == Typed ? SubStr(Best, StrLen(Typed) + 1) : "",
		Category: Constants["ledger"]["category"], Section: Constants["ledger"]["completion_section"] }
}

/**
 * The word typed most often after the one a text ends with, one space aside.
 * @param {String} Text What is before the cursor.
 * @param {Map} Constants constants.toml: its [ledger].
 * @returns {Object|String} As LearnedWords_Ending.
 */
LearnedWords_Next(Text, Constants) {
	global _LearnedWords
	if !IsObject(_LearnedWords)
		return ""
	Before := LearnedWords_ContextOf(Text, &StartsSentence)
	Best := Before == "" ? "" : _LearnedWords_FirstShown(Learned_Following, Before)
	return Best == "" ? "" : { Output: Best, Suffix: Best, Category: Constants["ledger"]["category"],
		Section: Constants["ledger"]["completion_section"] }
}

; The first word a list of learned.ahk gives for a text that may be shown, "" for none.
_LearnedWords_FirstShown(ListFn, Text) {
	global _LearnedWords, _LearnedWordsChosen
	Most := _LearnedWordsChosen.Hidden.Count || _LearnedWords.Memory.Never.Count ? _LearnedWords.Limits.MostWords : 1
	for Word in ListFn.Call(_LearnedWords.Memory, _LearnedWords.Limits, _LearnedWords.Letters, Text, Most)
		if !_LearnedWordsChosen.Hidden.Has(StrLower(Word)) && LearnedWords_Proposes(Word)
			return Word
	return ""
}

/** Every word learned, the most typed first: objects { Word, Times }. */
LearnedWords_List() {
	global _LearnedWords
	return IsObject(_LearnedWords) ? LearnedShare_Known(_LearnedWords.Memory, _LearnedWords.Limits, _LearnedWords.Letters) : []
}

/** Whether a text may be proposed: no word of it is one the user never wants. */
LearnedWords_Proposes(Text) {
	global _LearnedWords
	return !IsObject(_LearnedWords) || LearnedShare_Proposes(_LearnedWords.Memory, _LearnedWords.Letters, Text)
}

/** The words never to propose, in small letters: objects { Word }. */
LearnedWords_Never() {
	global _LearnedWords
	return IsObject(_LearnedWords) ? LearnedShare_Never(_LearnedWords.Memory) : []
}

/**
 * Never proposes a word again, one never typed too.
 * @param {String} Word
 * @returns {Boolean} False for what cannot be a word.
 */
LearnedWords_Ban(Word) {
	global _LearnedWords
	if !LearnedShare_Ban(_LearnedWords.Memory, _LearnedWords.Limits, _LearnedWords.Letters, Word)
		return false
	_LearnedWords.Unsaved := true
	LearnedWords_Save()
	return true
}

/**
 * Lets a word be proposed again.
 * @param {String} Word
 */
LearnedWords_Allow(Word) {
	global _LearnedWords
	LearnedShare_Allow(_LearnedWords.Memory, _LearnedWords.Letters, Word)
	_LearnedWords.Unsaved := true
	LearnedWords_Save()
}

/** The file that carries the words to another keyboard. */
LearnedWords_Text() {
	global _LearnedWords
	return IsObject(_LearnedWords) ? LearnedShare_Text(_LearnedWords.Memory, _LearnedWords.Letters) : ""
}

/**
 * Merges the file of another keyboard into the words, and writes them.
 * @param {String} Text The file, decoded.
 * @returns {Object} { Refusal: why nothing of it was read, "" when it was, then learned_share.lua's Brought and the
 *   lines refused }.
 */
LearnedWords_Bring(Text) {
	global _LearnedWords
	Owner := _LearnedWords
	File_ := LearnedShare_Read(Owner.Limits, Owner.Letters, Text, Owner.Ports.Limits["usual_times"])
	Brought := LearnedShare_Merge(Owner.Memory, Owner.Limits, Owner.Letters, File_, Owner.Ports.Day.Call())
	LoggerInfo("Dictionary", "Words brought by a file: {1} added, {2} raised, {3} never proposed, {4} known, {5} refused, {6} without room{7}.",
		Brought.Added, Brought.Raised, Brought.Never, Brought.Known, File_.Refused, Brought.Full,
		File_.Refusal == "" ? "" : " (" . File_.Refusal . ")")
	if Brought.Added + Brought.Raised + Brought.Never > 0 {
		Owner.Unsaved := true
		LearnedWords_Save()
	}
	return { Refusal: File_.Refusal, Added: Brought.Added, Raised: Brought.Raised, Never: Brought.Never,
		Known: Brought.Known, Refused: File_.Refused, Full: Brought.Full }
}




; ===================================
; ===================================
; ======= 3/ This computer ==========
; ===================================
; ===================================

/**
 * Whether the window in front may teach: read for sure, and no private one. The secure
 * fields and the applications left out are the layer's own gates.
 * @returns {Boolean}
 */
LearnedWords_WindowTeaches() {
	; The metrics may be off, and their cache with them: it is brought up to date here.
	MF_RefreshFocus()
	Front := MF_GetFocusSnapshot()
	if !Front.valid
		return false
	for , Pattern in MF_PRIVATE_TITLE_PATTERNS {
		if RegExMatch(Front.title, Pattern)
			return false
	}
	return true
}

/** Forgets every state (tests). */
LearnedWords_Shutdown() {
	global _LearnedWords, _LearnedWordsForgotten, _LearnedWordsChosen
	_LearnedWords := 0, _LearnedWordsForgotten := 0, _LearnedWordsChosen := { Times: 0, Hidden: Map() }
}

/**
 * The words of this computer: a sealed file in the app's local folder.
 * @param {Map} Table constants.toml [learned].
 * @param {Object} Letters Dictionary_LoadCharset's.
 * @param {String} Folder The folder the file is in.
 * @returns {Object} LearnedWords_Init's ports.
 */
LearnedWords_Ports(Table, Letters, Folder) {
	Path := RTrim(Folder, "\/") . "\" . Table["file"]
	; Sealed for this purpose alone: DPAPI refuses the file to any other.
	Purpose := Table["file"]
	return { Letters: Letters, Limits: Table,
		Day: () => DateDiff(A_Now, "19700101", "Days"),
		Read: (&Status) => _LearnedWords_ReadFile(Path, Purpose, &Status),
		Write: (Text) => _LearnedWords_WriteFile(Path, Purpose, Text),
		Remove: () => _LearnedWords_RemoveFile(Path),
		Later: TimerArmOneShotMs }
}

_LearnedWords_ReadFile(Path, Purpose, &Status) {
	Kept := FSReadWithStatus(Path)
	Status := Kept["status"]
	if Status != FS_STATUS_OK
		return ""
	Plain := CryptoDpapiUnprotect(CryptoBase64Decode(Trim(Kept["content"], " `t`r`n")), Purpose)
	if !(Plain is Buffer) {
		; Data protection opens it for this account of this computer alone.
		Status := "sealed"
		return ""
	}
	return StrGet(Plain, Plain.Size, "UTF-8")
}

_LearnedWords_WriteFile(Path, Purpose, Text) {
	static Sequence := 0
	Bytes := Buffer(StrPut(Text, "UTF-8") - 1)
	StrPut(Text, Bytes, Bytes.Size, "UTF-8")
	Blob := CryptoDpapiProtect(Bytes, Purpose)
	if !(Blob is Buffer)
		return false
	Sequence += 1
	if FSWriteReplaceOwned(Path, CryptoBase64Encode(Blob), "." . A_ScriptHwnd . "-" . Sequence . ".tmp", &Detail)
		return true
	LoggerWarn("Dictionary", "The file of the learned words could not be written ({1}).", Detail)
	return false
}

_LearnedWords_RemoveFile(Path) {
	try {
		FSDeleteStrict(Path)
		return true
	} catch as Err {
		LoggerWarn("Dictionary", "The file of the learned words could not be deleted ({1}).", Err.Message)
		return false
	}
}

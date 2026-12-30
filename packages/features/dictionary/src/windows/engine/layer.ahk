; dictionary/engine/layer.ahk

; ==============================================================================
; MODULE: Dictionary Layer
; DESCRIPTION:
; The runtime of the offline dictionary layer ({ergoptia.docs}/design/dictionary-autocorrect.md)
; on Windows: which dictionaries are loaded and when, and the two questions the
; hotstring engine asks it, the correction of a finished word and the
; completion of the word being typed. The decisions themselves belong to the
; word engine the computers share with the phones (dictionary/engine/words.ahk)
; once the words of every language written are loaded, and until then to the
; engine port (dictionary/engine/dictionary.ahk), as on macOS and Linux.
;
; FEATURES & RATIONALE:
; 1. Ownership: DictionaryLayer_Init creates the one layer and refuses a second;
;    the boot arms it from a one-shot timer after « ready », never on the boot
;    path. DictionaryLayer_Sync loads the dictionaries the settings need (one
;    language per timer turn, so the main thread is held for one file at a
;    time), reloads them when the languages change and releases them when both
;    switches are off.
; 2. Lowest priority: the watcher asks for a correction only when no hotstring,
;    no fallback and no visible hotstring preview answered the end character,
;    and for a completion only when the preview has no row to show. A correction
;    is a transient hotstring Spec of the autocorrection kind, so it takes the
;    hotstring's burst, Backspace undo and typing ledger unchanged.
; 3. Never in a secure field or application, an application of
;    excluded_apps.json or of hotstrings.dictionary.disabled_apps, a word whose
;    start the buffer did not see, nor over a private expansion.
; 4. The completion is shown in the hotstring preview bubble and accepted with
;    Tab (keyboard/engine/keys/tab.ahk). The AI prediction tooltip cannot carry it:
;    its records, its navigation owner and its acceptance belong to the AI
;    bridge, which is not running while the AI is off.
; 5. The word engine answers on a later turn, never on the key: a correction is
;    typed only while the text it was asked about is still what the screen reads
;    (nothing typed since, the same field), and a completion only for the letters
;    it was asked for. A word it leaves is learned, and a correction taken back
;    makes the word typed a word.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\dictionary.ahk
#Include %A_LineFile%\..\learned_words.ahk
#Include %A_LineFile%\..\learned_words_window.ahk
#Include %A_LineFile%\..\words.ahk
#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk

; The layer once DictionaryLayer_Init ran, 0 before.
global _DictionaryLayer := 0

; End characters that join two parts of one word (« jusqu'à », « don't »): the
; text before them is not a finished word, so it is never corrected there.
global DICTIONARY_WORD_JOINERS := Chr(0x27) . Chr(0x2019)

; Enter and Tab submit a line or move the focus before the watcher sees them:
; editing the text behind them could change what was already sent.
global DICTIONARY_HELD_END_KEYS := "`r`n`t"

; What typography while typing may have put before the end character while the
; word engine answered: a no-break space, thin or not.
global DICTIONARY_TYPOGRAPHY_SPACES := Chr(0xA0) . Chr(0x202F)

; What DictionaryLayer_CompletionItems answers while the word engine is asked.
; An object of its own, which no word can be.
global DICTIONARY_ANSWER_AWAITED := {}






; ====================================
; ====================================
; ======= 1/ Lifecycle ===============
; ====================================
; ====================================

/**
 * Creates the layer. Called once, from the timer the boot arms after ready.
 * @param {String} DataDir The _shared/dictionary/data folder; the bundled one when omitted.
 */
DictionaryLayer_Init(DataDir := "") {
	global _DictionaryLayer, _SharedDir
	if IsObject(_DictionaryLayer)
		throw Error("The dictionary layer is already initialised.")
	if DataDir == ""
		DataDir := _SharedDir . "\dictionary\data"
	Layer := {
		DataDir: DataDir,
		Available: Dictionary_AvailableLanguages(DataDir),
		Excluded: Dictionary_ExcludedAppMatcher(DataDir, "windows"),
		Constants: ParseTomlFile(DataDir . "\constants.toml"),
		Engine: 0, Loaded: [], Job: 0, Generation: 0, Words: 0, Suggested: 0,
		Autocorrect: false, Completion: false, Learn: false, Selected: [], DisabledApps: Map(),
		Offer: 0, TabClaimed: false, TabKeyDownSeen: false,
		SecureFieldFn: SFD_IsSecureField, AppFn: _DictionaryLayer_ForegroundApp,
		SurfaceFn: TooltipSurfaceTokenIsCurrent, SameFieldFn: _PrefixEnsureInputContext,
		TeachesFn: LearnedWords_WindowTeaches
	}
	_DictionaryLayer := Layer
	LoggerInfo("Dictionary", "Dictionary layer initialised: {1} language(s) available ({2}).",
		Layer.Available.Length, _DictionaryLayer_Join(Layer.Available))
}

/**
 * The boot's entry, from a one-shot timer armed after « Driver fully
 * initialised — ready »: creates the layer, then loads what the settings ask.
 */
DictionaryLayer_BootStart() {
	try {
		DictionaryLayer_Init()
		_DictionaryLayer_StartLearned()
		Layer := _DictionaryLayer_Require()
		DictionaryLayer_UseWords(WordsOwner_ForDriver(Layer.DataDir, Layer.Constants["words.files"]))
		; What the user forgets, the word engine forgets too.
		LearnedWords_Follow((Word) => Layer.Words.Forget(Word))
		DictionaryLayer_Sync()
	} catch as Err
		LoggerError("Dictionary", "The dictionary layer could not start: {1}.", Err.Message)
}

; Reads the words kept. A failure stays here: the dictionary corrects without them.
_DictionaryLayer_StartLearned() {
	global _DictionaryLayer
	try
		LearnedWords_Init(LearnedWords_Ports(_DictionaryLayer.Constants["learned"],
			Dictionary_LoadCharset(_DictionaryLayer.DataDir . "\charset.txt"), AppFoldersRoot()))
	catch as Err
		LoggerError("Dictionary", "The learned words could not start: {1}.", Err.Message)
}

/**
 * Releases the layer and forgets it (driver shutdown, test isolation).
 */
DictionaryLayer_Shutdown() {
	global _DictionaryLayer
	if !IsObject(_DictionaryLayer)
		return
	_DictionaryLayer.Generation += 1
	if IsObject(_DictionaryLayer.Words)
		_DictionaryLayer.Words.Release()
	_DictionaryLayer := 0
	LoggerInfo("Dictionary", "Dictionary layer shut down.")
}

/**
 * Gives the layer the word engine shared with the phones. Once per layer.
 * @param {WordsOwner} Words Its owner on this computer.
 */
DictionaryLayer_UseWords(Words) {
	Layer := _DictionaryLayer_Require()
	if IsObject(Layer.Words)
		throw Error("The dictionary layer already has its word engine.")
	Layer.Words := Words
}

/**
 * The languages that do not answer yet, for want of their words (menu rows).
 * @returns {Object} { Coming, Missing }, empty lists while the layer is off.
 */
DictionaryLayer_WordsWaiting() {
	global _DictionaryLayer
	if !IsObject(_DictionaryLayer) || !IsObject(_DictionaryLayer.Words)
		return { Coming: [], Missing: [] }
	return _DictionaryLayer.Words.Waiting()
}

/**
 * Replaces the probes the gates read (tests).
 * @param {Func} SecureFieldFn () → Boolean, the focused field is secure.
 * @param {Func} AppFn () → String, the executable in front ("" when unknown).
 * @param {Func} SurfaceFn (Token) → Boolean, the bubble is still on screen.
 * @param {Func} SameFieldFn () → Boolean, the focused field is the one the watcher reads.
 * @param {Func} TeachesFn () → Boolean, a word typed in the window in front may be learned.
 */
DictionaryLayer_ConfigureProbes(SecureFieldFn, AppFn, SurfaceFn := TooltipSurfaceTokenIsCurrent,
		SameFieldFn := _PrefixEnsureInputContext, TeachesFn := LearnedWords_WindowTeaches) {
	Layer := _DictionaryLayer_Require()
	Layer.SecureFieldFn := SecureFieldFn
	Layer.AppFn := AppFn
	Layer.SurfaceFn := SurfaceFn
	Layer.SameFieldFn := SameFieldFn
	Layer.TeachesFn := TeachesFn
}

/**
 * Applies the settings: loads, reloads or releases the dictionaries.
 * Called once the layer starts and after every change of its settings or of
 * the typed languages.
 */
DictionaryLayer_Sync() {
	Layer := _DictionaryLayer_Require()
	Layer.Autocorrect := _DictionaryLayer_Switch(ConfigKey.HOTSTRINGS_DICTIONARY_AUTOCORRECT)
	Layer.Completion := _DictionaryLayer_Switch(ConfigKey.HOTSTRINGS_DICTIONARY_COMPLETION)
	Layer.Learn := _DictionaryLayer_Switch(ConfigKey.HOTSTRINGS_DICTIONARY_LEARN)
	Layer.Selected := _DictionaryLayer_List(ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES)
	Layer.DisabledApps := Map()
	for App in _DictionaryLayer_List(ConfigKey.HOTSTRINGS_DICTIONARY_DISABLED_APPS)
		Layer.DisabledApps[StrLower(App)] := true
	LoggerDebug("Dictionary", "Settings: autocorrect={1} completion={2} learn={3} languages={4} disabled_apps={5}.",
		Layer.Autocorrect, Layer.Completion, Layer.Learn, _DictionaryLayer_Join(Layer.Selected), Layer.DisabledApps.Count)
	Layer.Offer := 0, Layer.Suggested := 0
	if !Layer.Autocorrect && !Layer.Completion {
		if IsObject(Layer.Words)
			Layer.Words.Release()
		if IsObject(Layer.Engine) || IsObject(Layer.Job) {
			Layer.Generation += 1
			Layer.Engine := 0, Layer.Loaded := [], Layer.Job := 0
			LoggerInfo("Dictionary", "Dictionaries released: autocorrection and completion are off.")
		}
		return
	}
	if IsObject(Layer.Words)
		Layer.Words.Follow(Layer.Selected, _DictionaryLayer_TypedLists())
	Needed := _DictionaryLayer_NeededLanguages(Layer)
	Wanted := _DictionaryLayer_Join(Needed)
	if IsObject(Layer.Job) && _DictionaryLayer_Join(Layer.Job.Languages) == Wanted
		return
	if IsObject(Layer.Engine) && _DictionaryLayer_Join(Layer.Loaded) == Wanted {
		; A load still queued for other languages would replace this engine.
		if IsObject(Layer.Job) {
			Layer.Generation += 1
			Layer.Job := 0
		}
		return
	}
	Layer.Generation += 1
	Layer.Job := { Languages: Needed, Next: 1, Engine: 0, Started: PerfClockTicks() }
	LoggerStart("Dictionary", "Loading the dictionaries: {1}.", Wanted == "" ? "none" : Wanted)
	TimerArmOneShotMs(_DictionaryLayer_LoadStep.Bind(Layer, Layer.Generation), 1)
}

; One load turn: the shared files first, then one language per turn.
_DictionaryLayer_LoadStep(Layer, Generation) {
	if Layer.Generation != Generation || !IsObject(Layer.Job)
		return
	Job := Layer.Job
	try {
		if !IsObject(Job.Engine) {
			Job.Engine := Dictionary_New(Layer.DataDir, [], Layer.Constants)
		} else {
			Dictionary_AddLanguage(Job.Engine, Job.Languages[Job.Next])
			Job.Next += 1
		}
	} catch as Err {
		Layer.Job := 0
		LoggerError("Dictionary", "Loading the dictionaries failed: {1}.", Err.Message)
		return
	}
	if Job.Next <= Job.Languages.Length {
		TimerArmOneShotMs(_DictionaryLayer_LoadStep.Bind(Layer, Generation), 1)
		return
	}
	Layer.Engine := Job.Engine
	Layer.Loaded := Job.Languages
	Layer.Job := 0
	LoggerSuccess("Dictionary", "Dictionaries loaded ({1}) in {2} ms.",
		Job.Languages.Length ? _DictionaryLayer_Join(Job.Languages) : "none",
		Round((PerfClockTicks() - Job.Started) * 1000 / PerfClockFrequency()))
}

/**
 * Publishes an already built engine (tests, which load the files once).
 * @param {Object} Engine Dictionary_New's result.
 */
DictionaryLayer_UseEngine(Engine) {
	Layer := _DictionaryLayer_Require()
	Layer.Generation += 1
	Layer.Job := 0
	Layer.Engine := Engine
	Loaded := []
	for Language in Engine.Dicts
		Loaded.Push(Language)
	Layer.Loaded := Loaded
}

; Every language that can be a guard or a candidate: the selected ones and every
; typed language, global or per application, that has a dictionary.
_DictionaryLayer_NeededLanguages(Layer) {
	Wanted := Map()
	for List in [Layer.Selected, _DictionaryLayer_TypedLists()*]
		for Language in List
			Wanted[Language] := true
	Out := []
	for Language in Layer.Available
		if Wanted.Has(Language)
			Out.Push(Language)
	return Out
}

; The languages typed: the global list, then the one of each application.
_DictionaryLayer_TypedLists() {
	Settings := LanguageConflicts_Settings()
	Out := [Settings["languages"]]
	for _, List in Settings["apps"]
		Out.Push(List)
	return Out
}

; Whether the word engine shared with the phones answers.
_DictionaryLayer_WordsReady(Layer) {
	return IsObject(Layer.Words) && Layer.Words.IsReady()
}

_DictionaryLayer_Require() {
	global _DictionaryLayer
	if !IsObject(_DictionaryLayer)
		throw Error("The dictionary layer is not initialised.")
	return _DictionaryLayer
}

; A switch of the layer as the user set it (the Hotstrings gate is checked by
; the watcher, which never asks the layer while it is off).
_DictionaryLayer_Switch(Path) {
	return ReadFeatureStateV2(Path).Get("enabled", false) ? true : false
}

; A list setting; another shape is outdated configuration, read as its default.
_DictionaryLayer_List(Path) {
	global Features
	Loc := IsSet(Features) ? FeatureDesiredLocateV2(Features, Path) : false
	if !(Loc is Map) || !Loc["v2_node"].Has(Loc["key"])
		throw Error("The setting " . Path . " is not in the feature tree.")
	Value := Loc["v2_node"][Loc["key"]]
	Valid := Value is Array
	if Valid
		for Item in Value
			if !(Item is String) || Item == ""
				Valid := false
	if Valid
		return Value
	LoggerWarn("Dictionary", "{1} is not a list of names — read as its default.", Path)
	return ManifestDefaultFor(Path)
}

_DictionaryLayer_Join(List) {
	Out := ""
	for Index, Value in List
		Out .= (Index > 1 ? ", " : "") . Value
	return Out
}





; ====================================
; ====================================
; ======= 2/ Gates ===================
; ====================================
; ====================================

; The executable in front, "" when the output host is unknown.
_DictionaryLayer_ForegroundApp() {
	Host := OutputHostResolve(false)
	return Host["Valid"] ? Host["Exe"] : ""
}

; The trailing word of a buffer (its last run of word characters),
; and whether the buffer saw where it starts.
_DictionaryLayer_TrailingWord(Buffer, &StartKnown) {
	global HSE_StartIsWordBoundary
	StartKnown := false
	Boundaries := _HSE_WordBoundarySet()
	Position := StrLen(Buffer)
	while Position > 0 {
		Start := _TextCodepointStart(Buffer, Position)
		Ch := SubStr(Buffer, Start, Position - Start + 1)
		if _HSE_CharOpensWord(Ch, Boundaries) {
			StartKnown := true
			break
		}
		Position := Start - 1
	}
	if Position == 0
		StartKnown := HSE_StartIsWordBoundary ? true : false
	return SubStr(Buffer, Position + 1)
}

; Whether the layer may answer in the window in front, and which one it is.
_DictionaryLayer_AdmitApp(Layer, &App) {
	App := StrLower(Layer.AppFn.Call())
	return App != "" && !Layer.Excluded.Call(App) && !Layer.DisabledApps.Has(App) && !Layer.SecureFieldFn.Call()
}

; The languages in force for the window in front, or "" when the layer cannot
; answer there. The dictionaries a guard needs and the layer has not loaded yet
; (a typed language just added) are requested, and nothing is answered meanwhile.
_DictionaryLayer_Admit(Layer, &App) {
	if !IsObject(Layer.Engine) || !_DictionaryLayer_AdmitApp(Layer, &App)
		return ""
	Typed := LanguageConflicts_LanguagesFor(LanguageConflicts_Settings(), "windows", App)["languages"]
	Active := Dictionary_ActiveLanguages(Layer.Selected, Typed, Layer.Available)
	for List in [Active.Candidates, Active.Guards] {
		for Language in List {
			if !Layer.Engine.Dicts.Has(Language) {
				if !IsObject(Layer.Job)
					TimerArmOneShotMs(DictionaryLayer_Sync, 1)
				return ""
			}
		}
	}
	return Active
}





; ====================================
; ====================================
; ======= 3/ Correction ==============
; ====================================
; ====================================

; The correction of a word, or "" and why it stays: the user's own words always do.
_DictionaryLayer_CorrectionOf(Layer, Word, Active, &Reason) {
	Reason := !Layer.Autocorrect ? "off"
		: StrLen(Word) < Layer.Constants["correction"]["min_word_length"] ? "too_short"
		: LearnedWords_Owns(Word) ? "learned" : ""
	if Reason != ""
		return ""
	Started := HotPath_Now()
	Result := Dictionary_Correct(Layer.Engine, Word, Active, &Reason)
	HotPath_LogIfSlow("Dictionary.Correct", Started, "letters=" . StrLen(Word))
	return Result
}

; Whether the words typed are learned: while a feature of the layer that uses them is on, as on the phone.
_DictionaryLayer_Learns(Layer) {
	return Layer.Learn && (Layer.Autocorrect || Layer.Completion)
}

/** Whether the words typed are learned now: its switch is on, and the correction or the completion. */
DictionaryLayer_IsLearning() {
	global _DictionaryLayer
	return IsObject(_DictionaryLayer) && _DictionaryLayer_Learns(_DictionaryLayer)
}

; A word left as typed, in an ordinary window, is learned: by the word engine for its choices until the driver stops,
; unless it is one of the user's own already, and by the learned words, which are kept on this computer.
_DictionaryLayer_Left(Layer, Before, Word) {
	if !_DictionaryLayer_Learns(Layer)
		return
	if _DictionaryLayer_WordsReady(Layer) && !LearnedWords_Owns(Word)
		Layer.Words.Learn(Before)
	LearnedWords_Learn(SubStr(Before, 1, StrLen(Before) - StrLen(Word)), Word)
}

; A correction taken back: the word typed is one of the user's own from now on, kept unless its window may not teach.
_DictionaryLayer_TakenBack(Layer, Word, Teaches) {
	if IsObject(Layer.Words)
		Layer.Words.Keep(Word)
	if Teaches
		LearnedWords_Keep(Word)
}

/**
 * The correction of the word an end character just finished, as a transient
 * hotstring Spec for HSE_DispatchMatch, or "". Asked by the watcher only when
 * nothing else answered this character. The word engine is only asked here: its
 * correction is typed later (_DictionaryLayer_Corrected), and a word it leaves is
 * learned, while completion alone is on too, as on the phone.
 * @param {String} Char The end character just fed to the engine.
 * @returns {Object|String}
 */
DictionaryLayer_CorrectionSpec(Char) {
	global _DictionaryLayer, HSE_Buffer, HSE_WORD_TERMINATORS, HSE_PrivateAncestry, _PrefixVisibleFireDecisions
	Layer := _DictionaryLayer
	if !IsObject(Layer) || !(Layer.Autocorrect || _DictionaryLayer_Learns(Layer)) || A_IsSuspended || QuietTyping_IsOn()
		return ""
	if Char == "" || !InStr(HSE_WORD_TERMINATORS, Char, true)
			|| InStr(DICTIONARY_WORD_JOINERS, Char, true) || InStr(DICTIONARY_HELD_END_KEYS, Char, true)
		return ""
	; A hotstring preview on screen is the user's next action: the layer stays out.
	if HSE_PrivateAncestry != "" || (IsObject(_PrefixVisibleFireDecisions) && _PrefixVisibleFireDecisions.Length)
		return ""
	if SubStr(HSE_Buffer, -StrLen(Char)) !== Char
		return ""
	Before := SubStr(HSE_Buffer, 1, StrLen(HSE_Buffer) - StrLen(Char))
	Word := _DictionaryLayer_TrailingWord(Before, &StartKnown)
	if !StartKnown || Word == ""
		return ""
	if _DictionaryLayer_WordsReady(Layer) {
		if _DictionaryLayer_AdmitApp(Layer, &App)
			_DictionaryLayer_AskWord(Layer, Before, Word, Char)
		return ""
	}
	Active := _DictionaryLayer_Admit(Layer, &App)
	if !IsObject(Active)
		return ""
	Teaches := Layer.TeachesFn.Call()
	Result := _DictionaryLayer_CorrectionOf(Layer, Word, Active, &Reason)
	if !IsObject(Result) {
		if LoggerIsDebugEnabled()
			LoggerDebug("Dictionary", "No correction for a {1}-letter word: {2}.", StrLen(Word), Reason)
		if Teaches
			_DictionaryLayer_Left(Layer, Before, Word)
		return ""
	}
	LoggerDebug("Dictionary", "Correction ({1}, {2}) of a {3}-letter word.", Result.Kind, Result.Language, StrLen(Word))
	return _DictionaryLayer_SpecOf(Layer, Word, Result.Output, Result.Section, Teaches)
}

; The transient Spec that types a correction in place of what was typed, and what taking it back means. The category
; and section come from constants.toml [ledger].
_DictionaryLayer_SpecOf(Layer, Typed, Output, Section, Teaches) {
	return {
		Trigger: Typed,
		Length: StrLen(Typed),
		Star: false,
		InWord: false,
		CaseSensitive: true,
		TransientKind: "dictionary",
		Replacement: Output,
		OnlyText: true,
		FinalResult: false,
		IsPrivate: false,
		Category: Layer.Constants["ledger"]["category"],
		Section: Section,
		OnUndone: () => _DictionaryLayer_TakenBack(Layer, Typed, Teaches)
	}
}

; Asks the word engine to correct the word an end character just finished; one that needs no correction is learned.
_DictionaryLayer_AskWord(Layer, Before, Word, Char) {
	global _PrefixInputContextGeneration
	Teaches := Layer.TeachesFn.Call()
	Left := Teaches ? _DictionaryLayer_Left.Bind(Layer, Before, Word) : (*) => 0
	; The user's own words are never corrected.
	if !Layer.Autocorrect || LearnedWords_Owns(Word)
		return Left.Call()
	Asked := { Before: Before, Char: Char, Teaches: Teaches, InputGeneration: _PrefixInputContextGeneration }
	Layer.Words.Correct(Before, Layer.Constants["words"]["strength"], _DictionaryLayer_Corrected.Bind(Layer, Asked), Left)
}

/**
 * Types the correction the word engine answered, unless the text changed since it was asked. Keys typed since were
 * read before this turn: a timer runs once the messages of the keyboard hook are served.
 * @param {Object} Layer The layer that asked.
 * @param {Object} Asked { Before, Char, Teaches, InputGeneration }.
 * @param {Object} Made { Text, Erase, Kind }.
 */
_DictionaryLayer_Corrected(Layer, Asked, Made) {
	PreviousCritical := Critical("On")
	try {
		Refusal := _DictionaryLayer_AnswerRefusal(Layer, Asked, &Ending)
		if Refusal != "" {
			LoggerDebug("Dictionary", "Correction ({1}) not typed: {2}.", Made.Kind, Refusal)
			return
		}
		Typed := _DictionaryLayer_LastCharacters(Asked.Before, Made.Erase)
		Spec := _DictionaryLayer_SpecOf(Layer, Typed, Made.Text, Layer.Constants["ledger"]["correction_section"],
			Asked.Teaches)
		LoggerDebug("Dictionary", "Correction ({1}, words in context) of {2} character(s).", Made.Kind, Made.Erase)
		_PrefixFireLater(Spec, Ending)
	} finally Critical(PreviousCritical)
}

; Why the text is no longer the one a correction was asked about, "" when it is: Ending is then what follows it.
_DictionaryLayer_AnswerRefusal(Layer, Asked, &Ending) {
	global _DictionaryLayer, HSE_Buffer, _PrefixInputContextGeneration
	Ending := ""
	if _DictionaryLayer != Layer || !Layer.Autocorrect || A_IsSuspended || !IsCategoryGated("Hotstrings")
		return "the layer is off"
	if HSE_TerminalTransactionPending()
		return "another text is being typed"
	if !Layer.SameFieldFn.Call() || _PrefixInputContextGeneration != Asked.InputGeneration
		return "the field changed"
	Length := StrLen(Asked.Before)
	Ending := SubStr(HSE_Buffer, Length + 1)
	if SubStr(HSE_Buffer, 1, Length) !== Asked.Before || LTrim(Ending, DICTIONARY_TYPOGRAPHY_SPACES) !== Asked.Char
		return "something was typed since"
	return ""
}

; The last characters of a text, a surrogate pair counted once.
_DictionaryLayer_LastCharacters(Text, Count) {
	Start := StrLen(Text) + 1
	loop Count
		Start := _TextCodepointStart(Text, Start - 1)
	return SubStr(Text, Start)
}





; ====================================
; ====================================
; ======= 4/ Completion ==============
; ====================================
; ====================================

/**
 * The preview row offering the completion of the word being typed, or "".
 * Asked by the watcher's render when the hotstring preview has no row.
 * @param {String} PrefixSnapshot The watcher's word, as the render read it.
 * @param {Integer} ContentGeneration The watcher's content generation it read.
 * @param {Integer} InputGeneration The input-context generation it read.
 * @param {Func} OnAnswer () → asks for the rows again once the word engine answered.
 * @returns {Array|String} The rows for TooltipShow, "" for none, or DICTIONARY_ANSWER_AWAITED.
 */
DictionaryLayer_CompletionItems(PrefixSnapshot, ContentGeneration, InputGeneration, OnAnswer := (*) => 0) {
	global _DictionaryLayer, HSE_Buffer, HSE_PrivateAncestry, UI_LLM_HINT_ACCEPT_KEY
	Layer := _DictionaryLayer
	if !IsObject(Layer) || !Layer.Completion || A_IsSuspended
		return ""
	if PrefixSnapshot == "" || HSE_PrivateAncestry != ""
		return ""
	; An AI prediction on screen wins over a completion.
	if IsSet(LLM_TooltipOwnsSurface) && LLM_TooltipOwnsSurface()
		return ""
	Word := _DictionaryLayer_TrailingWord(HSE_Buffer, &StartKnown)
	if !StartKnown || Word !== PrefixSnapshot
		return ""
	if _DictionaryLayer_WordsReady(Layer) {
		if !_DictionaryLayer_AdmitApp(Layer, &App)
			return ""
		Own := LearnedWords_Ending(Word, Layer.Constants)
		if IsObject(Own) {
			Own.Word := Word
			return _DictionaryLayer_OfferItems(Layer, Own, ContentGeneration, InputGeneration)
		}
		Best := _DictionaryLayer_Suggestion(Layer, Word, InputGeneration, OnAnswer)
		if Best == "" || Best == DICTIONARY_ANSWER_AWAITED
			return Best
		return _DictionaryLayer_OfferItems(Layer, Best, ContentGeneration, InputGeneration)
	}
	if StrLen(Word) < Layer.Constants["completion"]["min_prefix_length"]
		return ""
	Active := _DictionaryLayer_Admit(Layer, &App)
	if !IsObject(Active)
		return ""
	Started := HotPath_Now()
	Result := LearnedWords_Ending(Word, Layer.Constants)
	if !IsObject(Result)
		Result := Dictionary_Complete(Layer.Engine, Word, Active, &Reason)
	HotPath_LogIfSlow("Dictionary.Complete", Started, "letters=" . StrLen(Word))
	if !IsObject(Result)
		return ""
	Result.Word := Word
	return _DictionaryLayer_OfferItems(Layer, Result, ContentGeneration, InputGeneration)
}

; The best word of the word engine for the word being typed: { Word, Output, Suffix, Category, Section }, "" when
; there is none, or DICTIONARY_ANSWER_AWAITED while it is asked. The answer is kept for the text it is about.
_DictionaryLayer_Suggestion(Layer, Word, InputGeneration, OnAnswer) {
	global HSE_Buffer
	Known := Layer.Suggested
	if !IsObject(Known) || Known.Buffer !== HSE_Buffer || Known.InputGeneration != InputGeneration {
		Asked := { Buffer: HSE_Buffer, InputGeneration: InputGeneration, Best: DICTIONARY_ANSWER_AWAITED }
		Layer.Suggested := Asked
		Layer.Words.Suggest(HSE_Buffer, Layer.Constants["words"]["strength"],
			_DictionaryLayer_Suggested.Bind(Layer, Asked, OnAnswer))
		return DICTIONARY_ANSWER_AWAITED
	}
	if Known.Best == "" || Known.Best == DICTIONARY_ANSWER_AWAITED || Known.Best == Word
		return Known.Best == DICTIONARY_ANSWER_AWAITED ? DICTIONARY_ANSWER_AWAITED : ""
	Ledger := Layer.Constants["ledger"]
	return { Word: Word, Output: Known.Best,
		Suffix: InStr(Known.Best, Word, true) == 1 ? SubStr(Known.Best, StrLen(Word) + 1) : "",
		Category: Ledger["category"], Section: Ledger["completion_section"] }
}

; An answer about a text typed further is dropped: the newer text has its own request.
_DictionaryLayer_Suggested(Layer, Asked, OnAnswer, Best) {
	Asked.Best := Best
	if Layer.Suggested == Asked
		OnAnswer.Call()
}

; Keeps an offer and gives the preview row that shows it.
_DictionaryLayer_OfferItems(Layer, Result, ContentGeneration, InputGeneration) {
	global HSE_Buffer, UI_LLM_HINT_ACCEPT_KEY
	Offer := { Word: Result.Word, Output: Result.Output, Suffix: Result.Suffix, Category: Result.Category,
		Section: Result.Section, Buffer: HSE_Buffer,
		ContentGeneration: ContentGeneration, InputGeneration: InputGeneration, Surface: 0 }
	Layer.Offer := Offer
	Layer.TabKeyDownSeen := false
	return [{ Text: Result.Output, TriggerLabel: KeyNameComboLabel(UI_LLM_HINT_ACCEPT_KEY), Glyph: "",
		GlyphNameKey: "", ColorHex: "", DurationSec: 0, Trigger: Result.Word, Category: Result.Category,
		IsDimmed: false, IsPrivate: false, DictionaryOffer: Offer }]
}

/**
 * Records that the bubble showing an offer reached the screen (the watcher's
 * post-present callback). Only a painted offer can be accepted.
 * @param {Array} Items The presented rows.
 * @param {Object} SurfaceToken The renderer's surface.
 * @returns {Boolean} True when the rows were the layer's offer.
 */
DictionaryLayer_CompletionPresented(Items, SurfaceToken) {
	global _DictionaryLayer
	if !IsObject(_DictionaryLayer) || !(Items is Array) || !Items.Length
		return false
	Item := Items[1]
	if !IsObject(Item) || !Item.HasOwnProp("DictionaryOffer") || Item.DictionaryOffer !== _DictionaryLayer.Offer
		return false
	_DictionaryLayer.Offer.Surface := SurfaceToken
	return true
}

/**
 * Whether a completion is on screen and still describes the text: Tab accepts it.
 * Read by a #HotIf, so it answers before the layer exists.
 * @returns {Boolean}
 */
DictionaryLayer_CompletionVisible() {
	global _DictionaryLayer, HSE_Buffer, _PrefixContentGeneration, _PrefixInputContextGeneration
	if !IsSet(_DictionaryLayer) || !IsObject(_DictionaryLayer) || A_IsSuspended
		return false
	; The Tab #HotIf evaluates this from the first message pump, before the
	; hotstring engine's includes have assigned the buffers it compares
	; (hotif-globals-boot-safe): no completion can be on screen then.
	if !IsSet(HSE_Buffer) || !IsSet(_PrefixContentGeneration) || !IsSet(_PrefixInputContextGeneration)
		return false
	Offer := _DictionaryLayer.Offer
	return IsObject(Offer) && IsObject(Offer.Surface) && _DictionaryLayer.SurfaceFn.Call(Offer.Surface)
		&& Offer.ContentGeneration == _PrefixContentGeneration
		&& Offer.InputGeneration == _PrefixInputContextGeneration
		&& Offer.Buffer == HSE_Buffer
}

/**
 * Forgets the offer the watcher is hiding; true when there was one to hide.
 * @returns {Boolean}
 */
DictionaryLayer_TakeOffer() {
	global _DictionaryLayer
	if !IsSet(_DictionaryLayer) || !IsObject(_DictionaryLayer) || !IsObject(_DictionaryLayer.Offer)
		return false
	_DictionaryLayer.Offer := 0
	return true
}

/**
 * The watcher's key-down for Tab: true when this press belongs to a completion,
 * so the watcher keeps the buffers the acceptance reads (or already updated).
 * @returns {Boolean}
 */
DictionaryLayer_ClaimTabKeyDown() {
	global _DictionaryLayer
	if !IsSet(_DictionaryLayer) || !IsObject(_DictionaryLayer)
		return false
	if _DictionaryLayer.TabClaimed {
		_DictionaryLayer.TabClaimed := false
		return true
	}
	if !DictionaryLayer_CompletionVisible()
		return false
	_DictionaryLayer.TabKeyDownSeen := true
	return true
}

/**
 * Types the completion on screen for the Tab press: the missing letters when
 * the typed prefix is already the word's beginning, otherwise the prefix is
 * erased and the word typed. It goes through the hotstring dispatcher, so every
 * host (atomic, terminal, Notepad) and the buffers follow as for an expansion.
 * @returns {Boolean} True when the press is consumed.
 */
DictionaryLayer_CompletionTryAccept() {
	global _DictionaryLayer, _PrefixPrivateResidue
	if !DictionaryLayer_CompletionVisible()
		return false
	Layer := _DictionaryLayer
	Offer := Layer.Offer
	Layer.Offer := 0
	if Layer.TabKeyDownSeen
		Layer.TabKeyDownSeen := false
	else
		Layer.TabClaimed := true
	Erases := Offer.Suffix == ""
	Spec := {
		Trigger: Erases ? Offer.Word : "",
		Length: Erases ? StrLen(Offer.Word) : 0,
		Star: true,
		InWord: true,
		CaseSensitive: true,
		TransientKind: "dictionary_completion",
		Replacement: Erases ? Offer.Output : Offer.Suffix,
		OnlyText: true,
		FinalResult: false,
		IsPrivate: false,
		Category: Offer.Category,
		Section: Offer.Section
	}
	PreviousCritical := Critical("On")
	try {
		_PrefixCancelRender()
		TooltipHide("DictionaryAccept", true)
		Effect := 0
		Fired := HSE_DispatchMatch(Spec, "", &Effect)
		if (Fired is Map) && Fired.Has("Pending")
			return true
		if !Fired {
			LoggerWarn("Dictionary", "The completion could not be typed; Tab keeps its own action.")
			Layer.TabClaimed := false
			return false
		}
		_PrefixCommitPostFireEffect(Effect)
		_HSE_QueueFireLog(Offer.Word, Offer.Output, "star", Offer.Category, Offer.Section)
		LoggerDebug("Dictionary", "Completion accepted ({1}).", Erases ? "rewritten" : "suffix")
		return true
	} finally Critical(PreviousCritical)
}





; ====================================
; ====================================
; ======= 5/ Settings writes =========
; ====================================
; ====================================

; Applies a written setting; a layer that never started (its data failed to
; load, logged then) takes it at the next start.
_DictionaryLayer_ApplyWritten() {
	global _DictionaryLayer
	if IsObject(_DictionaryLayer)
		DictionaryLayer_Sync()
	else
		LoggerWarn("Dictionary", "The dictionary layer is not running; the setting applies at the next start.")
}

/**
 * Toggles one of the switches from its menu row and applies it live.
 * @param {String} Path ConfigKey.HOTSTRINGS_DICTIONARY_AUTOCORRECT, _COMPLETION or _LEARN.
 * @returns {Object} {handled, ok} for ToggleFeatureV2 (paused when refused for the pause).
 */
DictionaryLayer_ToggleFeature(Path) {
	global Features
	if Path !== ConfigKey.HOTSTRINGS_DICTIONARY_AUTOCORRECT && Path !== ConfigKey.HOTSTRINGS_DICTIONARY_COMPLETION
			&& Path !== ConfigKey.HOTSTRINGS_DICTIONARY_LEARN
		throw ValueError("Not a dictionary switch: " . Path)
	if A_IsSuspended {
		NotifyPausedRefusal("The dictionary switch")
		return { handled: true, ok: false, paused: true }
	}
	Enabled := !_DictionaryLayer_Switch(Path)
	Written := WriteFeatureV2(Features, Path, Enabled)
	if !(Written is Integer) || Written != true
		return { handled: true, ok: false }
	LoggerInfo("Dictionary", "{1} set to {2}.", Path, Enabled ? "on" : "off")
	_DictionaryLayer_ApplyWritten()
	RebuildTrayMenu()
	return { handled: true, ok: true }
}

/**
 * Persists the layer's languages or disabled applications, then applies them.
 * @param {String} Path ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES or _DISABLED_APPS.
 * @param {Array} Value The new list.
 * @returns {Boolean} True once written and applied.
 */
DictionaryLayer_WriteList(Path, Value) {
	global Features
	if Path !== ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES && Path !== ConfigKey.HOTSTRINGS_DICTIONARY_DISABLED_APPS
		throw ValueError("Not a dictionary list setting: " . Path)
	Written := WriteFeatureV2(Features, Path, Value)
	if !(Written is Integer) || Written != true
		return false
	LoggerInfo("Dictionary", "{1} updated.", Path)
	_DictionaryLayer_ApplyWritten()
	RebuildTrayMenu()
	return true
}

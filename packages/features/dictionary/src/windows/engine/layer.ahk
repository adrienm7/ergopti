; dictionary/engine/layer.ahk

; ==============================================================================
; MODULE: Dictionary Layer
; DESCRIPTION:
; The runtime of the offline dictionary layer ({ergoptia.docs}/design/dictionary-autocorrect.md)
; on Windows: which dictionaries are loaded and when, and the two questions the
; hotstring engine asks it, the correction of a finished word and the
; completion of the word being typed. The decisions themselves belong to the
; engine port (dictionary/engine/dictionary.ahk).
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
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\dictionary.ahk
#Include %A_LineFile%\..\learned_words.ahk
#Include %A_LineFile%\..\learned_words_window.ahk
#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk

; The layer once DictionaryLayer_Init ran, 0 before.
global _DictionaryLayer := 0

; End characters that join two parts of one word (« jusqu'à », « don't »): the
; text before them is not a finished word, so it is never corrected there.
global DICTIONARY_WORD_JOINERS := Chr(0x27) . Chr(0x2019)

; Enter and Tab submit a line or move the focus before the watcher sees them:
; editing the text behind them could change what was already sent.
global DICTIONARY_HELD_END_KEYS := "`r`n`t"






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
		Engine: 0, Loaded: [], Job: 0, Generation: 0,
		Autocorrect: false, Completion: false, Selected: [], DisabledApps: Map(),
		Correction: 0, Offer: 0, TabClaimed: false, TabKeyDownSeen: false,
		SecureFieldFn: SFD_IsSecureField, AppFn: _DictionaryLayer_ForegroundApp,
		SurfaceFn: TooltipSurfaceTokenIsCurrent, TeachesFn: LearnedWords_WindowTeaches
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
	_DictionaryLayer := 0
	LoggerInfo("Dictionary", "Dictionary layer shut down.")
}

/**
 * Replaces the probes the gates read (tests).
 * @param {Func} SecureFieldFn () → Boolean, the focused field is secure.
 * @param {Func} AppFn () → String, the executable in front ("" when unknown).
 * @param {Func} SurfaceFn (Token) → Boolean, the bubble is still on screen.
 * @param {Func} TeachesFn () → Boolean, a word typed in the window in front may be learned.
 */
DictionaryLayer_ConfigureProbes(SecureFieldFn, AppFn, SurfaceFn := TooltipSurfaceTokenIsCurrent,
		TeachesFn := LearnedWords_WindowTeaches) {
	Layer := _DictionaryLayer_Require()
	Layer.SecureFieldFn := SecureFieldFn
	Layer.AppFn := AppFn
	Layer.SurfaceFn := SurfaceFn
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
	Layer.Selected := _DictionaryLayer_List(ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES)
	Layer.DisabledApps := Map()
	for App in _DictionaryLayer_List(ConfigKey.HOTSTRINGS_DICTIONARY_DISABLED_APPS)
		Layer.DisabledApps[StrLower(App)] := true
	LoggerDebug("Dictionary", "Settings: autocorrect={1} completion={2} languages={3} disabled_apps={4}.",
		Layer.Autocorrect, Layer.Completion, _DictionaryLayer_Join(Layer.Selected), Layer.DisabledApps.Count)
	Layer.Offer := 0
	if !Layer.Autocorrect && !Layer.Completion {
		if IsObject(Layer.Engine) || IsObject(Layer.Job) {
			Layer.Generation += 1
			Layer.Engine := 0, Layer.Loaded := [], Layer.Job := 0
			LoggerInfo("Dictionary", "Dictionaries released: autocorrection and completion are off.")
		}
		return
	}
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
	Settings := LanguageConflicts_Settings()
	Wanted := Map()
	for List in [Layer.Selected, Settings["languages"]]
		for Language in List
			Wanted[Language] := true
	for _, List in Settings["apps"]
		for Language in List
			Wanted[Language] := true
	Out := []
	for Language in Layer.Available
		if Wanted.Has(Language)
			Out.Push(Language)
	return Out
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

; The languages in force for the window in front, or "" when the layer cannot
; answer there. The dictionaries a guard needs and the layer has not loaded yet
; (a typed language just added) are requested, and nothing is answered meanwhile.
_DictionaryLayer_Admit(Layer, &App) {
	App := StrLower(Layer.AppFn.Call())
	if App == "" || Layer.Excluded.Call(App) || Layer.DisabledApps.Has(App)
		return ""
	if Layer.SecureFieldFn.Call()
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

/** Whether a word typed is learned: the correction or the completion is on. */
DictionaryLayer_IsWanted() {
	global _DictionaryLayer
	return IsObject(_DictionaryLayer) && (_DictionaryLayer.Autocorrect || _DictionaryLayer.Completion)
}

/**
 * A correction taken back by Backspace: the word typed is one of the user's own from now on.
 * @param {String} Trigger What the Backspace typed back.
 */
DictionaryLayer_Undone(Trigger) {
	global _DictionaryLayer
	if !IsObject(_DictionaryLayer) || !IsObject(_DictionaryLayer.Correction)
		return
	Correction := _DictionaryLayer.Correction
	_DictionaryLayer.Correction := 0
	if Correction.Teaches && Correction.Word == Trigger
		LearnedWords_Keep(Trigger)
}

/**
 * The correction of the word an end character just finished, as a transient
 * hotstring Spec for HSE_DispatchMatch, or "". Asked by the watcher only when
 * nothing else answered this character.
 * @param {String} Char The end character just fed to the engine.
 * @returns {Object|String}
 */
DictionaryLayer_CorrectionSpec(Char) {
	global _DictionaryLayer, HSE_Buffer, HSE_WORD_TERMINATORS, HSE_PrivateAncestry, _PrefixVisibleFireDecisions
	Layer := _DictionaryLayer
	if !IsObject(Layer) || !(Layer.Autocorrect || Layer.Completion) || !IsObject(Layer.Engine) || A_IsSuspended
			|| QuietTyping_IsOn()
		return ""
	if Char == "" || !InStr(HSE_WORD_TERMINATORS, Char, true)
			|| InStr(DICTIONARY_WORD_JOINERS, Char, true) || InStr(DICTIONARY_HELD_END_KEYS, Char, true)
		return ""
	; A hotstring preview on screen is the user's next action: the layer stays out.
	if HSE_PrivateAncestry != "" || (IsObject(_PrefixVisibleFireDecisions) && _PrefixVisibleFireDecisions.Length)
		return ""
	if SubStr(HSE_Buffer, -StrLen(Char)) !== Char
		return ""
	Typed := SubStr(HSE_Buffer, 1, StrLen(HSE_Buffer) - StrLen(Char))
	Word := _DictionaryLayer_TrailingWord(Typed, &StartKnown)
	if !StartKnown || Word == ""
		return ""
	Active := _DictionaryLayer_Admit(Layer, &App)
	if !IsObject(Active)
		return ""
	Teaches := Layer.TeachesFn.Call()
	Result := _DictionaryLayer_CorrectionOf(Layer, Word, Active, &Reason)
	if !IsObject(Result) {
		if LoggerIsDebugEnabled()
			LoggerDebug("Dictionary", "No correction for a {1}-letter word: {2}.", StrLen(Word), Reason)
		; A word nothing corrects teaches, in an ordinary window alone.
		if Teaches
			LearnedWords_Learn(SubStr(Typed, 1, StrLen(Typed) - StrLen(Word)), Word)
		return ""
	}
	Layer.Correction := { Word: Word, Teaches: Teaches }
	LoggerDebug("Dictionary", "Correction ({1}, {2}) of a {3}-letter word.", Result.Kind, Result.Language, StrLen(Word))
	return {
		Trigger: Word,
		Length: StrLen(Word),
		Star: false,
		InWord: false,
		CaseSensitive: true,
		TransientKind: "dictionary",
		Replacement: Result.Output,
		OnlyText: true,
		FinalResult: false,
		IsPrivate: false,
		; The category and section come from constants.toml [ledger], through the engine.
		Category: Result.Category,
		Section: Result.Section
	}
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
 * @returns {Array|String} The rows for TooltipShow, or "".
 */
DictionaryLayer_CompletionItems(PrefixSnapshot, ContentGeneration, InputGeneration) {
	global _DictionaryLayer, HSE_Buffer, HSE_PrivateAncestry, UI_LLM_HINT_ACCEPT_KEY
	Layer := _DictionaryLayer
	if !IsObject(Layer) || !Layer.Completion || !IsObject(Layer.Engine) || A_IsSuspended
		return ""
	if PrefixSnapshot == "" || HSE_PrivateAncestry != ""
		return ""
	; An AI prediction on screen wins over a completion.
	if IsSet(LLM_TooltipOwnsSurface) && LLM_TooltipOwnsSurface()
		return ""
	Word := _DictionaryLayer_TrailingWord(HSE_Buffer, &StartKnown)
	if !StartKnown || Word !== PrefixSnapshot
		return ""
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
	Offer := { Word: Word, Output: Result.Output, Suffix: Result.Suffix, Category: Result.Category,
		Section: Result.Section, Buffer: HSE_Buffer,
		ContentGeneration: ContentGeneration, InputGeneration: InputGeneration, Surface: 0 }
	Layer.Offer := Offer
	Layer.TabKeyDownSeen := false
	return [{ Text: Result.Output, TriggerLabel: KeyNameComboLabel(UI_LLM_HINT_ACCEPT_KEY), Glyph: "",
		GlyphNameKey: "", ColorHex: "", DurationSec: 0, Trigger: Word, Category: Result.Category,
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
 * Toggles one of the two switches from its menu row and applies it live.
 * @param {String} Path ConfigKey.HOTSTRINGS_DICTIONARY_AUTOCORRECT or _COMPLETION.
 * @returns {Object} {handled, ok} for ToggleFeatureV2 (paused when refused for the pause).
 */
DictionaryLayer_ToggleFeature(Path) {
	global Features
	if Path !== ConfigKey.HOTSTRINGS_DICTIONARY_AUTOCORRECT && Path !== ConfigKey.HOTSTRINGS_DICTIONARY_COMPLETION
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

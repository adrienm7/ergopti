; dictionary/engine/words.ahk

; ==============================================================================
; MODULE: Words In Context (Windows)
; DESCRIPTION:
; What Windows holds of the word engine the computers share with the phones, as
; word_owner.lua holds it for macOS and Linux: the words of the languages
; written on this computer (word_files.ahk), loaded in the word engine host
; (words_host.ahk), what the user's typing taught, and the keys of the layout
; in use. It answers the dictionary layer in the terms of the text before the
; cursor, always on a later turn of the driver.
;
; FEATURES & RATIONALE:
; 1. A language answers once its words are in place and loaded; until every
;    language written is, the engine is not ready and nothing is asked of it: a
;    word of a language without its words must never be taken for a mistake.
; 2. The host starts only when there is something to load or to download: a
;    build no release publishes, on a computer without words, runs no process.
; 3. The words learned last here until the host ends: those kept on this
;    computer, sealed, are learned_words.ahk's, which the layer asks first.
; 4. A host that stops is logged and started again later, as a download that
;    failed is asked again, or at once by a change of the settings.
; 5. Typed text is never logged.
; 6. The engine frees its memory between two questions, never during one: it is
;    told to once an answer came, outside the key that asked.
; 7. The menu says which languages still wait for their words (Waiting), and is
;    told when that changes.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\words_host.ahk
#Include %A_LineFile%\..\system_languages.ahk
#Include %A_LineFile%\..\..\..\platform\system\languages.ahk
#Include %A_LineFile%\..\word_files.ahk

; The requests about typed text: the reason of a refusal is not logged for them.
global WORDS_TYPED_REQUESTS := Map("correct", true, "offer", true, "suggest", true, "next", true, "erased", true,
	"learn", true, "keep", true, "forget", true, "counted-day", true)

; The key of the board the engine knows by its place, whatever types it.
global WORDS_SPACE_CODE := "Space"

class WordsOwner {
	/**
	 * @param {Object} Ports {
	 *   SharedDir: the shared modules, DataDir: the shipped dictionary data,
	 *   DataFiles: the files of that data the host reads (constants.toml [words.files]),
	 *   WordsDir: the folder of the downloaded words,
	 *   Languages: those a release has words for,
	 *   Version: the release that runs, "" for a build that no release publishes,
	 *   KeyboardFn: () → { Id: the layout the driver types, "" for none, Hkl: the system's layout in front },
	 *   KeysFn: (Hkl) → what each key of that system layout types, by its W3C code,
	 *   HostFn: (Folders, OnFailed) → a WordsHost, or why this build has none,
	 *   FetchFn: the download of WordFiles, LaterFn: what tries again a download or a host that failed,
	 *   LocalesFn: () → the languages this computer is set to, the preferred one first,
	 *   ChangedFn: () → told when the languages that wait for their words change }
	 */
	__New(Ports) {
		; Each is read here: AutoHotkey throws the name of one that is missing.
		this.Ports := { SharedDir: Ports.SharedDir, DataDir: Ports.DataDir, DataFiles: Ports.DataFiles,
			WordsDir: Ports.WordsDir, Version: Ports.Version, KeyboardFn: Ports.KeyboardFn, KeysFn: Ports.KeysFn,
			HostFn: Ports.HostFn, FetchFn: Ports.FetchFn, LaterFn: Ports.LaterFn, LocalesFn: Ports.LocalesFn,
			ChangedFn: Ports.ChangedFn }
		this.WithWords := Ports.Languages
		this.Host := 0
		this.Files := 0
		; The file loaded for each language, the language that loads, and those wanted: offered first, then typed besides.
		this.Loaded := Map()
		this.Loading := ""
		this.Offered := []
		this.Typed := []
		this.Keyboard := ""
		; Whether this build cannot run the engine at all.
		this.Hostless := false
		; What the menu shows: at first no language waits, and a layer that is off at the start redraws nothing.
		this.Told := this._WaitingNow()
		; Whether a new start of the host is already planned.
		this.Reopening := false
		this.Choices := 0
	}

	/**
	 * Applies the choices of the user that the engine itself holds.
	 * @param {Object} Choices DictionaryChoices_Read's.
	 */
	Configure(Choices) {
		this.Choices := Choices
		if IsObject(this.Host)
			this._TellChoices()
	}

	_TellChoices() {
		if !IsObject(this.Choices)
			return
		this._Ask(["grammar", this.Choices.Grammar ? "on" : "off"], (*) => 0)
		this._Ask(["coarse", this.Choices.WordsMild ? "on" : "off", this.Ports.DataFiles["coarse"]], (*) => 0)
		this._Ask(["times", String(this.Choices.LearnTimes)], (*) => 0)
	}

	/**
	 * Follows the languages of the settings: those words are offered in, then those typed anywhere besides.
	 * @param {Array} Languages The choice, in its order: codes, and the languages of the computer (system_languages.ahk).
	 * @param {Array} TypedLists Lists of codes typed, the global one and those of each application.
	 */
	Follow(Languages, TypedLists) {
		this.Offered := [], this.Typed := []
		Seen := Map()
		for Code in SystemLanguages_Resolved(Languages, this.Ports.LocalesFn.Call(), this.WithWords)
			if !Seen.Has(Code)
				Seen[Code] := true, this.Offered.Push(Code)
		for List in TypedLists
			for Code in List
				if !Seen.Has(Code)
					Seen[Code] := true, this.Typed.Push(Code)
		if IsObject(this.Host)
			this._Refresh()
		else
			this._Open()
		this._Tell()
	}

	/**
	 * The languages wanted that do not answer yet, in the order chosen.
	 * @returns {Object} { Coming: whose words come or load, Failed: whose download failed and is tried again
	 *   later, Missing: which this version has no words for }.
	 */
	Waiting() {
		Out := { Coming: [], Failed: [], Missing: [] }
		for Code in this._Wanted()
			if !this.Loaded.Has(Code)
				(this._DownloadFailed(Code) ? Out.Failed : this._Expects(Code) ? Out.Coming : Out.Missing).Push(Code)
		return Out
	}

	_DownloadFailed(Code) {
		return !this.Hostless && IsObject(this.Files) && this.Files.Failed(Code)
	}

	; Whether the words of a language are on this computer, or come; a release offers them until its list says otherwise.
	_Expects(Code) {
		if this.Hostless
			return false
		return IsObject(this.Files) ? this.Files.Expects(Code) : this.Ports.Version != ""
	}

	; The languages that wait, as one text to compare.
	_WaitingNow() {
		State := this.Waiting()
		return _WordsOwner_Join(State.Coming) . "|" . _WordsOwner_Join(State.Failed) . "|"
			. _WordsOwner_Join(State.Missing)
	}

	; Tells the menu when the languages that wait are no longer those it shows.
	_Tell() {
		Now := this._WaitingNow()
		if Now == this.Told
			return
		this.Told := Now
		this.Ports.ChangedFn.Call()
	}

	/** Whether every language wanted is loaded, so that the engine answers. */
	IsReady() {
		if !IsObject(this.Host) || !this.Offered.Length
			return false
		for Code in this._Wanted()
			if !this.Loaded.Has(Code)
				return false
		return true
	}

	/** Unloads every language and ends the host, its files kept: the layer is off. */
	Release() {
		this.Offered := [], this.Typed := []
		if IsObject(this.Files)
			this.Files.Stop()
		this._Tell()
		this._Close()
	}

	/**
	 * Asks what replaces the word that ends the text before the cursor, now that an end of word follows it.
	 * @param {String} Before
	 * @param {String} Strength quiet, normal or eager.
	 * @param {String} EndedBy That end of word.
	 * @param {Func} OnMade ({ Text, Erase, Kind }) → told when there is a correction.
	 * @param {Func} OnLeft () → told when the word stays as typed, never when nobody judged it.
	 */
	Correct(Before, Strength, EndedBy, OnMade, OnLeft) {
		this._FollowKeyboard()
		this._AskThenRest(["correct", Strength, Before, EndedBy], _WordsOwner_Judged.Bind(OnMade, OnLeft))
	}

	/**
	 * Asks the same for a key the driver holds back, which waits for the answer.
	 * @param {Integer} WaitMs How long at most.
	 * @param {Func} OnLeft () → told when the word stays as typed.
	 * @returns {Object|Integer} { Text, Erase, Kind }, 0 without a correction or without an answer in time.
	 */
	CorrectNow(Before, Strength, EndedBy, WaitMs, OnLeft) {
		Asked := { Made: 0, Answered: false, Late: false }
		this._FollowKeyboard()
		this._AskThenRest(["correct", Strength, Before, EndedBy], _WordsOwner_JudgedNow.Bind(Asked, OnLeft))
		this.Host.AnswerWithin(WaitMs, () => Asked.Answered)
		Asked.Late := !Asked.Answered
		if Asked.Late
			LoggerDebug("Dictionary", "The word engine took more than {1} ms: the key goes out alone.", WaitMs)
		return Asked.Made
	}

	/**
	 * Learns the word that ends the text before the cursor.
	 * @param {String} Before
	 * @param {String} EndedBy The end of word that follows it.
	 * @param {Func} OnLearned () → told once the engine learned it, never for a part of an address.
	 */
	Learn(Before, EndedBy, OnLearned) {
		this._Ask(["learn", Before, EndedBy], (Answer) => Answer.Kind == "ok" ? OnLearned.Call() : 0)
	}

	/**
	 * Asks the best word to finish the one being typed.
	 * @param {String} Before The text before the cursor, ending with the letters typed.
	 * @param {String} Strength quiet, normal or eager.
	 * @param {Func} OnBest (Word) → "" when there is none.
	 */
	Suggest(Before, Strength, OnBest) {
		this._AskThenRest(["suggest", Strength, "1", Before],
			(Answer) => OnBest.Call(Answer.Kind == "ok" && Answer.Fields.Length ? Answer.Fields[1] : ""))
	}

	/**
	 * Asks what the word being typed could be corrected to, when the user only wants it offered.
	 * @param {Func} OnMade ({ Text, Erase, Kind } or 0).
	 */
	Offer(Before, Strength, OnMade) {
		this._AskThenRest(["offer", Strength, Before],
			(Answer) => OnMade.Call(Answer.Kind == "ok" ? _WordsOwner_MadeOf(Answer) : 0))
	}

	/**
	 * Asks the word the user most often types after the one the text ends with, after a space.
	 * @param {Func} OnBest (Word) → "" when there is none.
	 */
	Next(Before, OnBest) {
		this._AskThenRest(["next", "1", Before],
			(Answer) => OnBest.Call(Answer.Kind == "ok" && Answer.Fields.Length ? Answer.Fields[1] : ""))
	}

	/**
	 * Tells the engine what the statistics counted (statistics_words.ahk), while it is ready.
	 * @param {Array} Fields A « counted » request of host.lua.
	 * @param {Func} OnAnswer ({ Kind, Fields }).
	 */
	AskCounted(Fields, OnAnswer) {
		this._Ask(Fields, OnAnswer)
	}

	/** A letter is erased from the text before the cursor, which still holds it. */
	Erased(Before) {
		this._Ask(["erased", Before], (*) => 0)
	}

	/**
	 * The user took back a correction: the word typed is a word from now on.
	 * @param {String} Word
	 */
	Keep(Word) {
		if !IsObject(this.Host)
			return
		this._Ask(["keep", Word], (*) => 0)
	}

	/**
	 * Forgets one learned word, or every one.
	 * @param {String} Word "" for every one.
	 */
	Forget(Word) {
		if IsObject(this.Host)
			this._Ask(Word == "" ? ["forget"] : ["forget", Word], (*) => 0)
	}

	_Wanted() {
		Out := this.Offered.Clone()
		Out.Push(this.Typed*)
		return Out
	}

	; Asks a question someone waits for, then lets the engine free a piece of its memory once the answer was used.
	_AskThenRest(Fields, OnAnswer) {
		Host := this.Host
		Used(Answer) {
			try OnAnswer.Call(Answer)
			finally {
				; What used the answer may have ended the host.
				if this.Host == Host
					this._Ask(["rest"], (*) => 0)
			}
		}
		this._Ask(Fields, Used)
	}

	; Asks the host; a refusal is an error of the driver, logged without the text asked.
	_Ask(Fields, OnAnswer) {
		this.Host.Ask(Fields, _WordsOwner_Heard.Bind(Fields[1], OnAnswer))
	}

	; Starts the host and opens the service; false when this computer has nothing for it.
	_Open() {
		if this.Ports.Version == "" && !FSListDirectoryStrict(this.Ports.WordsDir).Length {
			LoggerDebug("Dictionary", "The word engine stays off: this build downloads no words and none are here.")
			return false
		}
		LoggerStart("Dictionary", "Starting the word engine shared with the phones…")
		try {
			Host := this.Ports.HostFn.Call([this.Ports.SharedDir, this.Ports.DataDir, this.Ports.WordsDir],
				ObjBindMethod(this, "_HostFailed"))
			if !IsObject(Host) {
				this.Hostless := true
				LoggerWarn("Dictionary", "The word engine stays off: {1}.", Host)
				return false
			}
			this.Host := Host, this.Hostless := false
			Data := this.Ports.DataFiles
			this._Ask(["open", "", "", Data["charset"], Data["rules"]], ObjBindMethod(this, "_Opened"))
			this.Keyboard := ""
			this._TellChoices()
			this._FollowKeyboard()
			this._Ask(["offers", this.Ports.Version, Data["downloads"]], ObjBindMethod(this, "_Offered"))
		} catch as Err {
			this._Close()
			LoggerError("Dictionary", "The word engine was not started: {1}. It is started again later.", Err.Message)
			this._ReopenLater()
			return false
		}
		return true
	}

	; Without a service nothing else can be answered.
	_Opened(Answer) {
		if Answer.Kind == "ok"
			return
		this._Close()
		LoggerError("Dictionary", "The word engine could not be opened. It is started again later.")
		this._ReopenLater()
		this._Tell()
	}

	; The release's files are known: the engine is open, and its languages come.
	_Offered(Answer) {
		Offers := []
		Fields := Answer.Kind == "ok" ? Answer.Fields : []
		for Field in Fields {
			Offer := StrSplit(Field, "`t")
			Offers.Push({ Code: Offer[1], Url: Offer[2], Bytes: Integer(Offer[3]), Sha256: Offer[4], Name: Offer[5] })
		}
		if !IsObject(this.Files) {
			this.Files := WordFiles(this.Ports.WordsDir, Offers, ObjBindMethod(this, "_Arrived"), this.Ports.FetchFn,
				this.Ports.LaterFn)
			this.Files.OnFailed := ObjBindMethod(this, "_Tell")
		}
		LoggerSuccess("Dictionary", "Word engine started ({1} language(s) offered by this version).", Offers.Length)
		this._Refresh()
		this._Tell()
	}

	; Makes the engine and the files follow the languages wanted.
	_Refresh() {
		if !IsObject(this.Files)
			return
		Wanted := Map()
		for Code in this._Wanted()
			Wanted[Code] := true
		; The words of a later version take the place of those loaded.
		for Code, Name in this.Loaded.Clone()
			if !Wanted.Has(Code) || this.Files.Stored(Code) != Name
				this._Unload(Code)
		this._Ask(["languages", _WordsOwner_Join(this.Offered), _WordsOwner_Join(this.Typed)], (*) => 0)
		try this.Files.Sync(this._Wanted())
		catch as Err
			LoggerError("Dictionary", "The words of the languages written could not be followed: {1}.", Err.Message)
		this._LoadNext()
	}

	_Unload(Code) {
		this.Loaded.Delete(Code)
		this._Ask(["unload", Code], (*) => 0)
	}

	; Loads the next language stored and not loaded, one at a time.
	_LoadNext() {
		if this.Loading != "" || !IsObject(this.Host)
			return
		for Code in this._Wanted() {
			if this.Loaded.Has(Code) || (Name := this.Files.Stored(Code)) == ""
				continue
			this.Loading := Code
			LoggerStart("Dictionary", "Loading the words of {1}…", Code)
			this._Ask(["load-packed", Code, Name], ObjBindMethod(this, "_LanguageLoaded", Code, Name, A_TickCount))
			return
		}
	}

	_LanguageLoaded(Code, Name, Started, Answer) {
		this.Loading := ""
		if Answer.Kind == "ok" {
			LoggerSuccess("Dictionary", "Words of {1} loaded in {2} ms.", Code, A_TickCount - Started)
			this.Loaded[Code] := Name
			this._Tell()
		} else {
			LoggerError("Dictionary", "The words of {1} were not loaded.", Code)
			; Asking the same file again would fail again; a newer one may have taken its place meanwhile.
			if this.Files.Stored(Code) == Name
				return
		}
		this._Refresh()
	}

	; The words of a language came: they are loaded, in place of those of an earlier version.
	_Arrived(Code) {
		if IsObject(this.Host)
			this._Refresh()
		this._Tell()
	}

	; Gives the engine the keys of the layout in use, when it changed: those of the layout the driver types (none when
	; they are not listed), else what the keys of the system's own layout type.
	_FollowKeyboard() {
		Now := this.Ports.KeyboardFn.Call()
		Name := Now.Id != "" ? Now.Id : "system " . Now.Hkl
		if Name == this.Keyboard
			return
		this.Keyboard := Name
		if Now.Id != ""
			return this._Ask(["keyboard", Now.Id, this.Ports.DataFiles["keyboards"]], (*) => 0)
		Fields := ["typed-keys", this.Ports.DataFiles["keyboards"], WORDS_SPACE_CODE . "= "]
		for Code, Letter in this.Ports.KeysFn.Call(Now.Hkl)
			Fields.Push(Code . "=" . Letter)
		this._Ask(Fields, (*) => 0)
	}

	_Close() {
		if IsObject(this.Host)
			this.Host.Close()
		this._Forget()
	}

	_Forget() {
		this.Host := 0, this.Loaded := Map(), this.Loading := ""
	}

	_HostFailed(Why) {
		this._Forget()
		LoggerError("Dictionary", "The word engine stopped: {1}. It is started again later.", Why)
		this._ReopenLater()
		this._Tell()
	}

	; Plans one new start: a host that cannot run is asked again at the pace of the downloads, not in a loop.
	_ReopenLater() {
		if this.Reopening
			return
		this.Reopening := true
		this.Ports.LaterFn.Call(ObjBindMethod(this, "_Reopen"))
	}

	; Starts the host again, unless a change of the settings did or turned the layer off meanwhile.
	_Reopen() {
		this.Reopening := false
		if IsObject(this.Host) || !this.Offered.Length
			return
		this._Open()
		this._Tell()
	}
}

; A correction as the host answers it.
_WordsOwner_MadeOf(Answer) {
	return { Text: Answer.Fields[1], Erase: Integer(Answer.Fields[2]), Kind: Answer.Fields[3] }
}

; Keeps the correction a held key waits for; one that comes later is dropped, the key being gone.
_WordsOwner_KeepMade(Asked, Made) {
	if !Asked.Late
		Asked.Made := Made
}

; Hands an answer over; a refusal is logged with its reason, never the text it is about.
_WordsOwner_Heard(Request, OnAnswer, Answer) {
	if Answer.Kind == "refused" {
		if WORDS_TYPED_REQUESTS.Has(Request) || !Answer.Fields.Length
			LoggerError("Dictionary", "The word engine refused « {1} »; its reason is not logged.", Request)
		else
			LoggerError("Dictionary", "The word engine refused « {1} »: {2}.", Request, Answer.Fields[1])
	}
	OnAnswer.Call(Answer)
}

; Tells what the engine answered about a word; a refusal judged nothing.
_WordsOwner_Judged(OnMade, OnLeft, Answer) {
	if Answer.Kind == "ok"
		OnMade.Call(_WordsOwner_MadeOf(Answer))
	else if Answer.Kind == "none"
		OnLeft.Call()
}

; The same answer for a key that waits.
_WordsOwner_JudgedNow(Asked, OnLeft, Answer) {
	Asked.Answered := true
	_WordsOwner_Judged(_WordsOwner_KeepMade.Bind(Asked), OnLeft, Answer)
}

_WordsOwner_Join(Codes) {
	Out := ""
	for Index, Code in Codes
		Out .= (Index > 1 ? "," : "") . Code
	return Out
}

/**
 * The words owner of this driver.
 * @param {String} DataDir The shipped dictionary data.
 * @param {Map} DataFiles The files of that data the host reads (constants.toml [words.files]).
 * @returns {WordsOwner}
 */
WordsOwner_ForDriver(DataDir, DataFiles) {
	global _SharedDir, _VendorDir
	Version := Updater_CurrentVersion()
	return WordsOwner({
		SharedDir: _SharedDir,
		DataDir: DataDir,
		DataFiles: DataFiles,
		Languages: Dictionary_AvailableLanguages(DataDir),
		WordsDir: AppFoldersCacheDir() . "dictionary\words",
		Version: Version == "local" ? "" : Version,
		KeyboardFn: _WordsOwner_Keyboard,
		KeysFn: _WordsOwner_SystemKeys,
		HostFn: _WordsOwner_StartHost.Bind(_VendorDir),
		FetchFn: WordFiles_Fetch,
		LaterFn: WordFiles_Later,
		LocalesFn: NativeSystemLanguages,
		ChangedFn: () => MenuDeferred_Stale("hotstrings_menu")
	})
}

; The host this build ships, started, or why there is none.
_WordsOwner_StartHost(VendorDir, Folders, OnFailed) {
	Program := VendorProgram_Verified(VendorDir, Identifiers.WindowsVendor.LUA_HOST_EXE,
		Identifiers.WindowsVendor.LUA_HOST_IDENTITY)
	return Program is Map ? WordsHost(Program["exe"], Folders, OnFailed) : Program
}

; The layout in use: the one the driver types, else the system's own in the window in front.
_WordsOwner_Keyboard() {
	Id := ""
	if IsCategoryGated("Layout") {
		Id := KeylayoutEmulation_SelectedId()
		; Both built-in variants have the same letters at the same places: one only adds to AltGr.
		if Id == "" && ErgoptiLayout_LayoutIsSelected()
			Id := "ergopti"
	}
	return { Id: Id, Hkl: Id == "" ? KS_ResolveKeyboardLayout() : 0 }
}

/**
 * What each key of a system layout types without a modifier, by its W3C code: the letters one hits by mistake are its
 * neighbors. A dead key and one that types more than a character are left out.
 * @param {Integer} Hkl The layout.
 * @returns {Map}
 */
_WordsOwner_SystemKeys(Hkl) {
	global _SharedDir
	Typed := Map()
	Path := _SharedDir . "\layouts\data\keycodes\physical_keys.json"
	Registry := JsonParseShared(Path, FSReadStrict(Path))
	for Code, Key in Registry["keys"] {
		if Key["kind"] != "key" || Key["group"] != "alphanumeric" || Code == WORDS_SPACE_CODE
			continue
		Position := GetKeySC(Key["ahk"])
		Vk := KS_ScancodeToVk(Position, Hkl)
		Read := KS_KeyTextNoStateChange(Vk, Position, Hkl)
		if Read.Count > 0 && _TextCodepointLength(Read.Text) == 1 && Ord(Read.Text) > 0x20
			Typed[Code] := Read.Text
	}
	return Typed
}

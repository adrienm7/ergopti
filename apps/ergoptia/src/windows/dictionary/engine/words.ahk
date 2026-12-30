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
; 3. The words learned stay on this computer, in the configuration folder,
;    written after a few new ones, when a correction is taken back and when the
;    layer is turned off.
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
#Include %A_LineFile%\..\word_files.ahk

; How many words are learned before what they taught is written down.
global WORDS_LEARNED_SAVE_EVERY := 20

; The fields of one offer in the answer to « offers »: language, address, size, SHA-256, name.
global WORDS_OFFER_FIELDS := 5

; The requests about typed text: the reason of a refusal is not logged for them.
global WORDS_TYPED_REQUESTS := Map("correct", true, "suggest", true, "learn", true, "keep", true)

class WordsOwner {
	/**
	 * @param {Object} Ports {
	 *   SharedDir: the shared modules, DataDir: the shipped dictionary data,
	 *   DataFiles: the files of that data the host reads (constants.toml [words.files]),
	 *   WordsDir: the folder of the downloaded words, LearnedPath: what the typing taught,
	 *   Version: the release that runs, "" for a build that no release publishes,
	 *   KeyboardFn: () → the id of the layout in use, "" when it is not known,
	 *   HostFn: (Folders, OnFailed) → a WordsHost, or why this build has none,
	 *   FetchFn: the download of WordFiles, LaterFn: what tries again a download or a host that failed,
	 *   ChangedFn: () → told when the languages that wait for their words change }
	 */
	__New(Ports) {
		for Name in ["SharedDir", "DataDir", "DataFiles", "WordsDir", "LearnedPath", "Version", "KeyboardFn", "HostFn", "FetchFn",
			"LaterFn", "ChangedFn"]
			if !Ports.HasOwnProp(Name)
				throw ValueError("The words owner needs its " . Name . ".")
		this.Ports := Ports
		this.Host := 0
		this.Files := 0
		; The file loaded for each language, the language that loads, and those wanted: offered first, then typed besides.
		this.Loaded := Map()
		this.Loading := ""
		this.Offered := []
		this.Typed := []
		this.Keyboard := ""
		this.Unsaved := 0
		this.Releasing := false
		; Whether this build cannot run the engine at all.
		this.Hostless := false
		; What the menu shows: at first no language waits, and a layer that is off at the start redraws nothing.
		this.Told := this._WaitingNow()
		; Whether a new start of the host is already planned.
		this.Reopening := false
	}

	/**
	 * Follows the languages of the settings: those words are offered in, then those typed anywhere besides.
	 * @param {Array} Languages Codes, in the order chosen.
	 * @param {Array} TypedLists Lists of codes typed, the global one and those of each application.
	 */
	Follow(Languages, TypedLists) {
		this.Offered := [], this.Typed := [], this.Releasing := false
		Seen := Map()
		for Code in Languages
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
	 * @returns {Object} { Coming: whose words come or load, Missing: which this version has no words for }.
	 */
	Waiting() {
		Out := { Coming: [], Missing: [] }
		for Code in this._Wanted()
			if !this.Loaded.Has(Code)
				(this._Expects(Code) ? Out.Coming : Out.Missing).Push(Code)
		return Out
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
		return _WordsOwner_Join(State.Coming) . "|" . _WordsOwner_Join(State.Missing)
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
		if !IsObject(this.Host)
			return
		this.Releasing := true
		if this.Unsaved
			this._Save()
		else
			this._Close()
	}

	/**
	 * Asks what replaces the word that ends the text before the cursor, now that an end of word follows it.
	 * @param {String} Before
	 * @param {String} Strength quiet, normal or eager.
	 * @param {Boolean} Learns Whether a word it leaves is learned.
	 * @param {Func} OnMade ({ Text, Erase, Kind }) → told only when there is a correction.
	 */
	Correct(Before, Strength, Learns, OnMade) {
		this._FollowKeyboard()
		this._AskThenRest(["correct", Strength, Before], ObjBindMethod(this, "_Corrected", Before, Learns, OnMade))
	}

	_Corrected(Before, Learns, OnMade, Answer) {
		if Answer.Kind == "ok"
			return OnMade.Call({ Text: Answer.Fields[1], Erase: Integer(Answer.Fields[2]), Kind: Answer.Fields[3] })
		if Answer.Kind == "none" && Learns
			this.Learn(Before)
	}

	/**
	 * Learns the word that ends the text before the cursor: at an end of word, never in a private field.
	 * @param {String} Before
	 */
	Learn(Before) {
		this._Ask(["learn", Before], (*) => 0)
		this.Unsaved += 1
		if this.Unsaved >= WORDS_LEARNED_SAVE_EVERY
			this._Save()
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
	 * The user took back a correction: the word typed is a word from now on.
	 * @param {String} Word
	 */
	Keep(Word) {
		if !IsObject(this.Host)
			return
		this._Ask(["keep", Word], (*) => 0)
		this._Save()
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
			Saved := FSExists(this.Ports.LearnedPath) ? FSReadStrict(this.Ports.LearnedPath) : ""
			Data := this.Ports.DataFiles
			this._Ask(["open", "", Saved, Data["charset"], Data["rules"]],
				ObjBindMethod(this, "_Opened"))
			this.Keyboard := ""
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
		loop Fields.Length // WORDS_OFFER_FIELDS {
			At := (A_Index - 1) * WORDS_OFFER_FIELDS
			Offers.Push({ Code: Fields[At + 1], Url: Fields[At + 2], Bytes: Integer(Fields[At + 3]),
				Sha256: Fields[At + 4], Name: Fields[At + 5] })
		}
		if !IsObject(this.Files)
			this.Files := WordFiles(this.Ports.WordsDir, Offers, ObjBindMethod(this, "_Arrived"), this.Ports.FetchFn,
				this.Ports.LaterFn)
		LoggerSuccess("Dictionary", "Word engine started ({1} language(s) offered by this version).", Offers.Length)
		if !this.Releasing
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
		if !this.Releasing
			this._Refresh()
	}

	; The words of a language came: they are loaded, in place of those of an earlier version.
	_Arrived(Code) {
		if IsObject(this.Host) && !this.Releasing
			this._Refresh()
	}

	; Gives the engine the keys of the layout in use, when it changed: none for a layout whose keys are not known.
	_FollowKeyboard() {
		Now := this.Ports.KeyboardFn.Call()
		if Now == this.Keyboard
			return
		this.Keyboard := Now
		this._Ask(["keyboard", Now, this.Ports.DataFiles["keyboards"]], (*) => 0)
	}

	; Writes down what the user's typing taught, as the engine gives it.
	_Save() {
		this.Unsaved := 0
		this._Ask(["save"], ObjBindMethod(this, "_Saved"))
	}

	_Saved(Answer) {
		if Answer.Kind == "ok" && !_WordsOwner_Write(this.Ports.LearnedPath, Answer.Fields[1])
			LoggerError("Dictionary", "The learned words could not be written.")
		if this.Releasing
			this._Close()
	}

	_Close() {
		if IsObject(this.Host)
			this.Host.Close()
		this._Forget()
	}

	_Forget() {
		this.Host := 0, this.Loaded := Map(), this.Loading := "", this.Unsaved := 0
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

; Hands an answer over; a refusal is logged with its reason, never the text it is about.
_WordsOwner_Heard(Request, OnAnswer, Answer) {
	if Answer.Kind == "refused"
		LoggerError("Dictionary", "The word engine refused « {1} »: {2}.", Request,
			WORDS_TYPED_REQUESTS.Has(Request) || !Answer.Fields.Length ? "its reason is not logged" : Answer.Fields[1])
	OnAnswer.Call(Answer)
}

_WordsOwner_Join(Codes) {
	Out := ""
	for Index, Code in Codes
		Out .= (Index > 1 ? "," : "") . Code
	return Out
}

; Writes a file whole: another name first, then its own.
_WordsOwner_Write(Path, Text) {
	SplitPath(Path, , &Dir)
	try FSEnsureDirectoryStrict(Dir)
	catch
		return false
	return FSWrite(Path . WORD_FILES_PART, Text) && FSAtomicMoveReplace(Path . WORD_FILES_PART, Path)
}

/**
 * The words owner of this driver.
 * @param {String} DataDir The shipped dictionary data.
 * @param {Map} DataFiles The files of that data the host reads (constants.toml [words.files]).
 * @returns {WordsOwner}
 */
WordsOwner_ForDriver(DataDir, DataFiles) {
	global _SharedDir, _VendorDir, _ConfigDir
	Version := Updater_CurrentVersion()
	return WordsOwner({
		SharedDir: _SharedDir,
		DataDir: DataDir,
		DataFiles: DataFiles,
		WordsDir: AppFoldersCacheDir() . "dictionary\words",
		LearnedPath: _ConfigDir . "dictionary\learned_words.txt",
		Version: Version == "local" ? "" : Version,
		KeyboardFn: _WordsOwner_Keyboard,
		HostFn: _WordsOwner_StartHost.Bind(_VendorDir),
		FetchFn: WordFiles_Fetch,
		LaterFn: WordFiles_Later,
		ChangedFn: RebuildTrayMenu
	})
}

; The host this build ships, started, or why there is none.
_WordsOwner_StartHost(VendorDir, Folders, OnFailed) {
	Program := VendorProgram_Verified(VendorDir, Identifiers.WindowsVendor.WORDS_HOST_EXE,
		Identifiers.WindowsVendor.WORDS_HOST_IDENTITY, "word engine host")
	return Program is Map ? WordsHost(Program["exe"], Folders, OnFailed) : Program
}

; The layout the driver emulates: the system's own layout is not known here, as on Linux.
_WordsOwner_Keyboard() {
	if !IsCategoryGated("Layout")
		return ""
	Id := KeylayoutEmulation_SelectedId()
	if Id != ""
		return Id
	; Both built-in variants have the same letters at the same places: one only adds to AltGr.
	return ErgoptiLayout_LayoutIsSelected() ? "ergopti" : ""
}

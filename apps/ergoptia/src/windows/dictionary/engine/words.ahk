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
; 4. A host that fails is logged and leaves the dictionaries answering alone;
;    the next change of the settings starts another one.
; 5. Typed text is never logged.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\words_host.ahk
#Include %A_LineFile%\..\word_files.ahk

; How many words are learned before what they taught is written down.
global WORDS_LEARNED_SAVE_EVERY := 20

; The fields of one offer in the answer to « offers »: language, address, size, SHA-256, name.
global WORDS_OFFER_FIELDS := 5

; The requests about typed text: the reason of a refusal is not logged for them.
global WORDS_TYPED_REQUESTS := Map("correct", true, "offer", true, "suggest", true, "next", true, "erased", true,
	"learn", true, "keep", true)

; The key of the board the engine knows by its place, whatever types it.
global WORDS_SPACE_CODE := "Space"

class WordsOwner {
	/**
	 * @param {Object} Ports {
	 *   SharedDir: the shared modules, DataDir: the shipped dictionary data,
	 *   DataFiles: the files of that data the host reads (constants.toml [words.files]),
	 *   WordsDir: the folder of the downloaded words, LearnedPath: what the typing taught,
	 *   Version: the release that runs, "" for a build that no release publishes,
	 *   KeyboardFn: () → { Id: the layout the driver types, "" for none, Hkl: the system's layout in front },
	 *   KeysFn: (Hkl) → what each key of that system layout types, by its W3C code,
	 *   HostFn: (Folders, OnFailed) → a WordsHost, or why this build has none,
	 *   FetchFn: the download of WordFiles }
	 */
	__New(Ports) {
		for Name in ["SharedDir", "DataDir", "DataFiles", "WordsDir", "LearnedPath", "Version", "KeyboardFn", "KeysFn", "HostFn", "FetchFn"]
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
		if !IsObject(this.Host) {
			if !this._Open()
				return
		} else
			this._Refresh()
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
		if !IsObject(this.Host)
			return
		this.Releasing := true
		if this.Unsaved
			this._Save()
		else
			this._Close()
	}

	/**
	 * Asks what replaces the word that ends the text before the cursor, now that an end of word follows it; the
	 * word it leaves is learned.
	 * @param {String} Before
	 * @param {String} Strength quiet, normal or eager.
	 * @param {String} EndedBy That end of word.
	 * @param {Func} OnMade ({ Text, Erase, Kind }) → told only when there is a correction.
	 */
	Correct(Before, Strength, EndedBy, OnMade) {
		this._FollowKeyboard()
		this._Ask(["correct", Strength, Before, EndedBy], ObjBindMethod(this, "_Corrected", Before, EndedBy, OnMade))
	}

	/**
	 * Asks the same for a key the driver holds back, which waits for the answer.
	 * @param {Integer} WaitMs How long at most.
	 * @returns {Object|Integer} { Text, Erase, Kind }, 0 without a correction or without an answer in time.
	 */
	CorrectNow(Before, Strength, EndedBy, WaitMs) {
		Asked := { Made: 0, Answered: false, Late: false }
		this._FollowKeyboard()
		this._Ask(["correct", Strength, Before, EndedBy], ObjBindMethod(this, "_CorrectedNow", Before, EndedBy, Asked))
		this.Host.AnswerWithin(WaitMs, () => Asked.Answered)
		Asked.Late := !Asked.Answered
		if Asked.Late
			LoggerDebug("Dictionary", "The word engine took more than {1} ms: the key goes out alone.", WaitMs)
		return Asked.Made
	}

	_CorrectedNow(Before, EndedBy, Asked, Answer) {
		Asked.Answered := true
		this._Corrected(Before, EndedBy, _WordsOwner_KeepMade.Bind(Asked), Answer)
	}

	_Corrected(Before, EndedBy, OnMade, Answer) {
		if Answer.Kind == "ok"
			return OnMade.Call(_WordsOwner_MadeOf(Answer))
		if Answer.Kind == "none"
			this.Learn(Before, EndedBy)
	}

	/**
	 * Learns the word that ends the text before the cursor.
	 * @param {String} Before
	 * @param {String} EndedBy The end of word that follows it.
	 */
	Learn(Before, EndedBy) {
		this._Ask(["learn", Before, EndedBy], (*) => 0)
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
		this._Ask(["suggest", Strength, "1", Before],
			(Answer) => OnBest.Call(Answer.Kind == "ok" && Answer.Fields.Length ? Answer.Fields[1] : ""))
	}

	/**
	 * Asks what the word being typed could be corrected to, when the user only wants it offered.
	 * @param {Func} OnMade ({ Text, Erase, Kind } or 0).
	 */
	Offer(Before, Strength, OnMade) {
		this._Ask(["offer", Strength, Before],
			(Answer) => OnMade.Call(Answer.Kind == "ok" ? _WordsOwner_MadeOf(Answer) : 0))
	}

	/**
	 * Asks the word the user most often types after the one the text ends with, after a space.
	 * @param {Func} OnBest (Word) → "" when there is none.
	 */
	Next(Before, OnBest) {
		this._Ask(["next", "1", Before],
			(Answer) => OnBest.Call(Answer.Kind == "ok" && Answer.Fields.Length ? Answer.Fields[1] : ""))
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
		this._Save()
	}

	_Wanted() {
		Out := this.Offered.Clone()
		Out.Push(this.Typed*)
		return Out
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
				LoggerWarn("Dictionary", "The word engine stays off: {1}.", Host)
				return false
			}
			this.Host := Host
			Saved := FSExists(this.Ports.LearnedPath) ? FSReadStrict(this.Ports.LearnedPath) : ""
			Data := this.Ports.DataFiles
			this._Ask(["open", "", Saved, Data["charset"], Data["rules"]],
				ObjBindMethod(this, "_Opened"))
			this.Keyboard := ""
			this._TellChoices()
			this._FollowKeyboard()
			this._Ask(["offers", this.Ports.Version, Data["downloads"]], ObjBindMethod(this, "_Offered"))
		} catch as Err {
			this._Close()
			LoggerError("Dictionary", "The word engine was not started: {1}.", Err.Message)
			return false
		}
		return true
	}

	; Without a service nothing else can be answered.
	_Opened(Answer) {
		if Answer.Kind == "ok"
			return
		this._Close()
		LoggerError("Dictionary", "The word engine could not be opened; the dictionaries answer alone.")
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
			this.Files := WordFiles(this.Ports.WordsDir, Offers, ObjBindMethod(this, "_Arrived"), this.Ports.FetchFn)
		LoggerSuccess("Dictionary", "Word engine started ({1} language(s) offered by this version).", Offers.Length)
		if !this.Releasing
			this._Refresh()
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
		LoggerError("Dictionary", "The word engine stopped: {1}. The dictionaries answer alone.", Why)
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
		KeysFn: _WordsOwner_SystemKeys,
		HostFn: _WordsOwner_StartHost.Bind(_VendorDir),
		FetchFn: WordFiles_Fetch
	})
}

; The host this build ships, started, or why there is none.
_WordsOwner_StartHost(VendorDir, Folders, OnFailed) {
	Program := VendorProgram_Verified(VendorDir, Identifiers.WindowsVendor.WORDS_HOST_EXE,
		Identifiers.WindowsVendor.WORDS_HOST_IDENTITY, "word engine host")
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
				|| !RegExMatch(Key["ahk"], "i)^SC([0-9A-F]{3})$", &Scancode)
			continue
		Position := Integer("0x" . Scancode[1])
		Vk := KS_ScancodeToVk(Position, Hkl)
		Read := KS_KeyTextNoStateChange(Vk, Position, Hkl)
		if Read.Count > 0 && _TextCodepointLength(Read.Text) == 1 && Ord(Read.Text) > 0x20
			Typed[Code] := Read.Text
	}
	return Typed
}

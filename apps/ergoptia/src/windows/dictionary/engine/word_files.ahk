; dictionary/engine/word_files.ahk

; ==============================================================================
; MODULE: Word Files (Windows)
; DESCRIPTION:
; Keeps on this computer the words of the languages the user writes, as macOS
; and Linux do (dictionary/engine/word_files.lua in the shared tree): the file a
; release publishes for each, downloaded once and checked before it is kept.
;
; FEATURES & RATIONALE:
; 1. Checked before it exists: the file is downloaded into a name of its own,
;    its size and SHA-256 are compared with the release's, and only then is it
;    renamed into place. A file in place is therefore whole. It stays packed: the
;    word engine host unpacks it each time it loads it.
; 2. One download at a time, in the order the languages are chosen, and never
;    twice the same: a language asked again while it comes waits for it.
; 3. The words of an earlier version stay in use until the new ones are in
;    place, then leave; those of a language no longer written leave at once.
; 4. A build that no release publishes downloads nothing: it has no offer.
; 5. A download that failed is asked for again later, as long as its language is
;    written: a computer started without a network gets its words afterwards.
;    A release puts its files up after the application can be installed: the
;    first time the server has none for a language, it is not published yet, a
;    warning; still missing at a later try, it is a fault.
; ==============================================================================

#Requires AutoHotkey v2.0

; What a file is named while it comes.
global WORD_FILES_PART := ".part"

; How the file of a language is named once here: packed, as it came.
global WORD_FILES_PACKED := ".gz"

class WordFiles {
	/**
	 * @param {String} Dir The folder of the words, without a trailing backslash.
	 * @param {Array} Offers { Code, Url, Bytes, Sha256, Name } of each language this version offers.
	 * @param {Func} OnArrived (Code) → told once the words of a language are in place.
	 * @param {Func} FetchFn (Url, Path, Bytes, OnDone) → downloads a file, then OnDone(Ok, Why, Offline, Status).
	 * @param {Func} LaterFn (Fn) → runs Fn once, when a failed download may be asked for again.
	 */
	__New(Dir, Offers, OnArrived, FetchFn := WordFiles_Fetch, LaterFn := WordFiles_Later) {
		this.Dir := Dir
		this.OnArrived := OnArrived
		this.FetchFn := FetchFn
		this.LaterFn := LaterFn
		this.Offered := Map()
		for Offer in Offers
			this.Offered[Offer.Code] := Offer
		this.Queue := []
		this.Running := 0
		; The languages written, 0 for none for now; whether a retry is armed; what each language last failed for.
		this.Written := 0
		this.Retrying := false
		this.Refused := Map()
		; The languages whose file was once not published yet.
		this.Awaited := Map()
		; Told after each download that failed.
		this.OnFailed := () => 0
	}

	/** Whether the words of a language are not here because their last download failed; they are asked for again. */
	Failed(Code) {
		return this.Refused.Get(Code, "") != "" && this.Stored(Code) == ""
	}

	/** Whether the words of a language are on this computer, or come. */
	Expects(Code) {
		return this.Offered.Has(Code) || this.Stored(Code) != ""
	}

	/** No language is written for now: nothing more is asked for, the files stay. */
	Stop() {
		this.Written := 0
		this.Queue := []
	}

	; Asks again later for the words still missing, once for every download that fails meanwhile.
	_Retry() {
		if this.Retrying
			return
		this.Retrying := true
		this.LaterFn.Call(ObjBindMethod(this, "_AskAgain"))
	}

	_AskAgain() {
		this.Retrying := false
		if this.Written is Array
			this.Sync(this.Written)
	}

	; The files of a language on this computer, by name.
	_NamesOf(Code) {
		Out := []
		for Path in FSListDirectoryStrict(this.Dir) {
			SplitPath(Path, &Name)
			if Written_IsWordsFile(Name, Code, WORD_FILES_PACKED)
				Out.Push(Name)
		}
		return Out
	}

	/**
	 * The words of a language on this computer, those of an earlier version included.
	 * @param {String} Code
	 * @returns {String} The file's name, "" without one.
	 */
	Stored(Code) {
		Names := this._NamesOf(Code)
		Current := this.Offered.Has(Code) ? this.Offered[Code].Name : ""
		for Name in Names
			if Name == Current
				return Name
		return Names.Length ? Names[1] : ""
	}

	; Deletes the words of a language, but one file.
	_Clear(Code, But) {
		for Name in this._NamesOf(Code)
			if Name != But && !FSDelete(this.Dir . "\" . Name)
				LoggerError("Dictionary", "The earlier words {1} could not be deleted.", Name)
	}

	/**
	 * Makes the files follow the languages the user writes: the missing ones start to come, the others leave.
	 * @param {Array} Codes The languages written, in the order chosen.
	 */
	Sync(Codes) {
		this.Written := Codes
		Wanted := Map()
		for Code in Codes
			Wanted[Code] := true
		for Code in this.Offered
			if !Wanted.Has(Code)
				this._Clear(Code, "")
		for Code in Codes {
			if !this.Offered.Has(Code) || this._Waits(this.Offered[Code])
				continue
			if this.Stored(Code) != this.Offered[Code].Name
				this.Queue.Push(this.Offered[Code])
		}
		this._Next()
	}

	; Whether a file comes already, or waits to.
	_Waits(Offer) {
		if this.Running == Offer
			return true
		for Queued in this.Queue
			if Queued == Offer
				return true
		return false
	}

	; Starts the next download waiting, if none runs.
	_Next() {
		if IsObject(this.Running) || !this.Queue.Length
			return
		Offer := this.Queue.RemoveAt(1)
		this.Running := Offer
		Part := this.Dir . "\" . Offer.Name . WORD_FILES_PART
		LoggerStart("Dictionary", "Downloading the words of {1} ({2} bytes)…", Offer.Code, Offer.Bytes)
		try {
			FSEnsureDirectoryStrict(this.Dir)
			this.FetchFn.Call(Offer.Url, Part, Offer.Bytes, ObjBindMethod(this, "_Came", Offer, Part))
		} catch as Err
			this._Finish(Offer, Part, Err.Message)
	}

	; Checks the file a download wrote, then puts it in place.
	_Came(Offer, Part, Ok, Why := "", Offline := false, Status := 0) {
		if Ok
			try this._Keep(Offer, Part)
			catch as Err
				Why := Err.Message
		this._Finish(Offer, Part, Why, Offline, Status)
	}

	; Puts a file in place once it is the release's; throws why it is not kept.
	_Keep(Offer, Part) {
		if FSSize(Part) != Offer.Bytes
			throw Error("the file is not " . Offer.Bytes . " bytes")
		if CryptoSha256Bytes(FSReadBytesStrict(Part)) !== Offer.Sha256
			throw Error("its SHA-256 differs")
		if !FSAtomicMoveReplace(Part, this.Dir . "\" . Offer.Name)
			throw Error("it could not be renamed")
	}

	; Says why the words of a language did not come, once for each reason; Status is what the server answered, 0 for nothing;
	; 404 is a file it does not have.
	_Tell(Code, Why, Offline, Status) {
		if Status == 404 && !this.Awaited.Has(Code) {
			this.Awaited[Code] := true
			LoggerWarn("Dictionary", "The words of {1} are not published yet; they are asked for again later.", Code)
			; Not the reason itself: the same answer again is told.
			this.Refused[Code] := Status
			return
		}
		; Without a network there is nothing to fix, and a failure already told is not told at each retry.
		Told := this.Refused.Get(Code, "") == Why
		Logger := Told ? LoggerDebug : Offline ? LoggerInfo : LoggerError
		this.Refused[Code] := Why
		Logger("Dictionary", "The words of {1} were not downloaded: {2}.", Code, Why)
	}

	; Ends the download in progress and starts the next one.
	_Finish(Offer, Part, Why, Offline := false, Status := 0) {
		if FSExists(Part) && !FSDelete(Part)
			LoggerError("Dictionary", "What is left of a download could not be deleted: {1}.", Offer.Name . WORD_FILES_PART)
		if Why == "" {
			this._Clear(Offer.Code, Offer.Name)
			LoggerSuccess("Dictionary", "Words of {1} in place ({2} bytes downloaded).", Offer.Code, Offer.Bytes)
		} else {
			this._Tell(Offer.Code, Why, Offline, Status)
			this._Retry()
			this.OnFailed.Call()
		}
		this.Running := 0
		if Why == "" {
			this.Refused[Offer.Code] := ""
			this.OnArrived.Call(Offer.Code)
		}
		this._Next()
	}
}

; Runs Fn once, when a failed download may be asked for again.
WordFiles_Later(Fn) {
	TimerArmOneShotMs(Fn, TimingsGet("adapters", "word_files_retry_ms"))
}

/**
 * Downloads a file through the managed HTTP client, off the keyboard thread.
 * @param {String} Url
 * @param {String} Path Where its bytes are written.
 * @param {Integer} Bytes The most it may hold.
 * @param {Func} OnDone (Ok, Why, Offline, Status) → told once, when the transfer has let go of the file.
 * @param {Func} RequestFn () → the request to send.
 */
WordFiles_Fetch(Url, Path, Bytes, OnDone, RequestFn := CurlAsyncRequest) {
	Request := RequestFn()
	Request.SetManagedRouting(0, () => true)
	TimeoutMs := TimingsGet("adapters", "word_files_timeout_ms")
	Request.SetDeadline(A_TickCount, TimeoutMs)
	Request.Open("GET", Url, true)
	Request.SetTimeouts(0, TimeoutMs, 0, TimeoutMs)
	Request.SetOutputFile(Path)
	Request.SetMaxResponseBytes(Bytes)
	if !Request.Send()
		throw Error("the download was not admitted")
	_WordFiles_Follow(Request, OnDone)
}

; Asks the transfer now and then whether it is done; the request ends itself at its deadline.
_WordFiles_Follow(Request, OnDone) {
	if !Request.WaitForResponse(0) {
		TimerArmOneShotMs(_WordFiles_Follow.Bind(Request, OnDone), TimingsGet("adapters", "word_files_poll_ms"))
		return
	}
	if Request.Status == 200
		return OnDone.Call(true)
	Report := ManagedNetworkFailureWindows_FromTransport(Request, () => true)
	Offline := ManagedNetworkFailureWindows_Kind(Report) == "offline"
	OnDone.Call(false, Request.Status ? "HTTP " . Request.Status : "no answer", Offline, Request.Status)
}

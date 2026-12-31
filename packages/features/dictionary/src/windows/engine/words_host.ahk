; dictionary/engine/words_host.ahk

; ==============================================================================
; MODULE: Word Engine Host Client
; DESCRIPTION:
; Runs the word engine host (platform/script_native/lua_host.c, use « words »: the Lua
; word engine macOS and Linux run in their own Lua) and asks it requests on its
; named pipe. A request is one line, « name TAB fields », and so is its answer
; (dictionary.engine.words.host in the shared tree says which); the answers come
; in the order of the requests.
;
; FEATURES & RATIONALE:
; 1. Typing never waits: a request is queued and written without blocking, and
;    its answer is read from a timer that runs only while one is awaited. A key
;    held back for its correction is the one exception (AnswerWithin), and it
;    waits a few milliseconds at most.
; 2. Nobody listens: the pipe has a name drawn for this process, the host answers
;    this process alone, and the server's process id is the one this client
;    started, so another program can neither answer in its place nor read a word.
; 3. One owner: the host belongs to the driver's job (ShellRunner_SpawnTreeOwned)
;    and ends with it; a host that fails is reported once and asked nothing more.
; 4. Typed text is never logged.
; ==============================================================================

#Requires AutoHotkey v2.0

global WORDS_HOST_PIPE_PREFIX := "\\.\pipe\"

/**
 * The host of one engine: started at construction, asked with Ask, ended with Close.
 */
class WordsHost {
	/**
	 * @param {String} Executable The verified host program.
	 * @param {Array} Folders The shared modules, the shipped data, the downloaded words.
	 * @param {Func} OnFailed (Why) → told once when the host can answer no more.
	 * @param {Func} SpawnFn (Executable, Args, OnDone) → a task of ShellRunner_SpawnTreeOwned.
	 */
	__New(Executable, Folders, OnFailed, SpawnFn := _WordsHost_Spawn) {
		this.OnFailed := OnFailed
		this.Pipe := -1
		this.Closed := false
		; The requests not written yet, and what each request still unanswered calls: { OnAnswer, Asked }.
		this.Outgoing := []
		this.Awaited := []
		this.Incoming := Buffer(0)
		this.Started := A_TickCount
		this.PollMs := TimingsGet("adapters", "word_host_poll_ms")
		this.StartTimeoutMs := TimingsGet("adapters", "word_host_start_timeout_ms")
		this.AnswerTimeoutMs := TimingsGet("adapters", "word_host_answer_timeout_ms")
		this.PollFn := ObjBindMethod(this, "_Poll")
		Name := "words-" . _WordsHost_Unique()
		this.PipePath := WORDS_HOST_PIPE_PREFIX . Name
		Args := ["words", "--pipe", Name, String(DllCall("Kernel32\GetCurrentProcessId", "UInt"))]
		Args.Push(Folders*)
		this.Task := SpawnFn.Call(Executable, Args, ObjBindMethod(this, "_Ended"))
		if !this.Task.start()
			throw Error("the word engine host could not be started")
		this._Arm()
	}

	/**
	 * Asks one request; its answer comes on a later turn of the driver.
	 * @param {Array} Fields The request's name, then its fields.
	 * @param {Func} OnAnswer (Answer) → { Kind: "ok", "none" or "refused", Fields: the fields after it }.
	 */
	Ask(Fields, OnAnswer) {
		if this.Closed
			throw Error("the word engine host is closed")
		Line := ""
		for Index, Field in Fields
			Line .= (Index > 1 ? "`t" : "") . WordsHost_Escape(Field)
		Line .= "`n"
		Bytes := Buffer(StrPut(Line, "UTF-8"))
		; The line without the end of string StrPut adds.
		Size := StrPut(Line, Bytes, "UTF-8") - 1
		PreviousCritical := Critical("On")
		try {
			this.Outgoing.Push({ Bytes: Bytes, Size: Size, At: 0 })
			this.Awaited.Push({ OnAnswer: OnAnswer, Asked: A_TickCount })
			if this.Pipe != -1
				this._Write()
			this._Arm()
		} finally Critical(PreviousCritical)
	}

	/**
	 * Waits for an answer without leaving the key that needs it, a few milliseconds at most.
	 * @param {Integer} WaitMs How long at most.
	 * @param {Func} IsAnswered () → whether that answer came.
	 */
	AnswerWithin(WaitMs, IsAnswered) {
		Started := A_TickCount
		loop {
			this._Poll()
			if this.Closed || IsAnswered.Call() || A_TickCount - Started >= WaitMs
				return
			DllCall("Kernel32\Sleep", "UInt", 1)
		}
	}

	/** Ends the host; what was still asked gets no answer. */
	Close() {
		if this.Closed
			return
		this.Closed := true
		TimerCancelNextTick(this.PollFn)
		if this.Pipe != -1
			DllCall("Kernel32\CloseHandle", "Ptr", this.Pipe)
		this.Pipe := -1
		this.Outgoing := [], this.Awaited := [], this.Incoming := Buffer(0)
		this.PollFn := 0
		this.Task.terminate()
		this.Task := 0
	}

	; The host can answer no more: it is closed, then its owner is told why (an Error).
	_Fail(Failure) {
		if this.Closed
			return
		OnFailed := this.OnFailed
		this.Close()
		OnFailed.Call(Failure.Message)
	}

	; The process ended by itself.
	_Ended(ExitCode, *) {
		this._Fail(Error("its process ended with code " . ExitCode))
	}

	_Arm() {
		TimerArmOneShotMs(this.PollFn, this.PollMs)
	}

	; One turn: the connection, then what is left to write, then the answers that came.
	_Poll() {
		if this.Closed
			return
		try {
			if this.Pipe == -1 && !this._Connect() {
				if A_TickCount - this.Started > this.StartTimeoutMs
					return this._Fail(Error("its pipe did not open in time"))
				return this._Arm()
			}
			this._Write()
			this._Read()
		} catch as Err
			return this._Fail(Err)
		if this.Closed || !this.Awaited.Length
			return
		if A_TickCount - this.Awaited[1].Asked > this.AnswerTimeoutMs
			return this._Fail(Error("it did not answer in time"))
		this._Arm()
	}

	; Opens the pipe once the host serves it; false while it does not yet.
	_Connect() {
		static GENERIC_READ_WRITE := 0xC0000000, OPEN_EXISTING := 3
		; The server may know who asks, never act in their name (SECURITY_ANONYMOUS).
		static SECURITY_SQOS_PRESENT := 0x00100000 ; system-api: a flag of CreateFileW
		static ERROR_FILE_NOT_FOUND := 2, ERROR_PIPE_BUSY := 231, PIPE_NOWAIT := 1
		Handle := DllCall("Kernel32\CreateFileW", "Str", this.PipePath, "UInt", GENERIC_READ_WRITE, "UInt", 0,
			"Ptr", 0, "UInt", OPEN_EXISTING, "UInt", SECURITY_SQOS_PRESENT, "Ptr", 0, "Ptr")
		if Handle == -1 {
			if A_LastError == ERROR_FILE_NOT_FOUND || A_LastError == ERROR_PIPE_BUSY
				return false
			throw OSError(A_LastError)
		}
		this.Pipe := Handle
		Server := 0
		if !DllCall("Kernel32\GetNamedPipeServerProcessId", "Ptr", Handle, "UInt*", &Server, "Int")
			throw OSError(A_LastError)
		if Server != this.Task.processId()
			throw Error("another program serves its pipe")
		; Without blocking: a host busy loading words must never hold the keyboard thread.
		if !DllCall("Kernel32\SetNamedPipeHandleState", "Ptr", Handle, "UInt*", PIPE_NOWAIT, "Ptr", 0, "Ptr", 0, "Int")
			throw OSError(A_LastError)
		return true
	}

	; Writes the requests waiting, as much as the pipe takes now.
	_Write() {
		PreviousCritical := Critical("On")
		try {
			while this.Outgoing.Length {
				Next := this.Outgoing[1]
				Written := 0
				if !DllCall("Kernel32\WriteFile", "Ptr", this.Pipe, "Ptr", Next.Bytes.Ptr + Next.At,
						"UInt", Next.Size - Next.At, "UInt*", &Written, "Ptr", 0, "Int")
					throw OSError(A_LastError)
				Next.At += Written
				if Next.At < Next.Size
					return
				this.Outgoing.RemoveAt(1)
			}
		} finally Critical(PreviousCritical)
	}

	; Reads what came and gives each whole line to the request it answers.
	_Read() {
		Available := 0
		if !DllCall("Kernel32\PeekNamedPipe", "Ptr", this.Pipe, "Ptr", 0, "UInt", 0, "Ptr", 0, "UInt*", &Available,
				"Ptr", 0, "Int")
			throw OSError(A_LastError)
		if !Available
			return
		Held := this.Incoming.Size
		Grown := Buffer(Held + Available)
		if Held
			DllCall("Kernel32\RtlMoveMemory", "Ptr", Grown, "Ptr", this.Incoming, "UPtr", Held)
		Got := 0
		if !DllCall("Kernel32\ReadFile", "Ptr", this.Pipe, "Ptr", Grown.Ptr + Held, "UInt", Available, "UInt*", &Got,
				"Ptr", 0, "Int")
			throw OSError(A_LastError)
		At := Grown.Ptr, End := At + Held + Got
		Lines := []
		; An answer may hold every word learned: its end is found by the C library, not a character at a time.
		while At < End && (Stop := DllCall("msvcrt\memchr", "Ptr", At, "Int", 10, "UPtr", End - At, "Cdecl Ptr")) {
			Lines.Push(StrGet(At, Stop - At, "UTF-8"))
			At := Stop + 1
		}
		this.Incoming := Buffer(End - At)
		if End > At
			DllCall("Kernel32\RtlMoveMemory", "Ptr", this.Incoming, "Ptr", At, "UPtr", End - At)
		for Line in Lines {
			if this.Closed
				return
			if !this.Awaited.Length
				throw Error("it answered a request nobody asked")
			OnAnswer := this.Awaited.RemoveAt(1).OnAnswer
			; What is done with an answer is not the host's: its failure never ends the host.
			try OnAnswer.Call(WordsHost_Answer(Line))
			catch as Err
				LoggerError("Dictionary", "An answer of the word engine could not be used: {1}.", Err.Message)
		}
	}
}

/**
 * A text as a field of a request.
 * @param {String} Text
 * @returns {String}
 */
WordsHost_Escape(Text) {
	return StrReplace(StrReplace(StrReplace(Text, "\", "\\"), "`t", "\t"), "`n", "\n")
}

/**
 * A field of an answer as the text it stands for.
 * @param {String} Field
 * @returns {String}
 */
WordsHost_Unescape(Field) {
	Out := ""
	; Between two written backslashes, a lone one starts a tab or a line break.
	for Index, Part in StrSplit(Field, "\\")
		Out .= (Index > 1 ? "\" : "") . StrReplace(StrReplace(Part, "\t", "`t"), "\n", "`n")
	return Out
}

/**
 * An answer line: « ok », « none », or « refused » for anything the engine could not answer.
 * @param {String} Line
 * @returns {Object} { Kind, Fields }
 */
WordsHost_Answer(Line) {
	Fields := StrSplit(Line, "`t")
	Kind := Fields.Length ? Fields.RemoveAt(1) : ""
	for Index, Field in Fields
		Fields[Index] := WordsHost_Unescape(Field)
	return { Kind: Kind == "ok" || Kind == "none" ? Kind : "refused", Fields: Fields }
}

; Its output is not read: it answers on the pipe.
_WordsHost_Spawn(Executable, Args, OnDone) {
	return ShellRunner_SpawnTreeOwned(Executable, Args, OnDone, , , 0, false)
}

; A name no other program can know: a GUID, in the letters the host admits.
_WordsHost_Unique() {
	Guid := Buffer(16)
	Code := DllCall("ole32\CoCreateGuid", "Ptr", Guid, "Int")
	if Code != 0
		throw OSError(Code)
	Out := ""
	loop Guid.Size
		Out .= Format("{:02x}", NumGet(Guid, A_Index - 1, "UChar"))
	return Out
}

; dictionary/engine/learned_words_window.ahk

; ==============================================================================
; MODULE: Learned Words Window (Windows)
; DESCRIPTION:
; Hosts the shared page of the learned words (_shared/ui/learned_words) on WebView2: the
; words the computer learned, one added, one forgotten, all of them forgotten, and their
; export. The twin of _shared/dictionary/engine/learned_session.lua, over the same vectors
; (_shared/tests/corpus/dictionary/learned_session_vectors.json).
;
; FEATURES & RATIONALE:
; 1. Every answer is the whole state, so the page never shows a word that is gone.
; 2. The export is plain text, in the format the Android keyboard reads: a word, a tab,
;    the times it was typed. Nothing else leaves the program.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\learned_words.ahk

; How an export ended.
global LEARNED_WORDS_SAVED := "saved"
global LEARNED_WORDS_CANCELLED := "cancelled"
global LEARNED_WORDS_FAILED := "failed"

/**
 * The page contract of one window of the learned words.
 */
class LearnedWordsSession {
	static Sequence := 0
	Closed := false

	/**
	 * @param {Map} Ports Limits (constants.toml [learned]); Learning () → Boolean, whether
	 *   words are being learned; Export (Text) → one of the LEARNED_WORDS_ endings.
	 */
	__New(Ports) {
		for Name in ["Learning", "Export"]
			if !HasMethod(Ports[Name], "Call")
				throw TypeError("The learned words page needs its " . Name . " port.")
		LearnedWordsSession.Sequence += 1
		this.Token := "learned-words-" . LearnedWordsSession.Sequence
		this.Ports := Ports
	}

	/**
	 * Handles one page message.
	 * @param {String|Map} Message "ready", or { action, session, word? }.
	 * @returns {Map} { reply: the page's next state as JSON or "", close: whether the window closes }.
	 */
	Handle(Message) {
		Ignored := Map("reply", "", "close", false)
		if this.Closed
			return Ignored
		if Message is String
			return Message == "ready" ? this.Reply() : Ignored
		if !(Message is Map)
			return Ignored
		Action := Message.Get("action", ""), Token := Message.Get("session", "")
		; A page that never received its token may still close.
		if Action == "cancel" && (Token == this.Token || Token == "") {
			this.Closed := true
			return Map("reply", "", "close", true)
		}
		if Token !== this.Token
			return Ignored
		if Action == "forget_all"
			return this.Reply(LearnedWords_ForgetAll() ? "forgotten_all" : "forget_failed")
		if Action == "export"
			return this.Export()
		Word := Message.Get("word", 0)
		if !(Word is String) || !LearnedWords_IsReady()
			return Ignored
		if Action == "add"
			return this.Reply(this.Add(Word), Word)
		if Action == "forget" && LearnedWords_Owns(Word) {
			LearnedWords_Forget(Word)
			return this.Reply("forgotten", Word)
		}
		return Ignored
	}

	; Adds a word, or names what is wrong with it.
	Add(Word) {
		Length := StrLen(Word), Limits := this.Ports["Limits"]
		if Length < Limits["shortest"]
			return "short"
		if Length > Limits["longest"]
			return "long"
		if RegExMatch(Word, "\d")
			return "digit"
		return LearnedWords_Keep(Word) ? "added" : "one_word"
	}

	; Asks where the words go and writes them there.
	Export() {
		Text := ""
		for Entry in LearnedWords_List()
			Text .= Entry.Word . "`t" . Entry.Times . "`n"
		Ending := this.Ports["Export"].Call(Text)
		if this.Closed || Ending == LEARNED_WORDS_CANCELLED
			return Map("reply", "", "close", false)
		if Ending == LEARNED_WORDS_SAVED
			LoggerInfo("Dictionary", "The learned words were exported.")
		else
			LoggerWarn("Dictionary", "The learned words could not be exported.")
		return this.Reply(Ending == LEARNED_WORDS_SAVED ? "exported" : "export_failed")
	}

	; The state the page draws, as JSON.
	Reply(Notice := "", Word := "") {
		Words := ""
		for Entry in LearnedWords_List()
			Words .= (Words == "" ? "" : ",") . "{" . this.Pair("word", Entry.Word) . "," . JsonStringLiteral("times") . ":"
				. Entry.Times . "}"
		Limits := this.Ports["Limits"]
		Json := "{" . this.Pair("session", this.Token) . "," . this.Pair("state", LearnedWords_State()) . ","
			. JsonStringLiteral("learning") . ":" . (this.Ports["Learning"].Call() ? "true" : "false") . ","
			. JsonStringLiteral("shortest") . ":" . Limits["shortest"] . "," . JsonStringLiteral("longest") . ":"
			. Limits["longest"] . "," . JsonStringLiteral("words") . ":[" . Words . "]"
		if Notice != ""
			Json .= "," . this.Pair("notice", Notice)
		if Word != ""
			Json .= "," . this.Pair("word", Word)
		return Map("reply", Json . "}", "close", false)
	}

	; One "key":"value" JSON pair.
	Pair(Key, Value) {
		return JsonStringLiteral(Key) . ":" . JsonStringLiteral(Value)
	}
}

/**
 * Opens the page of the learned words, or brings forward the one already open.
 * @param {Func} OpenFn Test seam: OpenFn(Opts) with WebViewHost.TryOpen's result.
 * @returns {Boolean} Whether a window is open.
 */
LearnedWords_OpenWindow(OpenFn := 0) {
	if !HasMethod(OpenFn, "Call")
		OpenFn := (Opts) => WebViewHost.TryOpen("learned_words", Opts)
	if !LearnedWords_IsReady() {
		LoggerWarn("Dictionary", "The learned words are not started yet: their window stays closed.")
		return false
	}
	Session := LearnedWordsSession(Map("Limits", LearnedWords_Limits(), "Learning", DictionaryLayer_IsWanted,
		"Export", (Text) => LearnedWords_ExportTo(Text)))
	LoggerInfo("Dictionary", "Opening the learned words.")
	; A configuration window opens while paused, as the editor does (EDD-1).
	Host := OpenFn.Call(Map("RunsWhilePaused", true,
		"OnReady", (ReadyHost) => LearnedWords_Deliver(ReadyHost, Session, "ready"),
		"OnMessage", (MessageHost, Message) => LearnedWords_Deliver(MessageHost, Session, Message)))
	return IsObject(Host)
}

/**
 * Hands one page message to its session and carries out the answer.
 * @param {Object} Host The window's WebViewHost.
 * @param {LearnedWordsSession} Session
 * @param {String|Map} Message
 */
LearnedWords_Deliver(Host, Session, Message) {
	Result := Session.Handle(Message)
	if Result["close"] {
		Host.Close()
		return
	}
	if Result["reply"] != ""
		Host.Eval("window.receiveLearnedWords(" . Result["reply"] . ")")
}

/**
 * Asks for a file and writes the words there.
 * @param {String} Text
 * @param {Func} SelectFn Test seam: Ui_FileSelect.
 * @returns {String} One of the LEARNED_WORDS_ endings.
 */
LearnedWords_ExportTo(Text, SelectFn := Ui_FileSelect) {
	Path := SelectFn.Call("S16", A_MyDocuments . "\" . LearnedWords_Limits()["export_file"], t("learned_words.export"), "(*.txt)")
	if Path == ""
		return LEARNED_WORDS_CANCELLED
	return FSWrite(Path, Text) ? LEARNED_WORDS_SAVED : LEARNED_WORDS_FAILED
}

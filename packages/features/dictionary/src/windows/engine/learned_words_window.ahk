; dictionary/engine/learned_words_window.ahk

; ==============================================================================
; MODULE: Learned Words Window (Windows)
; DESCRIPTION:
; Hosts the shared page of the learned words (_shared/ui/learned_words) on WebView2: the
; words the computer learned, one added, one forgotten, all of them forgotten, those
; never to propose, and their file, written or brought by the user. The twin of _shared/dictionary/engine/learned_session.lua, over the same vectors
; (_shared/tests/corpus/dictionary/learned_session_vectors.json).
;
; FEATURES & RATIONALE:
; 1. Every answer is the whole state, so the page never shows a word that is gone.
; 2. The file is the one the phones read and write too (learned_share.lua). Nothing else
;    leaves the program, and a file brought is merged, never put in its place.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\learned_words.ahk

/**
 * The page contract of one window of the learned words.
 */
class LearnedWordsSession {
	static Sequence := 0
	Closed := false

	/**
	 * @param {Map} Ports Limits (constants.toml [learned]); Learning () → Boolean, whether
	 *   words are being learned; Export (Text) → whether they were written, or "" when no file was chosen;
	 *   Import () → { Result, Text }: "read" with the text, "" when no file was chosen, or why it cannot be read.
	 */
	__New(Ports) {
		for Name in ["Learning", "Export", "Import"]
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
		if !LearnedWords_IsReady()
			return Ignored
		if Action == "import"
			return this.Import()
		Word := Message.Get("word", 0)
		if !(Word is String)
			return Ignored
		if Action == "add"
			return this.Reply(this.Take(Word, LearnedWords_Keep, "added"), Word)
		if Action == "ban"
			return this.Reply(this.Take(Word, LearnedWords_Ban, "banned"), Word)
		if Action == "forget" && LearnedWords_Owns(Word) {
			LearnedWords_Forget(Word)
			return this.Reply("forgotten", Word)
		}
		if Action == "allow" && this.IsNever(Word) {
			LearnedWords_Allow(Word)
			return this.Reply("allowed", Word)
		}
		return Ignored
	}

	; Adds a word or never proposes it again, by TakeFn, or names what is wrong with it.
	Take(Word, TakeFn, Done) {
		Length := StrLen(Word), Limits := this.Ports["Limits"]
		if Length < Limits["shortest"]
			return "short"
		if Length > Limits["longest"]
			return "long"
		if Written_HasDigit(Word)
			return "digit"
		return TakeFn.Call(Word) ? Done : "one_word"
	}

	; Asks where the words go and writes them there.
	Export() {
		Ending := this.Ports["Export"].Call(LearnedWords_Text())
		if this.Closed || Ending is String
			return Map("reply", "", "close", false)
		if Ending
			LoggerInfo("Dictionary", "The learned words were exported.")
		else
			LoggerWarn("Dictionary", "The learned words could not be exported.")
		return this.Reply(Ending ? "exported" : "export_failed")
	}

	; Asks for a file, merges its words and tells what it brought.
	Import() {
		File_ := this.Ports["Import"].Call()
		if this.Closed || File_.Result == ""
			return Map("reply", "", "close", false)
		if File_.Result != "read" {
			LoggerWarn("Dictionary", "The file of words could not be read: {1}.", File_.Result)
			return this.Reply("import_" . File_.Result)
		}
		Brought := LearnedWords_Bring(File_.Text)
		return Brought.Refusal == "" ? this.Reply("imported", , Brought) : this.Reply("import_" . Brought.Refusal)
	}

	; Whether a word is one of those never to propose.
	IsNever(Word) {
		for Entry in LearnedWords_Never()
			if Entry.Word == Word
				return true
		return false
	}

	; The state the page draws, as JSON; Brought is what a file brought, 0 for no file.
	Reply(Notice := "", Word := "", Brought := 0) {
		Words := ""
		for Entry in LearnedWords_List()
			Words .= (Words == "" ? "" : ",") . "{" . this.Pair("word", Entry.Word) . "," . JsonStringLiteral("times") . ":"
				. Entry.Times . "}"
		Never := ""
		for Entry in LearnedWords_Never()
			Never .= (Never == "" ? "" : ",") . JsonStringLiteral(Entry.Word)
		Limits := this.Ports["Limits"]
		Json := "{" . this.Pair("session", this.Token) . "," . this.Pair("state", LearnedWords_State()) . ","
			. JsonStringLiteral("learning") . ":" . (this.Ports["Learning"].Call() ? "true" : "false") . ","
			. JsonStringLiteral("shortest") . ":" . Limits["shortest"] . "," . JsonStringLiteral("longest") . ":"
			. Limits["longest"] . "," . JsonStringLiteral("words") . ":[" . Words . "],"
			. JsonStringLiteral("never") . ":[" . Never . "]"
		if Notice != ""
			Json .= "," . this.Pair("notice", Notice)
		if Word != ""
			Json .= "," . this.Pair("word", Word)
		if IsObject(Brought)
			Json .= "," . JsonStringLiteral("brought") . ":{" . JsonStringLiteral("added") . ":" . Brought.Added . ","
				. JsonStringLiteral("raised") . ":" . Brought.Raised . "," . JsonStringLiteral("never") . ":" . Brought.Never . ","
				. JsonStringLiteral("known") . ":" . Brought.Known . "," . JsonStringLiteral("refused") . ":" . Brought.Refused . ","
				. JsonStringLiteral("full") . ":" . Brought.Full . "}"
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
	Session := LearnedWordsSession(Map("Limits", LearnedWords_Limits(), "Learning", DictionaryLayer_IsLearning,
		"Export", (Text) => LearnedWords_ExportTo(Text), "Import", () => LearnedWords_ImportFrom()))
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
 * @returns {Boolean|String} Whether the words were written, "" when no file was chosen.
 */
LearnedWords_ExportTo(Text, SelectFn := Ui_FileSelect) {
	Path := SelectFn.Call("S16", A_MyDocuments . "\" . LearnedWords_Limits()["export_file"], t("learned_words.export"), "(*.txt)")
	if Path == ""
		return ""
	return FSWrite(Path, Text) ? true : false
}

/**
 * Asks for a file of words and reads it.
 * @param {Func} SelectFn Test seam: Ui_FileSelect.
 * @returns {Object} { Result, Text }: "read" with the text, "" when no file was chosen, "too_big", "not_text" or "failed".
 */
LearnedWords_ImportFrom(SelectFn := Ui_FileSelect) {
	static EXISTING_FILE := 1 + 2
	Path := SelectFn.Call(EXISTING_FILE, "", t("learned_words.import"), "(*.txt)")
	if Path == ""
		return { Result: "", Text: "" }
	Most := LearnedWords_Limits()["import_most_bytes"], Size := FSSize(Path)
	if Size is Integer && Size > Most
		return { Result: "too_big", Text: "" }
	Text := FSReadUtf8ExactBounded(Path, Most)
	if Text is String
		return { Result: "read", Text: Text }
	; The strict read says no more than no: a file that opens is one with another encoding.
	File_ := FSOpenRead(Path)
	if !IsObject(File_)
		return { Result: "failed", Text: "" }
	File_.Close()
	return { Result: "not_text", Text: "" }
}

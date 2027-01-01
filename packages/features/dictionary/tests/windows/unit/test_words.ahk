; tests/unit/dictionary/test_words.ahk

; ==============================================================================
; MODULE: Words In Context on Windows
; DESCRIPTION:
; dictionary/engine/word_files.ahk and words.ahk: which files come, in what
; order, what is refused and what is deleted; then what the word engine host is
; asked as the languages change, when it is ready, what is learned and written
; down, and what a refusal or a stop leaves. The host is a list of requests this
; test answers, the downloads are files it writes.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk

; An offer whose file holds Text.
_WDT_Offer(Code, Text) {
	Bytes := Buffer(StrPut(Text, "UTF-8") - 1)
	StrPut(Text, Bytes, Bytes.Size, "UTF-8")
	Digest := CryptoSha256Bytes(Bytes)
	return { Code: Code, Url: "https://words.test/" . Code, Bytes: Bytes.Size, Sha256: Digest,
		Name: "words-" . Code . "-" . SubStr(Digest, 1, 16) . ".gz", Text: Text }
}

; The names in a folder, in order, joined.
_WDT_Names(Dir) {
	Out := []
	for Path in FSListDirectoryStrict(Dir) {
		SplitPath(Path, &Name)
		Out.Push(Name)
	}
	return Sort(_WDT_Lines(Out))
}

_WDT_Lines(List) {
	Out := ""
	for Index, Item in List
		Out .= (Index > 1 ? "`n" : "") . Item
	return Out
}

; Runs Body(Dir) with the folder of a test, then deletes it.
_WDT_InFolder(Body) {
	Dir := TestLongTemp() . "\words_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Dir)
	try Body.Call(Dir)
	finally DirDelete(Dir, true)
}

TestWordFiles_ComeOnceAndChecked() {
	Check(Dir) {
		Asked := [], Arrived := []
		French := _WDT_Offer("fr", "les mots"), English := _WDT_Offer("en", "the words")
		Files := WordFiles(Dir . "\words", [English, French], (Code) => Arrived.Push(Code),
			(Url, Path, Bytes, OnDone) => Asked.Push({ Url: Url, Path: Path, Bytes: Bytes, OnDone: OnDone }),
			(Fn) => 0)
		Files.Sync(["fr", "en"])
		Files.Sync(["fr", "en"])
		AssertEqual(1, Asked.Length, "one file at a time, and never twice the same")
		AssertEqual("https://words.test/fr " . French.Bytes, Asked[1].Url . " " . Asked[1].Bytes, "the first language chosen first")
		AssertEqual("", Files.Stored("fr"), "a file that comes is not a file in place")
		FileAppend("les maux", Asked[1].Path, "UTF-8-RAW")
		Asked[1].OnDone.Call(true)
		AssertEqual("", _WDT_Names(Dir . "\words"), "a file with other bytes is deleted, not kept")
		AssertEqual(0, Arrived.Length)
		AssertEqual(2, Asked.Length, "the next language comes all the same")
		FileAppend("the words", Asked[2].Path, "UTF-8-RAW")
		Asked[2].OnDone.Call(true)
		AssertEqual(English.Name, _WDT_Names(Dir . "\words"), "the release's file is in place")
		AssertEqual("en", _WDT_Lines(Arrived))
		Files.Sync(["fr", "en"])
		AssertEqual(3, Asked.Length, "only what is missing is asked again")
		FileAppend("les", Asked[3].Path, "UTF-8-RAW")
		Asked[3].OnDone.Call(false, "no answer", true)
		AssertEqual(English.Name, _WDT_Names(Dir . "\words"), "an unfinished download leaves nothing")
	}
	_WDT_InFolder(Check)
}
Test("word files: each comes once, and only the release's own bytes are kept (windows-words)",
	TestWordFiles_ComeOnceAndChecked)

; Replays common/tests/corpus/dictionary/word_files_vectors.json, as files_refusals_contract.lua does for macOS and Linux.
TestWordFiles_SayWhatDidNotCome() {
	Document := JsonParse(FileRead(A_ScriptDir . "\..\..\common\tests\corpus\dictionary\word_files_vectors.json", "UTF-8"))
	Levels := Map("debug", "DEBUG", "info", "INFO", "warning", "WARNING", "error", "ERROR")
	Assert(Document["cases"].Length > 0, "the shared cases are read")
	Replay(Row, Dir) {
		Asked := [], Laters := [], Lines := []
		Files := WordFiles(Dir . "\words", [_WDT_Offer("fr", "les mots")], (Code) => 0,
			(Url, Path, Bytes, OnDone) => Asked.Push(OnDone), (Fn) => Laters.Push(Fn))
		LoggerSetTestSink((Line) => Lines.Push(Line))
		try {
			Files.Sync(["fr"])
			for Index, Answer in Row["answers"] {
				if Index > 1
					Laters.RemoveAt(1).Call()
				AssertEqual(Index, Asked.Length, Row["name"] . ": one try each time")
				Asked[Index].Call(false, Answer["why"], Answer.Get("offline", false), Answer.Get("status", 0))
				Assert(InStr(Lines[Lines.Length], "[" . Levels[Answer["level"]] . "]") > 0
					&& InStr(Lines[Lines.Length], Answer["told"]) > 0, Row["name"] . ": " . Lines[Lines.Length])
				AssertTrue(Files.Failed("fr"), "the menu says that they are missing")
			}
		} finally LoggerClearTestSink()
	}
	for Row in Document["cases"]
		_WDT_InFolder(Replay.Bind(Row))
}
Test("word files: what does not come is told as every computer tells it (word-files-not-yet)",
	TestWordFiles_SayWhatDidNotCome)

TestWordFiles_TheTransferSaysWhatTheServerAnswered() {
	Told := []
	_WordFiles_Follow({ WaitForResponse: (*) => true, Status: 404 }, (Answer*) => Told.Push(Answer))
	AssertEqual(1, Told.Length, "told once")
	AssertFalse(Told[1][1])
	AssertEqual("HTTP 404", Told[1][2])
	AssertFalse(Told[1][3], "a server that answers is no missing network")
	AssertEqual(404, Told[1][4], "the answer itself, not its text")
}
Test("word files: the transfer gives the answer of the server as a number (word-files-not-yet)",
	TestWordFiles_TheTransferSaysWhatTheServerAnswered)

TestWordFiles_EarlierVersionStaysUntilTheNext() {
	Check(Dir) {
		Asked := []
		French := _WDT_Offer("fr", "les mots"), English := _WDT_Offer("en", "the words")
		Earlier := "words-fr-0123456789abcdef.gz"
		FileAppend("avant", Dir . "\" . Earlier)
		FileAppend("the words", Dir . "\" . English.Name, "UTF-8-RAW")
		FileAppend("other", Dir . "\words-de-0123456789abcdef.gz")
		Files := WordFiles(Dir, [English, French], (Code) => 0,
			(Url, Path, Bytes, OnDone) => Asked.Push({ Path: Path, OnDone: OnDone }))
		Files.Sync(["fr"])
		AssertFalse(FileExist(Dir . "\" . English.Name), "a language no longer written leaves")
		AssertTrue(FileExist(Dir . "\words-de-0123456789abcdef.gz"), "a language this version does not offer is not its business")
		AssertEqual(Earlier, Files.Stored("fr"), "the earlier words stay in use")
		FileAppend("les mots", Asked[1].Path, "UTF-8-RAW")
		Asked[1].OnDone.Call(true)
		AssertEqual(French.Name, Files.Stored("fr"))
		AssertFalse(FileExist(Dir . "\" . Earlier), "the earlier words leave once the new ones are in place")
	}
	_WDT_InFolder(Check)
}
Test("word files: the words of an earlier version stay until the new ones are in place (windows-words)",
	TestWordFiles_EarlierVersionStaysUntilTheNext)

; A words owner over a host this test answers: Trial.Asked lists the requests not answered yet, as lines.
_WDT_Owner(Body, Version := "1.2.3", Prepare := 0) {
	Run(Dir) {
		Trial := { Dir: Dir, OnWait: (*) => 0, Asked: [], Hears: [], Closed: 0, Started: 0, Downloads: [], Laters: [],
			Changes: 0, Layout: "azerty", System: 0, Fail: 0, Locales: ["fr"],
			French: _WDT_Offer("fr", "les mots"), English: _WDT_Offer("en", "the words") }
		Ask(Self, Fields, OnAnswer) => (Trial.Asked.Push(_WDT_Fields(Fields)), Trial.Hears.Push(OnAnswer))
		Start(Folders, OnFailed) {
			Trial.Started += 1, Trial.Fail := OnFailed, Trial.Folders := Folders
			return { Ask: Ask, AnswerWithin: (Self, WaitMs, IsAnswered) => (Trial.OnWait.Call(WaitMs), Trial.Answered := IsAnswered.Call()), Close: (*) => (Trial.Closed += 1, Trial.Asked := [], Trial.Hears := []) }
		}
		Trial.Owner := WordsOwner({ SharedDir: "shared", DataDir: "data",
			DataFiles: ParseTomlFile(_DT_DataDir() . "\constants.toml")["words.files"], WordsDir: Dir . "\words",
			Version: Version, KeyboardFn: () => { Id: Trial.Layout, Hkl: Trial.System },
			KeysFn: (Hkl) => Map("KeyA", Hkl == 7 ? "q" : "a", "KeyS", "s"),
			HostFn: Start,
			FetchFn: (Url, Path, Bytes, OnDone) => Trial.Downloads.Push({ Path: Path, OnDone: OnDone }),
			LaterFn: (Fn) => Trial.Laters.Push(Fn), Languages: ["en", "fr"], LocalesFn: () => Trial.Locales, ChangedFn: () => (Trial.Changes += 1) })
		if Prepare
			Prepare.Call(Trial)
		Body.Call(Trial)
	}
	_WDT_InFolder(Run)
}

_WDT_Fields(Fields) {
	Out := ""
	for Index, Field in Fields
		Out .= (Index > 1 ? "|" : "") . Field
	return Out
}

; Answers a question, then the rest the engine is given once its answer was used.
_WDT_AnswerQuestion(Trial, Request, Kind := "ok", Fields := []) {
	_WDT_Answer(Trial, Request, Kind, Fields)
	_WDT_Answer(Trial, "rest")
}

; Answers the oldest request, which must be Request.
_WDT_Answer(Trial, Request, Kind := "ok", Fields := []) {
	Assert(Trial.Asked.Length > 0, "a request was expected: " . Request)
	AssertEqual(Request, Trial.Asked.RemoveAt(1))
	Trial.Hears.RemoveAt(1).Call({ Kind: Kind, Fields: Fields })
}

_WDT_Offers(Trial) {
	Out := []
	for Offer in [Trial.English, Trial.French]
		Out.Push(Offer.Code . "`t" . Offer.Url . "`t" . Offer.Bytes . "`t" . Offer.Sha256 . "`t" . Offer.Name)
	return Out
}

; Puts the words of an offer on the computer before the owner starts.
_WDT_Store(Trial, Offer) {
	DirCreate(Trial.Dir . "\words")
	FileAppend(Offer.Text, Trial.Dir . "\words\" . Offer.Name, "UTF-8-RAW")
}

; Follows French, its words here already, until the engine answers.
_WDT_Ready(Trial) {
	Trial.Owner.Follow(["fr"], [["fr"], []])
	_WDT_Answer(Trial, "open|||charset.txt|context.toml")
	_WDT_Answer(Trial, "keyboard|azerty|word_keyboards.json")
	_WDT_Answer(Trial, "offers|1.2.3|word_downloads.json", "ok", _WDT_Offers(Trial))
	_WDT_Answer(Trial, "languages|fr|")
	_WDT_Answer(Trial, "load-packed|fr|" . Trial.French.Name)
	_WDT_Answer(Trial, "languages|fr|")
	AssertTrue(Trial.Owner.IsReady(), "French is loaded: the engine answers")
	AssertEqual(0, Trial.Asked.Length)
}

TestWords_LanguagesComeThenAnswer() {
	Check(Trial) {
		Owner := Trial.Owner
		_WDT_Ready(Trial)
		AssertEqual("shared|data|" . Trial.Dir . "\words", _WDT_Fields(Trial.Folders))
		Owner.Follow(["fr"], [["fr", "en"], ["en"]])
		_WDT_Answer(Trial, "languages|fr|en")
		AssertFalse(Owner.IsReady(), "a language typed and not here is not guarded: nothing is asked meanwhile")
		AssertEqual(1, Trial.Downloads.Length, "its words come")
		FileAppend("the words", Trial.Downloads[1].Path, "UTF-8-RAW")
		Trial.Downloads[1].OnDone.Call(true)
		_WDT_Answer(Trial, "languages|fr|en")
		_WDT_Answer(Trial, "load-packed|en|" . Trial.English.Name)
		AssertTrue(Owner.IsReady(), "every language is loaded")
		_WDT_Answer(Trial, "languages|fr|en")
		Owner.Follow(["fr"], [["fr"]])
		_WDT_Answer(Trial, "unload|en")
		_WDT_Answer(Trial, "languages|fr|")
		AssertEqual(Trial.French.Name, _WDT_Names(Trial.Dir . "\words"), "English no longer written, its words left")
		AssertTrue(Owner.IsReady())
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.French))
}
Test("words: a language is downloaded, loaded, then answers; one no longer written leaves (windows-words)",
	TestWords_LanguagesComeThenAnswer)

TestWords_OffAtTheStartRedrawsNothing() {
	Check(Trial) {
		Trial.Owner.Release()
		AssertEqual(0, Trial.Changes, "nothing waited before, nothing waits now")
	}
	_WDT_Owner(Check)
}
Test("words: a layer that is off at the start leaves the menu alone (windows-words)",
	TestWords_OffAtTheStartRedrawsNothing)

TestWords_SaysWhatItWaitsFor() {
	Show(Trial) => _WDT_Lines(Trial.Owner.Waiting().Coming) . "|" . _WDT_Lines(Trial.Owner.Waiting().Missing)
	Check(Trial) {
		AssertEqual("|", Show(Trial), "nothing is wanted yet")
		Trial.Owner.Follow(["fr"], [["sv"]])
		AssertEqual("fr`nsv|", Show(Trial), "a release may offer them all until its list is read")
		_WDT_Answer(Trial, "open|||charset.txt|context.toml")
		_WDT_Answer(Trial, "keyboard|azerty|word_keyboards.json")
		_WDT_Answer(Trial, "offers|1.2.3|word_downloads.json", "ok", _WDT_Offers(Trial))
		AssertEqual("fr|sv", Show(Trial), "this version has no Swedish words")
		AssertEqual(2, Trial.Changes, "the menu was told both times")
		_WDT_Answer(Trial, "languages|fr|sv")
		Trial.Downloads[1].OnDone.Call(false, "no answer", true)
		AssertEqual(1, Trial.Downloads.Length, "nothing is asked again at once")
		AssertEqual("|sv", Show(Trial), "its words no longer come")
		AssertEqual("fr", _WDT_Lines(Trial.Owner.Waiting().Failed), "the menu says that their download failed")
		AssertEqual(3, Trial.Changes, "and is told")
		Trial.Laters[1].Call()
		AssertEqual(2, Trial.Downloads.Length, "they are asked for again later")
		FileAppend("les mots", Trial.Downloads[2].Path, "UTF-8-RAW")
		Trial.Downloads[2].OnDone.Call(true)
		_WDT_Answer(Trial, "languages|fr|sv")
		_WDT_Answer(Trial, "load-packed|fr|" . Trial.French.Name)
		AssertEqual("|sv", Show(Trial), "French answers")
		AssertEqual("", _WDT_Lines(Trial.Owner.Waiting().Failed))
		AssertEqual(5, Trial.Changes, "once its words were here, once they were loaded")
		Trial.Owner.Release()
		AssertEqual("|", Show(Trial), "a layer that is off waits for nothing")
	}
	_WDT_Owner(Check)
	Stopped(Trial) {
		_WDT_Ready(Trial)
		Trial.Owner.Follow(["fr"], [["en"]])
		_WDT_Answer(Trial, "languages|fr|en")
		Trial.Owner.Release()
		Trial.Downloads[1].OnDone.Call(false, "no answer", true)
		Trial.Laters[1].Call()
		AssertEqual(1, Trial.Downloads.Length, "a layer that is off asks for nothing more")
	}
	_WDT_Owner(Stopped, , (Trial) => _WDT_Store(Trial, Trial.French))
	Unreleased(Trial) {
		Trial.Owner.Follow(["fr"], [[]])
		AssertEqual("|fr", Show(Trial), "a build no release publishes has no words")
	}
	_WDT_Owner(Unreleased, "")
}
Test("words: the menu is told which languages wait for their words, and a failed download is asked again (computers-coming)",
	TestWords_SaysWhatItWaitsFor)

TestWords_StartOnlyForSomething() {
	Unreleased(Trial) {
		Trial.Owner.Follow(["fr"], [[]])
		AssertEqual(0, Trial.Started, "a build no release publishes, without words here, starts nothing")
		AssertFalse(Trial.Owner.IsReady())
	}
	_WDT_Owner(Unreleased, "")
	Stored(Trial) {
		Trial.Owner.Follow(["fr"], [[]])
		AssertEqual(1, Trial.Started, "words already here are used by any build")
		_WDT_Answer(Trial, "open|||charset.txt|context.toml")
		_WDT_Answer(Trial, "keyboard|azerty|word_keyboards.json")
		_WDT_Answer(Trial, "offers||word_downloads.json")
		_WDT_Answer(Trial, "languages|fr|")
		_WDT_Answer(Trial, "load-packed|fr|" . Trial.French.Name)
		AssertTrue(Trial.Owner.IsReady())
		AssertEqual(0, Trial.Downloads.Length, "and nothing is downloaded")
	}
	_WDT_Owner(Stored, "", (Trial) => _WDT_Store(Trial, Trial.French))
	Refused(Trial) {
		Trial.Owner.Follow(["fr"], [[]])
		_WDT_Answer(Trial, "open|||charset.txt|context.toml", "refused", ["why"])
		AssertEqual(1, Trial.Closed, "an engine that does not open is closed")
		AssertEqual(0, Trial.Asked.Length)
		AssertFalse(Trial.Owner.IsReady())
	}
	_WDT_Owner(Refused)
}
Test("words: the host starts only when words are here or offered (windows-words)", TestWords_StartOnlyForSomething)

TestWords_LearnsUntilTheHostEnds() {
	Check(Trial) {
		_WDT_Ready(Trial)
		Made := [], Left := []
		Judge(Before) => Trial.Owner.Correct(Before, "normal", " ", (Correction) => Made.Push(Correction),
			() => Left.Push(Before))
		Judge("il est tres")
		_WDT_AnswerQuestion(Trial, "correct|normal|il est tres| ", "ok", ["très", "4", "accent"])
		AssertEqual("très 4 accent", Made[1].Text . " " . Made[1].Erase . " " . Made[1].Kind)
		AssertEqual(0, Left.Length, "a word corrected is not left as typed")
		Judge("mot")
		_WDT_AnswerQuestion(Trial, "correct|normal|mot| ", "none")
		AssertEqual("mot", _WDT_Lines(Left), "the caller is told that the word stays")
		AssertEqual(1, Made.Length, "and nothing is corrected")
		Learned := 0
		Trial.Owner.Learn("mot", " ", () => Learned += 1)
		_WDT_Answer(Trial, "learn|mot| ")
		AssertEqual(1, Learned, "the caller is told what the engine learned")
		Trial.Owner.Learn("www.mot", ".", () => Learned += 1)
		_WDT_Answer(Trial, "learn|www.mot|.", "none")
		AssertEqual(1, Learned, "never a part of an address")
		Trial.Owner.Keep("tres")
		_WDT_Answer(Trial, "keep|tres")
		Trial.Owner.Forget("tres")
		_WDT_Answer(Trial, "forget|tres")
		Trial.Owner.Forget("")
		_WDT_Answer(Trial, "forget")
		AssertEqual(0, Trial.Asked.Length, "no word typed is asked back: they are kept sealed, elsewhere")
		Trial.Layout := "bepo"
		Judge("mot")
		_WDT_Answer(Trial, "keyboard|bepo|word_keyboards.json")
		_WDT_AnswerQuestion(Trial, "correct|normal|mot| ", "none")
		Trial.Owner.Release()
		AssertEqual(1, Trial.Closed, "the layer turned off ends the host at once")
		AssertFalse(Trial.Owner.IsReady())
		Trial.Owner.Forget("mot")
		AssertEqual(0, Trial.Asked.Length, "nothing is asked of a host that ended")
		Trial.Owner.Follow(["fr"], [[]])
		_WDT_Answer(Trial, "open|||charset.txt|context.toml")
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.French))
}
Test("words: what typing taught lasts until the host ends, and is forgotten when asked (windows-words)",
	TestWords_LearnsUntilTheHostEnds)

TestWords_FollowsTheKeyboard() {
	Check(Trial) {
		_WDT_Ready(Trial)
		Trial.Layout := "", Trial.System := 7
		Trial.Owner.Correct("mot", "normal", " ", (*) => 0, () => 0)
		_WDT_Answer(Trial, "typed-keys|word_keyboards.json|Space= |KeyA=q|KeyS=s")
		_WDT_AnswerQuestion(Trial, "correct|normal|mot| ", "ok", ["mots", "3", "neighbor"])
		Trial.Owner.Correct("mot", "normal", " ", (*) => 0, () => 0)
		_WDT_AnswerQuestion(Trial, "correct|normal|mot| ", "ok", ["mots", "3", "neighbor"])
		Trial.System := 8
		Trial.Owner.Correct("mot", "normal", " ", (*) => 0, () => 0)
		_WDT_Answer(Trial, "typed-keys|word_keyboards.json|Space= |KeyA=a|KeyS=s")
		_WDT_AnswerQuestion(Trial, "correct|normal|mot| ", "ok", ["mots", "3", "neighbor"])
		AssertEqual(0, Trial.Asked.Length)
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.French))
}
Test("words: without a layout of the driver, the keys of the system's own are told, once (words-computers-menus)",
	TestWords_FollowsTheKeyboard)

TestWords_FollowsTheChoices() {
	Choices := { Grammar: false, WordsMild: true, LearnTimes: 3 }
	Tell(Trial) {
		_WDT_Answer(Trial, "grammar|off")
		_WDT_Answer(Trial, "coarse|on|coarse_words.json")
		_WDT_Answer(Trial, "times|3")
	}
	Check(Trial) {
		_WDT_Ready(Trial)
		Trial.Owner.Configure(Choices)
		Tell(Trial)
		AssertEqual(0, Trial.Asked.Length)
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.French))
	Before(Trial) {
		Trial.Owner.Configure(Choices)
		AssertEqual(0, Trial.Asked.Length, "no host is asked yet")
		Trial.Owner.Follow(["fr"], [[]])
		_WDT_Answer(Trial, "open|||charset.txt|context.toml")
		Tell(Trial)
		_WDT_Answer(Trial, "keyboard|azerty|word_keyboards.json")
	}
	_WDT_Owner(Before, , (Trial) => _WDT_Store(Trial, Trial.French))
}
Test("words: the engine holds the user's choices, from its start and after a change (words-computers-menus)",
	TestWords_FollowsTheChoices)

TestWords_AHeldKeyWaits() {
	Check(Trial) {
		_WDT_Ready(Trial)
		Waits := []
		Trial.OnWait := (Ms) => (Waits.Push(Ms), _WDT_AnswerQuestion(Trial, "correct|normal|tres|`n", "ok", ["très", "4", "accent"]))
		Left := 0, OnLeft := () => Left += 1
		Made := Trial.Owner.CorrectNow("tres", "normal", "`n", 80, OnLeft)
		AssertEqual("très 4 accent", Made.Text . " " . Made.Erase . " " . Made.Kind)
		AssertEqual("80", _DT_Text(Waits), "the wait is the caller's")
		AssertTrue(Trial.Answered, "the host is told that the answer came: it waits no longer")
		Trial.OnWait := (*) => _WDT_AnswerQuestion(Trial, "correct|normal|mot|`n", "none")
		AssertEqual(0, Trial.Owner.CorrectNow("mot", "normal", "`n", 80, OnLeft), "nothing to correct")
		AssertEqual(1, Left, "the caller is told that the word stays")
		Trial.OnWait := (*) => 0
		AssertEqual(0, Trial.Owner.CorrectNow("tres", "normal", "`n", 80, OnLeft), "no answer in time: the key goes alone")
		AssertFalse(Trial.Answered, "the host waits as long as nothing came")
		_WDT_AnswerQuestion(Trial, "correct|normal|tres|`n", "ok", ["très", "4", "accent"])
		AssertEqual(0, Trial.Asked.Length, "an answer that comes later changes nothing")
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.French))
}
Test("words: a held key waits for its correction, no longer than it is told (words-computers-menus)",
	TestWords_AHeldKeyWaits)

TestWords_OffersAndNextWords() {
	Check(Trial) {
		_WDT_Ready(Trial)
		Heard := []
		Trial.Owner.Offer("tres", "normal", (Made) => Heard.Push(IsObject(Made) ? Made.Text : "none"))
		_WDT_AnswerQuestion(Trial, "offer|normal|tres", "ok", ["très", "4", "accent"])
		Trial.Owner.Offer("mot", "normal", (Made) => Heard.Push(IsObject(Made) ? Made.Text : "none"))
		_WDT_AnswerQuestion(Trial, "offer|normal|mot", "none")
		Trial.Owner.Next("bonne ", (Word) => Heard.Push(Word))
		_WDT_AnswerQuestion(Trial, "next|1|bonne ", "ok", ["journée"])
		Trial.Owner.Next("bonne ", (Word) => Heard.Push(Word == "" ? "none" : Word))
		_WDT_AnswerQuestion(Trial, "next|1|bonne ", "none")
		AssertEqual("très,none,journée,none", _DT_Text(Heard))
		Trial.Owner.Erased("tre")
		_WDT_Answer(Trial, "erased|tre")
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.French))
}
Test("words: offers, next words and erased letters cross to the engine (words-computers-menus)",
	TestWords_OffersAndNextWords)

TestWords_TheEngineRestsBetweenQuestions() {
	Check(Trial) {
		_WDT_Ready(Trial)
		Best := []
		Trial.Owner.Suggest("je pe", "normal", (Word) => Best.Push(Word))
		AssertEqual(1, Trial.Asked.Length, "nothing more is asked while someone waits for the answer")
		_WDT_AnswerQuestion(Trial, "suggest|normal|1|je pe", "ok", ["peux"])
		AssertEqual("peux", _WDT_Lines(Best))
		Trial.Owner.Correct("il est tres", "normal", " ", (*) => Trial.Owner.Release(), () => 0)
		_WDT_Answer(Trial, "correct|normal|il est tres| ", "ok", ["très", "4", "accent"])
		AssertEqual(1, Trial.Closed)
		AssertEqual(0, Trial.Asked.Length, "a host ended by the answer is asked nothing")
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.French))
}
Test("words: the engine frees its memory after an answer, never while one is awaited (windows-words)",
	TestWords_TheEngineRestsBetweenQuestions)

TestWords_AHostThatStops() {
	Check(Trial) {
		_WDT_Ready(Trial)
		Log := _DCL_Log(() => Trial.Fail.Call("it did not answer in time"))
		AssertContains(Log, "it did not answer in time")
		AssertFalse(Trial.Owner.IsReady(), "nothing is asked of it any more")
		AssertEqual("fr", _WDT_Lines(Trial.Owner.Waiting().Coming), "the menu says that its words come")
		Trial.Owner.Keep("tres")
		Trial.Owner.Release()
		AssertEqual(0, Trial.Asked.Length, "nothing is asked of a host that stopped")
		Trial.Owner.Follow(["fr"], [[]])
		AssertEqual(2, Trial.Started, "the next change of the settings starts another")
		Trial.Laters[1].Call()
		AssertEqual(2, Trial.Started, "the start planned finds it running")
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.French))
}
Test("words: a host that stops is asked nothing, then starts again with the settings (windows-words)",
	TestWords_AHostThatStops)

TestWords_AHostThatStopsStartsAgainAlone() {
	Check(Trial) {
		_WDT_Ready(Trial)
		Changes := Trial.Changes
		_DCL_Log(() => Trial.Fail.Call("it did not answer in time"))
		AssertEqual(1, Trial.Laters.Length, "a new start is planned, without a change of the settings")
		AssertEqual(1, Trial.Started, "never at once: a host that cannot run is not started in a loop")
		AssertEqual(Changes + 1, Trial.Changes, "the menu is told that the words come again")
		Trial.Laters[1].Call()
		AssertEqual(2, Trial.Started)
		_WDT_Answer(Trial, "open|||charset.txt|context.toml", "refused", ["no memory"])
		AssertEqual(2, Trial.Laters.Length, "an engine that does not open is asked again too")
		Trial.Owner.Release()
		Trial.Laters[2].Call()
		AssertEqual(2, Trial.Started, "nothing starts once the layer is off")
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.French))
}
Test("words: a host that stops is started again later, once, while its words are wanted (windows-words)",
	TestWords_AHostThatStopsStartsAgainAlone)

TestWords_ARefusalNeverLogsTheText() {
	Check(Trial) {
		_WDT_Ready(Trial)
		Left := []
		Refuse() {
			Trial.Owner.Correct("secret", "normal", " ", (*) => 0, () => Left.Push("secret"))
			_WDT_AnswerQuestion(Trial, "correct|normal|secret| ", "refused", ["bad text: secret"])
		}
		Log := _DCL_Log(Refuse)
		AssertContains(Log, "refused « correct »")
		AssertFalse(InStr(Log, "secret"), "the text asked about is in no log line")
		AssertEqual(0, Left.Length, "a word nobody judged is not learned")
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.French))
}
Test("words: a refusal is logged without the text (windows-words)", TestWords_ARefusalNeverLogsTheText)

TestVendorProgram_OnlyItsOwnBytes() {
	Check(Dir) {
		Ask() => VendorProgram_Verified(Dir, "tool.exe", "tool.json")
		AssertContains(Ask(), "tool.json is absent")
		FileAppend("{}", Dir . "\tool.json")
		AssertContains(Ask(), "names no executable digest")
		FileDelete(Dir . "\tool.json")
		FileAppend("program", Dir . "\tool.exe", "UTF-8-RAW")
		FileAppend('{"exe_sha256":"' . CryptoSha256Bytes(FSReadBytesStrict(Dir . "\tool.exe")) . '"}', Dir . "\tool.json")
		AssertEqual(Dir . "\tool.exe", Ask()["exe"])
		FileAppend("!", Dir . "\tool.exe", "UTF-8-RAW")
		AssertContains(Ask(), "does not match its identity")
	}
	_WDT_InFolder(Check)
}
Test("vendor program: only a program that matches its identity is offered (windows-words)",
	TestVendorProgram_OnlyItsOwnBytes)

; tests/unit/dictionary/test_learned_words.ahk

; ==============================================================================
; MODULE: Learned Words On Windows
; DESCRIPTION:
; The owner of the learned words (dictionary/engine/learned_words.ahk) answers
; _shared/tests/corpus/dictionary/learned_typing_vectors.json, which macOS and Linux
; replay too; its file is sealed for this account and kept when it cannot be read; and
; the dictionary layer teaches it, leaves the user's words alone and offers them first.
; ==============================================================================

#Requires AutoHotkey v2.0

; A computer in memory: its disk and the callback that waits for the typing to stop.
class _LWT_Computer {
	Disk := "", Status := "absent", Writes := 0, Refused := false, Pending := 0

	Ports() {
		Folder := A_ScriptDir . "\..\..\_shared\dictionary\data\"
		return { Letters: Dictionary_LoadCharset(Folder . "charset.txt"),
			Limits: ParseTomlFile(Folder . "constants.toml")["learned"],
			Day: () => 20000,
			Read: (&Status) => (Status := this.Status, this.Disk),
			Write: (Text) => this.Write(Text),
			Remove: () => this.Remove(),
			Later: (Callback, DelayMs) => (AssertEqual(3000, DelayMs), this.Pending := Callback) }
	}

	Write(Text) {
		if this.Refused
			return false
		this.Disk := Text, this.Status := "ok", this.Writes += 1
		return true
	}

	Remove() {
		if this.Refused
			return false
		this.Disk := "", this.Status := "absent"
		return true
	}

	Pause() {
		if IsObject(this.Pending)
			this.Pending.Call()
		this.Pending := 0
	}
}

; Runs Body(Computer) with the owner started over that computer, and restores it.
_LWT_With(Body, Computer := unset) {
	global _LearnedWords, _LearnedWordsForgotten, _LearnedWordsChosen
	Saved := _LearnedWords, SavedListener := _LearnedWordsForgotten, SavedChoices := _LearnedWordsChosen
	if !IsSet(Computer)
		Computer := _LWT_Computer()
	_LearnedWords := 0, _LearnedWordsForgotten := 0, _LearnedWordsChosen := { Times: 0, Hidden: Map() }
	try {
		LearnedWords_Init(Computer.Ports())
		Body.Call(Computer)
	} finally _LearnedWords := Saved, _LearnedWordsForgotten := SavedListener, _LearnedWordsChosen := SavedChoices
}

_LWT_Words() {
	Out := ""
	for Entry in LearnedWords_List()
		Out .= (Out == "" ? "" : ",") . Entry.Word . ":" . Entry.Times
	return Out
}

_LWT_Left(Step) {
	End := Step["end"], Word := Step["word"]
	LearnedWords_Learn(SubStr(Step["text"], 1, StrLen(Step["text"]) - StrLen(End) - StrLen(Word)), Word)
}

_LWT_Vectors(*) {
	Document := JsonParse(FileRead(A_ScriptDir . "\..\..\_shared\tests\corpus\dictionary\learned_typing_vectors.json", "UTF-8"))
	Constants := ParseTomlFile(A_ScriptDir . "\..\..\_shared\dictionary\data\constants.toml")
	for Case_ in Document["contexts"] {
		Before := LearnedWords_ContextOf(Case_["text"], &Starts)
		AssertEqual(Case_["before"], Before, "before « " . Case_["text"] . " »")
		AssertEqual(Case_["starts_sentence"] ? 1 : 0, Starts ? 1 : 0, "sentence « " . Case_["text"] . " »")
	}
	for Case_ in Document["judged"]
		AssertEqual(Case_[2], Written_Judged(Case_[1]), "judged « " . Case_[1] . " »")
	for Case_ in Document["digits"]
		AssertEqual(Case_[2] ? 1 : 0, Written_HasDigit(Case_[1]) ? 1 : 0, "a digit in « " . Case_[1] . " »")
	for Case_ in Document["words_files"]
		AssertEqual(Case_[4] ? 1 : 0, Written_IsWordsFile(Case_[1], Case_[2], Case_[3]) ? 1 : 0, "words of " . Case_[2] . ": " . Case_[1])
	for Index, Step in Document["steps"] {
		Label := "step " . Index
		if Step.Has("do") {
			switch Step["do"], true {
				case "left": _LWT_Left(Step)
				case "keep": AssertEqual(Step["want"] ? 1 : 0, LearnedWords_Keep(Step["value"]) ? 1 : 0, Label)
				case "forget": LearnedWords_Forget(Step["value"])
				case "forget_all": AssertTrue(LearnedWords_ForgetAll(), Label)
				default: throw Error("Unknown step: " . Step["do"])
			}
			continue
		}
		Want := Step["want"]
		switch Step["ask"], true {
			case "owns": AssertEqual(Want ? 1 : 0, LearnedWords_Owns(Step["value"]) ? 1 : 0, Label)
			case "list":
				Listed := ""
				for Entry in Want
					Listed .= (Listed == "" ? "" : ",") . Entry["word"] . ":" . Entry["times"]
				AssertEqual(Listed, _LWT_Words(), Label)
			case "ending":
				Got := LearnedWords_Ending(Step["value"], Constants)
				if !(Want is Map) {
					AssertFalse(IsObject(Got), Label)
					continue
				}
				AssertEqual(Want["output"], Got.Output, Label)
				AssertEqual(Want["suffix"], Got.Suffix, Label)
				AssertEqual(Constants["ledger"]["completion_section"], Got.Section, Label)
			default: throw Error("Unknown question: " . Step["ask"])
		}
	}
}
Test("learned words: the steps every system replays", () => _LWT_With(_LWT_Vectors))

_LWT_Twice(Word) {
	loop 2
		LearnedWords_Learn("my ", Word)
}

_LWT_WrittenOncePaused(Computer) {
	_LWT_Twice("zorblax")
	AssertEqual(0, Computer.Writes, "nothing is written while a word is typed")
	Computer.Pause()
	AssertEqual(1, Computer.Writes)
	_LWT_With((*) => AssertEqual("zorblax:2", _LWT_Words(), "read at the next start"), Computer)
}
Test("learned words: written once the typing pauses, read at the next start", () => _LWT_With(_LWT_WrittenOncePaused))

_LWT_UnreadableStays(*) {
	for Label, Change in Map("damaged", ["ok", "half a file"], "refused", ["sealed", ""]) {
		Computer := _LWT_Computer()
		Computer.Status := Change[1], Computer.Disk := Change[2]
		_LWT_With(_LWT_KeepsUnreadable.Bind(Label, Change), Computer)
	}
}
_LWT_KeepsUnreadable(Label, Change, Computer) {
	AssertEqual("unreadable", LearnedWords_State(), Label)
	_LWT_Twice("wibbly")
	Computer.Pause()
	AssertEqual(Change[2], Computer.Disk, Label . ": the file is not written over")
	AssertEqual("wibbly:2", _LWT_Words(), Label . ": the words of the session last")
	AssertTrue(LearnedWords_ForgetAll(), Label)
	AssertEqual("kept", LearnedWords_State(), Label)
	AssertEqual("absent", Computer.Status, Label)
}
Test("learned words: a file that cannot be read stays until every word is forgotten", _LWT_UnreadableStays)

_LWT_NotWritten(Computer) {
	Computer.Refused := true
	_LWT_Twice("zorblax")
	Computer.Pause()
	AssertEqual("session_only", LearnedWords_State())
	AssertFalse(LearnedWords_ForgetAll(), "a file that stays keeps its words")
	AssertTrue(LearnedWords_Owns("zorblax"))
	Computer.Refused := false
	LearnedWords_Keep("wibbly")
	Computer.Pause()
	AssertEqual("kept", LearnedWords_State())
}
Test("learned words: words that cannot be written last, and the state says so", () => _LWT_With(_LWT_NotWritten))

_LWT_Told(Computer) {
	Told := []
	LearnedWords_Follow((Word) => Told.Push(Word == "" ? "every word" : Word))
	LearnedWords_Keep("zorblax")
	LearnedWords_Keep("wibbly")
	LearnedWords_Forget("zorblax")
	Computer.Refused := true
	LearnedWords_ForgetAll()
	AssertEqual("zorblax", _DT_Text(Told), "a word kept is not forgotten, nor are those of a file that stays")
	Computer.Refused := false
	LearnedWords_ForgetAll()
	AssertEqual("every word", Told[2])
	AssertThrows(() => LearnedWords_Follow(""), "a listener is a function")
}
Test("learned words: the listener is told what the user forgets", () => _LWT_With(_LWT_Told))

TestLearnedWords_FileIsSealed() {
	Folder := A_Temp . "\ergopti-learned-" . A_ScriptHwnd . "-" . A_TickCount
	DirCreate(Folder)
	try {
		Computer := _LWT_Computer().Ports()
		Ports := LearnedWords_Ports(Computer.Limits, Computer.Letters, Folder)
		Ports.Read.Call(&Status)
		AssertEqual("absent", Status)
		AssertTrue(Ports.Write.Call("été zorblax"))
		Path := Folder . "\" . Computer.Limits["file"]
		AssertFalse(InStr(FileRead(Path, "UTF-8"), "zorblax") > 0, "no word in clear")
		AssertEqual("été zorblax", Ports.Read.Call(&Status))
		AssertEqual("ok", Status)
		FileDelete(Path)
		FileAppend("bm90IHNlYWxlZA==", Path, "UTF-8-RAW")
		Ports.Read.Call(&Status)
		AssertFalse(Status == "ok" || Status == "absent", "a file this account did not seal is refused")
		AssertTrue(Ports.Remove.Call())
		AssertFalse(FileExist(Path) != "")
		AssertTrue(Ports.Remove.Call(), "an absent file is deleted")
	} finally DirDelete(Folder, true)
}
Test("learned words: the file is sealed for this account", TestLearnedWords_FileIsSealed)

; Runs Body(Trial) in a window that may teach, or not.
_LWT_InLayer(Teaches, Body) {
	_LWT_With((*) => _DLT_With(Body, , , , Teaches))
}

; Types Text, then the word engine leaves every word it was asked about.
_LWT_TypeLeft(Trial, Text) {
	Asked := Trial.Corrections.Length
	_DLT_Type(Text)
	while ++Asked <= Trial.Corrections.Length
		Trial.Corrections[Asked].OnLeft.Call()
}

TestLearnedWords_LayerTeaches() {
	_LWT_InLayer(true, (Trial) => (
		_LWT_TypeLeft(Trial, "zorblax zorblax "),
		AssertEqual("zorblax:2", _LWT_Words()),
		AssertEqual("zorblax", LearnedWords_Ending("zorb", _DictionaryLayer.Constants).Output)))
	_LWT_InLayer(false, (Trial) => (
		_LWT_TypeLeft(Trial, "zorblax zorblax "),
		AssertEqual("", _LWT_Words(), "a private window teaches nothing")))
	_LWT_InLayer(true, (Trial) => (
		_DictionaryLayer.Choices.Correct := "off",
		_LWT_TypeLeft(Trial, "zorblax zorblax "),
		AssertEqual("zorblax:2", _LWT_Words(), "learned for the completions alone")))
	_LWT_InLayer(true, (Trial) => (
		_DictionaryLayer.Choices.Learn := false,
		_LWT_TypeLeft(Trial, "zorblax zorblax "),
		AssertEqual("", _LWT_Words(), "nothing is learned once its switch is off"),
		AssertFalse(DictionaryLayer_IsLearning(), "and the page says so")))
}
Test("learned words: the dictionary layer teaches what nothing corrects", TestLearnedWords_LayerTeaches)

TestLearnedWords_LayerLeavesOwnWords() {
	_LWT_InLayer(true, (Trial) => (
		LearnedWords_Keep("tres"),
		_DLT_Type("tres "),
		AssertEqual(0, Trial.Corrections.Length, "no correction of the user's own word is asked for")))
	_LWT_InLayer(true, (Trial) => (
		_DLT_Type("tres "),
		_DLW_Answer(Trial.Corrections[1], "très", 4),
		AssertEqual("", _LWT_Words(), "a word corrected teaches nothing"),
		HSE_UndoExpansion(HSE_Undoable, 1),
		AssertEqual("tres:2", _LWT_Words(), "a correction taken back is a word")))
	_LWT_InLayer(false, (Trial) => (
		_DLT_Type("tres "),
		_DLW_Answer(Trial.Corrections[1], "très", 4),
		HSE_UndoExpansion(HSE_Undoable, 1),
		AssertEqual("", _LWT_Words(), "nothing is kept from a private window")))
}
Test("learned words: the dictionary layer leaves the user's own words alone", TestLearnedWords_LayerLeavesOwnWords)

; A correction of the last word at Space, one held by Enter, one offered in the bubble and the word completed.
TestLearnedWords_LayerNeverProposes() {
	_LWT_InLayer(true, (Trial) => (
		LearnedWords_Bring("!très"),
		_DLT_Type("tres "),
		_DLW_Answer(Trial.Corrections[1], "très", 4),
		AssertEqual(0, _Stub_RecordedSends.Length, "nothing is typed"),
		AssertEqual("tres|" . " ", Trial.Learned[1], "the word is left as typed")))
	_LWT_InLayer(true, (Trial) => (
		LearnedWords_Bring("!très"),
		_DLT_Type("tres"),
		Trial.Made := { Text: "très", Erase: 4, Kind: "accent" },
		AssertEqual("", DictionaryLayer_EndKeySpec("`n")),
		LearnedWords_Allow("très"),
		AssertTrue(IsObject(DictionaryLayer_EndKeySpec("`n")), "allowed again")))
	_LWT_InLayer(true, (Trial) => (
		LearnedWords_Bring("!bonjour"),
		_DLT_Type("bonj"),
		_DictionaryLayer_Suggestion(_DictionaryLayer, "bonj", _PrefixInputContextGeneration, (*) => 0),
		Trial.Suggestions[Trial.Suggestions.Length].OnBest.Call("bonjour"),
		AssertEqual("", _DictionaryLayer.Suggested.Best, "no completion")))
	_LWT_InLayer(true, (Trial) => (
		_DictionaryLayer.Choices.Correct := "offer",
		LearnedWords_Bring("!très"),
		_DLT_Type("tres"),
		_DictionaryLayer_Suggestion(_DictionaryLayer, "tres", _PrefixInputContextGeneration, (*) => 0),
		Trial.Offers[Trial.Offers.Length].OnMade.Call({ Text: "très", Erase: 4, Kind: "accent" }),
		AssertEqual(1, Trial.Suggestions.Length, "the word is completed instead")))
}
Test("learned words: the dictionary layer proposes no word the user never wants", TestLearnedWords_LayerNeverProposes)

_LWT_Brought(Computer) {
	AssertEqual("", LearnedWords_Bring("# learned words, version 1`nzorblax`t9`n!machin`n").Refusal)
	AssertEqual(1, Computer.Writes, "written at once")
	AssertEqual("empty", LearnedWords_Bring("").Refusal)
	AssertEqual(1, Computer.Writes, "a refused file writes nothing")
	_LWT_With((*) => (AssertEqual("zorblax:9", _LWT_Words()), AssertFalse(LearnedWords_Proposes("le machin"))), Computer)
	LearnedWords_Keep("machin")
	AssertTrue(LearnedWords_Proposes("machin"), "the user added it")
}
Test("learned words: a file brought is kept, and read at the next start", () => _LWT_With(_LWT_Brought))

; tests/unit/dictionary/test_learned.ahk

; ==============================================================================
; MODULE: Learned Words In AutoHotkey
; DESCRIPTION:
; Replays every story of common/tests/corpus/dictionary/learned_vectors.json
; against the AutoHotkey generated from learned.lua, as
; common/tests/lua/dictionary/learned_contract.lua does for the Lua macOS and
; Linux run, so that the three drivers learn, offer and forget the same words.
; ==============================================================================

#Requires AutoHotkey v2.0

_LearnedTest_Words(Entries) {
	Words := []
	for Entry in Entries
		Words.Push(Entry.Word)
	return Words
}

; A file as the stories write it, read.
_LearnedTest_Read(Value, Document, Limits, Letters) {
	Text := StrReplace(StrReplace(StrReplace(Value, "/", "`n"), "→", "`t"), "␍", "`r")
	return LearnedShare_Read(Limits, Letters, Text, Document["usual"])
}

_LearnedTest_Do(Memory, Step, Limits, Letters, KeepDay) {
	switch Step["do"], true {
		case "learn":
			loop Step["times"]
				Learned_Learn(Memory, Limits, Letters, Step["before"], Step["word"], Step["starts_sentence"], Step["day"])
		case "restore": Learned_Restore(Memory, Letters, Step["before"], Step["word"], Step["times"], Step["day"])
		case "keep": Learned_Keep(Memory, Limits, Letters, Step["value"], KeepDay)
		case "forget": Learned_Forget(Memory, Letters, Step["value"])
		case "trim": Learned_Trim(Memory, Limits)
		case "never": Learned_NeverPropose(Memory, Step["value"])
		case "allow": LearnedShare_Allow(Memory, Letters, Step["value"])
		case "address": LearnedAddresses_Learn(Memory.Addresses, Limits.MostAddresses, Step["value"])
		case "forget_address": LearnedAddresses_Forget(Memory.Addresses, Step["value"])
		case "reload": return Learned_Load(Letters, Learned_Save(Memory))
		default: throw Error("Unknown step: " . Step["do"])
	}
	return Memory
}

_LearnedTest_Ask(Memory, Step, Limits, Letters, Document) {
	Value := Step["value"], Most := Document["most"]
	switch Step["ask"], true {
		case "starting": return Learned_Starting(Memory, Limits, Letters, Value, Most)
		case "following": return Learned_Following(Memory, Limits, Letters, Value, Most)
		case "known": return _LearnedTest_Words(Learned_Known(Memory, Limits))
		case "bring":
			File_ := _LearnedTest_Read(Value, Document, Limits, Letters)
			Brought := LearnedShare_Merge(Memory, Limits, Letters, File_, Document["keep_day"])
			return [File_.Refusal, Brought.Added, Brought.Raised, Brought.Never, Brought.Known, File_.Refused, Brought.Full]
		case "read":
			File_ := _LearnedTest_Read(Value, Document, Limits, Letters)
			return [File_.Refusal, File_.Held.WordCount, File_.Held.Never.Count, File_.Refused]
		case "ban": return [LearnedShare_Ban(Memory, Limits, Letters, Value) ? "true" : "false"]
		case "text": return [StrReplace(StrReplace(LearnedShare_Text(Memory, Letters), "`n", "/"), "`t", "→")]
		case "proposes": return [LearnedShare_Proposes(Memory, Letters, Value) ? "true" : "false"]
		case "never": return _LearnedTest_Words(LearnedShare_Never(Memory))
		case "shown": return _LearnedTest_Words(LearnedShare_Known(Memory, Limits, Letters))
		case "pairs": return _LearnedTest_Words(Learned_BestPairs(Memory))
		case "owns": return [Learned_Owns(Memory, Limits, Letters, Value) ? "true" : "false"]
		case "size": return [Memory.WordCount . " " . Memory.PairCount]
		case "save": return [StrReplace(Learned_Save(Memory), "`n", "/")]
		case "load": return [IsObject(Learned_Load(Letters, StrReplace(Value, "/", "`n"))) ? "read" : "damaged"]
		case "addresses": return LearnedAddresses_Starting(Memory.Addresses, Letters, Value, Document["domains"], Most)
		case "list_addresses": return Memory.Addresses
		case "is_address": return [LearnedAddresses_IsAddress(Value) ? "true" : "false"]
		default: throw Error("Unknown question: " . Step["ask"])
	}
}

TestLearned_Stories() {
	Document := JsonParse(FileRead(A_ScriptDir . "\..\..\common\tests\corpus\dictionary\learned_vectors.json", "UTF-8"))
	Letters := Dictionary_LoadCharset(A_ScriptDir . "\..\..\common\dictionary\data\charset.txt")
	Most := Document["limits"]
	Limits := { Times: Most["times"], Shortest: Most["shortest"], Longest: Most["longest"], MostWords: Most["most_words"],
		MostPairs: Most["most_pairs"], MostAddresses: Most["most_addresses"] }
	Compared := 0
	for Story in Document["stories"] {
		Memory := Learned_Create()
		for Index, Step in Story["steps"] {
			if !Step.Has("ask") {
				Memory := _LearnedTest_Do(Memory, Step, Limits, Letters, Document["keep_day"])
				continue
			}
			AssertEqual(_LearnedHost_Join(Step["answer"], "|"),
				_LearnedHost_Join(_LearnedTest_Ask(Memory, Step, Limits, Letters, Document), "|"),
				Story["name"] . ": step " . Index)
			Compared += 1
		}
	}
	AssertTrue(Compared > 80, "the stories were compared")
}
Test("dictionary: the stories of learned words", TestLearned_Stories)

TestLearned_FewAddresses() {
	Letters := Dictionary_LoadCharset(A_ScriptDir . "\..\..\common\dictionary\data\charset.txt")
	Known := ["anne@exemple.fr", "anais@exemple.fr", "andre@exemple.fr"]
	Offered(Most) => _LearnedHost_Join(LearnedAddresses_Starting(Known, Letters, "an", [], Most), "|")
	AssertEqual("anne@exemple.fr", Offered(1), "no more than asked, the last typed first")
	AssertEqual("anne@exemple.fr|anais@exemple.fr", Offered(2))
}
Test("dictionary: no more addresses than asked", TestLearned_FewAddresses)

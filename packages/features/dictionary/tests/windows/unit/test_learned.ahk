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

_LearnedTest_Do(Memory, Step, Limits, Letters, KeepDay) {
	switch Step["do"], true {
		case "learn":
			loop Step["times"]
				Learned_Learn(Memory, Limits, Letters, Step["before"], Step["word"], Step["starts_sentence"], Step["day"])
		case "restore": Learned_Restore(Memory, Letters, Step["before"], Step["word"], Step["times"], Step["day"])
		case "keep": Learned_Keep(Memory, Limits, Letters, Step["value"], KeepDay)
		case "forget": Learned_Forget(Memory, Letters, Step["value"])
		case "trim": Learned_Trim(Memory, Limits)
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

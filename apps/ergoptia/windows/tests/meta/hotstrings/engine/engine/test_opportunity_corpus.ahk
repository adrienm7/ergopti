; tests/meta/hotstrings/engine/engine/test_opportunity_corpus.ahk

; ==============================================================================
; MODULE: Missed Hotstring Opportunity Corpus (hotstring-reminder)
; DESCRIPTION:
; Replays _shared/tests/corpus/hotstrings/opportunity_vectors.json, the cases
; macOS and Linux replay through the shared matcher, through the AutoHotkey
; port: which trigger a text typed by hand could have been typed with, and how
; much of the line it covers. The index is built one entry at a time and in one
; go: slicing must not change it.
; ==============================================================================

#Requires AutoHotkey v2.0

_CHO_Corpus() {
	static Corpus := JsonParse(FileRead(A_ScriptDir
		. "\..\..\_shared\tests\corpus\hotstrings\opportunity_vectors.json", "UTF-8"))
	return Corpus
}

_CHO_Entries() {
	Entries := []
	for Row in _CHO_Corpus()["entries"]
		Entries.Push({ Trigger: Row["trigger"], Output: Row["output"], Mode: Row["mode"],
			OneChar: StrLen(RTrim(Row["trigger"], Chr(0x2605))) == 1, Priority: Row["priority"], Seq: Row["seq"],
			IsPrivate: Row.Get("is_private", false), Opaque: Row.Get("opaque", false),
			Conflicts: Row.Get("conflicts", []) })
	return Entries
}

_CHO_Index(Rows) {
	Job := HotstringOpportunity_NewBuild(_CHO_Entries(), _CHO_Corpus()["min_saved_chars"],
		_CHO_Corpus()["max_closing_marks"])
	while !HotstringOpportunity_BuildStep(Job, Rows)
		continue
	return Job.Index
}

_CHO_Blocked(Vector, Entry) {
	for Blocked in Vector.Get("blocked_languages", [])
		for Language in Entry.Conflicts
			if (Language == Blocked)
				return true
	return false
}

_CHO_Replay(Rows) {
	Index := _CHO_Index(Rows)
	AssertTrue(_CHO_Corpus()["cases"].Length > 0, "the corpus is read")
	for Vector in _CHO_Corpus()["cases"] {
		Name := Vector["name"]
		Found := HotstringOpportunity_Find(Index, Vector["buffer"], Vector["hand_typed"],
			Vector["start_is_boundary"], _CHO_Blocked.Bind(Vector))
		Expected := Vector["expected"]
		if !(Expected is Map) {
			AssertFalse(IsObject(Found), Name . ": nothing is offered")
			continue
		}
		AssertTrue(IsObject(Found), Name . ": a trigger is offered")
		AssertEqual(Expected["trigger"], Found.Trigger, Name . ": the trigger")
		AssertEqual(Expected["typed"], Found.Typed, Name . ": the typed text")
		AssertEqual(Expected["erase"], Found.Erase, Name . ": the characters it covers")
		AssertEqual(Expected["erase"], _TextCodepointLength(Found.Typed . Found.Tail), Name . ": the text and its tail")
		AssertEqual(Expected["erasable"] ? true : false, Found.Erasable, Name . ": whether it may be erased")
	}
}

Test("hotstrings: a text typed by hand names its trigger as on macOS and Linux (hotstring-reminder)",
	() => _CHO_Replay(1000))
Test("hotstrings: the reminder index is the same built one entry per turn (hotstring-reminder)",
	() => _CHO_Replay(1))

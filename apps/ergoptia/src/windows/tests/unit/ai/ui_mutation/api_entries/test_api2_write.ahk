; tests/unit/ai/ui_mutation/test_api2_write.ahk

; ==============================================================================
; MODULE: API Entries Writing Tests
; DESCRIPTION:
; What api_entries.json is written as: which rows the writer may replace, the
; exact text of the file, how keys are encrypted, and that a refused or failed
; write leaves the previous file as it was.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Owned contents =======
; =================================
; =================================

_AP2W_FieldsOwned() {
	AssertEqual(true, _LLM_Menu_ApiEntriesFieldsOwned(AP2_Entry()), "the six fields")
	AssertEqual(false, _LLM_Menu_ApiEntriesFieldsOwned("entry"), "no map")
	for Field in ["Extra", "Ids", "xId", "id", "Model2", "xModel", 5, {}]
		AssertEqual(false, _LLM_Menu_ApiEntriesFieldsOwned(AP2_Entry("a", Map(Field, "text"))),
			"unknown field " . A_Index)
	AssertEqual(false, _LLM_Menu_ApiEntriesFieldsOwned(AP2_Entry("a", Map("Token", "a`nb"))), "an unsafe field")
	Missing := AP2_Entry()
	Missing.Delete("Model")
	AssertEqual(false, _LLM_Menu_ApiEntriesFieldsOwned(Missing), "a missing field")
}
Test("api2 write: only entries of exactly the six known fields are owned", _AP2W_FieldsOwned)

_AP2W_SourceOwned() {
	A := _AP2L_Row("a"), B := _AP2L_Row("b")
	for Sample in [["[]", true], ["[" . A . "," . B . "]", true], ["[", false], ["{}", false], ["5", false],
			["[" . A . "," . A . "]", false], ["[" . A . "," . _AP2L_Row("b", Map("Model", "5")) . "]", false],
			["[" . A . "," . SubStr(B, 1, -1) . ',"Future":"x"}]', false]]
		AssertEqual(Sample[2], _LLM_Menu_ApiSourceOwned(Sample[1]), "source " . A_Index)
}
Test("api2 write: a file with unknown, repeated or unreadable rows is not replaced", _AP2W_SourceOwned)





; ================================
; ================================
; ======= 2/ Text and keys =======
; ================================
; ================================

_AP2W_State(Entries, Retired := unset) {
	State := Map("api_entries", Entries)
	if IsSet(Retired)
		State["api_entries_retired"] := Retired
	return State
}

_AP2W_ExactText() {
	Sealed := _LMT_StableEncryptToken("key"), Asked := []
	Encrypt := (Token) => (Asked.Push(Token), Sealed)
	Entries := [AP2_Entry("a", Map("Name", 'Say "hi" \ é')), AP2_Entry("b", Map("Token", ""))]
	First := '{"Id":"a","Name":"Say \"hi\" \\ é","Provider":"openai","BaseUrl":"https://a.invalid/v1","Token":"'
		. JsonStringContents(Sealed) . '","Model":"model-a"}'
	Second := '{"Id":"b","Name":"Stored b","Provider":"openai","BaseUrl":"https://b.invalid/v1","Token":"","Model":"model-b"}'
	Old := '{"Id":"old","Name":"Stored \"old\"","Provider":"gone","BaseUrl":"https://old.invalid/v1","Token":"token-old","Model":"model-old"}'
	Retired := [AP2_Entry("old", Map("Provider", "gone", "Name", 'Stored "old"'))]
	Separator := ",`n  "
	AssertEqual("[" . First . Separator . Second . "]", _LLM_Menu_SerializeApiEntries(_AP2W_State(Entries), Encrypt))
	AP2_AssertList(["token-a"], Asked, "an empty key is not encrypted")
	AssertEqual("token-a", Entries[1]["Token"], "the live key stays readable")
	AssertEqual("[" . First . Separator . Second . Separator . Old . "]",
		_LLM_Menu_SerializeApiEntries(_AP2W_State(Entries, Retired), Encrypt), "kept rows follow, key untouched")
	AssertEqual("[" . Old . "]", _LLM_Menu_SerializeApiEntries(_AP2W_State([], Retired), Encrypt))
	AssertEqual("[]", _LLM_Menu_SerializeApiEntries(_AP2W_State([]), Encrypt), "no entry")
}
Test("api2 write: the file text is exact, with kept rows last", _AP2W_ExactText)

_AP2W_DefaultEncryption() {
	Image := _LLM_Menu_SerializeApiEntries(_AP2W_State([AP2_Entry("a")]))
	AssertTrue(Image is String, "an image")
	Token := JsonParse(Image)[1]["Token"]
	AssertTrue(LLM_ApiToken_IsValidEnvelope(Token), "the key is written encrypted")
	AssertEqual("token-a", LLM_ApiToken_Decrypt(Token), "and reads back")
}
Test("api2 write: keys are encrypted without a given encryptor", _AP2W_DefaultEncryption)

_AP2W_SerializerRefusals() {
	Encrypt := (*) => _LMT_StableEncryptToken("key")
	Foreign := AP2_Entry("a", Map("Future", "x"))
	for State in ["none", Map(), Map("api_entries", "none"), _AP2W_State([Foreign]),
			_AP2W_State([], "none"), _AP2W_State([], [Foreign]),
			_AP2W_State([AP2_Entry("b"), AP2_Entry("a")], [AP2_Entry("a")])]
		AssertEqual(false, _LLM_Menu_SerializeApiEntries(State, Encrypt), "state " . A_Index)
	AssertTrue(_LLM_Menu_SerializeApiEntries(_AP2W_State([AP2_Entry("a")], [AP2_Entry("A")]), Encrypt) is String,
		"a kept id that differs by letter case is another entry")
}
Test("api2 write: a state that cannot be written losslessly is refused", _AP2W_SerializerRefusals)

_AP2W_EncryptionRefusals() {
	AP2_Run(Body)
	Body(World) {
		State := _AP2W_State([AP2_Entry("a")])
		AssertEqual(false, _LLM_Menu_SerializeApiEntries(State, Refuse), "an encryptor that throws")
		AssertEqual(false, _LLM_Menu_SerializeApiEntries(State, (Token) => Token), "a readable key")
		AssertEqual(false, _LLM_Menu_SerializeApiEntries(State, (*) => 5), "no text")
		AP2_AssertList(["ERROR API-token encryption raised: locked.",
			"ERROR API-entry serialization refused an unencrypted token.",
			"ERROR API-entry serialization refused an unencrypted token."], World.Lines, "the log")
	}
	Refuse(*) {
		throw Error("locked")
	}
}
Test("api2 write: a key that is not encrypted is never written", _AP2W_EncryptionRefusals)





; =========================
; =========================
; ======= 3/ Saving =======
; =========================
; =========================

; Runs Body(World, Path) with a private configuration folder and one entry
; without key, so the file text is known.
_AP2W_WithFolder(Body) {
	AP2_WithFolder((Dir) => AP2_Run(Wired.Bind(Dir)))
	Wired(Dir, World) {
		global ConfigurationFile, _LLM_Menu
		ConfigurationFile := Dir . "\nested\config.toml"
		_LLM_Menu["api_entries"] := [AP2_Entry("live", Map("Token", ""))]
		Body.Call(World, Dir . "\nested\api_entries.json")
	}
}

_AP2W_Image(Id) {
	return "[" . _AP2L_Row(Id, Map("Token", '""')) . "]"
}

_AP2W_GivenWriter() {
	_AP2W_WithFolder(Body)
	Body(World, Path) {
		global ConfigurationFile
		Given := _AP2W_State([AP2_Entry("given", Map("Token", ""))])
		Written := []
		Critical("On")
		Before := A_IsCritical
		Saved := _LLM_Menu_PersistApiEntries(Given, Write)
		After := A_IsCritical
		Critical("Off")
		AssertEqual(true, Saved)
		AssertEqual(Before, After, "the caller's interruptibility is put back")
		AP2_AssertList([Path, _AP2W_Image("given"), 0], Written, "the path, the text, and interruptible")
		AssertEqual(true, _LLM_Menu_PersistApiEntries(0, Write))
		AssertEqual(_AP2W_Image("live"), Written[5], "the live menu without a given state")
		AssertFalse(FileExist(Path), "a given writer replaces the file write")
		ConfigurationFile := ""
		AssertEqual(false, _LLM_Menu_PersistApiEntries(Given, Write), "no configuration path")
		AssertEqual(false, _LLM_Menu_PersistApiEntriesNonCritical(Given, Write), "nor without the wrapper")
		ConfigurationFile := A_Temp . "\config.toml"
		AssertEqual(false, _LLM_Menu_PersistApiEntries(Map(), Write), "no entry list")
		AssertEqual(6, Written.Length, "a refused save writes nothing")
		AssertEqual(0, World.Lines.Length)
		Write(File, Text) {
			Written.Push(File, Text, A_IsCritical)
			return 1
		}
	}
}
Test("api2 write: a given writer receives the path and text", _AP2W_GivenWriter)

_AP2W_WriterRefusals() {
	_AP2W_WithFolder(Body)
	Body(World, Path) {
		Prefix := "ERROR Failed to persist API entries to '" . Path . "': "
		for Answer in [0, 2, "1", ""]
			AssertEqual(false, _LLM_Menu_PersistApiEntries(0, Reply.Bind(Answer)), "answer " . A_Index)
		AssertEqual(false, _LLM_Menu_PersistApiEntries(0, Refuse), "a writer that throws")
		Refused := Prefix . "the writer refused the image."
		AP2_AssertList([Refused, Refused, Refused, Refused, Prefix . "disk full"], World.Lines, "the log")
	}
	Reply(Answer, *) {
		return Answer
	}
	Refuse(*) {
		throw Error("disk full")
	}
}
Test("api2 write: only the writer's exact success counts", _AP2W_WriterRefusals)

_AP2W_WritesTheFile() {
	_AP2W_WithFolder(Body)
	Body(World, Path) {
		SplitPath(Path, , &Folder)
		AssertEqual(true, _LLM_Menu_PersistApiEntries(), "the folder is created")
		AssertEqual(_AP2W_Image("live"), FSReadUtf8Exact(Path))
		AssertFalse(FileExist(Path . ".tmp"), "no stage file stays")
		AssertEqual(true, _LLM_Menu_PersistApiEntries(_AP2W_State([])), "an existing file is replaced")
		AssertEqual("[]", FSReadUtf8Exact(Path))
		AssertEqual(0, World.Lines.Length)
	}
}
Test("api2 write: the file is written whole, creating its folder", _AP2W_WritesTheFile)

_AP2W_FailedStages() {
	_AP2W_WithFolder(Body)
	Body(World, Path) {
		AssertEqual(true, _LLM_Menu_PersistApiEntries(_AP2W_State([])), "the previous file")
		Expected := []
		for Sample in [
			[FSWriteDurable, "API-entry stage write was incomplete"],
			[FSUtf8ExactMatches, "API-entry stage bytes did not verify"],
			[FSAtomicMoveReplace, "API-entry stage could not be published"]
		] {
			World.Stub(Sample[1], (*) => false)
			try AssertEqual(false, _LLM_Menu_PersistApiEntries(), Sample[2])
			finally World.Unstub(Sample[1])
			AssertEqual("[]", FSReadUtf8Exact(Path), "the previous file stays: " . Sample[2])
			Expected.Push("ERROR Failed to persist API entries to '" . Path . "': " . Sample[2])
		}
		AP2_AssertList(Expected, World.Lines, "the log")
	}
}
Test("api2 write: a failed stage keeps the previous file and says which stage", _AP2W_FailedStages)

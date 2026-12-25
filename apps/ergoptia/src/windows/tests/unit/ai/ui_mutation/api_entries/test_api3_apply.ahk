; tests/unit/ai/ui_mutation/test_api3_apply.ahk

; ==============================================================================
; MODULE: API Entries Mutation Tests: Saving A Local Server
; DESCRIPTION:
; Each field a local server's save refuses before it takes the write lease, the
; seams a save goes through, and the acknowledgement it needs to call itself
; saved.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Refused Saves =======
; ================================
; ================================

; Counts the write leases a save asks for: a refused one must ask for none.
_API3_CountAcquire(Counter, Paths) {
	Counter["acquired"] += 1
	return _LMT_Acquire(Paths)
}

_API3_CountedWorld(World) {
	Counter := Map("acquired", 0)
	World.Owner.Options["acquire"] := _API3_CountAcquire.Bind(Counter)
	return Counter
}

_API3_With(Fields, Key, Value) {
	Copy := Fields.Clone()
	Copy[Key] := Value
	return Copy
}

_API3_Without(Fields, Key) {
	Copy := Fields.Clone()
	Copy.Delete(Key)
	return Copy
}

_API3_RefusedSaves(World) {
	Receipt := World.Capture(), Owner := World.Owner, Counter := _API3_CountedWorld(World)
	Admission := ObjBindMethod(World, "Admission"), Good := World.Fields()
	Refuse := (Why, Id, Fields, From, Admit, Select) => (
		AssertEqual(false, Owner.Apply(Id, Fields, From, Admit, Select), Why),
		AssertEqual(0, Counter["acquired"], Why . " asks for no write lease"),
		AssertEqual(false, Owner.Writing, Why . " leaves the owner idle"))
	Refuse("fields that are no Map", "lmstudio", "text", Receipt, Admission, true)
	Refuse("an admission that cannot be called", "lmstudio", Good, Receipt, "text", true)
	for Select in [2, -1, "1", 1.0, ""]
		Refuse("a selection that is no Boolean", "lmstudio", Good, Receipt, Admission, Select)
	Refuse("an unknown receipt", "lmstudio", Good, LLM_Menu_ApiPrivateSourceReceipt(), Admission, true)
	for Id in ["unknown", "", 5, Map(), "configured:gone"]
		Refuse("a server outside the catalogue", Id, Good, Receipt, Admission, true)
	for Key in ["base_url", "token", "model"] {
		Refuse("no " . Key, "lmstudio", _API3_Without(Good, Key), Receipt, Admission, true)
		Refuse("another field than " . Key, "lmstudio", _API3_With(_API3_Without(Good, Key), "other", "x"), Receipt, Admission, true)
		Refuse(Key . " as a number", "lmstudio", _API3_With(Good, Key, 5), Receipt, Admission, true)
		Refuse("a control character in " . Key, "lmstudio", _API3_With(Good, Key, Good[Key] . "`n"), Receipt, Admission, true)
	}
	Refuse("a fourth field", "lmstudio", _API3_With(Good, "other", "x"), Receipt, Admission, true)
	for Model in ["", "  "]
		Refuse("a blank model", "lmstudio", _API3_With(Good, "model", Model), Receipt, Admission, true)
	for Url in ["", "ftp://127.0.0.1:1234", "127.0.0.1:1234", "http://", "http://a b", "xhttp://127.0.0.1:1234", "http://a "]
		Refuse("the address <" . Url . ">", "lmstudio", _API3_With(Good, "base_url", Url), Receipt, Admission, true)
	Kept := _API3_With(Good, "model", "independent-active")
	Refuse("a changed model without selection", "lmstudio", Good, Receipt, Admission, false)
	Refuse("a model of another case without selection", "lmstudio", _API3_With(Good, "model", "Independent-Active"), Receipt, Admission, false)
	Refuse("a server without entry and without selection", "jan", Kept, Receipt, Admission, false)
	Owner.Writing := true
	AssertEqual(false, Owner.Apply("lmstudio", Good, Receipt, Admission, true), "a second save waits for the first")
	AssertEqual(true, Owner.Writing, "the first save still runs")
	Owner.Writing := false
	AssertEqual(0, Counter["acquired"])
	World.AssertUnchanged()
	AssertTrue(Owner.Apply("lmstudio", _API3_With(Good, "base_url", "HTTPS://models.invalid/v1"), Receipt, Admission, 1) is Map,
		"the same fields are saved once they are right, whatever the case of the scheme")
	AssertEqual(1, Counter["acquired"])
}
Test("api3 apply: each wrong argument refuses a save before its write lease",
	(*) => _LSP_WithWorld(_API3_RefusedSaves))

; A server whose catalogue row requires a key refuses an empty one.
_API3_RequiredKey(World) {
	global LLM_LOCAL_API_SERVERS
	Saved := LLM_LOCAL_API_SERVERS
	try {
		LLM_LOCAL_API_SERVERS := LLM_Menu_DeepClone(Saved)
		LLM_LOCAL_API_SERVERS["lmstudio"]["auth"] := "required"
		Receipt := World.Capture(), Counter := _API3_CountedWorld(World)
		Admission := ObjBindMethod(World, "Admission")
		AssertEqual(false, World.Owner.Apply("lmstudio", _API3_With(World.Fields(), "token", ""), Receipt, Admission, true))
		AssertEqual(0, Counter["acquired"], "an empty key is refused before the write lease")
		World.AssertUnchanged()
		AssertTrue(World.Owner.Apply("lmstudio", World.Fields(), Receipt, Admission, true) is Map, "a key is accepted")
	} finally LLM_LOCAL_API_SERVERS := Saved
}
Test("api3 apply: a server that requires a key refuses an empty one", (*) => _LSP_WithWorld(_API3_RequiredKey))

; A catalogue server's own entry may move anywhere and lose its key.
_API3_OwnEntryMoves(World) {
	global _LLM_Menu
	Receipt := World.Capture()
	Fields := Map("base_url", "https://models.invalid/v1", "token", "", "model", "independent-active")
	Saved := World.Owner.Apply("lmstudio", Fields, Receipt, ObjBindMethod(World, "Admission"), false)
	AssertTrue(Saved is Map)
	AssertEqual(3, Saved.Count)
	AssertEqual(true, Saved["saved"])
	AssertEqual("native-active", Saved["entry_id"])
	AssertEqual(false, Saved["selected"])
	Entry := _LLM_Menu["api_entries"][2]
	AssertEqual("https://models.invalid/v1", Entry["BaseUrl"])
	AssertEqual("", Entry["Token"])
	AssertEqual("private-first-sentinel", _LLM_Menu["api_entries"][1]["Token"], "the other entry keeps its key")
	AssertEqual(false, World.Owner.Writing, "a finished save leaves the owner idle")
}
Test("api3 apply: a server's own entry can move and drop its key", (*) => _LSP_WithWorld(_API3_OwnEntryMoves))

; A server without entry gets one of its own, named after what it serves.
_API3_FirstEntry(World) {
	global _LLM_Menu
	Receipt := World.Capture()
	Saved := World.Owner.Apply("jan", World.Fields(), Receipt, ObjBindMethod(World, "Admission"), true)
	AssertTrue(Saved is Map, "a server's first entry is saved")
	AssertEqual(3, _LLM_Menu["api_entries"].Length)
	Entry := _LLM_Menu["api_entries"][3]
	AssertEqual(6, Entry.Count)
	AssertEqual(Saved["entry_id"], Entry["Id"])
	AssertTrue(Entry["Id"] != "")
	AssertEqual("jan/independent-next", Entry["Name"])
	AssertEqual("jan", Entry["Provider"])
	AssertEqual("http://127.0.0.1:1236/v1", Entry["BaseUrl"])
	AssertEqual("private-next-sentinel", Entry["Token"])
	AssertEqual("independent-next", Entry["Model"])
	AssertEqual(Entry["Id"], _LLM_Menu["api_entry_id"])
}
Test("api3 apply: a server without entry gets its first one", (*) => _LSP_WithWorld(_API3_FirstEntry))

_API3_ConfiguredStaysLocal(World) {
	Receipt := _LSP_ConfiguredSource(World), Counter := _API3_CountedWorld(World)
	Before := FSReadUtf8Exact(World.ApiPath)
	for Url in ["https://models.invalid/v1", "http://192.168.1.4:19423/v1"] {
		Fields := Map("base_url", Url, "token", "Key", "model", "active-model")
		AssertEqual(false, World.Owner.Apply("configured:generic-active", Fields, Receipt, ObjBindMethod(World, "Admission"), true),
			"a configured endpoint stays on this machine: " . Url)
		AssertEqual(0, Counter["acquired"])
	}
	AssertEqual(Before, FSReadUtf8Exact(World.ApiPath))
}
Test("api3 apply: a configured endpoint cannot leave this machine", (*) => _LSP_WithWorld(_API3_ConfiguredStaysLocal))





; ==================================
; ==================================
; ======= 2/ Seams Of A Save =======
; ==================================
; ==================================

; Wraps one option of the world: counts its calls, then runs it.
_API3_CountOption(Calls, Name, Original, Args*) {
	Calls[Name] := Calls.Get(Name, 0) + 1
	return Original.Call(Args*)
}

_API3_SaveSeams(World) {
	Receipt := World.Capture(), Owner := World.Owner, Calls := Map(), Reentry := Map()
	for Name in ["apply", "notify", "acquire", "settle", "collect", "build_config", "serialize", "pause"]
		Owner.Options[Name] := _API3_CountOption.Bind(Calls, Name, Owner.Options[Name])
	Acquire := Owner.Options["acquire"], Admission := ObjBindMethod(World, "Admission")
	Owner.Options["acquire"] := (Paths) => (Reentry["writing"] := Owner.Writing,
		Reentry["second"] := Owner.Apply("lmstudio", World.Fields(), Receipt, Admission, true), Acquire.Call(Paths))
	AssertTrue(Owner.Apply("lmstudio", World.Fields(), Receipt, Admission, true) is Map)
	AssertEqual(true, Reentry["writing"], "a running save says so")
	AssertEqual(false, Reentry["second"], "a save inside a save is refused")
	for Name in ["apply", "acquire", "collect", "build_config", "serialize"]
		AssertEqual(1, Calls.Get(Name, 0), Name . " runs once")
	for Name in ["settle", "pause"]
		AssertTrue(Calls.Get(Name, 0) >= 1, Name . " runs")
	AssertFalse(Calls.Has("notify"), "a save that worked tells nothing")
}
Test("api3 apply: a save runs each injected seam and refuses a nested one", (*) => _LSP_WithWorld(_API3_SaveSeams))

; Runs Body while every log line goes to the returned list's reader.
_API3_Logged(Body) {
	global _LOGGER_TEST_SINK
	Lines := [], Saved := _LOGGER_TEST_SINK
	State := _TLOG_CaptureLoggerState()
	try {
		_LOGGER_TEST_SINK := (Line) => Lines.Push(Line)
		Body.Call()
	} finally {
		_LOGGER_TEST_SINK := Saved
		_TLOG_RestoreLoggerState(State)
	}
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}

_API3_RefusedSaveIsTold(World) {
	Receipt := World.Capture(), Notices := []
	World.Owner.Options["notify"] := (Message, Options) => Notices.Push(Message)
	World.ModelCurrent := false
	Outcome := Map()
	Log := _API3_Logged(() => Outcome["saved"] := World.Owner.Apply("lmstudio", World.Fields(), Receipt, ObjBindMethod(World, "Admission"), true))
	AssertEqual(false, Outcome["saved"])
	AssertEqual(1, Notices.Length, "the user is told once")
	AssertContains(Log, "the local AI server selection", "the log names what could not be saved")
	AssertEqual(false, World.Owner.Writing, "a refused save leaves the owner idle")
	World.AssertUnchanged()
}
Test("api3 apply: a refused save is told and leaves the owner idle", (*) => _LSP_WithWorld(_API3_RefusedSaveIsTold))

; What was asked is already what is stored, so reading it back proves nothing.
_API3_RefusedSameFields(World) {
	Receipt := World.Capture()
	Fields := Map("base_url", "http://127.0.0.1:1235/v1", "token", "private-active-sentinel", "model", "independent-active")
	World.ModelCurrent := false
	AssertEqual(false, World.Owner.Apply("lmstudio", Fields, Receipt, ObjBindMethod(World, "Admission"), false))
	World.AssertUnchanged()
}
Test("api3 apply: a refused save of unchanged fields is still refused", (*) => _LSP_WithWorld(_API3_RefusedSameFields))





; ==================================
; ==================================
; ======= 3/ Acknowledgement =======
; ==================================
; ==================================

; Saves with the final capture altered by Alter(Record); returns the answer.
; Answer is the acknowledged receipt's currentness.
_API3_Acknowledged(World, Alter, Select := true, Answer := true) {
	Receipt := World.Capture(), Owner := World.Owner
	Records := _LLM_Menu_ApiPrivateSourceReceipts(), Acknowledged := Map()
	Capture := Owner.GetMethod("Capture"), Current := Owner.GetMethod("Current")
	Fields := World.Fields()
	if !Select
		Fields["model"] := "independent-active"
	Owner.DefineProp("Capture", { Call: _API3_AlteredCapture.Bind(Capture, Records, Acknowledged, Alter) })
	Owner.DefineProp("Current", { Call: (This, Held) => Acknowledged.Has("receipt") && Held == Acknowledged["receipt"] ? Answer : Current.Call(This, Held) })
	try Saved := Owner.Apply("lmstudio", Fields, Receipt, ObjBindMethod(World, "Admission"), Select)
	finally {
		Owner.DeleteProp("Capture")
		Owner.DeleteProp("Current")
	}
	AssertEqual(1, World.ApplyCalls, "the files were saved before the acknowledgement")
	AssertEqual(1, Acknowledged["captures"], "a save acknowledges itself once")
	AssertEqual(false, Owner.Writing)
	return Saved
}

_API3_AlteredCapture(Capture, Records, Acknowledged, Alter, Owner) {
	Acknowledged["captures"] := Acknowledged.Get("captures", 0) + 1
	Receipt := Capture.Call(Owner)
	AssertTrue(Receipt is LLM_Menu_ApiPrivateSourceReceipt)
	Record := Records[ObjPtr(Receipt)]
	if Alter.Call(Record) == "refuse"
		return false
	Acknowledged["receipt"] := Receipt
	return Receipt
}

_API3_AcknowledgedAs(Expected, Alter, Select, Answer, World) {
	Saved := _API3_Acknowledged(World, Alter, Select, Answer)
	if Expected {
		AssertTrue(Saved is Map, "the save is acknowledged")
		AssertEqual(Select, Saved["selected"])
	} else
		AssertEqual(false, Saved, "a save that cannot be read back is not reported as saved")
}

_API3_RegisterAcknowledgements() {
	local Row
	for Row in [
		["the saved state", true, (Record) => 0, true, true],
		["the saved state without selection", true, (Record) => 0, false, true],
		["no capture", false, (Record) => "refuse", true, true],
		["a retired capture", false, (Record) => 0, true, false],
		["no entry", false, (Record) => Record["entries"] := [], true, true],
		["another model", false, (Record) => Record["entries"][2]["Model"] := "other", true, true],
		["another key", false, (Record) => Record["entries"][2]["Token"] := "other", false, true],
		["another backend", false, (Record) => Record["backend"] := "ollama", true, true],
		["another active entry", false, (Record) => (Record["entries"].RemoveAt(1), Record["active_id"] := "gone"), true, true],
		["another active entry without selection", true, (Record) => (Record["entries"].RemoveAt(1), Record["active_id"] := "gone"), false, true]]
		Test("api3 apply: acknowledgement reads back " . Row[1],
			_LSP_WithWorld.Bind(_API3_AcknowledgedAs.Bind(Row[2], Row[3], Row[4], Row[5])))
}
_API3_RegisterAcknowledgements()





; ==================================
; ==================================
; ======= 4/ Candidate Entry =======
; ==================================
; ==================================

_API3_CandidateEntry() {
	Owner := LLM_Menu_ApiPrivateSourceOwner()
	Build := () => Map("api_entries", [_API3_Entry("one"), _API3_Entry("two")], "api_entry_id", "one", "backend", "ollama")
	Candidate := Build()
	AssertEqual(true, Owner._Mutate(Candidate, _API3_Entry("two", "lmstudio", "http://127.0.0.1:1/v1"), "two", true))
	AssertEqual("two", Candidate["api_entry_id"], "a selection makes the entry active")
	AssertEqual("api", Candidate["backend"], "and turns the API backend on")
	AssertEqual("http://127.0.0.1:1/v1", Candidate["api_entries"][2]["BaseUrl"])
	AssertEqual(2, Candidate["api_entries"].Length)
	Candidate := Build()
	AssertEqual(true, Owner._Mutate(Candidate, _API3_Entry("three"), "", false))
	AssertEqual(3, Candidate["api_entries"].Length)
	AssertEqual("one", Candidate["api_entry_id"], "without selection the active entry stays")
	AssertEqual("ollama", Candidate["backend"], "without selection the backend stays")
	Candidate := Build()
	Candidate.Delete("api_entry_id")
	AssertEqual(true, Owner._Mutate(Candidate, _API3_Entry("three"), "", false))
	AssertEqual("", Candidate["api_entry_id"], "no active entry stays no active entry")
	Candidate := Build()
	AssertEqual(false, Owner._Mutate(Candidate, _API3_Entry("two"), "gone", true), "an entry that is gone cannot be edited")
	AssertEqual("one", Candidate["api_entry_id"], "a refused edit selects nothing")
	AssertEqual("ollama", Candidate["backend"])
}
Test("api3 apply: the candidate takes the entry, and the selection only when asked", _API3_CandidateEntry)

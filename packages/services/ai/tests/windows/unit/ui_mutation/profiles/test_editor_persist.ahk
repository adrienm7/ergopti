; tests/unit/ai/ui_mutation/test_editor_persist.ahk

; ==============================================================================
; MODULE: Prompt Editor Save Mutation Tests
; DESCRIPTION:
; The save path of the prompt editor: context fences, the detached candidate,
; the profile edit or creation, and the ports handed to the menu transaction.
; ==============================================================================

#Requires AutoHotkey v2.0

_EdM_Menu() => Map("user_profiles", [
		Map("label", "No id"),
		Map("id", "p1", "label", "One", "system_single", "S1", "system_multi", "M1", "batch", false),
		Map("id", "p2", "label", "Two", "system_single", "S2", "system_multi", "M2", "batch", false)],
	"profile_id", "p1")

_EdM_ApplyEdit() {
	Menu := _EdM_Menu()
	AssertEqual(1, _PromptEdWeb_ApplyProfile(Menu, "p2", "N", true, "P"))
	Edited := Menu["user_profiles"][3]
	AssertEqual("N", Edited["label"])
	AssertEqual("P", Edited["system_single"])
	AssertEqual(1, Edited["batch"])
	AssertEqual("M2", Edited["system_multi"])
	AssertEqual("One", Menu["user_profiles"][2]["label"])
	AssertEqual("No id", Menu["user_profiles"][1]["label"])
	AssertEqual(3, Menu["user_profiles"].Length)
	AssertEqual("p1", Menu["profile_id"], "editing does not select")
	AssertEqual(0, _PromptEdWeb_ApplyProfile(Menu, "absent", "N", true, "P"))
	AssertEqual(3, Menu["user_profiles"].Length)
}
Test("prompt editor mutation: an edit changes only the named profile", _EdM_ApplyEdit)

_EdM_ApplyCreate() {
	Menu := _EdM_Menu()
	Before := A_TickCount
	AssertEqual(1, _PromptEdWeb_ApplyProfile(Menu, "", "My Name!", true, "P"))
	AssertEqual(4, Menu["user_profiles"].Length)
	Created := Menu["user_profiles"][4]
	AssertTrue(RegExMatch(Created["id"], "^user_my_name_(\d+)$", &Match) == 1, Created["id"])
	AssertTrue(Integer(Match[1]) >= Before && Integer(Match[1]) <= A_TickCount)
	AssertEqual("My Name!", Created["label"])
	AssertEqual("P", Created["system_single"])
	AssertEqual("", Created["system_multi"])
	AssertEqual(1, Created["batch"])
	AssertEqual(Created["id"], Menu["profile_id"], "a new profile is selected")
}
Test("prompt editor mutation: a creation appends and selects the profile", _EdM_ApplyCreate)

_EdM_ApplyMalformed() {
	for Menu in [0, Map(), Map("user_profiles", "text"), Map("user_profiles", Map())] {
		AssertEqual(0, _PromptEdWeb_ApplyProfile(Menu, "", "N", false, "P"))
		if Menu is Map
			AssertFalse(Menu.Has("profile_id"))
	}
}
Test("prompt editor mutation: a menu without a profile list is refused", _EdM_ApplyMalformed)

_EdM_ApplyForContext(State) {
	Context := _PromptEdWeb_BeginContext(Map("id", "p2"))
	Menu := _EdM_Menu()
	AssertEqual(0, _PromptEdWeb_ApplyProfileForContext(Menu, "p2", Context.Epoch + 1, "N", false, "P"))
	AssertEqual("Two", Menu["user_profiles"][3]["label"])
	AssertEqual(1, _PromptEdWeb_ApplyProfileForContext(Menu, "p2", Context.Epoch, "N", false, "P"))
	AssertEqual("N", Menu["user_profiles"][3]["label"])
}
Test("prompt editor mutation: the context form of the edit refuses a stale page",
	_EdM_Case.Bind(_EdM_ApplyForContext))

_EdM_Committed(State) {
	Calls := 0
	_EdM_Stub(_LLM_Menu_ApplyStandardCommitted, (*) => (Calls += 1, 0))
	AssertEqual(1, _PromptEdWeb_ApplyCommitted("a", "b"))
	AssertEqual(1, Calls)
}
Test("prompt editor mutation: the committed apply runs the standard one", _EdM_Case.Bind(_EdM_Committed))

_EdM_HookFixture(Answer) {
	global _LLM_Menu, _PromptEdWeb_PersistHook
	_LLM_Menu := _EdM_Menu()
	Context := _PromptEdWeb_BeginContext(Map("id", "p2"))
	Fixture := {Menu: _LLM_Menu, Context: Context, Calls: []}
	_PromptEdWeb_PersistHook := (Args*) => (Fixture.Calls.Push(Args), Answer.Call())
	return Fixture
}

_EdM_HookAccepts(State) {
	global _LLM_Menu
	Fixture := _EdM_HookFixture(() => 1)
	AssertEqual(1, _PromptEdWeb_PersistProfile("p2", Fixture.Context.Epoch, "N", true, "P"))
	AssertTrue(_LLM_Menu != Fixture.Menu, "a detached candidate is published")
	AssertEqual("N", _LLM_Menu["user_profiles"][3]["label"])
	AssertEqual("Two", Fixture.Menu["user_profiles"][3]["label"], "the previous state is untouched")
	Call := Fixture.Calls[1]
	AssertEqual(4, Call.Length)
	AssertEqual("p2", Call[1])
	AssertEqual("N", Call[2])
	AssertEqual(1, Call[3])
	AssertEqual("P", Call[4])
	AssertEqual(0, A_IsCritical)
}
Test("prompt editor mutation: an accepted write publishes the detached candidate",
	_EdM_Case.Bind(_EdM_HookAccepts))

_EdM_Refuse() {
	throw Error("writer refused")
}

_EdM_HookRefuses(Answer, State) {
	global _LLM_Menu
	Fixture := _EdM_HookFixture(Answer)
	AssertEqual(0, _PromptEdWeb_PersistProfile("p2", Fixture.Context.Epoch, "N", true, "P"))
	AssertEqual(1, Fixture.Calls.Length)
	AssertTrue(_LLM_Menu == Fixture.Menu)
	AssertEqual("Two", _LLM_Menu["user_profiles"][3]["label"])
}
for _EdM_Name, _EdM_Answer in Map("false", () => 0, "two", () => 2, "a text one", () => "1",
		"a float one", () => 1.0, "a throw", _EdM_Refuse)
	Test("prompt editor mutation: a writer answering " . _EdM_Name . " publishes nothing",
		_EdM_Case.Bind(_EdM_HookRefuses.Bind(_EdM_Answer)))

_EdM_HookStale(State) {
	global _LLM_Menu
	Fixture := _EdM_HookFixture(() => 1)
	AssertEqual(0, _PromptEdWeb_PersistProfile("p2", Fixture.Context.Epoch + 1, "N", true, "P"))
	AssertEqual(0, Fixture.Calls.Length, "a stale page never reaches the writer")
	AssertTrue(_LLM_Menu == Fixture.Menu)
}
Test("prompt editor mutation: a stale page never reaches the writer", _EdM_Case.Bind(_EdM_HookStale))

_EdM_TransactionPorts(WithPorts, State) {
	global _LLM_Menu, _PromptEdWeb_OpeningSource, _PromptEdWeb_PersistHook
	Commit := [], Seen := []
	_EdM_Stub(LLM_Menu_CommitMutation, (Args*) => (Commit.Push(Args), "committed"))
	_EdM_Stub(_LLM_Menu_ProfileSourceBound, (Source) => true)
	_EdM_Stub(_LLM_Menu_WriteProfileSource, (Args*) => (Seen.Push(["write", Args*]), 1))
	_EdM_Stub(_LLM_Menu_ProfileNotifyFailure, (Args*) => (Seen.Push(["notify", Args*]), 1))
	_EdM_Stub(_LLM_Menu_ProfilePreparePublication, (Args*) => (Seen.Push(["prepare", Args*]), 1))
	_EdM_Stub(_LLM_Menu_ProfilePublishCandidate, (Args*) => (Seen.Push(["publish", Args*]), 1))
	Source := Map("name", "s")
	Context := _PromptEdWeb_BeginContext(Map("id", "p2"), Source)
	Port := WithPorts ? Map("apply", "port-apply", "notify", "port-notify", "acquire", "port-acquire",
		"settle", "port-settle", "collect", "port-collect") : 0
	AssertEqual("committed", _PromptEdWeb_PersistProfile("p2", Context.Epoch, "N", true, "P", Port))
	Args := Commit[1]
	AssertEqual(10, Args.Length)
	AssertEqual("the LLM prompt-editor profile save", Args[1])
	Menu := _EdM_Menu()
	AssertEqual(1, Args[2].Call(Menu), "the mutation edits the candidate it is given")
	AssertEqual("N", Menu["user_profiles"][3]["label"])
	AssertEqual("P", Menu["user_profiles"][3]["system_single"])
	AssertEqual(1, Menu["user_profiles"][3]["batch"])
	if WithPorts {
		AssertEqual("port-apply", Args[3])
		AssertEqual("port-acquire", Args[6])
		AssertEqual("port-settle", Args[7])
		AssertEqual("port-collect", Args[8])
	} else {
		AssertTrue(Args[3] == _PromptEdWeb_ApplyCommitted)
		AssertEqual(0, Args[6])
		AssertEqual(0, Args[7])
		AssertTrue(Args[8] == _LLM_Menu_ProfileProjectionUpdates)
	}
	Args[4].Call("path", "updates")
	Args[5].Call("message", "options")
	Args[9].Call("candidate")
	Args[10].Call("features", "menu", "prepared")
	for Row in Seen
		AssertTrue(Row[2] == Source, Row[1] . " is bound to the opening source")
	AssertEqual("path", Seen[1][3])
	AssertEqual("updates", Seen[1][4])
	AssertEqual(WithPorts ? "port-notify" : 0, Seen[2][3])
	AssertEqual("message", Seen[2][4])
	AssertEqual("options", Seen[2][5])
	AssertEqual("candidate", Seen[3][3])
	AssertEqual("prepared", Seen[4][5])
	; A page that went stale while admission yielded cannot mutate the candidate.
	_PromptEdWeb_BeginContext(Map("id", "p1"))
	Menu := _EdM_Menu()
	AssertEqual(0, Args[2].Call(Menu))
	AssertEqual("Two", Menu["user_profiles"][3]["label"])
}
for _EdM_Name, _EdM_Ports in Map("the default ports", false, "injected ports", true)
	Test("prompt editor mutation: the durable save hands " . _EdM_Name . " to the transaction",
		_EdM_Case.Bind(_EdM_TransactionPorts.Bind(_EdM_Ports)))

_EdM_SaveFlow(State) {
	global _PromptEdWeb_CloseHook
	Persisted := true, Repoint := false
	Calls := [], Criticals := []
	_EdM_Stub(_PromptEdWeb_PersistProfile, (Args*) => (Calls.Push(Args), Criticals.Push(A_IsCritical),
		Repoint ? _PromptEdWeb_BeginContext(Map("id", "other")) : 0, Persisted))
	Closed := []
	_PromptEdWeb_CloseHook := (Id, Epoch) => Closed.Push(Id . "/" . Epoch)
	Context := _PromptEdWeb_BeginContext(Map("id", "p1"))
	AssertEqual(1, _PromptEdWeb_Save("p1", Context.Epoch, "N", true, "P"))
	AssertEqual(5, Calls[1].Length)
	AssertEqual("p1", Calls[1][1])
	AssertEqual(Context.Epoch, Calls[1][2])
	AssertEqual("N", Calls[1][3])
	AssertEqual(1, Calls[1][4])
	AssertEqual("P", Calls[1][5])
	AssertEqual("p1/1", Closed[1])

	AssertEqual(0, _PromptEdWeb_Save("p1", Context.Epoch + 1, "N", true, "P"), "stale")
	AssertEqual(1, Calls.Length, "a stale save is not persisted")
	Debug := _EdM_LogsOf("debug")
	AssertEqual("Discarding stale save for profile '{1}' (epoch={2}, current={3}).", Debug[1].Text)
	AssertEqual("p1", Debug[1].Args[1])
	AssertEqual(Context.Epoch + 1, Debug[1].Args[2])
	AssertEqual(Context.Epoch, Debug[1].Args[3])

	Persisted := false
	AssertEqual(0, _PromptEdWeb_Save("p1", Context.Epoch, "N", true, "P"))
	AssertEqual(1, Closed.Length, "a failed save keeps the editor open")

	Persisted := true, Repoint := true
	AssertEqual(1, _PromptEdWeb_Save("p1", Context.Epoch, "N", true, "P"), "saved")
	AssertEqual(1, Closed.Length, "the newer editor stays open")
	Debug := _EdM_LogsOf("debug")
	AssertEqual("Profile '{1}' saved after its editor context advanced; leaving the newer editor open.",
		Debug[Debug.Length].Text)
	AssertEqual("p1", Debug[Debug.Length].Args[1])
}
Test("prompt editor mutation: a save closes only its own still-current editor",
	_EdM_Case.Bind(_EdM_SaveFlow))

_EdM_SaveCritical(State) {
	Criticals := []
	_EdM_Stub(_PromptEdWeb_PersistProfile, (*) => (Criticals.Push(A_IsCritical), false))
	Context := _PromptEdWeb_BeginContext(Map("id", "p1"))
	Critical(30)
	try {
		AssertEqual(0, _PromptEdWeb_Save("p1", Context.Epoch, "N", true, "P"))
		AssertEqual(30, A_IsCritical, "the caller's Critical state is restored")
	} finally Critical("Off")
	AssertEqual(0, Criticals[1], "persistence never runs under Critical")
}
Test("prompt editor mutation: persistence leaves the caller's Critical section",
	_EdM_Case.Bind(_EdM_SaveCritical))

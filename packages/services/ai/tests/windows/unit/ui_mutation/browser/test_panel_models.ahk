; tests/unit/ai/ui_mutation/test_panel_models.ahk

; ==============================================================================
; MODULE: AI Model Labels And Transactions Mutation Tests
; DESCRIPTION:
; The model button's text, the settings row closures and the Ollama pull and
; delete transactions of the model selector page.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk





; =========================
; =========================
; ======= 1/ Labels =======
; =========================
; =========================

/** Runs Body with the given menu state and a two-provider catalogue. */
_PNL_WithMenu(MenuState, Body) {
	global _LLM_Menu, LLM_API_PROVIDERS
	SavedMenu := _LLM_Menu, SavedProviders := LLM_API_PROVIDERS
	try {
		_LLM_Menu := MenuState
		LLM_API_PROVIDERS := Map(
			"one", Map("Label", "One Cloud", "DefaultModel", "one-default", "BaseUrl", "https://one.invalid"),
			"bare", Map("Label", "Bare", "DefaultModel", "", "BaseUrl", "https://bare.invalid"))
		return Body.Call()
	} finally {
		_LLM_Menu := SavedMenu
		LLM_API_PROVIDERS := SavedProviders
	}
}

_PNL_Entry(Id, Provider, Model := "") => Map("Id", Id, "Provider", Provider, "Model", Model, "BaseUrl", "", "Token", "k")

_PNL_ApiState(Entries, ActiveId) => Map("backend", "api", "model", "stale-tag", "api_entries", Entries, "api_entry_id", ActiveId)

_PNL_ModelsConstants() {
	global LLM_MENU_BACKEND_OPTIONS, LLM_MENU_POST_PULL_REBUILD_MS
	AssertEqual(2, LLM_MENU_BACKEND_OPTIONS.Length)
	AssertEqual("ollama", LLM_MENU_BACKEND_OPTIONS[1])
	AssertEqual("api", LLM_MENU_BACKEND_OPTIONS[2])
	AssertEqual(3000, LLM_MENU_POST_PULL_REBUILD_MS)
}
Test("panel mutation: the Windows backends and the post-pull delay are fixed", _PNL_ModelsConstants)

_PNL_EntryNames() {
	Entries := [_PNL_Entry("a", "one", "same"), _PNL_Entry("b", "one", "same")]
	Unlisted := _PNL_Entry("z", "one", "same")
	_PNL_WithMenu(_PNL_ApiState(Entries, "a"), Listed)
	for State in [0, Map("api_entries", "none"), Map()]
		_PNL_WithMenu(State, () => AssertEqual(_LLM_Menu_ApiEntryNameList([Entries[2]])[1],
			_LLM_Menu_ApiEntryDisplayName(Entries[2]), "without a list an entry is named alone"))
	Anonymous := [_PNL_Entry("", "one", "first"), _PNL_Entry("", "one", "second")]
	_PNL_WithMenu(_PNL_ApiState(Anonymous, ""), () => AssertEqual(_LLM_Menu_ApiEntryNameList([Anonymous[2]])[1],
		_LLM_Menu_ApiEntryDisplayName(Anonymous[2]), "an entry without an id never borrows another's name"))

	Listed() {
		Names := _LLM_Menu_ApiEntryNameList(Entries)
		Alone := _LLM_Menu_ApiEntryNameList([Entries[2]])[1]
		AssertTrue(Names[2] != Alone, "the fixture entries are told apart only in the list")
		AssertEqual(Names[1], _LLM_Menu_ApiEntryDisplayName(Entries[1]))
		AssertEqual(Names[2], _LLM_Menu_ApiEntryDisplayName(Entries[2]), "a listed entry is named as the list tells it")
		AssertEqual(_LLM_Menu_ApiEntryNameList([Unlisted])[1], _LLM_Menu_ApiEntryDisplayName(Unlisted))
	}
}
Test("panel mutation: an entry is named within its list, else alone", _PNL_EntryNames)

_PNL_DisplayText() {
	Entries := [_PNL_Entry("a", "one", "alpha-model"), _PNL_Entry("b", "one", "beta-model")]
	Second := _LLM_Menu_ApiEntryNameList(Entries)[2]
	_PNL_WithMenu(_PNL_ApiState(Entries, "b"), () => AssertEqual(Second, _LLM_Menu_ModelDisplayText()))
	for State in [_PNL_ApiState(Entries, ""), _PNL_ApiState(Entries, "ghost"), _PNL_ApiState("none", "a"),
		Map("backend", "api", "api_entry_id", "a", "model", "stale"), Map("backend", "api", "api_entries", Entries, "model", "stale"),
		_PNL_ApiState([_PNL_Entry("", "one", "x")], ""), 0]
		_PNL_WithMenu(State, () => AssertEqual("", _LLM_Menu_ModelDisplayText()))
	_PNL_WithMenu(Map("backend", "ollama", "model", "local:7b"), () => AssertEqual("local:7b", _LLM_Menu_ModelDisplayText()))
	_PNL_WithMenu(Map("model", "local:7b"), () => AssertEqual("local:7b", _LLM_Menu_ModelDisplayText()))
	_PNL_WithMenu(Map("backend", "ollama"), () => AssertEqual("", _LLM_Menu_ModelDisplayText()))
}
Test("panel mutation: the model row text follows the backend and the active entry", _PNL_DisplayText)

_PNL_Caption(State, Expected) {
	_PNL_WithMenu(State, () => AssertEqual(Expected, _LLM_Menu_ModelCaptionText()))
}

_PNL_Captions() {
	Entries := [_PNL_Entry("a", "one", "alpha-model"), _PNL_Entry("b", "one"), _PNL_Entry("c", "bare"),
		_PNL_Entry("d", "bare", "typed"), _PNL_Entry("e", "ghost", "m"), _PNL_Entry("a", "bare", "second-a")]
	_PNL_Caption(_PNL_ApiState(Entries, "a"), "One Cloud/alpha-model")
	_PNL_Caption(_PNL_ApiState(Entries, "b"), "One Cloud/one-default")
	_PNL_Caption(_PNL_ApiState(Entries, "c"), "Bare")
	_PNL_Caption(_PNL_ApiState(Entries, "d"), "Bare/typed")
	_PNL_Caption(_PNL_ApiState(Entries, "e"), "")
	_PNL_Caption(_PNL_ApiState(Entries, "none"), "")
	_PNL_Caption(_PNL_ApiState(Entries, ""), "")
	_PNL_Caption(_PNL_ApiState([_PNL_Entry("", "one", "x")], ""), "")
	_PNL_Caption(Map("backend", "api", "api_entry_id", "a"), "")
	_PNL_Caption(_PNL_ApiState("none", "a"), "")
	_PNL_Caption(Map("backend", "api", "api_entries", Entries), "")
	_PNL_Caption(Map("backend", "ollama", "model", "local:7b", "api_entries", Entries, "api_entry_id", "a"), "local:7b")
	_PNL_Caption(Map("model", "local:7b"), "local:7b")
	_PNL_Caption(0, "")
	global LLM_API_PROVIDERS
	Saved := LLM_API_PROVIDERS
	_PNL_WithMenu(_PNL_ApiState(Entries, "a"), () => Broken())

	Broken() {
		global LLM_API_PROVIDERS := 0
		AssertEqual("", _LLM_Menu_ModelCaptionText(), "no provider catalogue names nothing")
	}
}
Test("panel mutation: the model button names provider and model or nothing", _PNL_Captions)





; ===============================
; ===============================
; ======= 2/ Row Closures =======
; ===============================
; ===============================

/** Runs Body with an uninitialized menu state and every failure report captured. */
_PNL_WithRefusedCommits(Body) {
	global _LLM_Menu, _LOGGER_TEST_SINK, _LOGGER_ERROR_ENABLED, _LOGGER_FLUSH_ACTIVE, _LOGGER_REPEAT_ENABLED
	global _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT, _LastErrTime, _NotifierDisplaySink
	Saved := [_LLM_Menu, _LOGGER_TEST_SINK, _LOGGER_ERROR_ENABLED, _LOGGER_FLUSH_ACTIVE, _LOGGER_REPEAT_ENABLED,
		_LOGGER_PENDING, _LOGGER_PENDING_ERRORS, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT, _LastErrTime, _NotifierDisplaySink]
	Lines := []
	try {
		_LLM_Menu := 0
		_LOGGER_TEST_SINK := (Line) => Lines.Push(Line)
		_LOGGER_ERROR_ENABLED := true, _LOGGER_FLUSH_ACTIVE := true, _LOGGER_REPEAT_ENABLED := false
		_LOGGER_PENDING := [], _LOGGER_PENDING_ERRORS := []
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0, _LastErrTime := 0
		NotifierSetDisplaySink((*) => 1)
		Body.Call(Lines)
	} finally {
		_LLM_Menu := Saved[1], _LOGGER_TEST_SINK := Saved[2], _LOGGER_ERROR_ENABLED := Saved[3]
		_LOGGER_FLUSH_ACTIVE := Saved[4], _LOGGER_REPEAT_ENABLED := Saved[5]
		_LOGGER_PENDING := Saved[6], _LOGGER_PENDING_ERRORS := Saved[7]
		_LOGGER_DEDUP_KEY := Saved[8], _LOGGER_DEDUP_COUNT := Saved[9], _LastErrTime := Saved[10]
		_NotifierDisplaySink := Saved[11]
	}
}

_PNL_CommitHandlers(Lines) {
	for Pair in [[_LLM_Menu_MakeSetNHandler(3), "the LLM prediction-count setting"],
		[_LLM_Menu_MakeSetProfileHandler("basic"), "the LLM profile selection"]] {
		Lines.Length := 0
		AssertFalse(Pair[1].Call("name", 1, 0), "the setter's refusal is returned")
		Found := false
		for Line in Lines
			Found := Found || InStr(Line, "Could not persist " . Pair[2])
		AssertTrue(Found, "the row calls its own setter: " . Pair[2])
	}
}
Test("panel mutation: the count and profile rows call their own setter",
	_PNL_WithRefusedCommits.Bind(_PNL_CommitHandlers))

class _PNL_Overrides extends Map {
	__New() {
		super.__New()
		this.Asked := []
	}

	Has(Key) {
		this.Asked.Push(Key)
		return false
	}
}

_PNL_ClearOverrideHandler() {
	global _LLM_Menu
	Saved := _LLM_Menu
	Overrides := _PNL_Overrides()
	try {
		_LLM_Menu := Map("app_profile_overrides", Overrides)
		Handler := _LLM_Menu_MakeClearOverrideHandler("editor.exe")
		AssertFalse(Handler.Call("row", 1, 0))
		AssertEqual(1, Overrides.Asked.Length)
		AssertEqual("editor.exe", Overrides.Asked[1], "the row clears its own application")
	} finally _LLM_Menu := Saved
}
Test("panel mutation: an override row clears the application it was made for", _PNL_ClearOverrideHandler)

_PNL_UserProfileHandler() {
	global _LLM_Menu, Features
	World := _LSP_World()
	Titles := []
	try {
		; The opening source is admitted only when the file holds what memory persists.
		AssertTrue(TOML_ConfigBatchWrite(World.ConfigPath,
			_ConfigPrepareTypedUpdates(_LLM_Menu_ProfileProjectionUpdates(Features, _LLM_Menu))))
		TestMsgBoxResponder((Text, Title, Options) => (Titles.Push(Title), ""))
		Handler := _LLM_Menu_MakeUserProfileClickHandler(Map("id", "row_profile", "label", "Row profile label"))
		AssertTrue(Handler.Call("row", 1, 0))
		AssertEqual(1, Titles.Length)
		AssertEqual(WindowTitle("Row profile label"), Titles[1], "the row opens its own profile")
	} finally {
		TestMsgBoxResponder("")
		World.Restore()
	}
}
Test("panel mutation: a user profile row opens its own profile", _PNL_UserProfileHandler)





; ==============================
; ==============================
; ======= 3/ Ollama Pull =======
; ==============================
; ==============================

/** Runs Body with an isolated Ollama endpoint, no managed runtime and a recording build coordinator. */
_PNL_WithPull(Body) {
	global LLM_OLLAMA_BASE_URL, _LLM_ManagedBootstrap, _LLM_MenuBuildCoordinator, LLM_MENU_POST_PULL_REBUILD_MS
	Saved := [LLM_OLLAMA_BASE_URL, _LLM_ManagedBootstrap, LLM_MENU_POST_PULL_REBUILD_MS]
	HadCoordinator := IsSet(_LLM_MenuBuildCoordinator)
	Coordinator := HadCoordinator ? _LLM_MenuBuildCoordinator : 0
	State := {Commands: [], Schedules: [], Builds: [], Answer: true}
	State.Run := (Command) => (State.Commands.Push(Command), State.Answer)
	State.Schedule := (Callback, Period) => State.Schedules.Push([Callback, Period])
	try {
		LLM_OLLAMA_BASE_URL := "http://localhost:12434"
		_LLM_ManagedBootstrap := 0
		_LLM_MenuBuildCoordinator := LLMMenuBuildCoordinator(Build, (*) => false)
		Body.Call(State)
	} finally {
		LLM_OLLAMA_BASE_URL := Saved[1], _LLM_ManagedBootstrap := Saved[2], LLM_MENU_POST_PULL_REBUILD_MS := Saved[3]
		_LLM_MenuBuildCoordinator := HadCoordinator ? Coordinator : unset
	}

	Build() {
		global _LLM_MenuBuildCoordinator
		State.Builds.Push(_LLM_MenuBuildCoordinator.LatestReason)
		return true
	}
}

_PNL_PullCommand(Tag, Base := "http://localhost:12434") {
	return ShellRunner_SystemProgramCommand("cmd.exe", '/k set "OLLAMA_HOST=' . Base . '"&& ollama pull "' . Tag . '"')
}

_PNL_PullSucceeds(State) {
	AssertTrue(_LLM_Menu_PullModel("a_b.c/d:e-F9", true, "", State.Run, State.Schedule))
	AssertEqual(1, State.Commands.Length)
	AssertEqual(_PNL_PullCommand("a_b.c/d:e-F9"), State.Commands[1])
	AssertEqual(1, State.Schedules.Length)
	AssertEqual(-3000, State.Schedules[1][2])
	State.Schedules[1][1].Call()
	AssertEqual(1, State.Builds.Length)
	AssertEqual("post_pull", State.Builds[1])
	AssertTrue(_LLM_Menu_PullModel("q:1", true, "http://localhost:12434", State.Run, State.Schedule),
		"the selected endpoint may be named explicitly")
}
Test("panel mutation: a pull launches the exact command and schedules one rebuild",
	_PNL_WithPull.Bind(_PNL_PullSucceeds))

_PNL_PullCatalogueName(State) {
	Name := ""
	for Candidate in LLM_GetAllModelNames()
		if LLM_ResolveOllamaTag(Candidate) != Candidate && RegExMatch(LLM_ResolveOllamaTag(Candidate), "^[A-Za-z0-9_./:-]+$") {
			Name := Candidate
			break
		}
	AssertTrue(Name != "", "the catalogue has a model whose tag differs from its name")
	AssertTrue(_LLM_Menu_PullModel(Name, false, "", State.Run, State.Schedule))
	AssertEqual(_PNL_PullCommand(LLM_ResolveOllamaTag(Name)), State.Commands[1], "a catalogue name is resolved to its tag")
	if RegExMatch(Name, "[^A-Za-z0-9_./:-]")
		AssertFalse(_LLM_Menu_PullModel(Name, true, "", State.Run, State.Schedule), "as a typed tag it is taken literally")
}
Test("panel mutation: a catalogue name is pulled by its Ollama tag", _PNL_WithPull.Bind(_PNL_PullCatalogueName))

_PNL_PullRefused(Name, IsTag, Base, State) {
	AssertFalse(_LLM_Menu_PullModel(Name, IsTag, Base, State.Run, State.Schedule))
	AssertEqual(0, State.Commands.Length)
	AssertEqual(0, State.Schedules.Length)
}
for _PNL_Case in [["has space", true, "", "space"], ["a&b", true, "", "shell operator"], ['a"b', true, "", "quote"],
	[5, true, "", "number"], ["q:1", true, "http://localhost:1", "foreign endpoint"],
	["q:1", true, "http://localhost:12434/", "endpoint with a path"]]
	Test("panel mutation: a pull refuses a " . _PNL_Case[4],
		_PNL_WithPull.Bind(_PNL_PullRefused.Bind(_PNL_Case[1], _PNL_Case[2], _PNL_Case[3])))

_PNL_PullBadEndpoint(Base, State) {
	global LLM_OLLAMA_BASE_URL := Base
	AssertFalse(_LLM_Menu_PullModel("q:1", true, "", State.Run, State.Schedule))
	AssertFalse(_LLM_Menu_PullModel("q:1", true, Base, State.Run, State.Schedule))
	AssertEqual(0, State.Commands.Length)
}
for _PNL_Case in ["http://remote.invalid:11434", "http://localhost:11a", "https://localhost:1", "http://localhost:",
	"xhttp://localhost:1", "http://localhost:1&x"]
	Test("panel mutation: a pull never launches on " . _PNL_Case, _PNL_WithPull.Bind(_PNL_PullBadEndpoint.Bind(_PNL_Case)))

_PNL_PullWithoutTag(IsTag, State) {
	Boxes := []
	TestMsgBoxResponder((Text, Title, Options) => (Boxes.Push([Text, Title, Options]), "OK"))
	try AssertFalse(_LLM_Menu_PullModel("", IsTag, "", State.Run, State.Schedule))
	finally TestMsgBoxResponder("")
	AssertEqual(1, Boxes.Length)
	AssertEqual(StrReplace(t("menu.llm.ollama_model_hint"), "%s", ""), Boxes[1][1])
	AssertEqual(WindowTitle(t("menu.llm.download_model")), Boxes[1][2])
	AssertEqual("16", Boxes[1][3])
	AssertEqual(0, State.Commands.Length)
}
Test("panel mutation: a pull without a tag explains and launches nothing", _PNL_WithPull.Bind(_PNL_PullWithoutTag.Bind(true)))
Test("panel mutation: a pull without a catalogue tag explains too", _PNL_WithPull.Bind(_PNL_PullWithoutTag.Bind(false)))

_PNL_PullLaunchRefused(Answer, State) {
	State.Answer := Answer
	AssertFalse(_LLM_Menu_PullModel("q:1", true, "", State.Run, State.Schedule))
	AssertEqual(1, State.Commands.Length)
	AssertEqual(0, State.Schedules.Length)
}
Test("panel mutation: a launcher answering false is a refusal", _PNL_WithPull.Bind(_PNL_PullLaunchRefused.Bind(false)))
Test("panel mutation: a launcher answering another number is a refusal", _PNL_WithPull.Bind(_PNL_PullLaunchRefused.Bind(2)))

_PNL_PullLaunchThrows(State) {
	global _LOGGER_TEST_SINK, _LOGGER_WARN_ENABLED, _LOGGER_FLUSH_ACTIVE, _LOGGER_REPEAT_ENABLED
	global _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, _LOGGER_DEDUP_KEY
	Saved := [_LOGGER_TEST_SINK, _LOGGER_WARN_ENABLED, _LOGGER_FLUSH_ACTIVE, _LOGGER_REPEAT_ENABLED,
		_LOGGER_PENDING, _LOGGER_PENDING_ERRORS, _LOGGER_DEDUP_KEY]
	Lines := []
	try {
		_LOGGER_TEST_SINK := (Line) => Lines.Push(Line)
		_LOGGER_WARN_ENABLED := true, _LOGGER_FLUSH_ACTIVE := true, _LOGGER_REPEAT_ENABLED := false
		_LOGGER_PENDING := [], _LOGGER_PENDING_ERRORS := [], _LOGGER_DEDUP_KEY := ""
		AssertFalse(_LLM_Menu_PullModel("q:1", true, "", Fail, State.Schedule))
		AssertEqual(0, State.Schedules.Length)
		Found := false
		for Line in Lines
			Found := Found || InStr(Line, "Ollama download launch failed: independent launch failure.")
		AssertTrue(Found, "a failed launch is reported")
	} finally {
		_LOGGER_TEST_SINK := Saved[1], _LOGGER_WARN_ENABLED := Saved[2], _LOGGER_FLUSH_ACTIVE := Saved[3]
		_LOGGER_REPEAT_ENABLED := Saved[4], _LOGGER_PENDING := Saved[5], _LOGGER_PENDING_ERRORS := Saved[6]
		_LOGGER_DEDUP_KEY := Saved[7]
	}

	Fail(*) {
		throw Error("independent launch failure")
	}
}
Test("panel mutation: a throwing launcher is reported and schedules nothing", _PNL_WithPull.Bind(_PNL_PullLaunchThrows))

_PNL_PullRealTimer(State) {
	global LLM_MENU_POST_PULL_REBUILD_MS := 30
	TestTimersHeld(() => (AssertTrue(_LLM_Menu_PullModel("q:1", true, "", State.Run, 0)),
		AssertEqual(0, State.Builds.Length, "the rebuild waits")))
	; host-bound: a real SetTimer is watched past ten periods to prove it never repeats
	Sleep(300)
	AssertEqual(1, State.Builds.Length, "one rebuild, never a periodic one")
	AssertEqual("post_pull", State.Builds[1])
}
Test("panel mutation: without a scheduler port the rebuild is one real one-shot", _PNL_WithPull.Bind(_PNL_PullRealTimer))

class _PNL_Flow extends OllamaManagedBootstrap {
	__New(Owned) {
		this.Pulls := []
		this.Runtime := {HasOwner: (*) => Owned}
		this.Target := Map("origin", "http://127.0.0.1:23456")
	}

	PullModel(Model, OnDone := 0, CurrentFn := 0, Repair := false) {
		this.Pulls.Push([Model, OnDone])
		return "managed-answer"
	}
}

_PNL_PullManaged(Base, State) {
	global _LLM_ManagedBootstrap
	Flow := _PNL_Flow(true)
	_LLM_ManagedBootstrap := Flow
	AssertEqual("managed-answer", _LLM_Menu_PullModel("q:1", true, Base, 0, State.Schedule))
	AssertEqual(1, Flow.Pulls.Length)
	AssertEqual("q:1", Flow.Pulls[1][1])
	Flow.Pulls[1][2].Call()
	AssertEqual(1, State.Schedules.Length, "the end of the pull schedules the rebuild")
	AssertEqual(-3000, State.Schedules[1][2])
	State.Schedules[1][1].Call()
	AssertEqual("managed_post_pull", State.Builds[1])
}
for _PNL_Case in ["", "http://localhost:12434", "http://127.0.0.1:23456"]
	Test("panel mutation: an owned runtime pulls natively for endpoint " . (_PNL_Case == "" ? "default" : _PNL_Case),
		_PNL_WithPull.Bind(_PNL_PullManaged.Bind(_PNL_Case)))

_PNL_PullManagedWithoutScheduler(State) {
	global _LLM_ManagedBootstrap
	Flow := _PNL_Flow(true)
	_LLM_ManagedBootstrap := Flow
	_LLM_Menu_PullModel("q:1", true)
	Flow.Pulls[1][2].Call()
	AssertEqual(1, State.Builds.Length, "without a scheduler the rebuild is immediate")
	AssertEqual("managed_post_pull", State.Builds[1])
}
Test("panel mutation: a native pull without a scheduler rebuilds when it ends",
	_PNL_WithPull.Bind(_PNL_PullManagedWithoutScheduler))

_PNL_PullManagedForeign(State) {
	global _LLM_ManagedBootstrap
	Flow := _PNL_Flow(true)
	_LLM_ManagedBootstrap := Flow
	AssertFalse(_LLM_Menu_PullModel("q:1", true, "http://localhost:1", 0, State.Schedule))
	AssertEqual(0, Flow.Pulls.Length)
}
Test("panel mutation: a native pull refuses a foreign endpoint", _PNL_WithPull.Bind(_PNL_PullManagedForeign))

_PNL_PullManagedSkipped(Owned, State) {
	global _LLM_ManagedBootstrap
	Flow := _PNL_Flow(Owned)
	_LLM_ManagedBootstrap := Flow
	AssertTrue(_LLM_Menu_PullModel("q:1", true, "", State.Run, State.Schedule))
	AssertEqual(0, Flow.Pulls.Length, "an explicit launcher or an unowned runtime keeps the terminal pull")
	AssertEqual(_PNL_PullCommand("q:1"), State.Commands[1])
}
Test("panel mutation: an explicit launcher bypasses the owned runtime", _PNL_WithPull.Bind(_PNL_PullManagedSkipped.Bind(true)))
Test("panel mutation: an unowned runtime is not used to pull", _PNL_WithPull.Bind(_PNL_PullManagedSkipped.Bind(false)))





; ================================
; ================================
; ======= 4/ Ollama Delete =======
; ================================
; ================================

/** Runs Body with an isolated menu, auxiliary ownership and delete ledger. */
_PNL_WithDelete(Body) {
	global _LLM_Menu, LLM_OLLAMA_BASE_URL, _LLM_ManagedBootstrap, _LLM_Menu_DeleteReconcilePending
	global _LLM_AuxGeneration, _LLM_AuxOwnerCounter, _LLM_AuxOwners, _LLM_AuxCleanupDebt, _LLM_AuxCleanupDebtCounter
	HadPending := IsSet(_LLM_Menu_DeleteReconcilePending)
	Pending := HadPending ? _LLM_Menu_DeleteReconcilePending : 0
	Saved := [_LLM_Menu, LLM_OLLAMA_BASE_URL, _LLM_ManagedBootstrap, _LLM_AuxGeneration, _LLM_AuxOwnerCounter,
		_LLM_AuxOwners, _LLM_AuxCleanupDebt, _LLM_AuxCleanupDebtCounter]
	try {
		_LLM_Menu := Map("backend", "ollama", "enabled", true)
		LLM_OLLAMA_BASE_URL := "http://localhost:12434"
		_LLM_ManagedBootstrap := 0
		_LLM_AuxGeneration := 5, _LLM_AuxOwnerCounter := 0
		_LLM_AuxOwners := Map(), _LLM_AuxCleanupDebt := Map(), _LLM_AuxCleanupDebtCounter := 0
		_LLM_Menu_DeleteReconcilePending := Map()
		Body.Call()
	} finally {
		LLM_AuxInvalidate("panel_delete_fixture")
		_LLM_Menu := Saved[1], LLM_OLLAMA_BASE_URL := Saved[2], _LLM_ManagedBootstrap := Saved[3]
		_LLM_AuxGeneration := Saved[4], _LLM_AuxOwnerCounter := Saved[5]
		_LLM_AuxOwners := Saved[6], _LLM_AuxCleanupDebt := Saved[7], _LLM_AuxCleanupDebtCounter := Saved[8]
		_LLM_Menu_DeleteReconcilePending := HadPending ? Pending : unset
	}
}

_PNL_DeleteNeverAsks(Kind) {
	global _LLM_Menu
	switch Kind {
		case "no menu": _LLM_Menu := 0
		case "api backend": _LLM_Menu["backend"] := "api"
		case "no backend": _LLM_Menu.Delete("backend")
	}
	Asked := []
	; A refused delete must not supersede the request already waiting for that model.
	Waiting := LLM_AuxBegin("menu_delete:q:1", Map("backend", "ollama", "endpoint", "http://localhost:12434", "identity", "q:1"))
	Name := Kind == "no tag" ? "" : "q:1"
	AssertFalse(_LLM_Menu_PromptDeleteCachedModel(Name, (*) => (Asked.Push(1), "Yes")), Kind)
	AssertEqual(0, Asked.Length, Kind)
	AssertEqual(1, _LLM_AuxOwners.Count, Kind)
	AssertTrue(LLM_AuxIsCurrent(Waiting), Kind . " leaves the waiting request current")
}
for _PNL_Kind in ["no menu", "api backend", "no backend", "no tag"]
	Test("panel mutation: a delete asks nothing with " . _PNL_Kind, _PNL_WithDelete.Bind(_PNL_DeleteNeverAsks.Bind(_PNL_Kind)))

_PNL_DeleteQuestion() {
	global _LLM_Menu_DeleteReconcilePending, _LLM_AuxOwners
	Asked := []
	AssertFalse(_LLM_Menu_PromptDeleteCachedModel("named:7b", (Body, Title, Options) => (Asked.Push([Body, Title, Options]), "No")))
	AssertEqual(1, Asked.Length)
	AssertEqual(StrReplace(t("menu.llm.delete_model_body"), "%s", "named:7b"), Asked[1][1])
	AssertEqual(t("menu.llm.delete_model_title"), Asked[1][2])
	AssertEqual("YesNo Icon!", Asked[1][3])
	AssertEqual(0, _LLM_AuxOwners.Count, "a refusal retires the request")
	AssertEqual(0, _LLM_Menu_DeleteReconcilePending.Count)
}
Test("panel mutation: the delete question names the model and a No retires it",
	_PNL_WithDelete.Bind(_PNL_DeleteQuestion))

_PNL_DeleteOtherAnswer(Answer) {
	global _LLM_Menu_DeleteReconcilePending, _LLM_AuxOwners
	Dir := _LTATO_UniqueDir("panel_delete")
	State := {Runs: 0, Callback: 0, Tag: "", Owner: 0}
	try {
		AssertFalse(_LLM_Menu_PromptDeleteCachedModel("q:1", (*) => Answer, _PNL_DeletePort(Dir, State)))
		AssertEqual(0, State.Runs, "only Yes deletes")
		AssertEqual(0, _LLM_Menu_DeleteReconcilePending.Count)
		AssertEqual(0, _LLM_AuxOwners.Count)
	} finally {
		LLM_AuxInvalidate("panel_delete_other_answer")
		if DirExist(Dir)
			_LTATO_DeleteDir(Dir)
	}
}
for _PNL_Case in ["", "Cancel", "Timeout"]
	Test("panel mutation: a delete needs an explicit Yes, not [" . _PNL_Case . "]",
		_PNL_WithDelete.Bind(_PNL_DeleteOtherAnswer.Bind(_PNL_Case)))

_PNL_DeletePort(Dir, State) {
	return Map("temp_dir", (*) => Dir, "write", FSWrite, "delete", FSDelete,
		"run", _PNL_DeleteRun.Bind(State), "poll", _PNL_DeletePoll.Bind(State), "tick", (*) => 992,
		"terminate_process", (*) => true, "wait_process", (*) => 0, "close_process", (*) => true)
}

_PNL_DeleteRun(State, Command, WorkingDir, Options, &Pid, &ProcessOwner) {
	State.Runs += 1
	Pid := 4242
	ProcessOwner := Map("pid", Pid, "handle", 4243, "released", false)
}

_PNL_DeletePoll(State, ProcessOwner, Payload, Output, Status, ExitPath, Tag, Callback, Started, Owner, Port) {
	State.Callback := Callback
	State.Tag := Tag
	State.Owner := Owner
}

_PNL_DeleteAccepted() {
	global _LLM_Menu_DeleteReconcilePending
	Dir := _LTATO_UniqueDir("panel_delete")
	State := {Runs: 0, Callback: 0, Tag: "", Owner: 0}
	try {
		AssertTrue(_LLM_Menu_PromptDeleteCachedModel("named:7b", (*) => "Yes", _PNL_DeletePort(Dir, State)))
		AssertEqual(1, State.Runs)
		AssertEqual("named:7b", State.Tag)
		AssertEqual(1, _LLM_Menu_DeleteReconcilePending.Count)
		for Token, Debt in _LLM_Menu_DeleteReconcilePending {
			AssertEqual(State.Owner["token"], Token)
			AssertEqual("named:7b", Debt["name"])
			AssertEqual("named:7b", Debt["tag"])
		}
		AssertTrue(LLM_AuxIsCurrent(State.Owner), "the accepted request keeps its owner")
	} finally {
		LLM_AuxInvalidate("panel_delete_accepted")
		if DirExist(Dir)
			_LTATO_DeleteDir(Dir)
	}
}
Test("panel mutation: a confirmed delete hands over to the transport and keeps its debt",
	_PNL_WithDelete.Bind(_PNL_DeleteAccepted))

_PNL_DeleteAnswered(Change) {
	global LLM_OLLAMA_BASE_URL, _LLM_Menu_DeleteReconcilePending, _LLM_AuxOwners, _LOGGER_TEST_SINK
	global _LLM_MenuBuildCoordinator, _LOGGER_WARN_ENABLED, _LOGGER_FLUSH_ACTIVE, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS
	HadCoordinator := IsSet(_LLM_MenuBuildCoordinator)
	Saved := [HadCoordinator ? _LLM_MenuBuildCoordinator : 0, _LOGGER_TEST_SINK, _LOGGER_WARN_ENABLED,
		_LOGGER_FLUSH_ACTIVE, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS]
	Dir := _LTATO_UniqueDir("panel_delete")
	State := {Runs: 0, Callback: 0, Tag: "", Owner: 0}
	Lines := [], Terminated := []
	try {
		_LLM_MenuBuildCoordinator := LLMMenuBuildCoordinator((*) => true, (*) => false)
		_LOGGER_TEST_SINK := (Line) => Lines.Push(Line)
		_LOGGER_WARN_ENABLED := true, _LOGGER_FLUSH_ACTIVE := true
		_LOGGER_PENDING := [], _LOGGER_PENDING_ERRORS := []
		Port := _PNL_DeletePort(Dir, State)
		Port["terminate_process"] := (*) => (Terminated.Push(1), true)
		if Change == "endpoint during launch"
			Port["poll"] := MovedPoll
		Asked := Change == "endpoint during question"
			? (*) => (LLM_OLLAMA_BASE_URL := "http://localhost:1", "Yes") : (*) => "Yes"
		Accepted := _LLM_Menu_PromptDeleteCachedModel("named:7b", Asked, Port)
		if Change == "endpoint during question" {
			AssertFalse(Accepted)
			AssertEqual(0, State.Runs, "a stale daemon receives no delete")
			AssertEqual(0, _LLM_Menu_DeleteReconcilePending.Count)
		} else if Change == "endpoint during launch" {
			AssertTrue(Accepted)
			AssertEqual(0, _LLM_Menu_DeleteReconcilePending.Count, "a replaced daemon leaves no debt")
			AssertFalse(LLM_AuxIsCurrent(State.Owner))
			AssertEqual(1, Terminated.Length, "the launched child is canceled with its request")
		} else {
			State.Callback.Call(false)
			Found := false
			for Line in Lines
				Found := Found || InStr(Line, "Model cache delete failed for 'named:7b' (tag 'named:7b').")
			AssertTrue(Found, "the failed delete names its model")
			AssertEqual(0, _LLM_Menu_DeleteReconcilePending.Count)
		}
	} finally {
		LLM_AuxInvalidate("panel_delete_answered")
		_LLM_MenuBuildCoordinator := HadCoordinator ? Saved[1] : unset
		_LOGGER_TEST_SINK := Saved[2], _LOGGER_WARN_ENABLED := Saved[3], _LOGGER_FLUSH_ACTIVE := Saved[4]
		_LOGGER_PENDING := Saved[5], _LOGGER_PENDING_ERRORS := Saved[6]
		if DirExist(Dir)
			_LTATO_DeleteDir(Dir)
	}

	MovedPoll(Args*) {
		_PNL_DeletePoll(State, Args*)
		global LLM_OLLAMA_BASE_URL := "http://localhost:1"
	}
}
for _PNL_Kind in ["endpoint during question", "endpoint during launch", "failure answer"]
	Test("panel mutation: a delete handles the " . _PNL_Kind, _PNL_WithDelete.Bind(_PNL_DeleteAnswered.Bind(_PNL_Kind)))

_PNL_DeleteTransportRefusal() {
	global _LLM_Menu_DeleteReconcilePending, _LLM_AuxOwners
	AssertFalse(_LLM_Menu_PromptDeleteCachedModel("q:1", (*) => "Yes", Map("write", "not callable")),
		"a transport that refuses before launch accepts nothing")
	AssertEqual(0, _LLM_Menu_DeleteReconcilePending.Count)
	AssertEqual(0, _LLM_AuxOwners.Count)
}
Test("panel mutation: a transport refusal clears the delete debt and owner",
	_PNL_WithDelete.Bind(_PNL_DeleteTransportRefusal))

_PNL_DeleteConfirmationFence() {
	global _LLM_Menu
	Owner := _LLM_Menu_BeginOllamaAux("menu_delete:q:1", "q:1", LLM_OllamaCaptureOriginCustody())
	MenuState := _LLM_Menu
	AssertTrue(_LLM_Menu_DeleteConfirmationCurrent(Owner, MenuState))
	_LLM_Menu := MenuState.Clone()
	AssertFalse(_LLM_Menu_DeleteConfirmationCurrent(Owner, MenuState), "another menu state")
	_LLM_Menu := MenuState
	MenuState["backend"] := "api"
	AssertFalse(_LLM_Menu_DeleteConfirmationCurrent(Owner, MenuState), "another backend")
	MenuState["backend"] := "ollama"
	Endpoint := Owner["endpoint"]
	Owner["endpoint"] := "http://localhost:1"
	AssertFalse(_LLM_Menu_DeleteConfirmationCurrent(Owner, MenuState), "another endpoint")
	Owner["endpoint"] := Endpoint
	LLM_AuxFinish(Owner)
	AssertFalse(_LLM_Menu_DeleteConfirmationCurrent(Owner, MenuState), "a finished request")
}
Test("panel mutation: a delete confirmation needs its menu, request and origin",
	_PNL_WithDelete.Bind(_PNL_DeleteConfirmationFence))

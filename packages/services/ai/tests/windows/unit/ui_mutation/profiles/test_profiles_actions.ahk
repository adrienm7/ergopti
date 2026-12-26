; tests/unit/ai/ui_mutation/test_profiles_actions.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: profile commands
; DESCRIPTION:
; What each profile command asks of the transaction, the dialogs and the editor:
; the exact arguments, the refusal paths and the Critical state they restore.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===================================
; ===================================
; ======= 1/ Recording ports ========
; ===================================
; ===================================

global _PRF_Commits := []
global _PRF_CommitResult := 1

_PRF_Commit(Context, MutateFn, ApplyFn := 0, WriterFn := 0, NotifyFn := 0,
		AcquireFn := 0, SettleFn := 0, CollectFn := 0, PrepareFn := 0, PublishFn := 0, *) {
	global _PRF_Commits, _PRF_CommitResult
	_PRF_Commits.Push({context: Context, mutate: MutateFn, apply: ApplyFn, writer: WriterFn,
		notify: NotifyFn, acquire: AcquireFn, settle: SettleFn, collect: CollectFn,
		prepare: PrepareFn, publish: PublishFn, critical: A_IsCritical})
	return _PRF_CommitResult
}

_PRF_Report(Context, NotifyFn := 0, Detail := "", *) {
	_PRF_Record("report", Context, NotifyFn, Detail, A_IsCritical)
	return "reported"
}

_PRF_Actions(Body) {
	global _PRF_Commits, _PRF_CommitResult, _PRF_Calls
	_PRF_Commits := [], _PRF_CommitResult := 1, _PRF_Calls := []
	_PRF_Stub(LLM_Menu_CommitMutation, _PRF_Commit)
	_PRF_Stub(ConfigReportPersistenceFailure, _PRF_Report)
	Body()
}

; Captured-source flows need the real private file.
_PRF_ActionWorld(Body) {
	_PRF_World(_PRF_Actions.Bind(Body))
}

_PRF_Confirm(Answers, Body, Title, Options) {
	_PRF_Record("confirm", Body, Title, Options, A_IsCritical)
	return Answers.RemoveAt(1)
}

_PRF_CallsNamed(Name) {
	global _PRF_Calls
	Out := []
	for Entry in _PRF_Calls
		if Entry[1] == Name
			Out.Push(Entry)
	return Out
}





; ====================================
; ====================================
; ======= 2/ Management dialog =======
; ====================================
; ====================================

_PRF_DialogUseBody() {
	global _LLM_Menu, _PRF_Commits, ConfigurationFile
	Profile := _LLM_Menu["user_profiles"][2]
	Port := Map("confirm", _PRF_Confirm.Bind(["Yes"]), "notify", (M, O) => _PRF_Record("notify", M, O),
		"acquire", "A", "settle", "S")
	AssertEqual(1, LLM_Menu_OnUserProfileClick(Profile, Port) ? 1 : 0)
	Confirm := _PRF_CallsNamed("confirm")
	AssertEqual(1, Confirm.Length)
	AssertEqual(t("menu.profiles.use_profile") . "`n" . t("menu.profiles.edit_profile") . "`n"
		. t("menu.profiles.delete_profile"), Confirm[1][2])
	AssertEqual("Two", Confirm[1][3])
	AssertEqual("3 32", Confirm[1][4])
	AssertEqual(1, _PRF_Commits.Length)
	Commit := _PRF_Commits[1]
	AssertEqual("the LLM profile selection", Commit.context)
	AssertTrue(Commit.apply == _LLM_Menu_ApplyManualProfileCommitted)
	AssertTrue(Commit.collect == _LLM_Menu_ProfileProjectionUpdates)
	AssertEqual("A", Commit.acquire)
	AssertEqual("S", Commit.settle)
	Candidate := LLM_Menu_DeepClone(_LLM_Menu)
	Commit.mutate.Call(Candidate)
	AssertEqual("u2", Candidate["profile_id"], "the clicked profile is the one selected")
	Receipt := Commit.prepare.Call(Map())
	AssertTrue(Receipt is Map && Receipt["path"] == ConfigurationFile, "the publication is bound to the opening source")
	AssertEqual(1, Commit.writer.Call(ConfigurationFile, [{Section: "llm.profiles", Key: "active", Value: "u2"}]) ? 1 : 0)
	AssertEqual(1, Receipt["native_ack"])
	Commit.notify.Call("m", Map("title", "x", "level", "error"))
	AssertEqual(t("onboarding.done.restart_required"), _PRF_CallsNamed("notify")[1][2],
		"the notice knows the write was acknowledged")
}
Test("profiles actions: Use selects the clicked profile through the opening source", _PRF_ActionWorld.Bind(_PRF_DialogUseBody))

_PRF_DialogEditBody() {
	_PRF_Stub(LLM_Menu_PromptEditProfile, (Profile, Port := 0, Source := 0) => _PRF_Record("edit", Profile, Port, Source))
	Profile := Map("label", "Only label")
	Port := Map("confirm", _PRF_Confirm.Bind(["No"]))
	AssertEqual(1, LLM_Menu_OnUserProfileClick(Profile, Port) ? 1 : 0)
	Edit := _PRF_CallsNamed("edit")
	AssertEqual(1, Edit.Length)
	AssertTrue(Edit[1][2] == Profile && Edit[1][3] == Port && Edit[1][4] is Map)
	AssertEqual("Only label", _PRF_CallsNamed("confirm")[1][3])
	AssertEqual(1, LLM_Menu_OnUserProfileClick(Map("id", "idOnly"), Map("confirm", _PRF_Confirm.Bind(["No"]))) ? 1 : 0)
	AssertEqual("idOnly", _PRF_CallsNamed("confirm")[2][3], "without a label the id names it")
}
Test("profiles actions: Edit hands the profile, port and source to the editor", _PRF_ActionWorld.Bind(_PRF_DialogEditBody))

_PRF_DialogDeleteBody() {
	global _LLM_Menu, _PRF_Commits, _PRF_CommitResult
	Profile := _LLM_Menu["user_profiles"][1]
	for Answer in ["No", "Cancel", ""] {
		AssertEqual(1, LLM_Menu_OnUserProfileClick(Profile, Map("confirm", _PRF_Confirm.Bind(["Cancel", Answer]))) ? 1 : 0,
			"a declined removal is handled: " . Answer)
	}
	AssertEqual(0, _PRF_Commits.Length)
	Second := _PRF_CallsNamed("confirm")[2]
	AssertEqual(t("menu.profiles.delete_profile") . " ?", Second[2])
	AssertEqual("One", Second[3])
	AssertEqual("4 48", Second[4])
	AssertEqual(1, LLM_Menu_OnUserProfileClick(Profile, Map("confirm", _PRF_Confirm.Bind([""]))) ? 1 : 0)
	AssertEqual(0, _PRF_Commits.Length, "a dismissed dialog does nothing")

	_PRF_CommitResult := 0
	Port := Map("confirm", _PRF_Confirm.Bind(["Cancel", "Yes"]))
	AssertEqual(0, LLM_Menu_OnUserProfileClick(Profile, Port), "the removal result is returned")
	Commit := _PRF_Commits[1]
	AssertEqual("the custom LLM profile removal", Commit.context)
	AssertTrue(Commit.apply == _LLM_Menu_ApplyProfileCommitted)
	AssertTrue(Commit.collect == _LLM_Menu_ProfileProjectionUpdates)
	AssertEqual(0, Commit.acquire)
	AssertEqual(0, Commit.settle)
	Candidate := LLM_Menu_DeepClone(_LLM_Menu)
	Commit.mutate.Call(Candidate)
	AssertEqual(1, Candidate["user_profiles"].Length)
	AssertEqual("u2", Candidate["user_profiles"][1]["id"])
	AssertTrue(Commit.prepare.Call(Map()) is Map)
	Custom := (*) => true
	Port := Map("confirm", _PRF_Confirm.Bind(["Cancel", "Yes"]), "apply", Custom, "collect", "C")
	LLM_Menu_OnUserProfileClick(Profile, Port)
	AssertTrue(_PRF_Commits[2].apply == Custom)
	AssertEqual("C", _PRF_Commits[2].collect)
}
Test("profiles actions: removal needs the second Yes", _PRF_ActionWorld.Bind(_PRF_DialogDeleteBody))

_PRF_DialogRefusalBody() {
	global _LLM_Menu, _PRF_Commits
	Profile := _LLM_Menu["user_profiles"][1]
	_LLM_Menu["profile_id"] := "u2"
	Port := Map("confirm", _PRF_Confirm.Bind(["Yes"]), "notify", "N")
	AssertEqual("reported", LLM_Menu_OnUserProfileClick(Profile, Port))
	Report := _PRF_CallsNamed("report")[1]
	AssertEqual("the custom LLM profile action", Report[2])
	AssertEqual("N", Report[3])
	AssertEqual("the opening configuration source is unavailable", Report[4])
	AssertEqual(0, _PRF_CallsNamed("confirm").Length, "no dialog without a source")
	AssertEqual(0, _PRF_Commits.Length)
	AssertThrows(LLM_Menu_OnUserProfileClick.Bind(Profile, 5))
}
Test("profiles actions: a stale source refuses before any dialog", _PRF_ActionWorld.Bind(_PRF_DialogRefusalBody))




; =====================================
; =====================================
; ======= 3/ Editor commands ==========
; =====================================
; =====================================

_PRF_TryOpenStub(Existing, Source := 0) {
	_PRF_Record("open", Existing, Source, A_IsCritical)
	return "opened"
}

_PRF_EditorCommandsBody() {
	global _LLM_Menu
	_PRF_Stub(_PromptEdWeb_TryOpen, _PRF_TryOpenStub)
	AssertEqual("opened", LLM_Menu_PromptCreateProfile())
	Open := _PRF_CallsNamed("open")[1]
	AssertEqual(0, Open[2], "a creation has no existing profile")
	AssertTrue(Open[3] is Map)
	Profile := _LLM_Menu["user_profiles"][1]
	AssertEqual("opened", LLM_Menu_PromptEditProfile(Profile))
	Open := _PRF_CallsNamed("open")[2]
	AssertTrue(Open[2] == Profile && Open[3] is Map)
	Source := _LLM_Menu_CaptureProfileSource()
	LLM_Menu_PromptEditProfile(Profile, 0, Source)
	AssertTrue(_PRF_CallsNamed("open")[3][3] == Source, "the chooser's source is reused")
	Unbound := Source.Clone(), Unbound["snapshot_ready"] := 0
	AssertEqual("reported", LLM_Menu_PromptEditProfile(Profile, Map("notify", "N"), Unbound))
	Report := _PRF_CallsNamed("report")[1]
	AssertEqual("the custom LLM profile edit", Report[2])
	AssertEqual("N", Report[3])
	AssertEqual("the opening configuration source is unavailable", Report[4])
	_LLM_Menu["profile_id"] := "u2"
	AssertEqual("reported", LLM_Menu_PromptCreateProfile(Map("notify", "M")))
	Report := _PRF_CallsNamed("report")[2]
	AssertEqual("the custom LLM profile creation", Report[2])
	AssertEqual("M", Report[3])
	AssertEqual("the opening configuration source is unavailable", Report[4])
	AssertEqual("reported", LLM_Menu_PromptEditProfile(Profile), "a failed capture refuses the edit")
	AssertEqual(3, _PRF_CallsNamed("open").Length)
}
Test("profiles actions: Create and Edit open the editor on a current source", _PRF_ActionWorld.Bind(_PRF_EditorCommandsBody))

_PRF_CriticalBody() {
	global _LLM_Menu
	_PRF_Stub(_PromptEdWeb_TryOpen, _PRF_TryOpenStub)
	_PRF_Stub(LLM_AppIdentity_Normalize, (App) => (_PRF_Record("normalize", A_IsCritical), "slack"))
	Profile := _LLM_Menu["user_profiles"][1]
	Calls := [() => LLM_Menu_PromptCreateProfile(), () => LLM_Menu_PromptEditProfile(Profile),
		() => LLM_Menu_OnUserProfileClick(Profile, Map("confirm", _PRF_Confirm.Bind([""]))),
		() => LLM_Menu_CloneActiveBuiltinProfile(), () => _LLM_Menu_AddOverrideForActiveApp()]
	_LLM_Menu["profile_id"] := "u1"
	for Index, Call in Calls {
		Critical(37)
		try {
			Call()
			AssertEqual(37, A_IsCritical, "command " . Index . " restores the caller's Critical interval")
		} finally Critical("Off")
	}
	AssertEqual(0, _PRF_CallsNamed("open")[1][4], "the editor opens outside Critical")
	AssertEqual(0, _PRF_CallsNamed("open")[2][4])
	AssertEqual(0, _PRF_CallsNamed("confirm")[1][5], "dialogs run outside Critical")
	AssertEqual(0, _PRF_CallsNamed("normalize")[1][2])
}
Test("profiles actions: commands run outside an inherited Critical and restore it", _PRF_ActionWorld.Bind(_PRF_CriticalBody))





; ======================================
; ======================================
; ======= 4/ Clone and overrides =======
; ======================================
; ======================================

_PRF_CloneBody() {
	global _LLM_Menu, _PRF_Commits, _PRF_CommitResult
	_PRF_Stub(LLM_Menu_PromptEditProfile, (Profile, *) => _PRF_Record("edit", Profile))
	Source := Map("system_single", "SS", "system_multi", "SM", "system_multi_template", "ST", "batch", true)
	Chosen := [Source]
	_PRF_Stub(LLM_GetActiveProfile, (Id, Users) => (_PRF_Record("active", Id, Users), Chosen[1]))
	_LLM_Menu["profile_id"] := "basic"
	Before := A_TickCount
	AssertEqual(1, LLM_Menu_CloneActiveBuiltinProfile() ? 1 : 0)
	After := A_TickCount
	Asked := _PRF_CallsNamed("active")[1]
	AssertEqual("basic", Asked[2])
	AssertTrue(Asked[3] == _LLM_Menu["user_profiles"])
	Commit := _PRF_Commits[1]
	AssertEqual("the built-in LLM profile clone", Commit.context)
	AssertTrue(Commit.apply == _LLM_Menu_ApplyProfileCommitted)
	Clone := _PRF_CallsNamed("edit")[1][2]
	Label := t("llm.profile.basic.label")
	Prefix := "user_" . LLM_Menu_Slugify(Label) . "_"
	AssertEqual(1, InStr(Clone["id"], Prefix), Clone["id"])
	Tick := Integer(SubStr(Clone["id"], StrLen(Prefix) + 1))
	AssertTrue(Tick >= Before && Tick <= After)
	AssertEqual(Label . " " . t("menu.profiles.copy_suffix"), Clone["label"])
	AssertEqual("SS", Clone["system_single"])
	AssertEqual("SM", Clone["system_multi"])
	AssertEqual("ST", Clone["system_multi_template"])
	AssertEqual(1, Clone["batch"] ? 1 : 0)
	Candidate := LLM_Menu_DeepClone(_LLM_Menu)
	Commit.mutate.Call(Candidate)
	AssertEqual(3, Candidate["user_profiles"].Length)
	AssertEqual(Clone["id"], Candidate["profile_id"])

	for Vector in [Map(), Map("batch", false)] {
		Chosen[1] := Vector
		LLM_Menu_CloneActiveBuiltinProfile()
		Clone := _PRF_CallsNamed("edit")[_PRF_CallsNamed("edit").Length][2]
		for Key in ["system_single", "system_multi", "system_multi_template"]
			AssertEqual("", Clone[Key], Key)
		AssertEqual(0, Clone["batch"] ? 1 : 0)
	}
	Edits := _PRF_CallsNamed("edit").Length
	_PRF_CommitResult := 0
	AssertEqual(0, LLM_Menu_CloneActiveBuiltinProfile(), "a refused clone is refused")
	AssertEqual(Edits, _PRF_CallsNamed("edit").Length, "nothing is edited after a refusal")
	Commits := _PRF_Commits.Length
	Chosen[1] := 0
	AssertEqual("", LLM_Menu_CloneActiveBuiltinProfile())
	AssertEqual(Commits, _PRF_Commits.Length, "no source profile, no transaction")
}
Test("profiles actions: cloning copies the source prompt and opens the copy", _PRF_World.Bind(_PRF_Actions.Bind(_PRF_CloneBody)))

_PRF_OverrideCommandsBody() {
	global _LLM_Menu, _PRF_Commits, _PRF_CommitResult
	App := ["Slack.exe"]
	_PRF_Stub(LLM_AppIdentity_Normalize, (Value) => App[1])
	App[1] := ""
	AssertEqual(0, _LLM_Menu_AddOverrideForActiveApp(), "an unidentified application is refused")
	AssertEqual(0, _PRF_Commits.Length)
	App[1] := "slack"
	_PRF_CommitResult := "answer"
	AssertEqual("answer", _LLM_Menu_AddOverrideForActiveApp())
	Commit := _PRF_Commits[1]
	AssertEqual("the active-application profile override", Commit.context)
	AssertTrue(Commit.apply == _LLM_Menu_ApplyStandardCommitted)
	Candidate := Map("app_profile_overrides", Map(), "profile_id", "raw")
	Commit.mutate.Call(Candidate)
	AssertEqual("raw", Candidate["app_profile_overrides"]["slack"])

	_LLM_Menu["app_profile_overrides"] := Map("code", "raw")
	AssertEqual(0, _LLM_Menu_ClearOverrideFor("slack"))
	_LLM_Menu["app_profile_overrides"] := []
	AssertEqual(0, _LLM_Menu_ClearOverrideFor("code"))
	AssertEqual(1, _PRF_Commits.Length)
	_LLM_Menu["app_profile_overrides"] := Map("code", "raw")
	AssertEqual("answer", _LLM_Menu_ClearOverrideFor("code"))
	Commit := _PRF_Commits[2]
	AssertEqual("the application profile override removal", Commit.context)
	AssertTrue(Commit.apply == _LLM_Menu_ApplyStandardCommitted)
	Candidate := Map("app_profile_overrides", Map("code", "raw"))
	Commit.mutate.Call(Candidate)
	AssertEqual(0, Candidate["app_profile_overrides"].Count)

	AssertEqual("answer", _LLM_Menu_ToggleAutoProfile())
	Commit := _PRF_Commits[3]
	AssertEqual("the automatic LLM profile setting", Commit.context)
	AssertTrue(Commit.mutate == _LLM_Menu_ToggleAutoProfileCandidate)
	AssertTrue(Commit.apply == _LLM_Menu_ApplyStandardCommitted)
}
Test("profiles actions: override and auto-detect commands", _PRF_With.Bind(_PRF_Actions.Bind(_PRF_OverrideCommandsBody)))

_PRF_RowIndex(Rows, Label) {
	for Index, Row in Rows
		if Row.Get("label", "") == Label
			return Index
	return 0
}

_PRF_PerAppBody() {
	global _LLM_Menu
	_PRF_Stub(_LLM_Menu_AddOverrideForActiveApp, () => _PRF_Record("add"))
	_PRF_Stub(_LLM_Menu_ClearOverrideFor, (App) => _PRF_Record("clear", App))
	_LLM_Menu["app_profile_overrides"] := Map()
	Empty := _LLM_Menu_PerAppProfileRows()
	_LLM_Menu["app_profile_overrides"] := "not a map"
	AssertEqual(Empty.Length, _LLM_Menu_PerAppProfileRows().Length)
	_LLM_Menu["app_profile_overrides"] := Map("slack", "u1")
	_LLM_Menu["user_profiles"] := [_PRF_Profile("u1", "Formal")]
	Rows := _LLM_Menu_PerAppProfileRows()
	Index := _PRF_RowIndex(Rows, "slack  →  Formal")
	AssertTrue(Index > 0, "one row per override")
	AssertTrue(Rows.Length > Empty.Length)
	for Row in Empty
		AssertFalse(InStr(Row.Get("label", ""), "→"))
	Rows[Index]["action"].Call()
	AssertEqual("slack", _PRF_CallsNamed("clear")[1][2])
	Ran := 0
	for Row in Empty
		if Row.Has("action") {
			Row["action"].Call()
			Ran += 1
		}
	AssertEqual(1, Ran, "without overrides only the add command is clickable")
	AssertEqual(1, _PRF_CallsNamed("add").Length)
	_PRF_Stub(MenuRenderer_TemplateRows, (Args*) => false)
	AssertThrows(_LLM_Menu_PerAppProfileRows, "a refused declaration is an error")
}
Test("profiles actions: the per-application submenu rows", _PRF_With.Bind(_PRF_PerAppBody))

_PRF_FrameWiringBody() {
	global _LLM_Menu
	_PRF_Stub(LLM_Menu_PromptCreateProfile, (*) => _PRF_Record("create"))
	_PRF_Stub(LLM_Menu_CloneActiveBuiltinProfile, (*) => _PRF_Record("clone"))
	_PRF_Stub(_LLM_Menu_ToggleAutoProfile, (*) => _PRF_Record("toggle"))
	_LLM_Menu["profile_id"] := "basic"
	_LLM_Menu["auto_profile_for_model"] := true
	Rows := _LLM_Menu_ProfileRows()
	for Vector in [["menu.profiles.create_profile", "create"], ["menu.profiles.clone_builtin", "clone"],
			["menu.profiles.auto_detect", "toggle"]] {
		Index := _PRF_RowIndex(Rows, t(Vector[1]))
		AssertTrue(Index > 0, Vector[1])
		Rows[Index]["action"].Call()
		AssertEqual(1, _PRF_CallsNamed(Vector[2]).Length, Vector[1])
	}
	Auto := _PRF_RowIndex(Rows, t("menu.profiles.auto_detect"))
	AssertEqual(1, Rows[Auto]["checked"] ? 1 : 0)
	_LLM_Menu["auto_profile_for_model"] := false
	AssertEqual(0, _LLM_Menu_ProfileRows()[Auto]["checked"] ? 1 : 0)
}
Test("profiles actions: the frame rows reach their own commands", _PRF_With.Bind(_PRF_FrameWiringBody))





; ====================================
; ====================================
; ======= 5/ Command readiness =======
; ====================================
; ====================================

_PRF_Readiness() {
	for Vector in [[0, 1], [1, 1], [2, 0], [-1, 0], ["0", 0], ["1", 0], [0.0, 0], [Map(), 0]]
		AssertEqual(Vector[2], _LLM_Menu_CreateProfileReady(((V) => () => V)(Vector[1])) ? 1 : 0, "vector " . A_Index)
	AssertEqual(0, _LLM_Menu_CreateProfileReady(5) ? 1 : 0, "an unreadable pause state refuses")
	for Make in [_LLM_Menu_CreateProfileRow, _LLM_Menu_CloneProfileRow] {
		Opened := []
		Row := Make((*) => (Opened.Push(1), "done"))
		AssertEqual("done", Row["action"].Call())
		AssertEqual(1, Opened.Length, "the default pause reader is the live one")
	}
}
Test("profiles actions: only an exact pause reading admits a command", _PRF_Readiness)

_PRF_AppliedBody() {
	_PRF_Stub(_LLM_Menu_ApplyStandardCommitted, (*) => (_PRF_Record("apply"), 0))
	AssertEqual(1, _LLM_Menu_ApplyProfileCommitted("candidate"))
	AssertEqual(1, _PRF_CallsNamed("apply").Length)
}
Test("profiles actions: a committed profile runs the standard apply", _PRF_With.Bind(_PRF_AppliedBody))

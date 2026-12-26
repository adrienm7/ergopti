; tests/unit/ai/ui_mutation/profile_kill/test_profkill_menu.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: profile menu commands
; DESCRIPTION:
; The submenu builder, the guarded rows, injected pause readers, the dialog
; ports and the default dialog of the profile commands.
; ==============================================================================

#Requires AutoHotkey v2.0






; ===================================
; ===================================
; ======= 1/ Submenu and rows =======
; ===================================
; ===================================

_PKM_Submenu() {
	Seen := []
	_PRF_Stub(MenuRenderer_FillFromList, (Target, Menu_, Entry, Provider) => Seen.Push([Target, Menu_, Entry, Provider]))
	_PRF_Stub(_LLM_Menu_ProfileRows, () => "profile rows")
	Built := LLM_Menu_BuildProfileMenu()
	AssertTrue(Built is Menu)
	AssertEqual(1, Seen.Length)
	AssertTrue(Seen[1][1] == Built, "the returned menu is the filled one")
	AssertEqual("llm_menu", Seen[1][2])
	AssertEqual("llm_profile", Seen[1][3])
	AssertEqual("profile rows", Seen[1][4].Call())
}
Test("profkill menu: the submenu is filled from the profile rows", _PRF_With.Bind(_PKM_Submenu))

_PKM_Guarded() {
	global _LLM_Menu
	Reason := [""]
	_PRF_Stub(_LLM_Menu_ConfigBlockReason, () => Reason[1])
	_PRF_Stub(LLM_Menu_PromptCreateProfile, (*) => _PRF_Record("create"))
	Rows := _LLM_Menu_ProfileRows()
	Index := _PRF_RowIndex(Rows, t("menu.profiles.create_profile"))
	Reason[1] := "menu.llm.save_unavailable"
	AssertFalse(Rows[Index]["action"].Call(), "a read-only configuration refuses the click")
	AssertEqual(0, _PRF_CallsNamed("create").Length)
	Reason[1] := ""
	Rows[Index]["action"].Call()
	AssertEqual(1, _PRF_CallsNamed("create").Length)
}
Test("profkill menu: the profile rows are guarded against a read-only configuration", _PRF_With.Bind(_PKM_Guarded))

_PKM_PauseReader() {
	for Make in [_LLM_Menu_CreateProfileRow, _LLM_Menu_CloneProfileRow] {
		Opened := [], Reading := [0]
		Row := Make((*) => (Opened.Push(1), "done"), (*) => Reading[1])
		AssertEqual("done", Row["action"].Call(), "an exact reading admits")
		Reading[1] := 7
		Row["action"].Call()
		AssertEqual(1, Opened.Length, "the injected pause reader decides, not the live one")
		Make((*) => (Opened.Push(2), 0), 5)["action"].Call()
		AssertEqual(1, Opened.Length, "only exactly 0 selects the live reader")
	}
}
Test("profkill menu: an injected pause reader decides each profile command", _PKM_PauseReader)





; ===============================
; ===============================
; ======= 2/ Dialog ports =======
; ===============================
; ===============================

_PKM_DialogPorts() {
	global _LLM_Menu, _PRF_Commits
	Profile := _LLM_Menu["user_profiles"][1]
	Apply := (*) => true
	LLM_Menu_OnUserProfileClick(Profile, Map("confirm", _PRF_Confirm.Bind(["Yes"]), "apply", Apply, "collect", "C"))
	AssertTrue(_PRF_Commits[1].apply == Apply, "Use takes the injected apply")
	AssertEqual("C", _PRF_Commits[1].collect)
	LLM_Menu_OnUserProfileClick(Profile,
		Map("confirm", _PRF_Confirm.Bind(["Cancel", "Yes"]), "acquire", "A", "settle", "S"))
	AssertEqual("A", _PRF_Commits[2].acquire, "removal takes the injected terminal owner")
	AssertEqual("S", _PRF_Commits[2].settle)
}
Test("profkill menu: each dialog branch forwards the injected ports", _PRF_ActionWorld.Bind(_PKM_DialogPorts))

_PKM_Unnamed() {
	Profile := Map("system_single", "x")
	LLM_Menu_OnUserProfileClick(Profile, Map("confirm", _PRF_Confirm.Bind([""])))
	AssertEqual("", _PRF_CallsNamed("confirm")[1][3], "neither label nor id gives an empty title")
}
Test("profkill menu: a profile without id nor label opens an untitled dialog", _PRF_ActionWorld.Bind(_PKM_Unnamed))

_PKM_Box(Seen, Text, Title, Options) {
	Seen.Push([Text, Title, Options])
	return "No"
}

_PKM_DefaultDialog() {
	global _LLM_Menu, _PRF_Commits
	Seen := []
	_PRF_Stub(LLM_Menu_PromptEditProfile, (Profile, *) => _PRF_Record("edit", Profile))
	TestMsgBoxResponder(_PKM_Box.Bind(Seen))
	try LLM_Menu_OnUserProfileClick(_LLM_Menu["user_profiles"][1])
	finally TestMsgBoxResponder("")
	AssertEqual(1, Seen.Length, "without a port the driver's own dialog asks")
	AssertEqual(WindowTitle("One"), Seen[1][2])
	AssertEqual(1, _PRF_CallsNamed("edit").Length)
}
Test("profkill menu: the management dialog defaults to the driver's message box", _PRF_ActionWorld.Bind(_PKM_DefaultDialog))





; ===============================================
; ===============================================
; ======= 3/ Active application and clone =======
; ===============================================
; ===============================================

_PKM_ActiveWindow() {
	Asked := [], Answer := ["Slack.exe"]
	_PRF_Stub(WinGetProcessName, (Title := unset, *) => (Asked.Push(IsSet(Title) ? Title : "unset"), Answer[1]))
	_PRF_Stub(LLM_AppIdentity_Normalize, (App) => (_PRF_Record("normalize", App), ""))
	AssertFalse(_LLM_Menu_AddOverrideForActiveApp())
	AssertEqual(1, Asked.Length)
	AssertEqual("A", Asked[1], "the focused window is the one asked about")
	AssertEqual("Slack.exe", _PRF_CallsNamed("normalize")[1][2])
}
Test("profkill menu: the override reads the focused application", _PRF_With.Bind(_PKM_ActiveWindow))

_PKM_CloneCritical() {
	global _LLM_Menu, _PRF_Commits
	_PRF_Stub(LLM_Menu_PromptEditProfile, (Profile, *) => _PRF_Record("edit", A_IsCritical))
	_LLM_Menu["profile_id"] := "basic"
	Critical(29)
	try {
		LLM_Menu_CloneActiveBuiltinProfile()
		AssertEqual(29, A_IsCritical)
	} finally Critical("Off")
	AssertEqual(0, _PRF_Commits[1].critical, "the clone transaction runs outside Critical")
	AssertEqual(0, _PRF_CallsNamed("edit")[1][2])
}
Test("profkill menu: a clone leaves an inherited Critical for its transaction", _PRF_ActionWorld.Bind(_PKM_CloneCritical))

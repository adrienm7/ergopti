; tests/unit/ai/ui_mutation/menu/test_refused_choice_notice.ahk

; ==============================================================================
; MODULE: Notice Of A Refused AI Choice Tests
; DESCRIPTION:
; A choice for one application, or for the agent, that the configuration refuses
; is told to the user once and changes nothing, as on macOS and Linux.
; ==============================================================================

#Requires AutoHotkey v2.0

_RCN_RefusedChoices() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		Notices := []
		S.Stub(ConfigFullStateCanPersist, () => false)
		S.Stub(ConfigNewerSchemaReadOnly, () => false)
		S.Stub(ConfigOlderSchemaReadOnly, () => false)
		S.Stub(TOML_TakeCaseTwinRefusal, () => "")
		S.Stub(LLM_AppIdentity_Normalize, (*) => "slack.exe")
		S.Stub(NotifierSend, (Message, *) => Notices.Push(Message))
		_LLM_Menu := Map("profile_id", "basic", "app_profile_overrides", Map("code.exe", "basic"),
			"agent_disabled_apps", ["code.exe"], "agent_mode", "manual")
		for Name, Choice in Map(
				"a prompt for the active application", () => _LLM_Menu_AddOverrideForActiveApp(),
				"the prompt of an application taken back", () => _LLM_Menu_ClearOverrideFor("code.exe"),
				"the applications the agent ignores", () => LLM_Agent_OnAppPickerSave(["slack.exe"], Map())) {
			Notices.Length := 0
			AssertFalse(Choice.Call(), Name . " is refused")
			AssertEqual(1, Notices.Length, Name . ": one notice")
			AssertEqual(t("dialog.bulk_toggle.save_failed"), Notices[1], Name)
		}
		AssertEqual(1, _LLM_Menu["app_profile_overrides"].Count)
		AssertEqual("basic", _LLM_Menu["app_profile_overrides"]["code.exe"])
		AssertEqual("code.exe", _LLM_Menu["agent_disabled_apps"][1])
	}
}
Test("llm menu: a refused choice for an application is told once", _RCN_RefusedChoices)

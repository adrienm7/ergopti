; tests/unit/ai/ui_mutation/test_persist_updates.ahk

; ==============================================================================
; MODULE: AI Menu Persistence Mutation Tests: Full-Save Rows
; DESCRIPTION:
; The private [llm] rows persist.ahk appends to a full-save candidate, their
; order, and every refusal that must leave the candidate untouched.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_Persist_UpdateMenu() => Map(
	"onboarding_seen", true, "app_profile_overrides", Map("notepad", "basic"),
	"user_profiles", [], "nav_modifiers", "shift+ctrl", "disabled_apps", ["A.EXE"],
	"ollama_port", 11500, "api_entry_id", "api-x")

; The rows as comparable Arrays of [section, key, value].
_Persist_Rows(Updates) {
	Rows := []
	for Update in Updates
		Rows.Push([Update.Section, Update.Key, Update.Value])
	return Rows
}

_Persist_ExpectedPrivateRows() => [
	["llm", "ollama_port", 11500],
	["llm", "api_entry_id", "api-x"],
	["llm", "user_profiles", _LLM_Menu_SerializeUserProfiles([])],
	["llm.navigation", "nav_modifiers", ["ctrl", "shift"]],
	["llm.trigger", "disabled_apps", ["a.exe"]]]






; ============================
; ============================
; ======= 2/ Menu rows =======
; ============================
; ============================

_Persist_AppendRows() {
	Updates := []
	AssertEqual(true, _LLM_Menu_AppendPersistedUpdates(Updates, _Persist_UpdateMenu()))
	_Persist_Same(_Persist_ExpectedPrivateRows(), _Persist_Rows(Updates))
}
Test("persist rows: the private rows are appended in order and normalized", _Persist_AppendRows)

_Persist_AppendOptionalRows() {
	Menu := _Persist_UpdateMenu()
	for Key in ["ollama_port", "api_entry_id", "disabled_apps"]
		Menu.Delete(Key)
	Updates := []
	AssertEqual(true, _LLM_Menu_AppendPersistedUpdates(Updates, Menu))
	_Persist_Same([
		["llm", "user_profiles", _LLM_Menu_SerializeUserProfiles([])],
		["llm.navigation", "nav_modifiers", ["ctrl", "shift"]],
		["llm.trigger", "disabled_apps", []]], _Persist_Rows(Updates))
}
Test("persist rows: an absent port or endpoint writes no row", _Persist_AppendOptionalRows)

_Persist_AppendDefaultsToLiveMenu() {
	global _LLM_Menu
	SavedMenu := _LLM_Menu
	try {
		_LLM_Menu := _Persist_UpdateMenu()
		Updates := []
		AssertEqual(true, _LLM_Menu_AppendPersistedUpdates(Updates))
		_Persist_Same(_Persist_ExpectedPrivateRows(), _Persist_Rows(Updates))
	} finally {
		_LLM_Menu := SavedMenu
	}
}
Test("persist rows: the live menu is the default state", _Persist_AppendDefaultsToLiveMenu)

_Persist_AppendRefusals() {
	AssertEqual(false, _LLM_Menu_AppendPersistedUpdates(Map(), _Persist_UpdateMenu()))
	AssertEqual(false, _LLM_Menu_AppendPersistedUpdates("", _Persist_UpdateMenu()))
	Mutations := [
		["api_entry_id", ["x"]],
		["user_profiles", unset],
		["user_profiles", "text"],
		["user_profiles", [Map("id", "missing_required_fields")]],
		["nav_modifiers", unset],
		["nav_modifiers", "hyper"],
		["disabled_apps", "text"],
		["ollama_port", 80]]
	for Mutation in Mutations {
		Menu := _Persist_UpdateMenu()
		if Mutation.Has(2)
			Menu[Mutation[1]] := Mutation[2]
		else
			Menu.Delete(Mutation[1])
		Updates := []
		AssertEqual(false, _LLM_Menu_AppendPersistedUpdates(Updates, Menu),
			"mutation " . A_Index . " " . Mutation[1])
		AssertEqual(0, Updates.Length, "mutation " . A_Index . " must append nothing")
	}
}
Test("persist rows: any invalid private value appends nothing", _Persist_AppendRefusals)






; =============================
; =============================
; ======= 3/ Owned rows =======
; =============================
; =============================

_Persist_OwnedRows() {
	Updates := []
	AssertEqual(true, _LLM_Menu_AppendOwnedPersistedUpdates(Updates, _Persist_UpdateMenu()))
	Expected := [
		["llm", "onboarding_seen", true],
		["llm", "app_profile_overrides", _LLM_Menu_SerializeAppProfileOverrides(Map("notepad", "basic"))]]
	for Row in _Persist_ExpectedPrivateRows()
		Expected.Push(Row)
	_Persist_Same(Expected, _Persist_Rows(Updates))
}
Test("persist rows: the owned rows lead with onboarding and overrides", _Persist_OwnedRows)

_Persist_AssertOwnedThrows(Menu, Message, RowCount) {
	Updates := [], Caught := ""
	try _LLM_Menu_AppendOwnedPersistedUpdates(Updates, Menu)
	catch Error as Err
		Caught := Err.Message
	AssertEqual(Message, Caught)
	AssertEqual(RowCount, Updates.Length, Message)
}

_Persist_OwnedRefusals() {
	Onboarding := "LLM onboarding state could not be serialized into the full-save candidate"
	Menu := _Persist_UpdateMenu()
	Menu.Delete("onboarding_seen")
	_Persist_AssertOwnedThrows(Menu, Onboarding, 0)
	Menu := _Persist_UpdateMenu()
	Menu["onboarding_seen"] := 2
	_Persist_AssertOwnedThrows(Menu, Onboarding, 0)
	Menu := _Persist_UpdateMenu()
	Menu["app_profile_overrides"] := "text"
	_Persist_AssertOwnedThrows(Menu, "Could not serialize LLM app-profile overrides", 1)
	Menu := _Persist_UpdateMenu()
	Menu["nav_modifiers"] := "hyper"
	_Persist_AssertOwnedThrows(Menu,
		"LLM menu persistence fields could not be serialized into the full-save candidate", 2)
}
Test("persist rows: an unserializable owned value throws its own reason", _Persist_OwnedRefusals)

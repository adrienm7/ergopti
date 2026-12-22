; hotstrings/engine/matcher/app_scope.ahk

; ==============================================================================
; MODULE: Hotstring Application Scope
; DESCRIPTION:
; Which hotstrings run in the window in front: hotstrings.disabled_apps silences
; all of them, hotstrings.personal_only_apps all but the user's own. The Windows
; twin of _shared/hotstrings/engine/app_scope.lua; both replay
; _shared/tests/corpus/hotstrings/app_scope_vectors.json.
;
; FEATURES & RATIONALE:
; 1. The foreground hook publishes the scope (GameChatMode,
;    layouts/engine/keylayout/game_chat_mode.ahk), so a keystroke reads one
;    global and asks Windows nothing.
; 2. The matcher asks each candidate (_HSE_WordBoundaryAllows), not the winner: a
;    silenced pack entry leaves its place to a personal one with the same ending.
; 3. Personal means written by the user: their hotstring files, the values of
;    personal_info.toml (the only private entries) and their own code rules.
; ==============================================================================

#Requires AutoHotkey v2.0

/** The scopes, spelled as the shared corpus does. */
class HotstringScope {
	static ALL := "all"
	static PERSONAL := "personal"
	static NONE := "none"
}

; Whether the window in front runs the user's own hotstrings only.
global HSE_PersonalOnly := false

/**
 * The scope of an application.
 * @param {Array} Disabled hotstrings.disabled_apps.
 * @param {Array} PersonalOnly hotstrings.personal_only_apps.
 * @param {String} Platform "windows", "macos" or "linux".
 * @param {String} App The application in front, "" for none.
 * @returns {String} One of HotstringScope.
 */
HotstringAppScope(Disabled, PersonalOnly, Platform, App) {
	if GameChat_AppListed(Disabled, Platform, App)
		return HotstringScope.NONE
	if GameChat_AppListed(PersonalOnly, Platform, App)
		return HotstringScope.PERSONAL
	return HotstringScope.ALL
}

/**
 * Publishes the scope of the window in front to the matcher. A change retires the
 * previews decided under the other scope.
 * @param {String} Scope One of HotstringScope.
 */
HotstringScopePublish(Scope) {
	global HSE_PersonalOnly
	PersonalOnly := Scope == HotstringScope.PERSONAL
	if PersonalOnly == HSE_PersonalOnly
		return
	HSE_PersonalOnly := PersonalOnly
	if IsSet(HSE_AdvanceRuntimeDecisionGeneration)
		HSE_AdvanceRuntimeDecisionGeneration()
}

/**
 * Whether a registered entry is the user's own.
 * @param {Object} Spec
 * @returns {Boolean}
 */
HotstringSpecIsPersonal(Spec) {
	return Spec.HasOwnProp("PersonalSource") || (Spec.HasOwnProp("IsPrivate") && Spec.IsPrivate)
		|| (Spec.HasOwnProp("Category") && Spec.Category = "personal")
}

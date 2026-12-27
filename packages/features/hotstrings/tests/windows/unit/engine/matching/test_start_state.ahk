; tests/unit/hotstrings/engine/matching/test_start_state.ahk

; ==============================================================================
; MODULE: Hotstrings Before The First Key
; DESCRIPTION:
; What the driver believes when it starts: nothing typed, nothing pending, no
; owner, no window open, and the few switches that are on until the settings are
; read. The states are noted as this file loads, before any test runs.
; ==============================================================================

#Requires AutoHotkey v2.0

; Its first values are noted below, so it is loaded before them whatever the order of the files.
#Include %A_ScriptDir%/../hotstrings/ui/personal_info_editor/init.ahk





; ========================
; ========================
; ======= 1/ Start =======
; ========================
; ========================

; Expected value -> the states that have it.
_STS_States() {
	return [["", [
		"_HS_DelimAddGui", "_HsEdWeb_PendingIntentJs", "_HotstringsOverridesPath", "_PIMaskDeclaration",
		"_UserHotstringsLastRepair", "_UserHotstringsProblem", "HSE_LongerRecord", "HSE_LongerWin",
		"HSE_LongerWaiting", "_HSE_LongerIndex", "TypedWordConfirmed", "HSE_Undoable", "HSE_CONSUMED_DELIMITERS",
		"HSE_Buffer", "HSE_PrivateAncestry", "HSE_LastMatch", "HSE_LastEndChar", "HSE_IdleResetSeconds",
		"HSE_ClickResetsWord", "HSE_BackspaceRestoreEnabled", "HSE_BackspaceRestoreWindowMs", "HSE_ReminderMode",
		"HSE_CascadeMaxArrows", "HSE_ArrowResetsWord", "HSE_ShortcutResetsWord", "HSE_TapHoldResetsWord",
		"HSE_MaskFound", "_PrefixBuffer", "_PrefixLastKeyTick", "_KLLastShownSuggestion", "HSE_ComplexKeyOverride"
	]], [0, [
		"_HS_GrandTotalReadOwner", "_PiEdWeb_SessionEpoch", "_PiEdWeb_EditorSource", "_PiEdWeb_SubscriptionOwner",
		"_HsEdWeb_SessionEpoch", "_HSResolveGen", "_LC_Settings", "_LC_LastEntry", "_LC_LastHwnd",
		"_PersonalTomlReadGeneration", "PERSONAL_TOML_COMMIT_FAILED", "_TypographyLayer", "_UserHotstringsOwner",
		"_UserHotstringsInputSerial", "_UserHotstringsCapture", "_UserHotstringsLoader", "_UserHotstringsLoadEpoch",
		"TypedWordTick", "_TypedWordMemory", "_HSE_BACKSPACE_CLASS_PROBE", "_HSE_BurstInputHook",
		"_HSE_TerminalOwner", "_HSE_TerminalOwnerSerial", "_HSE_TerminalReplayPending", "_HSE_EntryActionHook",
		"_HSE_SecureFieldProbe", "HSE_SeqCounter", "HSE_SeqReservationOpened", "HSE_DeferredRegistration",
		"HSE_RegistryGeneration", "HSE_RuntimeDecisionGeneration", "HSE_RegistryTransitionDepth",
		"HSE_Suppressed", "_HSE_INLINE_PORTS",
		"_PrefixContentGeneration", "_PrefixFocusedControlToken", "_PrefixInputContextGeneration",
		"_PrefixIdleForgotten", "_PrefixEndKeyClaim", "_PrefixInputHook", "_PrefixWatcherSuppressed",
		"_HSE_FireLogTimer", "_PrefixDeferredGeneration", "_PrefixRenderTimer", "_PrefixLastDrawWallMs",
		"_PrefixRenderQueuedWallMs", "_OUTPUT_HOST_CACHE", "_OUTPUT_HOST_IDENTITY_PROBE",
		"_OUTPUT_HOST_METADATA_PROBE", "_OUTPUT_HOST_TITLE_PROBE", "_OUTPUT_HOST_RESOLVE_SERIAL",
		"_SelectionCaptureNextId", "_LSC_CURSOR", "_LSC_LEN", "_HotstringsTerminatorRecords", "_HsTplGeneration",
		"_HsTplPortsOverride"
	]], [false, [
		"_HS_PreScanPersonalCacheLoaded", "_HS_ExtensionsCacheLoaded", "_HsEdWeb_OpeningSource", "HSE_PersonalOnly",
		"_HS_CACHE_LOADED", "_ReadPersonalTomlCache", "_ReadPersonalInfoTomlCache", "TypedWordWithheld",
		"_HSE_TerminalReplaying", "HSE_RebuildInProgress", "HSE_FinalNoOpPending", "HSE_FinalNoOpFound",
		"HSE_StartIsLineStart", "HSE_TypoNbspStripped", "_PrefixPrivateResidue", "_PrefixIndexRebuildPending",
		"_HSE_FireLogScheduled", "_SelectionCaptureJob"
	]], [true, [
		"HSE_StartIsWordBoundary", "HSE_RepeatEnabled", "HSE_PersonalInfoCombosEnabled"
	]], [-1, ["_HS_GrandTotalCache"]]]
}

global _STS_Seen := Map()
for _STS_Row in _STS_States()
	for _STS_Name in _STS_Row[2]
		_STS_Seen[_STS_Name] := %_STS_Name%

global _STS_Languages := LanguageConflicts_MatchState().Clone(), _STS_Personal := _ExtTotalPersonalCounterGlobal.value

_STS_Quiet() {
	global _STS_Seen, _STS_Languages, _STS_Personal
	AssertExact(0, _STS_Personal, "no file of the user's is counted")
	AssertExact("-1 0 0", _STS_Languages.hwnd . " " . _STS_Languages.mask . " " . _STS_Languages.resolve, "no window was read and no language typed besides")
	Wrong := ""
	for Row in _STS_States()
		for Name in Row[2]
			if !(_STS_Seen[Name] == Row[1])
				Wrong .= Name . "=" . (IsObject(_STS_Seen[Name]) ? "<" . Type(_STS_Seen[Name]) . ">" : _STS_Seen[Name]) . " "
	AssertExact("", Wrong, "not at rest")
}
Test("start state: nothing is typed, pending or open (hotstring-start)", _STS_Quiet)

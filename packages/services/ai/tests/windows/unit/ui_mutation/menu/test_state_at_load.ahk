; tests/unit/ai/ui_mutation/menu/test_state_at_load.ahk

; ==============================================================================
; MODULE: AI Menu State at Load
; DESCRIPTION:
; What the AI menu does before the user or the driver has done anything. The
; values are read while the script loads, before any test runs, and each test
; starts again from them.
; ==============================================================================

#Requires AutoHotkey v2.0

global _SAL_Continuation := _LLM_BackendLifecycleReadyContinuation
global _SAL_Deferred := _LLM_Menu_FirstRestoreHotkeysDeferred
global _SAL_AwaitEnable := _LLM_Menu_HotkeysAwaitEnable
global _SAL_ActiveSlot := _LLM_Menu_NavActiveSlot
global _SAL_PageSession := _LLM_MBW_SessionEpoch
global _SAL_ListedSession := _LLM_MBW_ListingEpoch


_SAL_TagsBeforeAnyBackend() {
	global _LLM_BackendLifecycleReadyContinuation
	Saved := _LLM_BackendLifecycleReadyContinuation
	try {
		_LLM_BackendLifecycleReadyContinuation := _SAL_Continuation
		AssertEqual(false, LLM_Menu_ResumeBackendLifecycleAfterTags(),
			"a model list that comes before any backend started has nothing to resume")
	} finally _LLM_BackendLifecycleReadyContinuation := Saved
}
Test("state at load: a first model list resumes nothing", _SAL_TagsBeforeAnyBackend)

; Runs Body(Calls) with the AI on and both hotkey flags as the script loaded them.
_SAL_WithHotkeyFlags(Body) {
	global _LLM_Menu, _LLM_Menu_FirstRestoreHotkeysDeferred, _LLM_Menu_HotkeysAwaitEnable
	Saved := [_LLM_Menu, _LLM_Menu_FirstRestoreHotkeysDeferred, _LLM_Menu_HotkeysAwaitEnable]
	try {
		_LLM_Menu := Map("enabled", true)
		_LLM_Menu_FirstRestoreHotkeysDeferred := _SAL_Deferred
		_LLM_Menu_HotkeysAwaitEnable := _SAL_AwaitEnable
		Body.Call([])
	} finally {
		_LLM_Menu := Saved[1], _LLM_Menu_FirstRestoreHotkeysDeferred := Saved[2]
		_LLM_Menu_HotkeysAwaitEnable := Saved[3]
	}
}

_SAL_ResumeWithoutPause(Calls) {
	AssertEqual(true, LLM_Menu_ActivateDeferredHotkeys((*) => (Calls.Push("bind"), 1), , (*) => 0, false))
	AssertEqual(0, Calls.Length, "a driver that did not start paused has no hotkeys to bind at a resume")
}
Test("state at load: no hotkey waits for a resume", _SAL_WithHotkeyFlags.Bind(_SAL_ResumeWithoutPause))

_SAL_SwitchOnWithoutBootOff(Calls) {
	AssertEqual(false, LLM_Menu_ScheduleHotkeysAwaitingEnable((*) => Calls.Push("schedule"), (*) => 1))
	AssertEqual(0, Calls.Length, "a driver that did not start with the AI off has no hotkeys to bind at a switch-on")
}
Test("state at load: no hotkey waits for the AI to be switched on",
	_SAL_WithHotkeyFlags.Bind(_SAL_SwitchOnWithoutBootOff))

_SAL_NoPlanCommitted() {
	global _LLM_Menu_NavActiveSlot, _LLM_Menu_NavHotkeysBound
	Saved := [_LLM_Menu_NavActiveSlot, _LLM_Menu_NavHotkeysBound]
	LLM_Tooltip_GetAcceptSnapshot.DefineProp("Call", {Call: (*) => {Slots: ["one", "two"]}})
	try {
		_LLM_Menu_NavHotkeysBound := [Map("native_id", _LLM_Menu_NavNativeIdentity("^1"))]
		_LLM_Menu_NavActiveSlot := 1
		AssertEqual(true, LLM_Menu_NavOwnsSpec("^1"), "a committed plan owns its chord")
		_LLM_Menu_NavActiveSlot := _SAL_ActiveSlot
		AssertEqual(false, LLM_Menu_NavOwnsSpec("^1"), "no plan is committed at startup, so the chord stays free")
	} finally {
		LLM_Tooltip_GetAcceptSnapshot.DeleteProp("Call")
		_LLM_Menu_NavActiveSlot := Saved[1], _LLM_Menu_NavHotkeysBound := Saved[2]
	}
}
Test("state at load: no navigation plan owns a chord", _SAL_NoPlanCommitted)

_SAL_FirstModelPage() {
	global _LLM_Menu, _LLM_MBW_ListingEpoch, _LLM_MBW_Listings, _LLM_MBW_ListingQueue
	Saved := [_LLM_Menu, _LLM_MBW_ListingEpoch, _LLM_MBW_Listings, _LLM_MBW_ListingQueue]
	_LLM_MBW_NextListing.DefineProp("Call", {Call: (*) => "asked"})
	try {
		_LLM_Menu := Map()
		_LLM_MBW_ListingEpoch := _SAL_ListedSession
		AssertEqual("asked", _LLM_MBW_StartListings(_SAL_PageSession + 1),
			"the first page opened after a start asks the providers for their models")
	} finally {
		_LLM_MBW_NextListing.DeleteProp("Call")
		_LLM_Menu := Saved[1], _LLM_MBW_ListingEpoch := Saved[2]
		_LLM_MBW_Listings := Saved[3], _LLM_MBW_ListingQueue := Saved[4]
	}
}
Test("state at load: the first model page asks for the models", _SAL_FirstModelPage)

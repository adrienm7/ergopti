; packages/features/shortcuts/tests/windows/unit/engine/test_emoji_combination.ahk

; ==============================================================================
; MODULE: The Emoji Combination Of Windows
; DESCRIPTION:
; Win+. opens Ergopti's emoji picker from a fresh install and goes back to Windows
; once its row is deleted (maintainer decision of 2026-12-30). The action that
; opens the panel of Windows types that same chord: it must reach Windows and
; never the user's own hotkey, or it would open the picker of Ergopti instead.
; ==============================================================================

#Requires AutoHotkey v2.0

; Reads the slots over the shipped default and what the user stored.
_EMC_Assigned(Stored, Body) {
	global KeyboardShortcutAssignments, KEYBOARD_SHORTCUT_DEFAULTS, _IniCache, GESTURE_ACTIONS
	SavedAssignments := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	SavedDefaults := IsSet(KEYBOARD_SHORTCUT_DEFAULTS) ? KEYBOARD_SHORTCUT_DEFAULTS : unset
	SavedCache := _IniCache
	try {
		KEYBOARD_SHORTCUT_DEFAULTS := Map("meta_period", ManifestDefaultFor("shortcuts.keyboard.meta_period"))
		KeyboardShortcutAssignments := Map()
		_IniCache := Map("shortcuts.keyboard", Stored)
		ReadKeyboardShortcutsConfig()
		Body.Call(KeyboardShortcutAssignments["meta_period"])
	} finally {
		KeyboardShortcutAssignments := IsSet(SavedAssignments) ? SavedAssignments : unset
		KEYBOARD_SHORTCUT_DEFAULTS := IsSet(SavedDefaults) ? SavedDefaults : unset
		_IniCache := SavedCache
	}
}

_EMC_FreshInstall() {
	Parsed := ChordParse(_KeyboardSlotChord("meta_period"))
	AssertEqual("#.", HotkeyRegistrarNativeSpec(Parsed["mods"], Parsed["key"]),
		"no ~ prefix: Windows must not open its own panel too")
	AssertTrue(GESTURE_ACTIONS.Has("emoji_picker"))
	_EMC_Assigned(Map(), (Action) => AssertEqual("emoji_picker", Action))
}
Test("Emoji combination: Win+. opens the picker of Ergopti from a fresh install", _EMC_FreshInstall)

_EMC_Deleted() {
	_EMC_Assigned(Map("meta_period", "none"), (Action) => (
		AssertEqual("none", Action),
		AssertEqual(0, _KeyboardShortcutJoinBroker("meta_period", Action), "no hotkey is kept on the chord")))
}
Test("Emoji combination: a deleted row gives Win+. back to Windows", _EMC_Deleted)

_EMC_SystemPanel() {
	global _SendHook
	Sent := [], SavedHook := _SendHook, SavedLevel := A_SendLevel
	Record(Keys, *) => Sent.Push(Keys . " at " . A_SendLevel)
	try {
		_SendHook := 0
		SendLevel(2)
		TextSender_SendBatch.DefineProp("Call", { Call: (_Self, Keys, *) => Record(Keys) })
		GESTURE_ACTIONS["open_emoji_picker"].Fn.Call()
		AssertEqual(2, A_SendLevel, "the calling hotkey keeps its own level")
	} finally {
		if TextSender_SendBatch.HasOwnProp("Call")
			TextSender_SendBatch.DeleteProp("Call")
		SendLevel(SavedLevel), _SendHook := SavedHook
	}
	AssertEqual(1, Sent.Length)
	AssertEqual("#. at " . TEXT_SENDER_SEND_LEVEL, Sent[1], "a level no hotkey of the driver answers to")
}
Test("Emoji combination: the panel of Windows opens even with Win+. on another action", _EMC_SystemPanel)

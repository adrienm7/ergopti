; tests/unit/ai/ui_mutation/hotkeys_support.ahk

; ==============================================================================
; MODULE: AI Hotkey Identity Mutation Fixtures
; DESCRIPTION:
; Shared fixtures of the hotkeys_*.ahk suites: a capture of the warnings the
; production code logs, and deterministic key resolvers that stand for one
; keyboard layout.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Warning Capture =======
; ==================================
; ==================================

; Runs Callback and returns the warning lines it logged, without their stamp.
; Deduplication and repeat collapsing are neutralised, so the count is exact.
_HKM_Warnings(Callback) {
	global _LOGGER_TEST_SINK, _LOGGER_WARN_ENABLED, _LOGGER_REPEAT_ENABLED
	global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT, _LastErrTime
	Saved := [_LOGGER_TEST_SINK, _LOGGER_WARN_ENABLED, _LOGGER_REPEAT_ENABLED,
		_LOGGER_DEDUP_KEY, _LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT, _LastErrTime]
	Lines := []
	Collect(Line) {
		if RegExMatch(Line, "\[WARNING\] .*$", &Found)
			Lines.Push(Found[0])
	}
	try {
		_LOGGER_WARN_ENABLED := true
		_LOGGER_REPEAT_ENABLED := false
		_LOGGER_DEDUP_KEY := ""
		_LOGGER_DEDUP_COUNT := 0
		LoggerSetTestSink(Collect)
		Callback.Call()
	} finally {
		_LOGGER_TEST_SINK := Saved[1]
		_LOGGER_WARN_ENABLED := Saved[2]
		_LOGGER_REPEAT_ENABLED := Saved[3]
		_LOGGER_DEDUP_KEY := Saved[4]
		_LOGGER_DEDUP_LEVEL := Saved[5]
		_LOGGER_DEDUP_COUNT := Saved[6]
		_LastErrTime := Saved[7]
	}
	return Lines
}

; Asserts one translation together with every warning it logs, in order.
_HKM_AssertTranslation(Raw, Expected, Warnings*) {
	Actual := ""
	Lines := _HKM_Warnings(() => Actual := LLM_Menu_ShortcutToAhk(Raw))
	Label := Raw is String ? Raw : Type(Raw)
	AssertEqual(Expected, Actual, "translation of <" . Label . ">")
	AssertEqual(Warnings.Length, Lines.Length, "warnings for <" . Label . ">")
	for Index, Warning in Warnings
		AssertEqual("[WARNING] [LLM] " . Warning, Lines[Index])
}





; ================================
; ================================
; ======= 2/ Key Resolvers =======
; ================================
; ================================

_HKM_Key(Axis, Code, Implicit := "") {
	return Map("axis", Axis, "code", Code, "implicit_modifiers", Implicit)
}

; A resolver that answers from Table and refuses every other key.
_HKM_Resolver(Table) {
	return (Key) => Table.Has(Key) ? Table[Key].Clone() : false
}

; A resolver that accepts every key, so only the caller's own checks can refuse.
_HKM_PermissiveKey(Key) {
	return _HKM_Key("vk", 0x41)
}

; A layout port that cannot name its keyboard layout.
_HKM_FailingPort() {
	return Map("get_layout", () => 0)
}

; A layout port that answers from fixed codes and counts its layout reads.
_HKM_CountingPort(Reads) {
	ReadLayout() {
		Reads.Push(1)
		return 0x0409
	}
	return Map("get_layout", ReadLayout,
		"vk_scan", (Key, Layout) => Ord(StrUpper(Key)),
		"get_vk", (Key) => 0x77, "get_sc", (Key) => 0x148)
}

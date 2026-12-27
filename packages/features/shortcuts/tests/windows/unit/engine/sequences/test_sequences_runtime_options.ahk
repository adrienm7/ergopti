; tests/unit/shortcuts/engine/sequences/test_sequences_runtime_options.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Options and Labels (Windows)
; DESCRIPTION:
; What the runtime reads from config.toml (bindings, groups, timings, settings)
; and how it names the steps of a sequence to the user.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ The bindings =======
; ===============================
; ===============================

; The binding of a trigger, "" when it was not read.
_SQRO_Binding(Bindings, Trigger) {
	for Binding in Bindings
		if Binding["trigger"] == Trigger
			return Binding
	return ""
}

_SQRO_Bindings() {
	Table := Map("double-primary_a", "copy",
		"double-primary_b", ' { action = "cut", swallow = true, scope = "only", apps = ["a.exe"] } ',
		"double-primary_c", Map("action", "paste", "swallow", "yes", "scope", "except"),
		"double-primary_d", Map("scope", ""),
		"double-primary_e", "none",
		"double-primary_f", 5,
		"double-primary_g", Map("action", "copy"))
	Rows := [Map("id", "double-primary_h", "default", "enter"), Map("id", "double-primary_i", "default", "none"),
		Map("id", "double-primary_e", "default", "escape")]
	Read := ShortcutSequencesReadBindings(Map(ConfigKey.SHORTCUTS_SEQUENCES, Table), Rows)
	Text := _SQRO_Binding(Read, "double-primary_b")
	AssertEqual("cut", Text["action"], "an inline table written as text is read")
	AssertTrue(Text["swallow"])
	AssertEqual("only", Text["scope"])
	AssertEqual("a.exe", Text["apps"][1])
	Loose := _SQRO_Binding(Read, "double-primary_c")
	AssertFalse(Loose["swallow"], "only a true boolean swallows")
	AssertEqual(0, Loose["apps"].Length, "a scope without applications names none")
	AssertEqual("", _SQRO_Binding(Read, "double-primary_d")["action"], "a table without an action keeps none written")
	AssertEqual("", _SQRO_Binding(Read, "double-primary_f")["action"], "a number is no action")
	Plain := _SQRO_Binding(Read, "double-primary_g")
	AssertFalse(Plain["swallow"])
	AssertFalse(Plain.Has("scope"))
	AssertFalse(_SQRO_Binding(Read, "double-primary_a").Has("shipped"))
	AssertEqual("", _SQRO_Binding(Read, "double-primary_e"), "« none » unbinds, the default included")
	AssertEqual("", _SQRO_Binding(Read, "double-primary_i"), "a default of none binds nothing")
	Shipped := _SQRO_Binding(Read, "double-primary_h")
	AssertEqual("enter", Shipped["action"])
	AssertTrue(Shipped["shipped"])
}
Test("shortcut sequences: the bindings of config.toml are read as written (sequences-bindings)", _SQRO_Bindings)

; With no table of its own the user gets the manifest's shipped release.
_SQRO_Shipped() {
	for Cache in [Map(), "", Map(ConfigKey.SHORTCUTS_SEQUENCES, "nonsense")] {
		Read := ShortcutSequencesReadBindings(Cache)
		AssertEqual(1, Read.Length, "one shortcut ships bound: " . Type(Cache))
		AssertEqual("release-left_ctrl-left_shift", Read[1]["trigger"])
		AssertEqual("hotstring_palette", Read[1]["action"])
		AssertTrue(Read[1]["shipped"])
	}
}
Test("shortcut sequences: the shipped release is bound out of the box (sequences-bindings)", _SQRO_Shipped)





; ==============================
; ==============================
; ======= 2/ The options =======
; ==============================
; ==============================

_SQRO_Options(Settings := Map(), Groups := "") {
	Cache := Map(ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS, Settings)
	if Groups != ""
		Cache[ConfigKey.SHORTCUTS_SEQUENCE_GROUPS] := Groups
	return _ShortcutSequencesOptions(Cache)
}

_SQRO_Defaults() {
	Options := _SQRO_Options()
	AssertEqual("", Options["leader"])
	AssertEqual("pass", Options["unknown"])
	AssertTrue(Options["hints_on"])
	AssertEqual(300, Options["double_window_ms"])
	AssertEqual(1500, Options["step_wait_ms"])
	AssertEqual(400, Options["hint_wait_ms"])
	AssertEqual("windows", Options["driver"])
	AssertEqual(0, Options["groups"].Count)
}
Test("shortcut sequences: an absent setting is read from its source (sequences-options)", _SQRO_Defaults)

_SQRO_Set() {
	Options := _SQRO_Options(Map("leader", "primary_k", "unknown_continuation", "report", "show_hints", false,
		"double_tap_window_ms", 0, "next_key_timeout_ms", 2222, "hint_delay_ms", 55),
		Map("seq-primary_k", "Files", "seq-primary_j", "", "seq-primary_l", 4))
	AssertEqual("primary_k", Options["leader"])
	AssertEqual("report", Options["unknown"])
	AssertFalse(Options["hints_on"])
	AssertEqual(0, Options["double_window_ms"], "zero is a whole number of milliseconds")
	AssertEqual(2222, Options["step_wait_ms"])
	AssertEqual(55, Options["hint_wait_ms"])
	AssertEqual(1, Options["groups"].Count, "only a named group is kept")
	AssertEqual("Files", Options["groups"]["seq-primary_k"])
	AssertEqual(0, _SQRO_Options(, "nonsense")["groups"].Count, "a group table that is none is ignored")
}
Test("shortcut sequences: the written settings are read (sequences-options)", _SQRO_Set)

_SQRO_BadTimings() {
	for Value in [-1, 1.5, "soon"] {
		Seen := ""
		try _SQRO_Options(Map("next_key_timeout_ms", Value))
		catch as Err
			Seen := Err.Message
		AssertEqual("shortcut sequences: next_key_timeout_ms must be a whole number of milliseconds, got " . Value, Seen)
	}
}
Test("shortcut sequences: an unreadable timing is refused by its name (sequences-options)", _SQRO_BadTimings)

_SQRO_SlotsAndTap() {
	global KeyboardShortcutAssignments, TAP_HOLD_LONE_TAP_MAX_MS
	HadSlots := IsSet(KeyboardShortcutAssignments)
	if HadSlots
		SavedSlots := KeyboardShortcutAssignments
	SavedLone := TAP_HOLD_LONE_TAP_MAX_MS
	try {
		KeyboardShortcutAssignments := Map("primary_a", "copy", "primary_b", "none", "primary_c", "")
		TAP_HOLD_LONE_TAP_MAX_MS := 123
		Options := _SQRO_Options()
		AssertEqual(1, Options["slots"].Length, "only an assigned slot takes a first step")
		AssertEqual("primary_a", Options["slots"][1])
		AssertEqual(123, Options["modifier_tap_max_ms"])
		TAP_HOLD_LONE_TAP_MAX_MS := 0
		AssertEqual(200, _SQRO_Options()["modifier_tap_max_ms"], "a strict tap-hold leaves the hold delay")
		TAP_HOLD_LONE_TAP_MAX_MS := 1
		AssertEqual(1, _SQRO_Options()["modifier_tap_max_ms"])
	} finally {
		KeyboardShortcutAssignments := HadSlots ? SavedSlots : unset
		TAP_HOLD_LONE_TAP_MAX_MS := SavedLone
	}
}
Test("shortcut sequences: the assigned slots and the lone tap window are handed over (sequences-options)",
	_SQRO_SlotsAndTap)





; ============================
; ============================
; ======= 3/ The names =======
; ============================
; ============================

_SQRO_Labels() {
	Ctrl := KeyNameLabel("ctrl"), Shift := KeyNameLabel("shift")
	AssertEqual(Ctrl . " + K", ShortcutSequencesStepLabel("primary_k"))
	AssertEqual(Ctrl . " + " . Shift . " + K", ShortcutSequencesStepLabel("primary_shift_k"))
	AssertEqual(Shift, ShortcutSequencesStepLabel("shift"))
	AssertEqual(Ctrl . " + .", ShortcutSequencesStepLabel("primary_period"))
	AssertEqual("K", ShortcutSequencesStepLabel("k"))
	AssertEqual(KeyNameLabel("space"), ShortcutSequencesStepLabel("space"))
	AssertEqual(KeyNameLabel("escape"), ShortcutSequencesStepLabel("escape"))
	AssertEqual(t("shortcut_sequences.leader_unset"), ShortcutSequencesStepLabel("leader"))
	AssertEqual(Ctrl . " + K", ShortcutSequencesStepLabel("leader", "primary_k"))
	AssertEqual(Ctrl . " + K, S", ShortcutSequencesPathLabel(["leader", "s"], "primary_k"))
	AssertEqual("", ShortcutSequencesPathLabel([]))
}
Test("shortcut sequences: each step is named with the Windows keys (sequences-labels)", _SQRO_Labels)

_SQRO_Unreadable() {
	Seen(Fn) {
		try Fn.Call()
		catch as Err
			return Err.What . ": " . Err.Message
		return "accepted"
	}
	AssertEqual("ShortcutSequencesStepLabel: sequence display: " . ShortcutSequenceParseStep("zz")["refusal"],
		Seen(() => ShortcutSequencesStepLabel("zz")))
	AssertEqual("ShortcutSequencesStepLabel: sequence display: secondary_k has no Windows keys",
		Seen(() => ShortcutSequencesStepLabel("secondary_k")))
	AssertEqual("x and y", _ShortcutSequencesFill("{a} and {b}", Map("a", "x", "b", "y")))
	AssertEqual("_ShortcutSequencesFill: sequence display: an unfilled placeholder",
		Seen(() => _ShortcutSequencesFill("{a} and {some_name}", Map("a", "x"))))
}
Test("shortcut sequences: an unreadable step or text is refused (sequences-labels)", _SQRO_Unreadable)

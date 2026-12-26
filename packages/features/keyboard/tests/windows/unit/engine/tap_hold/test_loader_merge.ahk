; tests/unit/keyboard/engine/tap_hold/test_loader_merge.ahk

; ==============================================================================
; MODULE: The user's tap_hold.toml over the shipped defaults (Windows)
; DESCRIPTION:
; What the loader returns when the file is absent, detached, empty, unreadable or
; laid over the defaults, and the log that says which of them happened: a support
; request is answered from these lines alone.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Which file was read =======
; ======================================
; ======================================

; Loads Text over _THLO_Defaults, whatever the user file says of the overlay.
_THLO_Over(Text, Defaults := unset) {
	return _THLO_WithFile(IsSet(Defaults) ? Defaults : _THLO_Defaults(),
		(DefaultsPath) => _THLO_Named(_THLO_Load("[_meta]`nschema_version = 1`n" . Text, DefaultsPath), DefaultsPath))
}
_THLO_Named(Seen, DefaultsPath) {
	Seen.Defaults := DefaultsPath
	return Seen
}

_THLO_Debug(Text) => "[DEBUG] [TapHoldLoader] " . Text
_THLO_NotLogged(Lines, Part, Message) {
	for Line in Lines
		if InStr(Line, Part, true)
			throw Error(Message . ", but logged: " . Line)
}

_THLO_AbsentFileIsTold() {
	Seen := _THLO_Load("")
	AssertEqual(0, Seen.Map["keys"].Count)
	AssertEqual(1, Seen.Map.Count, "the keys and no flag the user did not write")
	Path := Seen.Path
	AssertEqual(_THLO_Join([
		_THLO_Debug("LoadTapHoldToml start: user='" . Path . "', defaults=''."),
		_THLO_Debug("No user tap-hold file found yet at '" . Path . "'."),
		_THLO_Debug("Parsed user tap-hold: 0 key(s), inherit_defaults=0."),
		_THLO_Debug("tap_hold.toml not found at '" . Path . "' — skipping."),
		"[SUCCESS] [TapHoldLoader] Tap-hold config loaded (0 key(s)) — defaults only."]), _THLO_Join(Seen.Lines))
}
Test("tap-hold loader: an absent file is told and gives no key", _THLO_AbsentFileIsTold)

_THLO_PlainFileIsTold() {
	Seen := _THLO_Load("[tap_hold.keys.tab]`n" . 'tap_action = "copy"' . "`n")
	Path := Seen.Path
	AssertEqual(_THLO_Join([
		_THLO_Debug("LoadTapHoldToml start: user='" . Path . "', defaults=''."),
		_THLO_Debug("Parsed user tap-hold: 1 key(s), inherit_defaults=0."),
		"[START] [TapHoldLoader] Loading tap-hold config from '" . Path . "'…",
		"[SUCCESS] [TapHoldLoader] Tap-hold config loaded (1 key(s))."]), _THLO_Join(Seen.Lines))
}
Test("tap-hold loader: a file without defaults is read and nothing else is said", _THLO_PlainFileIsTold)

_THLO_OverlayIsTold() {
	User := "[tap_hold]`ninherit_defaults = true`n"
	Seen := _THLO_Over(User)
	AssertEqual(2, Seen.Map["keys"].Count, "the shipped keys")
	AssertEqual(1, Seen.Map["inherit_defaults"], "the writer needs the flag back")
	_THMG_AssertLogged(Seen.Lines, _THLO_Debug("Loading tap-hold defaults from '" . Seen.Defaults . "'…"))
	_THLO_NotLogged(Seen.Lines, "Skipping shared defaults", "the defaults are read")
	_THLO_AssertOnly("ERROR", [], Seen.Lines, "shipped defaults are not a user file to migrate")
	_THLO_AssertOnly("WARNING", [], Seen.Lines, "keys were found")

	Without := _THLO_Over("[tap_hold]`ninherit_defaults = false`n")
	AssertEqual(0, Without.Map["keys"].Count)
	AssertEqual(0, Without.Map["inherit_defaults"], "the opt-out is kept")
	_THMG_AssertLogged(Without.Lines,
		_THLO_Debug("Skipping shared defaults load because inherit_defaults=false in user tap-hold file."))
	_THLO_AssertOnly("WARNING", [], Without.Lines, "an empty file is what an opt-out writes")

	Missing := A_Temp . "\ergopti_thlo_missing_defaults.toml"
	Absent := _THLO_Load("[_meta]`nschema_version = 1`n" . User, Missing)
	_THMG_AssertLogged(Absent.Lines, _THLO_Debug("Shared defaults not found at '" . Missing . "' — skipping."))
	_THLO_AssertOnly("WARNING", ["[WARNING] [TapHoldLoader] tap_hold.toml at '" . Absent.Path
		. "' exists but parsed to 0 key(s) without inherit_defaults=false — possible truncated/corrupt write."],
		Absent.Lines, "a file with neither key nor opt-out looks truncated")

	None := _THLO_Load(User)
	_THLO_NotLogged(None.Lines, "hared defaults", "no defaults were asked for")
}
Test("tap-hold loader: the shipped defaults are laid under the file unless it opts out", _THLO_OverlayIsTold)

_THLO_DetachedSourceIsExact() {
	Good := '[tap_hold.keys.tab]' . "`n" . 'tap_action = "copy"' . "`n"
	for Source in [3, Map(), Map("source_content", Good), Map("source_present", "1", "source_content", Good),
			Map("source_present", 2, "source_content", Good), Map("source_present", -1, "source_content", Good),
			Map("source_present", 1), Map("source_present", 1, "source_content", 5)]
		AssertEqual("A detached tap-hold load requires an exact classified source.",
			_THMG_Refusal(LoadTapHoldToml.Bind("C:\none.toml", "", Source)))
	; The file on disk is another one: only the source handed over counts.
	_THLO_WithFile('[tap_hold.keys.tab]' . "`n" . 'tap_action = "paste"' . "`n", _THLO_DetachedBody.Bind(, Good))
}
_THLO_DetachedBody(Path, Good) {
	Read := LoadTapHoldToml(Path, "", Map("source_present", 1, "source_content", Good))
	AssertEqual("copy", Read["keys"]["tab"]["tap_action"])
	Absent := LoadTapHoldToml(Path, "", Map("source_present", 0, "source_content", Good))
	AssertEqual(0, Absent["keys"].Count, "a source said absent is not read")
}
Test("tap-hold loader: a detached source is read exactly or refused", _THLO_DetachedSourceIsExact)

_THLO_UnreadableIsAnError() {
	_THLO_WithFile("[tap_hold.keys.tab]`n", _THLO_UnreadableBody)
}
_THLO_UnreadableBody(Path) {
	Lock := FileOpen(Path, _TUB_EXCLUSIVE_LOCK_FLAGS)
	Assert(IsObject(Lock), "the exclusive lock is taken")
	try Seen := _THLO_LoadBody(Path, "")
	finally Lock.Close()
	_THMG_AssertLogged(Seen.Lines, "[ERROR] [TapHoldLoader] Cannot read '" . Path
		. "': the tap-hold config in memory is the shipped defaults, not the user's. Writes are blocked until the file is readable again.")
	_THLO_AssertOnly("SUCCESS", [], Seen.Lines, "no success is claimed")
}
Test("tap-hold loader: a file that cannot be read is no success", _THLO_UnreadableIsAnError)





; =================================
; =================================
; ======= 2/ Field by field =======
; =================================
; =================================

_THLO_UserFieldsWinOneByOne() {
	Head := "[tap_hold]`ninherit_defaults = true`n"
	Layered := _THLO_Over(Head . "[tap_hold.keys.tab]`n" . 'hold_modifier = "shift"' . "`n"
		. "[tap_hold.keys.caps_lock]`n" . 'hold_layer = "nav"' . "`n").Map["keys"]
	AssertEqual("tab", Layered["tab"]["tap_action"], "a field the user left is inherited")
	AssertEqual("shift", Layered["tab"]["hold_modifier"])
	AssertFalse(Layered["tab"].Has("hold_layer"), "the layer of the defaults gives way to the modifier")
	AssertEqual("nav", Layered["caps_lock"]["hold_layer"])
	AssertFalse(Layered["caps_lock"].Has("hold_modifier"), "the modifier of the defaults gives way to the layer")
	Tapped := _THLO_Over(Head . "[tap_hold.keys.tab]`n" . 'tap_action = "copy"' . "`n").Map["keys"]
	AssertEqual("copy", Tapped["tab"]["tap_action"])
	AssertEqual("nav", Tapped["tab"]["hold_layer"], "a hold the user did not change stays")
	AssertEqual("ctrl", Tapped["caps_lock"]["hold_modifier"], "a key the user did not name stays")
}
Test("tap-hold loader: the user's fields replace the defaults one by one", _THLO_UserFieldsWinOneByOne)

; A second pass into the same map: the hold read last is the only one left.
_THLO_LastHoldWins() {
	for Row in [["hold_layer", "nav", "hold_modifier", "ctrl"], ["hold_modifier", "ctrl", "hold_layer", "nav"]] {
		Into := Map("keys", Map("tab", Map("tap_action", "copy", Row[3], Row[4])))
		_THLO_WithFile("[tap_hold.keys.tab]`n" . Row[1] . ' = "' . Row[2] . '"' . "`n",
			_TapHold_ParseFileInto.Bind(, Into))
		Entry := Into["keys"]["tab"]
		AssertEqual(Row[2], Entry[Row[1]])
		AssertFalse(Entry.Has(Row[3]), Row[3] . " gives way")
		AssertEqual("copy", Entry["tap_action"], "the tap of the first pass stays")
	}
}
Test("tap-hold loader: a later pass replaces the hold and keeps the tap", _THLO_LastHoldWins)

_THLO_MacThumbKeysTakeTheirPlace() {
	Keys := _THLO_Load("[tap_hold.keys.left_command]`n" . 'tap_action = "copy"' . "`n").Map["keys"]
	AssertEqual(1, Keys.Count)
	AssertEqual("copy", Keys["left_alt"]["tap_action"], "the PC key at the place of the Mac one")
	Both := _THLO_Load("[tap_hold.keys.left_command]`n" . 'tap_action = "copy"' . "`n[tap_hold.keys.left_alt]`n"
		. 'tap_action = "enter"' . "`n").Map["keys"]
	AssertEqual(1, Both.Count, "the Mac entry makes no key of its own")
	AssertEqual("enter", Both["left_alt"]["tap_action"], "the PC key wins when both are there")
	AssertEqual("", _TapHoldPositionalKey("left_command", Map("left_alt", 1)))
	AssertEqual("tab", _TapHoldPositionalKey("tab", Map("tab", 1)))
}
Test("tap-hold loader: a Mac thumb key configures the PC key at its place", _THLO_MacThumbKeysTakeTheirPlace)

_THLO_LeftCtrlIsTraced() {
	Override := "User override includes left_ctrl: tap_action='{1}', hold_modifier='{2}', hold_layer='{3}'."
	Resolved := "Resolved left_ctrl after merge: tap_action='{1}', hold_modifier='{2}', hold_layer='{3}', inherit_defaults={4}."
	Defaults := "[tap_hold.keys.left_ctrl]`n" . 'tap_action = "enter"' . "`n" . 'hold_modifier = "ctrl"' . "`n"
	for Row in [
		['tap_action = "copy"' . "`n", ["copy", "<unset>", "<unset>"], ["copy", "ctrl", "<unset>", "true"]],
		['tap_action = ""' . "`n", ["<native>", "<unset>", "<unset>"], ["<native>", "ctrl", "<unset>", "true"]],
		['hold_modifier = "shift"' . "`n", ["<unset>", "shift", "<unset>"], ["enter", "shift", "<unset>", "true"]],
		['hold_layer = "nav"' . "`n", ["<unset>", "<unset>", "nav"], ["enter", "<unset>", "nav", "true"]],
	] {
		Seen := _THLO_Over("[tap_hold]`ninherit_defaults = true`n[tap_hold.keys.left_ctrl]`n" . Row[1], Defaults)
		_THMG_AssertLogged(Seen.Lines, _THLO_Debug(Format(Override, Row[2]*)))
		_THMG_AssertLogged(Seen.Lines, _THLO_Debug(Format(Resolved, Row[3]*)))
	}
	Alone := _THLO_Load("[tap_hold.keys.left_ctrl]`ntime_activation_seconds = 0.3`n")
	_THMG_AssertLogged(Alone.Lines, _THLO_Debug(Format(Resolved, "<unset>", "<unset>", "<unset>", "false")))
	Inherited := _THLO_Over("[tap_hold]`ninherit_defaults = true`n", Defaults)
	_THLO_NotLogged(Inherited.Lines, "User override includes left_ctrl", "the user did not name it")
	_THMG_AssertLogged(Inherited.Lines, _THLO_Debug(Format(Resolved, "enter", "ctrl", "<unset>", "true")))
	_THLO_NotLogged(_THLO_Load("[tap_hold.keys.tab]`n" . 'tap_action = "copy"' . "`n").Lines, "left_ctrl", "no left_ctrl")
}
Test("tap-hold loader: Left Ctrl, the key reports ask about, is traced before and after the merge", _THLO_LeftCtrlIsTraced)





; ================================================
; ================================================
; ======= 3/ A tap dance over the defaults =======
; ================================================
; ================================================

_THLO_ChangedKeyLosesTheShippedDance() {
	for Row in [
		[Map("tap_action", "copy"), false], [Map("hold_modifier", "shift"), false], [Map("hold_layer", "nav"), false],
		[Map("tap_action", "tab"), true], [Map("time_activation_seconds", 0.3), true], [Map("hold_layer", ""), true],
		[Map("hold_modifier", "ctrl", "tap_action", "tab"), true],
	] {
		Shipped := Map("tap_action", "tab", "hold_modifier", "ctrl", "tap_action_2", "cut", "hold_after_taps_1", "win")
		_TapHoldDropInheritedDance(Shipped, Row[1])
		for Field in ["tap_action_2", "hold_after_taps_1"]
			AssertEqual(Row[2] ? 1 : 0, Shipped.Has(Field) ? 1 : 0, Field . " after " . _DescribeValue(Row[1]))
		AssertEqual("tab", Shipped["tap_action"], "only the dance goes")
		AssertEqual("ctrl", Shipped["hold_modifier"])
	}
}
Test("tap-hold loader: a key whose tap or hold the user changed loses the shipped dance", _THLO_ChangedKeyLosesTheShippedDance)

_THLO_RiskyDanceIsWarnedWhenItCanRun() {
	for Row in [
		["backspace", 'tap_action_2 = "copy"', 1], ["backspace", 'tap_action = "copy"', 0],
		["backspace", 'tap_action_2 = "copy"' . "`nenabled = false", 0], ["caps_lock", 'tap_action_2 = "copy"', 0],
	] {
		Seen := _THLO_Load("[tap_hold.keys." . Row[1] . "]`n" . Row[2] . "`n")
		Expected := Row[3] ? ["[WARNING] [TapHoldLoader] '" . Seen.Path . "': the tap dance of '" . Row[1]
			. "' can run by accident — that key is often pressed several times in a row."] : []
		_THLO_AssertOnly("WARNING", Expected, Seen.Lines, Row[1] . ": " . Row[2])
	}
}
Test("tap-hold loader: a dance on a key pressed in a row is warned while it can run",
	() => _THLO_Told(_THLO_RiskyDanceIsWarnedWhenItCanRun))

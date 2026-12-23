; tests/unit/hotstrings/engine/engine/test_idle_click_reset.ahk

; ==============================================================================
; MODULE: Idle and Click Word-Reset Tests
; DESCRIPTION:
; After a pause without typing, or after a mouse click, the engine kept the
; previous word: the next key was read as the middle of that word and every
; word-start hotstring stayed silent until a delimiter. These tests pin
; hotstrings.idle_reset_seconds (a pause starts a new word, 0 disables it) and
; hotstrings.click_resets_word (a click starts a new word, or only empties the
; buffer), their menu commands and the choice row's free-entry caption.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Pure idle rule ============
; ======================================
; ======================================

_HICR_IdleRuleVectors() {
	AssertFalse(HSE_IdleResetsWord("", 50000, 3), "no previous key is no pause")
	AssertFalse(HSE_IdleResetsWord(1000, 3999, 3), "a gap below the delay keeps the word")
	AssertTrue(HSE_IdleResetsWord(1000, 4000, 3), "the configured delay is inclusive")
	AssertFalse(HSE_IdleResetsWord(1000, 999999, 0), "0 disables the reset")
	AssertTrue(HSE_IdleResetsWord(1000, 2500, 1.5), "fractional delays are honoured")
	AssertFalse(HSE_IdleResetsWord(1000, 2499, 1.5))
	Refused := false
	try HSE_IdleResetsWord(1000, 9000, -1)
	catch ValueError
		Refused := true
	AssertTrue(Refused, "a negative delay is refused, never read as disabled")
}

_HICR_ValidValues() {
	for Value in [0, 3, 4.5, 3600]
		AssertTrue(HSE_ValidIdleResetSeconds(Value), "valid: " . Value)
	for Value in [-1, -0.5, "3", "", Map()]
		AssertFalse(HSE_ValidIdleResetSeconds(Value), "invalid value accepted")
}

_HICR_PromptParsing() {
	; The prompt reads the shared value schema declaration (0 to 3600 s, 0 = never).
	Entry := ValueCheckEntryFor("hotstrings.idle_reset_seconds")
	Parse := (Raw) => ValueCheckParseEntry(Entry, Raw)
	AssertEqual(3, Parse("3")["value"])
	AssertTrue(Parse("3")["value"] is Integer, "an integral entry stays an integer")
	AssertEqual(4.5, Parse("4,5")["value"], "a decimal comma is accepted")
	AssertEqual(4.5, Parse(" 4.5 ")["value"])
	AssertEqual(0, Parse("0")["value"])
	AssertEqual(3600, Parse("3600")["value"], "the declared maximum is accepted")
	for Raw in ["-1", "abc", "", "1e3", "3s", "3601"]
		AssertFalse(Parse(Raw)["ok"], "refused entry: " . Raw)
}

Test("hotstring idle reset: pure rule vectors", _HICR_IdleRuleVectors)
Test("hotstring idle reset: valid delay values", _HICR_ValidValues)
Test("hotstring idle reset: prompt parsing", _HICR_PromptParsing)





; =============================================
; =============================================
; ======= 2/ Watcher behaviour ================
; =============================================
; =============================================

; Types a mid-word "x", pauses for Gap ms under Seconds, then types the
; word-start trigger "ct★". Returns whether the trigger matched.
_HICR_TriggerAfterPause(Seconds, Gap) {
	global HSE_IdleResetSeconds, _PrefixLastKeyTick, _PrefixFocusedControlToken
	SavedSeconds := HSE_IdleResetSeconds
	SavedToken := _PrefixFocusedControlToken
	try {
		HSE_TestReset()
		HSE_IdleResetSeconds := Seconds
		_PrefixFocusedControlToken := 1
		HSE_Register("*", "ct★", 0, Map("Replacement", "c’était", "OnlyText", true,
			"Category", "magickey", "Section", "replace"))
		_PrefixApplyIdleReset(1000)
		HSE_FeedChar("x", true)
		_PrefixApplyIdleReset(1000 + Gap)
		HSE_FeedChar("c", true)
		_PrefixApplyIdleReset(1000 + Gap + 50)
		HSE_FeedChar("t", true)
		_PrefixApplyIdleReset(1000 + Gap + 100)
		return IsObject(HSE_FeedChar("★", true))
	} finally {
		HSE_IdleResetSeconds := SavedSeconds
		_PrefixFocusedControlToken := SavedToken
		HSE_TestReset()
	}
}

_HICR_PauseStartsWord() {
	AssertTrue(_HICR_TriggerAfterPause(3, 3000),
		"after the configured pause a word-start trigger must fire")
}

_HICR_ShortPauseKeepsWord() {
	AssertFalse(_HICR_TriggerAfterPause(3, 2999),
		"a pause below the delay keeps the word in progress")
}

_HICR_ZeroDisables() {
	AssertFalse(_HICR_TriggerAfterPause(0, 600000),
		"0 keeps the buffer forever, the behaviour before the setting")
}

; The menu default is the manifest's, read when nothing was published.
_HICR_DefaultIsTheManifests() {
	global HSE_IdleResetSeconds, HSE_ClickResetsWord
	SavedSeconds := HSE_IdleResetSeconds, SavedClick := HSE_ClickResetsWord
	try {
		HSE_IdleResetSeconds := "", HSE_ClickResetsWord := ""
		AssertEqual(ManifestDefaultFor("hotstrings.idle_reset_seconds"), HSE_IdleResetSecondsCurrent())
		AssertEqual(3, HSE_IdleResetSecondsCurrent(), "the requested default is 3 s")
		AssertTrue(HSE_ClickResetsWordCurrent(), "a click starts a new word by default")
	} finally {
		HSE_IdleResetSeconds := SavedSeconds, HSE_ClickResetsWord := SavedClick
	}
}

; Clicking with Value published, then typing into a newly focused control.
_HICR_ClickBoundary(Value) {
	global HSE_ClickResetsWord, HSE_Buffer, HSE_StartIsWordBoundary
	global _PrefixFocusedControlToken
	SavedClick := HSE_ClickResetsWord, SavedToken := _PrefixFocusedControlToken
	try {
		HSE_TestReset()
		HSE_ClickResetsWord := Value
		_PrefixFocusedControlToken := 1
		HSE_FeedChar("a", true)
		HSE_FeedChar("b", true)
		_OnMouseClickReset()
		AssertEqual("", HSE_Buffer, "a click always empties the buffer")
		AssertEqual(Value, HSE_StartIsWordBoundary, "the click's word-start verdict")
		AssertTrue(_PrefixEnsureInputContext(7), "the next control is admitted")
		AssertEqual(Value, HSE_StartIsWordBoundary,
			"binding the new control must keep the click's verdict")
	} finally {
		HSE_ClickResetsWord := SavedClick
		_PrefixFocusedControlToken := SavedToken
		HSE_TestReset()
	}
}

; A browser retitles its window while its address bar is typed in. The focused
; control token is the control's HWND, never its title, so « ab » of « abc★ »
; must survive the retitle; another control or window starts a word (maintainer
; report of 2026-12-09, same-window-retitle-keeps-word).
_HICR_RetitleKeepsWordNewControlStartsOne() {
	global HSE_Buffer, HSE_StartIsWordBoundary, _PrefixFocusedControlToken
	SavedToken := _PrefixFocusedControlToken
	try {
		HSE_TestReset()
		_PrefixFocusedControlToken := 5
		HSE_FeedChar(" ", true)
		HSE_FeedChar("a", true)
		HSE_FeedChar("b", true)
		AssertTrue(_PrefixEnsureInputContext(5), "the same control is admitted after its retitle")
		HSE_FeedChar("c", true)
		AssertEqual("abc", SubStr(HSE_Buffer, -3), "« ab » typed before the retitle is kept")
		AssertTrue(_PrefixEnsureInputContext(9), "another control is admitted")
		AssertEqual("", HSE_Buffer, "another control forgets the previous word")
		AssertTrue(HSE_StartIsWordBoundary, "another control or window starts a word")
	} finally {
		_PrefixFocusedControlToken := SavedToken
		HSE_TestReset()
	}
}

Test("hotstring idle reset: a pause starts a new word", _HICR_PauseStartsWord)
Test("hotstring idle reset: a short pause keeps the word", _HICR_ShortPauseKeepsWord)
Test("hotstring idle reset: 0 disables the reset", _HICR_ZeroDisables)
Test("hotstring idle reset: defaults come from the manifest", _HICR_DefaultIsTheManifests)
Test("hotstring click reset: on, a click starts a new word", (*) => _HICR_ClickBoundary(true))
Test("hotstring click reset: off, a click leaves the word start unknown", (*) => _HICR_ClickBoundary(false))
Test("hotstring context: a retitle keeps the word, another control starts one",
	_HICR_RetitleKeepsWordNewControlStartsOne)





; =========================================
; =========================================
; ======= 3/ Menu and persistence =========
; =========================================
; =========================================

global _HICR_Writes := []

_HICR_Writer(Path, Updates) {
	global _HICR_Writes
	_HICR_Writes.Push(Updates[1])
	return true
}

_HICR_Rebuild() => 1

; Runs Body against the scope-owner configuration fixture, restoring the
; configuration path, both engine globals and the Features leaves afterwards.
_HICR_WithFixture(Body) {
	global ConfigurationFile, Features, HSE_IdleResetSeconds, HSE_ClickResetsWord
	Hotstrings := Features["hotstrings"]
	Saved := { path: ConfigurationFile, seconds: HSE_IdleResetSeconds, click: HSE_ClickResetsWord,
		leaves: Map() }
	for Key in ["idle_reset_seconds", "click_resets_word"]
		if Hotstrings.Has(Key)
			Saved.leaves[Key] := Hotstrings[Key]
	Fixture := _ScopeOwnerFixture()
	try {
		ConfigurationFile := Fixture.path
		Body()
	} finally {
		ConfigurationFile := Saved.path
		HSE_IdleResetSeconds := Saved.seconds, HSE_ClickResetsWord := Saved.click
		for Key in ["idle_reset_seconds", "click_resets_word"] {
			if Saved.leaves.Has(Key)
				Hotstrings[Key] := Saved.leaves[Key]
			else if Hotstrings.Has(Key)
				Hotstrings.Delete(Key)
		}
		PreviousCritical := Critical("Off")
		try _ScopeOwnerCleanup(Fixture)
		finally Critical(PreviousCritical)
	}
}

_HICR_SettersPersistAndPublish() {
	global _HICR_Writes, HSE_IdleResetSeconds, HSE_ClickResetsWord
	SavedSeconds := HSE_IdleResetSeconds, SavedClick := HSE_ClickResetsWord
	try {
		_HICR_Writes := []
		HSE_ClickResetsWord := true
		AssertTrue(SetHotstringsIdleResetSeconds(5, _HICR_Writer, (*) => 0, _HICR_Rebuild))
		AssertEqual(5, HSE_IdleResetSeconds, "the engine reads the new delay at once")
		AssertTrue(ToggleHotstringsClickResetsWord(_HICR_Writer, (*) => 0, _HICR_Rebuild))
		AssertFalse(HSE_ClickResetsWord)
		AssertEqual(2, _HICR_Writes.Length)
		AssertEqual("hotstrings", _HICR_Writes[1].Section)
		AssertEqual("idle_reset_seconds", _HICR_Writes[1].Key)
		AssertEqual(5, _HICR_Writes[1].Value)
		AssertEqual("click_resets_word", _HICR_Writes[2].Key)
		AssertTrue(_HICR_Writes[2].Value is TOML_Bool, "the toggle is written as a TOML boolean")
		AssertFalse(_HICR_Writes[2].Value.Value)
		AssertFalse(SetHotstringsIdleResetSeconds(-2, _HICR_Writer, (*) => 0, _HICR_Rebuild),
			"a negative delay is never written")
		AssertEqual(2, _HICR_Writes.Length)
	} finally {
		HSE_IdleResetSeconds := SavedSeconds, HSE_ClickResetsWord := SavedClick
	}
}

_HICR_PromptRefusesAndAccepts() {
	global _HICR_Writes, HSE_IdleResetSeconds
	SavedSeconds := HSE_IdleResetSeconds
	try {
		_HICR_Writes := []
		HSE_IdleResetSeconds := 3
		Prefilled := ""
		Notices := []
		Prompt(Text, Title, Options, Default) {
			Prefilled := Default
			return { Result: "OK", Value: "-4" }
		}
		AssertFalse(PromptHotstringsIdleResetSeconds(Prompt, _HICR_Writer,
			(Message, *) => Notices.Push(Message), _HICR_Rebuild))
		AssertEqual("3", Prefilled, "the prompt shows the delay in force")
		AssertEqual(1, Notices.Length, "an invalid entry is explained")
		AssertTrue(InStr(Notices[1], "3600") > 0, "the refusal names the accepted range: " . Notices[1])
		AssertEqual(0, _HICR_Writes.Length)
		AssertTrue(PromptHotstringsIdleResetSeconds(
			(*) => ({ Result: "OK", Value: "7,5" }), _HICR_Writer, (*) => 0, _HICR_Rebuild))
		AssertEqual(7.5, HSE_IdleResetSeconds)
		; A blank answer resets the delay to its default (PCK-13, 2026-11-21).
		AssertTrue(PromptHotstringsIdleResetSeconds(
			(*) => ({ Result: "OK", Value: "  " }), _HICR_Writer, (*) => 0, _HICR_Rebuild))
		AssertEqual(ManifestDefaultFor(ConfigKey.HOTSTRINGS_IDLE_RESET_SECONDS), HSE_IdleResetSeconds,
			"a blank answer resets the delay to its default (pck-13-2026-11-21)")
		AssertFalse(PromptHotstringsIdleResetSeconds(
			(*) => ({ Result: "Cancel", Value: "9" }), _HICR_Writer, (*) => 0, _HICR_Rebuild))
		AssertEqual(2, _HICR_Writes.Length, "a cancelled prompt writes nothing")
	} finally {
		HSE_IdleResetSeconds := SavedSeconds
	}
}

; The declared choice draws the presets, then a free entry ticked when the
; value in force is none of them, with the value and its unit in the caption.
_HICR_ChoiceRowFreeEntry() {
	Chosen := []
	Custom := 0
	Commands := Map("idle_reset", (V) => Chosen.Push(V), "idle_reset_custom", (*) => Custom++)
	Unit := t("menu.hotstrings.idle_reset_unit")
	Row := MenuRenderer_ChoiceRow("hotstrings_params_group", "idle_reset", Commands,
		Map("hotstrings.idle_reset_seconds", () => 4.5))
	AssertTrue(Row is Map, "the idle choice must be declared for Windows")
	Items := Row["items"]
	AssertEqual(8, Items.Length, "six presets, a separator and the free entry")
	AssertEqual(t("menu.hotstrings.idle_reset_off"), Items[1]["label"])
	AssertEqual("3 " . Unit, Items[4]["label"])
	AssertTrue(Items[7].Get("separator", false))
	AssertEqual(t("menu.hotstrings.idle_reset_custom"), Items[8]["label"])
	AssertTrue(Items[8]["checked"], "a free value ticks the free entry")
	for Index in [1, 2, 3, 4, 5, 6]
		AssertFalse(Items[Index]["checked"])
	AssertTrue(InStr(Row["label"], "4.5 " . Unit) > 0, "the caption names the free value")
	Items[5]["action"].Call()
	Items[8]["action"].Call("item", 8, 0)
	AssertEqual(1, Chosen.Length)
	AssertEqual(5, Chosen[1])
	AssertEqual(1, Custom)

	Row := MenuRenderer_ChoiceRow("hotstrings_params_group", "idle_reset", Commands,
		Map("hotstrings.idle_reset_seconds", () => 3))
	AssertTrue(Row["items"][4]["checked"], "a preset value ticks its preset")
	AssertFalse(Row["items"][8]["checked"])
	AssertTrue(InStr(Row["label"], "3 " . Unit) > 0)
}

; The loader reads both settings through one owner and never boots a negative
; delay: an outdated value is a WARNING and the manifest default.
_HICR_LoaderRejectsNegative() {
	Body := _DriverFuncBody("_FeatureStateIdleResetSeconds")
	Assert(Body != "", "_FeatureStateIdleResetSeconds must exist")
	AssertTrue(InStr(Body, 'ValueCheckValue(ValueCheckEntryFor("hotstrings.idle_reset_seconds"), Raw)') > 0,
		"the loader admits only delays its shared value schema declaration admits")
	AssertTrue(InStr(Body, "LoggerWarn(") > 0, "an outdated delay is reported")
	AssertTrue(InStr(Body, 'ManifestDefaultFor("hotstrings.idle_reset_seconds")') > 0)
	Reader := _DriverFuncBody("ReadScriptConfig")
	AssertTrue(InStr(Reader, '_FeatureStateIniGet(Cache, "hotstrings", "idle_reset_seconds")') > 0)
	AssertTrue(InStr(Reader, '"hotstrings.click_resets_word"') > 0)
	Click := _DriverFuncBody("_OnMouseClickReset")
	AssertTrue(InStr(Click, '_PrefixInvalidateInputContext(0, HSE_ClickResetsWordCurrent(), , "elsewhere")') > 0,
		"the click verdict follows the setting")
	for Callback in ["_OnPrefixKeyDown", "_OnPrefixChar"]
		AssertTrue(InStr(_DriverFuncBody(Callback), "_PrefixApplyIdleReset(A_TickCount)") > 0,
			Callback . " must apply the idle rule")
}

Test("hotstring word reset: setters persist and publish", (*) => _HICR_WithFixture(_HICR_SettersPersistAndPublish))
Test("hotstring word reset: the free-entry prompt", (*) => _HICR_WithFixture(_HICR_PromptRefusesAndAccepts))
Test("hotstring word reset: the choice row's free entry", _HICR_ChoiceRowFreeEntry)
Test("hotstring word reset: the loader and the watcher wiring", _HICR_LoaderRejectsNegative)

; The prompt follows the shared value schema (0 to 3600 s): a wide or
; overflowing decimal is refused with the accepted range, never wrapped to 0
; (which would mean « never ») nor cast across Int64.
_HICR_WideDecimalPrompt(Raw) {
	Typed := ValueCheckParseEntry(ValueCheckEntryFor("hotstrings.idle_reset_seconds"), Raw)
	AssertFalse(Typed["ok"], "a value past the declared maximum is refused, never wrapped: " . Raw)
	AssertTrue(Typed["reason"] == "above_maximum" || Typed["reason"] == "not_finite", "refusal reason " . Typed["reason"])
	AssertEqual(3600, Typed["max"], "the refusal carries the declared maximum")
}
Test("hotstring idle reset: wide decimal integer cannot wrap to disabled (idle-delay-decimal-domain)",
	_HICR_WideDecimalPrompt.Bind("18446744073709551616"))
Test("hotstring idle reset: integral float cannot cross Int64 cast (idle-delay-decimal-domain)",
	_HICR_WideDecimalPrompt.Bind("100000000000000000000.0"))
_HICR_OverflowingDecimalPrompt() {
	Raw := ""
	loop 400
		Raw .= "9"
	_HICR_WideDecimalPrompt(Raw . ".0")
}
Test("hotstring idle reset: overflowing decimal float refuses before Round (idle-delay-decimal-domain)",
	_HICR_OverflowingDecimalPrompt)


_HICR_WideIntegerKeepsTheActualWord() {
 global HSE_IdleResetSeconds, _PrefixFocusedControlToken, HSE_Buffer
 SavedSeconds := HSE_IdleResetSeconds, SavedToken := _PrefixFocusedControlToken
 Raw := "4611686018427387904"
 Parsed := Integer(Raw)
 AssertTrue(Parsed is Integer && Parsed == 0x4000000000000000, "The engine receives an exact native 2^62 integer, not a JSON-rounded decimal")
 Document := TOML_ParseDocument("[hotstrings]`nidle_reset_seconds = " . Raw . "`n")
 Seconds := Document["hotstrings"]["idle_reset_seconds"]
 AssertTrue(Seconds is Integer && Seconds == Parsed, "The real typed TOML and native prompt agree on the original integer")
 AssertTrue(HSE_ValidIdleResetSeconds(Seconds), "The declared policy accepts every finite nonnegative duration without a new cap")
 try {
  HSE_TestReset()
  HSE_IdleResetSeconds := Seconds
  _PrefixFocusedControlToken := 1
  _PrefixApplyIdleReset(1000)
  HSE_FeedChar("x", true)
  AssertEqual("x", HSE_Buffer, "The real rolling engine must contain an admitted in-progress word")
  Changed := _PrefixApplyIdleReset(1001)
  _TestPrint("# idle-native-integer raw=" . Raw . " type=" . Type(Seconds) . " reset=" . Changed . " buffer=" . HSE_Buffer)
  AssertFalse(Changed, "One millisecond cannot satisfy an admitted2^62-second idle delay")
  AssertEqual("x", HSE_Buffer, "Overflow cannot silently erase the active word")
 } finally {
  HSE_IdleResetSeconds := SavedSeconds
  _PrefixFocusedControlToken := SavedToken
  HSE_TestReset()
 }
}
Test("Hotstring idle retains its actual word for a wide native integer (hotstring-idle-native-integer-domain)", _HICR_WideIntegerKeepsTheActualWord)

_HICR_IdleNativePrecisionControls() {
 Seconds := 0x7FFFFFFFFFFFFFFF // 1000
 Deadline := Seconds * 1000
 AssertFalse(HSE_IdleResetsWord(0, Deadline - 1, Seconds), "The largest whole-second native deadline retains its exact millisecond before expiry")
 AssertTrue(HSE_IdleResetsWord(0, Deadline, Seconds), "A representable native integer deadline still expires exactly at its original inclusive boundary")
 AssertTrue(HSE_IdleResetsWord(0, Deadline + 1, Seconds), "A represented native millisecond past the same deadline remains expired")
 for Seconds in [0x4000000000000000, 0x7FFFFFFFFFFFFFFF, 1e308]
  AssertFalse(HSE_IdleResetsWord(1000, 1001, Seconds), "Wide admitted finite values cannot wrap into immediate reset")
 AssertFalse(HSE_IdleResetsWord(1000, 2499, 1.5))
 AssertTrue(HSE_IdleResetsWord(1000, 2500, 1.5))
 AssertFalse(HSE_IdleResetsWord(0, 999999, 0), "Explicit zero continues to disable idle reset")
}
Test("Hotstring idle keeps exact deadlines and uncapped finite delays (hotstring-idle-native-integer-domain)", _HICR_IdleNativePrecisionControls)

; The Backspace undo settings go through the same desired-state gateway: the
; toggle is written as a TOML boolean, the window as a whole number of
; milliseconds within the value schema's range, and the engine reads both at once.
_HICR_BackspaceRestoreSettersPersistAndPublish() {
	global _HICR_Writes, HSE_BackspaceRestoreEnabled, HSE_BackspaceRestoreWindowMs, Features
	Hotstrings := Features["hotstrings"]
	Leaves := ["backspace_restore_enabled", "backspace_restore_window_ms"]
	SavedLeaves := Map()
	for Key in Leaves
		if Hotstrings.Has(Key)
			SavedLeaves[Key] := Hotstrings[Key]
	SavedEnabled := HSE_BackspaceRestoreEnabled, SavedWindow := HSE_BackspaceRestoreWindowMs
	try {
		_HICR_Writes := []
		HSE_BackspaceRestoreEnabled := ""
		HSE_BackspaceRestoreWindowMs := ""
		AssertTrue(HSE_BackspaceRestoreEnabledCurrent(), "the manifest default is on")
		AssertEqual(500, HSE_BackspaceRestoreWindowMsCurrent(), "the manifest default window is 500 ms")
		AssertTrue(ToggleHotstringsBackspaceRestore(_HICR_Writer, (*) => 0, _HICR_Rebuild))
		AssertFalse(HSE_BackspaceRestoreEnabledCurrent(), "the engine reads the toggle at once")
		AssertEqual("backspace_restore_enabled", _HICR_Writes[1].Key)
		AssertTrue(_HICR_Writes[1].Value is TOML_Bool, "the toggle is written as a TOML boolean")
		AssertTrue(SetHotstringsBackspaceRestoreWindowMs(1000, _HICR_Writer, (*) => 0, _HICR_Rebuild))
		AssertEqual(1000, HSE_BackspaceRestoreWindowMsCurrent(), "the engine reads the window at once")
		AssertEqual("backspace_restore_window_ms", _HICR_Writes[2].Key)
		AssertEqual(1000, _HICR_Writes[2].Value)
		AssertFalse(SetHotstringsBackspaceRestoreWindowMs(0, _HICR_Writer, (*) => 0, _HICR_Rebuild),
			"an empty window is never written")
		AssertFalse(SetHotstringsBackspaceRestoreWindowMs(20000, _HICR_Writer, (*) => 0, _HICR_Rebuild),
			"nor one past the value schema's range")
		Notices := []
		AssertFalse(PromptHotstringsBackspaceRestoreWindowMs((*) => ({ Result: "OK", Value: "-3" }),
			_HICR_Writer, (Message, *) => Notices.Push(Message), _HICR_Rebuild))
		AssertEqual(1, Notices.Length, "an invalid entry is explained")
		AssertTrue(InStr(Notices[1], "10000") > 0, "the refusal names the accepted range: " . Notices[1])
		AssertTrue(PromptHotstringsBackspaceRestoreWindowMs((*) => ({ Result: "OK", Value: "750" }),
			_HICR_Writer, (*) => 0, _HICR_Rebuild))
		AssertEqual(750, HSE_BackspaceRestoreWindowMsCurrent())
		AssertEqual(3, _HICR_Writes.Length, "refused values write nothing")
	} finally {
		HSE_BackspaceRestoreEnabled := SavedEnabled, HSE_BackspaceRestoreWindowMs := SavedWindow
		for Key in Leaves {
			if SavedLeaves.Has(Key)
				Hotstrings[Key] := SavedLeaves[Key]
			else if Hotstrings.Has(Key)
				Hotstrings.Delete(Key)
		}
	}
}
Test("hotstring backspace restore: setters persist and publish (backspace-restore)",
	(*) => _HICR_WithFixture(_HICR_BackspaceRestoreSettersPersistAndPublish))

; The window's choice row draws the presets and a free entry, in milliseconds;
; the checkbox row is declared for Windows with its tick.
_HICR_BackspaceRestoreRows() {
	Chosen := []
	Custom := 0
	Commands := Map("backspace_restore_window", (V) => Chosen.Push(V),
		"backspace_restore_window_custom", (*) => Custom++)
	Unit := t("hs_config.unit_ms")
	Row := MenuRenderer_ChoiceRow("hotstrings_params_group", "backspace_restore_window", Commands,
		Map("hotstrings.backspace_restore_window_ms", () => 500))
	AssertTrue(Row is Map, "the window choice must be declared for Windows")
	Items := Row["items"]
	AssertEqual(6, Items.Length, "four presets, a separator and the free entry")
	AssertEqual("250 " . Unit, Items[1]["label"])
	AssertTrue(Items[2]["checked"], "500 ms is ticked")
	AssertEqual(t("menu.hotstrings.backspace_restore_window_custom"), Items[6]["label"])
	Items[3]["action"].Call()
	Items[6]["action"].Call("item", 6, 0)
	AssertEqual(1000, Chosen[1])
	AssertEqual(1, Custom)
	Body := _DriverFuncBody("ReadScriptConfig")
	AssertTrue(InStr(Body, "_FeatureStateBackspaceRestoreWindowMs(") > 0, "the loader reads the window")
	AssertTrue(InStr(Body, '_FeatureStateWordResetFlag(Cache, "backspace_restore_enabled")') > 0,
		"and the toggle")
}
Test("hotstring backspace restore: the menu rows (backspace-restore)", _HICR_BackspaceRestoreRows)

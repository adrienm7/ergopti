; tests/unit/hotstrings/engine/engine/test_registered_variants.ahk

; ==============================================================================
; MODULE: Registered Variants of a Hotstring
; DESCRIPTION:
; Which triggers one entry registers and what each types: the capitals of the
; trigger, the characters Shift gives for its punctuation, the no-break spaces,
; and every option carried to the registered entry.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body on an empty registry the test recorder does not see, then restores both.
_HRV_With(Body) {
	global _HotstringRegistrar
	Saved := _HotstringRegistrar
	HSE_TestReset()
	try {
		_HotstringRegistrar := 0
		return Body.Call()
	} finally {
		HSE_TestReset()
		_HotstringRegistrar := Saved
	}
}

; Every registered entry in order, as « trigger>replacement ». The no-break
; spaces are shown as « ~ » (narrow) and « _ » (full).
_HRV_Shown(Register) {
	Text := ""
	_HRV_With(Body)
	Body() {
		global HSE_RegistryByGroup
		Register.Call()
		for Spec in HSE_RegistryByGroup.Get("default", [])
			Text .= (A_Index > 1 ? " | " : "") . Spec.Trigger . ">" . Spec.Replacement
	}
	return StrReplace(StrReplace(Text, Chr(0x202F), "~"), Chr(0xA0), "_")
}





; ===========================
; ===========================
; ======= 1/ Variants =======
; ===========================
; ===========================

_HRV_Capitals() {
	for Row in [
			; A star entry is one, conformed to the capitals typed when it fires.
			["*", "Ab★", "xY", "ab★>xY"], ["*", "a b★", "x", "a_b★>x | a~b★>x | a b★>x"], ["*", "", "x", ""], ["", "", "x", ""],
			; Without the star, the lower-case, upper-case and title forms.
			["", "ab", "xy z", "ab>xy z | AB>XY Z | Ab>Xy z"], ["", "AB", "PowerPoint", "ab>PowerPoint | AB>POWERPOINT | Ab>PowerPoint"],
			["", "é", "x", "é>x | É>X"], ["", "a★", "xy", "a★>xy | A★>Xy"], ["", "1b", "x", "1b>x | 1B>X"],
			; The characters Shift types for a comma and an apostrophe. One letter and a sign
			; has the same title and upper-case form, which gives the title.
			["*", ",b", "xy", ",b>xy | ,B>XY | ~;B>XY | ~:B>XY | _;B>XY | _:B>XY | ~;b>Xy | ~:b>Xy | _;b>Xy | _:b>Xy"],
			["*", "a,", "xy", "a,>xy | A~;>XY | A~:>XY | A_;>XY | A_:>XY | A,>Xy"],
			["", "'b", "xy", "'b>xy | 'B>XY | ~?B>XY | _?B>XY | ~?b>Xy | _?b>Xy"], ["*", ",", "x", ",>x | ~;>X | ~:>X | _;>X | _:>X"],
			; A period too; two signs are both shifted or both as they are.
			["", "b.", "xy", "b.>xy | B~:>XY | B_:>XY | B.>Xy"],
			["", "a'.", "xy", "a'.>xy | A'~:>XY | A'_:>XY | A~?.>XY | A~?~:>XY | A~?_:>XY | A_?.>XY | A_?~:>XY | A_?_:>XY | A'.>Xy"]]
		AssertTrue(_HRV_Shown(CreateCaseSensitiveHotstrings.Bind(Row[1], Row[2], Row[3])) == Row[4],
			Row[2] . " gives " . _HRV_Shown(CreateCaseSensitiveHotstrings.Bind(Row[1], Row[2], Row[3])))
	AssertTrue(_HRV_Shown(CreateHotstring.Bind("", "Ab", "xY")) == "Ab>xY", "one exact entry is one trigger")
}
Test("registered variants: each entry registers its capitals (registered-variants)", _HRV_Capitals)

_HRV_FlagsOfVariants() {
	_HRV_With(Body)
	Body() {
		global HSE_RegistryByGroup
		CreateCaseSensitiveHotstrings("*?C", "ab", "x")
		CreateCaseSensitiveHotstrings("?", "cd", "x")
		CreateCaseSensitiveHotstrings("*", "e★", "x")
		Specs := HSE_RegistryByGroup["default"]
		AssertTrue(Specs[1].Star && Specs[1].InWord && !Specs[1].CaseSensitive, "any capitals match the one star entry")
		AssertTrue(Specs[1].CaseConform && !Specs[1].ConformOneChar)
		AssertTrue(!Specs[2].Star && Specs[2].InWord && Specs[2].CaseSensitive, "each written form is matched exactly")
		AssertFalse(Specs[2].HasOwnProp("CaseConform") && Specs[2].CaseConform)
		AssertTrue(Specs[5].Star && !Specs[5].InWord && Specs[5].ConformOneChar, "one letter before the magic key")
	}
}
Test("registered variants: the capitals are matched where they are not conformed (registered-variants)", _HRV_FlagsOfVariants)

_HRV_NoBreakSpaces() {
	Narrow := Chr(0x202F), Full := Chr(0xA0)
	for Trigger in ["", "ab", " ab", " a b", Full . "a b", Narrow . "a b"]
		AssertEqual(0, HSE_NoBreakSpaceVariants(Trigger).Length, "« " . Trigger . " » keeps its own form")
	Variants := HSE_NoBreakSpaceVariants("a b c")
	AssertEqual(2, Variants.Length)
	AssertTrue(Variants[1] == "a" . Full . "b" . Full . "c")
	AssertTrue(Variants[2] == "a" . Narrow . "b" . Narrow . "c")
	Options := Map("Priority", 33)
	AssertTrue(_HRV_Shown(HSE_RegisterFromTomlFlags.Bind(true, "", "A b", "x", Options)) == "A b>x | A_b>x | A~b>x")
	AssertTrue(_HRV_Shown(HSE_RegisterFromTomlFlags.Bind(false, "*", "A b", "x", Options)) == "a_b>x | a~b>x | a b>x")
	_HRV_With(Body)
	Body() {
		global HSE_RegistryByGroup
		CreateCaseSensitiveHotstrings("*", "a b", "x", Options)
		for Spec in HSE_RegistryByGroup["default"]
			AssertEqual(33, Spec.Priority, "the options follow each form")
	}
}
Test("registered variants: a no-break space in a trigger counts as a space (registered-variants)", _HRV_NoBreakSpaces)

_HRV_TomlKeys() {
	Read(Output, Options := Map("Priority", 1)) {
		Answer := ""
		_HRV_With(Body)
		Body() {
			global HSE_RegistryByGroup
			HSE_RegisterFromTomlFlags(true, "", "ab", Output, Options)
			Spec := HSE_RegistryByGroup["default"][1]
			Answer := Spec.Replacement . "|" . Spec.OnlyText . "|" . (Spec.HasOwnProp("PreviewOutput") ? Spec.PreviewOutput : "none")
		}
		return Answer
	}
	AssertTrue(Read("text") == "text|1|none", Read("text"))
	Parsed := SendKeysParseOutput("a{Left}b")
	AssertTrue(Read("a{Left}b") == SendKeysOutputPayload(Parsed) . "|0|ab", "keys are pressed and the bubble shows the text")
	AssertTrue(Read("{Left}") == SendKeysOutputPayload(SendKeysParseOutput("{Left}")) . "|0|none", "keys alone show nothing")
	for Output in ["a{x", "a`nb", "a`rb", "a`tb"]
		AssertTrue(Read(Output) == (SendKeysParseOutput(Output)["has_keys"] ? SendKeysOutputPayload(SendKeysParseOutput(Output)) . "|0|"
			: SendKeysParseOutput(Output)["text"] . "|1|") . (SendKeysParseOutput(Output)["has_keys"] ? SendKeysParseOutput(Output)["text"] : "none"),
			"the special characters of an output are read")
	Given := Map("OnlyText", true)
	AssertTrue(Read("a{Left}b", Given) == "a{Left}b|1|none", "a caller that decided is followed")
	AssertEqual(1, Given.Count, "and its options are not changed")
	Kept := Map("Priority", 1)
	Read("a{Left}b", Kept)
	AssertEqual(1, Kept.Count, "nor those of an output with keys")
}
Test("registered variants: the keys of an output are pressed, its text is shown (registered-variants)", _HRV_TomlKeys)





; ==========================
; ==========================
; ======= 2/ Options =======
; ==========================
; ==========================

_HRV_Defaults() {
	for Register in [CreateHotstring.Bind("*", "a😀★", "xy"), CreateCaseSensitiveHotstrings.Bind("*", "a😀★", "xy"),
			CreateCaseSensitiveHotstrings.Bind("", "a😀★", "xy")]
		_HRV_With(Body.Bind(Register, A_Index != 3))
	Body(Register, Star) {
		global HSE_RegistryByGroup, HSE_PRIORITY_COMMON
		Register.Call()
		Spec := HSE_RegistryByGroup["default"][1]
		for Field, Value in Map("Replacement", "xy", "Trigger", "a😀★", "Length", 4, "OnlyText", true, "FinalResult", false,
				"TimeActivationSeconds", 0, "IsRepeat", false, "Category", "", "Section", "", "Priority", HSE_PRIORITY_COMMON, "IsPrivate", false)
			AssertTrue(Spec.%Field% == Value, Field . " is " . Spec.%Field%)
		AssertTrue(Spec.PrevCharKey == (Star ? "😀" : HSE_TimeGateReferenceChar("a😀★", false)), "the character timed before the last")
		for Field in ["ConflictMask", "SourceTrigger", "PreviewOutput", "EntryAction", "EntryTemplate", "PersonalSource", "PreviewFields", "PreviewValues"]
			AssertFalse(Spec.HasOwnProp(Field), Field . " is not carried")
	}
}
Test("registered variants: an entry without options types plain text at any speed (registered-variants)", _HRV_Defaults)

_HRV_EveryOption() {
	Action := Map("action", "x"), Template := Map("t", 1)
	Options := Map("OnlyText", false, "FinalResult", true, "TimeActivationSeconds", 0.5, "IsRepeat", true, "Category", "cat", "Section", "sec",
		"IsPrivate", true, "Priority", 77, "Group", "own", "PreviewOutput", "shown", "Action", Action, "Template", Template,
		"ConflictMask", 5, "SourceTrigger", "ab★")
	for Register in [CreateHotstring.Bind("*", "ab", "xy", Options), CreateCaseSensitiveHotstrings.Bind("*", "ab", "xy", Options),
			CreateCaseSensitiveHotstrings.Bind("", "ab", "xy", Options), CreateCaseSensitiveHotstrings.Bind("*", ",b", "xy", Options)]
		_HRV_With(Body.Bind(Register))
	Body(Register) {
		global HSE_RegistryByGroup
		Register.Call()
		AssertFalse(HSE_RegistryByGroup.Has("cat.sec"), "a named group wins over the section")
		for Spec in HSE_RegistryByGroup["own"] {
			for Field, Value in Map("OnlyText", false, "FinalResult", true, "TimeActivationSeconds", 0.5, "IsRepeat", true, "Category", "cat",
					"Section", "sec", "IsPrivate", true, "Priority", 77, "ConflictMask", 5, "SourceTrigger", "ab★")
				AssertTrue(Spec.%Field% == Value, Field . " is " . Spec.%Field%)
			AssertTrue(Spec.EntryAction == Action && Spec.EntryTemplate == Template)
			AssertTrue(Spec.PreviewOutput = "shown", "the bubble text, in the capitals of the variant")
			AssertTrue((Spec.PreviewOutput == "SHOWN") == (Spec.Replacement == "XY"), Spec.Trigger . " shows " . Spec.PreviewOutput)
		}
	}
	_HRV_With(Preview)
	Preview() {
		global HSE_RegistryByGroup
		Fields := ["name"], Values := ["A"]
		CreateHotstring("*", "ab", "xy", Map("PreviewFields", Fields, "PreviewValues", Values))
		CreateHotstring("*", "cd", "xy", Map("PreviewFields", "name", "PreviewValues", "A"))
		Fields.Push("late"), Values.Push("late")
		Spec := HSE_RegistryByGroup["default"][1]
		AssertEqual(1, Spec.PreviewFields.Length, "the entry keeps what it was registered with")
		AssertEqual(1, Spec.PreviewValues.Length)
		AssertTrue(Spec.PreviewFields[1] == "name" && Spec.PreviewValues[1] == "A")
		AssertFalse(HSE_RegistryByGroup["default"][2].HasOwnProp("PreviewFields") || HSE_RegistryByGroup["default"][2].HasOwnProp("PreviewValues"))
	}
}
Test("registered variants: every option follows each form of the entry (registered-variants)", _HRV_EveryOption)

_HRV_RawCallbacks() {
	_HRV_With(Body)
	Body() {
		global HSE_RegistryByGroup, HSE_PRIORITY_COMMON
		Answer := () => 0
		CreateRawCallbackHotstring("*?", "abc", Answer)
		Plain := HSE_RegistryByGroup["default"][1]
		AssertTrue(Plain.RawCallback == true && Plain.Callback == Answer && Plain.Star && Plain.InWord)
		AssertTrue(Plain.TimeActivationSeconds == 0 && Plain.Category == "" && Plain.Section == "" && Plain.Priority == HSE_PRIORITY_COMMON)
		AssertTrue(Plain.PrevCharKey == "b")
		AssertFalse(Plain.HasOwnProp("SupportsPreparation") || Plain.HasOwnProp("PersonalSource"))
		CreateRawCallbackHotstring("", "abc", Answer, Map("TimeActivationSeconds", 2, "Category", "cat", "Section", "sec", "Priority", 9,
			"SupportsPreparation", true))
		Full := HSE_RegistryByGroup["cat.sec"][1]
		AssertTrue(Full.TimeActivationSeconds == 2 && Full.Priority == 9 && Full.SupportsPreparation == true && !Full.Star)
		CreateRawCallbackHotstring("", "abc", Answer, Map("Group", "own", "SupportsPreparation", false))
		AssertFalse(HSE_RegistryByGroup["own"][1].HasOwnProp("SupportsPreparation"))
		for Wrong in ["1", 2, -1, 0.0]
			_HRV_RefusesPreparation(Wrong)
	}
}
Test("registered variants: an entry that types by itself keeps its own options (registered-variants)", _HRV_RawCallbacks)

_HRV_RefusesPreparation(Wrong) {
	try CreateRawCallbackHotstring("", "abc", () => 0, Map("SupportsPreparation", Wrong))
	catch TypeError as Err {
		AssertContains(Err.Message, "must be Boolean")
		return
	}
	AssertTrue(false, "a preparation that is not a yes or a no is refused")
}

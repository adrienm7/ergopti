; tests/unit/hotstrings/engine/matching/test_built_entries.ahk

; ==============================================================================
; MODULE: What an Entry Is Registered With
; DESCRIPTION:
; The priority, the options and the text an entry gets when its source leaves them
; out, what the recorder of the tests is told, and how a TOML output is read.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================================
; =======================================
; ======= 1/ Priority and options =======
; =======================================
; =======================================

_BLE_Priority() {
	global HSE_PRIORITY_COMMON
	Asked := []
	Resolver := (Args*) => (Asked.Push(_HUI_Join(Args)), { Priority: 42 })
	Read(Options) {
		_HRV_With(Body)
		Body() {
			global HSE_RegistryByGroup
			CreateHotstring("", "ab", "x", Options)
			for Group, Specs in HSE_RegistryByGroup
				Asked.Push(Specs[1].Priority)
		}
	}
	_HUI_With([[HotstringsResolve, Resolver]], () => (Read(Map("Category", "cat", "Section", "sec")), Read(Map("Section", "sec")),
		Read(Map("Category", "cat", "Priority", 7))))
	AssertExact("cat|sec, 42, " . HSE_PRIORITY_COMMON . ", 7", _HUI_Join(Asked, ", "), "only an entry of a category, without its own priority, asks for one")
}
Test("built entries: an entry without a category has the common priority (built-entries)", _BLE_Priority)

; The three ways an entry is registered: as written, conformed, in each capital.
_BLE_Ways(Options) => [CreateHotstring.Bind("*", "ab★", "xy", Options), CreateCaseSensitiveHotstrings.Bind("*", "ab★", "xy", Options),
	CreateCaseSensitiveHotstrings.Bind("", "ab★", "xy", Options)]

_BLE_LeftOut() {
	for Options in [Map("Priority", 3), Map("Priority", 3, "ConflictMask", 0, "PreviewOutput", "")]
		for Register in _BLE_Ways(Options)
			_HRV_With(Body.Bind(Register))
	Body(Register) {
		global HSE_RegistryByGroup
		Register.Call()
		for Spec in HSE_RegistryByGroup["default"] {
			AssertEqual(3, Spec.Priority)
			AssertTrue(Spec.Callback == 0, "a text has no code to run")
			for Field in ["ConflictMask", "SourceTrigger", "PreviewOutput", "EntryAction", "EntryTemplate", "PersonalSource"]
				AssertFalse(Spec.HasOwnProp(Field), Field . " is not carried")
		}
	}
}
Test("built entries: an option left out is not carried (built-entries)", _BLE_LeftOut)

_BLE_TimedCharacter() {
	_HRV_With(Body)
	Body() {
		global HSE_RegistryByGroup
		CreateRawCallbackHotstring("?", "abc", () => 0)
		CreateRawCallbackHotstring("*?", "abc", () => 0)
		CreateCaseSensitiveHotstrings("*", ",b★", "x")
		CreateCaseSensitiveHotstrings("", ",b", "x")
		Seen := []
		for Spec in HSE_RegistryByGroup["default"]
			if Spec.Trigger == "abc" || Spec.Trigger == ",b★" || Spec.Trigger == ",b"
				Seen.Push(Spec.Trigger . " " . Spec.PrevCharKey)
		Expected := []
		for Row in [["abc", false], ["abc", true], [",b★", true], [",b", false]]
			Expected.Push(Row[1] . " " . (Row[2] ? SubStr(Row[1], -2, 1) : SubStr(Row[1], -1)))
		AssertExact(_HUI_Join(Expected, ", "), _HUI_Join(Seen, ", "), "the end character counts as the last key when there is one")
	}
}
Test("built entries: the delay is counted from the key before the last (built-entries)", _BLE_TimedCharacter)





; ===============================
; ===============================
; ======= 2/ The recorder =======
; ===============================
; ===============================

_BLE_Recorded() {
	Raw := (*) => 0
	for Row in [[CreateHotstring.Bind("*?", "Ab", "x"), ":*?B0O:Ab|0"], [CreateRawCallbackHotstring.Bind("*?C", "Ab", Raw), ":*?CB0O:Ab|<Func>"],
			[CreateCaseSensitiveHotstrings.Bind("*C", "Ab", "x"), ":*B0O:ab|0"],
			[CreateCaseSensitiveHotstrings.Bind("?", "Ab", "x"), ":?CB0O:ab|0, :?CB0O:AB|0, :?CB0O:Ab|0"]] {
		Told := []
		_HRV_With(Body.Bind(Row[1], Told))
		AssertExact(Row[2], _HUI_Join(Told, ", "))
	}
	Body(Register, Told) {
		global _HotstringRegistrar
		_HotstringRegistrar := (Spec, Callback) => Told.Push(Spec . "|" . (IsObject(Callback) ? "<" . Type(Callback) . ">" : Callback))
		Register.Call()
	}
}
Test("built entries: a recorder is told each trigger with its flags (built-entries)", _BLE_Recorded)





; ========================
; ========================
; ======= 3/ Texts =======
; ========================
; ========================

_BLE_TomlText() {
	Shown(Output) => _HRV_Shown(HSE_RegisterFromTomlFlags.Bind(true, "", "ab", Output, Map("Priority", 1)))
	AssertExact("ab>" . Chr(0x27C3), Shown("{U+27C3}"), "a character by its number is that character")
	AssertExact("ab>a{b}", Shown("a{{}b{}}"), "a written brace is one brace")
	Plain() => _HUI_With([[SendKeysParseOutput, _HOR_Throw]], () => Shown("plain text}"))
	AssertExact("ab>plain text}", Plain(), "a text without a brace or a new line is taken as it is")
}
Test("built entries: a TOML output is the text it stands for (built-entries)", _BLE_TomlText)

_BLE_MagicKeyAlone() {
	AssertExact("★>x", _HRV_Shown(CreateCaseSensitiveHotstrings.Bind("", "★", "x")), "it has no capital, so it is registered once")
	AssertExact("★★>x | ★★>X", _HRV_Shown(CreateCaseSensitiveHotstrings.Bind("", "★★", "x")))
}
Test("built entries: the magic key alone is one entry (built-entries)", _BLE_MagicKeyAlone)

_BLE_LastSingleUnit() {
	Text := Chr(0xFFFF) . "ab"
	AssertExact(Text, _HSE_ReplTitle(Text), "the second character is not the first one")
}
Test("built entries: a title raises one character, whatever its number (built-entries)", _BLE_LastSingleUnit)

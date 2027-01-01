; tests/unit/hotstrings/engine/expander/test_typed_sum.ahk

; ==============================================================================
; MODULE: Typed Sum
; DESCRIPTION:
; The result typed after the « = » of a sum (hotstrings/engine/expander/
; typed_sum.ahk): the port replays every shared vector
; (typed_sum.cases.json), which macOS, Linux and the phone keyboards replay too,
; then the setting drives the watcher's real character callback and the
; hotstring dispatcher on a small screen that applies every recorded burst.
; ==============================================================================

#Requires AutoHotkey v2.0

; The application's text: what the keys and the recorded bursts left on it.
class _TypedSumScreen {
	static Text := ""
	static Seen := 0

	static Apply() {
		global _Stub_RecordedSends
		while this.Seen < _Stub_RecordedSends.Length {
			Burst := _Stub_RecordedSends[++this.Seen].args[1]
			if RegExMatch(Burst, "^\{BackSpace (\d+)\}", &Match) {
				this.Text := SubStr(this.Text, 1, StrLen(this.Text) - Match[1])
				Burst := SubStr(Burst, StrLen(Match[0]) + 1)
			}
			this.Text .= StrReplace(Burst, "{Text}", "")
		}
		return this.Text
	}

	; Types a text: each key goes down, then its character reaches the watcher.
	static Type(Text) {
		for Char in StrSplit(Text) {
			this.Text .= Char
			_PrefixTakeUndoOnKeyDown(0x20)
			_OnPrefixChar(0, Char, (*) => 0, (*) => true)
			_PrefixCancelRender()
			this.Apply()
		}
		return this.Text
	}

	; Presses Backspace: the application deletes a character, then the watcher
	; follows it as it does on the key's press.
	static Backspace() {
		global HSE_Undoable
		this.Text := SubStr(this.Text, 1, -1)
		Undo := HSE_Undoable
		HSE_Undoable := ""
		if MagicKeySpace_OnKeyDown(Undo, true) || !IsObject(Undo) || !HSE_UndoExpansion(Undo, 1)
			HSE_FeedBackspace(true, true)
		return this.Apply()
	}
}

; Runs Body on a fresh screen, and restores every global it touches.
; @param Options {Map} off, secure, personal_only, paused: true; language.
_TypedSumWith(Body, Options := Map()) {
	global _TypographyLayer, _DictionaryLayer, CategoryEnabled, Features, _PrefixBuffer, _PrefixFocusedControlToken
	global _LC_Settings, HSE_Undoable, _PrefixLastKeyTick, HSE_AnswerModes, HSE_MagicKeySpaceEnabled
	global _HSE_SecureFieldProbe, _HSE_FireLogQueue, HSE_PersonalOnly, HSE_BackspaceRestoreWindowMs, _TypedSumOffer
	Saved := { Layer: _TypographyLayer, Dictionary: _DictionaryLayer, Categories: CategoryEnabled, Features: Features,
		Prefix: _PrefixBuffer, Focus: _PrefixFocusedControlToken, Languages: _LC_Settings, Tick: _PrefixLastKeyTick,
		Answers: HSE_AnswerModes, Space: HSE_MagicKeySpaceEnabled, Secure: _HSE_SecureFieldProbe,
		Queue: _HSE_FireLogQueue, PersonalOnly: IsSet(HSE_PersonalOnly) ? HSE_PersonalOnly : false,
		Window: HSE_BackspaceRestoreWindowMs }
	ResetHotstringRecorders()
	SimulateRegularApp()
	HSE_TestReset()
	_TypographyLayer := 0
	_DictionaryLayer := 0
	try {
		Mode := Options.Get("mode", "write")
		HSE_AnswerModes := Map(ConfigLeaf.TYPED_SUMS, Mode, ConfigLeaf.QUICK_UNITS, Mode,
			ConfigLeaf.QUICK_CURRENCIES, Mode, ConfigLeaf.QUICK_TIMES, Mode, ConfigLeaf.QUICK_DATES, Mode, ConfigLeaf.QUICK_NUMBERS, Mode)
		_TypedSumOffer.Offer := 0, _TypedSumOffer.Asked := 0
		HSE_MagicKeySpaceEnabled := false
		HSE_BackspaceRestoreWindowMs := ""
		HSE_PersonalOnly := Options.Get("personal_only", false)
		_HSE_SecureFieldProbe := () => Options.Get("secure", false)
		_HSE_FireLogQueue := []
		CategoryEnabled := Map("Hotstrings", true)
		Features := Map("hotstrings", Map("typography", Map("language", Options.Get("language", "fr"))))
		_LC_Settings := 0
		_PrefixBuffer := ""
		_PrefixFocusedControlToken := 1
		_PrefixLastKeyTick := ""
		HSE_Undoable := ""
		CreateHotstring("C", "gm", "Gmail")
		HSE_FeedReset(true)
		_TypedSumScreen.Text := ""
		_TypedSumScreen.Seen := _Stub_RecordedSends.Length
		if Options.Get("paused", false) {
			Suspend(true)
			try Body.Call(_TypedSumScreen)
			finally Suspend(false)
		} else
			Body.Call(_TypedSumScreen)
	} finally {
		_PrefixInvalidateDeferredEffects()
		_TypographyLayer := Saved.Layer
		_DictionaryLayer := Saved.Dictionary
		CategoryEnabled := Saved.Categories
		Features := Saved.Features
		_PrefixBuffer := Saved.Prefix
		_PrefixFocusedControlToken := Saved.Focus
		_LC_Settings := Saved.Languages
		_PrefixLastKeyTick := Saved.Tick
		HSE_AnswerModes := Saved.Answers
		_TypedSumOffer.Offer := 0, _TypedSumOffer.Asked := 0, _TypedSumOffer.SurfaceFn := TooltipSurfaceTokenIsCurrent
		_TypedSumOffer.TabClaimed := false, _TypedSumOffer.TabKeyDownSeen := false
		HSE_MagicKeySpaceEnabled := Saved.Space
		HSE_BackspaceRestoreWindowMs := Saved.Window
		HSE_PersonalOnly := Saved.PersonalOnly
		_HSE_SecureFieldProbe := Saved.Secure
		_HSE_FireLogQueue := Saved.Queue
		HSE_Undoable := ""
		HSE_TestReset()
	}
}

; What a text types on a fresh screen.
_TypedSumTyped(Text, Options := Map()) {
	Shown := ""
	Read(Screen) => Shown := Screen.Type(Text)
	_TypedSumWith(Read, Options)
	return Shown
}

; The rule with the shipped names of the functions.
_TypedSumOf(Text, Comma) => TypedSum_Of(Text, Comma, TypedSum_Data().Names)
_TypedSumWritten(Text, Comma) => TypedSum_Written(Text, Comma, TypedSum_Data().Names)

TestTypedSum_SharedVectors() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\typed_sum.cases.json", "UTF-8"))
	Replayed := 0, Sums := 0
	for Vector in Corpus["vectors"] {
		Comma := Vector.Get("decimal_comma", Corpus["defaults"]["decimal_comma"]) ? true : false
		Expected := Vector["expected"]
		Name := Vector["typed"] . (Comma ? "" : " (decimal point)")
		if IsObject(Expected) {
			AssertEqual("", _TypedSumOf(Vector["typed"], Comma), Name . " is no sum")
			AssertEqual("", _TypedSumWritten(Vector["typed"], Comma), Name . " writes nothing")
		} else {
			AssertEqual(Expected, _TypedSumOf(Vector["typed"], Comma), Name)
			AssertEqual(Vector["written"], _TypedSumWritten(Vector["typed"], Comma), Name . ", written")
			Sums += 1
		}
		Replayed += 1
	}
	AssertEqual(Corpus["vectors"].Length, Replayed, "every shared vector is replayed")
	Assert(Sums > 0 && Sums < Replayed, "the vectors hold sums and texts that are none")
}
Test("(typed-sum) the port answers every shared vector", TestTypedSum_SharedVectors)

; Drawn sums, each with what an exact calculator answers.
TestTypedSum_RandomSums() {
	global _SharedDir
	Vectors := JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\_generated\typed_sum_random.cases.json", "UTF-8"))["vectors"]
	AssertTrue(Vectors.Length > 0, "the file holds sums")
	for Vector in Vectors
		AssertEqual(Vector["expected"], _TypedSumOf(Vector["typed"], Vector["decimal_comma"] ? true : false), Vector["typed"])
}
Test("(typed-sum) random sums give what an exact calculator gives", TestTypedSum_RandomSums)

TestTypedSum_QuietTyping() {
	global HSE_QuietTyping
	HSE_QuietTyping := true
	try AssertEqual("12 + 30 =", _TypedSumTyped("12 + 30 ="))
	finally HSE_QuietTyping := false
	AssertEqual("12 + 30 = 42", _TypedSumTyped("12 + 30 ="))
}
Test("(leave-text-alone) a sum gets no result", TestTypedSum_QuietTyping)
; The sums the phone keyboards answer: the table names the decimal sign.
TestTypedSum_PhoneVectors() {
	Corpus := JsonParse(FileRead(RepoPaths.Abs("packages")
		. "\core\ergopti-core\tests\common\unit\sum_vectors.json", "UTF-8"))
	CommaOf := Map(",", true, ".", false)
	Sums := 0
	for Vector in Corpus["vectors"] {
		; A null `expected` is an object: no sum.
		Expected := IsObject(Vector["expected"]) ? "" : Vector["expected"]
		Sums += Expected == "" ? 0 : 1
		AssertEqual(Expected, _TypedSumOf(Vector["text"], CommaOf[Vector["separator"]]), Vector["text"])
	}
	Assert(Sums > 0 && Sums < Corpus["vectors"].Length, "the table holds sums and texts that are none")
}
Test("(typed-sum) the port answers every sum of the phones", TestTypedSum_PhoneVectors)

TestTypedSum_Refusals() {
	Threw := false
	try TypedSum_Of(12, true, Map())
	catch TypeError
		Threw := true
	AssertTrue(Threw, "a text that is no string is refused")
	Threw := false
	try TypedSum_Of("1+1=", "yes", Map())
	catch TypeError
		Threw := true
	AssertTrue(Threw, "a decimal comma that is no boolean is refused")
}
Test("(typed-sum) invalid arguments fail fast", TestTypedSum_Refusals)

TestTypedSum_On() {
	global HSE_Buffer, _HSE_FireLogQueue
	AssertEqual("12 + 30 = 42", _TypedSumTyped("12 + 30 ="), "the result after the space before « = »")
	AssertEqual("12+30=42", _TypedSumTyped("12+30="), "none when « = » sticks to the sum")
	AssertEqual("10/4=2,5", _TypedSumTyped("10/4="), "French parts the decimals with a comma")
	AssertEqual("10/4=2,5", _TypedSumTyped("10/4=", Map("language", "fr-CA")), "French of Canada with a comma")
	AssertEqual("10/4=2.5", _TypedSumTyped("10/4=", Map("language", "en")), "English with a point")
	Check(Screen) {
		AssertEqual("2*3=6", Screen.Type("2*3="))
		AssertEqual("2*3=6", HSE_Buffer, "the matcher reads what the screen shows")
		AssertEqual(0, _HSE_FireLogQueue.Length, "a typed sum is no hotstring use")
		AssertEqual("2*3=6 ", Screen.Type(" "), "typing goes on after it")
	}
	_TypedSumWith(Check)
}
Test("(typed-sum) on, « = » after a sum types its result", TestTypedSum_On)

TestTypedSum_Nothing() {
	AssertEqual("12 + 30 =", _TypedSumTyped("12 + 30 =", Map("mode", "off")), "off, nothing is typed")
	AssertEqual("offer", ManifestDefaultFor(ConfigKey.HOTSTRINGS_TYPED_SUMS), "a computer starts by offering the result")
	AssertEqual("offer", ManifestDefaultFor(ConfigKey.HOTSTRINGS_QUICK_UNITS), "and the answer about units")
	AssertEqual("offer", ManifestDefaultFor(ConfigKey.HOTSTRINGS_QUICK_CURRENCIES), "and about currencies")
	AssertEqual("offer", ManifestDefaultFor(ConfigKey.HOTSTRINGS_QUICK_TIMES), "and about hours")
	AssertEqual("offer", ManifestDefaultFor(ConfigKey.HOTSTRINGS_QUICK_DATES), "and about days")
	AssertEqual("offer", ManifestDefaultFor(ConfigKey.HOTSTRINGS_QUICK_NUMBERS), "and about numbers")
	AssertEqual("12 + 30 =", _TypedSumTyped("12 + 30 =", Map("mode", "offer")), "offered, nothing is typed by itself")
	AssertEqual("f(2)+3 =", _TypedSumTyped("f(2)+3 ="), "what only looks like a sum")
	AssertEqual("a = 3", _TypedSumTyped("a = 3"), "a lone letter")
	AssertEqual("1+1=", _TypedSumTyped("1+1=", Map("secure", true)), "nothing in a password field")
	AssertEqual("1+1=", _TypedSumTyped("1+1=", Map("personal_only", true)), "nor where only personal hotstrings run")
	AssertEqual("1+1=", _TypedSumTyped("1+1=", Map("paused", true)), "nor while the driver is paused")
}
Test("(typed-sum) off, or where it does not belong, nothing is typed", TestTypedSum_Nothing)

TestTypedSum_Gated() {
	global CategoryEnabled
	Check(Screen) {
		CategoryEnabled := Map("Hotstrings", false)
		AssertEqual("1+1=", Screen.Type("1+1="), "the Hotstrings gate and its disabled applications hold it")
	}
	_TypedSumWith(Check)
}
Test("(typed-sum) the Hotstrings gate holds it", TestTypedSum_Gated)

TestTypedSum_Backspace() {
	global HSE_Buffer
	Check(Screen) {
		AssertEqual("12 + 30 = 42", Screen.Type("12 + 30 ="))
		AssertEqual("12 + 30 =", Screen.Backspace(), "Backspace takes the result back")
		AssertEqual("12 + 30 =", HSE_Buffer)
		AssertEqual("12 + 30 ", Screen.Backspace(), "the next one deletes « = »")
	}
	_TypedSumWith(Check)
}
Test("(typed-sum) Backspace takes the result back", TestTypedSum_Backspace)

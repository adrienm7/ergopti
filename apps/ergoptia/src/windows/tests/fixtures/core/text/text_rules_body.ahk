; tests/fixtures/core/text/text_rules_body.ahk

; ==============================================================================
; MODULE: Rules Of Texts And Numbers
; DESCRIPTION:
; Writes down what the readers of addresses, characters, numbers, dates, source
; files, font sizes and typed values answer for each kind of text. A character
; outside ASCII is written as its code units. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

Ui_MsgBox(Text, Title, Options) => Story.Say("box(" . Text . "," . Title . "," . Options . ")")
#Include ..\..\..\..\core\text\engine\utils.ahk
#Include ..\..\..\..\core\text\engine\number.ahk
#Include ..\..\..\..\core\text\engine\source_text_codec.ahk
#Include ..\..\..\..\core\logger\engine\wall_clock.ahk
#Include ..\..\..\..\core\lifecycle\engine\value_check.ahk
#Include ..\..\..\..\core\ui\engine\font_scale.ahk

A11ySystem_TextScalePercent.DefineProp("Call", {call: (Self) => Story.Ask("scale", 150)})

; A text with its code units outside ASCII written as <hexadecimal>.
Plain(Text) {
	Result := ""
	Loop StrLen(Text) {
		Code := NumGet(StrPtr(Text), (A_Index - 1) * 2, "UShort")
		Result .= Code < 32 || Code > 126 ? Format("<{:X}>", Code) : Chr(Code)
	}
	return Result
}
Shown(Value) {
	if Value is Array {
		Text := ""
		for Item in Value
			Text .= (A_Index > 1 ? " " : "") . Shown(Item)
		return "[" . Text . "]"
	}
	if Value is Map {
		Text := ""
		for Name, Item in Value
			Text .= (Text == "" ? "" : " ") . Name . "=" . Shown(Item)
		return "{" . Text . "}"
	}
	return Value is Float && Value - Value != 0 ? (Value == Endless ? "endless" : "no number") : Value is Float ? "float " . Format("{:.17g}", Value) : Value is Integer ? Value : IsObject(Value) ? Type(Value) : '"' . Plain(Value) . '"'
}
Run(Label, Work, Said := 0) => Story.One(Plain(Label), () => Shown(Work()), Said)
; One call of each function named, on each text.
Each(Functions, Texts, Rest*) {
	for Name, Fn in Functions
		for Text in Texts
			Run(Name . " " . (Text is String ? "'" . Text . "'" : Type(Text) . " " . (IsObject(Text) ? "" : Text)), Fn.Bind(Text, Rest*))
}

Endless := 1.0e308 * 10, Unnumbered := Endless - Endless
High := Chr(0xD83D), Low := Chr(0xDE00), Smile := High . Low, Flag := Chr(0x1F1EB) . Chr(0x1F1F7)
Texts := ["", "a", "ab", "é", Smile, "a" . Smile, Smile . "a", "a" . Smile . "b", High, Low, "a" . High, "a" . Low, High . "a", Low . "a", Low . High, High . High, High . Smile, Smile . Low, Chr(0xDBFF) . Chr(0xDFFF), Chr(0xD800) . Chr(0xDC00), Chr(0xD7FF) . Chr(0xDC00), Chr(0xDC00) . Chr(0xDC00), Chr(0xD800) . Chr(0xE000), Chr(0xD800) . Chr(0xDBFF), Chr(0xE000) . "z", Smile . Smile]

; Characters.
Each(Map("length of", _TextCodepointLength, "steps over", _TextCaretSteps, "characters of", _TextCodepoints, "last whole character of", _TextCompleteTailScalar, "last character of", _TextLastCodepoint, "last but one of", _TextPenultimateCodepoint), Texts)
Each(Map("length of", _TextCodepointLength, "steps over", _TextCaretSteps, "characters of", _TextCodepoints, "last whole character of", _TextCompleteTailScalar, "last character of", _TextLastCodepoint, "last but one of", _TextPenultimateCodepoint), [5])
Run("reference of a magic word", () => HSE_TimeGateReferenceChar("abc", true)), Run("reference of a word", () => HSE_TimeGateReferenceChar("abc", false))
for Name, Fn in Map("head", TextHeadWithinUnits, "tail", _TextTailWithinUnits, "tail units", _TextTailCodeUnits) {
	for Text in ["abc", "a" . Smile . "b", Smile . Smile, Low . "a" . High, ""]
		for Limit in [0, 1, 2, 3, 4, 5]
			Run(Name . " " . Limit . " of '" . Text . "'", Fn.Bind(Text, Limit))
	Run(Name . " of a number", Fn.Bind(5, 1)), Run(Name . " below nothing", Fn.Bind("a", -1)), Run(Name . " as a word", Fn.Bind("a", "1"))
}
; The clusters a caret crosses at once: each range by its ends and its neighbours.
for Edge in [0x02FF, 0x0300, 0x036F, 0x0370, 0x1AAF, 0x1AB0, 0x1AFF, 0x1B00, 0x1DBF, 0x1DC0, 0x1DFF, 0x1E00, 0x200C, 0x200D, 0x200E, 0x20CF, 0x20D0, 0x20FF, 0x2100, 0xFDFF, 0xFE00, 0xFE0F, 0xFE10, 0xFE1F, 0xFE20, 0xFE2F, 0xFE30, 0x1F3FA, 0x1F3FB, 0x1F3FF, 0x1F400, 0xE001F, 0xE0020, 0xE007F, 0xE0080, 0xE00FF, 0xE0100, 0xE01EF, 0xE01F0, 0x1F1E5, 0x1F1E6, 0x1F1FF, 0x1F200]
	Run("steps over a letter then " . Format("{:X}", Edge), _TextCaretSteps.Bind("a" . Chr(Edge)))
for Name, Text in Map("a flag", Flag, "two flags", Flag . Flag, "a flag and a half", Flag . Chr(0x1F1EB), "half a flag", Chr(0x1F1EB), "half a flag and a letter", Chr(0x1F1EB) . "a" . Chr(0x1F1F7), "a flag marked", Chr(0x1F1EB) . Chr(0x301) . Chr(0x1F1F7), "a flag joined", "a" . Chr(0x200D) . Chr(0x1F1EB) . Chr(0x1F1F7), "a line end", "`r`n", "a line end upside down", "`n`r", "two line ends", "`r`n`r`n", "a mark alone", Chr(0x301), "a family", Smile . Chr(0x200D) . Smile, "a family twice", Smile . Chr(0x200D) . Smile . Smile, "a joiner alone", Chr(0x200D) . "a", "the first and last half flags", Chr(0x1F1E6) . Chr(0x1F1FF), "beside the half flags", Chr(0x1F1E5) . Chr(0x1F200))
	Run("steps over " . Name, _TextCaretSteps.Bind(Text))

; Addresses and keys.
Each(Map("address of", UriEncode, "file of", FilePathToUrl), ["", "az AZ09", "-._~", "@[``{/:", "é", Smile, "C:\a b\c%d", "\\host\part", "\one", "//x"])
Each(Map("text at", UriDecode), ["", "a", "%41", "a%41b", "%4", "%", "a%", "%4z", "%zz%41", "%c3%A9", "%C3", "a%2Fb%2f", "%41%42", "x%41%", "é%41é", "%00a", "%FF", "%g1a", "%1g", "ab%20cd%20ef", "%%41"])
Each(Map("keys of", SendEscapeLiteral), ["", "a", "{", "}", "{}", "^~+!#", "a{b}c^d~e+f!g#h", "``z"])

; Numbers.
Parsed(Fn, Raw) => (Kept := "none", Done := Fn(Raw, &Kept), [Done, Kept])
Numbers := ["0", "-0", "000", "-000", "7", "007", "-7", "+7", "", "-", "7a", "7`n", " 7", "1.5", "9223372036854775807", "9223372036854775808", "-9223372036854775808", "-9223372036854775809", "0009223372036854775807", "10000000000000000000", "0x1F", "-0x1f", "+0x1F", "0x7FFFFFFFFFFFFFFF", "0x8000000000000000", "-0x8000000000000000", "-0x8000000000000001", "0x0", "0x00000000000000001", "0x10000000000000000", "0x", " 0x1F `t", "0x7fffffffffffffff", "0xffffffffffffffff"]
Each(Map("signed", Parsed.Bind(NumberTryParseSignedInteger), "typed", Parsed.Bind(NumberTryParseInputInteger), "real", Parsed.Bind(NumberTryParseFiniteFloat)), Numbers)
Each(Map("typed", Parsed.Bind(NumberTryParseInputInteger)), [5, 1.5, "+9223372036854775807", " 7 "])
Each(Map("real", Parsed.Bind(NumberTryParseFiniteFloat)), ["1e308", "1.7976931348623157e308", "-1.7976931348623157e308", "1e309", "-1e309", "x", "1.5e-3", 2])
for Value in [0.1, 0.5, 1.0, 1 / 3, 2 / 3, 0.1 + 0.2, 1.0e22, 123456789012345.67, 5.0e-324, 1.7976931348623157e+308, 100.0]
	Run("shortest " . Format("{:.17g}", Value), NumberShortestFloatText.Bind(Value))
Run("shortest of an integer", () => NumberShortestFloatText(5)), Run("shortest of no number", () => NumberShortestFloatText(Unnumbered)), Run("shortest of the infinite", () => NumberShortestFloatText(Endless))

; Source files.
Bytes(Values*) {
	Kept := Buffer(Values.Length)
	for Value in Values
		NumPut("UChar", Value, Kept, A_Index - 1)
	return Kept
}
Source(Values*) => SourceTextDecodeExact(Bytes(Values*))
for Name, Values in Map("nothing", [], "a letter", [0x61], "an accent", [0xC3, 0xA9], "a smile", [0xF0, 0x9F, 0x98, 0x80], "a broken accent", [0xC3], "a marked text", [0xEF, 0xBB, 0xBF, 0x61], "a mark alone", [0xEF, 0xBB, 0xBF], "half a mark", [0xEF, 0xBB], "another mark", [0xEF, 0xBB, 0xBE], "a mark that starts badly", [0xEE, 0xBB, 0xBF, 0x61], "a mark broken in the middle", [0xEF, 0xBC, 0xBF], "a wide text", [0xFF, 0xFE, 0x61, 0], "a wide mark alone", [0xFF, 0xFE], "half a wide unit", [0xFF, 0xFE, 0x61], "one byte of a wide mark", [0xFF], "a wide mark reversed", [0xFE, 0xFF, 0, 0x61], "almost a wide mark", [0xFF, 0xFD], "a wide smile", [0xFF, 0xFE, 0x3D, 0xD8, 0, 0xDE], "a wide high half", [0xFF, 0xFE, 0x3D, 0xD8], "a wide low half", [0xFF, 0xFE, 0, 0xDE], "a wide high half then a letter", [0xFF, 0xFE, 0x3D, 0xD8, 0x61, 0], "a wide low half after a letter", [0xFF, 0xFE, 0x61, 0, 0, 0xDC, 0x61, 0], "a letter after a wide smile", [0xFF, 0xFE, 0x3D, 0xD8, 0, 0xDE, 0x61, 0], "a null", [0x61, 0, 0x62], "a wide null", [0xFF, 0xFE, 0x61, 0, 0, 0, 0x62, 0], "a surrogate in bytes", [0xED, 0xA0, 0x80], "two letters", [0x61, 0x62])
	Run("source of " . Name, Source.Bind(Values*))
Run("source of a text", () => SourceTextDecodeExact("a"))
; The slow walk, met when the bytes cannot be judged at once: units past their end.
Walked(Offset, Units, Values*) => (Kept := Bytes(Values*), SourceTextRequireUnicodeScalars(Kept, Offset, Units), "accepted")
Run("walk over nothing", () => Walked(0, 0)), Run("walk past the end", () => Walked(0, 2, 0x61, 0)), Run("walk exactly", () => Walked(2, 1, 0, 0, 0x61, 0)), Run("walk by address", () => (Kept := Bytes(0, 0, 0x61, 0), SourceTextRequireUnicodeScalars(Kept.Ptr, 2, 1), "accepted")), Run("walk by address to a null", () => (Kept := Bytes(0, 0, 0x61, 0), SourceTextRequireUnicodeScalars(Kept.Ptr, 0, 2), "accepted"))
for Name, Units in Map("a low half first", [0xDC00], "the last low half", [0xDFFF], "past the halves", [0xE000], "before the halves", [0xD7FF], "a pair", [0xD800, 0xDC00], "the last pair", [0xDBFF, 0xDFFF], "a high half then past", [0xD800, 0xE000], "a high half then before", [0xD800, 0xDBFF], "two pairs", [0xD800, 0xDC00, 0xD800, 0xDC00], "a pair then half", [0xD800, 0xDC00, 0xD800])
	Run("walk over " . Name, Wide.Bind(Units))
Wide(Units) {
	Kept := Buffer(Units.Length * 2)
	for Unit in Units
		NumPut("UShort", Unit, Kept, A_Index * 2 - 2)
	SourceTextRequireUnicodeScalars(Kept, 0, Units.Length)
	return "accepted"
}

; Dates.
Moment(Given*) {
	Kept := Map("year", 2026, "month", 1, "day", 2, "hour", 3, "minute", 4, "second", 5, "millisecond", 6)
	for Name, Value in Map(Given*)
		Value == "none" ? Kept.Delete(Name) : Kept[Name] := Value
	return Kept
}
At(Given*) => WallClockTimestamp(, () => Moment(Given*))
Run("moment", At), Run("moment with a point", () => WallClockTimestamp(".", () => Moment())), Run("moment with a number", () => WallClockTimestamp(5)), Run("moment of nothing", () => WallClockTimestamp(, () => 0)), Run("moment now", () => WallClockTimestamp() ~= "^" . A_YYYY . "-\d\d-\d\d \d\d:\d\d:\d\d:\d{3}$"), Run("moment, one millisecond later", () => At("millisecond", 7)), Run("moment, held", () => (At(), A_IsCritical))
for Name, Values in Map("year", [1600, 1601, 9999, 10000, "2026", "none"], "month", [0, 1, 12, 13, "none"], "day", [0, 1, 31, 32], "hour", [-1, 0, 23, 24], "minute", [-1, 0, 59, 60], "second", [-1, 0, 59, 60], "millisecond", [-1, 0, 999, 1000])
	for Value in Values
		Run("moment, " . Name . " " . Value, At.Bind(Name, Value))
; Two moments whose fields could be told as one number: the second is not the first said again.
for Name, Pair in Map("a minute for sixty seconds", [["minute", 0, "second", 59], ["minute", 1, "second", 0]], "an hour for a hundred minutes", [["hour", 0, "minute", 59], ["hour", 1, "minute", 0]], "a day for its hours", [["day", 1, "hour", 23], ["day", 2, "hour", 0]], "a month for its days", [["month", 1, "day", 31], ["month", 2, "day", 1]], "a year for its months", [["year", 2025, "month", 12], ["year", 2026, "month", 1]], "a second more, an hour less", [["hour", 5, "second", 5], ["hour", 4, "second", 6]])
	Run("moments, " . Name, ((First, Second) => [At(First*), At(Second*), At(First*)]).Bind(Pair*))

; Font sizes.
class Page {
	SetFont(Given*) => Story.Say("font" . Shown(Given))
}
for Options in ["s10", "S10 bold", "bold s10", "s10 s20", "s10.5 cRed", "s0.1", "cs10", "s10x", "bold", "", "  s8  ", "s8`ts9", "s", "norm s12 q5"]
	Run("size '" . Options . "'", Gui_FontOptions.Bind(Options, 150)), Run("size alike '" . Options . "'", Gui_FontOptions.Bind(Options, 100))
Run("size of the system", () => Gui_FontOptions("s10")), Run("size too small", () => Gui_FontOptions("s10", 99)), Run("size in words", () => Gui_FontOptions("s10", "150")), Run("size with half a point", () => Gui_FontOptions("s10", 125))
Run("font", () => Shown(Gui_SetFont(Page(), "s10"))), Run("font named", () => Shown(Gui_SetFont(Page(), "s10", "Font")))

; Values typed.
Schema := Map("settings", Map("a.b", Map("type", "boolean"), "a.*", Map("type", "integer", "min", 1, "max", 9), "x.*.z", Map("type", "string"), "A.C", Map("type", "path")))
for Key in ["a.b", "a.c", "a.*", "a", "a.b.c", "x.y.z", "x.y.Z", "X.y.z", "x.y.q", "A.C", 5]
	Run("setting " . Key, ValueCheckEntryFor.Bind(Key, Schema))
Whole := Map("type", "integer", "min", -2, "max", 9, "special", [Map("value", 42, "label_key", "k.off")]), Real := Map("type", "decimal", "min", 0.5, "max", 2.5), Free := Map("type", "decimal")
Entries := Map("whole", Whole, "real", Real, "free", Free, "yes", Map("type", "boolean"), "choice", Map("type", "enum", "values", ["one", "Two"]), "text", Map("type", "string", "max_length", 2), "empty text", Map("type", "string", "allow_empty", true), "full text", Map("type", "string", "allow_empty", false), "path", Map("type", "path"), "address", Map("type", "url"), "other", Map("type", "other"), "in capitals", Map("type", "INTEGER"))
Values := [0, 1, 2, -2, -3, 9, 10, 42, 0.5, 0.4, 2.5, 2.6, 1.5, 3.0, 42.0, "", "1", "one", "two", "Two", "ab", "abc", Smile . "a", Smile . Smile . "a", "http://a", "https://a b", "https://a", "ftp://a", "http://", "http://a`n", "http://" . Chr(0x7F), Unnumbered, Endless, Map()]
for Name, Entry in Entries
	for Value in Values
		Run("value of " . Name . ", " . Shown(Value), ValueCheckValue.Bind(Entry, Value))
Run("value of nothing", () => ValueCheckValue(0, 1)), Run("value without kind", () => ValueCheckValue(Map(), 1))
Percent := Map("type", "decimal", "min", 0.1, "max", 1.5, "entry_scale", 100, "entry_type", "integer", "special", [Map("value", 0.125, "label_key", "k.half")]), Seconds := Map("type", "integer", "min", 1, "max", 9, "unit", "s"), Typed := Map("whole", Whole, "real", Real, "free", Free, "percent", Percent, "yes", Entries["yes"], "choice", Entries["choice"], "text", Entries["text"], "path", Entries["path"], "address", Entries["address"])
for Name, Entry in Typed
	for Text in ["", " ", "5", " 5 ", "+5", "-2", "-3", "1,5", "1.5", "+1,5", "1.", ".5", "1e3", "9007199254740991", "9007199254740992", "-9007199254740992", "50", "true", "false", "True", "Two", " Two", "ab", "abc", "http://a", 5]
		Run("typed " . Name . ", " . Shown(Text), ValueCheckParseEntry.Bind(Entry, Text))
for Name, Entry in Map("whole", Whole, "real", Real, "yes", Entries["yes"], "text", Entries["text"])
	Run("typed " . Name . ", nothing for a default", ValueCheckParseEntry.Bind(Entry, " ", 7)), Run("typed " . Name . ", nothing to inherit", ValueCheckParseEntry.Bind(Entry, "", ValueCheckInherit())), Run("typed " . Name . ", nothing for an object", ValueCheckParseEntry.Bind(Entry, "", Map()))
for Name, Entry in Map("whole", Whole, "percent", Percent, "seconds", Seconds, "seconds typed", Map("type", "integer", "unit", "s", "entry_unit", "ms"), "text", Entries["text"], "choice", Entries["choice"])
	for Reason in ["below_minimum", "too_long", "not_allowed", "not_url", "empty"]
		Run("said of " . Name . ", " . Reason, ValueCheckMessageParts.Bind(Entry, Map("reason", Reason, "min", 1, "max", 9)))
for Value in [5, 5.0, 5.5, -0.25, 9007199254740991.0, 9007199254740992.0, -9007199254740992.0, 1 / 3]
	Run("written " . Shown(Value), ValueCheckFormatNumber.Bind(Value))
Words(Key) => Story.Ask("words", "<" . Key . " {1} {2} {3} {1}>", Key)
Run("sentence", () => ValueCheckRenderMessage([Map("key", "k", "args", [5.0, "x", Map("key", "u")]), Map("key", "l", "args", [])], Words)), Run("sentence of nothing", () => ValueCheckRenderMessage([], Words)), Run("sentence without words", () => ValueCheckRenderMessage([Map("key", "k", "args", [])], Words), Map("words1", "")), Run("sentence of a number", () => ValueCheckRenderMessage([Map("key", "k", "args", [])], Words), Map("words1", 5))
for Scale in [1, 100, 0.001, 3]
	Run("bound times " . Scale, _ValueCheckScaled.Bind(0.35, Scale))
Run("presenter", () => ValueCheckSetRefusalPresenter()), Run("presenter given", () => (ValueCheckSetRefusalPresenter((Key, Result) => Story.Say("told " . Key . " " . Result["reason"])), ValueCheckShowRefusal("a.b", Map("reason", "empty")), "told")), Run("presenter kept", () => ValueCheckSetRefusalPresenter()), Run("presenter given back", () => (ValueCheckSetRefusalPresenter(0), ValueCheckSetRefusalPresenter()))
Run("required", () => ValueCheckRequire("a.c", 5, Schema)), Run("required badly", () => ValueCheckRequire("a.c", 10, Schema)), Run("required, an object", () => ValueCheckRequire("a.c", Map(), Schema)), Run("required, unknown", () => ValueCheckRequire("q", 1, Schema))
for Key in ValueSchemaData()["settings"] {
	Known := Key
	break
}
Run("refusal shown", () => (ValueCheckShowRefusal(Known, Map("reason", "empty", "min", 1, "max", 2), "typed"), Story.Trace := RegExReplace(Story.Trace, StrReplace(Known, ".", "\."), "KEY"), Story.Trace := RegExReplace(Story.Trace, "box\(.*,dialog", "box(...,dialog"), "shown")), Run("refusal of an object shown", () => (ValueCheckShowRefusal(Known, Map("reason", "empty", "min", 1, "max", 2), Map()), Story.Trace := RegExReplace(Story.Trace, StrReplace(Known, ".", "\."), "KEY"), Story.Trace := RegExReplace(Story.Trace, "box\(.*,dialog", "box(...,dialog"), "shown"))
ExitApp(0)

; tests/unit/hotstrings/engine/personal/test_phone_exchange.ahk

; ==============================================================================
; MODULE: Personal Hotstrings Between A Computer And A Phone (Windows)
; DESCRIPTION:
; Replays common/tests/corpus/hotstrings/phone_exchange.cases.json, which the
; phones replay with engines of their own and macOS and Linux with their reader
; (common/tests/lua/hotstrings/editor/phone_exchange_contract.lua): a phone must
; take from the personal file of a computer what the computer itself registers,
; and a computer must read what a phone writes.
;
; A damaged file is not compared: a phone, macOS and Linux refuse it whole here,
; Windows registers the lines that still read (engine/readable_source.ahk, held
; by its own tests).
; ==============================================================================

#Requires AutoHotkey v2.0

; The bits of the flags of a phone.
global _PEX_WORD := 1, _PEX_AUTO := 2, _PEX_FOLD := 4, _PEX_STRICT := 8, _PEX_FINAL := 16

; What only Windows leaves: its pattern of an entry line knows a closed list of
; fields and asks for their commas. The other systems pass over a field they do
; not know. Asserted, so that a reader that learns them takes its line away.
global _PEX_LEFT_HERE := Map(
	"what-nobody-reads-is-not-told", "a field no version knows yet",
	"odd-no-comma-between-two-values", "a comma missing between two fields")

_PEX_Corpus() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\phone_exchange.cases.json", "UTF-8"))
}

; What an output writes, or false when it also presses a key that writes nothing.
_PEX_Typed(Output, Keys) {
	Typed := ""
	for Token in SendKeysParseOutput(Output)["tokens"] {
		if Token["kind"] == "text"
			Typed .= Token["value"]
		else if Keys.Has(Token["id"]) {
			loop Token["count"]
				Typed .= Keys[Token["id"]]
		} else
			return false
	}
	return Typed
}

_PEX_Flags(Match) {
	global _PEX_WORD, _PEX_AUTO, _PEX_FOLD, _PEX_STRICT, _PEX_FINAL
	return (Match[3] == "true" ? _PEX_WORD : 0) + (Match[4] == "true" ? _PEX_AUTO : 0)
		+ (Match[6] == "true" ? _PEX_FINAL : 0)
		+ (Match[7] == "true" ? _PEX_STRICT : Match[5] == "true" ? _PEX_FOLD : 0)
}

; The table a line gives its hotstring.
_PEX_Table(Line) {
	Position := 1
	_TOML_DocumentToken(Line, &Position, "=")
	ValuePosition := 1
	return _TOML_DocumentValue(_TOML_DocumentToken(SubStr(Line, Position), &ValuePosition, ""))
}

; Whether a phone, which only writes a text, has no use for the hotstring.
_PEX_IsLeft(Line, Output, Typed) {
	Table := _PEX_Table(Line)
	if HS_EntryActionFields(Table) || Table.Has("alternatives") || Table.Has("pick")
		return true
	Template := Table.Get("template", 0)
	return (Template is TOML_Bool && Template.Value && RegExMatch(Output, "[{}]")) || Typed == "" || Typed is Integer
}

; What the readers of the driver make of a file.
; @returns {Array} The hotstrings, as a phone tells them.
_PEX_Read(Text, Keys) {
	return _ETF_WithFile(Text, Read)
	Read(Path) {
		Content := HotstringsReadableText(Path)
		Config := ParseTomlGroupConfig("phone_exchange", Path)
		Kept := Map(), Order := []
		for Section in ReadPersonalToml(true, 0, Text)["sections_order"]
			for Row in HotstringsSectionEntries(Path, Content, Section)
				Keep(Row, Config.Sections.Get(Section, { Priority: "" }).Priority, Config.Priority, Kept, Order)
		Entries := []
		for Trigger in Order
			Entries.Push(Kept[Trigger].Said)
		return Entries
	}
	Keep(Row, OfSection, OfFile, Kept, Order) {
		global HSE_PRIORITY_PERSONAL
		if !HS_DecodeEntryTexts(Row.Match[1], Row.Match[2], &Trigger, &Output)
			return
		Typed := _PEX_Typed(Output, Keys)
		if _PEX_IsLeft(Row.Line, Output, Typed)
			return
		Priority := _ParseEntryPriority(Row.Line,
			OfSection != "" ? OfSection : OfFile != "" ? OfFile : HSE_PRIORITY_PERSONAL)
		if !Kept.Has(Trigger)
			Order.Push(Trigger)
		else if Priority <= Kept[Trigger].Priority
			return
		Kept[Trigger] := { Priority: Priority,
			Said: Map("trigger", Trigger, "output", Typed, "flags", _PEX_Flags(Row.Match)) }
	}
}

_PEX_Tell(Entries) {
	Told := ""
	for Entry in Entries
		Told .= Entry["trigger"] . " → " . Entry["output"] . " (" . Entry["flags"] . ")`n"
	return Told
}

_PEX_Replay(Vector, Keys) {
	global _PEX_LEFT_HERE
	Wanted := _PEX_LEFT_HERE.Has(Vector["id"]) ? [] : Vector["entries"]
	AssertExact(_PEX_Tell(Wanted), _PEX_Tell(_PEX_Read(Vector["text"], Keys)), "what a phone takes")
}

; One line more, and all the file held before.
_PEX_ReplayAdd(Add, Keys) {
	Before := _PEX_Read(Add["text"], Keys), After := _PEX_Read(Add["file"], Keys)
	AssertEqual(Before.Length + 1, After.Length, "one more")
	AssertTrue(InStr("`n" . _PEX_Tell(After), "`n" . _PEX_Tell([Add["entry"]]), true), "the new one")
}

_PEX_Register() {
	Cases := _PEX_Corpus()
	Keys := Cases["keys"]
	Test("phone exchange: the corpus holds its cases",
		() => AssertTrue(Cases["vectors"].Length > 40 && Cases["adds"].Length > 19))
	for Vector in Cases["vectors"]
		if !Vector.Has("damaged")
			Test("phone exchange: " . Vector["id"], _PEX_Replay.Bind(Vector, Keys))
	for Add in Cases["adds"]
		if Add.Has("file")
			Test("phone exchange: a phone added one, " . Add["id"], _PEX_ReplayAdd.Bind(Add, Keys))
	Written := Cases["written"]
	Test("phone exchange: a computer reads the file a phone exports", () => AssertExact(
		_PEX_Tell(Written["entries"]), _PEX_Tell(_PEX_Read(Written["file"], Keys))))
}
_PEX_Register()

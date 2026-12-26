; packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_source.ahk

; ==============================================================================
; MODULE: Wrap-symbol settings file
; DESCRIPTION:
; What the driver reads in wrap_symbols.toml, hand edits and files of older
; versions included; what it refuses, with the reason in the log and the file
; protected from then on; and the receipt that ties the live symbols to the file
; they came from. Runs in the private world of test_wrap_symbols_catalogue.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Reading the file =======
; ===================================
; ===================================

_WSL_ReadsWhatAPersonWrites(World) {
	global _WS_LoadFailed
	Quote := Chr(34)
	Sources := [
		["no final line break", '[[disabled]]`nchar = "("', "(:1 | "],
		["a byte order mark", Chr(0xFEFF) . '[[disabled]]`nchar = "("`n', "(:1 | "],
		["two byte order marks", Chr(0xFEFF) . Chr(0xFEFF) . '[[disabled]]`nchar = "("`n', "(:1 | "],
		["a byte order mark inside a comment", "#" . Chr(0xFEFF) . ' note`n[[disabled]]`nchar = "("`n', "(:1 | "],
		["only pairs", '[[custom]]`nleft = "a"`nright = "b"`n', "| ab"],
		["only symbols switched on", '[[enabled]]`nchar = "-"`n', "-:0 | "],
		["comments with a semicolon", '`; ends with "`n`; second [line`n[[disabled]]`nchar = "(" `; here "`n`; last "one"', "(:1 | "],
		["a semicolon between quotes", '[[custom]]`nleft = ";"`nright = "#"`n', "| `;#"],
		["the list of older versions", '[disabled]`nchars = "(, [,,`t* "`n', "(:1 *:1 [:1 | "],
		["the older list in several tables", '[[disabled]]`nchars = "("`n[[disabled]]`nchars = "["`n', "(:1 [:1 | "],
		["a pair without its closing symbol", '[[custom]]`nleft = "a"`n[[custom]]`nleft = "c"`nright = ""`n', "| aa cc"],
		["a pair with neither symbol", '[[custom]]`nnote = "x"`n[[custom]]`nleft = "a"`n', "| aa"],
		["a section of a newer version", '[[later]]`nchar = "("`n[[disabled]]`nchar = "["`n', "[:1 | "]
	]
	for Source in Sources {
		_WSW_Write(World.Path, Source[2])
		AssertEqual(1, WrapSymbols_Init(World.Root . "\"), Source[1])
		AssertFalse(_WS_LoadFailed, Source[1] . ": understood")
		AssertEqual(Source[3], _WSM_State(), Source[1])
	}
}
Test("wrap symbols: a hand-edited or older settings file is understood", _WSW_Run.Bind(_WSL_ReadsWhatAPersonWrites))

_WSL_RefusedSources() {
	Text := "must be nonempty text", Table := "must be a table", Single := "single-symbol domain"
	return [
		["a line that is no setting", "x`n", "uninterpreted record"],
		["one stray character after a comment", "`; note`nx", "uninterpreted record"],
		["a broken section", "[[disabled]`n", "Could not read or interpret"],
		["switched-off symbols that are a number", "disabled = 5`n", "disabled wrap-symbol source has an unsupported shape"],
		["a switched-off entry that is a number", "disabled = [1]`n", "disabled entry " . Table],
		["an empty switched-off symbol", '[[disabled]]`nchar = ""`n', "A disabled wrap symbol " . Text],
		["a switched-off number", "[[disabled]]`nchar = 5`n", "A disabled wrap symbol " . Text],
		["an older list that is a number", "[[disabled]]`nchars = 5`n", "must be comma-separated text"],
		["switched-on symbols that are a number", "enabled = 5`n", "Enabled wrap symbols require a table array"],
		["a switched-on entry that is a number", "enabled = [1]`n", Table . " with a char"],
		["a switched-on entry without a symbol", "[[enabled]]`nnote = 1`n", Table . " with a char"],
		["an empty switched-on symbol", '[[enabled]]`nchar = ""`n', "An enabled wrap symbol " . Text],
		["a switched-on number", "[[enabled]]`nchar = 5`n", "An enabled wrap symbol " . Text],
		["a symbol both off and on", '[[disabled]]`nchar = "("`n[[enabled]]`nchar = "("`n', "both disabled and enabled"],
		["pairs that are a number", "custom = 5`n", "Custom wrap symbols require a table array"],
		["a pair that is a number", "custom = [1]`n", "A custom wrap-symbol entry " . Table],
		["a pair without its opening symbol", '[[custom]]`nright = "b"`n', "has no opening symbol"],
		["an opening number", '[[custom]]`nleft = 5`nright = "b"`n', "Custom wrap symbols " . Text],
		["a closing number", '[[custom]]`nleft = "a"`nright = 5`n', "Custom wrap symbols " . Text],
		["an empty opening symbol", '[[custom]]`nleft = ""`nright = "b"`n', "Custom wrap symbols " . Text],
		["two opening characters", '[[custom]]`nleft = "ab"`nright = "c"`n', Single],
		["two closing characters", '[[custom]]`nleft = "a"`nright = "bc"`n', Single]
	]
}

_WSL_ProtectsWhatItCannotRead(World) {
	for Source in _WSL_RefusedSources() {
		_WSW_Write(World.Path, Source[2])
		_WSL_ExpectLatched(World, Source[1], Source[3])
	}
	_WSW_Write(World.Path, '[[disabled]]`nchar = "("`n')
	Held := FileOpen(World.Path, "r-rwd")
	try _WSL_ExpectLatched(World, "a file another program holds", "cannot be read as exact UTF-8", false)
	finally Held.Close()
	AssertEqual(1, WrapSymbols_Init(World.Root . "\"))
	AssertEqual(1, WrapSymbols_Toggle("["), "a restart on a readable file saves again")
}

_WSL_ExpectLatched(World, Context, Words, Readable := true) {
	global _WS_LoadFailed
	Log := _WSW_Log(World, () => WrapSymbols_Init(World.Root . "\"), &Result)
	AssertTrue(_WS_LoadFailed, Context . ": not understood")
	AssertContains(Log, Words, Context . ": the log says why")
	AssertEqual("| ", _WSM_State(), Context . ": nothing half-read is shown")
	if Readable
		_WSW_Refuses(World, () => WrapSymbols_Toggle("("), "could not be read at load", Context . ", then a change")
}
Test("wrap symbols: a file that is not understood is reported and never overwritten",
	_WSW_Run.Bind(_WSL_ProtectsWhatItCannotRead))





; =====================================
; =====================================
; ======= 2/ The source receipt =======
; =====================================
; =====================================

_WSL_ErrorOf(Fn) {
	try Fn.Call()
	catch Any as Err
		return Err.Message
	return "(no error)"
}

_WSL_OnlyAReadFileGivesAReceipt(World) {
	global _WS_Custom, _WS_Disabled
	Whole := Map("status", "ok", "content", "")
	for Args in [["x", Map(), Whole], [[], "x", Whole], [[], Map(), "x"]]
		AssertContains(_WSL_ErrorOf(_WS_BindSourceReceipt.Bind(Args[1], Args[2], World.Path, Args[3])),
			"needs a complete projection")
	for Source in [Map("status", "error", "content", ""), Map("status", "ok"), Map("status", "ok", "content", 5),
		Map("content", "")]
		AssertContains(_WSL_ErrorOf(_WS_BindSourceReceipt.Bind([], Map(), World.Path, Source)),
			"cannot issue write permission")
	Receipt := _WS_BindSourceReceipt(_WS_Custom, _WS_Disabled, World.Path, Whole)
	AssertTrue(IsObject(Receipt), "a read file gives a receipt")
	AssertTrue(_WS_CurrentSourceReceipt(World.Path) == Receipt, "which admits the next change")
}
Test("wrap symbols: only a file read whole gives the right to write it",
	_WSW_Run.Bind(_WSL_OnlyAReadFileGivesAReceipt, '[[disabled]]`nchar = "("`n'))

; The receipt is void as soon as one of the four facts it holds has changed.
_WSL_AReceiptNamesOneState(World) {
	global _WS_Custom, _WS_Disabled
	Custom := _WS_Custom, Disabled := _WS_Disabled
	Receipt := _WS_CurrentSourceReceipt(World.Path)
	AssertEqual(1, _WS_SourceReceiptCurrent(Receipt, World.Path), "the state just read")
	Expect(Context, Path := World.Path) {
		AssertEqual(0, _WS_CurrentSourceReceipt(Path), Context . ": no receipt")
		AssertEqual(0, _WS_SourceReceiptCurrent(Receipt, Path), Context . ": the old one is void")
	}
	Expect("another file", World.Root . "\other.toml")
	_WS_Disabled := Disabled.Clone()
	Expect("other switches")
	_WS_Disabled := "damaged"
	Expect("damaged switches")
	_WS_Disabled := Disabled, _WS_Custom := "damaged"
	Expect("damaged pairs")
	_WS_Custom := []
	Expect("pairs no file was read for")
	_WS_Custom.DefineProp("_WS_SourceReceipt", {Value: Receipt})
	Expect("pairs that borrow a receipt")
	_WS_Custom := Custom
	AssertEqual(0, _WS_SourceReceiptCurrent(5, World.Path), "a receipt that is no receipt")
	AssertEqual(0, _WS_SourceReceiptCurrent(Receipt.Clone(), World.Path), "a copied receipt")
	AssertEqual(1, _WS_SourceReceiptCurrent(Receipt, World.Path), "the state read is current again")
}
Test("wrap symbols: a receipt is good for the state and the file it was given for",
	_WSW_Run.Bind(_WSL_AReceiptNamesOneState, '[[disabled]]`nchar = "("`n'))

_WSL_EscapedText() {
	for Text in ["plain", Chr(34) . "\", "a`tb`nc", "« é » " . Chr(0x1F600)]
		AssertEqual(Text, _WS_UnescapeToml(_WS_EscapeToml(Text)), "written then read")
	AssertEqual("\" . Chr(34), _WS_EscapeToml(Chr(34)), "a quote never closes the text early")
}
Test("wrap symbols: a symbol is read back as it was written", _WSL_EscapedText)

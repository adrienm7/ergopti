; packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_catalogue.ahk

; ==============================================================================
; MODULE: Wrap-symbol catalogue
; DESCRIPTION:
; What the driver makes of the shared catalogue of wrapping symbols: which pairs
; it keeps, which it leaves off, and the brackets and quotes that still wrap
; when the catalogue is missing, damaged or empty. Also holds the private world
; (its own folder, catalogue, settings file and log) the other wrap-symbol tests
; of this folder run in.
; ==============================================================================

#Requires AutoHotkey v2.0





; What a driver that has not started yet knows of its settings file.
global _WSW_AT_LOAD := [_WS_Config_Path, _WS_LoadFailed]





; ============================
; ============================
; ======= 1/ The world =======
; ============================
; ============================

global _WSW_CATALOGUE := '{"groups": ['
	. '{"i18n": "group.brackets", "default_enabled": true, "pairs": ['
	. '{"left": "(", "right": ")"}, {"left": "[", "right": "]"}, {"left": "* ", "right": " *"}]},'
	. '{"i18n": "group.dashes", "default_enabled": false, "pairs": ['
	. '{"left": "-", "right": "-", "show_codepoint": true}]}]}'

; Runs Body(World) with a private folder as both the shared data and the settings
; folder. World: Root, Path (wrap_symbols.toml), Lines (the log written meanwhile).
_WSW_Run(Body, Settings := "", Catalogue := unset) {
	global _SharedDir, _WS_Config_Path, _WS_Disabled, _WS_Custom, _WS_LoadFailed, _WS_StateEpoch, _WS_ACTIVE_PAIRS
	global _WS_BUILTIN_PAIRS, _WS_BUILTIN_GROUPS, _WS_DEFAULT_OFF, _WS_SHOW_CODEPOINT, _WSW_CATALOGUE
	Saved := [_SharedDir, _WS_Config_Path, _WS_Disabled, _WS_Custom, _WS_LoadFailed, _WS_StateEpoch,
		_WS_ACTIVE_PAIRS, _WS_BUILTIN_PAIRS, _WS_BUILTIN_GROUPS, _WS_DEFAULT_OFF, _WS_SHOW_CODEPOINT]
	Root := A_Temp . "\ergopti_wrap_world_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1, 999999)
	World := {Root: Root, Path: Root . "\wrap_symbols.toml", Json: Root . "\keyboard\data\wrap_symbols\wrap_symbols.json", Lines: []}
	DirCreate(Root . "\keyboard\data\wrap_symbols")
	try {
		LoggerSetTestSink((Line) => World.Lines.Push(Line))
		_SharedDir := Root
		_WSW_Write(World.Json, IsSet(Catalogue) ? Catalogue : _WSW_CATALOGUE)
		if Settings != ""
			_WSW_Write(World.Path, Settings)
		AssertEqual(1, WrapSymbols_Init(Root . "\"), "the private settings load")
		Body.Call(World)
	} finally {
		LoggerClearTestSink()
		if A_IsSuspended
			Suspend(0)
		_SharedDir := Saved[1], _WS_Config_Path := Saved[2], _WS_Disabled := Saved[3], _WS_Custom := Saved[4]
		_WS_LoadFailed := Saved[5], _WS_StateEpoch := Saved[6], _WS_ACTIVE_PAIRS := Saved[7]
		_WS_BUILTIN_PAIRS := Saved[8], _WS_BUILTIN_GROUPS := Saved[9]
		_WS_DEFAULT_OFF := Saved[10], _WS_SHOW_CODEPOINT := Saved[11]
		DirDelete(Root, true)
	}
}

; Replaces a file with exactly this text, without a byte order mark.
_WSW_Write(Path, Text) {
	Stream := FileOpen(Path, "w", "UTF-8-RAW")
	Stream.Write(Text), Stream.Close()
}

_WSW_Read(Path) => FileExist(Path) ? FileRead(Path, "UTF-8-RAW") : "(no file)"

; What the log says while Fn runs. The logger drops a line repeated at once, so
; the last one is forgotten first.
_WSW_Log(World, Fn, &Result := 0) {
	global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
	World.Lines.Length := 0
	Result := Fn.Call()
	Text := ""
	for Line in World.Lines
		Text .= Line . "`n"
	return Text
}

; Checks that Fn answers false, says why, and leaves the file, the live state and
; the folder as they were.
_WSW_Refuses(World, Fn, Words, Context) {
	global _WS_Disabled, _WS_Custom, _WS_ACTIVE_PAIRS, _WS_StateEpoch
	Before := [_WS_Disabled, _WS_Custom, _WS_ACTIVE_PAIRS, _WS_StateEpoch, _WSW_Read(World.Path)]
	Log := _WSW_Log(World, Fn, &Result)
	AssertEqual(0, Result, Context . ": refused")
	AssertContains(Log, Words, Context . ": the log says why")
	for Index, Now in [_WS_Disabled, _WS_Custom, _WS_ACTIVE_PAIRS, _WS_StateEpoch, _WSW_Read(World.Path)]
		AssertTrue(Now == Before[Index], Context . ": nothing changes (" . Index . ")")
	AssertEqual("", _WSW_Stages(World), Context . ": no staging file stays")
}

_WSW_Stages(World) {
	Names := ""
	loop files World.Root . "\*.tmp"
		Names .= A_LoopFileName . " "
	return Names
}

; The pairs of a list, as one line.
_WSW_Line(Pairs) {
	Text := ""
	for Pair in Pairs
		Text .= Pair["left"] . Pair["right"] . " "
	return RTrim(Text)
}





; ========================================
; ========================================
; ======= 2/ Reading the catalogue =======
; ========================================
; ========================================

_WSC2_FallsBackToBracketsAndQuotes() {
	Brackets := "() [] {} <> " . Chr(34) . Chr(34) . " ''"
	Unreadable := Map("an empty file", "", "a damaged file", '{"groups": [', "a list", "[1]",
		"no groups", '{"other": 1}', "groups that are no list", '{"groups": 5}')
	for Context, Text in Unreadable
		_WSW_Run(_WSC2_ExpectFallback.Bind(Context, Brackets, true), , Text)
	for Context, Text in Map("no group", '{"groups": []}', "groups without a pair", '{"groups": [{"pairs": []}]}')
		_WSW_Run(_WSC2_ExpectFallback.Bind(Context, Brackets, false), , Text)
}

_WSC2_ExpectFallback(Context, Brackets, Warned, World) {
	global _WS_BUILTIN_PAIRS, _WS_BUILTIN_GROUPS
	AssertEqual(Warned, InStr(_WSW_Log(World, _WS_LoadBuiltinCatalogue), "emergency fallback") > 0,
		Context . ": the log tells an unreadable catalogue")
	AssertEqual(Brackets, _WSW_Line(_WS_BUILTIN_PAIRS), Context)
	AssertEqual(2, _WS_BUILTIN_GROUPS.Length, Context . ": two groups")
	AssertEqual("menu.shortcuts.wrap_group_delimiters", _WS_BUILTIN_GROUPS[1]["i18n"], Context)
	AssertEqual("menu.shortcuts.wrap_group_quotes", _WS_BUILTIN_GROUPS[2]["i18n"], Context)
	AssertEqual(4, _WS_BUILTIN_GROUPS[1]["pairs"].Length, Context)
	AssertEqual(6, WrapSymbols_EnabledCount(), Context . ": all of them wrap without a setting")
}
Test("wrap symbols: brackets and quotes still wrap without a usable catalogue", _WSC2_FallsBackToBracketsAndQuotes)

_WSC2_MissingOrLockedCatalogue(World) {
	global _WS_BUILTIN_PAIRS
	Held := FileOpen(World.Json, "r-rwd")
	try {
		AssertContains(_WSW_Log(World, _WS_LoadBuiltinCatalogue), "emergency fallback", "a locked catalogue")
		AssertEqual(6, _WS_BUILTIN_PAIRS.Length, "a locked catalogue")
	} finally Held.Close()
	FileDelete(World.Json)
	AssertContains(_WSW_Log(World, _WS_LoadBuiltinCatalogue), "emergency fallback", "a missing catalogue")
	AssertEqual(6, _WS_BUILTIN_PAIRS.Length, "a missing catalogue")
}
Test("wrap symbols: a missing or locked catalogue leaves the emergency pairs",
	_WSW_Run.Bind(_WSC2_MissingOrLockedCatalogue))

_WSC2_KeepsOnlyWholeEntries(World) {
	global _WS_BUILTIN_PAIRS, _WS_BUILTIN_GROUPS
	_WSW_Write(World.Json, '{"groups": [5, {"i18n": "no.pairs"}, {"i18n": "odd.pairs", "pairs": 5},'
		. ' {"i18n": "broken.pairs", "pairs": [7, {"left": "x"}, {"right": "y"}]},'
		. ' {"default_enabled": true, "pairs": [{"left": "<", "right": ">"}]},'
		. ' {"i18n": 4, "default_enabled": true, "pairs": [{"left": "a", "right": "b"}, {"left": "c", "right": "d"}]}]}')
	_WS_LoadBuiltinCatalogue()
	AssertEqual("<> ab cd", _WSW_Line(_WS_BUILTIN_PAIRS), "damaged entries are skipped, the others kept")
	AssertEqual(2, _WS_BUILTIN_GROUPS.Length, "a group with no whole pair is not shown")
	AssertEqual("", _WS_BUILTIN_GROUPS[1]["i18n"], "a group without a title")
	AssertEqual("", _WS_BUILTIN_GROUPS[2]["i18n"], "a title that is not text")
}
Test("wrap symbols: a damaged catalogue entry is skipped alone", _WSW_Run.Bind(_WSC2_KeepsOnlyWholeEntries))

_WSC2_SinglePairAndReload(World) {
	global _WS_BUILTIN_PAIRS
	_WSW_Write(World.Json, '{"groups": [{"i18n": "one", "pairs": [{"left": "(", "right": ")"}]}]}')
	_WS_LoadBuiltinCatalogue()
	AssertEqual("()", _WSW_Line(_WS_BUILTIN_PAIRS), "one pair is a whole catalogue, and a reload replaces the last one")
	AssertFalse(WrapSymbols_IsEnabled("("), "a group that does not say it is on is off")
	AssertTrue(WrapSymbols_IsEnabled("-"), "a symbol the catalogue no longer names is not off")
	AssertFalse(WrapSymbols_ShowsCodepoint("-"), "nor labeled with its code point")
}
Test("wrap symbols: a reloaded catalogue replaces the one before", _WSW_Run.Bind(_WSC2_SinglePairAndReload))

_WSC2_CodePointLabels(World) {
	Pairs := ""
	for Symbol, Value in Map("a", "true", "b", "false", "c", '"1"', "d", "2")
		Pairs .= '{"left": "' . Symbol . '", "right": "' . Symbol . '", "show_codepoint": ' . Value . "}, "
	_WSW_Write(World.Json, '{"groups": [{"pairs": [' . Pairs . '{"left": "e", "right": "e"}]}]}')
	_WS_LoadBuiltinCatalogue()
	Shown := ""
	for Symbol in ["a", "b", "c", "d", "e"]
		Shown .= WrapSymbols_ShowsCodepoint(Symbol) ? Symbol : "."
	AssertEqual("a....", Shown, "only a pair that declares it true shows its code point")
}
Test("wrap symbols: only the declared pairs show their code point", _WSW_Run.Bind(_WSC2_CodePointLabels))





; ======================================
; ======================================
; ======= 3/ The pairs that wrap =======
; ======================================
; ======================================

_WSC2_ActivePairs(World) {
	global _WS_Custom
	Active := WrapSymbols_GetActivePairs()
	AssertEqual("(", Active[")"]["left"], "a closing symbol wraps with its pair")
	AssertFalse(Active.Has("-"), "a symbol off by default does not wrap")
	AssertEqual("d", Active["c"]["right"], "a custom pair wraps")
	AssertEqual("c", Active["d"]["left"], "by its closing symbol too")
	AssertEqual(")", Active["("]["right"])
	AssertEqual(8, Active.Count, "two keys per pair")
	AssertEqual(4, WrapSymbols_EnabledCount(), "three symbols of the catalogue and one custom pair")
}
Test("wrap symbols: the live map holds each side of every pair that wraps",
	_WSW_Run.Bind(_WSC2_ActivePairs, '[[custom]]`nleft = "c"`nright = "d"`n'))

_WSC2_BeforeTheStart() {
	AssertEqual("", _WSW_AT_LOAD[1], "no settings file is known, so none can be written")
	AssertEqual(0, _WSW_AT_LOAD[2], "and none was found unreadable")
}
Test("wrap symbols: a driver not started yet owns no settings file", _WSC2_BeforeTheStart)

_WSC2_TitleStopsAtEight() {
	Pairs := []
	for Symbol in StrSplit("123456789")
		Pairs.Push(Map("left", Symbol, "right", Symbol))
	AssertEqual("Digits  1 2 3 4 5 6 7 8", WrapSymbols_GroupLabel("Digits", Pairs))
}
Test("wrap symbols: a group title shows eight symbols at most", _WSC2_TitleStopsAtEight)

_WSC2_CustomPairFor(World) {
	global _WS_Custom
	_WS_Custom.Push("damaged", Map("left", "c"), Map("right", "d"))
	AssertEqual("ab", _WSW_Line([WrapSymbols_CustomPairFor("a")]), "the opening symbol")
	AssertEqual("cb", _WSW_Line([WrapSymbols_CustomPairFor("b")]), "the last saved pair wins")
	AssertEqual(0, WrapSymbols_CustomPairFor("d"), "an incomplete pair names nothing")
	AssertEqual(0, WrapSymbols_CustomPairFor("("), "a built-in symbol has no custom pair")
}
Test("wrap symbols: a typed symbol finds the custom pair it belongs to", _WSW_Run.Bind(_WSC2_CustomPairFor,
	'[[custom]]`nleft = "a"`nright = "b"`n[[custom]]`nleft = "c"`nright = "b"`n'))

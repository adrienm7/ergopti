; tests/unit/metrics/engine/reader/test_ngram_projection.ahk

; ==============================================================================
; MODULE: N-gram Projection Tests
; DESCRIPTION:
; What the dashboard receives of the token tables: which days and apps a
; selection keeps, every counter of a token, today apart from the past, and the
; same answer as text and as objects.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk

global _KNP_TABLES := Map("c", "ngram_chars", "bg", "ngram_bigrams", "tg", "ngram_trigrams", "qg", "ngram_quadgrams", "pg", "ngram_pentagrams",
	"hx", "ngram_hexagrams", "hp", "ngram_heptagrams", "w", "ngram_words", "w_bg", "ngram_word_bigrams")

; One text token of a day; c is its count, its time and errors are twice and
; three times that.
_KNP_Token(Db, Table, Day, App, Token, Count := 1, Sources := "{}", Device := "pc") {
	ReaderStore_Put(Db, Table, "device_id", Device, "date", Day, "app", App, "token", Token, "c", Count, "td", Count * 2, "cd", 1,
		"e", Count * 3, "esrc_json", Sources)
}

; The four tables of keys and shortcuts, on two devices.
_KNP_Keys(Db, Day, App) {
	for Device, Count in Map("pc", 1, "mac", 10) {
		ReaderStore_Put(Db, "ngram_shortcuts", "device_id", Device, "date", Day, "app", App, "token", "Ctrl+C", "c", Count)
		ReaderStore_Put(Db, "ngram_shortcut_bigrams", "device_id", Device, "date", Day, "app", App, "token", "Ctrl+C→Ctrl+V", "c", Count * 2)
		ReaderStore_Put(Db, "ngram_keycodes", "device_id", Device, "date", Day, "app", App, "keycode", 65, "c", Count * 3)
		ReaderStore_Put(Db, "ngram_scancodes", "device_id", Device, "date", Day, "app", App, "scancode", 30, "c", Count * 4)
	}
}

_KNP_Item(Count) => "{c:" . Count . " e:0 hs:0 llm:0 o:0 t:0}"

; The keys and shortcuts above as a projection answers them.
_KNP_KeysAnswer := {kc: "{65:" . _KNP_Item(33) . "}", sc: "{Ctrl+C:" . _KNP_Item(11) . "}", sc_bg: "{Ctrl+C→Ctrl+V:" . _KNP_Item(22) . "}",
	sc_kb: "{30:" . _KNP_Item(44) . "}"}

; A bucket of thirteen slots, empty but for those given.
_KNP_Bucket(Slots) {
	Text := ""
	for Code in ["bg", "c", "hp", "hx", "kc", "pg", "qg", "sc", "sc_bg", "sc_kb", "tg", "w", "w_bg"]
		Text .= (Text = "" ? "" : " ") . Code . ":" . (Slots.HasOwnProp(Code) ? Slots.%Code% : "{}")
	return "{" . Text . "}"
}





; ============================
; ============================
; ======= 1/ Selection =======
; ============================
; ============================

_KNP_Selection(Db, Lines) {
	for Day in ["2026-03-03", "2026-03-04", "2026-03-05"]
		for App in ["a.exe", "it's.exe", "Unknown"]
			_KNP_Token(Db, "ngram_chars", Day, App, SubStr(Day, -1) . SubStr(App, 1, 1))
	Kept(Filter) => SQLite_Query(Db, "SELECT COALESCE(group_concat(token,' '),'') AS t FROM (SELECT token FROM ngram_chars" . Filter . " ORDER BY 1);")[1]["t"]
	AssertEqual("", KLR_BuildNgramFilter("", ""), "no choice filters nothing")
	AssertEqual("4U 4a 4i 5U 5a 5i", Kept(KLR_BuildNgramFilter("2026-03-04", "")))
	AssertEqual("3U 3a 3i 4U 4a 4i", Kept(KLR_BuildNgramFilter("", "2026-03-04")))
	AssertEqual("3U 3a 3i 5U 5a 5i", Kept(KLR_BuildNgramFilter("", "", , "2026-03-04")))
	AssertEqual("3U 3i 4U 4i 5U 5i", Kept(KLR_BuildNgramFilter("", "", ["it's.exe"])))
	AssertEqual("5U 5a", Kept(KLR_BuildNgramFilter("2026-03-04", "2026-03-05", ["a.exe"], "2026-03-04")), "every choice applies at once")
	AssertEqual("3U 4U 5U", Kept(" WHERE " . KLR_BuildNgramAppPredicate([])), "without an app only the unknown ones are left")
	AssertEqual("3U 3a 3i 4U 4a 4i 5U 5a 5i", Kept(" WHERE " . KLR_BuildNgramAppPredicate(["a.exe", "it's.exe"])))
	AssertEqual("4U 4a", Kept(" WHERE date='2026-03-04'" . KLR_BuildNgramAppClause(["a.exe"])))
	Refused := 0
	try KLR_BuildNgramAppPredicate("a.exe")
	catch TypeError as Err
		Refused := Err.Message
	AssertEqual("selected_apps must be an Array when explicitly set", Refused)
}
Test("N-gram projection: a selection keeps its days, its apps and the unknown one (ngram-selection)", ReaderStore_Run.Bind(_KNP_Selection))

_KNP_Sources(Db, Lines) {
	AssertTrue(SQLite_Exec(Db, "CREATE TABLE s(id INTEGER,j TEXT);"))
	Read(Sources*) {
		SQLite_Exec(Db, "DELETE FROM s;")
		for Source in Sources
			ReaderStore_Put(Db, "s", "id", 1, "j", Source)
		Row := SQLite_Query(Db, "SELECT" . KLR_NgramSourceProjection("j") . " FROM s GROUP BY id;")[1]
		return Row["hs"] . " " . Row["llm"] . " " . Row["o"]
	}
	AssertEqual("0 0 0", Read("{}"))
	AssertEqual("1 2 12", Read('{"hotstring":1,"llm":2,"macro":4,"case":8,"none":16}'), "every other source is one bucket, typing is none")
	AssertEqual("3 5 7", Read('{"hotstring":1,"llm":2,"m":3}', '{"hotstring":2,"llm":3,"m":4}'), "the devices are added")
	AssertEqual("1 0 0", Read("broken", "", '{"hotstring":1}'), "a broken record costs only itself")
	AssertEqual("0 0 2", Read('{"m":2.9,"n":"5","p":null,"q":[1]}'), "only a number counts")
}
Test("N-gram projection: a token's sources are told apart (ngram-sources)", ReaderStore_Run.Bind(_KNP_Sources))

_KNP_Helpers() {
	AssertEqual("{c:1 e:3 hs:0 llm:0 o:0 t:2}", _WKB_Text(KLR_NewNgramItem(1, 2, 3)))
	AssertEqual("{c:1 e:3 hs:4 llm:5 o:6 t:2}", _WKB_Text(KLR_NewNgramItem(1, 2, 3, 4, 5, 6)))
	AssertEqual(_KNP_Bucket({}), _WKB_Text(KLR_NewTodayBucket()))
	for Day, Before in Map("2026-03-05", "2026-03-04", "2026-03-01", "2026-02-28", "2028-03-01", "2028-02-29", "2026-01-01", "2025-12-31", "2026-10-11", "2026-10-10")
		AssertEqual(Before, KLR_PrevDay(Day))
	PerApp := Map()
	KLR__StashAppTypeJson(PerApp, "a", "c", "")
	AssertEqual("{}", _WKB_Text(PerApp), "nothing to keep, no app")
	KLR__StashAppTypeJson(PerApp, "a", "c", "1"), KLR__StashAppTypeJson(PerApp, "a", "w", "2"), KLR__StashAppTypeJson(PerApp, "b", "c", "3")
	AssertEqual("{a:{c:1 w:2} b:{c:3}}", _WKB_Text(PerApp))
	AssertEqual('a\"b', KLR__JsonEscape('a"b'))
}
Test("N-gram projection: its small parts answer exactly (ngram-helpers)", _KNP_Helpers)





; ==========================
; ==========================
; ======= 2/ History =======
; ==========================
; ==========================

_KNP_Fill(Db, Day, App) {
	Slots := {}
	for Code, Table in _KNP_TABLES {
		_KNP_Token(Db, Table, Day, App, Code, 1, '{"hotstring":1,"llm":2,"macro":4,"none":8}')
		_KNP_Token(Db, Table, Day, App, Code, 10, , "mac")
		Slots.%Code% := "{" . Code . ":{c:11 e:33 hs:1 llm:2 o:4 t:22}}"
	}
	_KNP_Keys(Db, Day, App)
	for Code, Answer in _KNP_KeysAnswer.OwnProps()
		Slots.%Code% := Answer
	return Slots
}

_KNP_History(Db, Lines) {
	AssertEqual(_KNP_Bucket({}), _WKB_Text(KLR_ReadNgrams(0)))
	AssertEqual(_KNP_Bucket({}), _WKB_Text(JsonParse(KLR_BuildNgramsJson(0))))
	AssertEqual(_KNP_Bucket({}), _WKB_Text(KLR_ReadNgrams(Db)))
	AssertEqual(_KNP_Bucket({}), _WKB_Text(JsonParse(KLR_BuildNgramsJson(Db))))
	Expected := _KNP_Bucket(_KNP_Fill(Db, "2026-03-04", "a.exe"))
	_KNP_Token(Db, "ngram_chars", "2026-03-05", "a.exe", "later"), _KNP_Token(Db, "ngram_chars", "2026-03-04", "b.exe", "other")
	for Read in [KLR_ReadNgrams, (Args*) => JsonParse(KLR_BuildNgramsJson(Args*))] {
		AssertEqual(Expected, _WKB_Text(Read(Db, "2026-03-04", "2026-03-04", ["a.exe"])), "every table answers its own slot")
		AssertEqual(Expected, _WKB_Text(Read(Db, "", "", ["a.exe"], "2026-03-05")))
		AssertEqual(3, Read(Db)["c"].Count, "without a selection every app and day counts")
		AssertEqual(2, Read(Db, "", "", , "2026-03-05")["c"].Count)
		AssertEqual(1, Read(Db, "2026-03-05")["c"].Count)
		AssertEqual(2, Read(Db, "", "2026-03-04")["c"].Count)
	}
	AssertEqual('{"bg":{', SubStr(KLR_BuildNgramsJson(Db), 1, 7))
}
Test("N-gram projection: the past is one answer, as text and as objects (ngram-history)", ReaderStore_Run.Bind(_KNP_History))

_KNP_RowLimit(Db, Lines) {
	Saved := KLReadConst.MAX_NGRAM_ROWS
	try {
		KLReadConst.MAX_NGRAM_ROWS := 2
		for Token in ["1", "2", "3"] {
			_KNP_Token(Db, "ngram_words", "2026-03-04", "a.exe", Token)
			ReaderStore_Put(Db, "ngram_shortcuts", "device_id", "pc", "date", "2026-03-04", "app", "a.exe", "token", Token, "c", 1)
		}
		Past := KLR_ReadNgrams(Db)
		AssertEqual("2 3", Past["w"].Count . " " . Past["sc"].Count, "only the text tables are bounded")
		Today := KLR_ReadRangeSplitToday(Db, "", "", , "2026-03-04")["today"]["a.exe"]
		AssertEqual("2 3", Today["w"].Count . " " . Today["sc"].Count)
		Complete := JsonParse(KLR_BuildTodayIdxJson(Db, , true, "2026-03-04"))["a.exe"]
		AssertEqual("2 3", Complete["w"].Count . " " . Complete["sc"].Count)
		AssertEqual(3, JsonParse(KLR_BuildTodayIdxJson(Db, , false, "2026-03-04"))["a.exe"]["w"].Count, "a live update is not")
	} finally KLReadConst.MAX_NGRAM_ROWS := Saved
}
Test("N-gram projection: a very long table is bounded, keys and shortcuts are not (ngram-row-limit)", ReaderStore_Run.Bind(_KNP_RowLimit))

_KNP_Fragment(Db, Lines) {
	AssertEqual("7", KLR__HistoricalFragment(Db, "SELECT '7' AS j;", "c"))
	for Sql in ["SELECT 7 AS x;", "SELECT 7 AS j WHERE 0;", "SELECT 7 AS j UNION ALL SELECT 8;"] {
		Message := ""
		KLR_BeginPartialRead()
		try KLR_PartialStep("range", "x", KLR__HistoricalFragment.Bind(Db, Sql, "c"), "{}")
		catch Error as Err
			Message := Err.Message
		AssertEqual("0 Historical n-gram JSON projection returned no aggregate for c", KLR_EndPartialRead().Length . " " . Message, "a missing answer is a defect")
	}
}
Test("N-gram projection: a query without its one answer is a defect (ngram-fragment)", ReaderStore_Run.Bind(_KNP_Fragment))





; ========================
; ========================
; ======= 3/ Today =======
; ========================
; ========================

_KNP_TodayText(Db, Lines) {
	AssertEqual("{}", KLR_BuildTodayIdxJson(0))
	AssertEqual("{}", KLR_BuildTodayIdxJson(Db, , true, "2026-03-04"))
	App := 'a"b.exe'
	Slots := _KNP_Fill(Db, "2026-03-04", App)
	_KNP_Token(Db, "ngram_chars", "2026-03-04", "z.exe", "z"), _KNP_Token(Db, "ngram_chars", "2026-03-05", App, "later")
	_KNP_Keys(Db, "2026-03-03", App)
	Z := "z.exe:" . _KNP_Bucket({c: "{z:{c:1 e:3 hs:0 llm:0 o:0 t:2}}"})
	AssertEqual("{" . App . ":" . _KNP_Bucket(Slots) . " " . Z . "}", _WKB_Text(JsonParse(KLR_BuildTodayIdxJson(Db, , true, "2026-03-04"))))
	AssertEqual("{" . Z . "}", _WKB_Text(JsonParse(KLR_BuildTodayIdxJson(Db, ["z.exe"], true, "2026-03-04"))), "a selection keeps its apps in every table")
	for Code in ["pg", "hx", "hp"]
		Slots.DeleteProp(Code)
	AssertEqual("{" . App . ":" . _KNP_Bucket(Slots) . "}", _WKB_Text(JsonParse(KLR_BuildTodayIdxJson(Db, [App], , "2026-03-04"))),
		"a live update leaves the longest sequences out")
}
Test("N-gram projection: today is told app by app (ngram-today-text)", ReaderStore_Run.Bind(_KNP_TodayText))

; Runs a check with today's date, again when midnight passes meanwhile.
_KNP_WithToday(Check) {
	loop {
		Today := FormatTime(A_Now, "yyyy-MM-dd")
		try {
			Check(Today)
			return
		} catch Error as Err {
			if Today == FormatTime(A_Now, "yyyy-MM-dd")
				throw Err
		}
	}
}

_KNP_LiveUpdate(Db, Lines) {
	global KLR_FAST_LIMIT
	Saved := KLR_FAST_LIMIT
	AssertEqual("{historical:{} today:{}}", _WKB_Text(KLR_ReadRangeSplitTodayFast(0)))
	Check(Today) {
		for , Table in _KNP_TABLES
			SQLite_Exec(Db, "DELETE FROM " . Table . ";")
		for Table in ["ngram_shortcuts", "ngram_shortcut_bigrams", "ngram_keycodes", "ngram_scancodes"]
			SQLite_Exec(Db, "DELETE FROM " . Table . ";")
		Slots := _KNP_Fill(Db, Today, "a.exe")
		for Code in ["pg", "hx", "hp"]
			Slots.DeleteProp(Code)
		_KNP_Keys(Db, "2026-03-04", "a.exe"), _KNP_Token(Db, "ngram_chars", "2026-03-04", "a.exe", "old")
		_KNP_Token(Db, "ngram_words", Today, "z.exe", "few", 2), _KNP_Token(Db, "ngram_words", Today, "z.exe", "many", 9)
		Words := "{few:{c:2 e:6 hs:0 llm:0 o:0 t:4} many:{c:9 e:27 hs:0 llm:0 o:0 t:18}}"
		AssertEqual("{historical:{} today:{a.exe:" . _KNP_Bucket(Slots) . " z.exe:" . _KNP_Bucket({w: Words}) . "}}",
			_WKB_Text(KLR_ReadRangeSplitTodayFast(Db)))
		AssertEqual("{historical:{} today:{z.exe:" . _KNP_Bucket({w: Words}) . "}}", _WKB_Text(KLR_ReadRangeSplitTodayFast(Db, ["z.exe"])))
		AssertEqual("{z.exe:" . _KNP_Bucket({w: Words}) . "}", _WKB_Text(JsonParse(KLR_BuildTodayIdxJson(Db, ["z.exe"]))), "without a day it is today")
		KLR_FAST_LIMIT := 2
		AssertEqual("a.exe z.exe:many", _KNP_WordsOf(KLR_ReadRangeSplitTodayFast(Db)["today"]), "a bounded update keeps the most frequent")
		KLR_FAST_LIMIT := Saved
	}
	try _KNP_WithToday(Check)
	finally KLR_FAST_LIMIT := Saved
}
_KNP_WordsOf(Apps) {
	Text := ""
	for App, Bucket in Apps {
		Text .= (Text = "" ? "" : " ") . App
		for Word in Bucket["w"]
			Text .= App = "a.exe" ? "" : ":" . Word
	}
	return Text
}
Test("N-gram projection: a live update holds today's most frequent tokens (ngram-live-update)", ReaderStore_Run.Bind(_KNP_LiveUpdate))

_KNP_Split(Db, Lines) {
	for Day in ["02", "03", "04", "05", "06"]
		for App in ["a.exe", "b.exe"] {
			_KNP_Token(Db, "ngram_words", "2026-03-" . Day, App, Day . SubStr(App, 1, 1))
			ReaderStore_Put(Db, "ngram_shortcuts", "device_id", "pc", "date", "2026-03-" . Day, "app", App, "token", Day . SubStr(App, 1, 1), "c", 1)
		}
	Tokens(Bucket, Code) {
		Text := ""
		for Token in Bucket[Code]
			Text .= Token . " "
		return Text
	}
	for Sample in [["", "", "02a 03a "], ["2026-03-03", "", "03a "], ["", "2026-03-02", "02a "], ["", "2026-03-04", "02a 03a "],
		["2026-03-04", "", ""], ["2026-03-04", "2026-03-04", ""], ["2026-03-05", "", "05a 06a "], ["", "2026-03-05", "02a 03a 05a "],
		["2026-03-04", "2026-03-06", "05a 06a "], ["2026-03-05", "2026-03-05", "05a "], ["2026-03-05", "2026-03-03", ""]]
		for Read in [KLR_ReadRangeSplitToday, (Args*) => JsonParse(KLR_BuildRangeSplitTodayJson(Args*))] {
			Range := Sample[1] . ".." . Sample[2]
			Result := Read(Db, Sample[1], Sample[2], ["a.exe"], "2026-03-04")
			AssertEqual(Sample[3], Tokens(Result["historical"], "w"), "the past of " . Range)
			AssertEqual(Sample[3], Tokens(Result["historical"], "sc"))
			AssertEqual("04a 04a 1", Tokens(Result["today"]["a.exe"], "w") . Tokens(Result["today"]["a.exe"], "sc") . Result["today"].Count, "today of " . Range)
			All := Read(Db, Sample[1], Sample[2], , "2026-03-04")
			AssertEqual(2 * StrLen(Sample[3]), StrLen(Tokens(All["historical"], "w")), "without a selection both apps count")
			AssertEqual(2, All["today"].Count)
		}
	AssertEqual("{historical:" . _KNP_Bucket({}) . " today:{}}", _WKB_Text(KLR_ReadRangeSplitToday(0)))
	AssertEqual("{historical:" . _KNP_Bucket({}) . " today:{}}", _WKB_Text(JsonParse(KLR_BuildRangeSplitTodayJson(0))))
}
Test("N-gram projection: today is never counted in the past as well (ngram-split)", ReaderStore_Run.Bind(_KNP_Split))

_KNP_SplitNow(Db, Lines) {
	Check(Today) {
		SQLite_Exec(Db, "DELETE FROM ngram_words;")
		_KNP_Token(Db, "ngram_words", Today, "a.exe", "now"), _KNP_Token(Db, "ngram_words", KLR_PrevDay(Today), "a.exe", "before")
		Item := "{c:1 e:3 hs:0 llm:0 o:0 t:2}"
		Expected := "{historical:" . _KNP_Bucket({w: "{before:" . Item . "}"}) . " today:{a.exe:" . _KNP_Bucket({w: "{now:" . Item . "}"}) . "}}"
		AssertEqual(Expected, _WKB_Text(KLR_ReadRangeSplitToday(Db)))
		AssertEqual(Expected, _WKB_Text(JsonParse(KLR_BuildRangeSplitTodayJson(Db))))
	}
	_KNP_WithToday(Check)
}
Test("N-gram projection: without a captured day, today is the clock's (ngram-split-now)", ReaderStore_Run.Bind(_KNP_SplitNow))

_KNP_Refused(Db, Lines) {
	_KNP_Token(Db, "ngram_words", "2026-03-03", "a.exe", "old"), _KNP_Token(Db, "ngram_words", "2026-03-04", "a.exe", "new")
	for Table in ["ngram_chars", "ngram_keycodes", "ngram_scancodes", "ngram_shortcuts", "ngram_shortcut_bigrams"]
		SQLite_Exec(Db, "DROP TABLE " . Table . ";")
	Expected := "range/historical c rc=1, range/historical kc rc=1, range/historical sc rc=1, range/historical sc_bg rc=1, range/historical sc_kb rc=1,"
		. " range/today c rc=1, range/today kc rc=1, range/today sc_kb rc=1, range/today sc rc=1, range/today sc_bg rc=1"
	for Read in [KLR_ReadRangeSplitToday, (Args*) => JsonParse(KLR_BuildRangeSplitTodayJson(Args*))] {
		KLR_BeginPartialRead()
		Result := Read(Db, "", "", , "2026-03-04")
		AssertEqual(Expected, KLR_DescribePartialRead(KLR_EndPartialRead()), "each refused table is named")
		AssertEqual("1 1 0", Result["historical"]["w"]["old"]["c"] . " " . Result["today"]["a.exe"]["w"]["new"]["c"] . " " . Result["historical"]["c"].Count)
	}
}
Test("N-gram projection: a refused table is named and costs only itself (ngram-refused)", ReaderStore_Run.Bind(_KNP_Refused))

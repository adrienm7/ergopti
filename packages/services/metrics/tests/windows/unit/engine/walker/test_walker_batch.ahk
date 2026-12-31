; tests/unit/metrics/engine/walker/test_walker_batch.ahk

; ==============================================================================
; MODULE: Walker Batch Helper Tests
; DESCRIPTION:
; The helpers one keystroke goes through: characters, buckets, tuple keys,
; contexts and the n-gram, burst, correction and session rows of a batch.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk





; ============================
; ============================
; ======= 1/ Constants =======
; ============================
; ============================

_WKB_Timings() {
	global _TimingsCache
	Saved := _TimingsCache
	try {
		TimingsLoadShared()
		Names := ["max_keystroke_delay_ms", "think_pause_ms", "burst_gap_ms", "session_gap_ms",
			"auto_repeat_max_delay_ms", "hold_threshold_ms"]
		for Field in ["MAX_KEYSTROKE_DELAY_MS", "THINK_PAUSE_MS", "BURST_GAP_MS", "SESSION_GAP_MS",
			"AUTO_REPEAT_MAX_DELAY_MS", "HOLD_THRESHOLD_MS"]
			KLWConst.%Field% := -A_Index
		AssertEqual("[-1 -2 -3 -4 -5 -6]", _WKB_Text(KLW_TimingValues()), "the workers receive the six in this order")
		KeystatsWalkerLoadTimings()
		Expected := []
		for Name in Names
			Expected.Push(TimingsGet("keystats", Name))
		AssertEqual(_WKB_Text(Expected), _WKB_Text(KLW_TimingValues()), "each threshold takes its own shared value")
	} finally _TimingsCache := Saved
}
Test("Keystats walker: the thresholds come from the shared registry, in the workers' order (walker-timings)", _WKB_Run.Bind(_WKB_Timings))

_WKB_FingerMap() {
	; The scan codes of each finger, row by row from the digits. The names are
	; those of azerty.json: "r_" is the physical left of the board.
	Expected := Map("r_pinky", [0x29, 0x02, 0x10, 0x1E, 0x56], "r_ring", [0x03, 0x11, 0x1F, 0x2C],
		"r_mid", [0x04, 0x12, 0x20, 0x2D], "r_idx", [0x05, 0x06, 0x13, 0x14, 0x21, 0x22, 0x2E, 0x2F, 0x30],
		"l_idx", [0x07, 0x08, 0x15, 0x16, 0x23, 0x24, 0x31, 0x32], "l_mid", [0x09, 0x17, 0x25, 0x33],
		"l_ring", [0x0A, 0x18, 0x26, 0x34],
		"l_pinky", [0x0B, 0x0C, 0x0D, 0x19, 0x1A, 0x1B, 0x27, 0x28, 0x2B, 0x35])
	Codes := Map()
	for Finger, ScanCodes in Expected
		for ScanCode in ScanCodes
			Codes[ScanCode] := Finger
	AssertEqual(_WKB_Text(Codes), _WKB_Text(FingerByScanCode()), "each character key has one finger, modifiers none")
}
Test("Keystats walker: every key belongs to its touch-typing finger (walker-finger-map)", _WKB_Run.Bind(_WKB_FingerMap))

_WKB_FreshBatch() {
	KLW.batch["app_day"]["stale"] := Map()
	KLW_ResetBatch()
	Families := "{ngram_bigrams:{} ngram_chars:{} ngram_heptagrams:{} ngram_hexagrams:{} ngram_pentagrams:{}"
		. " ngram_quadgrams:{} ngram_trigrams:{} ngram_word_bigrams:{} ngram_words:{}}"
	AssertEqual("{app_buckets:{} app_day:{} app_time:{} bursts:{} chars_class:{} ergo:{} errors:{} hourly:{}"
		. " hourly_min5:{} kc_hold:{} kc_ngram:{} layouts:{} ngram:" . Families . " sc_kb_ngram:{}"
		. " sc_ngram:{ngram_shortcut_bigrams:{} ngram_shortcuts:{}} sessions:{} switches_to:{} system_day:{} titles:{}}",
		_WKB_Text(KLW.batch), "a new batch holds every table, all empty")
}
Test("Keystats walker: a new batch holds every table, all empty (walker-fresh-batch)", _WKB_Run.Bind(_WKB_FreshBatch))





; =============================
; =============================
; ======= 2/ Characters =======
; =============================
; =============================

; Units as hexadecimal, so half a pair cannot hide in a comparison.
_WKB_Units(Characters) {
	Text := ""
	for Character in Characters {
		Text .= A_Index > 1 ? " " : ""
		loop StrLen(Character)
			Text .= (A_Index > 1 ? "+" : "") . Format("{:X}", NumGet(StrPtr(Character), (A_Index - 1) * 2, "UShort"))
	}
	return Text
}

_WKB_LogicalCharacters() {
	High := Chr(0xD83D), Low := Chr(0xDE00)
	for Sample in [["", ""], ["a" . Chr(0x1F600) . "b", "61 D83D+DE00 62"],
		[Chr(0x10000), "D800+DC00"], [Chr(0x10FFFF), "DBFF+DFFF"],
		["a" . High, "61 D83D"], [High . "a", "D83D 61"], [Low . Low, "DE00 DE00"],
		[High . Chr(0xE000), "D83D E000"], [High . High . Low, "D83D D83D+DE00"],
		[Chr(0xD7FF) . Low, "D7FF DE00"], ["é", "E9"]]
		AssertEqual(Sample[2], _WKB_Units(KLW_StringToLogicalCharacters(Sample[1])), "a pair is one character, a lone half is one too")
}
Test("Keystats walker: an emoji is one character and a lone surrogate stays one (walker-logical-characters)", _WKB_Run.Bind(_WKB_LogicalCharacters))

_WKB_CharacterClasses() {
	Classes := Map("space", [" ", "`t", "`n", Chr(0xA0), Chr(0x202F)],
		"digit", ["0", "5", "9"],
		"letter", ["A", "M", "Z", "a", "m", "z", Chr(0xC0), Chr(0xE9), Chr(0x24F)],
		"punct", ["/", ":", "@", "[", "]", Chr(0x60), "{", "<", ">", "=", "+", "*", "\", "|", "-", "!", "_", "~", "'", '"'],
		"other", ["", "[TAB]", "[x", Chr(0x20AC) . "]", "::", Chr(0x202E), Chr(0x20AC), Chr(0x1F600)])
	for Kind, Characters in Classes
		for Character in Characters
			AssertEqual(Kind, KLW_CharClass(Character), "the class of <" . Character . ">")
}
Test("Keystats walker: every kind of character has its class, at the edges too (walker-character-classes)", _WKB_Run.Bind(_WKB_CharacterClasses))

_WKB_PopLast() {
	Emoji := Chr(0x1F600)
	for Sample in [["", ""], ["a" . Emoji, "a"], [Emoji . "a", Emoji], [Chr(0x10000), ""], [Chr(0x10FFFF), ""],
		["ab" . Chr(0xE000), "ab"], ["ab" . Chr(0xDBFF), "ab"], ["abé", "ab"]]
		AssertEqual(Sample[2], KLW_PopLast(Sample[1]), "one Backspace erases one visible character")
}
Test("Keystats walker: a Backspace erases one whole character of the word (walker-pop-last)", _WKB_Run.Bind(_WKB_PopLast))

_WKB_EventTokens() {
	AssertEqual("[TAB]", KLW_EventToken("[TAB]"), "a marker stays itself")
	AssertEqual("[PAGEUP]", KLW_EventToken("[PGUP]"), "an older spelling becomes its marker")
	AssertEqual("[[", KLW_EventToken("["), "a typed bracket is escaped")
	AssertEqual("[[tab", KLW_EventToken("[tab"), "text that only looks like a marker is escaped")
	AssertEqual("é", KLW_EventToken("é"))
}
Test("Keystats walker: a marker and a typed bracket never share a key (walker-event-token)", _WKB_Run.Bind(_WKB_EventTokens))

_WKB_KeyParts() {
	AssertEqual("a" . Chr(3) . "b", KLW_KeyPart("a" . Chr(3) . "b"), "an ordinary control character stays as typed")
	AssertEqual(Chr(2) . "1" . Chr(3), KLW_KeyPart(Chr(1) . Chr(3)), "only the three reserved characters are escaped")
	AssertEqual(Chr(2) . "2x", KLW_KeyPart(Chr(2) . "x"))
	AssertEqual("65", KLW_KeyPart(65), "a number is its digits")
	AssertEqual("", KLW_Key())
	AssertEqual("a", KLW_Key("a"), "one part has no separator")
	AssertEqual("a" . Chr(1) . "b" . Chr(1) . "7", KLW_Key("a", "b", 7))
}
Test("Keystats walker: a tuple key keeps its parts apart (walker-key-parts)", _WKB_Run.Bind(_WKB_KeyParts))





; ==============================
; ==============================
; ======= 3/ One counter =======
; ==============================
; ==============================

_WKB_PauseBuckets() {
	All := "{1000:4 10000:4 2000:4 20000:4 3000:4 30000:4 5000:4 60000:4}"
	for Sample in [[0, All], [1000, All], [1001, "{10000:4 2000:4 20000:4 3000:4 30000:4 5000:4 60000:4}"],
		[30000, "{30000:4 60000:4}"], [30001, "{60000:4}"], [60000, "{60000:4}"], [60001, "{}"]] {
		Target := Map()
		KLW_BucketAdd(Target, Sample[1], 4)
		AssertEqual(Sample[2], _WKB_Text(Target), "a pause of " . Sample[1] . " ms counts under each limit it fits")
	}
	Target := Map("60000", 1)
	KLW_BucketAdd(Target, 40000, 2)
	AssertEqual("{60000:3}", _WKB_Text(Target), "a bucket adds to what it holds")
}
Test("Keystats walker: a pause counts in every bucket it fits (walker-pause-buckets)", _WKB_Run.Bind(_WKB_PauseBuckets))

_WKB_BurstLabels() {
	Labels := ""
	for Count in [1, 2, 5, 6, 10, 11, 20, 21, 50, 51, 100, 101, 200, 201, 500, 501]
		Labels .= KLW_BurstLengthBucket(Count) . " "
	AssertEqual("1 5 5 10 10 20 20 50 50 100 100 200 200 500 500 500+ ", Labels)
	Saved := KLWConst.BURST_LENGTH_BUCKETS
	try {
		KLWConst.BURST_LENGTH_BUCKETS := [3, 7]
		AssertEqual("7+", KLW_BurstLengthBucket(8), "the last label follows the table")
	} finally KLWConst.BURST_LENGTH_BUCKETS := Saved
}
Test("Keystats walker: a burst length is filed under its limit (walker-burst-labels)", _WKB_Run.Bind(_WKB_BurstLabels))

_WKB_Contexts() {
	Fresh := "{bs_run_len:0 cur_word: hist:[] last_char: last_finger: last_was_bs:0 p1: p2: p3: p4: p5: p6:"
		. " prev_sc: prev_word: recent_typing:[] same_finger_run:0 same_hand_run:0 word_err:0}"
	AssertEqual(Fresh, _WKB_Text(KLW_GetAppCtx("a.exe")), "a new context has no word, no history and no burst")
	KLW_GetAppCtx("a.exe")["p1"] := "x"
	KLW_GetAppCtx("a.exe")["recent_typing"].Push(1)
	AssertEqual(Fresh, _WKB_Text(KLW_GetAppCtx("b.exe")), "two apps share nothing")
	AssertEqual("x", KLW_GetAppCtx("a.exe")["p1"], "an app keeps its context")
	KLW_GetAppCtx("a" . Chr(1))
	AssertEqual(3, KLW.ctx.Count)
	AssertEqual("{bs_run_len:0 last_char: last_finger: last_was_bs:0 recent_typing:[] same_finger_run:0 same_hand_run:0}",
		_WKB_Text(KLW_NewActivity()), "a replayed day starts from the same defaults")
}
Test("Keystats walker: each app has its own context, new ones empty (walker-contexts)", _WKB_Run.Bind(_WKB_Contexts))

_WKB_AppDayCounter() {
	KLW_BumpAppDay(_WKB_DAY, _WKB_APP, "chars", 2)
	KLW_BumpAppDay(_WKB_DAY, _WKB_APP, "chars", 3)
	KLW_BumpAppDay(_WKB_DAY, _WKB_APP, "pauses", 1)
	KLW_BumpAppDay(_WKB_DAY, "other.exe", "chars", 7)
	KLW_BumpAppDay("2026-03-05", _WKB_APP, "chars", 9)
	AssertEqual("{app:editor.exe chars:5 date:2026-03-04 pauses:1}`n{app:other.exe chars:7 date:2026-03-04}`n"
		. "{app:editor.exe chars:9 date:2026-03-05}", _WKB_Rows(KLW.batch["app_day"]), "a counter belongs to one app and one day")
}
Test("Keystats walker: a day counter belongs to one app and one day (walker-app-day-counter)", _WKB_Run.Bind(_WKB_AppDayCounter))





; =========================
; =========================
; ======= 4/ N-gram =======
; =========================
; =========================

_WKB_NgramCounts() {
	Push(Token, Delay, Failed, Source) {
		KLW_PushNgram("ngram_chars", _WKB_DAY, _WKB_APP, Token, Delay, Failed, Source)
	}
	Push("a", 0, false, "none")
	Push("a", 1, false, "none")
	Push("a", 30, false, "")
	Push("b", 40, false, "hotstring")
	Push("b", 40, false, "hotstring")
	Push("b", 40, false, "llm")
	Push("b", 40, false, "macro")
	Push("c", 50, true, "none")
	Push("c", 50, true, "")
	Push("c", 50, true, "hotstring")
	Push("c", 50, true, "hotstring")
	AssertEqual("a 3/31/2/0, b 4/0/0/0 {hotstring:2 llm:1 macro:1}, c 0/0/0/4 {hotstring:2}", _WKB_Grams("chars"),
		"typed time, sources and errors are counted apart")
	KLW_PushNgram("ngram_chars", "2026-03-05", _WKB_APP, "a", 5, false, "none")
	KLW_PushNgram("ngram_chars", _WKB_DAY, "z.exe", "a", 6, false, "none")
	KLW_PushNgram("ngram_words", _WKB_DAY, _WKB_APP, "a", 7, false, "none")
	AssertEqual("{app:z.exe c:1 cd:1 date:2026-03-04 e:0 esrc:{} td:6 token:a}`n"
		. "{app:editor.exe c:1 cd:1 date:2026-03-05 e:0 esrc:{} td:5 token:a}",
		SubStr(_WKB_Rows(KLW.batch["ngram"]["ngram_chars"]), InStr(_WKB_Rows(KLW.batch["ngram"]["ngram_chars"]), "{app:z.exe")),
		"another day or app has a row of its own")
	AssertEqual("a 1/7/1/0", _WKB_Grams("words"), "each family has its own table")
}
Test("Keystats walker: an n-gram counts its uses, its time, its errors and their source (walker-ngram-counts)", _WKB_Run.Bind(_WKB_NgramCounts))





; ===================================
; ===================================
; ======= 5/ Bursts, sessions =======
; ===================================
; ===================================

_WKB_Burst(Count, Sum, Squares) {
	KLW_FinalizeBurst(_WKB_DAY, _WKB_APP, Map("char_count", Count, "sum_delays", Sum, "sum_delays_sq", Squares))
}

_WKB_BurstRows() {
	KLW_FinalizeBurst(_WKB_DAY, _WKB_APP, "")
	_WKB_Burst(0, 10, 10)
	AssertEqual("", _WKB_Rows(KLW.batch["bursts"]), "no burst, no row")
	_WKB_Burst(1, 0, 0)
	AssertEqual("{app:editor.exe count_total:1 date:2026-03-04 inter_count:0 inter_sum:0 inter_sumsq:0"
		. " length_buckets:{1:1} max_chars:1 max_cpm:0.0}", _WKB_Rows(KLW.batch["bursts"]))
	_WKB_Burst(9, 90, 5)
	AssertEqual("0.0", _WKB_Pick("bursts", "max_cpm"), "nine characters are too few for a speed")
	_WKB_Burst(10, 0, 0)
	AssertEqual("0.0", _WKB_Pick("bursts", "max_cpm"), "a burst without time has no speed")
	_WKB_Burst(10, 1000, 7)
	AssertEqual("600.0", _WKB_Pick("bursts", "max_cpm"), "ten characters in one second")
	_WKB_Burst(20, 60000, 11)
	AssertEqual("5 20 600.0 45 61090 23 {1:1 10:3 20:1}", _WKB_Pick("bursts", "count_total", "max_chars", "max_cpm",
		"inter_count", "inter_sum", "inter_sumsq", "length_buckets"), "a slower burst keeps the record and adds the rest")
	_WKB_Burst(12, 1, 0)
	AssertEqual("20 720000.0", _WKB_Pick("bursts", "max_chars", "max_cpm"), "a shorter, faster burst takes the speed only")
	KLW_FinalizeBurst(_WKB_DAY, "z.exe", Map("char_count", 2, "sum_delays", 3, "sum_delays_sq", 9))
	AssertEqual("editor.exe 6|z.exe 1", _WKB_Pick("bursts", "app", "count_total"))
}
Test("Keystats walker: a finished burst counts once, with its records (walker-burst-rows)", _WKB_Run.Bind(_WKB_BurstRows))

_WKB_Cascades() {
	KLW_FinalizeCascade(_WKB_DAY, _WKB_APP, 2)
	AssertEqual("", _WKB_Rows(KLW.batch["errors"]), "two corrections are no cascade")
	for Count in [3, 5, 4]
		KLW_FinalizeCascade(_WKB_DAY, _WKB_APP, Count)
	AssertEqual("{app:editor.exe bs_total:0 cascade_count:3 cascade_max_len:5 date:2026-03-04 recovery_count:0 recovery_sum_ms:0}",
		_WKB_Rows(KLW.batch["errors"]))
	KLW_GetErrorRow(_WKB_DAY, _WKB_APP)["bs_total"] += 1
	AssertEqual(1, KLW_GetErrorRow(_WKB_DAY, _WKB_APP)["bs_total"], "an app day has one correction row")
	KLW_GetErrorRow(_WKB_DAY, "z.exe")
	AssertEqual(2, KLW.batch["errors"].Count)
}
Test("Keystats walker: three corrections in a row are a cascade (walker-cascades)", _WKB_Run.Bind(_WKB_Cascades))

_WKB_Session(Count, Duration, App := "editor.exe") {
	KLW_FinalizeSession(_WKB_DAY, App, Map("char_count", Count, "total_ms", Duration))
}

_WKB_SessionRows() {
	KLW_FinalizeSession(_WKB_DAY, _WKB_APP, "")
	_WKB_Session(0, 50)
	AssertEqual("", _WKB_Rows(KLW.batch["sessions"]), "no session, no row")
	_WKB_Session(1, 700)
	_WKB_Session(9, 300)
	_WKB_Session(4, 900)
	_WKB_Session(2, 5, "z.exe")
	AssertEqual("{app:editor.exe count_total:3 date:2026-03-04 durations:[700 300 900] longest_chars:9 longest_ms:900 total_active_ms:1900}`n"
		. "{app:z.exe count_total:1 date:2026-03-04 durations:[5] longest_chars:2 longest_ms:5 total_active_ms:5}",
		_WKB_Rows(KLW.batch["sessions"]))
	loop 98
		_WKB_Session(1, 1000 + A_Index)
	Row := KLW.batch["sessions"][KLW_Key(_WKB_DAY, _WKB_APP)]
	AssertEqual("101 100 1097", Row["count_total"] . " " . Row["durations"].Length . " " . Row["durations"][100],
		"a hundred durations are kept, every session is counted")
}
Test("Keystats walker: a finished session counts once, with its records (walker-session-rows)", _WKB_Run.Bind(_WKB_SessionRows))

_WKB_GetOrCreate() {
	Table := Map(), Row := Map("n", 1)
	AssertTrue(KLW_GC(Table, "k", Row) == Row && Table["k"] == Row, "a missing row is the given one")
	AssertTrue(KLW_GC(Table, "k", Map()) == Row, "an existing row stays")
}
Test("Keystats walker: a missing row is created once (walker-get-or-create)", _WKB_Run.Bind(_WKB_GetOrCreate))

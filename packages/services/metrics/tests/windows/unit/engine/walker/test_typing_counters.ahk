; tests/unit/metrics/engine/walker/test_typing_counters.ahk

; ==============================================================================
; MODULE: Typing Walker Counter Tests
; DESCRIPTION:
; What one typing entry adds to the day, hour and five-minute rows, the pause
; buckets, the bursts, the sessions, the corrections, the finger streaks and the
; keyboard heatmaps, on both sides of every threshold.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk





; ==================================
; ==================================
; ======= 1/ One whole entry =======
; ==================================
; ==================================

_WTC_WholeEntry() {
	_WKB_Type([["H", 100], ["i", 120], [" ", 80], ["5", 60], ["!", 2500], ["[TAB]", 40], ["é", 30]],
		Map("layout", "fr", "title", "Doc", "app_category", "dev"))
	Row := "app:editor.exe "
	AssertEqual("{" . Row . "category:dev chars:7 date:2026-03-04 pauses:1 think_time_ms:2500 time_ms:430}",
		_WKB_Rows(KLW.batch["app_day"]))
	AssertEqual("{" . Row . "c:7 date:2026-03-04 e:0 e_buckets:{} em:0 es:0 hour:09}", _WKB_Rows(KLW.batch["hourly"]))
	AssertEqual("{" . Row . "c:7 date:2026-03-04 e:0 e_buckets:{} es:0 slot:09:35}", _WKB_Rows(KLW.batch["hourly_min5"]))
	AssertEqual("{" . Row . "date:2026-03-04 digit:1 first_typed_min:09:35 last_typed_min:09:35 letter:3 other:1 punct:1 space:1}",
		_WKB_Rows(KLW.batch["chars_class"]))
	AssertEqual("{" . Row . "bs_total:0 cascade_count:0 cascade_max_len:0 date:2026-03-04 recovery_count:0 recovery_sum_ms:0}",
		_WKB_Rows(KLW.batch["errors"]))
	AssertEqual("{" . Row . "auto_repeat_count:0 date:2026-03-04 same_finger_streak_max:0 same_hand_streak_max:0}",
		_WKB_Rows(KLW.batch["ergo"]))
	AssertEqual("{" . Row . "count:1 date:2026-03-04 layout:fr}", _WKB_Rows(KLW.batch["layouts"]))
	AssertEqual("{" . Row . "c:1 date:2026-03-04 ms:0 title:Doc}", _WKB_Rows(KLW.batch["titles"]))
	AssertEqual("{" . Row . "bucket_ms:1000 credited:6 date:2026-03-04 hs_in_c:0 hs_in_t:0 llm_in_c:0 llm_in_t:0 time_sum:430}",
		_WKB_Text(KLW.batch["app_buckets"][KLW_Key(_WKB_DAY, _WKB_APP, 1000)]))
	AssertEqual("1000 6 430|10000 7 2930|2000 6 430|20000 7 2930|3000 7 2930|30000 7 2930|5000 7 2930|60000 7 2930",
		_WKB_Pick("app_buckets", "bucket_ms", "credited", "time_sum"))
	for Table in ["app_time", "switches_to", "system_day", "kc_hold", "kc_ngram", "sc_kb_ngram", "sessions"]
		AssertEqual(0, KLW.batch[Table].Count, "typing alone writes no " . Table)
}
Test("Keystats walker: one entry fills its day, hour, slot, class and pause rows (walker-whole-entry)", _WKB_Run.Bind(_WTC_WholeEntry))

_WTC_RowsAccumulate() {
	Extra := Map("layout", "fr", "title", "Doc")
	_WKB_Type(_WKB_Keys("ab"), Extra)
	_WKB_Type(_WKB_Keys("c"), Extra)
	_WKB_Type(_WKB_Keys("d"), Map("timestamp", _WKB_DAY . " 09:41:00", "layout", "us", "title", "Mail"))
	_WKB_Type(_WKB_Keys("e"), Map("timestamp", _WKB_DAY . " 10:00:00"))
	_WKB_Type(_WKB_Keys("f"), Map("app", "z.exe"))
	_WKB_Type(_WKB_Keys("g"), Map("timestamp", "2026-03-05 09:37:00"))
	AssertEqual("2026-03-04 editor.exe 09 4|2026-03-04 editor.exe 10 1|2026-03-04 z.exe 09 1|2026-03-05 editor.exe 09 1",
		_WKB_Pick("hourly", "date", "app", "hour", "c"))
	AssertEqual("editor.exe 09:35 3|editor.exe 09:40 1|editor.exe 10:00 1|z.exe 09:35 1|editor.exe 09:35 1",
		_WKB_Pick("hourly_min5", "app", "slot", "c"))
	AssertEqual("editor.exe 5 09:35 10:00|z.exe 1 09:35 09:35|editor.exe 1 09:35 09:35",
		_WKB_Pick("chars_class", "app", "letter", "first_typed_min", "last_typed_min"), "the first minute stays, the last one moves")
	AssertEqual("fr 2|us 1", _WKB_Pick("layouts", "layout", "count"), "an entry without a layout adds none")
	AssertEqual("Doc 2 0|Mail 1 0", _WKB_Pick("titles", "title", "c", "ms"))
	AssertEqual("5|1|1", _WKB_Pick("app_day", "chars"))
	AssertEqual(3, KLW.batch["errors"].Count)
	AssertEqual(3, KLW.batch["ergo"].Count)
}
Test("Keystats walker: later entries add to their own hour, slot, app and day (walker-rows-accumulate)", _WKB_Run.Bind(_WTC_RowsAccumulate))

_WTC_Categories() {
	_WKB_Type([], Map("app_category", "dev"))
	AssertEqual("{app:editor.exe category:dev date:2026-03-04}", _WKB_Rows(KLW.batch["app_day"]))
	_WKB_Type(_WKB_Keys("a"))
	AssertEqual("dev 1", _WKB_Pick("app_day", "category", "chars"), "an entry without a category keeps the known one")
	_WKB_Type(_WKB_Keys("b"), Map("app_category", "web"))
	AssertEqual("web 2", _WKB_Pick("app_day", "category", "chars"), "a category never resets the day's counters")
	_WKB_Type(_WKB_Keys("c"), Map("app", "z.exe"))
	AssertFalse(KLW.batch["app_day"][KLW_Key(_WKB_DAY, "z.exe")].Has("category"), "an app of unknown category gets none")
}
Test("Keystats walker: the category joins the day row without touching it (walker-categories)", _WKB_Run.Bind(_WTC_Categories))

_WTC_UnusableEntries() {
	Empty := _WKB_Text(KLW.batch)
	KLW_WalkTypingEntry("text")
	KLW_WalkTypingEntry(Map("app", _WKB_APP, "timestamp", _WKB_DAY . " 09:37:00"))
	KLW_WalkTypingEntry(Map("app", _WKB_APP, "timestamp", _WKB_DAY . " 09:37:00", "layout", "fr", "events", "abc"))
	AssertEqual(Empty . " 0", _WKB_Text(KLW.batch) . " " . KLW.ctx.Count, "an entry without events leaves no trace")
	_WKB_Type(["a", ["b"], [], ["c", 100, "meta"], ["d", 100]])
	AssertEqual("c 1/100/1/0, d 1/100/1/0", _WKB_Grams("chars"), "a malformed event is skipped, its neighbors count")
	KLW_WalkTypingEntry(Map("timestamp", _WKB_DAY . " 09:37:00", "events", _WKB_Keys("x")))
	AssertEqual("Unknown 1|editor.exe 2", _WKB_Pick("app_day", "app", "chars"), "an entry without an app is counted as Unknown")
}
Test("Keystats walker: an unusable entry or event leaves no trace (walker-unusable-entries)", _WKB_Run.Bind(_WTC_UnusableEntries))





; =================================
; =================================
; ======= 2/ Pauses, bursts =======
; =================================
; =================================

_WTC_ThinkPause() {
	_WKB_Type([["a", 2000]])
	AssertFalse(KLW.batch["app_day"][KLW_Key(_WKB_DAY, _WKB_APP)].Has("pauses"), "two seconds are still typing")
	_WKB_Type([["b", 2001]])
	_WKB_Type([["c", 2002]])
	AssertEqual("3 2000 4003 2", _WKB_Pick("app_day", "chars", "time_ms", "think_time_ms", "pauses"))
}
Test("Keystats walker: only a longer wait than the limit is a pause (walker-think-pause)", _WKB_Run.Bind(_WTC_ThinkPause))

_WTC_Bursts() {
	Activity := KLW_GetAppCtx(_WKB_APP)
	_WKB_Type([["a", 9000], ["b", 1000], ["c", 30], ["d", 20]])
	AssertEqual("{char_count:4 sum_delays:1050 sum_delays_sq:1001300}", _WKB_Text(Activity["current_burst"]),
		"the wait before a burst is not in it")
	AssertEqual("", _WKB_Rows(KLW.batch["bursts"]), "an open burst is not counted yet")
	_WKB_Type([["e", 1001], ["f", 5]])
	AssertEqual("{char_count:2 sum_delays:5 sum_delays_sq:25}", _WKB_Text(Activity["current_burst"]))
	AssertEqual("1 4 3 1050 1001300 {5:1}", _WKB_Pick("bursts", "count_total", "max_chars", "inter_count", "inter_sum",
		"inter_sumsq", "length_buckets"), "a longer gap closes the burst once")
}
Test("Keystats walker: a gap closes the burst and opens the next (walker-burst-gap)", _WKB_Run.Bind(_WTC_Bursts))

_WTC_Sessions() {
	Activity := KLW_GetAppCtx(_WKB_APP)
	_WKB_Type([["a", 400000], ["b", 300000], ["c", 10]])
	AssertEqual("{char_count:3 total_ms:300010}", _WKB_Text(Activity["current_session"]))
	AssertEqual("", _WKB_Rows(KLW.batch["sessions"]), "an open session is not counted yet")
	_WKB_Type([["d", 300001], ["e", 7]])
	AssertEqual("{char_count:2 total_ms:7}", _WKB_Text(Activity["current_session"]))
	AssertEqual("1 300010 3 300010 [300010]", _WKB_Pick("sessions", "count_total", "longest_ms", "longest_chars",
		"total_active_ms", "durations"))
}
Test("Keystats walker: a long absence closes the session and opens the next (walker-session-gap)", _WKB_Run.Bind(_WTC_Sessions))

_WTC_RecentTyping() {
	Events := [["a", 1]]
	loop 49
		Events.Push(["b", 2])
	_WKB_Type(Events)
	Recent := KLW_GetAppCtx(_WKB_APP)["recent_typing"]
	AssertEqual("50 1", Recent.Length . " " . Recent[1]["delay"])
	_WKB_Type([["c", 3]])
	AssertEqual("50 2 3", Recent.Length . " " . Recent[1]["delay"] . " " . Recent[50]["delay"], "the oldest delay leaves first")
}
Test("Keystats walker: the last fifty delays are kept for a trigger (walker-recent-typing)", _WKB_Run.Bind(_WTC_RecentTyping))





; ==============================
; ==============================
; ======= 3/ Corrections =======
; ==============================
; ==============================

_WTC_ManualBackspace() {
	_WKB_Type([["a", 100, Map("sk", 0x21)], ["b", 110, Map("sk", 0x21)], ["[BS]", 1500], ["[BS]", 2001]])
	AssertEqual("4 1710 2001 1", _WKB_Pick("app_day", "chars", "time_ms", "think_time_ms", "pauses"), "a Backspace is a key press too")
	AssertEqual("2 2 2 0 {10000:2 2000:1 20000:2 3000:2 30000:2 5000:2 60000:2}",
		_WKB_Pick("hourly", "c", "e", "em", "es", "e_buckets"))
	AssertEqual("2 2 0 {10000:2 2000:1 20000:2 3000:2 30000:2 5000:2 60000:2}",
		_WKB_Pick("hourly_min5", "c", "e", "es", "e_buckets"))
	AssertEqual("2 0 0", _WKB_Pick("errors", "bs_total", "cascade_count", "recovery_count"))
	AssertEqual(2, KLW.batch["app_buckets"][KLW_Key(_WKB_DAY, _WKB_APP, 60000)]["credited"], "a Backspace is no typed character")
	Context := KLW_GetAppCtx(_WKB_APP)
	AssertEqual("2 1  0 0  0", Context["bs_run_len"] . " " . Context["last_was_bs"] . " " . Context["last_finger"] . " "
		. Context["same_finger_run"] . " " . Context["same_hand_run"] . " " . Context["last_char"] . " "
		. Context["recent_typing"].Length, "a correction ends the finger runs and takes back the delays")
}
Test("Keystats walker: a typed Backspace is one key press and one error (walker-manual-backspace)", _WKB_Run.Bind(_WTC_ManualBackspace))

_WTC_Recovery() {
	_WKB_Type([["a", 100], ["[BS]", 90], ["[BS]", 90], ["b", 5000], ["c", 40]])
	AssertEqual("2 0 0 5000 1", _WKB_Pick("errors", "bs_total", "cascade_count", "cascade_max_len", "recovery_sum_ms", "recovery_count"),
		"the first character after a correction is its recovery, once")
	_WKB_Type([["[BS]", 90], ["[BS]", 90], ["[BS]", 90], ["d", 5001]])
	AssertEqual("5 1 3 5000 1", _WKB_Pick("errors", "bs_total", "cascade_count", "cascade_max_len", "recovery_sum_ms", "recovery_count"),
		"after a longer absence it is no recovery, the cascade still counts")
	Context := KLW_GetAppCtx(_WKB_APP)
	AssertEqual("0 0", Context["bs_run_len"] . " " . Context["last_was_bs"])
}
Test("Keystats walker: the first character after a correction is its recovery (walker-recovery)", _WKB_Run.Bind(_WTC_Recovery))

_WTC_UnpublishedFragment() {
	_WKB_Type([["a", 100], ["b", 110]])
	Context := KLW_GetAppCtx(_WKB_APP)
	_WKB_Type([["[BS]", 90, Map("erase", 0)]])
	AssertEqual("ab 0 2 2", Context["cur_word"] . " " . Context["word_err"] . " " . Context["hist"].Length . " " . Context["recent_typing"].Length,
		"a Backspace that erased nothing recorded keeps the word")
	AssertEqual("3 1", _WKB_Pick("app_day", "chars") . " " . _WKB_Pick("errors", "bs_total"), "its key press still counts")
	AssertEqual("[BS] 1/90/1/0, a 1/100/1/0, b 1/110/1/0", _WKB_Grams("chars"), "nothing is flagged as erased")
	for Erase in [1, "0"] {
		_WKB_Type([["[BS]", 90, Map("erase", Erase)]])
		AssertEqual(1, Context["word_err"], "any other value erases as usual")
		AssertEqual(2 - A_Index, StrLen(Context["cur_word"]))
	}
}
Test("Keystats walker: a Backspace on an unrecorded fragment keeps the word (walker-unpublished-fragment)", _WKB_Run.Bind(_WTC_UnpublishedFragment))





; ============================
; ============================
; ======= 4/ Generated =======
; ============================
; ============================

; Events a hotstring or a prediction wrote.
_WTC_Generated(Source, Characters*) {
	Events := []
	for Character in Characters
		Events.Push([Character, 20, Map("s", 1, "st", Source, "kc", 0x41, "sk", 30)])
	return Events
}

_WTC_GeneratedText() {
	for Source, Prefix in Map("hotstring", "hs", "llm", "llm") {
		App := Source . ".exe"
		_WKB_Type([["a", 1000], ["b", 1001]], Map("app", App))
		_WKB_Type(_WTC_Generated(Source, "[BS]", "[BS]", "[BS]", "x", "y"), Map("app", App))
		Row := KLW.batch["app_day"][KLW_Key(_WKB_DAY, App)]
		AssertEqual("{app:" . App . " chars:2 date:2026-03-04 " . Prefix . "_chars:2 " . Prefix . "_input_chars:3 "
			. Prefix . "_triggers:1 time_ms:2001}", _WKB_Text(Row), "one trigger, its output and the characters it replaced")
		Hour := KLW.batch["hourly"][KLW_Key(_WKB_DAY, App, "09")]
		AssertEqual("2 0 0 3 {}", Hour["c"] . " " . Hour["e"] . " " . Hour["em"] . " " . Hour["es"] . " " . _WKB_Text(Hour["e_buckets"]))
		AssertEqual("2 0 3", KLW.batch["hourly_min5"][KLW_Key(_WKB_DAY, App, "09:35")]["c"] . " "
			. KLW.batch["hourly_min5"][KLW_Key(_WKB_DAY, App, "09:35")]["e"] . " "
			. KLW.batch["hourly_min5"][KLW_Key(_WKB_DAY, App, "09:35")]["es"], "an erased trigger is not the user's mistake")
		Other := Prefix = "hs" ? "llm" : "hs"
		for Limit, Expected in Map(1000, "1000 1", 2000, "2001 2", 60000, "2001 2") {
			Bucket := KLW.batch["app_buckets"][KLW_Key(_WKB_DAY, App, Limit)]
			AssertEqual(Expected . " 0 0", Bucket[Prefix . "_in_t"] . " " . Bucket[Prefix . "_in_c"] . " "
				. Bucket[Other . "_in_t"] . " " . Bucket[Other . "_in_c"], "the time of an erased trigger is found back once")
		}
		AssertEqual(0, KLW.batch["errors"][KLW_Key(_WKB_DAY, App)]["bs_total"])
		AssertEqual(2, KLW.batch["chars_class"][KLW_Key(_WKB_DAY, App)]["letter"])
	}
	AssertEqual(0, KLW.batch["kc_ngram"].Count + KLW.batch["sc_kb_ngram"].Count, "generated text presses no key")
}
Test("Keystats walker: generated text is counted apart from typing (walker-generated-text)", _WKB_Run.Bind(_WTC_GeneratedText))

_WTC_GeneratedEdges() {
	_WKB_Type(_WTC_Generated("hotstring", "[BS]"))
	AssertEqual("1 1 0", _WKB_Pick("app_day", "hs_input_chars", "hs_triggers") . " " . KLW.batch["app_buckets"].Count,
		"a trigger typed before the log has no known time")
	_WKB_Type(_WKB_Keys("ab"), Map("app", "f.exe"))
	_WKB_Type([["[BS]", 20, Map("s", 1, "st", "llm", "erase", 0)], ["[BS]", 20, Map("s", 1, "st", "hotstring", "erase", 0)]], Map("app", "f.exe"))
	Row := KLW.batch["app_day"][KLW_Key(_WKB_DAY, "f.exe")]
	AssertEqual("{app:f.exe chars:2 date:2026-03-04 hs_triggers:1 llm_triggers:1 time_ms:200}", _WKB_Text(Row),
		"an erase that removed nothing replaces nothing")
	AssertEqual(2, KLW_GetAppCtx("f.exe")["recent_typing"].Length)
	AssertEqual(2, KLW.batch["hourly"][KLW_Key(_WKB_DAY, "f.exe", "09")]["es"])
	_WKB_Type(_WTC_Generated("macro", "[BS]", "x"), Map("app", "g.exe"))
	_WKB_Type([["y", 20, Map("s", true)]], Map("app", "g.exe"))
	AssertFalse(KLW.batch["app_day"].Has(KLW_Key(_WKB_DAY, "g.exe")), "text of another source belongs to no feature")
	AssertFalse(KLW.batch["chars_class"][KLW_Key(_WKB_DAY, "g.exe")].Has("first_typed_min"), "nor is it typing")
	AssertFalse(KLW_GetAppCtx("g.exe").Has("current_burst") || KLW_GetAppCtx("g.exe").Has("current_session"))
}
Test("Keystats walker: a generated edit without a source or an effect adds nothing (walker-generated-edges)", _WKB_Run.Bind(_WTC_GeneratedEdges))

_WTC_Triggers() {
	Triggers(App, Sources*) {
		Events := []
		for Source in Sources
			Events.Push(["x", 20, Source = "typed" ? Map("s", 0, "st", "hotstring") : Map("s", 1, "st", Source)])
		_WKB_Type(Events, Map("app", App))
		Row := KLW.batch["app_day"].Get(KLW_Key(_WKB_DAY, App), Map())
		return Row.Get("hs_triggers", 0) . " " . Row.Get("llm_triggers", 0) . " " . Row.Get("chars", 0)
	}
	AssertEqual("1 0 0", Triggers("a", "hotstring", "hotstring"), "one expansion is one trigger")
	AssertEqual("2 1 0", Triggers("b", "hotstring", "llm", "hotstring"))
	AssertEqual("2 0 1", Triggers("c", "hotstring", "typed", "hotstring"), "a typed key separates two expansions")
	AssertEqual("0 0 1", Triggers("d", "typed"), "a typed key is never a trigger")
	AssertEqual("0 2 0", Triggers("e", "llm", "macro", "llm"))
	Triggers("f", "llm")
	AssertEqual("0 2 0", Triggers("f", "llm"), "a new entry is a new expansion")
}
Test("Keystats walker: an expansion counts one trigger (walker-triggers)", _WKB_Run.Bind(_WTC_Triggers))





; ============================
; ============================
; ======= 5/ The hands =======
; ============================
; ============================

; Types one scan code per number; 0 is a key of no known finger, -1 a Backspace.
_WTC_Fingers(Codes*) {
	Events := []
	for Index, Code in Codes
		Events.Push([Code = -1 ? "[BS]" : Chr(96 + Index), 200, Code > 0 ? Map("sk", Code) : Map()])
	_WKB_Type(Events)
	Text := _WKB_Pick("ergo", "same_finger_streak_max", "same_hand_streak_max")
	KLW_ResetBatch()
	KLW.ctx := Map()
	return Text
}

_WTC_Streaks() {
	A := 0x1E, D := 0x20, F := 0x21, G := 0x22, R := 0x13, J := 0x24, K := 0x25, LShift := 0x2A
	AssertEqual("3 3", _WTC_Fingers(F, G, R), "three keys of one finger")
	AssertEqual("1 3", _WTC_Fingers(A, D, F), "three fingers of one hand")
	AssertEqual("1 1", _WTC_Fingers(F, J, D, K), "alternating hands")
	AssertEqual("2 3", _WTC_Fingers(F, G, D, J, K), "a shorter run keeps the record")
	AssertEqual("1 1", _WTC_Fingers(F, 0, F), "an unknown key ends both runs")
	AssertEqual("1 1", _WTC_Fingers(F, LShift, F), "so does a modifier")
	AssertEqual("1 1", _WTC_Fingers(F, -1, F), "and a Backspace")
	AssertEqual("0 0", _WTC_Fingers(0))
	; The bottom row is typed one finger over, and a digit or a sign has a finger.
	C := 0x2E, X := 0x2D, Digit5 := 0x06, Minus := 0x0C, P := 0x19
	AssertEqual("4 4", _WTC_Fingers(C, F, R, Digit5), "the third bottom key is the index's")
	AssertEqual("2 2", _WTC_Fingers(X, D), "the second one is the middle finger's")
	AssertEqual("2 2", _WTC_Fingers(P, Minus), "a sign key continues the little finger's run")
	; A layout that moves the letters keeps the fingers: only the key counts.
	_WKB_Type([["a", 200, Map("kc", 0x41, "sk", 0x10)], ["q", 200, Map("kc", 0x51, "sk", 0x1E)]])
	AssertEqual("2 2", _WKB_Pick("ergo", "same_finger_streak_max", "same_hand_streak_max"), "AZERTY letters, same keys")
	KLW_ResetBatch()
	KLW.ctx := Map()
	_WKB_Type([["f", 200, Map("kc", 0x46, "sk", F)], ["g", 200, Map("kc", 0x47, "sk", G)]])
	_WKB_Type([["r", 200, Map("sk", R)]])
	AssertEqual("3 3", _WKB_Pick("ergo", "same_finger_streak_max", "same_hand_streak_max"), "a run crosses two entries")
	_WKB_Type([["x", 200, Map("sk", "KeyX")]])
	Context := KLW_GetAppCtx(_WKB_APP)
	AssertEqual(" 0 0", Context["last_finger"] . " " . Context["same_finger_run"] . " " . Context["same_hand_run"])
}
Test("Keystats walker: same-finger and same-hand runs keep their record (walker-streaks)", _WKB_Run.Bind(_WTC_Streaks))

_WTC_AutoRepeat() {
	_WKB_Type([["a", 10], ["a", 50], ["a", 1]])
	AssertEqual("2", _WKB_Pick("ergo", "auto_repeat_count"), "a held key repeats faster than fingers do")
	_WKB_Type([["a", 51], ["a", 0], ["b", 20], ["a", 20], ["[BS]", 20], ["a", 20]])
	AssertEqual("2", _WKB_Pick("ergo", "auto_repeat_count"), "a slower, a different or a corrected key is no repeat")
	AssertEqual("a", KLW_GetAppCtx(_WKB_APP)["last_char"])
}
Test("Keystats walker: a held key is recognized by its speed (walker-auto-repeat)", _WKB_Run.Bind(_WTC_AutoRepeat))

_WTC_Heatmaps() {
	_WKB_Type([["a", 100, Map("kc", 65, "sk", 30)], ["a", 100, Map("kc", "65", "sk", "30")], ["b", 100, Map("kc", "x", "sk", "y")],
		["[BS]", 100, Map("kc", 8)], ["", 100, Map("sc", "Ctrl+C", "kc", 67)], ["c", 100]])
	AssertEqual("{app:editor.exe count:2 date:2026-03-04 keycode:65}`n{app:editor.exe count:1 date:2026-03-04 keycode:67}`n"
		. "{app:editor.exe count:1 date:2026-03-04 keycode:8}", _WKB_Rows(KLW.batch["kc_ngram"]))
	AssertEqual("{app:editor.exe count:2 date:2026-03-04 scancode:30}", _WKB_Rows(KLW.batch["sc_kb_ngram"]))
}
Test("Keystats walker: each physical press counts once on both heatmaps (walker-heatmaps)", _WKB_Run.Bind(_WTC_Heatmaps))

_WTC_PrivateActivity() {
	Day := KLW_NewActivity()
	KLW_WalkTypingEntry(Map("app", _WKB_APP, "timestamp", _WKB_DAY . " 09:37:00", "events", [["a", 100], ["b", 30]]), Day)
	Context := KLW_GetAppCtx(_WKB_APP)
	AssertEqual("2 b 0  0", Day["recent_typing"].Length . " " . Day["last_char"] . " " . Context["recent_typing"].Length . " "
		. Context["last_char"] . " " . Context.Has("current_burst"), "a replayed day keeps its own activity")
	AssertEqual("b a ab", Context["p1"] . " " . Context["p2"] . " " . Context["cur_word"], "and continues the shared text")
}
Test("Keystats walker: a replayed day keeps its activity apart from the text (walker-private-activity)", _WKB_Run.Bind(_WTC_PrivateActivity))

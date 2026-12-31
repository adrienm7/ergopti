; tests/fixtures/metrics/journal/keystats_rows_body.ahk

; ==============================================================================
; MODULE: Journal Admission Cases
; DESCRIPTION:
; What the journal owner admits, refuses or keeps for later: the pause, the privacy
; filters, a revoked owner, and the typing rows built from the open buffer.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk

; One event of an application.
Event(Type := "shortcut", App := "editor.exe", Title := "") {
	Entry := Map("type", Type, "app", App)
	if Title != ""
		Entry["title"] := Title
	return Entry
}

; What an append answered: accepted, retryable, and what it left behind.
Append(Entry, Guard := unset, Commit := unset, Refuse := unset) {
	Rejected := "stale"
	Accepted := KL_AppendLog(Entry, &Rejected, Guard?, Commit?, , Refuse?)
	return (Accepted ? "in" : "out") . (Rejected ? " later" : "") . " " . Keystats._pending_entries.Length . " "
		. Keystats.health_events_session . " " . Keystats.health_privacy_hits
}





; ============================
; ============================
; ======= 1/ Admission =======
; ============================
; ============================

Case_Admitted() {
	Entry := Event()
	Same("in 1 1 0", Append(Entry))
	Same(100, Entry["_event_id"])
	Same(101, Keystats.next_event_id)
	Same(1, RegExMatch(Entry["timestamp"], "^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d{3}$"), "an undated event is dated now")
	Same(true, Keystats._pending_entries[1] == Entry)
	Dated := Event(), Dated["timestamp"] := "2026-01-02 03:04:05.006", Dated["_event_id"] := 7
	Same("in 2 2 0", Append(Dated))
	Same("2026-01-02 03:04:05.006 7 101", Dated["timestamp"] . " " . Dated["_event_id"] . " " . Keystats.next_event_id)
	for Entry in [0, "text", [], Map("app", "editor.exe")]
		Same("out 2 2 0", Append(Entry), "no event " . A_Index)
	Keystats.initialized := false
	Same("out 2 2 0", Append(Event()), "a closed journal")
}

Case_Pause() {
	Suspend(true)
	try {
		Same("out later 0 0 0", Append(Event()))
		Same("in 1 1 0", Append(Event("system_event")), "the pause itself is recorded")
		Keystats._shutting_down := true
		Same("in 2 2 0", Append(Event()), "a drain while paused keeps the last rows")
	} finally Suspend(false)
}

Case_FilteredWindow() {
	Refused := []
	Refuse := () => Refused.Push(A_IsCritical)
	MetricsFilters.disabled_apps := Map("bank.exe", true)
	Focus("bank.exe")
	Same("out 0 0 1", Append(Event(), , , Refuse))
	Same(1, Refused.Length)
	Same(true, Refused[1] > 0, "the refusal is one step with its count")
	Same(0, A_IsCritical)
	Same("out 0 0 2", Append(Event()))
	Same(0, Logged("refused by the current privacy predicate"))
	Keystats._shutting_down := true
	Same("out 0 0 3", Append(Event()))
	Same(1, Logged("warn Keystats Shutdown event 'shortcut' refused by the current privacy predicate."))
	for Type in ["app_switch", "window_switch", "roi_snapshot"]
		Same("in " . A_Index . " " . A_Index . " 3", Append(Event(Type)), "a closing " . Type . " was measured before")
	Keystats._shutting_down := false
	Same("out 3 3 4", Append(Event("roi_snapshot")), "only a drain exempts it")
}

; An event names the window it was measured in, which may be older than the focus.
Case_FilteredPayload() {
	MetricsFilters.disabled_apps := Map("bank.exe", true)
	MetricsFilters.private_browsing := true
	Refused := []
	Refuse := () => Refused.Push(A_IsCritical)
	Private := "News - Incognito"
	Same(true, MF_ShouldFilterFor("", Private), "the title is a private one")
	Bank := Map("type", "app_switch", "prev_app", "bank.exe", "next_app", "editor.exe")
	Rows := [Event(, "bank.exe"), Event(, "browser.exe", Private), Bank, Event("window_switch", "bank.exe"),
		Map("type", "window_switch", "app", "browser.exe", "prev_title", Private),
		Map("type", "window_switch", "prev_title", Private), Map("type", "shortcut", "title", Private)]
	for Row in Rows {
		Same("out 0 0 " . A_Index, Append(Row, , , Refuse), "row " . A_Index)
		Same(A_Index, Refused.Length)
		Same(true, Refused[A_Index] > 0)
		Same(false, Row.Has("_event_id"), "a refused row takes no identity")
	}
	Same(0, A_IsCritical)
	Admitted := [Map("type", "app_switch", "prev_app", "editor.exe", "next_app", "bank.exe"), Map("type", "app_switch", "title", Private),
		Map("type", "window_switch", "app", "browser.exe", "title", Private, "next_title", Private), Map("type", "shortcut"),
		Map("type", "shortcut", "prev_app", "bank.exe", "prev_title", Private)]
	for Row in Admitted
		Same("in " . A_Index . " " . A_Index . " 7", Append(Row), "admitted " . A_Index)
	; The rows that close an interval when the driver stops skip the focus, not this rule:
	; the reload of 2026-12-12 had refused them all
	Keystats._shutting_down := true
	for Row in [Bank, Event("window_switch", "bank.exe"), Event("roi_snapshot", "bank.exe")]
		Same("out 5 5 " . (7 + A_Index), Append(Row), "a closing row of a filtered window " . A_Index)
}

Case_BrokenFilter() {
	Focus("editor.exe"), MetricsFocusCache.state := {valid: true}
	Same("out 0 0 1", Append(Event()), "an unreadable focus is private")
	Same(1, Logged("warn Keystats MF_ShouldFilter unavailable — defaulting to filtered."))
	Focus("editor.exe"), MetricsFilters.disabled_apps := Map()
	Entry := Event(), Entry["app"] := []
	Same("out 0 0 2", Append(Entry), "an unreadable owner is private")
	Same(1, Logged("warn Keystats MF_ShouldFilterFor unavailable — defaulting to filtered."))
}

Case_Owner() {
	Seen := []
	Commit := () => Seen.Push(Keystats._pending_entries.Length . (A_IsCritical ? " critical" : ""))
	Same("out later 0 0 0", Append(Event(), () => false, Commit))
	Same(0, Seen.Length)
	Same(100, Keystats.next_event_id)
	Critical(37)
	Same("in 1 1 0", Append(Event(), () => true, Commit))
	Same(37, A_IsCritical)
	Critical("Off")
	Same("1 critical", Seen[1])
	; The pause arrives while the row is prepared
	Row := Event()
	Row.DefineProp("Has", {Call: (This, Key) => (Key = "timestamp" ? Suspend(true) : 0, Map.Prototype.Has.Call(This, Key))})
	try Same("out later 1 1 0", Append(Row))
	finally Suspend(false)
}





; ==============================
; ==============================
; ======= 2/ Typing rows =======
; ==============================
; ==============================

; Types tokens into the open row: [token, delay, synthetic?].
Type_(Keys*) {
	for Key in Keys {
		Keystats.buffer_events.Push([Key[1], Key[2], Key.Length > 2 ? Map("s", Key[3]) : Map()])
		Keystats.buffer_text .= Key[1]
	}
}

Case_TypingRow() {
	Same(true, KL_FlushBuffer(), "nothing to write")
	Same(0, Keystats._pending_entries.Length)
	Same(0, Keystats.last_flush_time)
	Type_(["a", 700], ["b", 100], ["c", 9000], ["z", 50, 1], ["d", 200, 0])
	Keystats.row_opened_at := "2026-01-02 03:04:05.006", Keystats.last_time := 5, Keystats.rich_chunks := [1]
	Keystats.session_clicks := 2, Keystats.session_scrolls := 3, Keystats.mouse_distance := 44
	Keystats.session_url := "url", Keystats.session_field_role := "role", Keystats.session_layout := "layout"
	Keystats.row_activity_tick := 9
	Same(true, KL_FlushBuffer(, &Deferred, , &Dropped))
	Same("0 0", Deferred . " " . Dropped)
	Row := Keystats._pending_entries[1]
	Text := ""
	for Key, Value in Row
		Text .= Key . "=" . (IsObject(Value) ? Value.Length : Value) . "|"
	; 700 + 100 + 5000 (capped) + 200 ms for the four typed keys: 0.8 word in 0.1 minute
	Same("_event_id=100|app=editor.exe|app_category=category of editor.exe|events=5|field_role=role|in_meeting=0|is_fullscreen=0|"
		. "layout=layout|mouse_clicks=2|mouse_distance_px=44|mouse_scrolls=3|pause_before_ms=700|rich_text=|text=abczd|"
		. "timestamp=2026-01-02 03:04:05.006|title=Letter|type=typing|url=url|wpm=8.0|", Text)
	Left := Keystats.buffer_events.Length . Keystats.buffer_text . Keystats.rich_chunks.Length . Keystats.last_time
		. Keystats.session_clicks . Keystats.session_scrolls . Keystats.mouse_distance . Keystats.row_activity_tick
		. Keystats.row_opened_at
	Same("0000000", Left, "the row starts again empty")
	Same(true, Keystats.last_flush_time > 0)
	Same(false, Keystats._flush_in_progress)
}

Case_PointerRow() {
	for Name in ["session_clicks", "session_scrolls", "mouse_distance"] {
		Keystats.%Name% := 1
		Same(true, KL_FlushBuffer())
		Same(A_Index, Keystats._pending_entries.Length, Name . " alone makes a row")
		Row := Keystats._pending_entries[A_Index]
		Same("0.0 0", Row["wpm"] . " " . Row["pause_before_ms"])
		Same(true, StrLen(Row["timestamp"]) == 23, "dated when it is written")
	}
	; A row of generated text alone has no speed
	Type_(["x", 100, 1])
	Same(true, KL_FlushBuffer())
	Same("0.0", Keystats._pending_entries[4]["wpm"])
}

; The text and identities of the queued rows, then of those kept for later.
Rows() {
	Text := ""
	for Row in Keystats._pending_entries
		Text .= Row["text"] . Row["_event_id"] . " "
	Text .= "/"
	for Row in Keystats._retry_snapshots
		Text .= " " . Row.Text . Row.EventId
	return Text
}

; Closes the open row and keeps it for later, as a boundary key does.
Close_(Text, Delay := 100) {
	Type_([Text, Delay])
	Keystats._retry_snapshots.Push(_KL_DetachBufferSnapshot())
}

Case_Order() {
	Close_("a"), Close_("b"), Type_(["c", 100])
	Same(true, KL_FlushBuffer(, , true))
	Same("a100 b101 /", Rows(), "the closed rows go first, the open one stays")
	Same("c", Keystats.buffer_text)
	Same(true, KL_FlushBuffer(, , true))
	Same("a100 b101 /", Rows())
	Close_("d")
	Type_(["e", 100])
	Same(true, KL_FlushBuffer())
	Same("a100 b101 cd102 e103 /", Rows(), "a whole flush ends with the open row")
}

Case_FlushRefusals() {
	Keystats.initialized := false
	Type_(["a", 100])
	Same(false, KL_FlushBuffer(, &Deferred, , &Dropped))
	Keystats.initialized := true
	Same(false, KL_FlushBuffer(() => false, &Deferred, , &Dropped))
	Same("0 0 a", Deferred . " " . Dropped . " " . Keystats.buffer_text, "a revoked caller touches nothing")
	Keystats._flush_in_progress := true
	Same(false, KL_FlushBuffer(, &Deferred, , &Dropped))
	Same("1 0 a", Deferred . " " . Dropped . " " . Keystats.buffer_text, "another flush is under way")
	Keystats._flush_in_progress := false
	MetricsFilters.disabled_apps := Map("editor.exe", true)
	Same(false, KL_FlushBuffer(, &Deferred, , &Dropped))
	Same("0 1 ", Deferred . " " . Dropped . " " . Keystats.buffer_text, "a private row is gone, not kept")
	Same("/", Rows())
	Same(false, Keystats._flush_in_progress)
}

Case_KeptForLater() {
	Keystats.last_flush_time := 55
	Type_(["a", 100])
	Suspend(true)
	try {
		Same(false, KL_FlushBuffer(, , , &Dropped))
		Same("0 / a100", Dropped . " " . Rows())
		Same(55, Keystats.last_flush_time, "the row was not written: its time is not either")
		Type_(["b", 100])
		Same(false, KL_FlushBuffer(, , , &Dropped))
		Same("/ a100", Rows(), "a kept row goes before a newer one")
		Same("b", Keystats.buffer_text)
	} finally Suspend(false)
	Same(true, KL_FlushBuffer())
	Same("a100 b101 /", Rows())
	; An owner revoked between the two steps
	Asked := 0
	Guard := () => ++Asked == 1
	Type_(["c", 100])
	Same(false, KL_FlushBuffer(Guard, , , &Dropped))
	Same("2 0", Asked . " " . Dropped)
	Same("a100 b101 / c102", Rows())
	Asked := -1
	Same(false, KL_FlushBuffer(() => ++Asked < 2, , , &Dropped))
	Same("2 0 a100 b101 / c102", Asked . " " . Dropped . " " . Rows(), "revoked at the last moment")
}

Case_RestoreOrder() {
	Row(Id) => {EventId: Id, Text: "r", LastFlushTime: 3}
	Keystats._retry_snapshots := [Row(5), Row(9)]
	Keystats.last_flush_time := 70
	_KL_RestoreBufferSnapshot(Row(7), 71)
	Same("/ r5 r7 r9", Rows())
	Same(70, Keystats.last_flush_time, "a later flush owns the time")
	_KL_RestoreBufferSnapshot(Row(12), 70)
	Same("/ r5 r7 r9 r12", Rows())
	Same(3, Keystats.last_flush_time)
	_KL_RestoreBufferSnapshot(Row(1), 3, 2)
	Same("/ r1 r5 r7 r9 r12", Rows())
	Same(2, Keystats.last_flush_time)
	Critical(33)
	_KL_RestoreBufferSnapshot(Row(2), 0)
	Same(33, A_IsCritical)
	Critical("Off")
}

Case_EmptySnapshot() {
	Empty := {Events: [], Clicks: 0, Scrolls: 0, Distance: 0, Text: "", EventId: 1, App: "editor.exe"}
	Same(true, _KL_PublishBufferSnapshot(Empty, 0, , , &Dropped))
	Same("0 0", Dropped . " " . Keystats._pending_entries.Length)
}

Child_Main([Case_Admitted, Case_Pause, Case_FilteredWindow, Case_FilteredPayload, Case_BrokenFilter, Case_Owner, Case_TypingRow,
	Case_PointerRow, Case_Order, Case_FlushRefusals, Case_KeptForLater, Case_RestoreOrder, Case_EmptySnapshot])
ExitApp(0)

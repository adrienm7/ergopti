; metrics/engine/journal/row_format.ahk

; ==============================================================================
; MODULE: Ledger Row Format
; DESCRIPTION:
; The Windows mirror of _shared/metrics/engine/journal/row_format.lua: the one
; rule that cuts the typing ledger into events_typing rows. Its constants come
; from the shared catalog through windows/_generated/ledger_rows.ahk, and its
; test replays the corpus the macOS and Linux suites replay.
;
; FEATURES & RATIONALE:
; 1. The hook used to publish its buffer every 200 ms flush tick, so a day of
;    typing became one row per fifth of a second: about 400 bytes a keystroke
;    in data.sql. A row now closes only on a boundary marker, a full row, a
;    context change or a silence of LEDGER_ROW_IDLE_CUT_MS.
; 2. A row is dated by its first keystroke. It used to be stamped when it was
;    written, up to one idle cut after its last key, so a line typed just
;    before midnight landed on the next day.
; 3. The silence is the delay between two keystrokes, never the tick's own
;    timing, so a late tick cannot cut a row a punctual one would keep whole.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../_generated/ledger_rows.ahk





; ====================================
; ====================================
; ======= 1/ Segmentation rule =======
; ====================================
; ====================================

; Whether a recorded token closes the row it ends.
; @param Token {String} A recorded token.
; @return {Boolean}
KL_LedgerRowClosesAfter(Token) {
	return LedgerRowBoundaryMarkers().Has(Token)
}

; Whether a row holding Count keystrokes is full.
; @param Count {Integer} Keystrokes in the open row.
; @return {Boolean}
KL_LedgerRowIsFull(Count) {
	return Count >= LEDGER_ROW_MAX_EVENTS
}

; Whether a keystroke arriving after GapMs of silence, or on another local day
; than the open row's first one, opens a new row.
; @param OpenCount {Integer} Keystrokes already in the open row.
; @param GapMs {Number} Milliseconds since that row's last keystroke.
; @param OpenedAt {String} Timestamp of the row's first keystroke.
; @param KeyAt {String} Timestamp of the arriving keystroke.
; @return {Boolean}
KL_LedgerRowCutsBefore(OpenCount, GapMs, OpenedAt := "", KeyAt := "") {
	return OpenCount > 0 && (SubStr(OpenedAt, 1, 10) !== SubStr(KeyAt, 1, 10)
		|| (IsNumber(GapMs) && GapMs >= LEDGER_ROW_IDLE_CUT_MS))
}

; Whether a row idle for IdleMs (since its last keystroke, or its opening when
; it holds none) may be closed by the flush tick.
; @param IdleMs {Number}
; @return {Boolean}
KL_LedgerRowIsIdle(IdleMs) {
	return IsNumber(IdleMs) && IdleMs >= LEDGER_ROW_IDLE_CUT_MS
}

; Cuts a sequence of keystrokes into rows by the shared rule and dates them.
; @param Keys {Array} Array of Maps with "token", "gap_ms", "context" and, for
;   dated rows, "at", the local time of the keystroke.
; @param Dates {VarRef} Receives the timestamp of each row.
; @return {Array} The number of keystrokes in each row, in order.
KL_LedgerRowSegment(Keys, &Dates := unset) {
	Sizes := [], Dates := [], Open := 0, Context := "", OpenedAt := ""
	for Key in Keys {
		KeyAt := Key.Get("at", "")
		if Open > 0 && (Key["context"] !== Context || KL_LedgerRowCutsBefore(Open, Key["gap_ms"], OpenedAt, KeyAt)) {
			Sizes.Push(Open)
			Open := 0
		}
		if Open == 0
			OpenedAt := KeyAt, Dates.Push(KeyAt)
		Context := Key["context"]
		Open += 1
		if KL_LedgerRowClosesAfter(Key["token"]) || KL_LedgerRowIsFull(Open) {
			Sizes.Push(Open)
			Open := 0
		}
	}
	if Open > 0
		Sizes.Push(Open)
	return Sizes
}





; ========================================
; ========================================
; ======= 2/ Hook-path row closing =======
; ========================================
; ========================================

; Closes the open row before a keystroke that follows a silence of the cut or
; falls on another day, and dates the row this keystroke opens.
; Called by the hook under Critical, before the keystroke enters the buffer.
; @param GapMs {Number} The keystroke's recorded delay.
; @param KeyAt {String} Timestamp of the keystroke.
KL_LedgerRowBeforePush(GapMs, KeyAt) {
	if KL_LedgerRowCutsBefore(Keystats.buffer_events.Length, GapMs, Keystats.row_opened_at, KeyAt)
		_KL_LedgerRowQueueOpen()
	if Keystats.buffer_events.Length == 0
		Keystats.row_opened_at := KeyAt
}

; Closes the row a boundary marker ends, or a row that is now full.
; Called by the hook once the keystroke and its text are in the buffer.
; @param Token {String} The recorded token.
; @param Now {Integer} A_TickCount of the keystroke.
KL_LedgerRowAfterPush(Token, Now) {
	Keystats.row_activity_tick := Now
	if KL_LedgerRowClosesAfter(Token) || KL_LedgerRowIsFull(Keystats.buffer_events.Length)
		_KL_LedgerRowQueueOpen()
}

; Detaches the open row and queues it, in event-id order, for the next flush
; tick. Memory only: the hook path hands the row over and never publishes it,
; so no classification or journal work runs on the keystroke thread.
; @return {Boolean} Whether a row was queued.
_KL_LedgerRowQueueOpen() {
	PreviousCritical := Critical("On")
	try {
		Snapshot := _KL_DetachBufferSnapshot()
		if !IsObject(Snapshot)
			return false
		; The snapshot holds the newest event id just allocated, so the end of
		; the id-ordered retry queue is its place; the flush publishes it first.
		Keystats._retry_snapshots.Push(Snapshot)
		return true
	} finally Critical(PreviousCritical)
}

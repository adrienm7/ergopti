; metrics/engine/journal/next_driver.ahk

; ==============================================================================
; MODULE: Statistics Left To The Next Driver
; DESCRIPTION:
; A reload leaves the events it journaled in today.log to the driver that already waits.
; That one reads them at its first ingest from the last committed offset, as after a
; crash: each event keeps its number, so none is counted twice.
;
; FEATURES & RATIONALE:
; 1. An ingest forces today.log, data.sql and state.json to the disk, four waits. On a
;    slow disk they took over a second of an exit, and past 2 s AutoHotkey asks whether to
;    go on waiting for the previous driver (2026-12-24).
; 2. A quit still ingests: no driver follows it, and data.sql is what other tools read.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the exit said of its successor; a test puts its own back.
_KL_NextDriverState() {
	static State := Map("waits", false)
	return State
}

/**
 * Tells the shutdown drain whether a next driver, already launched, will ingest.
 * @param Waits {Boolean} False for a quit, even after a reload that was refused.
 */
KL_LetNextDriverIngest(Waits) {
	_KL_NextDriverState()["waits"] := Waits ? true : false
}

/**
 * Whether today.log and state.json, as they are on the disk, give the next driver every
 * event once: the offset saved is the offset committed, no event is left in memory only,
 * and neither the date nor a rotation makes it read another file.
 * @returns {Boolean}
 */
KL_NextDriverIngests() {
	return _KL_NextDriverState()["waits"] && FSExists(Keystats.state_json_path)
		&& Keystats._pending_entries.Length = 0 && !_KL_RolloverPending() && Keystats.today_log_date == KL_Today()
}

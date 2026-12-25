; tests/unit/metrics/engine/metrics/test_next_driver_ingest.ahk

; ==============================================================================
; MODULE: Statistics Left To The Next Driver
; DESCRIPTION:
; A reload leaves the events it journaled in today.log to the driver that waits, which
; reads them from the last committed offset. It may only when that driver would read that
; same file from that offset.
; ==============================================================================

#Requires AutoHotkey v2.0

_NDI_OnlyWhatTheNextStartReads() {
	Names := ["state_json_path", "today_log_date", "rollover_pending", "_pending_entries"]
	Saved := Map()
	; The suite's Keystats holds only what some test gave it.
	for Name in Names
		if Keystats.HasOwnProp(Name)
			Saved[Name] := Keystats.%Name%
	State := A_Temp . "\ergopti_next_ingest_" . A_TickCount . "_" . Random(1000, 9999) . ".json"
	FileAppend("{}", State, "UTF-8-RAW")
	try {
		Keystats.state_json_path := State, Keystats.today_log_date := KL_Today(), Keystats.rollover_pending := 0
		Keystats._pending_entries := []
		KL_LetNextDriverIngest(false)
		AssertFalse(KL_NextDriverIngests(), "a quit ingests: no driver follows it")
		KL_LetNextDriverIngest(true)
		AssertTrue(KL_NextDriverIngests(), "a reload leaves today.log to the driver that waits")
		Keystats._pending_entries := [Map("type", "system_event")]
		AssertFalse(KL_NextDriverIngests(), "an event only this driver holds is never left behind")
		Keystats._pending_entries := []
		Keystats.today_log_date := "2020-01-01"
		AssertFalse(KL_NextDriverIngests(), "a day that ended is settled by the driver that wrote it")
		Keystats.today_log_date := KL_Today(), Keystats.rollover_pending := -1
		AssertFalse(KL_NextDriverIngests(), "so is a rotation under way")
		Keystats.rollover_pending := 0
		KL_LetNextDriverIngest(false)
		AssertFalse(KL_NextDriverIngests(), "a quit that follows a refused reload ingests")
		KL_LetNextDriverIngest(true)
		FileDelete(State)
		AssertFalse(KL_NextDriverIngests(), "without a saved offset the next start knows no place to read from")
	} finally {
		KL_LetNextDriverIngest(false)
		for Name in Names {
			if Saved.Has(Name)
				Keystats.%Name% := Saved[Name]
			else
				Keystats.DeleteProp(Name)
		}
		if FileExist(State)
			FileDelete(State)
	}
}
Test("keystats: a reload leaves its journal to the next driver, only where it can be read (keystats-next-driver-ingest)",
	_NDI_OnlyWhatTheNextStartReads)

; tests/unit/updater/engine/test_self_update_schedule.ahk

; ==============================================================================
; MODULE: Closed Schedule Tests
; DESCRIPTION:
; The timer of the automatic check when the channel changes at the very moment it
; is armed: it is taken back once, so a later timer is never taken for it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_background_cadence.ahk

_TSUS_TakenBack() {
	_TBCad_With(Check)
	Check(Timer, Clock, Asked) {
		Set := [], Boundary := 0
		Schedule(TimerFn, DelayMs) {
			Set.Push(DelayMs == 0 ? "off" : "on")
			if DelayMs != 0
				Boundary := _Updater_BeginAsyncAdmissionBoundary("channel switch")
			return true
		}
		try
			UpdaterLog_Of(() => AssertEqual(false, Updater_StartBackgroundChecks(Schedule)))
		finally
			_Updater_EndAsyncAdmissionBoundary(Boundary)
		AssertEqual(2, Set.Length)
		AssertEqual("on off", Set[1] . " " . Set[2], "one timer armed, one taken back")
	}
}
Test("updater schedule: a timer closed while it is armed is taken back once", _TSUS_TakenBack)

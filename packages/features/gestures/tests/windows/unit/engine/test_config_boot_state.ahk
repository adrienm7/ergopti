; tests/unit/gestures/engine/test_config_boot_state.ahk

; ==============================================================================
; MODULE: Gesture Settings at Start
; DESCRIPTION:
; What a freshly loaded driver does with the touchpad restart, and how it reads
; the gesture assignments: an unset slot keeps its default in silence, an
; emptied one stays empty.
; ==============================================================================

#Requires AutoHotkey v2.0

; Taken while the suite loads, before any test replaces the job.
global _GBS_BootJob := _GestureRestartJob.Clone()





; ====================================
; ====================================
; ======= 1/ The first restart =======
; ====================================
; ====================================

_GBS_FirstRestart() {
	State := _GTR_With(_GBS_FirstRestartBody, Map("alive", 4242))
	AssertEqual(1, State.Runs.Length, "a fresh driver has no restart under way")
	AssertEqual(0, State.Polls.Length, "and none to settle")
}
_GBS_FirstRestartBody(State) {
	global _GestureRestartJob, DriverPid
	_GestureRestartJob := _GBS_BootJob.Clone()
	AssertTrue(GestureRestartTouchpadDevice())
	AssertEqual(A_Temp . "\ergopti_touchpad_restart_" . DriverPid . "_1.ps1", State.Runs[1])
}
Test("gestures: the first restart after the start launches at once (gesture-restart-boot)", _GBS_FirstRestart)





; ==========================================
; ==========================================
; ======= 2/ Reading the assignments =======
; ==========================================
; ==========================================

; Reads the given [gestures] section over defaults and returns what is assigned.
_GBS_Read(Section, &Log) {
	global _IniCache, GestureAssignments, GestureActionParameters
	Saved := [_IniCache, GestureAssignments, GestureActionParameters]
	try {
		_IniCache := Map("gestures", Section)
		GestureAssignments := Map()
		for Slot in GESTURE_SLOTS
			GestureAssignments[Slot] := "kept-default"
		Log := UpdaterLog_Of(GesturesReadConfig)
		return GestureAssignments
	} finally {
		_IniCache := Saved[1], GestureAssignments := Saved[2], GestureActionParameters := Saved[3]
	}
}

_GBS_Unset() {
	Read := _GBS_Read(Map(), &Log)
	for Slot in GESTURE_SLOTS
		AssertEqual("kept-default", Read[Slot], Slot)
	AssertFalse(InStr(Log, "unknown action"), "a slot never written is nothing to report")
}
Test("gestures: a slot the file does not set keeps its default in silence (gesture-read-config)", _GBS_Unset)

_GBS_Emptied() {
	Read := _GBS_Read(Map(GESTURE_SLOTS[1], "none", GESTURE_SLOTS[2], "_gbs_retired"), &Log)
	AssertEqual("none", Read[GESTURE_SLOTS[1]], "an emptied gesture stays empty")
	AssertEqual("kept-default", Read[GESTURE_SLOTS[2]])
	AssertContains(Log, "_gbs_retired")
}
Test("gestures: an emptied slot stays empty and an unknown action is reported (gesture-read-config)",
	_GBS_Emptied)

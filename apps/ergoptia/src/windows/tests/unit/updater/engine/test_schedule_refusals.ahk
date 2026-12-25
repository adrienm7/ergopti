; tests/unit/updater/engine/test_schedule_refusals.ahk

; ==============================================================================
; MODULE: Update Schedule Refusal Tests
; DESCRIPTION:
; What the check schedule refuses instead of guessing: generated timing with one
; thing wrong and an interval that is no number of seconds. A guessed cadence
; would check never, or without a pause between two checks.
; ==============================================================================

#Requires AutoHotkey v2.0

; What validating the shipped timing says after one change, or "" when admitted.
_UpdSchedRef_Refusal(Change) {
	Timing := UpdateScheduleData()
	Replaced := Change(Timing)
	try UpdateSchedule_ValidateTiming(Replaced == "text" ? "text" : Timing)
	catch ValueError as Refusal
		return Refusal.Message
	return ""
}

; Expects every value of a field to be refused with the same words, and the
; field to be required.
_UpdSchedRef_Field(Field, Message, Values*) {
	Refused(Value) => _UpdSchedRef_Refusal((Timing) => (Timing[Field] := Value, ""))
	for Index, Wrong in Values
		AssertEqual("Update schedule: " . Message, Refused(Wrong), Field . " case " . Index)
	AssertEqual("Update schedule: " . Message, _UpdSchedRef_Refusal((Timing) => (Timing.Delete(Field), "")), "without " . Field)
}

_UpdSchedRef_Admitted(Field, Values*) {
	Refused(Value) => _UpdSchedRef_Refusal((Timing) => (Timing[Field] := Value, ""))
	for Admitted in Values
		AssertEqual("", Refused(Admitted), Field . " admits " . Admitted)
}

_UpdSchedRef_Fields() {
	AssertEqual("", _UpdSchedRef_Refusal((Timing) => ""), "the shipped timing is admitted")
	AssertEqual("Update schedule timing must be a Map", _UpdSchedRef_Refusal((Timing) => "text"))
	_UpdSchedRef_Field("default_check_interval_sec", "default_check_interval_sec must be one of the presets", 86401, "")
	_UpdSchedRef_Field("boot_check_delay_sec", "boot_check_delay_sec must be a whole number of seconds", -1, 1.5, "")
	_UpdSchedRef_Admitted("boot_check_delay_sec", 0)
	_UpdSchedRef_Field("jitter_percent", "jitter_percent must be 0 to 100", -1, 101, 1.5)
	_UpdSchedRef_Admitted("jitter_percent", 0, 100)
	_UpdSchedRef_Field("jitter_max_sec", "jitter_max_sec must be a whole number of seconds", -1, 1.5)
	_UpdSchedRef_Admitted("jitter_max_sec", 0)
	_UpdSchedRef_Field("failure_backoff_sec", "failure_backoff_sec must list positive whole seconds",
		0, [], [0], [300, -1], [300, 1.5])
	_UpdSchedRef_Field("reevaluate_sec", "reevaluate_sec must be positive", 0, -1, 1.5)
	_UpdSchedRef_Admitted("reevaluate_sec", 1)
	_UpdSchedRef_Field("state_storage_key", "state_storage_key must name the check record", "", 7)
}
Test("Update schedule: malformed timing is refused with its first problem", _UpdSchedRef_Fields)

_UpdSchedRef_Presets() {
	Hour := (Code := "1h") => Map("code", Code, "seconds", 3600)
	Never := () => Map("code", "never", "seconds", 0)
	Refused(Presets) => _UpdSchedRef_Refusal(
		(Timing) => (Timing["check_interval_presets"] := Presets, Timing["default_check_interval_sec"] := 3600, ""))
	AssertEqual("", Refused([Hour(), Never()]), "one frequency and never are enough")
	Few := "check_interval_presets needs at least two presets"
	Cases := [[Few, 0], [Few, Map()], [Few, [Never()]],
		["preset #1 has no valid code", ["text", Never()]],
		["preset #1 has no valid code", [Map("seconds", 3600), Never()]],
		["preset #1 has no valid code", [Hour(7), Never()]],
		["preset #1 has no valid code", [Hour("1 H"), Never()]],
		["preset #1 has no valid code", [Hour("1h`n"), Never()]],
		["preset code 1h is declared twice", [Hour(), Hour(), Never()]],
		["preset 1h must be a whole number of seconds", [Map("code", "1h"), Never()]],
		["preset 1h must be a whole number of seconds", [Map("code", "1h", "seconds", -1), Never()]],
		["the never preset must be the last one", [Never(), Hour()]],
		["the never preset must be the last one", [Hour(), Map("code", "2h", "seconds", 7200)]],
		["only the last preset may be 0 seconds", [Map("code", "1h", "seconds", 0), Never()]],
		["only the last preset may be 0 seconds", [Hour(), Map("code", "never", "seconds", 7200)]],
		["presets must be ordered from the shortest to the longest", [Hour(), Hour("2h"), Never()]],
		["presets must be ordered from the shortest to the longest", [Hour(), Map("code", "1m", "seconds", 60), Never()]]]
	for Index, Pair in Cases
		AssertEqual("Update schedule: " . Pair[1], Refused(Pair[2]), "case " . Index)
}
Test("Update schedule: the presets run from the shortest to never", _UpdSchedRef_Presets)

_UpdSchedRef_Intervals() {
	; The closure reads a parameter: a loop variable is unset inside a closure.
	Snapped(Value) => () => UpdateSchedule_SnapInterval(Value)
	for Value in [-1, 1.5, "3600", ""]
		AssertThrows(Snapped(Value), "not an interval: " . Value)
	try UpdateSchedule_SnapInterval(-1)
	catch ValueError as Refusal
		AssertContains(Refusal.Message, "whole number of seconds")
	AssertEqual("1h", UpdateSchedule_PresetCode(3600))
	AssertEqual("", UpdateSchedule_PresetCode(3601), "a retired interval has no code")
	AssertEqual(ObjPtr(UpdateSchedule_Timing()), ObjPtr(UpdateSchedule_Timing()), "the timing is validated once")
	Never := UpdateSchedule_NextDue(1000, 0, 0, Map())
	AssertEqual("/never", Never.DueAt . "/" . Never.Reason)
	; No jitter when the period is too short to hold a second of it.
	AssertEqual(0, UpdateSchedule_JitterSeconds("seed", 1700000000, 9))
}
Test("Update schedule: an interval is a whole number of seconds", _UpdSchedRef_Intervals)

; The record of an install from before the seed and the counters existed.
_UpdSchedRef_Records() {
	Next := UpdateSchedule_RecordCheck(Map("foreign", 1), 1700000000, false)
	AssertEqual(1, Next["failures"], "the first failure counts as one")
	AssertFalse(Next.Has("foreign"), "only the record's own fields are kept")
	Whole := UpdateSchedule_SanitizeState(7)
	AssertEqual(1, Whole.Dropped.Length)
	AssertEqual("check_state", Whole.Dropped[1], "a record that is no record is dropped whole")
	AssertEqual(0, Whole.State.Count)
}
Test("Update schedule: a record keeps its own fields only", _UpdSchedRef_Records)

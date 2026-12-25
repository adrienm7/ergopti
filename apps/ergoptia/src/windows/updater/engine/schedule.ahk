; updater/engine/schedule.ahk

; ==============================================================================
; MODULE: Updater / Automatic-Check Schedule
; DESCRIPTION:
; Decides when an automatic update check is due from the wall clock, the
; persisted check record and the shared timing (_shared/updater/data/
; defaults.json, generated as UpdateScheduleData() in _generated/update_schedule.ahk).
;
; FEATURES & RATIONALE:
; 1. Port of the canonical JavaScript (_shared/updater/data/schedule.js).
;    tests/unit/updater/engine/test_schedule_vectors.ahk replays the shared
;    _shared/updater/data/schedule_vectors.json with the Lua port, so the
;    three drivers agree on catch-up after a power-off, a clock moved back,
;    failure backoff, jitter and the snap of a retired interval.
; 2. Integer arithmetic only: the jitter fold stays below 2^36, so JavaScript,
;    LuaJIT and AHK compute the same value exactly.
; 3. Fail fast: malformed generated timing throws on first use instead of
;    degrading to a guessed cadence.
; ==============================================================================



; =====================================
; ===== 1.1) Timing ===================
; =====================================

; Largest prime below 2^31, the modulus of the jitter fold.
global UPDATE_SCHEDULE_HASH_MODULUS := 2147483647
global UPDATE_SCHEDULE_HASH_MULTIPLIER := 31
global UPDATE_SCHEDULE_NEVER_CODE := "never"

; The persisted check record, in the order sanitizing reports dropped fields.
global UPDATE_SCHEDULE_STATE_FIELDS := [
	["last_check_at", "time"],
	["last_success_at", "time"],
	["failures", "count"],
	["seed", "seed"],
	["last_notified_tag", "tag"]
]

; Reported when the stored record is not a Map at all.
global UPDATE_SCHEDULE_WHOLE_RECORD := "check_state"

_UpdateSchedule_IsCount(Value) {
	return (Value is Integer) && Value >= 0
}

; A field of the timing; the timing itself, which no check admits, without it.
_UpdateSchedule_Field(Timing, Field) {
	return Timing.Has(Field) ? Timing[Field] : Timing
}

; Validates one timing Map; returns it or throws a ValueError naming the first
; problem.
UpdateSchedule_ValidateTiming(Timing) {
	global UPDATE_SCHEDULE_NEVER_CODE
	if !(Timing is Map)
		throw ValueError("Update schedule timing must be a Map")
	Presets := _UpdateSchedule_Field(Timing, "check_interval_presets")
	if !(Presets is Array) || Presets.Length < 2
		throw ValueError("Update schedule: check_interval_presets needs at least two presets")
	Codes := Map()
	Previous := 0
	for Index, Preset in Presets {
		Code := (Preset is Map) ? Preset.Get("code", "") : ""
		if !(Code is String) || !RegExMatch(Code, "^[a-z0-9]+\z")
			throw ValueError("Update schedule: preset #" . Index . " has no valid code")
		if Codes.Has(Code)
			throw ValueError("Update schedule: preset code " . Code . " is declared twice")
		Codes[Code] := Index
		Seconds := _UpdateSchedule_Field(Preset, "seconds")
		if !_UpdateSchedule_IsCount(Seconds)
			throw ValueError("Update schedule: preset " . Code . " must be a whole number of seconds")
		Last := (Index == Presets.Length)
		if (Last != (Code == UPDATE_SCHEDULE_NEVER_CODE))
			throw ValueError("Update schedule: the never preset must be the last one")
		if (Last != (Seconds == 0))
			throw ValueError("Update schedule: only the last preset may be 0 seconds")
		if !Last {
			if (Seconds <= Previous)
				throw ValueError("Update schedule: presets must be ordered from the shortest to the longest")
			Previous := Seconds
		}
	}
	DefaultFound := false
	for _, Preset in Presets
		if (Preset["seconds"] == _UpdateSchedule_Field(Timing, "default_check_interval_sec"))
			DefaultFound := true
	if !DefaultFound
		throw ValueError("Update schedule: default_check_interval_sec must be one of the presets")
	if !_UpdateSchedule_IsCount(_UpdateSchedule_Field(Timing, "boot_check_delay_sec"))
		throw ValueError("Update schedule: boot_check_delay_sec must be a whole number of seconds")
	Jitter := _UpdateSchedule_Field(Timing, "jitter_percent")
	if !_UpdateSchedule_IsCount(Jitter) || Jitter > 100
		throw ValueError("Update schedule: jitter_percent must be 0 to 100")
	if !_UpdateSchedule_IsCount(_UpdateSchedule_Field(Timing, "jitter_max_sec"))
		throw ValueError("Update schedule: jitter_max_sec must be a whole number of seconds")
	Backoff := _UpdateSchedule_Field(Timing, "failure_backoff_sec")
	if !(Backoff is Array) || Backoff.Length == 0
		throw ValueError("Update schedule: failure_backoff_sec must list positive whole seconds")
	for _, Seconds in Backoff
		if !_UpdateSchedule_IsCount(Seconds) || Seconds == 0
			throw ValueError("Update schedule: failure_backoff_sec must list positive whole seconds")
	Reevaluate := _UpdateSchedule_Field(Timing, "reevaluate_sec")
	if !_UpdateSchedule_IsCount(Reevaluate) || Reevaluate == 0
		throw ValueError("Update schedule: reevaluate_sec must be positive")
	Key := _UpdateSchedule_Field(Timing, "state_storage_key")
	if !(Key is String) || Key == ""
		throw ValueError("Update schedule: state_storage_key must name the check record")
	return Timing
}

; Returns the validated shared timing, built once from the generated data.
UpdateSchedule_Timing() {
	static Timing := UpdateSchedule_ValidateTiming(UpdateScheduleData())
	return Timing
}

; Returns the frequency presets in display order, never last (Maps with code
; and seconds; the caller must not mutate them).
UpdateSchedule_Presets() {
	return UpdateSchedule_Timing()["check_interval_presets"]
}



; =====================================
; ===== 1.2) Presets ==================
; =====================================

; Returns the code of the preset equal to Seconds, or "" when none is.
UpdateSchedule_PresetCode(Seconds) {
	for _, Preset in UpdateSchedule_Presets()
		if (Preset["seconds"] == Seconds)
			return Preset["code"]
	return ""
}

; Snaps a saved interval to the nearest preset by ratio (a tie takes the
; longer preset). Returns { Seconds, Code, Snapped }.
UpdateSchedule_SnapInterval(Seconds) {
	if !_UpdateSchedule_IsCount(Seconds)
		throw ValueError("An update-check interval must be a whole number of seconds")
	Presets := UpdateSchedule_Presets()
	if (Seconds == 0) {
		Never := Presets[Presets.Length]
		return { Seconds: 0, Code: Never["code"], Snapped: false }
	}
	; An absurd interval would overflow the products below.
	Wanted := Min(Seconds, Presets[Presets.Length - 1]["seconds"])
	Best := Presets[1]
	loop Presets.Length - 1 {
		Preset := Presets[A_Index]
		; ratio(p) = max(p, s) / min(p, s), compared by cross-multiplication.
		Candidate := Max(Preset["seconds"], Wanted) * Min(Best["seconds"], Wanted)
		Current := Max(Best["seconds"], Wanted) * Min(Preset["seconds"], Wanted)
		if (Candidate <= Current)
			Best := Preset
	}
	return { Seconds: Best["seconds"], Code: Best["code"], Snapped: Best["seconds"] != Seconds }
}



; =====================================
; ===== 1.3) State record ==============
; =====================================

; Keeps the valid fields of a stored check record. "" is the Storage port's
; missing value. Returns { State: Map, Dropped: Array of field names }.
UpdateSchedule_SanitizeState(Raw) {
	global UPDATE_SCHEDULE_STATE_FIELDS, UPDATE_SCHEDULE_WHOLE_RECORD
	State := Map()
	Dropped := []
	if (Raw is String) && Raw == ""
		return { State: State, Dropped: Dropped }
	if !(Raw is Map) {
		Dropped.Push(UPDATE_SCHEDULE_WHOLE_RECORD)
		return { State: State, Dropped: Dropped }
	}
	for _, Entry in UPDATE_SCHEDULE_STATE_FIELDS {
		Field := Entry[1]
		if !Raw.Has(Field)
			continue
		Value := Raw[Field]
		switch Entry[2] {
			case "time", "count": Valid := _UpdateSchedule_IsCount(Value)
			case "seed": Valid := (Value is String) && Value != ""
			case "tag": Valid := (Value is String)
		}
		if Valid
			State[Field] := Value
		else
			Dropped.Push(Field)
	}
	return { State: State, Dropped: Dropped }
}

; Returns the record after one check completed; State is not modified.
UpdateSchedule_RecordCheck(State, Now, Ok) {
	global UPDATE_SCHEDULE_STATE_FIELDS
	Next := Map()
	for _, Entry in UPDATE_SCHEDULE_STATE_FIELDS
		if State.Has(Entry[1])
			Next[Entry[1]] := State[Entry[1]]
	Next["last_check_at"] := Now
	if Ok {
		Next["last_success_at"] := Now
		Next["failures"] := 0
	} else {
		Next["failures"] := Next.Get("failures", 0) + 1
	}
	return Next
}



; =====================================
; ===== 1.4) Due time =================
; =====================================

; Deterministic per-install jitter for one period, in [0, span].
UpdateSchedule_JitterSeconds(Seed, Anchor, Interval) {
	global UPDATE_SCHEDULE_HASH_MODULUS, UPDATE_SCHEDULE_HASH_MULTIPLIER
	Timing := UpdateSchedule_Timing()
	Span := Min((Interval * Timing["jitter_percent"]) // 100, Timing["jitter_max_sec"])
	Text := Seed . ":" . Format("{:d}", Anchor)
	Bytes := Buffer(StrPut(Text, "UTF-8"))
	Length := StrPut(Text, Bytes, "UTF-8") - 1
	Hash := 0
	loop Length
		Hash := Mod(Hash * UPDATE_SCHEDULE_HASH_MULTIPLIER + NumGet(Bytes, A_Index - 1, "UChar"),
			UPDATE_SCHEDULE_HASH_MODULUS)
	return Mod(Hash, Span + 1)
}

; When the next automatic check is due. Times are epoch seconds; StartedAt is
; the driver start or the last wake. Returns { DueAt, Reason }, DueAt "" for
; never.
UpdateSchedule_NextDue(Now, StartedAt, Interval, State) {
	Timing := UpdateSchedule_Timing()
	if !(Interval > 0)
		return { DueAt: "", Reason: "never" }
	Earliest := StartedAt + Timing["boot_check_delay_sec"]
	if !State.Has("last_check_at")
		return { DueAt: Earliest, Reason: "first_check" }
	Last := State["last_check_at"]
	if (Last > Now)
		return { DueAt: Earliest, Reason: "clock_moved_back" }
	Failures := State.Get("failures", 0)
	if (Failures > 0) {
		Backoff := Timing["failure_backoff_sec"]
		Candidate := Last + Min(Backoff[Min(Failures, Backoff.Length)], Interval)
		Reason := "retry_after_failure"
	} else {
		Candidate := Last + Interval + UpdateSchedule_JitterSeconds(State.Get("seed", ""), Last, Interval)
		Reason := "scheduled"
	}
	if (Candidate < Earliest)
		return { DueAt: Earliest, Reason: "catch_up" }
	return { DueAt: Candidate, Reason: Reason }
}

; Seconds to wait before re-evaluating: never past the due time, never longer
; than reevaluate_sec, so a timer that slept through a suspend is corrected.
UpdateSchedule_DelayUntil(DueAt, Now) {
	return Max(0, Min(DueAt - Now, UpdateSchedule_Timing()["reevaluate_sec"]))
}



; =====================================
; ===== 1.5) Health ===================
; =====================================

; Whether update checks have kept failing long enough to tell the user: the
; last check failed and none succeeded for stale_success_sec past the check
; interval, or ever. The interval is added so a monthly schedule is not called
; stale after one missed check; with automatic checks off (Interval 0) a week
; without a successful manual check is enough.
; @param State {Map} Sanitized record.
; @param Now {Integer} Wall clock (epoch seconds).
; @param Interval {Integer} Automatic check interval in seconds (0 = never).
; @returns {Object} { Stale: Boolean, LastSuccessAt: Integer or "" when none }
UpdateSchedule_CheckHealth(State, Now, Interval) {
	LastSuccessAt := State.Get("last_success_at", "")
	Health := { Stale: false, LastSuccessAt: LastSuccessAt }
	if State.Get("failures", 0) == 0
		return Health
	if LastSuccessAt == ""
		Health.Stale := true
	else
		Health.Stale := Now - LastSuccessAt >= UpdateSchedule_Timing()["stale_success_sec"] + Interval
	return Health
}





; =====================================
; ===== 1.6) Mode =====================
; =====================================

; The « New versions » choice a stored interval stands for. The mode is no
; second setting: « off » is the interval 0, « notify » any other, so the two
; menu rows cannot disagree. No mode installs a release by itself.
; @param Interval {Integer} Stored interval in seconds (0 = never).
; @returns {Integer} 0 for off, the default interval for notify.
UpdateSchedule_ModeChoice(Interval) {
	return Interval == 0 ? 0 : UpdateSchedule_Timing()["default_check_interval_sec"]
}

; The interval a click on a « New versions » choice stores: notify keeps the
; frequency in force and starts at the default when checks were off.
; @param Choice {Integer} An UpdateSchedule_ModeChoice value.
; @param Interval {Integer} Stored interval in seconds.
; @returns {Integer}
UpdateSchedule_IntervalForMode(Choice, Interval) {
	return (Choice == 0 || Interval == 0) ? Choice : Interval
}

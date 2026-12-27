; tests/unit/gestures/adapters/test_raw_touchpad_settings.ahk

; ==============================================================================
; MODULE: Incremental Slot Settings Tests
; DESCRIPTION:
; The mode and step a swipe slot reads from the loaded configuration and saves
; to it (gestures/adapters/raw_touchpad.ahk): what an unusable value answers
; and logs, what a refused change keeps, and what a failed write says. The
; configuration writer is injected; no file of the user is written.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================================
; ============================================
; ======= 1/ Fixtures ========================
; ============================================
; ============================================

; A slot name no earlier case has reported, so "once per slot" starts fresh.
_RTS_Slot() {
	static Next := 0
	Next += 1
	return "swipe_3_rts" . A_TickCount . "n" . Next
}

; Runs Body with Features replaced and every log line collected.
_RTS_With(Gestures, Body) {
	global Features, ConfigurationFile, _LOGGER_DEBUG_ENABLED
	HadFeatures := IsSet(Features), SavedFeatures := HadFeatures ? Features : ""
	HadFile := IsSet(ConfigurationFile), SavedFile := HadFile ? ConfigurationFile : ""
	SavedDebug := _LOGGER_DEBUG_ENABLED
	Features := Gestures is Map ? Map("gestures", Gestures) : Map()
	Directory := A_Temp . "\ergopti_rts_" . DriverPid . "_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Directory)
	ConfigurationFile := Directory . "\config.toml"
	; A configuration of the current schema, admitted as at startup.
	FileAppend("_meta.schema_version = " . ConfigMigrateCurrentVersion() . "`n", ConfigurationFile, "UTF-8-RAW")
	ConfigMigrateBoot(ConfigurationFile)
	_LOGGER_DEBUG_ENABLED := true
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		Body.Call(Lines)
	} finally {
		LoggerSetTestSink(0)
		_LOGGER_DEBUG_ENABLED := SavedDebug
		Features := HadFeatures ? SavedFeatures : unset
		ConfigurationFile := HadFile ? SavedFile : unset
		DirDelete(Directory, true)
	}
}

; How many collected lines hold the text.
_RTS_Count(Lines, Text) {
	Count := 0
	for Line in Lines {
		if InStr(Line, Text, true)
			Count += 1
	}
	return Count
}

_RTS_Settings(Slot, Mode := "x1", Step := 3.5) {
	return Map("modes", Map(Slot, Mode), "sensitivities", Map(Slot, Step))
}





; ============================================
; ============================================
; ======= 2/ Reading =========================
; ============================================
; ============================================

_RTS_AbsentSettingsReadAsNone() {
	Slot := _RTS_Slot()
	for Gestures in ["", Map(), Map("modes", "x1", "sensitivities", "3"), Map("modes", Map(), "sensitivities", Map())] {
		_RTS_With(Gestures, _RTS_ExpectNothing.Bind(Slot))
	}
}
_RTS_ExpectNothing(Slot, Lines) {
	AssertEqual("", GestureSlotMode(Slot), "no mode")
	AssertEqual("", GestureSlotSensitivity(Slot), "no step")
	AssertEqual(0, _RTS_Count(Lines, "is unusable"), "an absent setting is no error")
}
Test("raw touchpad: a slot without settings has no mode and no step (raw-touchpad)", _RTS_AbsentSettingsReadAsNone)

_RTS_ValidSettingsAreRead() {
	Slot := _RTS_Slot()
	for Mode in ["x1", "incremental"] {
		_RTS_With(_RTS_Settings(Slot, Mode, "3.5"), ((M) => (Lines) => (
			AssertEqual(M, GestureSlotMode(Slot), "the configured mode"),
			AssertEqual(3.5, GestureSlotSensitivity(Slot), "the configured step"),
			AssertEqual(0, _RTS_Count(Lines, "is unusable"), "nothing to report")))(Mode))
	}
}
Test("raw touchpad: a slot reads its configured mode and step (raw-touchpad)", _RTS_ValidSettingsAreRead)

_RTS_UnusableSettingsAreReportedOnce() {
	Slot := _RTS_Slot()
	_RTS_With(_RTS_Settings(Slot, "x2", 0.5), _RTS_ExpectOneReportEach.Bind(Slot))
}
_RTS_ExpectOneReportEach(Slot, Lines) {
	loop 2 {
		AssertEqual("", GestureSlotMode(Slot), "an unknown mode is no mode")
		AssertEqual("", GestureSlotSensitivity(Slot), "a step below the range is no step")
	}
	AssertEqual(1, _RTS_Count(Lines, "gestures.modes." . Slot . " = 'x2' is unusable; the slot acts once per swipe."),
		"the mode is reported once")
	AssertEqual(1, _RTS_Count(Lines, "gestures.sensitivities." . Slot . " = '0.5' is unusable"),
		"the step is reported once")
}
Test("raw touchpad: an unusable mode or step is reported once (raw-touchpad)", _RTS_UnusableSettingsAreReportedOnce)

_RTS_AStepMustBeANumber() {
	Slot := _RTS_Slot()
	_RTS_With(_RTS_Settings(Slot, "x1", "far"), _RTS_ExpectNoNumber.Bind(Slot))
}
_RTS_ExpectNoNumber(Slot, Lines) {
	AssertEqual("", GestureCoerceSensitivity("far"), "a word is no step")
	AssertEqual("", GestureSlotSensitivity(Slot), "so the slot has none")
	AssertEqual(1, _RTS_Count(Lines, "gestures.sensitivities." . Slot . " = 'far' is unusable"), "and it is reported")
}
Test("raw touchpad: a step that is not a number is refused (raw-touchpad)", _RTS_AStepMustBeANumber)





; ============================================
; ============================================
; ======= 3/ Saving ==========================
; ============================================
; ============================================

; Records each write and answers as told.
class _RTS_Writer {
	__New(Answer) {
		this.answer := Answer
		this.writes := 0
		this.notices := 0
		this.saved := []
	}

	Write(Path, Updates) {
		this.writes += 1
		for Update in Updates
			this.saved.Push(Update.Section . " " . Update.Key
				. (Update.HasOwnProp("Value") ? " = " . Update.Value : " removed"))
		return this.answer
	}

	Notify(*) {
		this.notices += 1
	}
}

; Calls a setter with this writer's seams.
_RTS_Set(Writer, Setter, Slot, Value) {
	return Setter.Call(Slot, Value, ObjBindMethod(Writer, "Write"), ObjBindMethod(Writer, "Notify"))
}

_RTS_ModeIsSaved() {
	; A slot the configuration declares, so the write knows its path.
	Slot := "swipe_3_left"
	_RTS_With(_RTS_Settings(Slot), _RTS_ExpectModeSaved.Bind(Slot))
}
_RTS_ExpectModeSaved(Slot, Lines) {
	global Features
	Writer := _RTS_Writer(true)
	for Mode in ["incremental", "x1"] {
		AssertEqual(true, _RTS_Set(Writer, GestureSetSlotMode, Slot, Mode), "saved as " . Mode)
		AssertEqual(Mode, Features["gestures"]["modes"][Slot], "and live")
		AssertEqual(1, _RTS_Count(Lines, "Gesture modes." . Slot . " -> " . Mode . "."), "and logged")
	}
	AssertEqual(2, Writer.writes, "one write each")
	; « incremental » is this slot's default: saving it removes the override.
	AssertEqual("gestures.modes " . Slot . " removed", Writer.saved[1], "the slot's mode in its table")
	AssertEqual("gestures.modes " . Slot . " = x1", Writer.saved[2], "under the slot's name")
}
Test("raw touchpad: choosing a slot's mode saves it (raw-touchpad)", _RTS_ModeIsSaved)

_RTS_StepIsSaved() {
	; A slot the configuration declares, so the write knows its path.
	Slot := "swipe_3_left"
	_RTS_With(_RTS_Settings(Slot), _RTS_ExpectStepSaved.Bind(Slot))
}
_RTS_ExpectStepSaved(Slot, Lines) {
	global Features
	Writer := _RTS_Writer(true)
	AssertEqual(true, _RTS_Set(Writer, GestureSetSlotSensitivity, Slot, "8"), "saved")
	AssertEqual(8, Features["gestures"]["sensitivities"][Slot], "and live")
	AssertEqual(1, _RTS_Count(Lines, "Gesture sensitivities." . Slot . " -> 8."), "and logged")
	AssertEqual("gestures.sensitivities " . Slot . " = 8", Writer.saved[1], "the slot's step in its table")
}
Test("raw touchpad: choosing a slot's step saves it (raw-touchpad)", _RTS_StepIsSaved)

_RTS_BadChoicesAreRefused() {
	; A slot the configuration declares, so the write knows its path.
	Slot := "swipe_3_left"
	_RTS_With(_RTS_Settings(Slot), _RTS_ExpectRefusals.Bind(Slot))
}
_RTS_ExpectRefusals(Slot, Lines) {
	Writer := _RTS_Writer(true)
	Other := "swipe_3_right"
	for Refusal in [[GestureSetSlotMode, Slot, "twice", "mode"], [GestureSetSlotMode, Other, "x1", "mode"],
		[GestureSetSlotSensitivity, Slot, 90, "step"], [GestureSetSlotSensitivity, Other, 3.5, "step"]] {
		AssertEqual(false, _RTS_Set(Writer, Refusal[1], Refusal[2], Refusal[3]), "refused: " . Refusal[3])
		AssertEqual(1, _RTS_Count(Lines, "Refusing gesture " . Refusal[4] . " '" . Refusal[3] . "' for '" . Refusal[2] . "'."),
			"and says which")
	}
	AssertEqual(0, Writer.writes, "nothing is written")
}
Test("raw touchpad: a bad mode or step, or a slot without one, is refused (raw-touchpad)", _RTS_BadChoicesAreRefused)

_RTS_FailedWritesAreReported() {
	; A slot the configuration declares, so the write knows its path.
	Slot := "swipe_3_left"
	_RTS_With(_RTS_Settings(Slot), _RTS_ExpectFailures.Bind(Slot))
}
_RTS_ExpectFailures(Slot, Lines) {
	global Features
	Writer := _RTS_Writer(false)
	AssertEqual(false, _RTS_Set(Writer, GestureSetSlotMode, Slot, "incremental"), "the mode was not saved")
	AssertEqual(false, _RTS_Set(Writer, GestureSetSlotSensitivity, Slot, 8), "nor the step")
	AssertEqual("x1", Features["gestures"]["modes"][Slot], "the live mode is kept")
	AssertEqual(3.5, Features["gestures"]["sensitivities"][Slot], "and the live step")
	AssertEqual(1, _RTS_Count(Lines, "Could not persist the gesture mode of " . Slot), "the mode failure is named")
	AssertEqual(1, _RTS_Count(Lines, "Could not persist the gesture step of " . Slot), "and the step failure")
}
Test("raw touchpad: a refused write keeps the old setting and says so (raw-touchpad)", _RTS_FailedWritesAreReported)

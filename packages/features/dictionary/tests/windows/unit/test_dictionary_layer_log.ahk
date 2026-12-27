; tests/unit/dictionary/test_dictionary_layer_log.ahk

; ==============================================================================
; MODULE: Dictionary Layer Turns and Log Tests
; DESCRIPTION:
; What the layer writes in the log from its start to its end, when its loading
; turns are armed, and what each settings row does once its write is answered.
;
; FEATURES & RATIONALE:
; 1. The dictionaries are the small ones of test_dictionary_layer_gaps.ahk, the
;    logger is an empty one and the timers are recorded, then run by hand.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/unit/core/logger/isolated_logger.ahk

; Runs Body(World) with a data folder, a recorded timer and an empty log.
; World.seams replaces a production function until the end of the test.
_DLL_With(Body) {
	_DCL_With((Dir) => _LogIso_Run((Probe) => _DLL_Isolated(Dir, Probe, Body)))
}
_DLL_Isolated(Dir, Probe, Body) {
	World := { dir: Dir, probe: Probe, armed: [], seams: _TXM_Seams() }
	try {
		World.seams.Stub(TimerArmOneShotMs, (Fn, Ms) => World.armed.Push({ fn: Fn, ms: Ms }))
		Body.Call(World)
	} finally World.seams.Restore()
}

; Runs the armed turns one by one; returns how many there were.
_DLL_Turns(World) {
	Turns := 0
	while World.armed.Length {
		Turn := World.armed.RemoveAt(1)
		AssertEqual(1, Turn.ms, "a load goes on at the next free turn")
		Turn.fn.Call()
		Turns += 1
	}
	return Turns
}

; Compares the log written since the last call with these lines.
_DLL_Logged(World, Expected, Label) {
	_LogIso_Lines(Expected, World.probe.Lines, Label)
	World.probe.Lines := []
}

_DLL_Message(Body) {
	try Body.Call()
	catch as Err
		return Err.Message
	return "no error"
}





; ===============================
; ===============================
; ======= 1/ A whole life =======
; ===============================
; ===============================

TestDictionaryLog_Life(World) {
	global Features
	Clock := 5000
	World.seams.Stub(PerfClockTicks, () => Clock)
	World.seams.Stub(PerfClockFrequency, () => 2000)
	Features := _DCL_Features(true, false, ["en", "fr"], ["A.exe"])
	DictionaryLayer_Init(World.dir)
	_DLL_Logged(World, ["[INFO] [Dictionary] Dictionary layer initialized: 2 language(s) available (en, fr)."], "start")
	DictionaryLayer_Sync()
	_DLL_Logged(World, [
		"[DEBUG] [Dictionary] Settings: autocorrect=1 completion=0 languages=en, fr disabled_apps=1.",
		"[START] [Dictionary] Loading the dictionaries: en, fr."], "settings")
	Clock := 5501
	AssertEqual(3, _DLL_Turns(World), "the shared files, then one language a turn")
	_DLL_Logged(World, ["[SUCCESS] [Dictionary] Dictionaries loaded (en, fr) in 251 ms."], "loaded")
	Features := _DCL_Features(false, false)
	DictionaryLayer_Sync()
	_DLL_Logged(World, [
		"[DEBUG] [Dictionary] Settings: autocorrect=0 completion=0 languages=fr disabled_apps=0.",
		"[INFO] [Dictionary] Dictionaries released: autocorrection and completion are off."], "released")
	Features := _DCL_Features(false, true, [])
	DictionaryLayer_Sync()
	AssertEqual(1, _DLL_Turns(World))
	_DLL_Logged(World, [
		"[DEBUG] [Dictionary] Settings: autocorrect=0 completion=1 languages= disabled_apps=0.",
		"[START] [Dictionary] Loading the dictionaries: none.",
		"[SUCCESS] [Dictionary] Dictionaries loaded (none) in 0 ms."], "no language")
	DictionaryLayer_Shutdown()
	_DLL_Logged(World, ["[INFO] [Dictionary] Dictionary layer shut down."], "end")
	DictionaryLayer_Shutdown()
	_DLL_Logged(World, [], "a layer that is gone")
}
Test("dictionary log: a whole life is written step by step (dictionary-autocorrect)",
	_DLL_With.Bind(TestDictionaryLog_Life))

; Each change of plan counts once: a turn armed for an older plan does nothing.
TestDictionaryLog_Plans(World) {
	global _DictionaryLayer, Features
	Use(Languages, Autocorrect := true) {
		Features := _DCL_Features(Autocorrect, false, Languages)
		DictionaryLayer_Sync()
	}
	DictionaryLayer_Init(World.dir)
	Layer := _DictionaryLayer
	AssertEqual(0, Layer.Offer)
	First := Layer.Generation
	Use(["fr"])
	AssertEqual(First + 1, Layer.Generation, "a load")
	_DLL_Turns(World)
	Use(["en"])
	AssertEqual(First + 2, Layer.Generation, "another load")
	Use(["fr"])
	AssertEqual(First + 3, Layer.Generation, "a load no longer wanted")
	Use(["en"])
	Pending := Layer.Job
	Armed := World.armed[World.armed.Length]
	DictionaryLayer_Shutdown()
	AssertEqual(First + 5, Layer.Generation, "the end of the layer")
	Armed.fn.Call()
	AssertEqual(0, Pending.Engine, "a turn armed before the end loads nothing")
}
Test("dictionary log: a turn of an older plan loads nothing (dictionary-autocorrect)",
	_DLL_With.Bind(TestDictionaryLog_Plans))

TestDictionaryLog_Refusals(World) {
	global Features
	AssertEqual("The dictionary layer is not initialized.", _DLL_Message(DictionaryLayer_Sync))
	DictionaryLayer_Init(World.dir)
	AssertEqual("The dictionary layer is already initialized.", _DLL_Message(() => DictionaryLayer_Init(World.dir)))
	World.probe.Lines := []
	DictionaryLayer_BootStart()
	_DLL_Logged(World, ["[ERROR] [Dictionary] The dictionary layer could not start: The dictionary layer is already initialized.."],
		"a failed start")
	FileDelete(World.dir . "\dictionaries\fr.txt")
	DictionaryLayer_Sync()
	World.probe.Lines := []
	_DLL_Turns(World)
	AssertEqual(1, World.probe.Lines.Length)
	AssertContains(World.probe.Lines[1], "[ERROR] [Dictionary] Loading the dictionaries failed: ")
	World.probe.Lines := []
	Path := ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES
	Features := _DCL_Features(true, true, "fr")
	_DictionaryLayer_List(Path)
	_DLL_Logged(World, ["[WARNING] [Dictionary] " . Path . " is not a list of names — read as its default."], "outdated")
	Features := Map()
	AssertEqual("The setting " . Path . " is not in the feature tree.", _DLL_Message(() => _DictionaryLayer_List(Path)))
}
Test("dictionary log: each refusal has its words (dictionary-autocorrect)",
	_DLL_With.Bind(TestDictionaryLog_Refusals))





; ==============================
; ==============================
; ======= 2/ Corrections =======
; ==============================
; ==============================

_DLL_Loaded(World) {
	DictionaryLayer_Init(World.dir)
	DictionaryLayer_Sync()
	_DLL_Turns(World)
	DictionaryLayer_ConfigureProbes(() => false, () => "winword.exe", (Token) => true)
	World.probe.Lines := []
}

TestDictionaryLog_Answers(World) {
	global _DictionaryLayer, LOGGER_MIN_LEVEL
	Timed := []
	Answers() {
		_DLL_Loaded(World)
		World.seams.Stub(HotPath_Now, () => 77)
		World.seams.Stub(HotPath_LogIfSlow, (Label, Started, Detail) => Timed.Push(Label . "|" . Started . "|" . Detail))
		AssertTrue(IsObject(_DCG_Correct("tres ")))
		_DLL_Logged(World, ["[DEBUG] [Dictionary] Correction (accent, fr) of a 4-letter word."], "a correction")
		AssertEqual("", _DCG_Correct("bonjour "))
		AssertEqual(1, World.probe.Lines.Length)
		Assert(RegExMatch(World.probe.Lines[1], "\[DEBUG\] \[Dictionary\] No correction for a 7-letter word: \w+\.$"),
			World.probe.Lines[1])
		World.probe.Lines := []
		AssertTrue(_DCG_Offer("bonj") is Array)
		_DLL_Logged(World, [], "a word being typed is never logged")
		; A word of exactly the shortest length is corrected.
		_DictionaryLayer.Constants["correction"]["min_word_length"] := 4
		AssertTrue(IsObject(_DCG_Correct("tres ")))
		_DictionaryLayer.Constants["correction"]["min_word_length"] := 5
		AssertEqual("", _DCG_Correct("tres "))
	}
	_DLL_Gate(Answers)
	AssertEqual("Dictionary.Correct|77|letters=4", Timed[1], "the slow answers are named")
	AssertEqual("Dictionary.Correct|77|letters=7", Timed[2])
	AssertEqual("Dictionary.Complete|77|letters=4", Timed[3])
}

; Runs Body with the hotstring globals the two questions read, then puts them back.
_DLL_Gate(Body) {
	global HSE_PrivateAncestry, _PrefixVisibleFireDecisions, UI_LLM_HINT_ACCEPT_KEY, HSE_WORD_TERMINATORS
	Saved := [HSE_PrivateAncestry, _PrefixVisibleFireDecisions, UI_LLM_HINT_ACCEPT_KEY, HSE_WORD_TERMINATORS]
	try {
		HSE_TestReset()
		HSE_PrivateAncestry := "", _PrefixVisibleFireDecisions := [], UI_LLM_HINT_ACCEPT_KEY := "tab"
		Body.Call()
	} finally {
		HSE_PrivateAncestry := Saved[1], _PrefixVisibleFireDecisions := Saved[2]
		UI_LLM_HINT_ACCEPT_KEY := Saved[3], HSE_WORD_TERMINATORS := Saved[4]
		HSE_TestReset()
	}
}
Test("dictionary log: an answer names its length, never its word (dictionary-autocorrect)",
	_DLL_With.Bind(TestDictionaryLog_Answers))

TestDictionaryLog_Admission(World) {
	global HSE_WORD_TERMINATORS, _DictionaryLayer, _LC_Settings
	Check() {
		_DLL_Loaded(World)
		HSE_WORD_TERMINATORS := " J"
		AssertTrue(IsObject(_DCG_Correct("tresJ", "J")), "a letter chosen as an end character ends the word")
		AssertEqual("", _DCG_Correct("tresj", "j"), "its other case is a letter like another")
		; A typed language that is not loaded yet is asked for once.
		_LC_Settings := _DCL_Typed(["en"])
		AssertEqual("", _DCG_Correct("tres "))
		AssertEqual(1, World.armed.Length)
		AssertEqual(1, World.armed[1].ms)
		AssertEqual(DictionaryLayer_Sync, World.armed[1].fn)
		World.armed := []
		DictionaryLayer_Sync()
		AssertEqual(1, World.armed.Length)
		AssertEqual("", _DCG_Correct("tres "))
		AssertEqual(1, World.armed.Length, "not again while it loads")
		_DLL_Turns(World)
		AssertTrue(IsObject(_DCG_Correct("tres ")))
		World.seams.Stub(LLM_TooltipOwnsSurface, () => true)
		AssertEqual("", _DCG_Offer("bonj"), "a prediction on screen wins over a completion")
	}
	_DLL_Gate(Check)
}
Test("dictionary log: a missing dictionary is asked for once (dictionary-autocorrect)",
	_DLL_With.Bind(TestDictionaryLog_Admission))





; ================================
; ================================
; ======= 3/ Settings rows =======
; ================================
; ================================

TestDictionaryLog_Rows(World) {
	global Features
	Redraws := [], Applied := [], Answer := true, Written := []
	Write(Tree, Path, Value) {
		Written.Push([Tree, Path, Value])
		return Answer
	}
	World.seams.Stub(WriteFeatureV2, Write)
	World.seams.Stub(RebuildTrayMenu, (*) => Redraws.Push(1))
	World.seams.Stub(_DictionaryLayer_ApplyWritten, () => Applied.Push(1))
	Toggle := ConfigKey.HOTSTRINGS_DICTIONARY_COMPLETION, List := ConfigKey.HOTSTRINGS_DICTIONARY_DISABLED_APPS
	for Row in [[false, "on"], [true, "off"]] {
		Features := _DCL_Features(false, Row[1])
		Result := DictionaryLayer_ToggleFeature(Toggle)
		AssertTrue(Result.handled == true && Result.ok == true)
		_DLL_Logged(World, ["[INFO] [Dictionary] " . Toggle . " set to " . Row[2] . "."], "switched " . Row[2])
		AssertEqual(!Row[1], Written[A_Index][3])
		AssertEqual(Features, Written[A_Index][1])
	}
	AssertEqual(true, DictionaryLayer_WriteList(List, ["a.exe"]))
	_DLL_Logged(World, ["[INFO] [Dictionary] " . List . " updated."], "list")
	AssertTrue(Redraws.Length == 3 && Applied.Length == 3)
	; Only the writer's own true is a written setting.
	for Value in [false, "1", 2, ""] {
		Answer := Value
		Result := DictionaryLayer_ToggleFeature(Toggle)
		AssertTrue(Result.handled == true && Result.ok == false)
		AssertEqual(false, DictionaryLayer_WriteList(List, []))
	}
	_DLL_Logged(World, [], "a refused write claims nothing")
	AssertTrue(Redraws.Length == 3 && Applied.Length == 3, "nor applies anything")
	AssertEqual("Not a dictionary switch: " . List, _DLL_Message(() => DictionaryLayer_ToggleFeature(List)))
	AssertEqual("Not a dictionary list setting: " . Toggle, _DLL_Message(() => DictionaryLayer_WriteList(Toggle, [])))
}
Test("dictionary log: a settings row claims only what was written (dictionary-autocorrect)",
	_DLL_With.Bind(TestDictionaryLog_Rows))

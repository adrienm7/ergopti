; tests/unit/dictionary/test_dictionary_layer_gaps.ahk

; ==============================================================================
; MODULE: Dictionary Layer Lifecycle and Settings (dictionary-autocorrect)
; DESCRIPTION:
; What dictionary/engine/layer.ahk loads, reloads and releases as the settings
; and the typed languages change, what it reads from a setting of the wrong
; shape, and what a menu row writes. The dictionaries are two small ones under
; TestLongTemp(), and the load turns are run one by one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk

; The French words of the fixture; the English file holds one word of its own.
_DCL_WriteData(Dir) {
	DirCreate(Dir . "\dictionaries")
	Write(Name, Text) => FileAppend(Text, Dir . "\" . Name, "UTF-8-RAW")
	Write("charset.txt", "a A a`nb B b`nh H h`ne E e`né É e`nj J j`nl L l`nn N n`no O o`nr R r`ns S s`nt T t`n"
		. "u U u`nz Z z`n")
	Write("keyboard_neighbours.txt", "a z`n")
	Write("excluded_apps.json", '{"apps":[{"id":"t","windows":["cmd.exe"],"macos":[],"linux":[]}]}')
	Write("constants.toml", "[correction]`nmin_word_length = 3`nmin_edit_word_length = 4`n"
		. "min_candidate_zipf10 = 30`nedit_margin_zipf10 = 10`ncost_adjacent_substitution = 5`n"
		. "cost_transposition = 5`ncost_doubled_letter = 5`ncost_other_edit = 15`ncost_unfinished = 15`n[completion]`n"
		. "min_prefix_length = 3`nmin_extra_letters = 2`nmin_zipf10 = 30`n"
		. '[ledger]' . "`n" . 'category = "autocorrection"' . "`n" . 'correction_section = "dictionary"' . "`n"
		. 'completion_section = "dictionary_completion"' . "`n" . 'accept_label_key = "ui_typing.key_tab"' . "`n"
		. '[words]' . "`n" . 'strength = "normal"' . "`n" . '[words.files]' . "`n" . 'charset = "charset.txt"' . "`n"
		. "[build]`ncompletion_bucket_length = 3`n")
	Write("dictionaries\sources.json", '[{"language":"fr"},{"language":"en"}]')
	Write("dictionaries\fr.txt", "@format 1`n@language fr`n@alphabet abehjlnorstuzé`n@count 3`n@frequent`n"
		. "60`tbonjour trés`n@lexicon`n@accents`ntres`ttrés`n@completions`nbon`tbonjour`tbonjour`n@end`n")
	Write("dictionaries\en.txt", "@format 1`n@language en`n@alphabet abehjlnorstuz`n@count 1`n@frequent`n"
		. "50`thello`n@end`n")
}

_DCL_Typed(Languages := [], Apps := Map()) {
	return Map("languages", Languages, "apps", Apps, "disabled", [], "disabled_set", Map())
}

_DCL_Features(Correct := "auto", Completion := true, Languages := ["fr"], Disabled := []) {
	return Map("hotstrings", Map("dictionary", Map("correct", Correct, "correct_send", true, "grammar", true,
		"completion", Completion, "learn", true, "learn_times", 2, "learn_next", true, "words_bold", "normal", "words_mild", false,
		"languages", Languages, "disabled_apps", Disabled)))
}

; Runs Body with no layer, a temporary data folder and its own settings, with
; the timers held so a load turn runs only when Body runs it.
_DCL_With(Body) {
	global _DictionaryLayer, Features, _LC_Settings
	Saved := { Layer: _DictionaryLayer, Features: Features, Languages: _LC_Settings }
	Dir := TestLongTemp() . "\dct_layer_" . A_TickCount
	_DCL_WriteData(Dir)
	Previous := Critical("On")
	try {
		_DictionaryLayer := 0
		Features := _DCL_Features()
		_LC_Settings := _DCL_Typed()
		Body.Call(Dir)
	} finally {
		DictionaryLayer_Shutdown()
		_DictionaryLayer := Saved.Layer
		Features := Saved.Features
		_LC_Settings := Saved.Languages
		Critical(Previous)
		DirDelete(Dir, true)
	}
}

; Runs every pending load turn; returns how many ran.
_DCL_Load() {
	global _DictionaryLayer
	Turns := 0
	while IsObject(_DictionaryLayer.Job) && Turns < 10 {
		_DictionaryLayer_LoadStep(_DictionaryLayer, _DictionaryLayer.Generation)
		Turns += 1
	}
	return Turns
}

; The log lines Body writes, as one text.
_DCL_Log(Body) {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try
		Body.Call()
	finally LoggerClearTestSink()
	Out := ""
	for Line in Lines
		Out .= Line . "`n"
	return Out
}

TestDictionaryLayerSettings_Init() {
	Check(Dir) {
		global _DictionaryLayer, _SharedDir
		AssertThrows(() => DictionaryLayer_ConfigureProbes(() => false, () => ""), "no probes before Init")
		AssertThrows(() => DictionaryLayer_UseEngine({}), "no engine before Init")
		DictionaryLayer_Shutdown()
		DictionaryLayer_Init(Dir)
		Layer := _DictionaryLayer
		AssertEqual(Dir, Layer.DataDir)
		AssertEqual("en, fr", _DictionaryLayer_Join(Layer.Available))
		AssertTrue(Layer.Engine == 0 && Layer.Job == 0 && Layer.Words == 0, "nothing is loaded")
		AssertTrue(Layer.Choices.Correct == "auto" && Layer.Choices.Completion, "the settings are read at once")
		AssertTrue(Layer.Excluded.Call("cmd.exe") ? true : false)
		AssertEqual(3, Layer.Constants["correction"]["min_word_length"])
		DictionaryLayer_Shutdown()
		DictionaryLayer_Init()
		AssertEqual(_SharedDir . "\dictionary\data", _DictionaryLayer.DataDir, "the bundled dictionaries")
	}
	_DCL_With(Check)
}
Test("dictionary layer: it starts empty over the folder it is given (dictionary-autocorrect)",
	TestDictionaryLayerSettings_Init)

TestDictionaryLayerSettings_Load() {
	Check(Dir) {
		global _DictionaryLayer, Features
		Features := _DCL_Features("auto", false, ["fr"], ["WinWord.EXE"])
		DictionaryLayer_Init(Dir)
		_DictionaryLayer.Offer := {}
		DictionaryLayer_Sync()
		Layer := _DictionaryLayer
		AssertTrue(Layer.Choices.Correct == "auto" && !Layer.Choices.Completion)
		AssertTrue(Layer.DisabledApps.Has("winword.exe") && Layer.DisabledApps.Count == 1)
		AssertEqual(0, Layer.Offer, "a change of settings retires the offer")
		AssertEqual("fr", _DictionaryLayer_Join(Layer.Job.Languages))
		Generation := Layer.Generation
		DictionaryLayer_Sync()
		AssertEqual(Generation, Layer.Generation, "the same languages keep the running load")
		_DictionaryLayer_LoadStep(Layer, Generation - 1)
		AssertFalse(IsObject(Layer.Job.Engine), "a stale turn does nothing")
		AssertEqual(2, _DCL_Load(), "the shared files, then one language a turn")
		AssertEqual("fr", _DictionaryLayer_Join(Layer.Loaded))
		AssertTrue(Layer.Engine.Dicts.Count == 1 && Layer.Engine.Dicts.Has("fr"))
		Engine := Layer.Engine
		DictionaryLayer_Sync()
		AssertTrue(Layer.Engine == Engine && Layer.Job == 0, "nothing is loaded twice")
		_DictionaryLayer_LoadStep(Layer, Layer.Generation)
		AssertTrue(Layer.Engine == Engine, "a turn with no job does nothing")
	}
	_DCL_With(Check)
}
Test("dictionary layer: the settings load the chosen dictionary once (dictionary-autocorrect)",
	TestDictionaryLayerSettings_Load)

TestDictionaryLayerSettings_ReloadAndRelease() {
	Check(Dir) {
		global _DictionaryLayer, Features, _LC_Settings
		Features := _DCL_Features("off", true, [])
		DictionaryLayer_Init(Dir)
		DictionaryLayer_Sync()
		Layer := _DictionaryLayer
		AssertEqual(1, _DCL_Load(), "no language still loads the shared files")
		AssertTrue(IsObject(Layer.Engine) && Layer.Engine.Dicts.Count == 0 && Layer.Loaded.Length == 0)
		_LC_Settings := _DCL_Typed(["fr", "es"], Map("notepad.exe", ["en"]))
		DictionaryLayer_Sync()
		AssertEqual("en, fr", _DictionaryLayer_Join(Layer.Job.Languages),
			"the typed languages, global and per application, that have a dictionary")
		AssertEqual(3, _DCL_Load())
		AssertEqual("en, fr", _DictionaryLayer_Join(Layer.Loaded))
		Generation := Layer.Generation
		Features := _DCL_Features("off", false)
		DictionaryLayer_Sync()
		AssertTrue(Layer.Engine == 0 && Layer.Job == 0 && Layer.Loaded.Length == 0, "both off release everything")
		AssertEqual(Generation + 1, Layer.Generation)
		DictionaryLayer_Sync()
		AssertEqual(Generation + 1, Layer.Generation, "nothing left to release")
		Features := _DCL_Features("auto", false)
		DictionaryLayer_Sync()
		Pending := Layer.Generation
		Features := _DCL_Features("off", false)
		DictionaryLayer_Sync()
		AssertTrue(Layer.Job == 0 && Layer.Generation == Pending + 1, "a running load is dropped too")
	}
	_DCL_With(Check)
}
Test("dictionary layer: typed languages reload it and both switches off release it (dictionary-autocorrect)",
	TestDictionaryLayerSettings_ReloadAndRelease)

TestDictionaryLayerSettings_LoadFailure() {
	Check(Dir) {
		global _DictionaryLayer
		DictionaryLayer_Init(Dir)
		FileDelete(Dir . "\dictionaries\fr.txt")
		DictionaryLayer_Sync()
		Log := _DCL_Log(() => _DCL_Load())
		AssertContains(Log, "Loading the dictionaries failed: Dictionary file missing: ")
		AssertTrue(_DictionaryLayer.Job == 0 && _DictionaryLayer.Engine == 0, "nothing half loaded is published")
	}
	_DCL_With(Check)
}
Test("dictionary layer: a dictionary that cannot load publishes nothing (dictionary-autocorrect)",
	TestDictionaryLayerSettings_LoadFailure)

TestDictionaryLayerSettings_BootAndUseEngine() {
	Check(Dir) {
		global _DictionaryLayer, _SharedDir
		Saved := _SharedDir
		try {
			_SharedDir := Dir . "\absent"
			Log := _DCL_Log(DictionaryLayer_BootStart)
			AssertContains(Log, "The dictionary layer could not start: ")
			AssertEqual(0, _DictionaryLayer)
			DirCreate(Dir . "\shared\dictionary")
			_DCL_WriteData(Dir . "\shared\dictionary\data")
			_SharedDir := Dir . "\shared"
			; These constants hold no [learned] table: the learned words cannot start.
			AssertContains(_DCL_Log(DictionaryLayer_BootStart), "The learned words could not start: ")
			AssertEqual("fr", _DictionaryLayer_Join(_DictionaryLayer.Job.Languages), "the boot syncs the settings")
		} finally _SharedDir := Saved
		Engine := Dictionary_New(Dir, ["fr", "en"], _DictionaryLayer.Constants)
		Generation := _DictionaryLayer.Generation
		DictionaryLayer_UseEngine(Engine)
		AssertTrue(_DictionaryLayer.Engine == Engine && _DictionaryLayer.Job == 0)
		AssertEqual(Generation + 1, _DictionaryLayer.Generation, "a pending load turn is retired")
		AssertEqual("en, fr", _DictionaryLayer_Join(_DictionaryLayer.Loaded))
	}
	_DCL_With(Check)
}
Test("dictionary layer: the boot start creates and syncs it, or logs why not (dictionary-autocorrect)",
	TestDictionaryLayerSettings_BootAndUseEngine)

TestDictionaryLayerSettings_Shapes() {
	Check(Dir) {
		global Features
		Read(Path) => _DictionaryLayer_Join(DictionaryChoices_Value(Path))
		for Value in ["en", [""], ["en", 3], Map()] {
			Features := _DCL_Features("auto", true, Value, Value)
			Log := _DCL_Log(() => AssertEqual("fr", Read(ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES)))
			AssertContains(Log, "holds a value it does not admit — read as its default.")
			AssertEqual("", Read(ConfigKey.HOTSTRINGS_DICTIONARY_DISABLED_APPS))
		}
		Features := _DCL_Features("auto", true, ["en", "fr"])
		AssertEqual("en, fr", Read(ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES))
		Features := Map()
		AssertThrows(() => Read(ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES), "a missing setting is refused")
	}
	_DCL_With(Check)
}
Test("dictionary layer: a list setting of another shape reads as its default (dictionary-autocorrect)",
	TestDictionaryLayerSettings_Shapes)

; Runs Body with the tray already being rebuilt, so a rebuild request is only
; counted, and with a temporary config.toml.
_DCL_WithWrites(Dir, Body) {
	global ConfigurationFile, _TrayRootActive, _TrayRootRequestedGeneration, _TrayRootLatestAuthorizeFn
	global _TrayRootLatestWorkerFn, _TrayRootLatestCallerLlm, _TrayRootRetryGeneration
	global _TrayRootAutomaticRetryCount
	Saved := [ConfigurationFile, _TrayRootActive, _TrayRootRequestedGeneration, _TrayRootLatestAuthorizeFn,
		_TrayRootLatestWorkerFn, _TrayRootLatestCallerLlm, _TrayRootRetryGeneration, _TrayRootAutomaticRetryCount]
	ConfigurationFile := Dir . "\config.toml"
	; The writer only takes a config.toml that completed its startup.
	FileAppend("_meta.schema_version = " . ConfigMigrateCurrentVersion() . "`n", ConfigurationFile, "UTF-8-RAW")
	AssertEqual("current", ConfigMigrateBoot(ConfigurationFile)["status"])
	_TrayRootActive := true
	try
		Body.Call()
	finally {
		ConfigurationFile := Saved[1], _TrayRootActive := Saved[2], _TrayRootRequestedGeneration := Saved[3]
		_TrayRootLatestAuthorizeFn := Saved[4], _TrayRootLatestWorkerFn := Saved[5]
		_TrayRootLatestCallerLlm := Saved[6], _TrayRootRetryGeneration := Saved[7]
		_TrayRootAutomaticRetryCount := Saved[8]
	}
}

TestDictionaryLayerSettings_Toggle() {
	Check(Dir) {
		global _DictionaryLayer, Features, _TrayRootRequestedGeneration
		Path := ConfigKey.HOTSTRINGS_DICTIONARY_COMPLETION
		Toggle() {
			global _DictionaryLayer, Features, _TrayRootRequestedGeneration
			Features := _DCL_Features("off", false)
			DictionaryLayer_Init(Dir)
			Redraws := _TrayRootRequestedGeneration
			Result := DictionaryLayer_ToggleFeature(Path)
			AssertTrue(Result.handled && Result.ok)
			AssertTrue(Features["hotstrings"]["dictionary"]["completion"] == true)
			AssertEqual("off", Features["hotstrings"]["dictionary"]["correct"], "the other settings stay")
			AssertContains(FileRead(Dir . "\config.toml", "UTF-8"), "completion = true")
			AssertTrue(_DictionaryLayer.Choices.Completion && IsObject(_DictionaryLayer.Job), "applied at once")
			AssertEqual(Redraws + 1, _TrayRootRequestedGeneration, "the menu is redrawn")
			AssertTrue(DictionaryLayer_ToggleFeature(Path).ok)
			AssertFalse(Features["hotstrings"]["dictionary"]["completion"] ? true : false)
			AssertTrue(!_DictionaryLayer.Choices.Completion && _DictionaryLayer.Job == 0)
			AssertTrue(_DictionaryLayer.Choices.Learn && DictionaryLayer_ToggleFeature(ConfigKey.HOTSTRINGS_DICTIONARY_LEARN).ok)
			AssertFalse(_DictionaryLayer.Choices.Learn, "the learning switch applies at once too")
			Features := Map()
			Redraws := _TrayRootRequestedGeneration
			AssertThrows(() => DictionaryLayer_ToggleFeature(Path), "a switch nobody saved is not guessed")
			AssertEqual(Redraws, _TrayRootRequestedGeneration)
		}
		_DCL_WithWrites(Dir, Toggle)
		AssertThrows(() => DictionaryLayer_ToggleFeature(ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES),
			"a list is not a switch")
	}
	_DCL_With(Check)
}
Test("dictionary layer: a switch row writes, applies and redraws (dictionary-autocorrect)",
	TestDictionaryLayerSettings_Toggle)

TestDictionaryLayerSettings_PausedToggle() {
	Check(Dir) {
		global Features
		Suspend(true)
		try {
			Log := _DCL_Log(() => (
				Result := DictionaryLayer_ToggleFeature(ConfigKey.HOTSTRINGS_DICTIONARY_COMPLETION),
				AssertTrue(Result.handled && !Result.ok && Result.paused)))
		} finally Suspend(false)
		AssertContains(Log, "The dictionary switch was refused while paused.")
		AssertTrue(Features["hotstrings"]["dictionary"]["completion"] == true, "nothing changed")
	}
	_DCL_With(Check)
}
Test("dictionary layer: a switch is refused while paused (dictionary-autocorrect)",
	TestDictionaryLayerSettings_PausedToggle)

TestDictionaryLayerSettings_Write() {
	Check(Dir) {
		Path := ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES
		Write() {
			global _DictionaryLayer, Features, _TrayRootRequestedGeneration
			Redraws := _TrayRootRequestedGeneration
			Log := _DCL_Log(() => AssertTrue(DictionaryLayer_WriteSetting(Path, ["en"])))
			AssertContains(Log, "The dictionary layer is not running; the setting applies at the next start.")
			AssertEqual("en", _DictionaryLayer_Join(Features["hotstrings"]["dictionary"]["languages"]))
			AssertEqual(Redraws + 1, _TrayRootRequestedGeneration)
			DictionaryLayer_Init(Dir)
			AssertTrue(DictionaryLayer_WriteSetting(ConfigKey.HOTSTRINGS_DICTIONARY_DISABLED_APPS, ["a.exe"]))
			AssertTrue(_DictionaryLayer.DisabledApps.Has("a.exe"), "a running layer takes it at once")
			AssertTrue(DictionaryLayer_WriteSetting(ConfigKey.HOTSTRINGS_DICTIONARY_CORRECT, "offer"))
			AssertEqual("offer", _DictionaryLayer.Choices.Correct, "a choice too")
			AssertTrue(DictionaryLayer_WriteSetting(ConfigKey.HOTSTRINGS_DICTIONARY_LEARN_TIMES, 3))
			AssertEqual(3, _DictionaryLayer.Choices.LearnTimes)
			Features := Map()
			Redraws := _TrayRootRequestedGeneration
			AssertFalse(DictionaryLayer_WriteSetting(Path, ["fr"]), "a refused write is reported")
			AssertEqual(Redraws, _TrayRootRequestedGeneration)
		}
		_DCL_WithWrites(Dir, Write)
		for Row in [[ConfigKey.HOTSTRINGS_DICTIONARY_COMPLETION, []], [ConfigKey.HOTSTRINGS_DICTIONARY_CORRECT, "always"],
				[ConfigKey.HOTSTRINGS_DICTIONARY_LEARN_TIMES, 0], [ConfigKey.HOTSTRINGS_TYPOGRAPHY . ".enabled", true]] {
			Refused := Row
			AssertThrows(() => DictionaryLayer_WriteSetting(Refused*), Refused[1] . " refuses this value here")
		}
	}
	_DCL_With(Check)
}
Test("dictionary layer: a row writes and applies its setting (dictionary-autocorrect)",
	TestDictionaryLayerSettings_Write)

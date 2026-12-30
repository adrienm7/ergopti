; tests/unit/dictionary/test_dictionary_layer_gaps.ahk

; ==============================================================================
; MODULE: Dictionary Layer Lifecycle and Settings (dictionary-autocorrect)
; DESCRIPTION:
; How dictionary/engine/layer.ahk has the words follow the settings and the typed
; languages and lets them go, what it reads from a setting of the wrong shape,
; and what a menu row writes. Its data is a small folder under TestLongTemp().
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk

; The two files the layer reads itself, and those the word engine is told of.
_DCL_WriteData(Dir) {
	DirCreate(Dir)
	Write(Name, Text) => FileAppend(Text, Dir . "\" . Name, "UTF-8-RAW")
	Write("excluded_apps.json", '{"apps":[{"id":"t","windows":["cmd.exe"],"macos":[],"linux":[]}]}')
	Write("word_downloads.json", '{"languages":[{"code":"en"},{"code":"fr"}]}')
	Write("constants.toml", '[ledger]' . "`n" . 'category = "autocorrection"' . "`n"
		. 'correction_section = "dictionary"' . "`n" . 'completion_section = "dictionary_completion"' . "`n"
		. '[words]' . "`n" . 'strength = "normal"' . "`n" . '[words.files]' . "`n" . 'charset = "charset.txt"' . "`n")
}

_DCL_Typed(Languages := [], Apps := Map()) {
	return Map("languages", Languages, "apps", Apps, "disabled", [], "disabled_set", Map())
}

_DCL_Features(Correct := "auto", Completion := true, Languages := ["fr"], Disabled := []) {
	return Map("hotstrings", Map("dictionary", Map("correct", Correct, "correct_send", true, "grammar", true,
		"completion", Completion, "learn", true, "learn_times", 2, "learn_next", true, "words_bold", "normal", "words_mild", false,
		"languages", Languages, "disabled_apps", Disabled)))
}

; Runs Body with no layer, a temporary data folder and its own settings.
_DCL_With(Body) {
	global _DictionaryLayer, Features, _LC_Settings
	Saved := { Layer: _DictionaryLayer, Features: Features, Languages: _LC_Settings }
	Dir := TestLongTemp() . "\dct_layer_" . A_TickCount
	_DCL_WriteData(Dir)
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
		DirDelete(Dir, true)
	}
}

; The layer over Dir, following words a test reads.
_DCL_Start(Dir) {
	DictionaryLayer_Init(Dir)
	Trial := _DLT_Trial()
	DictionaryLayer_UseWords(_DLT_Words(Trial))
	return Trial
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
		AssertThrows(() => DictionaryLayer_UseWords({}), "no words before Init")
		DictionaryLayer_Shutdown()
		DictionaryLayer_Init(Dir)
		Layer := _DictionaryLayer
		AssertEqual(Dir, Layer.DataDir)
		AssertEqual(0, Layer.Words, "nothing is loaded")
		AssertTrue(Layer.Choices.Correct == "auto" && Layer.Choices.Completion, "the settings are read at once")
		AssertTrue(Layer.Excluded.Call("cmd.exe") ? true : false)
		AssertEqual("normal", Layer.Constants["words"]["strength"])
		State := DictionaryLayer_WordsWaiting()
		AssertEqual(0, State.Coming.Length + State.Missing.Length, "nothing waits for words")
		DictionaryLayer_Shutdown()
		DictionaryLayer_Init()
		AssertEqual(_SharedDir . "\dictionary\data", _DictionaryLayer.DataDir, "the bundled data")
	}
	_DCL_With(Check)
}
Test("dictionary layer: it starts empty over the folder it is given (dictionary-autocorrect)",
	TestDictionaryLayerSettings_Init)

TestDictionaryLayerSettings_Follows() {
	Check(Dir) {
		global _DictionaryLayer, Features, _LC_Settings
		Features := _DCL_Features("auto", false, ["fr"], ["WinWord.EXE"])
		_LC_Settings := _DCL_Typed(["fr", "es"], Map("notepad.exe", ["en"]))
		Trial := _DCL_Start(Dir)
		_DictionaryLayer.Offer := {}, _DictionaryLayer.Suggested := {}
		DictionaryLayer_Sync()
		Layer := _DictionaryLayer
		AssertTrue(Layer.Choices.Correct == "auto" && !Layer.Choices.Completion && Layer.Choices.Learn)
		AssertTrue(Layer.DisabledApps.Has("winword.exe") && Layer.DisabledApps.Count == 1)
		AssertTrue(Layer.Offer == 0 && Layer.Suggested == 0, "a change of settings retires the offer")
		AssertEqual("fr", _DT_Text(Trial.Followed[1].Languages))
		Lists := Trial.Followed[1].Lists
		AssertEqual("fr,es|en", _DT_Text(Lists[1]) . "|" . _DT_Text(Lists[2]), "the languages typed, everywhere then per application")
		Features := _DCL_Features("off", true, ["fr"], [])
		DictionaryLayer_Sync()
		AssertEqual(2, Trial.Followed.Length, "completion alone keeps the words")
		AssertEqual(0, Layer.DisabledApps.Count, "an application removed from the list is served again")
		AssertEqual(0, Trial.Released)
		Features := _DCL_Features("off", false)
		DictionaryLayer_Sync()
		AssertEqual("2 1", Trial.Followed.Length . " " . Trial.Released, "both off let the words go, learning included")
	}
	_DCL_With(Check)
}
Test("dictionary layer: the words follow the settings, and are let go when both switches are off (dictionary-autocorrect)",
	TestDictionaryLayerSettings_Follows)

TestDictionaryLayerSettings_Boot() {
	Check(Dir) {
		global _DictionaryLayer, _SharedDir, Features
		Features := _DCL_Features("off", false)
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
			AssertTrue(_DictionaryLayer.Words is WordsOwner, "the boot gives it its words")
		} finally _SharedDir := Saved
	}
	_DCL_With(Check)
}
Test("dictionary layer: the boot start creates it with its words, or logs why not (dictionary-autocorrect)",
	TestDictionaryLayerSettings_Boot)

TestDictionaryLayerSettings_Shapes() {
	Check(Dir) {
		global Features
		Read(Path) => _DictionaryLayer_Join(DictionaryChoices_Value(Path))
		for Value in ["en", [""], ["en", 3], Map()] {
			Features := _DCL_Features("auto", true, Value, Value)
			Log := _DCL_Log(() => AssertEqual("system", Read(ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES)))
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
			Trial := _DCL_Start(Dir)
			Redraws := _TrayRootRequestedGeneration
			Result := DictionaryLayer_ToggleFeature(Path)
			AssertTrue(Result.handled && Result.ok)
			AssertTrue(Features["hotstrings"]["dictionary"]["completion"] == true)
			AssertEqual("off", Features["hotstrings"]["dictionary"]["correct"], "the other settings stay")
			AssertContains(FileRead(Dir . "\config.toml", "UTF-8"), "completion = true")
			AssertTrue(_DictionaryLayer.Choices.Completion && Trial.Followed.Length == 1, "applied at once")
			AssertEqual(Redraws + 1, _TrayRootRequestedGeneration, "the menu is redrawn")
			AssertTrue(DictionaryLayer_ToggleFeature(Path).ok)
			AssertFalse(Features["hotstrings"]["dictionary"]["completion"] ? true : false)
			AssertTrue(!_DictionaryLayer.Choices.Completion && Trial.Released == 1)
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

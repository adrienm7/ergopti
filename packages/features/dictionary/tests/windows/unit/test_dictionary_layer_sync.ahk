; tests/unit/dictionary/test_dictionary_layer_sync.ahk

; ==============================================================================
; MODULE: Dictionary Layer Settings Returning to the Loaded Languages
; DESCRIPTION:
; A load queued for other languages outlived a change back to the loaded ones:
; the sync saw a matching engine and returned, so the queued load still replaced
; it with the languages the user had just given up.
; ==============================================================================

#Requires AutoHotkey v2.0

; Writes one setting of the feature tree and returns the value it held.
_DLTS_Set(Path, Value) {
	global Features
	Loc := FeatureDesiredLocateV2(Features, Path)
	Previous := Loc["v2_node"][Loc["key"]]
	Loc["v2_node"][Loc["key"]] := Value
	return Previous
}

TestDictionaryLayer_SyncDropsTheQueuedLoad() {
	global _DictionaryLayer, Features
	SavedLayer := _DictionaryLayer
	SavedFeatures := Features
	Features := ManifestBuildFeaturesMap()
	SavedSwitch := _DLTS_Set(ConfigKey.HOTSTRINGS_DICTIONARY_AUTOCORRECT, true)
	Languages := _DLTS_Set(ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES, ["fr"])
	_DictionaryLayer := 0
	try {
		DictionaryLayer_Init(_DT_DataDir())
		Engine := DictionaryTestEngine()
		DictionaryLayer_UseEngine(Engine)
		_DictionaryLayer.Selected := ["fr"]
		_DictionaryLayer.Loaded := _DictionaryLayer_NeededLanguages(_DictionaryLayer)
		_DictionaryLayer.Job := { Languages: ["en"], Next: 1, Engine: 0, Started: 0 }
		Generation := _DictionaryLayer.Generation

		DictionaryLayer_Sync()

		AssertEqual(0, _DictionaryLayer.Job, "the queued load is dropped")
		AssertTrue(_DictionaryLayer.Generation != Generation, "its armed turn no longer applies")
		AssertTrue(_DictionaryLayer.Engine == Engine, "the loaded engine stays")
	} finally {
		_DictionaryLayer := SavedLayer
		_DLTS_Set(ConfigKey.HOTSTRINGS_DICTIONARY_AUTOCORRECT, SavedSwitch)
		_DLTS_Set(ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES, Languages)
		Features := SavedFeatures
	}
}
Test("dictionary layer: settings back to the loaded languages drop the queued load (dictionary-stale-job)",
	TestDictionaryLayer_SyncDropsTheQueuedLoad)

; apps/ergoptia/src/windows/tests/unit/ai/menu/test_persistence.ahk

; ==============================================================================
; MODULE: LLM Menu Persistence Tests
; DESCRIPTION:
; Guards the tray IA menu against config regressions (menu change not written
; to config.toml on reload). Driven by _shared/ai/data/menu_persistence_contract.json.
;
; Three layers per AHK contract entry:
;   1. Wiring: tray_key appears in ai/ui/menu/persist.ahk (sync or append).
;   2. Sync: Features["llm"] path matches the sample after _LLM_Menu_SyncToFeatures.
;   3. Disk: TOML round-trip via the same collect path SaveFullConfig uses.
;
; Run (from windows/tests): AutoHotkey64.exe /ErrorStdOut run_llm_menu_persistence.ahk
; Schema + static wiring (any OS): python ../../_shared/ai/data/validate_menu_persistence_contract.py
; ==============================================================================






; =============================================
; =============================================
; ======= 1/ Shared test infrastructure =======
; =============================================
; =============================================

_LLM_Persist_ContractPath() {
	return A_ScriptDir . "\..\..\_shared\ai\data\menu_persistence_contract.json"
}

_LLM_Persist_LoadContract() {
	raw := FileRead(_LLM_Persist_ContractPath(), "UTF-8")
	if (raw == "")
		throw Error("menu_persistence_contract.json missing or empty")
	root := JsonParse(raw)
	if !(root is Map) or !root.Has("entries") or !(root["entries"] is Array)
		throw Error("contract JSON must have an entries array")
	return root["entries"]
}

_LLM_Persist_CloneMap(m) {
	clone := Map()
	for k, v in m
		clone[k] := (Type(v) = "Map") ? _LLM_Persist_CloneMap(v) : v
	return clone
}

_LLM_Persist_CloneFeatures(src) {
	out := Map()
	for k, v in src
		out[k] := (Type(v) = "Map") ? _LLM_Persist_CloneMap(v) : v
	return out
}

_LLM_Persist_MakeDefaultTray() {
	return Map(
		"enabled",                    true,
		"backend",                    "ollama",
		"model",                      "Qwen3.5-0.8B",
		"profile_id",                 "basic",
		"n_predictions",              3,
		"auto_profile_for_model",     true,
		"min_words",                  3,
		"max_words",                  15,
		"language",                   "fr",
		"debounce_ms",                500,
		"min_request_interval_ms",    300,
		"ctx_chars",                  500,
		"temperature",                "0.10",
		"instant_on_word_end",        true,
		"after_hotstring",            true,
		"reset_on_nav",               true,
		"disable_url_bars",           true,
		"disable_password_fields",    true,
		"disabled_apps",              [],
		"show_info_bar",              true,
		"streaming",                  true,
		"show_all_at_once",           true,
		"pred_indent",                0,
		"auto_raise_temp",            true,
		"nav_modifiers",              "",
		"val_modifiers",              "alt",
		"api_entry_id",               "api_primary",
		"ollama_port",                11435,
		"inline_autotype",            false,
		"user_profiles",              []
	)
}

; Mirror Ergoptia.ahk _CollectFeatureUpdates (kept local so tests need not
; include the full boot script).
_LLM_Persist_CollectFeatureUpdates(Updates, SectionPath, Node) {
	if (Type(Node) != "Map")
		return
	for Key, Value in Node {
		if (SectionPath == "" and Type(Value) != "Map")
			continue
		Sub := (SectionPath == "") ? Key : SectionPath "." Key
		if (Type(Value) == "Map")
			_LLM_Persist_CollectFeatureUpdates(Updates, Sub, Value)
		else
			Updates.Push({ Section: SectionPath, Key: Key, Value: Value })
	}
}

_LLM_Persist_CollectUpdates() {
	global Features, _LLM_Menu
	Updates := []
	AssertTrue(_LLM_Menu_SyncToFeatures(),
		"the persistence fixture must not continue after feature reconciliation fails")
	; Scope to [llm] only - same keys the tray persists; avoids walking the full
	; Features stub (hotstrings, layout, ...) on every contract round-trip.
	if Features.Has("llm")
		_LLM_Persist_CollectFeatureUpdates(Updates, "llm", Features["llm"])
	AssertTrue(_LLM_Menu_AppendPersistedUpdates(Updates),
		"the persistence fixture must not continue after menu serialization fails")
	return Updates
}

_LLM_Persist_FeaturesGet(pathParts) {
	global Features
	node := Features["llm"]
	for part in pathParts
		node := node[part]
	return node
}

_LLM_Persist_NormalizeTomlValue(raw, entry) {
	if entry.Has("toml_array") && entry["toml_array"] {
		if (raw is Array)
			return raw
		return _LLM_Menu_CoerceIniArray(raw)
	}
	if entry.Has("toml_number") && entry["toml_number"]
		return Float(raw) + 0
	if (raw = true or raw = false)
		return raw
	if (raw == "true")
		return true
	if (raw == "false")
		return false
	if IsNumber(raw)
		return raw
	return String(raw)
}

_LLM_Persist_ValuesEqual(expected, actual, entry) {
	if entry.Has("toml_array") && entry["toml_array"] {
		if (Type(expected) = "String")
			expected := _LLM_Menu_ModifiersStringToArray(expected)
		if (Type(actual) = "String")
			actual := _LLM_Menu_ModifiersStringToArray(actual)
		if !(expected is Array)
			expected := _LLM_Menu_CoerceIniArray(expected)
		if !(actual is Array)
			actual := _LLM_Menu_CoerceIniArray(actual)
		if (expected.Length != actual.Length)
			return false
		loop expected.Length {
			if (expected[A_Index] != actual[A_Index])
				return false
		}
		return true
	}
	if entry.Has("toml_number") && entry["toml_number"]
		return (Abs(Float(expected) - Float(actual)) < 0.0001)
	if (Type(expected) = "String" and IsNumber(actual))
		return (Abs(Float(expected) - Float(actual)) < 0.0001)
	return (expected = actual)
}

_LLM_Persist_ReadTomlEntry(cache, section, key) {
	return IniCacheGet(cache, section, key)
}

_LLM_Persist_PersistSource() {
	return A_ScriptDir . "\..\ai\ui\menu\persist.ahk"
}






; =============================================
; =============================================
; ======= 2/ Meta: sync wiring coverage =======
; =============================================
; =============================================

Test_LLM_Persist_AllTrayKeysAreSynced() {
	body := FileRead(_LLM_Persist_PersistSource(), "UTF-8")
	syncStart := RegExMatch(body, "m)^_LLM_Menu_SyncToFeatures\s*\(")
	appendStart := RegExMatch(body, "m)^_LLM_Menu_AppendPersistedUpdates\s*\(")
	if (syncStart = 0 or appendStart = 0)
		throw Error("persist.ahk missing sync helpers")
	syncBlock := SubStr(body, syncStart, appendStart - syncStart)
	appendEnd := InStr(body, "LLM_Menu_BuildSavedOpts")
	appendBlock := appendEnd > 0
		? SubStr(body, appendStart, appendEnd - appendStart)
		: SubStr(body, appendStart)

	for entry in _LLM_Persist_LoadContract() {
		if !entry.Has("ahk") or !(entry["ahk"] is Map)
			continue
		ahk := entry["ahk"]
		if !ahk.Has("tray_key")
			continue
		trayKey := ahk["tray_key"]
		needle1 := '"' . trayKey . '"'
		needle2 := "['" . trayKey . "']"
		; The persistence owner may name the key through its generated constant, but
		; only a constant whose value is this exact key counts as the key.
		leafName := StrUpper(trayKey)
		needle3 := ConfigLeaf.HasOwnProp(leafName) && ConfigLeaf.%leafName% == trayKey
			? "ConfigLeaf." . leafName : needle1
		inSync := (InStr(syncBlock, needle1) > 0 or InStr(syncBlock, needle2) > 0 or InStr(syncBlock, needle3) > 0)
		inAppend := (InStr(appendBlock, needle1) > 0 or InStr(appendBlock, needle2) > 0 or InStr(appendBlock, needle3) > 0)
		Assert(inSync or inAppend,
			"tray key '" . trayKey . "' (" . entry["id"] . ") must appear in "
			. "_LLM_Menu_SyncToFeatures or _LLM_Menu_AppendPersistedUpdates")
	}
}
Test("LLM persist: every contract tray_key is synced before save",
	Test_LLM_Persist_AllTrayKeysAreSynced)

Test_LLM_Persist_BuildSavedOptsCoversFeatures() {
	global Features
	SavedFeatures := Features
	try {
		Features := _LLM_Persist_CloneFeatures(SavedFeatures)
		Opts := LLM_Menu_BuildSavedOpts()
		for Entry in _LLM_Persist_LoadContract() {
			if !Entry.Has("ahk") or !(Entry["ahk"] is Map)
				continue
			Ahk := Entry["ahk"]
			if !Ahk.Has("features") or !Ahk.Has("tray_key")
				continue
			TrayKey := Ahk["tray_key"]
			AssertTrue(Opts.Has(TrayKey),
				"LLM_Menu_BuildSavedOpts must publish the typed Features value for "
				. TrayKey . " (" . Entry["id"] . ")")
		}
	} finally {
		Features := SavedFeatures
	}
}
Test("LLM persist: BuildSavedOpts loads every Features-backed tray key",
	Test_LLM_Persist_BuildSavedOptsCoversFeatures)






; =============================================
; =============================================
; ======= 3/ Per-entry round-trip tests =======
; =============================================
; =============================================

_LLM_Persist_RunOneEntry(entry, FeaturesBase) {
	global _LLM_Menu, Features
	ahk := entry["ahk"]
	trayKey := ahk["tray_key"]
	sample := ahk["sample"]
	WireSample := ahk.Get("persisted_sample", sample)

	Features := _LLM_Persist_CloneFeatures(FeaturesBase)
	_LLM_Menu := _LLM_Persist_MakeDefaultTray()
	_LLM_Menu[trayKey] := sample

	if ahk.Has("features") {
		_LLM_Menu_SyncToFeatures()
		path := ahk["features"]
		got := _LLM_Persist_FeaturesGet(path)
		if (trayKey = "temperature")
			AssertEqual(Float(sample), Float(got),
				entry["id"] . " Features sync temperature")
		else if (trayKey = "val_modifiers") {
			Assert(_LLM_Persist_ValuesEqual(_LLM_Menu_ModifiersStringToArray(sample), got, ahk),
				entry["id"] . " Features val_modifiers array")
		} else
			AssertEqual(WireSample, got, entry["id"] . " Features sync")
	}

	updates := _LLM_Persist_CollectUpdates()
	found := false
	for u in updates {
		if (u.Section = ahk["section"] and u.Key = ahk["key"]) {
			found := true
			Assert(_LLM_Persist_ValuesEqual(WireSample, u.Value, ahk),
				entry["id"] . " collect update value")
			break
		}
	}
	Assert(found, entry["id"] . " must emit [" . ahk["section"] . "]." . ahk["key"])

	path := A_Temp . "\ergopti_llm_persist_" . entry["id"] . ".toml"
	if FileExist(path)
		FileDelete(path)
	TOML_BatchWrite(path, updates)
	cache := ParseTomlFile(path)
	raw := _LLM_Persist_ReadTomlEntry(cache, ahk["section"], ahk["key"])
	Assert(raw != "_", entry["id"] . " must exist in written TOML")
	Assert(_LLM_Persist_ValuesEqual(WireSample, _LLM_Persist_NormalizeTomlValue(raw, ahk), ahk),
		entry["id"] . " TOML round-trip")

	opts := LLM_Menu_BuildSavedOpts(cache)
	if (trayKey = "temperature")
		AssertEqual(sample, opts[trayKey], entry["id"] . " BuildSavedOpts temperature")
	else if (trayKey = "val_modifiers")
		Assert(_LLM_Persist_ValuesEqual(sample, opts[trayKey], ahk),
			entry["id"] . " BuildSavedOpts val_modifiers")
	else if (trayKey = "disabled_apps") {
		Assert(opts[trayKey].Length = sample.Length, entry["id"] . " disabled_apps length")
	} else
		AssertEqual(sample, opts[trayKey], entry["id"] . " BuildSavedOpts")
}

Test_LLM_Persist_AllAhkContractEntries() {
	global Features
	OldFeatures := Features
	; Reuse the stub Features tree (same shape as production manifest) so this
	; suite stays fast - ManifestBuildFeaturesMap() is already covered elsewhere.
	FeaturesBase := Features
	for entry in _LLM_Persist_LoadContract() {
		if !entry.Has("ahk") or !(entry["ahk"] is Map)
			continue
		_LLM_Persist_RunOneEntry(entry, FeaturesBase)
	}
	Features := OldFeatures
}
Test("LLM persist AHK: all contract entries round-trip", Test_LLM_Persist_AllAhkContractEntries)


_AHK011_PersistenceStoresEffectiveStreaming() {
	global Features
	for Backend, Capable in Map("ollama", true, "api", false) {
		CandidateFeatures := _LLM_Persist_CloneFeatures(Features)
		CandidateMenu := _LLM_Persist_MakeDefaultTray()
		CandidateMenu["backend"] := Backend
		CandidateMenu["streaming"] := true
		AssertTrue(_LLM_Menu_SyncToFeatures(CandidateFeatures, CandidateMenu),
			"the complete menu fixture must be accepted by the real persistence boundary")
		AssertEqual(Capable, CandidateFeatures["llm"]["display"]["streaming"],
			Backend . ": durable Windows configuration records the effective value, "
			. "never a checked-but-unreachable streaming request")
	}
}
Test("AHK-011: persistence stores only effective streaming",
	_AHK011_PersistenceStoresEffectiveStreaming)

Test_LLM_Persist_PredIndentZeroIsNumeric() {
	global _LLM_Menu, Features
	Features := _LLM_Persist_CloneFeatures(Features)
	_LLM_Menu := _LLM_Persist_MakeDefaultTray()
	_LLM_Menu["pred_indent"] := 0
	updates := _LLM_Persist_CollectUpdates()
	body := ""
	for u in updates {
		if (u.Section = "llm.display" and u.Key = "pred_indent") {
			AssertEqual(0, u.Value, "pred_indent collect must stay numeric 0")
			path := A_Temp . "\ergopti_llm_pred_indent_zero.toml"
			TOML_BatchWrite(path, updates)
			cache := ParseTomlFile(path)
			raw := IniCacheGet(cache, "llm.display", "pred_indent")
			AssertEqual(0, raw, "pred_indent=0 must not serialize as false")
			break
		}
	}
	Assert(updates.Length > 0, "pred_indent must appear in collect updates")
}
Test("LLM persist: pred_indent 0 writes numeric zero not false",
	Test_LLM_Persist_PredIndentZeroIsNumeric)

Test_LLM_Persist_ApiEntryIdRoundTrips() {
	global _LLM_Menu, Features
	SavedFeatures := Features
	SavedMenu := _LLM_Menu
	try {
		Features := _LLM_Persist_CloneFeatures(Features)
		_LLM_Menu := _LLM_Persist_MakeDefaultTray()
		_LLM_Menu["api_entry_id"] := "api_secondary"
		Updates := _LLM_Persist_CollectUpdates()
		Found := false
		for Update in Updates {
			if Update.Section == "llm" && Update.Key == "api_entry_id" {
				Found := true
				AssertEqual("api_secondary", Update.Value)
				break
			}
		}
		AssertTrue(Found,
			"the selected remote endpoint must be serialized into config.toml")
		Path := A_Temp . "\ergopti_llm_api_entry_id.toml"
		try FileDelete(Path)
		AssertTrue(TOML_BatchWrite(Path, Updates))
		Opts := LLM_Menu_BuildSavedOpts(ParseTomlFile(Path))
		AssertEqual("api_secondary", Opts["api_entry_id"],
			"the selected remote endpoint must survive a restart")
	} finally {
		Features := SavedFeatures
		_LLM_Menu := SavedMenu
	}
}
Test("LLM persist: active API entry survives config round-trip "
	. "(llm-api-entry-id-roundtrip)",
	Test_LLM_Persist_ApiEntryIdRoundTrips)

Test_LLM_Persist_LosslessCustomProfiles() {
	Profiles := [Map(
		"id", "custom;=é",
		"label", 'French "profile"',
		"system_single", "line 1`nline 2;=é",
		"system_multi", "multi",
		"system_multi_template", "{text}",
		"batch", true
	)]
	Payload := _LLM_Menu_SerializeUserProfiles(Profiles)
	Assert(SubStr(Payload, 1, 3) == "v1:", "custom profile payload must be versioned")
	Decoded := _LLM_Menu_DeserializeUserProfiles(Payload)
	Assert(Decoded is Array, "custom profile payload must decode")
	AssertEqual(1, Decoded.Length)
	AssertEqual(Profiles[1]["id"], Decoded[1]["id"])
	AssertEqual(Profiles[1]["system_single"], Decoded[1]["system_single"])
	AssertEqual(true, Decoded[1]["batch"])
	AssertEqual(false, _LLM_Menu_DeserializeUserProfiles("v1:not-base64"))
}
Test("LLM persist: custom profiles use a lossless versioned codec",
	Test_LLM_Persist_LosslessCustomProfiles)

; The neutral config template writes llm.user_profiles = "", its manifest
; default. Reading it as a damaged payload logged an ERROR at every start of a
; neutral install (full startup smoke, CI run 36768845608).
Test_LLM_Persist_NeutralEmptyUserProfiles() {
	Decoded := _LLM_Menu_DeserializeUserProfiles("")
	Assert(Decoded is Array, "the neutral empty llm.user_profiles must decode")
	AssertEqual(0, Decoded.Length)
	AssertTrue(LLM_Option_TryNormalize("user_profiles", Decoded, &Normalized))
	AssertEqual(0, Normalized.Length)
	AssertEqual(false, _LLM_Menu_DeserializeUserProfiles("legacy text"))
}
Test("LLM persist: the neutral empty user profiles decode to no profile",
	Test_LLM_Persist_NeutralEmptyUserProfiles)

_LLM_Persist_AssertProfilesExact(Expected, Actual, Context) {
	Assert(Expected is Array, Context . " expected profiles must be an Array")
	Assert(Actual is Array, Context . " restored profiles must be an Array")
	AssertEqual(Expected.Length, Actual.Length, Context . " profile count")
	Schema := ["id", "label", "system_single", "system_multi",
		"system_multi_template", "raw_prompt", "batch", "stop_sequences"]
	loop Expected.Length {
		ExpectedProfile := Expected[A_Index]
		ActualProfile := Actual[A_Index]
		Assert(ExpectedProfile is Map, Context . " expected profile must be a Map")
		Assert(ActualProfile is Map, Context . " restored profile must be a Map")
		for Key in Schema {
			AssertEqual(ExpectedProfile.Has(Key), ActualProfile.Has(Key),
				Context . " field presence " . Key)
			if !ExpectedProfile.Has(Key)
				continue
			ExpectedValue := ExpectedProfile[Key]
			ActualValue := ActualProfile[Key]
			if (ExpectedValue is Array) {
				Assert(ActualValue is Array, Context . " " . Key . " must remain an Array")
				AssertEqual(ExpectedValue.Length, ActualValue.Length,
					Context . " " . Key . " length")
				loop ExpectedValue.Length
					AssertEqual(ExpectedValue[A_Index], ActualValue[A_Index],
						Context . " " . Key . " item")
			} else
				AssertEqual(ExpectedValue, ActualValue, Context . " " . Key)
		}
	}
}

_LLM_Persist_ProfileRoundTrip(Path) {
	global _LLM_Menu, _LLM_Menu_Loaded
	Updates := _LLM_Persist_CollectUpdates()
	FoundStore := false
	for Update in Updates {
		if (Update.Section == "llm" && Update.Key == "user_profiles") {
			FoundStore := true
			break
		}
	}
	AssertTrue(FoundStore,
		"the real full collector must emit the canonical custom-profile store")
	AssertTrue(TOML_BatchWrite(Path, Updates),
		"the real TOML writer must commit the custom-profile store")
	SavedOpts := LLM_Menu_BuildSavedOpts(ParseTomlFile(Path))
	AssertTrue(SavedOpts.Has("user_profiles"),
		"the real saved-options loader must reconstruct custom profiles")
	_LLM_Menu := _LLM_Persist_MakeDefaultTray()
	_LLM_Menu_Loaded := false
	AssertTrue(_LLM_Menu_RestoreSavedOptsOnce(SavedOpts),
		"the real boot restore must publish the reconstructed custom profiles")
	return _LLM_Menu["user_profiles"]
}

Test_LLM_Persist_CustomProfileCrudSurvivesRestart() {
	global _LLM_Menu, _LLM_Menu_Loaded, Features
	SavedMenu := _LLM_Menu
	SavedLoaded := _LLM_Menu_Loaded
	SavedFeatures := Features
	Path := A_Temp . "\ergopti_ahk018_custom_profiles.toml"
	try {
		try FileDelete(Path)
		Features := _LLM_Persist_CloneFeatures(SavedFeatures)
		_LLM_Menu := _LLM_Persist_MakeDefaultTray()
		First := Map(
			"id", "user_création_一",
			"label", 'Profil "création"',
			"system_single", "Première ligne`nDeuxième ligne = " . Chr(59) . " 一",
			"system_multi", "Multi ligne`n{context}",
			"system_multi_template", "Produis {n}`nrésultats",
			"raw_prompt", 'RAW "exact"`n{context}',
			"batch", true,
			"stop_sequences", [Chr(96) . Chr(96) . Chr(96), "`n`n",
				" padded ", "終", "終"])
		Second := Map(
			"id", "user_second",
			"label", "Second",
			"system_single", "Prompt second",
			"system_multi", "",
			"batch", false)
		AssertTrue(_LLM_Menu_AddProfileCandidate(_LLM_Menu, First),
			"the production create mutator must accept the first profile")
		AssertTrue(_LLM_Menu_AddProfileCandidate(_LLM_Menu, Second),
			"the production create mutator must accept the second profile")
		Expected := LLM_Menu_DeepClone(_LLM_Menu["user_profiles"])
		Restored := _LLM_Persist_ProfileRoundTrip(Path)
		_LLM_Persist_AssertProfilesExact(Expected, Restored,
			"create then restart")

		AssertTrue(_PromptEdWeb_ApplyProfile(_LLM_Menu, First["id"],
			"Édité", First["batch"], "Prompt édité`nligne 2"),
			"the production edit mutator must find the restored profile")
		Expected := LLM_Menu_DeepClone(_LLM_Menu["user_profiles"])
		Restored := _LLM_Persist_ProfileRoundTrip(Path)
		_LLM_Persist_AssertProfilesExact(Expected, Restored,
			"edit then restart")

		AssertTrue(_LLM_Menu_DeleteProfileCandidate(_LLM_Menu, First["id"]),
			"the production delete mutator must remove the first profile")
		Expected := LLM_Menu_DeepClone(_LLM_Menu["user_profiles"])
		Restored := _LLM_Persist_ProfileRoundTrip(Path)
		_LLM_Persist_AssertProfilesExact(Expected, Restored,
			"delete one then restart")

		AssertTrue(_LLM_Menu_DeleteProfileCandidate(_LLM_Menu, Second["id"]),
			"the production delete mutator must remove the last profile")
		Restored := _LLM_Persist_ProfileRoundTrip(Path)
		AssertEqual(0, Restored.Length,
			"deleting the last custom profile must clear the durable store")
		RawToml := FileRead(Path, "UTF-8")
		Assert(InStr(RawToml, First["id"]) == 0 && InStr(RawToml, Second["id"]) == 0,
			"empty-list persistence must not retain a stale profile payload")

		InvalidUpdates := []
		Invalid := _LLM_Persist_MakeDefaultTray()
		Invalid["user_profiles"] := [First, LLM_Menu_DeepClone(First)]
		AssertFalse(_LLM_Menu_AppendPersistedUpdates(InvalidUpdates, Invalid),
			"duplicate profile ids must fail before durable publication")
		AssertEqual(0, InvalidUpdates.Length,
			"a rejected profile graph must not append a partial update list")
		Incomplete := _LLM_Persist_MakeDefaultTray()
		Incomplete["user_profiles"] := [Map("id", "missing_required_fields")]
		AssertFalse(_LLM_Menu_AppendPersistedUpdates([], Incomplete),
			"missing required profile strings and Boolean must fail closed")
		BuiltinCollision := _LLM_Persist_MakeDefaultTray()
		Colliding := LLM_Menu_DeepClone(Second)
		Colliding["id"] := "raw"
		BuiltinCollision["user_profiles"] := [Colliding]
		AssertFalse(_LLM_Menu_AppendPersistedUpdates([], BuiltinCollision),
			"custom profile ids must never shadow a built-in receipt target")
	} finally {
		try FileDelete(Path)
		_LLM_Menu := SavedMenu
		_LLM_Menu_Loaded := SavedLoaded
		Features := SavedFeatures
	}
}
Test("LLM persist: profile CRUD survives the real restart path "
	. "(ahk-018-profile-durability)",
	Test_LLM_Persist_CustomProfileCrudSurvivesRestart)

Test_LLM_Persist_ProfileStoreWiringIsBidirectional() {
	Collector := _DriverFuncBody("_LLM_Menu_AppendPersistedUpdates")
	Loader := _DriverFuncBody("LLM_Menu_BuildSavedOpts")
	Assert(InStr(Collector, "user_profiles") > 0,
		"the full collector must enumerate the canonical custom-profile store")
	Assert(InStr(Loader, "user_profiles") > 0,
		"the saved-options loader must enumerate the canonical custom-profile store")
	Combined := Collector . Loader
	Count := 0
	Pos := 1
	while Pos := InStr(Combined, '"user_profiles"', true, Pos) {
		Count += 1
		Pos += StrLen('"user_profiles"')
	}
	Assert(Count >= 4,
		"collector and loader must keep a non-vacuous bidirectional profile-store floor")
}
Test("LLM persist: custom-profile store wiring is bidirectional "
	. "(ahk-018-profile-store-class)",
	Test_LLM_Persist_ProfileStoreWiringIsBidirectional)

Test_LLM_Persist_LosslessAppOverrides() {
	Overrides := Map("semi;tool", "advanced", "eq=tool", "basic", "éditeur", "raw")
	Payload := _LLM_Menu_SerializeAppProfileOverrides(Overrides)
	Assert(SubStr(Payload, 1, 3) == "v1:", "override payload must be versioned")
	Decoded := _LLM_Menu_DeserializeAppProfileOverrides(Payload)
	Assert(Decoded is Map, "override payload must decode")
	AssertEqual(3, Decoded.Count)
	AssertEqual("advanced", Decoded["semi;tool"])
	AssertEqual("basic", Decoded["eq=tool"])
	AssertEqual("raw", Decoded["éditeur"])
	; The legacy pairs are refused as on macOS and Linux (no user holds them).
	AssertEqual(false, _LLM_Menu_DeserializeAppProfileOverrides("eq=tool=advanced"))
	AssertEqual(false, _LLM_Menu_DeserializeAppProfileOverrides("dup=raw;dup=basic"))
	AssertEqual(false, _LLM_Menu_DeserializeAppProfileOverrides("broken"))
	AssertEqual(false, _LLM_Menu_DeserializeAppProfileOverrides("good=basic;;late=advanced"),
		"an empty legacy fragment is corruption, not an entry to skip")
	AssertEqual(false, _LLM_Menu_DeserializeAppProfileOverrides("semi;tool=advanced"),
		"an ambiguous semicolon basename must fail as one complete legacy image")
}
Test("LLM persist: app overrides round-trip delimiter and Unicode basenames",
	Test_LLM_Persist_LosslessAppOverrides)

Test_LLM_Persist_AppOverridesTraverseRealFullSave() {
	global Features, _LLM_Menu
	Path := A_Temp . "\ergopti_llm_app_overrides_full_save.toml"
	try {
		try FileDelete(Path)
		CandidateFeatures := ManifestBuildFeaturesMap()
		CandidateMenu := _LLM_Persist_MakeDefaultTray()
		CandidateMenu["onboarding_seen"] := false
		CandidateMenu["app_profile_overrides"] := Map(
			"semi;tool", "advanced", "eq=tool", "basic", "éditeur", "raw")
		Updates := _ConfigCollectFullSaveUpdates(CandidateFeatures, CandidateMenu)
		AssertTrue(TOML_BatchWrite(Path, Updates),
			"the real full-save collector image must reach the canonical TOML writer")
		Cache := ParseTomlFile(Path)
		Opts := LLM_Menu_BuildSavedOpts(Cache)
		AssertTrue(_LLM_Menu_LoadAppProfileOverridesFromCache(Opts, Cache),
			"the boot restore boundary must accept the canonical full-save image")
		AssertTrue(Opts.Has("app_profile_overrides"),
			"the production saved-options loader must restore the serialized override graph")
		Decoded := Opts["app_profile_overrides"]
		AssertEqual(3, Decoded.Count)
		AssertEqual("advanced", Decoded["semi;tool"])
		AssertEqual("basic", Decoded["eq=tool"])
		AssertEqual("raw", Decoded["éditeur"])
	} finally {
		try FileDelete(Path)
	}
}
Test("LLM persist: app overrides traverse the real full-save and boot codecs (AHK-019)",
	Test_LLM_Persist_AppOverridesTraverseRealFullSave)

; The next full save writes what the boot gave the menu, so an override the boot
; leaves behind is erased from the file.
Test_LLM_Persist_BootHandsTheSavedOverridesToTheMenu() {
	global _IniCache, _LLM_Menu_Loaded, _LLM_Menu_InTray
	; The boot sets these; a run of this file alone may reach it first.
	SavedCache := IsSet(_IniCache) ? _IniCache : unset
	SavedLoaded := IsSet(_LLM_Menu_Loaded) ? _LLM_Menu_Loaded : unset
	SavedInTray := IsSet(_LLM_Menu_InTray) ? _LLM_Menu_InTray : unset
	Received := []
	LLM_Menu_Init.DefineProp("Call", {Call: (_, Opts, *) => Received.Push(Opts)})
	try {
		_LLM_Menu_Loaded := false
		_IniCache := Map("llm", Map("app_profile_overrides",
			_LLM_Menu_SerializeAppProfileOverrides(Map("editor", "advanced"))))
		_MI_StageLlm()
		AssertEqual(1, Received.Length, "the boot starts the AI menu once")
		AssertTrue(Received[1].Has("app_profile_overrides"), "the saved overrides reach the menu")
		AssertEqual("advanced", Received[1]["app_profile_overrides"]["editor"])
	} finally {
		LLM_Menu_Init.DeleteProp("Call")
		_IniCache := IsSet(SavedCache) ? SavedCache : unset
		_LLM_Menu_Loaded := IsSet(SavedLoaded) ? SavedLoaded : unset
		_LLM_Menu_InTray := IsSet(SavedInTray) ? SavedInTray : unset
	}
}
Test("LLM persist: the boot hands the saved app overrides to the menu (AHK-019)",
	Test_LLM_Persist_BootHandsTheSavedOverridesToTheMenu)

_LLM_Persist_AssertCompositeScalarRejected(Key, Literal, Slug) {
	Path := A_Temp . "\ergopti_llm_scalar_" . Slug . ".toml"
	try {
		Toml := "[llm]`n" . Key . " = " . Literal . "`n"
		try FileDelete(Path)
		FileAppend(Toml, Path, "UTF-8")
		_CMJFixtureReadonly(Path)
		Cache := ParseTomlFile(Path)
		Assert(IniCacheGet(Cache, "llm", Key) is Array,
			Slug . " fixture must reach its scalar boundary as an Array")

		Thrown := false
		Failure := ""
		try Opts := LLM_Menu_BuildSavedOpts(Cache)
		catch as Err {
			Thrown := true
			Failure := Err.Message
		}
		AssertFalse(Thrown,
			Slug . " must be rejected before String()/deserialization; got: " . Failure)
		AssertFalse(Opts.Has(Key),
			Slug . " must not publish a composite value into scalar state")
	} finally {
		try FileDelete(Path)
	}
}

Test_LLM_Persist_CompositeApiEntryIdRejected() {
	_LLM_Persist_AssertCompositeScalarRejected(
		"api_entry_id", '["api_primary"]', "api-entry-id")
}
Test("LLM persist: composite API entry identity fails closed "
	. "(llm-persisted-option-type-boundary-api-entry-id)",
	Test_LLM_Persist_CompositeApiEntryIdRejected)

Test_LLM_Persist_CompositeUserProfilesPayloadRejected() {
	_LLM_Persist_AssertCompositeScalarRejected(
		"user_profiles", '[["encoded-profile"]]', "user-profiles")
}
Test("LLM persist: composite custom-profile payload fails closed "
	. "(llm-persisted-option-type-boundary-user-profiles)",
	Test_LLM_Persist_CompositeUserProfilesPayloadRejected)

_LLM_Persist_AssertNestedArrayRejected(Section, Key, Slug) {
	global Features
	Path := A_Temp . "\ergopti_llm_nested_" . Slug . ".toml"
	Toml := "[" . Section . "]`n" . Key . ' = [["sentinel"]]`n'
	try {
		try FileDelete(Path)
		FileAppend(Toml, Path, "UTF-8")
		_CMJFixtureReadonly(Path)
		Cache := ParseTomlFile(Path)
		Raw := IniCacheGet(Cache, Section, Key)
		Assert(Raw is Array && Raw.Length = 1 && (Raw[1] is Array),
			Slug . " fixture must reach production as Array -> Array")
		ApplyConfigToml(Features, Path)
		if (Key == "val_modifiers") {
			Applied := Features["llm"]["navigation"]["val_modifiers"]
			Assert(Applied is Array && Applied.Length = 1 && (Applied[1] is Array),
				"ApplyConfigToml must prove the Features contamination is reachable")
		}

		Thrown := false
		Failure := ""
		try Opts := LLM_Menu_BuildSavedOpts(Cache)
		catch as Err {
			Thrown := true
			Failure := Err.Message
		}
		AssertFalse(Thrown,
			Slug . " must fail closed before String()/RegExReplace; got: " . Failure)
		AssertFalse(Opts.Has(Key),
			Slug . " must not publish a nested element to menu/engine state")
	} finally {
		try FileDelete(Path)
	}
}

Test_LLM_Persist_NestedValModifiersRejected() {
	global Features
	SavedFeatures := Features
	try {
		Features := _LLM_Persist_CloneFeatures(Features)
		_LLM_Persist_AssertNestedArrayRejected(
			"llm.navigation", "val_modifiers", "val")
	} finally {
		Features := SavedFeatures
	}
}
Test("LLM persist: nested val modifiers fail closed "
	. "(llm-persisted-option-type-boundary-val)",
	Test_LLM_Persist_NestedValModifiersRejected)

Test_LLM_Persist_NestedNavModifiersRejected() {
	global Features
	SavedFeatures := Features
	try {
		Features := _LLM_Persist_CloneFeatures(Features)
		_LLM_Persist_AssertNestedArrayRejected(
			"llm.navigation", "nav_modifiers", "nav")
	} finally {
		Features := SavedFeatures
	}
}
Test("LLM persist: nested navigation modifiers fail closed "
	. "(llm-persisted-option-type-boundary-nav)",
	Test_LLM_Persist_NestedNavModifiersRejected)

Test_LLM_Persist_NestedDisabledAppsRejected() {
	global Features
	SavedFeatures := Features
	try {
		Features := _LLM_Persist_CloneFeatures(Features)
		_LLM_Persist_AssertNestedArrayRejected(
			"llm.trigger", "disabled_apps", "disabled-apps")
	} finally {
		Features := SavedFeatures
	}
}
Test("LLM persist: nested disabled applications fail closed "
	. "(llm-persisted-option-type-boundary-disabled-apps)",
	Test_LLM_Persist_NestedDisabledAppsRejected)

_LLM_Persist_AssertFeatureCompositeRejected(Section, Key, OptionKey,
		FeaturePath, Slug) {
	global Features
	SavedFeatures := Features
	Path := A_Temp . "\ergopti_llm_feature_scalar_" . Slug . ".toml"
	try {
		Features := _LLM_Persist_CloneFeatures(Features)
		try FileDelete(Path)
		FileAppend("[" . Section . "]`n" . Key . ' = [["sentinel"]]`n',
			Path, "UTF-8")
		_CMJFixtureReadonly(Path)
		AssertEqual(0, ApplyConfigToml(Features, Path),
			Slug . " fixture must be rejected by the generic TOML loader")
		Applied := _LLM_Persist_FeaturesGet(FeaturePath)
		AssertFalse(Applied is Array,
			Slug . " fixture must not replace the manifest-typed scalar")

		Thrown := false
		Failure := ""
		try Opts := LLM_Menu_BuildSavedOpts(ParseTomlFile(Path))
		catch as Err {
			Thrown := true
			Failure := Err.Message
		}
		AssertFalse(Thrown,
			Slug . " must be rejected before conversion/publication; got: " . Failure)
		AssertTrue(Opts.Has(OptionKey),
			Slug . " must publish the validated menu default")
		AssertFalse(Opts[OptionKey] is Array,
			Slug . " must not publish the rejected composite value")
	} finally {
		Features := SavedFeatures
		try FileDelete(Path)
	}
}

Test_LLM_Persist_CompositeFeatureModelRejected() {
	_LLM_Persist_AssertFeatureCompositeRejected(
		"llm.models", "ollama", "model", ["models", "ollama"], "model")
}
Test("LLM persist: composite Features string fails closed "
	. "(llm-persisted-option-type-boundary-feature-string)",
	Test_LLM_Persist_CompositeFeatureModelRejected)

Test_LLM_Persist_CompositeFeatureEnabledRejected() {
	_LLM_Persist_AssertFeatureCompositeRejected(
		"llm", "enabled", "enabled", ["enabled"], "enabled")
}
Test("LLM persist: composite Features boolean fails closed "
	. "(llm-persisted-option-type-boundary-feature-boolean)",
	Test_LLM_Persist_CompositeFeatureEnabledRejected)

Test_LLM_Persist_CompositeFeatureCountRejected() {
	_LLM_Persist_AssertFeatureCompositeRejected(
		"llm.profiles", "num_predictions", "n_predictions",
		["profiles", "num_predictions"], "n-predictions")
}
Test("LLM persist: composite Features integer fails closed "
	. "(llm-persisted-option-type-boundary-feature-integer)",
	Test_LLM_Persist_CompositeFeatureCountRejected)

Test_LLM_Persist_CompositeFeatureTemperatureRejected() {
	_LLM_Persist_AssertFeatureCompositeRejected(
		"llm.generation", "temperature", "temperature",
		["generation", "temperature"], "temperature")
}
Test("LLM persist: composite Features temperature fails before Float "
	. "(llm-persisted-option-type-boundary-feature-temperature)",
	Test_LLM_Persist_CompositeFeatureTemperatureRejected)

Test_LLM_Persist_OnboardingBooleanIsTyped() {
	BadPath := A_Temp . "\ergopti_llm_onboarding_bad.toml"
	GoodPath := A_Temp . "\ergopti_llm_onboarding_good.toml"
	try {
		try FileDelete(BadPath)
		try FileDelete(GoodPath)
		FileAppend("[llm]`nonboarding_seen = [[true]]`n", BadPath, "UTF-8")
		BadOpts := LLM_Menu_BuildSavedOpts(ParseTomlFile(BadPath))
		AssertFalse(BadOpts.Has("onboarding_seen"),
			"a composite onboarding value must retain the default")

		FileAppend("[llm]`nonboarding_seen = true`n", GoodPath, "UTF-8")
		GoodOpts := LLM_Menu_BuildSavedOpts(ParseTomlFile(GoodPath))
		AssertTrue(GoodOpts.Has("onboarding_seen"),
			"the production saved-options loader must own the onboarding field")
		AssertTrue(GoodOpts["onboarding_seen"],
			"a valid persisted boolean must survive the typed boundary")
	} finally {
		try FileDelete(BadPath)
		try FileDelete(GoodPath)
	}
}
Test("LLM persist: onboarding boolean uses the typed saved-options path "
	. "(llm-persisted-option-type-boundary-onboarding)",
	Test_LLM_Persist_OnboardingBooleanIsTyped)


; The tray consumes the primary boot cache after canonical feature admission.
; Wrong authored source kinds must not regain runtime intent through its old
; INI scalar coercions. Genuine source and detached candidates have different
; ownership; this cohort exercises only the real native bootstrap owner.
_LLM_Persist_AssertBootOption(Value, Expected) {
	if Expected is Array {
		AssertTrue(Value is Array, "the native disabled-app option must retain its admitted array type")
		AssertEqual(Expected.Length, Value.Length)
		for Index, Item in Expected
			AssertEqual(Item, Value[Index])
	} else
		AssertEqual(Expected, Value)
}

_LLM_Persist_BootSourceKind(Section, Key, Raw, Outdated, OptionKey, Kind) {
	static Sequence := 0
	Sequence += 1
	global Features, ConfigurationFile, _BootConfigSnapshot
	global _ConfigBootRejectedOverrides, _ConfigBootOutdatedEntries, _ConfigBootReadFailed
	SavedFeatures := Features
	FileWasSet := IsSet(ConfigurationFile), SavedFile := FileWasSet ? ConfigurationFile : ""
	SnapshotWasSet := IsSet(_BootConfigSnapshot)
	SavedSnapshot := SnapshotWasSet ? _BootConfigSnapshot : 0
	SavedRejected := _ConfigBootRejectedOverrides, SavedOutdated := _ConfigBootOutdatedEntries
	SavedReadFailed := _ConfigBootReadFailed
	Root := A_Temp . "\ergopti_llm_source_kind_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Sequence
	AssertFalse(DirExist(Root), "the LLM native source fixture requires a private fresh root")
	DirCreate(Root)
	try {
		ConfigurationFile := Root . "\config.toml"
		Source := "[_meta]`nschema_version = " . ConfigMigrateCurrentVersion()
			. "`n[" . Section . "]`n" . Key . " = " . Raw . "`n"
		AssertTrue(FSWriteCreateDurable(ConfigurationFile, Source))
		Journal := ConfigMigrateBoot(ConfigurationFile)
		AssertTrue(Journal is Map, "the actual native constructor must admit the private current source")
		AssertEqual("current", Journal.Get("status", "missing"))
		Cache := ParseConfigTomlFile(ConfigurationFile)
		_ConfigBootRejectedOverrides := 0
		_ConfigBootOutdatedEntries := Map()
		_ConfigBootReadFailed := false
		Features := ManifestBuildFeaturesMap()
		AssertTrue(ApplyBootConfigToml(Features, ConfigurationFile, &_BootConfigSnapshot) >= 0)
		AssertEqual(0, _ConfigBootRejectedOverrides)
		AssertFalse(_ConfigBootReadFailed)
		AssertEqual(Outdated ? 1 : 0, _ConfigBootOutdatedEntries.Count,
			"the actual primary loader must classify this authored source kind")
		AssertTrue(Cache == _BootConfigSnapshot.Cache,
			"the actual tray fixture must receive the retained native bootstrap cache")
		AssertEqual(Source, _BootConfigSnapshot.Source)
		Node := Features
		for Part in StrSplit(Section, ".")
			Node := Node[Part]
		; Foreign-owned valid keys deliberately do not enter Features. Their
		; admitted typed row is the receiving owner's intent; an outdated row
		; instead keeps the feature manifest default already classified above.
		Found := 0
		for Row in _BootConfigSnapshot.Rows {
			if Row.Section != Section || Row.Key != Key
				continue
			Found += 1
			Admitted := Outdated ? ManifestDefaultFor(Section . "." . Key) : Row.Value
		}
		AssertEqual(1, Found, "the real native snapshot must contain exactly the authored target row")
		if Outdated {
			AssertTrue(_ConfigBootOutdatedEntries.Has(Section . "`n" . Key),
				"the canonical outdated decision must belong to the actual receiving field")
			_LLM_Persist_AssertBootOption(Node[Key], Admitted)
		}
		Expected := Kind == "modifiers" ? _LLM_Menu_ModifiersArrayToString(Admitted) : Admitted
		if Kind == "modifiers"
			AssertTrue(Expected is String, "the admitted typed modifier vector must have a valid native representation")
		global _ConfigTomlSnapshotReads
		ReadsBefore := _ConfigTomlSnapshotReads
		Opts := LLM_Menu_BuildSavedOpts(Cache)
		; boot-snapshot-one-read-2026-11-03: each snapshot read compares the whole
		; snapshot with its shadow twice; four reads of one image took about
		; 0.35 s of the maintainer's boot tray build.
		AssertEqual(1, _ConfigTomlSnapshotReads - ReadsBefore,
			"the saved-options build must read the boot snapshot once for all its manifest values")
		AssertTrue(Opts.Has(OptionKey), "the actually authored native option must be published")
		_LLM_Persist_AssertBootOption(Opts[OptionKey], Expected)
		AssertTrue(ConfigTomlReadSnapshot(ConfigurationFile) == _BootConfigSnapshot,
			"building the actual tray options must retain the canonical source generation")
		AssertTrue(FSUtf8ExactMatches(ConfigurationFile, Source),
			"ignored and accepted authored settings must keep all physical native source bytes")
	} finally {
		Features := SavedFeatures
		_TOML_InvalidateParseCache(ConfigurationFile)
		ConfigurationFile := FileWasSet ? SavedFile : unset
		_BootConfigSnapshot := SnapshotWasSet ? SavedSnapshot : unset
		_ConfigBootRejectedOverrides := SavedRejected, _ConfigBootOutdatedEntries := SavedOutdated
		_ConfigBootReadFailed := SavedReadFailed
		DirDelete(Root, true)
	}
}

for Field in [
	["llm.navigation", "nav_modifiers", "nav_modifiers", "alt", "modifiers"],
	["llm.navigation", "val_modifiers", "val_modifiers", "shift", "modifiers"],
	["llm.trigger", "disabled_apps", "disabled_apps", "private.exe", "apps"]
] {
	for Fixture in [
		["quoted-scalar", TOML_RenderString(Field[4]), true],
		["quoted-array", TOML_RenderString(TOML_RenderValue([Field[4]])), true],
		["typed-empty-array", "[]", false],
		["typed-array", TOML_RenderValue([Field[4]]), false]
	]
		Test("LLM boot source kind: " . Field[2] . " " . Fixture[1] . " (llm-boot-source-kind-admission)",
			_LLM_Persist_BootSourceKind.Bind(Field[1], Field[2], Fixture[2], Fixture[3], Field[3], Field[5]))
}

for Fixture in [
	["quoted-true", '"true"', true], ["quoted-one", '"1"', true],
	["quoted-false-control", '"false"', true],
	["typed-true", "true", false], ["typed-false", "false", false],
	["legacy-one", "1", false], ["legacy-zero", "0", false]
]
	Test("LLM boot source kind: onboarding " . Fixture[1] . " (llm-boot-source-kind-admission)",
		_LLM_Persist_BootSourceKind.Bind("llm", "onboarding_seen", Fixture[2], Fixture[3], "onboarding_seen", "boolean"))

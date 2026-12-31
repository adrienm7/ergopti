; tests/unit/ai/ui_mutation/test_profiles_source.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: profile configuration source
; DESCRIPTION:
; The opening-image receipt of the profile dialogs: what captures, what
; refuses, which physical values count as the live ones, what the native writer
; accepts and what a publication failure tells the user.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===================================
; ===================================
; ======= 1/ Private world ==========
; ===================================
; ===================================

; A private menu fixture whose config.toml holds exactly the live LLM state.
_PRF_World(Body) {
	global _LLM_Menu, Features, ConfigurationFile, LLM_Defaults
	Previous := _LMT_InstallFixture()
	HadDefaults := IsSet(LLM_Defaults)
	SavedDefaults := HadDefaults ? LLM_Defaults : 0
	PreviousCritical := Critical("Off")
	try {
		LLM_Defaults_Load()
		_LLM_Menu["user_profiles"] := [_PRF_Profile("u1", "One"), _PRF_Profile("u2", "Two")]
		_LLM_Menu["profile_id"] := "u1"
		AssertTrue(TOML_ConfigBatchWrite(ConfigurationFile,
			_ConfigPrepareTypedUpdates(_LLM_Menu_ProfileProjectionUpdates(Features, _LLM_Menu))),
			"the private source must accept the live projection")
		Body()
	} finally {
		_PRF_Unstub()
		LLM_Defaults := HadDefaults ? SavedDefaults : unset
		Critical(PreviousCritical)
		_LMT_RestoreFixture(Previous)
	}
}

_PRF_Capture() {
	Source := _LLM_Menu_CaptureProfileSource()
	AssertTrue(Source is Map, "the matching private source must be captured")
	return Source
}





; =====================================
; =====================================
; ======= 2/ Identity and claim =======
; =====================================
; =====================================

_PRF_Ports() {
	Given := Map("confirm", 1)
	AssertTrue(_LLM_Menu_ProfilePorts(Given) == Given)
	Empty := _LLM_Menu_ProfilePorts(0)
	AssertTrue(Empty is Map)
	AssertEqual(0, Empty.Count)
	for Bad in [1, -1, "", "0", 0.0, []]
		AssertThrows(_LLM_Menu_ProfilePorts.Bind(Bad), "port " . Type(Bad))
}
Test("profiles source: the native port is a Map or exactly 0", _PRF_Ports)

_PRF_CaptureBody() {
	global _LLM_Menu, Features, ConfigurationFile, _LLM_Menu_ApiPrivateAuthorityGeneration
	Source := _PRF_Capture()
	AssertEqual(ConfigurationFile, Source["path"])
	AssertTrue(Source["menu"] == _LLM_Menu)
	AssertTrue(Source["features"] == Features)
	AssertEqual(1, Source["present"])
	AssertEqual(FSConfigReadUtf8Exact(ConfigurationFile), Source["content"])
	AssertEqual(1, Source["snapshot_ready"])
	AssertEqual(_LLM_Menu_ApiPrivateAuthorityGeneration, Source["api_authority"])
	AssertTrue(Source["menu_snapshot"]["user_profiles"] != _LLM_Menu["user_profiles"], "the snapshot is deep")
	AssertEqual("u1", Source["menu_snapshot"]["profile_id"])
	AssertTrue(Source["menu_snapshot"].Has("api_entries"))
	AssertFalse(Source["menu_snapshot"].Has("agent_mode") && !_LLM_Menu.Has("agent_mode"))
	AssertTrue(Source["features_snapshot"]["llm"] != Features["llm"])
	AssertTrue(_LLM_Menu_ProfileSourceIdentity(Source))
	AssertTrue(_LLM_Menu_ProfileSourceBound(Source))
	AssertTrue(_LLM_Menu_ProfileSourceProjectionMatches(Source))
	AssertTrue(_LLM_Menu_ProfilePreparePublication(Source, Map()) == Source)
}
Test("profiles source: a matching file is captured with a detached snapshot", _PRF_World.Bind(_PRF_CaptureBody))

_PRF_IdentityBody() {
	Source := _PRF_Capture()
	for Key in ["path", "content", "present", "menu", "features"] {
		Broken := Source.Clone()
		Broken.Delete(Key)
		AssertFalse(_LLM_Menu_ProfileSourceIdentity(Broken), "missing " . Key)
	}
	for Change in [["path", 0], ["path", Source["path"] . "x"], ["content", 5], ["present", "1"], ["present", 2],
			["present", -1], ["menu", 5], ["menu", Map()], ["features", 5], ["features", Map()]] {
		Broken := Source.Clone()
		Broken[Change[1]] := Change[2]
		AssertFalse(_LLM_Menu_ProfileSourceIdentity(Broken), Change[1] . " changed")
	}
	Absent := Source.Clone(), Absent["present"] := 0
	AssertTrue(_LLM_Menu_ProfileSourceIdentity(Absent), "an absent file is a valid identity")
	AssertFalse(_LLM_Menu_ProfileSourceIdentity([]))
	AssertFalse(_LLM_Menu_ProfileSourceIdentity(0))
}
Test("profiles source: identity needs every typed field and the same live objects", _PRF_World.Bind(_PRF_IdentityBody))

_PRF_CaptureRefusalBody() {
	global _LLM_Menu, Features, ConfigurationFile
	SavedPath := ConfigurationFile, SavedMenu := _LLM_Menu, SavedFeatures := Features
	for Path in ["", 7] {
		ConfigurationFile := Path
		AssertEqual(0, _LLM_Menu_CaptureProfileSource(), "path refused")
		ConfigurationFile := SavedPath
	}
	_LLM_Menu := []
	AssertEqual(0, _LLM_Menu_CaptureProfileSource())
	_LLM_Menu := SavedMenu
	Features := []
	AssertEqual(0, _LLM_Menu_CaptureProfileSource())
	Features := Map()
	AssertEqual(0, _LLM_Menu_CaptureProfileSource(), "features without llm cannot be claimed")
	Features := SavedFeatures
	_LLM_Menu["profile_id"] := "u2"
	AssertEqual(0, _LLM_Menu_CaptureProfileSource(), "live state ahead of the file")
	_LLM_Menu["profile_id"] := "u1"
	AssertTrue(_LLM_Menu_CaptureProfileSource() is Map)
	TOML_RefuseWrites(ConfigurationFile, "test refusal")
	AssertEqual(0, _LLM_Menu_CaptureProfileSource(), "a refused configuration cannot persist")
}
Test("profiles source: capture refuses a missing path, state or a stale file", _PRF_World.Bind(_PRF_CaptureRefusalBody))

_PRF_BoundBody() {
	global _LLM_Menu, Features, _LLM_Menu_ApiPrivateAuthorityGeneration
	Source := _PRF_Capture()
	NotReady := Source.Clone(), NotReady.Delete("snapshot_ready")
	AssertFalse(_LLM_Menu_ProfileSourceBound(NotReady))
	NotReady["snapshot_ready"] := 0
	AssertFalse(_LLM_Menu_ProfileSourceBound(NotReady))
	AssertEqual(0, _LLM_Menu_ProfilePreparePublication(NotReady, Map()))
	Authority := _LLM_Menu_ApiPrivateAuthorityGeneration
	try {
		_LLM_Menu_ApiPrivateAuthorityGeneration += 1
		AssertFalse(_LLM_Menu_ProfileSourceBound(Source), "a newer API authority")
	} finally _LLM_Menu_ApiPrivateAuthorityGeneration := Authority
	AssertTrue(_LLM_Menu_ProfileSourceBound(Source))
	Saved := _LLM_Menu["enabled"]
	_LLM_Menu["enabled"] := !Saved
	AssertFalse(_LLM_Menu_ProfileSourceBound(Source), "an in-place menu change")
	_LLM_Menu["enabled"] := Saved
	_LLM_Menu.Delete("enabled")
	AssertFalse(_LLM_Menu_ProfileSourceBound(Source), "a removed persisted key")
	_LLM_Menu["enabled"] := Saved
	AssertTrue(_LLM_Menu_ProfileSourceBound(Source))
	Label := _LLM_Menu["user_profiles"][2]["label"]
	_LLM_Menu["user_profiles"][2]["label"] := "Renamed"
	AssertFalse(_LLM_Menu_ProfileSourceBound(Source), "a nested change")
	_LLM_Menu["user_profiles"][2]["label"] := Label
	Added := ""
	for Group in _LLM_Menu_PersistedFieldGroups()
		for Key in Group
			if Added == "" && !_LLM_Menu.Has(Key)
				Added := Key
	if Added != "" {
		_LLM_Menu[Added] := 1
		AssertFalse(_LLM_Menu_ProfileSourceBound(Source), "an added persisted key")
		_LLM_Menu.Delete(Added)
	}
	LlmFeatures := Features["llm"]
	Features["llm"] := Map("changed", 1)
	AssertFalse(_LLM_Menu_ProfileSourceBound(Source), "a changed feature subtree")
	Features.Delete("llm")
	AssertFalse(_LLM_Menu_ProfileSourceBound(Source))
	Features["llm"] := LlmFeatures
	AssertTrue(_LLM_Menu_ProfileSourceBound(Source))
}
Test("profiles source: any change of the persisted state unbinds the receipt", _PRF_World.Bind(_PRF_BoundBody))




; =====================================
; =====================================
; ======= 3/ Physical values ==========
; =====================================
; =====================================

_PRF_Matches(Path, Physical, Live, Document := unset, Menu := unset) {
	return _LLM_Menu_ProfileProjectionValueMatches(Path, Physical, Live,
		IsSet(Document) ? Document : Map(), IsSet(Menu) ? Menu : Map()) ? 1 : 0
}

_PRF_ValueBody() {
	global LLM_Defaults
	Owned := LLM_Defaults["llm_ollama_owned_port"], Stock := LLM_Defaults["llm_ollama_port"]
	AssertEqual(1, _PRF_Matches("llm.other", "a", "a"))
	AssertEqual(0, _PRF_Matches("llm.other", "a", "b"))
	; The neutral API id names the first entry.
	Entries := Map("api_entries", [Map("Id", "first"), Map("Id", "second")])
	AssertEqual(1, _PRF_Matches("llm.api_entry_id", "", "first", , Entries))
	AssertEqual(0, _PRF_Matches("llm.api_entry_id", "", "second", , Entries))
	AssertEqual(1, _PRF_Matches("llm.api_entry_id", "", "", , Map("api_entries", [])))
	AssertEqual(0, _PRF_Matches("llm.api_entry_id", "", 5, , Entries))
	AssertEqual(0, _PRF_Matches("llm.api_entry_id", "", "first", , Map()))
	AssertEqual(1, _PRF_Matches("llm.api_entry_id", "second", "second", , Entries))
	AssertEqual(0, _PRF_Matches("llm.api_entry_id", "second", "first", , Entries))
	; The stock port means the owned port.
	AssertEqual(1, _PRF_Matches("llm.ollama_port", Stock, Owned))
	AssertEqual(0, _PRF_Matches("llm.ollama_port", Stock, Stock))
	AssertEqual(1, _PRF_Matches("llm.ollama_port", 12001, 12001))
	AssertEqual(0, _PRF_Matches("llm.ollama_port", 12001, Owned))
	; Streaming is compared as the runtime would apply it.
	On := TOML_Bool(true), Off := TOML_Bool(false)
	Ollama := Map("llm", Map("models", Map("selected", "ollama")))
	Other := Map("llm", Map("models", Map("selected", "lmstudio")))
	Stream := "llm.display.streaming"
	AssertEqual(1, _PRF_Matches(Stream, On, On, Ollama))
	AssertEqual(0, _PRF_Matches(Stream, On, Off, Ollama))
	AssertEqual(0, _PRF_Matches(Stream, Off, On, Ollama))
	AssertEqual(1, _PRF_Matches(Stream, Off, Off, Ollama))
	AssertEqual(1, _PRF_Matches(Stream, On, Off, Other))
	AssertEqual(0, _PRF_Matches(Stream, On, On, Other))
	AssertEqual(0, _PRF_Matches(Stream, 1, On, Ollama))
	AssertEqual(0, _PRF_Matches(Stream, On, 1, Ollama))
	AssertEqual(0, _PRF_Matches(Stream, On, On, Map("llm", 3)), "a blocked backend path")
	AssertEqual(0, _PRF_Matches(Stream, Off, Off, Map("llm", Map("models", Map("selected", 7)))))
	Default := ManifestDefaultFor("llm.models.selected")
	AssertEqual(Default == "ollama" ? 1 : 0, _PRF_Matches(Stream, On, On, Map()), "an absent backend uses its default")
	; Application lists ignore case and duplicates.
	for Path in ["llm.trigger.disabled_apps", "llm.agent_disabled_apps"] {
		AssertEqual(1, _PRF_Matches(Path, ["Code", "CODE"], ["code"]))
		AssertEqual(0, _PRF_Matches(Path, ["code"], ["slack"]))
		AssertEqual(0, _PRF_Matches(Path, ["code"], ["code", "slack"]))
		AssertEqual(0, _PRF_Matches(Path, "code", ["code"]))
		AssertEqual(0, _PRF_Matches(Path, ["code"], "code"))
	}
	AssertEqual(0, _PRF_Matches("llm.other_list", ["Code"], ["code"]))
	; User profiles are compared through the codec.
	Stored := _LLM_Menu_SerializeUserProfiles([_PRF_Profile("u1", "A")])
	Reordered := _PRF_Encode64('[{"batch":false,"system_multi":"","system_single":"Prompt of u1","label":"A","id":"u1"}]')
	Path := "llm.user_profiles"
	AssertEqual(1, _PRF_Matches(Path, Reordered, Stored))
	AssertEqual(0, _PRF_Matches(Path, _LLM_Menu_SerializeUserProfiles([_PRF_Profile("u1", "B")]), Stored))
	AssertEqual(0, _PRF_Matches(Path, "bad", Stored))
	AssertEqual(0, _PRF_Matches(Path, Stored, "bad"))
	AssertEqual(1, _PRF_Matches(Path, "", _LLM_Menu_SerializeUserProfiles([])))
	for Path in ["llm.navigation.nav_modifiers", "llm.navigation.val_modifiers"] {
		AssertEqual(1, _PRF_Matches(Path, ["shift", "ctrl"], ["ctrl", "shift"]))
		AssertEqual(0, _PRF_Matches(Path, ["ctrl"], ["alt"]))
		AssertEqual(0, _PRF_Matches(Path, ["nonsense"], ["ctrl"]))
		AssertEqual(0, _PRF_Matches(Path, ["ctrl"], ["nonsense"]))
		AssertEqual(0, _PRF_Matches(Path, ["nonsense"], ["nonsense"]))
	}
	Path := "llm.app_profile_overrides"
	One := _PRF_Encode64('[{"app":"a","profile":"raw"}]')
	Spaced := _PRF_Encode64('[ { "profile": "raw", "app": "a" } ]')
	Extra := _PRF_Encode64('[{"app":"a","profile":"raw","future":1}]')
	AssertEqual(1, _PRF_Matches(Path, Spaced, One))
	AssertEqual(1, _PRF_Matches(Path, "", "_"))
	AssertEqual(0, _PRF_Matches(Path, Extra, One), "unknown members are not dropped")
	AssertEqual(0, _PRF_Matches(Path, One, ""))
	AssertEqual(0, _PRF_Matches(Path, "bad", "bad"))
}
Test("profiles source: each persisted leaf compares by its own rule", _PRF_World.Bind(_PRF_ValueBody))

_PRF_DefaultBody() {
	global LLM_Defaults
	AssertEqual("", _LLM_Menu_ProfileProjectionDefault("llm.api_entry_id"))
	AssertEqual(LLM_Defaults["llm_ollama_owned_port"], _LLM_Menu_ProfileProjectionDefault("llm.ollama_port"))
	AssertEqual(ManifestDefaultFor("llm.models.selected"), _LLM_Menu_ProfileProjectionDefault("llm.models.selected"))
	for Broken in [[], Map()] {
		LLM_Defaults := Broken
		AssertThrows(_LLM_Menu_ProfileProjectionDefault.Bind("llm.ollama_port"))
	}
	LLM_Defaults := unset
	AssertThrows(_LLM_Menu_ProfileProjectionDefault.Bind("llm.ollama_port"))
}
Test("profiles source: foreign leaves have their own defaults", _PRF_World.Bind(_PRF_DefaultBody))

_PRF_ProjectionBody() {
	global _LLM_Menu, Features
	Updates := _LLM_Menu_ProfileProjectionUpdates(Features, _LLM_Menu)
	Profiles := 0
	for Update in Updates {
		AssertEqual("llm", _TOML_ConfigPath(Update.Section, Update.Key)[1])
		if Update.Section == "llm" && Update.Key == "user_profiles"
			Profiles += 1
	}
	AssertEqual(1, Profiles)
	for Bad in [[], Map(), Map("llm", 3)]
		AssertThrows(_LLM_Menu_ProfileProjectionUpdates.Bind(Bad, _LLM_Menu))
	AssertThrows(_LLM_Menu_ProfileProjectionUpdates.Bind(Features, 0))
	_PRF_Stub(_LLM_Menu_SyncToFeatures, (Args*) => false)
	AssertThrows(_LLM_Menu_ProfileProjectionUpdates.Bind(Features, _LLM_Menu), "a refused sync")
}
Test("profiles source: the projection refuses incomplete feature state", _PRF_World.Bind(_PRF_ProjectionBody))

_PRF_Edited(Source, Section, Key, Value) {
	global ConfigurationFile
	Built := TOML_BuildUpdatedContent(ConfigurationFile, [{Section: Section, Key: Key, Value: Value}])
	AssertEqual("ok", Built.Get("status", ""))
	Copy := Source.Clone()
	Copy["content"] := Built["content"]
	return Copy
}

_PRF_MatchesBody() {
	global _LLM_Menu
	Source := _PRF_Capture()
	AssertFalse(_LLM_Menu_ProfileSourceProjectionMatches(_PRF_Edited(Source, "llm.profiles", "active", "u2")))
	Broken := Source.Clone(), Broken["content"] := "[llm`nthis is = = not TOML"
	AssertFalse(_LLM_Menu_ProfileSourceProjectionMatches(Broken))
	Blocked := Source.Clone(), Blocked["content"] := "llm = 5`n"
	AssertFalse(_LLM_Menu_ProfileSourceProjectionMatches(Blocked))
	Empty := Source.Clone(), Empty["content"] := ""
	AssertFalse(_LLM_Menu_ProfileSourceProjectionMatches(Empty), "non-default live values are not absent ones")
	NotReady := Source.Clone(), NotReady.Delete("snapshot_ready")
	AssertFalse(_LLM_Menu_ProfileSourceProjectionMatches(NotReady))
	Bare := _LLM_Menu["show_info_bar"] ? 1 : 0
	AssertTrue(_LLM_Menu_ProfileSourceProjectionMatches(_PRF_Edited(Source, "llm.display", "show_info_bar", Bare)),
		"the historical bare 0/1 Boolean still matches")
	AssertFalse(_LLM_Menu_ProfileSourceProjectionMatches(_PRF_Edited(Source, "llm.display", "show_info_bar", 1 - Bare)))
	Quoted := _PRF_Edited(Source, "llm.display", "show_info_bar", Bare)
	Quoted["content"] := RegExReplace(Quoted["content"], 'm)^(show_info_bar\s*=\s*)' . Bare . '\b', '$1"' . Bare . '"', &Count)
	AssertEqual(1, Count)
	AssertFalse(_LLM_Menu_ProfileSourceProjectionMatches(Quoted), "a quoted digit is not a Boolean")
	AssertFalse(_LLM_Menu_ProfileSourceProjectionMatches(_PRF_Edited(Source, "llm.display", "show_info_bar", 2)))
}
Test("profiles source: the file must hold the live values", _PRF_World.Bind(_PRF_MatchesBody))





; =====================================
; =====================================
; ======= 4/ Writer and failure =======
; =====================================
; =====================================

_PRF_WriterBody() {
	global _LLM_Menu, ConfigurationFile
	Source := _PRF_Capture()
	Before := FSConfigReadUtf8Exact(ConfigurationFile)
	Row := [{Section: "llm.profiles", Key: "active", Value: "u2"}]
	AssertFalse(_LLM_Menu_WriteProfileSource(Source, ConfigurationFile . "x", Row), "another path")
	for Foreign in [[{Section: "script", Key: "locale", Value: "fr"}], [Row[1], {Section: "script", Key: "locale", Value: "fr"}]]
		AssertFalse(_LLM_Menu_WriteProfileSource(Source, ConfigurationFile, Foreign), "a foreign section")
	Stale := Source.Clone(), Stale["content"] := ""
	AssertFalse(_LLM_Menu_WriteProfileSource(Stale, ConfigurationFile, Row), "a stale image")
	AssertEqual(Before, FSConfigReadUtf8Exact(ConfigurationFile))
	AssertFalse(Source.Has("native_ack"))
	AssertEqual(1, _LLM_Menu_WriteProfileSource(Source, ConfigurationFile, Row) ? 1 : 0)
	AssertEqual(1, Source["native_ack"])
	AssertEqual("u2", TOML_ParseDocument(FSReadUtf8Exact(ConfigurationFile))["llm"]["profiles"]["active"])
}
Test("profiles source: the writer only writes llm rows over the exact image", _PRF_World.Bind(_PRF_WriterBody))

_PRF_Notice(Seen, Message, Options) {
	Seen.Push([Message, Options])
	return "notified"
}

_PRF_NotifyBody() {
	global ConfigurationFile
	Source := _PRF_Capture()
	Path := Source["path"]
	Seen := []
	Options := Map("title", "T", "level", "error")
	AssertEqual("notified", _LLM_Menu_ProfileNotifyFailure(Source, _PRF_Notice.Bind(Seen), "M", Options))
	AssertEqual("M", Seen[1][1])
	AssertTrue(Seen[1][2] == Options)
	AssertEqual("", TOML_WriteRefusal(Path), "nothing was written, nothing is retired")
	Source["native_ack"] := 1, Source["published"] := 1
	_LLM_Menu_ProfileNotifyFailure(Source, _PRF_Notice.Bind(Seen), "M", Options)
	AssertEqual(t("onboarding.done.restart_required"), Seen[2][1])
	AssertEqual(t("menu.llm.profiles"), Seen[2][2]["title"])
	AssertEqual("warning", Seen[2][2]["level"])
	AssertEqual("T", Options["title"], "the caller's options are untouched")
	AssertEqual("error", Options["level"])
	AssertEqual("", TOML_WriteRefusal(Path), "a published write needs no retirement")
	AssertFalse(Source.Has("publication_withdrawn"))
	Source.Delete("published")
	_LLM_Menu_ProfileNotifyFailure(Source, _PRF_Notice.Bind(Seen), "M", Options)
	AssertEqual("durable LLM profile publication was retired; restart required", TOML_WriteRefusal(Path))
	AssertEqual(1, Source["publication_withdrawn"])
	Fallback := []
	_PRF_Stub(NotifierSend, (Message, Given, Args*) => (Fallback.Push([Message, Given]), "sent"))
	Source.Delete("native_ack")
	AssertEqual("sent", _LLM_Menu_ProfileNotifyFailure(Source, 0, "plain", Options))
	AssertEqual("plain", Fallback[1][1])
	AssertEqual(3, Seen.Length)
}
Test("profiles source: a failure after a durable write asks for a restart", _PRF_World.Bind(_PRF_NotifyBody))

_PRF_PublishBody() {
	global _LLM_Menu, Features, ConfigurationFile
	Source := _PRF_Capture()
	Seen := []
	Answer := [1]
	_PRF_Stub(_LLM_Menu_PublishCandidate, (CandidateFeatures, CandidateMenu) =>
		(Seen.Push([CandidateFeatures, CandidateMenu]), Answer[1]))
	Features["foreign_root"] := Map("kept", 1)
	Candidate := Map("llm", Map("new", 1), "foreign_root", "older clone")
	Menu := Map()
	AssertEqual(1, _LLM_Menu_ProfilePublishCandidate(Source, Candidate, Menu, Source))
	AssertEqual(1, Seen.Length)
	AssertTrue(Seen[1][1]["llm"] == Candidate["llm"])
	AssertTrue(Seen[1][1]["foreign_root"] == Features["foreign_root"], "other roots are the current ones")
	AssertTrue(Seen[1][1] != Features)
	AssertFalse(Features["llm"].Has("new"), "the live tree is not edited in place")
	AssertTrue(Seen[1][2] == Menu)
	AssertEqual(1, Source["published"])
	for Refused in [0, "1", 2] {
		if Source.Has("published")
			Source.Delete("published")
		Answer[1] := Refused
		AssertEqual(Refused, _LLM_Menu_ProfilePublishCandidate(Source, Candidate, Menu, Source))
		AssertFalse(Source.Has("published"), "only an exact 1 is a publication")
	}
	AssertEqual("", TOML_WriteRefusal(Source["path"]))
	Calls := Seen.Length
	AssertFalse(_LLM_Menu_ProfilePublishCandidate(Source, Candidate, Menu, Source.Clone()), "another receipt")
	AssertEqual(Calls, Seen.Length)
	AssertEqual(1, Source["publication_withdrawn"])
	AssertEqual("durable LLM profile publication was retired; restart required", TOML_WriteRefusal(Source["path"]))
	Source.Delete("publication_withdrawn")
	_LLM_Menu["enabled"] := !_LLM_Menu["enabled"]
	AssertFalse(_LLM_Menu_ProfilePublishCandidate(Source, Candidate, Menu, Source), "an unbound receipt")
	AssertEqual(Calls, Seen.Length)
	AssertEqual(1, Source["publication_withdrawn"])
}
Test("profiles source: publication rebases the llm subtree or withdraws", _PRF_World.Bind(_PRF_PublishBody))

_PRF_CaptureGuardBody() {
	global _LLM_Menu, ConfigurationFile
	Critical(53)
	try {
		Source := _PRF_Capture()
		AssertEqual(53, A_IsCritical, "the capture restores the caller's Critical interval")
		AssertTrue(_LLM_Menu_ProfileSourceBound(Source))
		AssertEqual(53, A_IsCritical)
	} finally Critical("Off")
	Path := ConfigurationFile
	_PRF_Stub(FSConfigReadUtf8Exact, (*) => _PRF_Raise("unreadable"))
	AssertEqual(0, _LLM_Menu_CaptureProfileSource(), "an unreadable file is refused, not thrown")
	_PRF_Unstub()
	_PRF_Stub(FSStrictExists, (*) => (ConfigurationFile := Path . ".moved", 1))
	AssertEqual(0, _LLM_Menu_CaptureProfileSource(), "a path repointed during the read is refused")
	_PRF_Unstub()
	ConfigurationFile := Path
	Reads := []
	_PRF_Stub(FSStrictExists, (*) => 0)
	_PRF_Stub(FSConfigReadUtf8Exact, (*) => (Reads.Push(1), ""))
	AssertEqual(0, _LLM_Menu_CaptureProfileSource(), "non-default live values do not match an absent file")
	AssertEqual(0, Reads.Length, "an absent file is not read")
}
Test("profiles source: capture survives read faults and keeps Critical", _PRF_World.Bind(_PRF_CaptureGuardBody))

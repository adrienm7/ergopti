; tests/unit/ai/ui_mutation/test_profiles_codec.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: profile codecs and candidates
; DESCRIPTION:
; The stored user-profile and per-application codecs, byte for byte, their
; refusals at each boundary, and the detached candidate mutations.
; ==============================================================================

#Requires AutoHotkey v2.0




; ======================================
; ======================================
; ======= 1/ User profile codec ========
; ======================================
; ======================================

_PRF_Decode64(Payload) {
	Bytes := CryptoBase64Decode(SubStr(Payload, 4))
	return StrGet(Bytes, Bytes.Size, "UTF-8")
}

_PRF_Encode64(Json) {
	return "v1:" . CryptoBase64EncodeUtf8(Json)
}

_PRF_Stored(Changes*) {
	Profile := Map("id", "u1", "label", "L", "system_single", "S", "system_multi", "M", "batch", 0)
	loop Changes.Length // 2 {
		Value := Changes[2 * A_Index]
		if (Value is String) && Value == "<delete>"
			Profile.Delete(Changes[2 * A_Index - 1])
		else
			Profile[Changes[2 * A_Index - 1]] := Value
	}
	return Profile
}

_PRF_Normalize() {
	Out := _LLM_Menu_NormalizeStoredUserProfiles([_PRF_Stored()])
	AssertEqual(1, Out.Length)
	AssertEqual(5, Out[1].Count)
	for Key, Value in Map("id", "u1", "label", "L", "system_single", "S", "system_multi", "M", "batch", 0)
		AssertEqual(Value, Out[1][Key], Key)
	Source := _PRF_Stored("batch", 1, "system_multi_template", "T", "raw_prompt", "R", "stop_sequences", ["a", "b"])
	Out := _LLM_Menu_NormalizeStoredUserProfiles([Source, _PRF_Stored("id", "u2", "label", "", "system_single", "")])
	AssertEqual(2, Out.Length)
	AssertEqual(1, Out[1]["batch"])
	AssertEqual("T", Out[1]["system_multi_template"])
	AssertEqual("R", Out[1]["raw_prompt"])
	AssertEqual(2, Out[1]["stop_sequences"].Length)
	AssertEqual("a", Out[1]["stop_sequences"][1])
	AssertEqual("b", Out[1]["stop_sequences"][2])
	AssertTrue(Out[1]["stop_sequences"] != Source["stop_sequences"], "the copy is detached")
	AssertTrue(Out[1] != Source)
	AssertEqual("", Out[2]["label"], "only the id must be non-empty")
	AssertEqual(0, _LLM_Menu_NormalizeStoredUserProfiles([]).Length)
}
Test("profiles codec: a stored profile is copied field by field", _PRF_Normalize)

_PRF_NormalizeRefusals() {
	Bad := [
		["not a profile", ["text"]],
		["duplicate id", [_PRF_Stored(), _PRF_Stored()]],
		["empty id", [_PRF_Stored("id", "")]],
		["no batch", [_PRF_Stored("batch", "<delete>")]],
		["text batch", [_PRF_Stored("batch", "1")]],
		["float batch", [_PRF_Stored("batch", 1.0)]],
		["batch 2", [_PRF_Stored("batch", 2)]],
		["batch -1", [_PRF_Stored("batch", -1)]],
		["unknown key", [_PRF_Stored("colour", "red")]],
		["stop not array", [_PRF_Stored("stop_sequences", "x")]],
		["stop number", [_PRF_Stored("stop_sequences", [1])]],
		["stop empty", [_PRF_Stored("stop_sequences", ["a", ""])]],
		["template number", [_PRF_Stored("system_multi_template", 4)]],
		["raw number", [_PRF_Stored("raw_prompt", 4)]],
		["one bad among good", [_PRF_Stored(), _PRF_Stored("id", "u2", "label", 3)]]
	]
	for Key in ["id", "label", "system_single", "system_multi"] {
		Bad.Push(["missing " . Key, [_PRF_Stored(Key, "<delete>")]])
		Bad.Push(["number " . Key, [_PRF_Stored(Key, 7)]])
	}
	for Vector in Bad
		AssertEqual(0, _LLM_Menu_NormalizeStoredUserProfiles(Vector[2]), Vector[1])
	AssertEqual(0, _LLM_Menu_NormalizeStoredUserProfiles(Map()), "a Map is not a registry")
	AssertEqual(0, _LLM_Menu_NormalizeStoredUserProfiles(""))
	for Vector in Bad
		AssertEqual(0, _LLM_Menu_SerializeUserProfiles(Vector[2]), Vector[1])
}
Test("profiles codec: every malformed stored profile is refused", _PRF_NormalizeRefusals)

_PRF_Serialize() {
	Payload := _LLM_Menu_SerializeUserProfiles([
		_PRF_Stored("label", 'Q"uo\te', "batch", 1, "system_multi_template", "T", "raw_prompt", "R",
			"stop_sequences", ["a", "b"]),
		_PRF_Stored("id", "u2")])
	AssertEqual("v1:", SubStr(Payload, 1, 3))
	Expected := '[{"id":"u1","label":"Q\"uo\\te","system_single":"S","system_multi":"M",'
		. '"system_multi_template":"T","raw_prompt":"R","batch":true,"stop_sequences":["a","b"]},'
		. '{"id":"u2","label":"L","system_single":"S","system_multi":"M","batch":false}]'
	AssertEqual(Expected, _PRF_Decode64(Payload))
	Empty := _LLM_Menu_SerializeUserProfiles([])
	AssertEqual("[]", _PRF_Decode64(Empty))
	Back := _LLM_Menu_DeserializeUserProfiles(Payload)
	AssertEqual(2, Back.Length)
	AssertEqual('Q"uo\te', Back[1]["label"])
	AssertEqual(1, Back[1]["batch"])
	AssertEqual(0, Back[2]["batch"])
}
Test("profiles codec: the stored JSON is exact and reads back", _PRF_Serialize)

_PRF_Deserialize() {
	AssertEqual(0, _LLM_Menu_DeserializeUserProfiles("").Length, "the neutral value is an empty registry")
	Good := _PRF_Encode64('[{"id":"a","label":"b","system_single":"c","system_multi":"d","batch":false}]')
	AssertEqual("a", _LLM_Menu_DeserializeUserProfiles(Good)[1]["id"])
	for Bad in ["x", "v2:" . SubStr(Good, 4), SubStr(Good, 4), _PRF_Encode64("{}"), _PRF_Encode64("[1"),
			_PRF_Encode64('[{"id":"a"}]'), "v1:!!!!"] {
		Read := _LLM_Menu_DeserializeUserProfiles(Bad)
		AssertFalse(Read is Array, Bad)
		AssertEqual(0, Read, Bad)
	}
	AssertEqual(0, _LLM_Menu_DeserializeUserProfiles(12))
	AssertEqual(0, _LLM_Menu_DeserializeUserProfiles([]))
}
Test("profiles codec: only a v1 array payload is read", _PRF_Deserialize)




; ==========================================
; ==========================================
; ======= 2/ Per-application codec =========
; ==========================================
; ==========================================

_PRF_Repeat(Char, Count) {
	Out := ""
	loop Count
		Out .= Char
	return Out
}

_PRF_AppCodec() {
	AssertEqual("", _LLM_Menu_SerializeAppProfileOverrides(Map()), "no override is the neutral value")
	Payload := _LLM_Menu_SerializeAppProfileOverrides(Map("slack", "raw"))
	AssertEqual('[{"app":"slack","profile":"raw"}]', _PRF_Decode64(Payload))
	Two := _LLM_Menu_SerializeAppProfileOverrides(Map("a", 'x"y', "b", "basic"))
	AssertEqual('[{"app":"a","profile":"x\"y"},{"app":"b","profile":"basic"}]', _PRF_Decode64(Two))
	Read := _LLM_Menu_DeserializeAppProfileOverrides(Two)
	AssertEqual(2, Read.Count)
	AssertEqual('x"y', Read["a"])
	AssertEqual("basic", Read["b"])
	for Bad in [Map("Slack", "raw"), Map("slack.exe", "raw"), Map(" slack", "raw"), Map("slack", ""), Map("slack", 4)]
		AssertEqual(0, _LLM_Menu_SerializeAppProfileOverrides(Bad))
	AssertEqual(0, _LLM_Menu_SerializeAppProfileOverrides([]))
	AssertEqual(0, _LLM_Menu_SerializeAppProfileOverrides("x"))
	for Neutral in ["", "_"] {
		Read := _LLM_Menu_DeserializeAppProfileOverrides(Neutral)
		AssertTrue(Read is Map)
		AssertEqual(0, Read.Count)
	}
	Exact := _PRF_Repeat("p", 256)
	Read := _LLM_Menu_DeserializeAppProfileOverrides(_PRF_Encode64('[{"app":"a","profile":"' . Exact . '"}]'))
	AssertEqual(Exact, Read["a"], "256 characters are admitted")
	Bad := ["x", "V1:" . SubStr(Payload, 4), "v1:!!!!", _PRF_Encode64("[1"), _PRF_Encode64("{}"),
		_PRF_Encode64("[1]"), _PRF_Encode64('[{"profile":"raw"}]'), _PRF_Encode64('[{"app":"a"}]'),
		_PRF_Encode64('[{"app":"A","profile":"raw"}]'), _PRF_Encode64('[{"app":5,"profile":"raw"}]'),
		_PRF_Encode64('[{"app":"a","profile":5}]'), _PRF_Encode64('[{"app":"a","profile":""}]'),
		_PRF_Encode64('[{"app":"a","profile":"' . Exact . 'p"}]'),
		_PRF_Encode64('[{"app":"a","profile":"raw"},{"app":"a","profile":"basic"}]')]
	for Value in Bad
		AssertEqual(0, _LLM_Menu_DeserializeAppProfileOverrides(Value), Value)
	AssertEqual(0, _LLM_Menu_DeserializeAppProfileOverrides(3))
}
Test("profiles codec: per-application overrides encode and refuse exactly", _PRF_AppCodec)

_PRF_DecodeVectors() {
	global _SharedDir
	Corpus := JsonParse(FSReadUtf8Exact(_SharedDir . "\tests\corpus\llm\app_profile_overrides_vectors.json"))
	AssertTrue(Corpus["decode"].Length >= 10, "the shared decode vectors are present")
	for Vector in Corpus["decode"] {
		Read := _LLM_Menu_DeserializeAppProfileOverrides(Vector["payload"])
		if Vector.Has("refused") {
			AssertFalse(Read is Map, Vector["id"])
			continue
		}
		AssertTrue(Read is Map, Vector["id"])
		AssertEqual(Vector["expected"].Count, Read.Count, Vector["id"])
		for App, Profile in Vector["expected"]
			AssertEqual(Profile, Read[App], Vector["id"])
	}
}
Test("profiles codec: the shared override decode vectors, as macOS and Linux read them", _PRF_DecodeVectors)

_PRF_Envelope() {
	for Neutral in ["", "_"] {
		Rows := _LLM_Menu_ProfileOverrideEnvelope(Neutral)
		AssertTrue(Rows is Array)
		AssertEqual(0, Rows.Length)
	}
	Rows := _LLM_Menu_ProfileOverrideEnvelope(_PRF_Encode64('[{"app":"a","extra":1}]'))
	AssertEqual(1, Rows.Length)
	AssertEqual(1, Rows[1]["extra"], "unknown members are retained for comparison")
	for Bad in [5, "abc", "V1:abc", _PRF_Encode64("{}"), _PRF_Encode64("[1"), "v1:!!!!"]
		AssertEqual(0, _LLM_Menu_ProfileOverrideEnvelope(Bad))
}
Test("profiles codec: the override envelope keeps unknown members", _PRF_Envelope)





; ======================================
; ======================================
; ======= 3/ Candidate mutations =======
; ======================================
; ======================================

_PRF_DeleteCandidate() {
	Candidate := Map("user_profiles", [_PRF_Profile("u1"), _PRF_Profile("u2"), _PRF_Profile("u3")],
		"profile_id", "u2", "app_profile_overrides", Map("a", "u2", "b", "u3", "c", "u2"))
	AssertTrue(_LLM_Menu_DeleteProfileCandidate(Candidate, "u2"))
	AssertEqual(2, Candidate["user_profiles"].Length)
	AssertEqual("u1", Candidate["user_profiles"][1]["id"])
	AssertEqual("u3", Candidate["user_profiles"][2]["id"])
	AssertEqual("basic", Candidate["profile_id"], "the removed active profile falls back")
	AssertEqual(1, Candidate["app_profile_overrides"].Count)
	AssertEqual("u3", Candidate["app_profile_overrides"]["b"])

	Candidate := Map("user_profiles", [_PRF_Profile("u1"), _PRF_Profile("u2")], "profile_id", "raw")
	AssertTrue(_LLM_Menu_DeleteProfileCandidate(Candidate, "u1"), "overrides are optional")
	AssertEqual("raw", Candidate["profile_id"], "another active profile stays")
	AssertEqual("u2", Candidate["user_profiles"][1]["id"])

	Base := () => Map("user_profiles", [_PRF_Profile("u1")], "profile_id", "u1")
	Refused := [["candidate", [], "u1"], ["number id", Base(), 3], ["empty id", Base(), ""],
		["unknown id", Base(), "zz"]]
	Value := Base(), Value.Delete("user_profiles"), Refused.Push(["no profiles", Value, "u1"])
	Value := Base(), Value["user_profiles"] := Map(), Refused.Push(["profiles map", Value, "u1"])
	Value := Base(), Value.Delete("profile_id"), Refused.Push(["no active", Value, "u1"])
	Value := Base(), Value["profile_id"] := 2, Refused.Push(["active number", Value, "u1"])
	Value := Base(), Value["user_profiles"].Push("text"), Refused.Push(["text row", Value, "u1"])
	Value := Base(), Value["user_profiles"].Push(Map("label", "x")), Refused.Push(["row without id", Value, "u1"])
	Value := Base(), Value["user_profiles"].Push(Map("id", 4)), Refused.Push(["row number id", Value, "u1"])
	Value := Base(), Value["user_profiles"].Push(Map("id", "")), Refused.Push(["row empty id", Value, "u1"])
	Value := Base(), Value["user_profiles"].Push(_PRF_Profile("u1")), Refused.Push(["duplicate", Value, "u1"])
	Value := Base(), Value["app_profile_overrides"] := [], Refused.Push(["overrides array", Value, "u1"])
	for Vector in Refused {
		Target := Vector[2]
		Before := (Target is Map) && Target.Has("user_profiles") && Target["user_profiles"] is Array
			? Target["user_profiles"].Length : -1
		AssertEqual(0, _LLM_Menu_DeleteProfileCandidate(Target, Vector[3]) ? 1 : 0, Vector[1])
		if Before >= 0 {
			AssertEqual(Before, Target["user_profiles"].Length, Vector[1] . ": no removal")
			if Target.Has("profile_id") && Target["profile_id"] is String
				AssertEqual("u1", Target["profile_id"], Vector[1])
		}
	}
}
Test("profiles codec: removal drops the profile, its overrides and the active id", _PRF_DeleteCandidate)

_PRF_Prune() {
	State := Map("user_profiles", [_PRF_Profile("u1")],
		"app_profile_overrides", Map("keep-user", "u1", "keep-builtin", "translate_ja", "gone", "u9", "bad", 4))
	AssertEqual(1, _LLM_Menu_PruneOrphanProfileOverrides(State) ? 1 : 0)
	AssertEqual(2, State["app_profile_overrides"].Count)
	AssertTrue(State["app_profile_overrides"].Has("keep-user") && State["app_profile_overrides"].Has("keep-builtin"))
	AssertEqual(0, _LLM_Menu_PruneOrphanProfileOverrides(State) ? 1 : 0, "nothing left to prune")
	State["app_profile_overrides"]["one"] := "u9"
	AssertEqual(1, _LLM_Menu_PruneOrphanProfileOverrides(State) ? 1 : 0, "a single orphan is reported")
	Base := () => Map("user_profiles", [_PRF_Profile("u1")], "app_profile_overrides", Map("a", "u9"))
	Refused := [0]
	Value := Base(), Value.Delete("app_profile_overrides"), Refused.Push(Value)
	Value := Base(), Value["app_profile_overrides"] := [], Refused.Push(Value)
	for Change in [Map(), "x", ["text"], [Map("label", "x")], [Map("id", 3)], [Map("id", "")]] {
		Value := Base(), Value["user_profiles"] := Change, Refused.Push(Value)
	}
	Value := Base(), Value.Delete("user_profiles"), Refused.Push(Value)
	for Target in Refused {
		AssertEqual(0, _LLM_Menu_PruneOrphanProfileOverrides(Target) ? 1 : 0)
		if (Target is Map) && Target.Has("app_profile_overrides") && Target["app_profile_overrides"] is Map
			AssertEqual(1, Target["app_profile_overrides"].Count, "a refusal removes nothing")
	}
}
Test("profiles codec: orphan overrides are pruned, a malformed state is left alone", _PRF_Prune)

_PRF_SmallCandidates() {
	Profile := _PRF_Profile("u7", "Seven")
	Candidate := Map("user_profiles", [], "profile_id", "raw")
	AssertEqual(1, _LLM_Menu_AddProfileCandidate(Candidate, Profile) ? 1 : 0)
	AssertEqual("u7", Candidate["profile_id"])
	AssertEqual("Seven", Candidate["user_profiles"][1]["label"])
	AssertTrue(Candidate["user_profiles"][1] != Profile, "the candidate owns its copy")
	for Bad in [[Map("user_profiles", Map(), "profile_id", "raw"), Profile],
			[Map("user_profiles", [], "profile_id", "raw"), "text"]] {
		AssertEqual(0, _LLM_Menu_AddProfileCandidate(Bad[1], Bad[2]) ? 1 : 0)
		AssertEqual("raw", Bad[1]["profile_id"])
	}

	Candidate := Map("app_profile_overrides", Map(), "profile_id", "advanced")
	AssertEqual(1, _LLM_Menu_SetOverrideCandidate(Candidate, "slack") ? 1 : 0)
	AssertEqual("advanced", Candidate["app_profile_overrides"]["slack"])
	AssertEqual(0, _LLM_Menu_SetOverrideCandidate([], "slack") ? 1 : 0)
	AssertEqual(0, _LLM_Menu_SetOverrideCandidate(Map("app_profile_overrides", [], "profile_id", "x"), "slack") ? 1 : 0)

	Candidate := Map("app_profile_overrides", Map("a", "raw", "b", "basic"))
	AssertEqual(0, _LLM_Menu_ClearOverrideCandidate(Candidate, "c") ? 1 : 0)
	AssertEqual(2, Candidate["app_profile_overrides"].Count)
	AssertEqual(1, _LLM_Menu_ClearOverrideCandidate(Candidate, "a") ? 1 : 0)
	AssertEqual(1, Candidate["app_profile_overrides"].Count)
	AssertTrue(Candidate["app_profile_overrides"].Has("b"))
	AssertEqual(0, _LLM_Menu_ClearOverrideCandidate(Map("app_profile_overrides", "a"), "a") ? 1 : 0)
}
Test("profiles codec: add, override and clear change only the candidate", _PRF_SmallCandidates)

_PRF_ToggleAuto() {
	global _LLM_IndexCache
	Had := IsSet(_LLM_IndexCache)
	Saved := Had ? _LLM_IndexCache : 0
	try {
		_LLM_IndexCache := Map("big", _PRF_Info("chat", 8.0))
		Candidate := Map("auto_profile_for_model", false, "profile_id", "raw", "model", "big")
		AssertEqual(1, _LLM_Menu_ToggleAutoProfileCandidate(Candidate) ? 1 : 0)
		AssertEqual(1, Candidate["auto_profile_for_model"] ? 1 : 0)
		AssertEqual("batch_advanced", Candidate["profile_id"], "turning it on applies at once")
		Candidate["profile_id"] := "raw"
		AssertEqual(1, _LLM_Menu_ToggleAutoProfileCandidate(Candidate) ? 1 : 0)
		AssertEqual(0, Candidate["auto_profile_for_model"] ? 1 : 0)
		AssertEqual("raw", Candidate["profile_id"], "turning it off keeps the choice")
	} finally _LLM_IndexCache := Had ? Saved : unset
}
Test("profiles codec: toggling auto-detection applies it only when turned on", _PRF_ToggleAuto)

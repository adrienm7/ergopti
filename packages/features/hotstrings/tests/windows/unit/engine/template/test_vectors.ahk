; tests/unit/hotstrings/engine/template/test_vectors.ahk

; ==============================================================================
; MODULE: Hotstring Template Corpus (AutoHotkey port)
; DESCRIPTION:
; Replays _shared/tests/corpus/hotstrings/template_vectors.json through the
; AutoHotkey port of the template engine (hotstrings/engine/template/), as the
; Lua engine (_shared/tests/lua/hotstrings/template_vectors_contract.lua) and the
; JavaScript port (tools/test/test-hotstring-template-vectors.cjs) do, so the
; three cannot drift. Every parse vector must give the same verdict, reason,
; code point position and offending name; every render vector the same
; operation list and commits, or the same refusal.
;
; FEATURES & RATIONALE:
; 1. One test per vector, each bound to its own vector with .Bind: a closure
;    over the loop variable would read the last vector only.
; 2. The env follows the corpus description: a vector's env replaces the base
;    keys and merges `values` key by key; `random` returns
;    min + random_offset mod (max - min + 1); a `{ repeat: [text, n] }` value
;    expands.
; 3. The limits are the registry's: a test shrinks one in a copy of the decoded
;    registry and sees the engine refuse, which a hand-copied limit would not.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Corpus env =======
; =============================
; =============================

_TTV_Corpus() {
	static Corpus := ""
	global _SharedDir
	if !IsObject(Corpus)
		Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\template_vectors.json", "UTF-8"))
	return Corpus
}

; The text of a provider value entry (a repeat spec expands).
_TTV_ValueOf(Raw) {
	if (Raw is Map)
		return HsTplRepeat(Raw["repeat"][1], Raw["repeat"][2])
	return Raw
}

_TTV_Random(Offset, Low, High) {
	return Low + Mod(Offset, High - Low + 1)
}

; The deterministic stand-in of the cryptographic generator: Step times the call number.
_TTV_SecureRandom(Step, Calls, Low, High) {
	if !Step
		return ""
	Calls.Count += 1
	return Low + Mod(Step * Calls.Count, High - Low + 1)
}

_TTV_Counter(Counters, Name) {
	return Counters.Get(Name, "")
}

_TTV_Uuid(Value) {
	return Value
}

; The env of one render vector: the base merged with its overrides.
_TTV_Env(Overrides) {
	Spec := _TTV_Corpus()["env"].Clone()
	Values := Spec["values"].Clone()
	for Key, Value in Overrides {
		if (Key != "values")
			Spec[Key] := Value
	}
	if Overrides.Has("values") {
		for Key, Value in Overrides["values"]
			Values[Key] := Value
	}
	Prefetched := Map()
	for Key, Entry in Values {
		Prefetched[Key] := Entry.Has("value") ? Map("value", _TTV_ValueOf(Entry["value"]))
			: Map("reason", Entry["reason"])
	}
	return {
		Os: Spec["os"],
		Now: Spec["now"],
		Timestamp: Spec["timestamp"],
		Lang: Spec["lang"],
		Provider: HsTplValuesProvider(Prefetched),
		Uuid: _TTV_Uuid.Bind(Spec["uuid"]),
		Random: _TTV_Random.Bind(Spec["random_offset"]),
		SecureRandom: _TTV_SecureRandom.Bind(Spec["secure_step"], { Count: 0 }),
		Counter: _TTV_Counter.Bind(Spec.Get("counters", Map()))
	}
}

; A canonical text of plain data, so a mismatch prints both sides.
_TTV_Canon(Value) {
	if (Value is Map) {
		Out := "{"
		for Key, Item in Value
			Out .= (Out == "{" ? "" : ",") . JsonStringLiteral(Key) . ":" . _TTV_Canon(Item)
		return Out . "}"
	}
	if (Value is Array) {
		Out := "["
		for Item in Value
			Out .= (Out == "[" ? "" : ",") . _TTV_Canon(Item)
		return Out . "]"
	}
	if (Value is String)
		return JsonStringLiteral(Value)
	return Type(Value) . ":" . Value
}

; Asserts a refusal's offending name, absent when the corpus gives none.
_TTV_AssertName(Vector, Result) {
	Id := Vector["name"]
	AssertEqual(Vector.Has("name_hint"), Result.Has("name"), Id . ": whether the refusal names its offender")
	if Vector.Has("name_hint")
		AssertEqual(Vector["name_hint"], Result["name"], Id . ": offending name")
}





; ================================
; ================================
; ======= 2/ Corpus replay =======
; ================================
; ================================

_TTV_Parse(Vector) {
	Id := Vector["name"]
	Result := HsTplCompile(HsTplSharedRegistry(), Vector["template"], Vector.Get("os", ""))
	if Vector.Get("ok", false) {
		AssertTrue(Result["ok"], Id . ": expected a valid template, got " . Result.Get("reason", ""))
		return
	}
	AssertFalse(Result["ok"], Id . ": expected the refusal " . Vector["reason"])
	AssertEqual(Vector["reason"], Result["reason"], Id . ": reason")
	AssertEqual(Vector["pos"], Result["pos"], Id . ": position")
	_TTV_AssertName(Vector, Result)
}

_TTV_Render(Vector) {
	Id := Vector["name"]
	Registry := HsTplSharedRegistry()
	Compiled := HsTplCompile(Registry, Vector["template"], Vector.Get("os", ""))
	AssertTrue(Compiled["ok"], Id . ": the template must compile, got " . Compiled.Get("reason", ""))
	Overrides := Vector.Has("env") ? Vector["env"].Clone() : Map()
	if Vector.Has("os")
		Overrides["os"] := Vector["os"]
	Result := HsTplRender(Registry, Compiled, _TTV_Env(Overrides))
	if Vector.Has("refusal") {
		AssertFalse(Result["ok"], Id . ": expected the refusal " . Vector["refusal"])
		AssertEqual(Vector["refusal"], Result["reason"], Id . ": reason")
		_TTV_AssertName(Vector, Result)
		return
	}
	AssertTrue(Result["ok"], Id . ": rendered with the refusal " . Result.Get("reason", ""))
	AssertEqual(_TTV_Canon(Vector["ops"]), _TTV_Canon(Result["ops"]), Id . ": operations")
	AssertEqual(_TTV_Canon(Vector["commits"]), _TTV_Canon(Result["commits"]), Id . ": commits")
}

for _TTV_Vector in _TTV_Corpus()["parse"]
	Test("hotstring template corpus: parse " . _TTV_Vector["name"] . " (template-vectors)",
		_TTV_Parse.Bind(_TTV_Vector))
for _TTV_Vector in _TTV_Corpus()["render"]
	Test("hotstring template corpus: render " . _TTV_Vector["name"] . " (template-vectors)",
		_TTV_Render.Bind(_TTV_Vector))

_TTV_CorpusSize() {
	Corpus := _TTV_Corpus()
	Assert(Corpus["parse"].Length >= 67, "the corpus lists its parse vectors")
	Assert(Corpus["render"].Length >= 130, "the corpus lists its render vectors")
}
Test("hotstring template corpus: every vector is replayed (template-vectors)", _TTV_CorpusSize)





; ===================================
; ===================================
; ======= 3/ Driver interface =======
; ===================================
; ===================================

; The provider calls come out once each, in first-use order, conditions included.
_TTV_Requirements() {
	Registry := HsTplSharedRegistry()
	Compiled := HsTplCompile(Registry, "{clipboard}{domain}{url}{pi:first_name}{if:selection}x{/if}"
		. "{clipboard_history:2}{file:a.txt}{clipboard|upper}", "windows")
	AssertTrue(Compiled["ok"], "the requirements template compiles")
	Needs := HsTplRequirements(Compiled, &Acts)
	AssertEqual('[{"argument":"","name":"clipboard"},{"argument":"","name":"url"},'
		. '{"argument":"first_name","name":"pi"},{"argument":"","name":"selection"},'
		. '{"argument":"2","name":"clipboard_history"},{"argument":"a.txt","name":"file"}]',
		_TTV_Canon(Needs), "the provider calls")
	AssertFalse(Acts, "typing text only does not act on the desktop")
	HsTplRequirements(HsTplCompile(Registry, "a{key:mod+v}"), &Acts)
	AssertTrue(Acts, "a key press acts on the desktop")
	HsTplRequirements(HsTplCompile(Registry, "{clipboard|open}"), &Acts)
	AssertTrue(Acts, "a sink filter acts on the desktop")
	AssertTrue(HsTplIsSecret(HsTplCompile(Registry, "a{if:clipboard}{password|upper}{/if}")),
		"a password anywhere makes the template secret")
	AssertFalse(HsTplIsSecret(Compiled), "a template without a password is not secret")
}
Test("hotstring template engine: requirements list each provider call once (template-vectors)",
	_TTV_Requirements)

; A value the driver did not prefetch is unavailable; a prefetched reason passes through.
_TTV_ValuesProvider() {
	Provider := HsTplValuesProvider(Map(HsTplProviderKey("clipboard"), Map("value", "x"),
		HsTplProviderKey("pi", "email_address"), Map("reason", "unavailable")))
	AssertEqual("clipboard:", HsTplProviderKey("clipboard"), "the key of a provider without argument")
	AssertEqual("x", Provider.Call("clipboard")["value"], "a prefetched value is served")
	AssertEqual("unavailable", Provider.Call("pi", "email_address")["reason"], "a prefetched reason is served")
	AssertEqual("unavailable", Provider.Call("url")["reason"], "a value not prefetched is unavailable")
}
Test("hotstring template engine: the values provider serves the prefetched values (template-vectors)",
	_TTV_ValuesProvider)

; The engine reads its limits from the registry it is given, not from a copy.
_TTV_LimitsFromRegistry() {
	global _SharedDir
	Data := JsonParse(FileRead(_SharedDir . "\hotstrings\data\template_variables.json", "UTF-8"))
	Shared := HsTplSharedRegistry()
	AssertEqual(Data["limits"]["template_max_chars"], Shared.Limits["template_max_chars"],
		"the shared registry is the JSON file")
	AssertTrue(HsTplCompile(Shared, "abcdef")["ok"], "six characters fit the shipped limit")
	AssertTrue(HsTplCompile(Shared, "{repeat:3}a{/repeat}")["ok"], "three repeats fit the shipped limit")
	Data["limits"]["repeat_max"] := 2
	Result := HsTplCompile(HsTplRegistry(Data), "{repeat:3}a{/repeat}")
	AssertEqual("bad_argument", Result.Get("reason", ""), "a smaller repeat limit refuses")
	Data["limits"]["template_max_chars"] := 5
	Result := HsTplCompile(HsTplRegistry(Data), "abcdef")
	AssertEqual("template_too_long", Result.Get("reason", ""), "a smaller template limit refuses")
}
Test("hotstring template engine: every limit is read from the registry (template-vectors)", _TTV_LimitsFromRegistry)

; A malformed registry fails at load, never at the first expansion.
_TTV_RegistryFailsFast() {
	global _SharedDir
	Data := JsonParse(FileRead(_SharedDir . "\hotstrings\data\template_variables.json", "UTF-8"))
	Data.Delete("limits")
	AssertThrows(() => HsTplRegistry(Data), "a registry without limits is refused")
	AssertThrows(() => HsTplRegistry(Map("version", 2)), "another registry version is refused")
}
Test("hotstring template engine: a malformed registry is refused when it loads (template-vectors)",
	_TTV_RegistryFailsFast)

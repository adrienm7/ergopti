; tests/unit/hotstrings/engine/template/test_several_results.ahk

; ==============================================================================
; MODULE: Hotstring Template Results (AutoHotkey port)
; DESCRIPTION:
; Replays _shared/tests/corpus/hotstrings/template_results_vectors.json: which
; entries with several results load, what a draw takes after the last one, and
; what the list shows of a result before it is chosen, as the Lua engine and the
; JavaScript port do.
; ==============================================================================

#Requires AutoHotkey v2.0

_TSR_Corpus() {
	static Corpus := ""
	global _SharedDir
	if !IsObject(Corpus)
		Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\template_results_vectors.json", "UTF-8"))
	return Corpus
}

_TSR_Admit(Vector) {
	Id := Vector["name"]
	Entry := Vector["entry"]
	Refusal := 0
	Arguments := [Entry["output"], Entry.Get("template", false) ? 1 : 0, Entry.Has("action"), &Refusal]
	if Entry.Has("alternatives")
		Arguments.Push(Entry["alternatives"])
	else if Entry.Has("pick")
		Arguments.Push(unset)
	if Entry.Has("pick")
		Arguments.Push(Entry["pick"])
	Compiled := HsTplAdmitEntry(Arguments*)
	if Vector.Has("reason") {
		AssertEqual(0, Compiled, Id . ": refused")
		AssertEqual(Vector["reason"], Refusal["reason"], Id . ": reason")
		AssertEqual(Vector.Get("pos", 0), Refusal["pos"], Id . ": position")
		AssertEqual(Vector.Get("name_hint", ""), Refusal["name"], Id . ": offending name")
		AssertEqual(Vector.Get("result", 0), Refusal["result"], Id . ": offending result")
		return
	}
	AssertTrue(IsObject(Compiled), Id . ": admitted, got " . (IsObject(Refusal) ? Refusal["reason"] : ""))
	AssertEqual(Vector["count"], Compiled["results"].Length, Id . ": results")
	AssertEqual(Vector["pick"], Compiled["pick"], Id . ": pick")
	AssertEqual(Vector.Get("secret", false) ? true : false, HsTplIsSecret(Compiled), Id . ": secret")
}

_TSR_Draw(Vector) {
	Source := (Low, High) => Low + Mod(Vector["offset"], High - Low + 1)
	AssertEqual(Vector["index"], HsTplDrawResult(Vector["count"], Vector.Get("last", 0), Source),
		"never the last result again")
}

_TSR_Forbidden(What, *) {
	throw Error("a preview must not ask for " . What)
}

_TSR_Preview(Vector) {
	Id := Vector["name"]
	Registry := HsTplSharedRegistry()
	Compiled := HsTplCompile(Registry, Vector["template"], "linux")
	for Need in HsTplPreviewRequirements(Registry, Compiled)
		AssertTrue(Need["name"] == "clipboard" || Need["name"] == "app", Id . ": reads " . Need["name"])
	Values := Map("clipboard:", Map("value", "clip"), "app:", Map("value", ""))
	Result := HsTplPreview(Registry, Compiled, { Os: "linux", Lang: "en", Timestamp: 1796115907,
		Now: Map("year", 2026, "month", 12, "day", 1, "hour", 9, "min", 5, "sec", 7),
		Provider: HsTplValuesProvider(Values), Uuid: _TSR_Forbidden.Bind("an identifier"),
		Random: _TSR_Forbidden.Bind("a random number"), SecureRandom: _TSR_Forbidden.Bind("a password"),
		Counter: _TSR_Forbidden.Bind("a counter") })
	AssertEqual(Vector.Get("text", ""), Result.Get("text", ""), Id . ": preview")
	AssertEqual(Vector.Get("reason", ""), Result.Get("reason", ""), Id . ": preview refusal")
}

for _TSR_Vector in _TSR_Corpus()["admit"]
	Test("hotstring results corpus: admit " . _TSR_Vector["name"] . " (template-results)", _TSR_Admit.Bind(_TSR_Vector))
for _TSR_Index, _TSR_Vector in _TSR_Corpus()["draw"]
	Test("hotstring results corpus: draw " . _TSR_Index . " (template-results)", _TSR_Draw.Bind(_TSR_Vector))
for _TSR_Vector in _TSR_Corpus()["preview"]
	Test("hotstring results corpus: preview " . _TSR_Vector["name"] . " (template-results)",
		_TSR_Preview.Bind(_TSR_Vector))

_TSR_CorpusSize() {
	Corpus := _TSR_Corpus()
	Assert(Corpus["admit"].Length >= 15 && Corpus["draw"].Length >= 10 && Corpus["preview"].Length >= 6,
		"the corpus lists its vectors")
	Compiled := HsTplCompile(HsTplSharedRegistry(), "{random:#Mes signatures}")
	AssertEqual("random", Compiled["draw"].from, "a whole output names its draw")
	AssertEqual("Mes signatures", Compiled["draw"].category, "and its category")
}
Test("hotstring results corpus: every vector is replayed (template-results)", _TSR_CorpusSize)

; hotstrings/engine/template/results.ahk

; ==============================================================================
; MODULE: Hotstring Entries With Several Results
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/results.lua: admits
; a template entry whose `alternatives` hold more outputs, draws one of them,
; and writes the one-line preview the list at the caret shows.
;
; FEATURES & RATIONALE:
; 1. Same closed refusals as the Lua module, whose header explains the rules.
; 2. The random source is passed in, so the suite tests the draw without chance.
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\api.ahk





; ============================
; ============================
; ======= 1/ Admission =======
; ============================
; ============================

; Whether an entry names the keys this module reads.
; @param {Map} Entry The entry, or 0.
; @returns {Boolean}
HsTplHasSeveral(Entry) {
	return Entry is Map && (Entry.Has("alternatives") || Entry.Has("pick"))
}

; Whether the two keys hold values the personal file can store: a list of texts and a mode.
; @param {Map} Entry A row of the editor model.
; @returns {Boolean}
HsTplResultsSaveable(Entry) {
	if (Entry.Has("pick") && !(Entry["pick"] is String))
		return false
	if !Entry.Has("alternatives")
		return true
	if !(Entry["alternatives"] is Array)
		return false
	for Item in Entry["alternatives"] {
		if !(IsSet(Item) && Item is String)
			return false
	}
	return true
}

; The results of an entry as texts, or "" when the list is malformed: it must
; hold texts, none empty and none written twice.
_HsTplResultTexts(Output, Alternatives, Limits) {
	if (!(Alternatives is Array) || Alternatives.Length == 0 || Alternatives.Length + 1 > Limits["results_max"])
		return ""
	Texts := [Output]
	Texts.Push(Alternatives*)
	Seen := Map()
	for Item in Texts {
		if (!(Item is String) || Item == "" || Seen.Has(Item))
			return ""
		Seen[Item] := true
	}
	return Texts
}

; Admits an entry with several results and compiles each.
; @param {Object} Registry From HsTplRegistry.
; @param {String} Output The first result.
; @param {Any} Alternatives The other results; anything but a list of texts is refused.
; @param {Any} Pick "choose" or "random"; anything else is refused.
; @param {String} Os The system whose availability is checked.
; @returns {Map} ok = true with results, pick and secret, or ok = false with reason,
;   and pos, name and result (its 1-based place) when one text is broken.
HsTplCompileResults(Registry, Output, Alternatives, Pick, Os) {
	Texts := _HsTplResultTexts(Output, Alternatives, Registry.Limits)
	if !IsObject(Texts)
		return Map("ok", false, "reason", "bad_alternatives")
	Mode := ""
	for Known in Registry.Data["pick_modes"] {
		if ((Pick is String) && Known == Pick)
			Mode := Known
	}
	if (Mode == "")
		return Map("ok", false, "reason", "bad_pick")
	Results := []
	Secret := false
	for Index, Item in Texts {
		Compiled := HsTplCompile(Registry, Item, Os)
		if (Compiled["ok"] && IsObject(Compiled["draw"]))
			Compiled := Map("ok", false, "reason", "not_whole_output", "pos", 1, "name", Compiled["draw"].from)
		if !Compiled["ok"] {
			Compiled["result"] := Index
			return Compiled
		}
		Results.Push(Compiled)
		Secret := Secret || Compiled["secret"]
	}
	return Map("ok", true, "results", Results, "texts", Texts, "pick", Mode, "secret", Secret, "draw", "")
}





; =======================================
; =======================================
; ======= 2/ Drawing and previews =======
; =======================================
; =======================================

; Draws an index, never the last one when there is another.
; @param {Integer} Count How many results there are, at least 1.
; @param {Integer} Last The index drawn before, 0 when none.
; @param {Func} RandomSource (Low, High) -> integer, inclusive.
; @returns {Integer}
HsTplDrawResult(Count, Last, RandomSource) {
	if (Count == 1 || Last < 1 || Last > Count)
		return RandomSource.Call(1, Count)
	Index := RandomSource.Call(1, Count - 1)
	return Index >= Last ? Index + 1 : Index
}

; Takes the result an entry in random mode types now; any other compiled entry
; is returned as it is. The index is remembered on the compiled entry, in
; memory, only when Typed is called: a refused draw may come again.
; @param {Map} Compiled From HsTplCompile or HsTplCompileResults.
; @param {Func} RandomSource (Low, High) -> integer, inclusive.
; @param {Func} Typed Set to a Func to call once the text landed.
; @returns {Map} The compiled template to render.
HsTplTakeResult(Compiled, RandomSource, &Typed) {
	Typed := () => 0
	if !Compiled.Has("results")
		return Compiled
	if (Compiled["pick"] != "random")
		throw ValueError("a choice is made by the user, not drawn")
	Index := HsTplDrawResult(Compiled["results"].Length, Compiled.Get("last", 0), RandomSource)
	Typed := () => Compiled["last"] := Index
	return Compiled["results"][Index]
}

; One line for an operation list: its text, Enter and Tab as signs, any other key
; or effect in brackets.
; @param {Array} Ops
; @returns {String}
HsTplDescribeOps(Ops) {
	static Marks := Map("enter", "↵", "tab", "⇥")
	Out := ""
	for Op in Ops {
		if Op.Has("key")
			Out .= Marks.Get(Op["key"], "[" . Op["key"] . "]")
		else if (Op.Has("open") || Op.Has("workflow"))
			Out .= "[" . (Op.Has("open") ? Op["open"] : Op["workflow"]) . "]"
		else
			Out .= Op.Has("text") ? Op["text"] : Op.Get("paste", "")
	}
	return StrReplace(RegExReplace(Out, "\r?\n", Marks["enter"]), "`t", Marks["tab"])
}

; One line that shows what a template would type now. A variable the registry
; marks `preview: "name"` (a password, a random draw, a counter, the selection)
; shows its name between ‹ ›, and nothing is counted or drawn.
; @param {Object} Registry From HsTplRegistry.
; @param {Map} Compiled A successful HsTplCompile result.
; @param {Object} Env As for HsTplRender.
; @returns {Map} ok = true with text, or ok = false with the render refusal.
HsTplPreview(Registry, Compiled, Env) {
	Shown := Env.Clone()
	Shown.Preview := true
	Result := HsTplRender(Registry, Compiled, Shown)
	return Result["ok"] ? Map("ok", true, "text", HsTplDescribeOps(Result["ops"])) : Result
}

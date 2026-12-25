; tests/unit/ai/prediction/flow/test_prediction_display_surface.ahk

; ==============================================================================
; MODULE: What the Prediction Tooltip Receives (Windows)
; DESCRIPTION:
; What the engine hands the tooltip port to draw: the info bar and its pieces,
; the loading placeholder, and the slots with what their lines read.
;
; FEATURES & RATIONALE:
; 1. The fixture is that of test_prediction_request_admission.ahk; the current
;    request is number 40, typed in this process' own window.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared fixture =======
; =================================
; =================================

; Settings of an engine whose request 40 is current and owns a source.
_LXC_Settings(Extra := 0) {
	Settings := Map("active_request_signature", "current",
		"request_accept_source", Map("request_id", 40, "hwnd", A_ScriptHwnd, "control", 7, "app_name", "editor.exe"))
	if Extra {
		for Key, Value in Extra
			Settings[Key] := Value
	}
	return Settings
}

; Hands the slots of request 40 to the renderer.
_LXC_Paint(Slots, Final := false, Active := 1, Edits := "", Ctx := "Je vais au ") {
	LLM_Engine_OnResults(Slots, Ctx, Active, Final, 40, "current", Edits)
}

; The pieces of an info bar on one line; "none" when there is nothing to show.
_LXC_Bar(Spec) {
	Parts := LLM_InfoBar_Parts(Spec)
	if (Parts is Integer && Parts == 0)
		return "none"
	Text := ""
	for Index, Part in Parts
		Text .= (Index == 1 ? "" : " / ") . Part
	return Text
}





; ===============================
; ===============================
; ======= 2/ The info bar =======
; ===============================
; ===============================

_LXC_InfoBarPieces() {
	for Index, Row in [
			[Map(), "none"], [Map("model", "m"), "m"],
			[Map("model", "m", "backend", "b", "profile_label", "Mine — long"), "m / b / Mine"],
			[Map("backend", "b"), "b"], [Map("backend", "b", "require_model", true), "none"],
			[Map("model", "m", "require_model", true), "m"], [Map("model", "", "profile_label", "Mine"), "Mine"],
			[Map("model", "m", "position", Map("index", 1, "count", 1)), "m"],
			[Map("model", "m", "position", Map("index", 1, "count", 2)), "m / 1/2"],
			[Map("position", Map("index", 2, "count", 3)), "2/3"]]
		AssertEqual(Row[2], _LXC_Bar(Row[1]), "info bar " . Index)
	Refusal := "ValueError: position must be { index, count } numbers"
	for Index, Position in ["1/2", Map(), Map("index", 1), Map("count", 2),
			Map("index", "1", "count", 2), Map("index", 1, "count", "2"), Map("index", "x", "count", 2),
			Map("index", 1, "count", "x"), Map("index", [], "count", 2), Map("index", 1, "count", [])]
		AssertEqual(Refusal, _LXA_Outcome(LLM_InfoBar_Parts.Bind(Map("model", "m", "position", Position))),
			"malformed position " . Index)
}
Test("LLM info bar: model, backend, prompt and position, each only when known", _LXC_InfoBarPieces)

_LXC_InfoBarText() {
	AssertEqual("m — b — Mine", _LLM_Engine_BuildInfoBarText("m", "b", "Mine — long"))
	AssertEqual("m", _LLM_Engine_BuildInfoBarText("m"))
	AssertEqual("", _LLM_Engine_BuildInfoBarText("", "b", "Mine"), "without a model there is no bar")
	AssertEqual(0, _LLM_Engine_InfoBarParts("", "b").Length)
	AssertEqual("", _LLM_Engine_JoinInfoBarParts([]))
}
Test("LLM info bar: the pieces are joined with dashes, and need a model", _LXC_InfoBarText)

_LXC_ShortLabels() {
	for Index, Row in [["Mine", "Mine"], ["  Mine  ", "Mine"], ["Mine — a long story", "Mine"],
			["Mine— x — y", "Mine"], ["Mine —", "Mine"], ["— a story", "— a story"], ["— a —", "— a"],
			["—", ""], ["", ""], ["   ", ""], [5, ""], [Map(), ""], ["Mi-ne", "Mi-ne"]]
		AssertEqual(Row[2], _LLM_Engine_TrimProfileLabel(Row[1]), "label " . Index)
}
Test("LLM info bar: a prompt's label is cut at its dash", _LXC_ShortLabels)

_LXC_PromptNames() {
	_LXA_Run(Map(), (*) => _LXC_AssertPromptNames())
}
_LXC_AssertPromptNames() {
	AssertEqual("Mine", _LLM_Engine_ProfileLabel(Map("label", "Mine"), "basic"), "its own label first")
	AssertEqual(t("llm.profile.basic.label"), _LLM_Engine_ProfileLabel(Map("id", "basic"), "basic"),
		"a built-in prompt goes by its menu name")
	AssertEqual(t("llm.profile.basic.label"), _LLM_Engine_ProfileLabel("", "basic"))
	AssertEqual("", _LLM_Engine_ProfileLabel("", ""), "nothing names nothing")
	AssertEqual("", _LLM_Engine_ProfileLabel(Map(), ""))
}
Test("LLM info bar: a prompt goes by its own label, else by the menu's", _LXC_PromptNames)

_LXC_AnsweringModel() {
	for Index, Row in [["ollama", "Ollama 🦙", "local"], ["mlx", "MLX 🚀", "local"], ["api", "", "model-a"], ["other", "", "local"]]
		_LXA_Run(Map("backend", Row[1], "model", "local"), _LXC_AssertAnsweringModel.Bind(Row[2], Row[3]))
	_LXA_Run(Map("model", "local"), _Bare)
	_Bare(World) {
		global _LLM_Engine
		_LLM_Engine.Delete("backend")
		_LXC_AssertAnsweringModel("Ollama 🦙", "local", World)
		_LLM_Engine.Delete("model")
		AssertEqual("", _LLM_Engine_InfoBarModel(), "no model chosen, none named")
		_LLM_Engine["backend"] := "api", _LLM_Engine["api_entries"] := []
		AssertEqual("", _LLM_Engine_InfoBarModel(), "no API entry, no model")
	}
}
_LXC_AssertAnsweringModel(Label, Model, World) {
	AssertEqual(Label, _LLM_Engine_ResolveBackendLabel())
	AssertEqual(Model, _LLM_Engine_InfoBarModel())
}
Test("LLM info bar: it names the model that answers and its backend", _LXC_AnsweringModel)

; The options pushed before each paint, from the settings and the request.
_LXC_DisplayOptions() {
	Settings := _LXC_Settings(Map("show_info_bar", true, "user_profiles", [Map("id", "mine", "label", "Mine — long",
		"system_single", "{context}")], "profile_id", "mine", "nav_modifiers", "alt", "val_modifiers", "ctrl", "pred_indent", "3"))
	_LXA_Run(Settings, _Body)
	_Body(World) {
		global _LLM_Engine
		_LXC_Paint(["un", "deux"])
		Opts := World.Last("show")["opts"]
		AssertTrue(Opts["show_info_bar"] == true)
		AssertEqual("model-a — Mine", Opts["info_model"])
		AssertEqual(2, Opts["info_parts"].Length)
		AssertEqual("Mine", Opts["info_parts"][2])
		AssertEqual(2, Opts["slot_count"])
		AssertEqual("alt", Opts["nav_modifiers"])
		AssertEqual("ctrl", Opts["val_modifiers"])
		AssertEqual(3, Opts["pred_indent"])
		AssertEqual("Integer", Type(Opts["pred_indent"]))
		for Key in ["nav_modifiers", "val_modifiers", "pred_indent", "profile_id"]
			_LLM_Engine.Delete(Key)
		_LXC_Paint([])
		Opts := World.Last("show")["opts"]
		AssertEqual("model-a", Opts["info_model"], "a prompt that cannot be read is not named")
		AssertEqual(1, Opts["slot_count"], "an empty paint still counts one line")
		AssertEqual("", Opts["nav_modifiers"])
		AssertEqual("", Opts["val_modifiers"])
		AssertEqual(0, Opts["pred_indent"])
		_LLM_Engine["show_info_bar"] := false
		_LXC_Paint(["un"])
		Opts := World.Last("show")["opts"]
		AssertTrue(Opts["show_info_bar"] == false)
		AssertEqual(0, Opts["info_parts"].Length)
		AssertEqual("", Opts["info_model"])
		_LLM_Engine.Delete("show_info_bar")
		_LXC_Paint(["un"])
		AssertTrue(World.Last("show")["opts"]["show_info_bar"] == false)
	}
}
Test("LLM display options: each paint gets the bar, the keys and the indent of the settings", _LXC_DisplayOptions)

; The prompt named is the one that answers this request.
_LXC_NamedPrompt() {
	Settings := _LXC_Settings(Map("show_info_bar", true, "user_profiles", [Map("id", "mine", "label", "Mine")]))
	_LXA_Run(Settings, _Body)
	_Body(World) {
		global _LLM_Engine
		_LXC_AssertPrompt(World, Trim(StrSplit(t("llm.profile.basic.label"), "—")[1]), "the active built-in prompt")
		_LLM_Engine["request_prompt_override"] := Map("request_id", 40, "profile_id", "mine")
		_LXC_AssertPrompt(World, "Mine", "the prompt this request names")
		_LLM_Engine["request_prompt_override"] := Map("request_id", 40, "profile_id", "translate", "translation_target", "en")
		_LXC_AssertPrompt(World, LLM_Translate_PredictionProfile("en")["label"], "the language it translates into")
		_LLM_Engine["request_prompt_override"] := Map("request_id", 39, "profile_id", "mine")
		_LXC_AssertPrompt(World, Trim(StrSplit(t("llm.profile.basic.label"), "—")[1]), "an older request's prompt")
		_LLM_Engine.Delete("request_id")
		for OlderId in [1, -2] {
			_LLM_Engine["request_prompt_override"] := Map("request_id", OlderId, "profile_id", "mine")
			_LLM_Engine_ApplyTooltipDisplayOpts()
			AssertFalse(World.Tooltip.Opts["info_parts"][2] == "Mine", "with no request, no prompt is current")
		}
		AssertEqual(1, World.Tooltip.Opts["slot_count"], "one line unless told otherwise")
	}
}
_LXC_AssertPrompt(World, Expected, Why) {
	_LXC_Paint(["un"])
	AssertEqual(Expected, World.Last("show")["opts"]["info_parts"][2], Why)
}
Test("LLM display options: the bar names the prompt that answers this request", _LXC_NamedPrompt)





; ==========================================
; ==========================================
; ======= 3/ The loading placeholder =======
; ==========================================
; ==========================================

_LXC_LoadingOwner() {
	_LXA_Run(_LXC_Settings(), _Body)
	_Body(World) {
		global _LLM_Engine
		_LLM_Engine_ShowLoadingTooltip()
		AssertEqual("loading", World.Order())
		AssertEqual(1, World.Tooltip.Opts["slot_count"])
		Meta := World.Last("loading")["meta"]
		AssertEqual(40, Meta["offer_id"])
		AssertEqual(A_ScriptHwnd . "/7", _LXA_Pair(Meta["accept_source"]))
		AssertEqual("editor.exe", Meta["app_name"])
		AssertTrue(Meta["render_guard"].Call(), "the paint may commit while its request is current")
		_LLM_Engine["request_id"] := 41
		AssertFalse(Meta["render_guard"].Call(), "and not after a newer one")
		_LLM_Engine_ShowLoadingTooltip()
		Meta := World.Last("loading")["meta"]
		AssertEqual("", Meta["accept_source"], "a request without a source of its own offers none")
		AssertEqual("", Meta["app_name"])
		_LLM_Engine.Delete("request_id"), _LLM_Engine.Delete("active_request_signature")
		_LLM_Engine_ShowLoadingTooltip()
		Meta := World.Last("loading")["meta"]
		AssertEqual(0, Meta["offer_id"])
		AssertTrue(Meta["render_guard"].Call(), "an engine that never fired owns its empty identity")
	}
}
Test("LLM loading: the placeholder belongs to the request it announces", _LXC_LoadingOwner)

; It never covers a prediction, unless a withdrawn row must leave.
_LXC_LoadingYields() {
	for Index, Row in [
			; visible, loading, replace, inline, hotstring, shown
			[false, false, false, false, false, true], [true, true, false, false, false, true],
			[true, false, false, false, false, false], [true, false, true, false, false, true],
			[false, false, false, true, false, false], [false, false, false, false, true, false]]
		_LXA_Run(_LXC_Settings(Map("inline_autotype", Row[4])), _LXC_AssertLoading.Bind(Index, Row))
}
_LXC_AssertLoading(Index, Row, World) {
	global _TooltipActiveSurface
	World.Tooltip.Visible := Row[1], World.Tooltip.Loading := Row[2]
	_TooltipActiveSurface := Row[5] ? {} : 0
	_LLM_Engine_ShowLoadingTooltip(Row[3])
	AssertEqual(Row[6] ? "loading" : "", World.Order(), "loading case " . Index)
}
Test("LLM loading: the placeholder leaves predictions, hotstrings and inline mode alone", _LXC_LoadingYields)





; ======================================
; ======================================
; ======= 4/ What the lines read =======
; ======================================
; ======================================

; One recorded reading, as the parser hands it over.
_LXC_Reading(Words, Bold := unset) {
	Reading := Map("chunks", [{ type: "equal", text: "va" }], "nw", Words, "has_corrections", true)
	if IsSet(Bold)
		Reading["disable_bold"] := Bold
	return Reading
}

_LXC_RecordedReadings() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		_LLM_Engine_RememberSlotDisplays("Je va", Map("is", _LXC_Reading(" là"), "", _LXC_Reading("vide")))
		Slot := _LLM_Engine_DisplaySlot("is", "Je va")
		AssertEqual("is", Slot.Text)
		AssertEqual("va", Slot.Chunks[1].text)
		AssertEqual(" là", Slot.NextWords)
		AssertTrue(Slot.HasCorrections == true)
		AssertTrue(Slot.DisableBold == false, "bold is on unless the reading says otherwise")
		AssertEqual("", _LLM_Engine_DisplaySlot("", "Je va"), "an empty slot has no line of its own")
		AssertEqual("es", _LLM_Engine_DisplaySlot("es", "Je va"), "a text never read stays plain")
		AssertEqual("is", _LLM_Engine_DisplaySlot("is", "je va"), "the context is compared with its case")
		_LLM_Engine_RememberSlotDisplays("Je va", Map("is", _LXC_Reading(" ici"), "es", _LXC_Reading(" loin", true)))
		AssertEqual(" là", _LLM_Engine_DisplaySlot("is", "Je va").NextWords, "the first reading of a text wins")
		AssertTrue(_LLM_Engine_DisplaySlot("es", "Je va").DisableBold == true)
		_LLM_Engine_RememberSlotDisplays("je va", Map("as", _LXC_Reading(" bien")))
		AssertEqual("is", _LLM_Engine_DisplaySlot("is", "je va"), "another context drops the older readings")
		AssertTrue(IsObject(_LLM_Engine_DisplaySlot("as", "je va")))
		_LLM_Engine_ForgetSlotDisplays()
		AssertEqual("as", _LLM_Engine_DisplaySlot("as", "je va"))
		AssertEqual("", _LLM_Engine_SlotDisplayStore().Ctx, "the typed text itself is forgotten")
		AssertEqual(0, _LLM_Engine_SlotDisplayStore().ByText.Count)
	}
}
Test("LLM slot readings: kept for one context, the first reading first, then forgotten", _LXC_RecordedReadings)

; "type:text" of each chunk.
_LXC_Chunks(Slot) {
	Text := ""
	for Chunk in Slot.Chunks
		Text .= (A_Index == 1 ? "" : "|") . Chunk.type . ":" . Chunk.text
	return Text
}

_LXC_RewriteLines() {
	Slot := _LLM_Engine_RewriteDisplaySlot("jeudi", Map("span", "ok jd", "deleted_text", "jd", "deletes", 2))
	AssertEqual("jeudi", Slot.Text)
	AssertEqual("equal:ok |insert:jeudi", _LXC_Chunks(Slot), "what is kept, then what is typed")
	AssertEqual("", Slot.NextWords)
	AssertTrue(Slot.HasCorrections == true)
	AssertEqual(2, Slot.Deletes)
	AssertEqual("jd", Slot.DeletedText)
	AssertEqual("ok jd", Slot.RewriteSpan)
	Slot := _LLM_Engine_RewriteDisplaySlot("jeudi", Map("span", "jd", "deleted_text", "jd", "deletes", 2))
	AssertEqual("insert:jeudi", _LXC_Chunks(Slot), "nothing kept, no grey text")
}
Test("LLM rewrite line: the kept text, the new text and the erasure it needs", _LXC_RewriteLines)

; A paint gives each slot the line its erasure calls for.
_LXC_SlotKinds() {
	_LXA_Run(_LXC_Settings(), _Body)
	_Body(World) {
		_LLM_Engine_RememberSlotDisplays("Je va", Map("is là", _LXC_Reading(" là"), "lu", _LXC_Reading(" plus")))
		Erase := Map("span", "Je va", "deleted_text", "a", "deletes", 1)
		Rewrite := Erase.Clone(), Correction := Erase.Clone()
		Rewrite["rewrite"] := true, Correction["rewrite"] := false
		Edits := Map("is là", Correction, "ais", Correction, "Je vais", Rewrite, "Je viens", Erase)
		_LXC_Paint(["is là", "ais", "Je vais", "Je viens", "lu", "brut", ""], false, 1, Edits, "Je va")
		Slots := World.Last("show")["slots"]
		AssertEqual("equal:va", _LXC_Chunks(Slots[1]), "a correction is shown as it was read")
		AssertEqual(" là", Slots[1].NextWords)
		AssertEqual("1 a Je va", Slots[1].Deletes . " " . Slots[1].DeletedText . " " . Slots[1].RewriteSpan)
		AssertEqual("equal:Je v|insert:ais", _LXC_Chunks(Slots[2]), "one never read is shown as a rewrite")
		AssertEqual("equal:Je v|insert:Je vais", _LXC_Chunks(Slots[3]))
		AssertEqual("equal:Je v|insert:Je viens", _LXC_Chunks(Slots[4]), "an erasure is a rewrite unless it says otherwise")
		AssertEqual(" plus", Slots[5].NextWords)
		AssertFalse(Slots[5].HasOwnProp("Deletes"), "a continuation erases nothing")
		AssertEqual("brut", Slots[6])
		AssertEqual("", Slots[7])
		_LXC_Paint(["ais"], false, 1, Map("ais", Correction), "Je va")
		AssertEqual(1, World.Last("show")["slots"][1].Deletes, "a single erasure is kept as well")
	}
}
Test("LLM slots: continuations, corrections and rewrites each get their line", _LXC_SlotKinds)

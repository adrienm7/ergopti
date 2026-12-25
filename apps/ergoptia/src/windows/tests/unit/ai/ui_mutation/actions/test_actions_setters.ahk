; tests/unit/ai/ui_mutation/test_actions_setters.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: actions setters
; DESCRIPTION:
; Every setter commits its own value, runs its own post-commit tail and leaves
; nothing behind when the configuration refuses it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include actions_fixture.ahk





; ==================================
; ==================================
; ======= 1/ Refused Commits =======
; ==================================
; ==================================

_AMA_SettersRefuse() {
	global _LLM_Menu, _ConfigBootReadFailed
	H := _AMA_Open("[llm]`nenabled = true`n")
	try {
		_ConfigBootReadFailed := true
		Cases := [
			["the instant-on-word-end setting", () => LLM_Menu_OnInstantToggle()],
			["the LLM 'reset_on_nav' setting", () => LLM_Menu_ToggleBool("reset_on_nav")],
			["the AI prediction while a hotstring tooltip shows",
				() => LLM_Menu_SetWhileHotstringTooltip(LLM_Menu_WhileHotstringTooltip() == "both" ? "wait" : "both")],
			["the LLM privacy filter", () => LLM_Menu_SetPrivacy("disable_url_bars", true, Map())],
			["the LLM backend selection", () => LLM_Menu_SetBackend("api")],
			["the LLM model selection", () => LLM_Menu_SetModel("ama-other")],
			["the LLM profile selection", () => LLM_Menu_SetProfile("advanced")],
			["the LLM prediction-count setting", () => LLM_Menu_SetN(5)],
			["the LLM Info Bar setting", () => LLM_Menu_SetInfoBar(false, Map())],
			["the LLM indentation setting", () => LLM_Menu_SetIndent(2)],
			["the LLM disabled-applications setting", () => LLM_Menu_OnAppPickerSave([], 0)]]
		for Item in Cases {
			Before := FSReadUtf8Exact(H.Path), Live := _LLM_Menu
			_AMA_Forget(H)
			AssertEqual(false, Item[2].Call(), Item[1])
			AssertEqual(1, _AMA_Logged(H, "Could not persist " . Item[1] . ":"), Item[1])
			AssertEqual(0, H.Builds.Length, Item[1])
			AssertEqual(0, _AMA_Logged(H, "set to '"), Item[1])
			AssertTrue(_LLM_Menu == Live, Item[1])
			AssertEqual(Before, FSReadUtf8Exact(H.Path), Item[1])
		}
	} finally _AMA_Close(H)
}
Test("ai-actions: every setter reports its refusal under its own name", _AMA_SettersRefuse)





; ==================================
; ==================================
; ======= 2/ Scalar Settings =======
; ==================================
; ==================================

_AMA_ScalarsCommit() {
	global _LLM_Menu, _LLM_Engine
	H := _AMA_Open("[llm]`nenabled = true`n")
	try {
		Cases := [
			["instant_on_word_end", "llm.trigger.instant_on_word_end", () => LLM_Menu_OnInstantToggle(), false],
			["reset_on_nav", "llm.generation.reset_on_nav", () => LLM_Menu_ToggleBool("reset_on_nav"), false],
			["n_predictions", "llm.profiles.num_predictions", () => LLM_Menu_SetN(5), 5],
			["pred_indent", "llm.display.pred_indent", () => LLM_Menu_SetIndent(2), 2],
			["streaming", "llm.display.streaming", () => LLM_Menu_ToggleBool("streaming"), false]]
		for Item in Cases {
			_AMA_Forget(H)
			AssertEqual(true, Item[3].Call(), Item[1])
			AssertEqual(Item[4], _LLM_Menu[Item[1]], Item[1])
			AssertEqual(Item[4], _AMA_Persisted(H, Item[2]), Item[1])
			AssertEqual(Item[4], _LLM_Engine[Item[1]], Item[1] . " reaches the engine")
			AssertEqual(1, H.Builds.Length, Item[1])
			AssertEqual("standard_committed", H.Builds[1], Item[1])
		}
	} finally _AMA_Close(H)
}
Test("ai-actions: scalar setters commit, reach the engine and repaint", _AMA_ScalarsCommit)

_AMA_StreamingNeedsCapability() {
	global _LLM_Menu
	H := _AMA_Open("[llm]`nenabled = true`n")
	try {
		AssertFalse(LLM_EffectiveStreaming("api", true), "precondition: the remote backend buffers")
		_LLM_Menu["backend"] := "api"
		_LLM_Menu["streaming"] := false
		Before := FSReadUtf8Exact(H.Path)
		_AMA_Forget(H)
		AssertEqual(false, LLM_Menu_ToggleBool("streaming"))
		AssertFalse(_LLM_Menu["streaming"])
		AssertEqual(Before, FSReadUtf8Exact(H.Path))
		AssertEqual(0, H.Builds.Length)
		AssertEqual(0, _AMA_Logged(H, "LLMObservation"), "no transaction is even opened")
		; The capability gate is for streaming only.
		AssertEqual(true, LLM_Menu_ToggleBool("reset_on_nav"))
		AssertFalse(_LLM_Menu["reset_on_nav"])
	} finally _AMA_Close(H)
}
Test("ai-actions: token streaming is refused on a backend that cannot stream", _AMA_StreamingNeedsCapability)

_AMA_WhileTooltip() {
	global _LLM_Menu
	H := _AMA_Open("[llm]`nenabled = true`n")
	try {
		Current := LLM_Menu_WhileHotstringTooltip()
		Other := Current == "both" ? "wait" : "both"
		_AMA_Forget(H)
		Raised := ""
		try LLM_Menu_SetWhileHotstringTooltip("ama-never")
		catch ValueError as Err
			Raised := Err.Message
		AssertEqual("LLM_Menu_SetWhileHotstringTooltip: unknown value ama-never.", Raised)
		AssertEqual(false, LLM_Menu_SetWhileHotstringTooltip(Current), "the current choice is no change")
		AssertEqual(0, H.Builds.Length)
		AssertEqual(0, _AMA_Logged(H, "LLMObservation"))
		AssertEqual(true, LLM_Menu_SetWhileHotstringTooltip(Other))
		AssertEqual(Other, _LLM_Menu["while_hotstring_tooltip"])
		AssertEqual(Other, _AMA_Persisted(H, ConfigKey.LLM_TRIGGER_WHILE_HOTSTRING_TOOLTIP))
		AssertEqual("standard_committed", H.Builds[1])
		AssertEqual(1, _AMA_Logged(H, "AI prediction while a hotstring tooltip shows set to '" . Other . "'."))
	} finally _AMA_Close(H)
}
Test("ai-actions: the hotstring tooltip choice validates, skips no-ops and logs", _AMA_WhileTooltip)





; ==================================
; ==================================
; ======= 3/ Backend and API =======
; ==================================
; ==================================

_AMA_BackendCommits() {
	global _LLM_Menu, _LLM_Engine
	H := _AMA_Open("[llm]`nenabled = true`n")
	try {
		_AMA_Forget(H)
		Epoch := _AMA_Epoch()
		AssertEqual(true, LLM_Menu_SetBackend("api"))
		AssertEqual("api", _LLM_Menu["backend"])
		AssertEqual("api", _AMA_Persisted(H, "llm.models.selected"))
		AssertEqual("api", _LLM_Engine["backend"])
		AssertFalse(_LLM_Engine["streaming"])
		AssertEqual(Epoch + 2, _AMA_Epoch(), "invalidated, then scheduled once")
		AssertEqual(1, H.Builds.Length)
		AssertEqual("backend_committed", H.Builds[1])
	} finally _AMA_Close(H)
}
Test("ai-actions: a backend switch retires, re-inits, repaints and reschedules", _AMA_BackendCommits)

_AMA_BackendTail() {
	global _LLM_Menu, _LLM_Engine, _LLM_Deps_State, _LLM_Deps_Checking
	H := _AMA_Open()
	try {
		_LLM_Menu["backend"] := "api"
		Candidate := Map("enabled", false, "backend", "api", "streaming", true)
		AssertEqual(true, _LLM_Menu_ApplyBackendCommitted(Candidate))
		AssertFalse(Candidate["streaming"], "an unsupported streaming request is dropped")
		Request := _LLM_Engine["request_id"], Generation := LLM_AuxGeneration(), Epoch := _AMA_Epoch()
		AssertEqual(true, _LLM_Menu_ApplyBackendCommitted(Candidate))
		AssertEqual(Request + 1, _LLM_Engine["request_id"], "the running generation is stopped")
		AssertTrue(LLM_AuxGeneration() > Generation, "Ollama ownership is cancelled")
		AssertEqual(Epoch + 1, _AMA_Epoch(), "nothing is scheduled with the AI off")

		; The capable backend keeps the request, and the silent lifecycle follows.
		_LLM_Menu["backend"] := "ollama"
		_LLM_Deps_State := "pending", _LLM_Deps_Checking := false
		Candidate := Map("enabled", true, "backend", "ollama", "streaming", true)
		_AMA_Forget(H)
		_LLM_Menu_ApplyBackendCommitted(Candidate)
		AssertTrue(Candidate["streaming"])
		AssertTrue(_AMA_Await(() => _AMA_Logged(H, "show_ui=false") == 1), "the lifecycle never opens the installer")
	} finally _AMA_Close(H)
}
Test("ai-actions: the backend tail keeps streaming truthful and silent", _AMA_BackendTail)

_AMA_ApiEntriesTail() {
	global _LLM_Menu
	H := _AMA_Open()
	try {
		for Item in [[true, "api", 1], [true, "ollama", 0], [false, "api", 0], [false, "ollama", 0]] {
			; No timer may run between the reset and the counts, so only this
			; call's own lifecycle and repaint are counted.
			Critical("On")
			_AMA_Forget(H)
			Epoch := _AMA_Epoch()
			AssertEqual(true, _LLM_Menu_ApplyApiEntriesCommitted(Map("enabled", Item[1], "backend", Item[2])))
			AssertEqual(Epoch + Item[3], _AMA_Epoch(), Item[2] . " " . Item[1])
			AssertEqual(1, H.Builds.Length)
			AssertEqual("standard_committed", H.Builds[1])
			Critical("Off")
		}
	} finally _AMA_Close(H)
}
Test("ai-actions: saved API entries restart only an enabled remote backend", _AMA_ApiEntriesTail)





; ====================================
; ====================================
; ======= 4/ Model and Profile =======
; ====================================
; ====================================

; A catalogue model whose recommended profile is not the basic one.
_AMA_LargeModel(&Recommended) {
	for Name in LLM_GetAllModelNames() {
		Recommended := LLM_RecommendProfileForModel(Name)
		if Recommended != "" && Recommended != "basic"
			return Name
	}
	throw Error("The catalogue holds no model with a non-basic recommendation.")
}

_AMA_ModelCommits() {
	global _LLM_Menu, _LLM_Engine
	H := _AMA_Open("[llm]`nenabled = true`n")
	try {
		Model := _AMA_LargeModel(&Recommended)
		_LLM_Menu["auto_profile_for_model"] := true
		_AMA_Forget(H)
		Epoch := _AMA_Epoch()
		AssertEqual(true, LLM_Menu_SetModel(Model))
		AssertEqual(Model, _LLM_Menu["model"])
		AssertEqual(Recommended, _LLM_Menu["profile_id"], "the profile follows the model")
		AssertEqual(Model, _AMA_Persisted(H, "llm.models.ollama"))
		AssertEqual(Model, _LLM_Engine["model"])
		AssertEqual(1, H.Builds.Length)
		AssertEqual("model_committed", H.Builds[1])
		AssertEqual(Epoch + 2, _AMA_Epoch(), "the model lifecycle is rescheduled")
		Critical("On")
		LLM_Menu_BackendLifecycleInvalidate(false)
		Critical("Off")
	} finally _AMA_Close(H)
}
Test("ai-actions: a model switch applies its profile and its lifecycle", _AMA_ModelCommits)

_AMA_ModelCandidate() {
	Candidate := _AMA_Menu()
	Candidate["auto_profile_for_model"] := true
	Model := _AMA_LargeModel(&Recommended)
	AssertEqual(true, _LLM_Menu_SetModelCandidate(Candidate, Model))
	AssertEqual(Model, Candidate["model"])
	AssertEqual(Recommended, Candidate["profile_id"])
	Partial := Map("auto_profile_for_model", true, "profile_id", "basic")
	AssertEqual(false, _LLM_Menu_SetModelCandidate(Partial, Model))
	AssertEqual("basic", Partial["profile_id"], "a refused model applies no profile")
	AssertFalse(Partial.Has("model"))
}
Test("ai-actions: a model candidate without a model slot is refused", _AMA_ModelCandidate)

_AMA_ProfileRefusals() {
	Candidate := _AMA_Menu()
	Candidate["auto_profile_for_model"] := true
	for Bad in ["", 5, "ama-unknown-profile"] {
		AssertEqual(false, _LLM_Menu_SetProfileCandidate(Candidate, Bad), String(Bad))
		AssertEqual("basic", Candidate["profile_id"])
		AssertTrue(Candidate["auto_profile_for_model"])
	}
	AssertEqual(false, _LLM_Menu_SetProfileCandidate(0, "basic"))
	AssertEqual(false, _LLM_Menu_SetProfileCandidate("ama", "basic"))
	Broken := _AMA_Menu()
	Broken["user_profiles"] := "ama"
	AssertEqual(false, _LLM_Menu_SetProfileCandidate(Broken, "advanced"))
	AssertEqual("basic", Broken["profile_id"])
}
Test("ai-actions: an unknown or malformed profile choice is refused", _AMA_ProfileRefusals)

_AMA_ProfileAutoRule() {
	Model := _AMA_LargeModel(&Recommended)
	Candidate := _AMA_Menu()
	Candidate["model"] := Model
	Candidate["auto_profile_for_model"] := true
	AssertEqual(true, _LLM_Menu_SetProfileCandidate(Candidate, Recommended))
	AssertEqual(Recommended, Candidate["profile_id"])
	AssertTrue(Candidate["auto_profile_for_model"], "picking the recommendation keeps auto on")
	AssertEqual(true, _LLM_Menu_SetProfileCandidate(Candidate, "basic"))
	AssertEqual("basic", Candidate["profile_id"])
	AssertFalse(Candidate["auto_profile_for_model"], "another pick turns auto off")
	AssertEqual(true, _LLM_Menu_SetProfileCandidate(Candidate, "basic"))
	AssertFalse(Candidate["auto_profile_for_model"], "auto is never switched back on")
}
Test("ai-actions: a manual profile pick turns auto off only when it differs", _AMA_ProfileAutoRule)

_AMA_ProfileCommits() {
	global _LLM_Menu, _LLM_Live
	H := _AMA_Open("[llm]`nenabled = true`n")
	SavedLive := _LLM_Live.Clone()
	try {
		_LLM_Live["active"] := true
		_AMA_Forget(H)
		AssertEqual(true, LLM_Menu_SetProfile("advanced"))
		AssertFalse(LLM_Engine_LiveIsActive(), "a picked profile ends live mode")
		AssertEqual("advanced", _LLM_Menu["profile_id"])
		AssertEqual("advanced", _AMA_Persisted(H, "llm.profiles.active"))
		AssertEqual(1, H.Builds.Length)
	} finally {
		_LLM_Live.Clear()
		for Key, Value in SavedLive
			_LLM_Live[Key] := Value
		_AMA_Close(H)
	}
}
Test("ai-actions: a profile pick is committed and repainted", _AMA_ProfileCommits)

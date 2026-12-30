; tests/unit/ai/prediction/flow/test_prediction_text_origin.ahk

; ==============================================================================
; MODULE: Where the Text of a Prediction Comes From (Windows)
; DESCRIPTION:
; The field an answer may be typed into and the applications predictions never
; run in: a target is kept whole or not at all, the application the text was
; typed in decides before the focused one, and each suppression says why.
;
; FEATURES & RATIONALE:
; 1. The fixture is that of test_prediction_request_admission.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================================
; ===============================================
; ======= 1/ Where an answer may be typed =======
; ===============================================
; ===============================================

_LXO_SourcesFailClosed() {
	for Index, Row in [["", "0/0"], [5, "0/0"], [Map(), "0/0"],
			[Map("hwnd", 1, "control", 1), "1/1"], [Map("hwnd", 9, "control", 8), "9/8"],
			[Map("hwnd", 0, "control", 8), "0/0"], [Map("hwnd", 9, "control", 0), "0/0"],
			[Map("control", 8), "0/0"], [Map("hwnd", 9), "0/0"],
			[Map("hwnd", "9", "control", 8), "0/0"], [Map("hwnd", 9, "control", "8"), "0/0"]] {
		Source := _LLM_Engine_NormalizeAcceptSource(Row[1])
		AssertEqual(Row[2], _LXA_Pair(Source), "source case " . Index)
		AssertEqual(2, Source.Count, "source case " . Index . " carries nothing else")
	}
	Given := Map("hwnd", 9, "control", 8)
	Source := _LLM_Engine_NormalizeAcceptSource(Given)
	Given["hwnd"] := 10
	AssertEqual("9/8", _LXA_Pair(Source), "the source is detached from the caller's")
}
Test("LLM accept source: a target is kept whole or not at all", _LXO_SourcesFailClosed)

; Whether the field was secure travels with it; an unreadable verdict is secure.
_LXO_SourceKeepsItsPrivacyVerdict() {
	for Index, Row in [[0, false], [1, true], [2, true], ["0", true], ["", true]] {
		Source := _LLM_Engine_NormalizeAcceptSource(Map("hwnd", 9, "control", 8, "source_secure", Row[1]))
		AssertEqual(3, Source.Count)
		AssertTrue(Source["source_secure"] == Row[2], "privacy verdict case " . Index)
	}
}
Test("LLM accept source: an unreadable privacy verdict counts as secure", _LXO_SourceKeepsItsPrivacyVerdict)

; Without a source of its own, a request takes the field focused now.
_LXO_SourceDefaultsToTheFocus() {
	_LXA_WithFocusedField("", _Body)
	_Body(Window, Field) {
		AssertEqual(Window.Hwnd . "/" . Field.Hwnd, _LXA_Pair(_LLM_Engine_NormalizeAcceptSource()))
	}
}
Test("LLM accept source: a direct request captures the focused field", _LXO_SourceDefaultsToTheFocus)

; Only the request that owns the recorded source may paint an acceptable row.
_LXO_OnlyTheOwnerIsGivenItsSource() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _LLM_Engine
		Full := Map("request_id", 12, "hwnd", 9, "control", 8, "app_name", "editor.exe")
		_LLM_Engine["request_accept_source"] := Full
		Given := _LLM_Engine_RequestAcceptSourceForRender(12)
		AssertEqual("9/8", _LXA_Pair(Given))
		AssertEqual(12, Given["request_id"])
		AssertEqual("editor.exe", Given["app_name"])
		AssertEqual("", _LLM_Engine_RequestAcceptSourceForRender(13), "another request gets no source")
		_LLM_Engine["request_accept_source"] := Map("request_id", 1, "hwnd", 1, "control", 1)
		Given := _LLM_Engine_RequestAcceptSourceForRender(1)
		AssertEqual("1/1", _LXA_Pair(Given), "the smallest identities are valid")
		AssertEqual("", Given["app_name"], "an unnamed application stays unnamed")
		for Index, Partial in [Map("request_id", 1, "control", 8), Map("request_id", 1, "hwnd", 9),
				Map("request_id", 1, "hwnd", 0, "control", 8), Map("request_id", 1, "hwnd", 9, "control", 0),
				Map("request_id", 1, "hwnd", "9", "control", 8), Map("request_id", 1, "hwnd", 9, "control", "8"), "9/8"] {
			_LLM_Engine["request_accept_source"] := Partial
			AssertEqual("", _LLM_Engine_RequestAcceptSourceForRender(1), "incomplete source " . Index)
		}
		_LLM_Engine["request_accept_source"] := Map("request_id", "", "hwnd", 9, "control", 8)
		AssertEqual("", _LLM_Engine_RequestAcceptSourceForRender(), "a render without a request has no source")
		_LLM_Engine["request_accept_source"] := Map("hwnd", 9, "control", 8)
		for RequestId in [1, -2]
			AssertEqual("", _LLM_Engine_RequestAcceptSourceForRender(RequestId), "a source without an owner is nobody's")
		_LLM_Engine.Delete("request_accept_source")
		AssertEqual("", _LLM_Engine_RequestAcceptSourceForRender(1), "nothing recorded, nothing given")
	}
}
Test("LLM accept source: a render only gets the source of its own request", _LXO_OnlyTheOwnerIsGivenItsSource)

_LXO_SourceApplicationIsNamed() {
	_LXA_Run(Map(), (*) => _LXO_AssertSourceNames())
}
_LXO_AssertSourceNames() {
	AssertEqual(_LXA_OwnProgram(), _LLM_Engine_AppNameForAcceptSource(_LXA_Source()))
	for Index, Source in ["", Map(), Map("hwnd", 0), Map("hwnd", A_ScriptHwnd . ""), Map("hwnd", 0x7FFFFFF1)]
		AssertEqual("", _LLM_Engine_AppNameForAcceptSource(Source), "unnameable source " . Index)
}
Test("LLM accept source: the application of the source window is named, or nothing is", _LXO_SourceApplicationIsNamed)





; =================================================
; =================================================
; ======= 2/ Applications that are left out =======
; =================================================
; =================================================

_LXO_ExclusionMatching() {
	for Index, Row in [
			["notepad.exe", ["notepad"], true], ["notepad", ["notepad.exe"], true],
			[" NotePad.EXE ", ["  NOTEPAD "], true], ["notepad.exe", ["word", "excel.exe", "Notepad"], true],
			["notepad.exe", ["word.exe"], false], ["notepad.exe", [], false],
			["notepad.exe.exe", ["notepad"], false], ["notepadxexe", ["notepad"], false],
			["", ["notepad"], true], ["", [], true], [5, ["notepad"], true], [5, [], true],
			[".exe", ["notepad"], true], ["  ", ["notepad"], true],
			["notepad.exe", "word.exe", true], ["notepad.exe", 0, true],
			["notepad.exe", [5], true], ["notepad.exe", ["word", "  "], true], ["notepad.exe", [""], true]]
		AssertTrue(_LLM_Engine_AppIsExcluded(Row[1], Row[2]) == Row[3], "exclusion case " . Index)
}
Test("LLM excluded applications: names match without case or extension, and a broken policy excludes",
	_LXO_ExclusionMatching)

; Runs the policy with a focus probe that counts its calls.
; @returns {Object} Suppressed, Probes and the World of the run.
_LXO_Suppression(World, Policy, Focused, SourceApp := unset) {
	global _LLM_Engine
	World.Clear()
	_LLM_Engine["disabled_apps"] := Policy
	Seen := { Probes: 0, Suppressed: 0 }
	Probe() {
		Seen.Probes += 1
		if (Focused is Func)
			return Focused.Call()
		return Focused
	}
	Seen.Suppressed := _LLM_Engine_ShouldSuppressForDisabledApps(Probe, SourceApp?)
	return Seen
}

_LXO_SuppressionReasons() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _LLM_Engine
		Allowed := Map("appId", "word.exe")
		Unavailable := "[ERROR] [LLM] Prediction suppressed because focused-app identity is unavailable."
		Excluded := "[INFO] [LLM] Prediction suppressed - 'notepad' is on the disabled-apps list."
		Broken := "[ERROR] [LLM] Prediction suppressed because disabled-app state contains an invalid entry."
		for Index, Row in [
				["notepad", Allowed, true, 0,
					"[ERROR] [LLM] Prediction suppressed because disabled-app state is not a validated array."],
				[[], () => _LXO_Raise("no probe may run"), false, 0, ""],
				[["excel", 5], Allowed, true, 0, Broken], [["excel", " "], Allowed, true, 0, Broken],
				[["notepad"], Allowed, false, 1, ""], [["notepad"], Map("appId", "Notepad.EXE"), true, 1, Excluded],
				[["notepad"], () => _LXO_Raise("boom"), true, 1,
					"[ERROR] [LLM] Prediction suppressed because focused-app resolution failed: boom."],
				[["notepad"], "word.exe", true, 1, Unavailable], [["notepad"], Map(), true, 1, Unavailable],
				[["notepad"], Map("appId", "  "), true, 1, Unavailable], [["notepad"], Map("appId", 5), true, 1, Unavailable]] {
			Seen := _LXO_Suppression(World, Row[1], Row[2])
			AssertTrue(Seen.Suppressed == Row[3], "suppression case " . Index)
			AssertEqual(Row[4], Seen.Probes, "focus probes of case " . Index)
			; Another part of the driver may write meanwhile: only the engine's lines count.
			AssertEqual(Row[5] == "" ? 0 : 1, World.Logged("] [LLM] "), "log lines of case " . Index)
			if (Row[5] != "")
				AssertEqual(1, World.Logged(Row[5]), "the reason of case " . Index)
		}
		_LLM_Engine.Delete("disabled_apps")
		AssertFalse(_LLM_Engine_ShouldSuppressForDisabledApps(() => _LXO_Raise("no probe may run")),
			"an engine without the option excludes nothing")
	}
}
Test("LLM excluded applications: each suppression says why, and no exclusion costs no probe", _LXO_SuppressionReasons)

_LXO_Raise(Message) {
	throw Error(Message)
}

; The text belongs to the application it was typed in, whatever has focus now.
_LXO_SourceApplicationDecidesFirst() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _LLM_Engine
		Allowed := Map("appId", "word.exe")
		Captured := "Prediction suppressed - captured source app is excluded or unavailable."
		for Name in ["notepad.exe", ""] {
			Seen := _LXO_Suppression(World, ["notepad"], Allowed, Name)
			AssertTrue(Seen.Suppressed == true, "source '" . Name . "' is refused")
			AssertEqual(0, Seen.Probes, "before the focus is asked")
			AssertEqual(1, World.Logged(Captured))
		}
		AssertTrue(_LXO_Suppression(World, ["notepad"], Allowed, "word.exe").Suppressed == false,
			"an allowed source goes on to the focus")
		; A menu change during the probe cannot rewrite the decision under way.
		Policy := ["notepad"]
		Probe := () => (Policy.RemoveAt(1), Map("appId", "notepad.exe"))
		AssertTrue(_LXO_Suppression(World, Policy, Probe).Suppressed == true)
	}
}
Test("LLM excluded applications: the source application decides before the focused one",
	_LXO_SourceApplicationDecidesFirst)

; The real focus is asked when no probe is given.
_LXO_FocusedWindowIsAsked() {
	_LXA_WithFocusedField("", _Body)
	_Body(Window, Field) {
		_LXA_Run(Map("disabled_apps", [_LXA_OwnProgram()]), _Ask)
		_Ask(World) {
			AssertTrue(_LLM_Engine_ShouldSuppressForDisabledApps() == true, "this window's program is excluded")
			AssertEqual(1, World.Logged("is on the disabled-apps list."))
		}
	}
}
Test("LLM excluded applications: the focused window is asked by default", _LXO_FocusedWindowIsAsked)

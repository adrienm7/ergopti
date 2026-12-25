; tests/unit/ai/prediction/bridge/test_bridge_typing_privacy.ahk

; ==============================================================================
; MODULE: LLM Bridge Typing Privacy
; DESCRIPTION:
; A typed text feeds the predictions or the AI agent only on a verdict about its
; own field and application. These cases check what a privacy probe reads and
; records, which verdicts admit the text, and what a refusal clears.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================================
; ===========================================
; ======= 1/ The cached field verdict =======
; ===========================================
; ===========================================

_LBF_CachedVerdictTable() {
	_LBF_Run(_Body)
	_Body(State) {
		global SFD_FIELD_CACHE
		Fresh(Extra*) {
			Focus := Map("hwnd", 101, "control", 102)
			loop Extra.Length // 2
				Focus[Extra[A_Index * 2 - 1]] := Extra[A_Index * 2]
			return Focus
		}
		Verdict(Focus := unset) => _LLM_Bridge_CachedTypingSecure(_LBF_Source(), Focus?) ? true : false
		AssertFalse(Verdict(), "a field read as ordinary is ordinary")
		AssertFalse(Verdict(Fresh()), "a focus receipt without a native answer adds nothing")
		AssertTrue(_LLM_Bridge_CachedTypingSecure(_LBF_Source("input_focus_generation", 46)), "a field left behind is private")
		AssertTrue(Verdict(Map("hwnd", 101, "control", 103)), "another control says nothing of this one")
		AssertFalse(Verdict(Fresh("NativeConclusive", 1, "NativeSecure", 0)), "the native read finds an ordinary field")
		AssertTrue(_LLM_Bridge_CachedTypingSecure(_LBF_Source("input_focus_generation", 46), Fresh("NativeConclusive", 1, "NativeSecure", 0)),
			"which says nothing of a field left behind")
		AssertTrue(Verdict(Fresh("NativeConclusive", 1, "NativeSecure", 1)), "the native read finds a password field")
		for Row in [["1", 0], [2, 0], ["", 0], [1, "0"], [1, 2], [0, 2], [0, "0"]]
			AssertTrue(Verdict(Fresh("NativeConclusive", Row[1], "NativeSecure", Row[2])), "a malformed native answer is private")
		AssertTrue(Verdict(Fresh("NativeConclusive", 1)), "half a native answer is private")
		AssertTrue(Verdict(Fresh("NativeSecure", 0)), "either half")
		AssertFalse(Verdict(Fresh("NativeConclusive", 0, "NativeSecure", 1)), "an undecided read leaves the exact field verdict")
		AssertFalse(Verdict(Fresh("NativeConclusive", 0, "NativeSecure", 0)), "whatever it guessed")
		SFD_FIELD_CACHE["secure"] := true
		AssertTrue(Verdict(), "a field read as a password is private")
		AssertFalse(Verdict(Fresh("NativeConclusive", 1, "NativeSecure", 0)), "until the native read decides otherwise")
		SFD_FIELD_CACHE["secure"] := false, SFD_FIELD_CACHE["at"] := 0
		_LBF_Write("SFD_FIELD_CACHE_TTL_MS", {Known: true, Value: 0})
		AssertTrue(Verdict(), "an expired verdict is unknown, and unknown is private")
		_LBF_Write("SFD_FIELD_CACHE_TTL_MS", {Known: true, Value: 600000})
		SFD_FIELD_CACHE["at"] := A_TickCount
		SFD_FIELD_CACHE["element_id"] := "hwnd:102", SFD_FIELD_CACHE["current_element_id"] := "hwnd:102"
		Native := _LBF_Source("input_element_id", "hwnd:102")
		AssertFalse(_LLM_Bridge_CachedTypingSecure(Native), "a cached native verdict serves a read that says nothing")
		AssertTrue(_LLM_Bridge_CachedTypingSecure(Native, Fresh("NativeConclusive", 0, "NativeSecure", 1)), "an undecided native read revokes the older native verdict")
		SFD_FIELD_CACHE["element_id"] := "", SFD_FIELD_CACHE["current_element_id"] := ""
		Unnamed := _LBF_Source()
		Unnamed.Delete("input_element_id")
		AssertTrue(_LLM_Bridge_CachedTypingSecure(Unnamed), "a field no reader named has no verdict")
	}
}
Test("LLM bridge privacy: a field is ordinary only on an exact verdict", _LBF_CachedVerdictTable)





; ===================================
; ===================================
; ======= 2/ Privacy receipts =======
; ===================================
; ===================================

_LBF_ReceiptOfAnOrdinaryField() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_PrivacyAppCache, _LLM_Engine
		Source := _LBF_Source()
		Before := A_TickCount
		Receipt := _LLM_Bridge_ReadTypingPrivacy(Source, false)
		AssertEqual("SFD_EnsureFocusTracking,SFD_IsSecureField", _LBF_Order(State), "the field is tracked, then read")
		AssertEqual(102, _LBF_Args(State, "SFD_IsSecureField")[1], "on the typed control")
		AssertEqual(0, Receipt["source_secure"], "an ordinary field")
		AssertEqual("", Receipt["source_app"], "no exclusion list needs the application")
		AssertEqual(0, Receipt["agent_apps"].Length, "nor the agent's")
		AssertEqual(47, Receipt["secure_focus_generation"], "the verdict belongs to one focus")
		AssertTrue(Receipt["secure_at"] >= Before && Receipt["secure_at"] <= A_TickCount, "and to one moment")
		AssertEqual(101, Receipt["hwnd"]), AssertEqual(102, Receipt["control"])
		AssertEqual(5, Source.Count, "the source is left alone")
		AssertEqual(0, _LLM_Bridge_PrivacyAppCache, "no application was read")
		State.Answers["SFD_IsSecureField"] := true
		AssertEqual(1, _LLM_Bridge_ReadTypingPrivacy(Source, false)["source_secure"], "a password field")
		State.Answers["SFD_IsSecureField"] := (*) => _LBF_Throw("probe failed")
		AssertEqual(1, _LLM_Bridge_ReadTypingPrivacy(Source, false)["source_secure"], "a failed read is private")
		State.Answers["SFD_IsSecureField"] := false
		_LLM_Engine.Delete("disable_password_fields"), _LLM_Engine.Delete("disabled_apps")
		State.Calls := []
		AssertEqual(0, _LLM_Bridge_ReadTypingPrivacy(Source, false)["source_secure"], "the filter is on by default")
		AssertEqual(1, _LBF_Count(State, "SFD_IsSecureField"))
		AssertEqual(0, _LBF_Count(State, "_LLM_Engine_AppNameForAcceptSource"), "and no list excludes anything by default")
	}
}
Test("LLM bridge privacy: a receipt states the field, the focus and the moment", _LBF_ReceiptOfAnOrdinaryField)

_LBF_ReceiptReadsOnlyWhatIsAsked() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Engine
		_LLM_Engine["disable_password_fields"] := false
		Receipt := _LLM_Bridge_ReadTypingPrivacy(_LBF_Source(), false)
		AssertEqual("", _LBF_Order(State), "with the filter off nothing is probed")
		AssertEqual(1, Receipt["source_secure"], "and an unread field is not declared ordinary")
		Apps := ["slack.exe"]
		State.Answers["LLM_Agent_Setting"] := Apps
		Receipt := _LLM_Bridge_ReadTypingPrivacy(_LBF_Source(), true)
		AssertEqual("SFD_EnsureFocusTracking,LLM_Agent_Setting,_LLM_Engine_AppNameForAcceptSource,SFD_IsSecureField",
			_LBF_Order(State), "the agent has its own filter, which nothing turns off")
		AssertEqual("agent_disabled_apps", _LBF_Args(State, "LLM_Agent_Setting")[1])
		AssertEqual(0, Receipt["source_secure"])
		AssertEqual("fixture.exe", Receipt["source_app"])
		AssertEqual("slack.exe", Receipt["agent_apps"][1])
		AssertFalse(Receipt["agent_apps"] == Apps, "the receipt keeps its own copy of the list")
		State.Calls := []
		Receipt := _LLM_Bridge_ReadTypingPrivacy(_LBF_Source("control", 1), true, ["given.exe"])
		AssertEqual(0, _LBF_Count(State, "LLM_Agent_Setting"), "a list already read is not read again")
		AssertEqual("given.exe", Receipt["agent_apps"][1])
		AssertEqual(1, _LBF_Count(State, "_LLM_Engine_AppNameForAcceptSource"))
		State.Calls := []
		Receipt := _LLM_Bridge_ReadTypingPrivacy(_LBF_Source("control", 2), true, 0)
		AssertEqual(0, Receipt["agent_apps"], "a malformed list is recorded as no list")
		AssertEqual(1, _LBF_Count(State, "_LLM_Engine_AppNameForAcceptSource"), "and still names the application")
	}
}
Test("LLM bridge privacy: a receipt probes only what a filter asks for", _LBF_ReceiptReadsOnlyWhatIsAsked)

_LBF_ReceiptReusesTheApplication() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Engine, _LLM_Bridge_PrivacyAppCache, SFD_FIELD_CACHE, SFD_FIELD_CACHE_TTL_MS
		_LLM_Engine["disabled_apps"] := ["other.exe"]
		Before := A_TickCount
		AssertEqual("fixture.exe", _LLM_Bridge_ReadTypingPrivacy(_LBF_Source(), false)["source_app"], "the list needs the application")
		Cached := _LLM_Bridge_PrivacyAppCache
		AssertEqual("fixture.exe", Cached["app"]), AssertEqual(47, Cached["focus_generation"])
		AssertEqual(101, Cached["hwnd"]), AssertEqual(102, Cached["control"])
		AssertTrue(Cached["at"] >= Before && Cached["at"] <= A_TickCount, "the cache is dated")
		State.Answers["_LLM_Engine_AppNameForAcceptSource"] := "renamed.exe"
		AssertEqual("fixture.exe", _LLM_Bridge_ReadTypingPrivacy(_LBF_Source(), false)["source_app"], "the same focus keeps it")
		AssertEqual(1, _LBF_Count(State, "_LLM_Engine_AppNameForAcceptSource"), "without a second lookup")
		AssertTrue(_LLM_Bridge_PrivacyAppCache == Cached, "nor a new cache")
		for Label, Spoil in Map(
			"focus is not tracked", () => SFD_FIELD_CACHE["focus_tracking_active"] := false,
			"another control was read", () => Cached["control"] := 103,
			"the focus changed", () => Cached["focus_generation"] := 46,
			"the entry expired", () => SFD_FIELD_CACHE_TTL_MS := 0,
			"nothing was read", () => _LLM_Bridge_PrivacyAppCache := 0) {
			SFD_FIELD_CACHE["focus_tracking_active"] := true, SFD_FIELD_CACHE_TTL_MS := 600000
			Cached := _LBF_Source("focus_generation", 47, "at", A_TickCount, "app", "stale.exe")
			_LLM_Bridge_PrivacyAppCache := Cached
			Spoil.Call()
			AssertEqual("renamed.exe", _LLM_Bridge_ReadTypingPrivacy(_LBF_Source(), false)["source_app"], Label)
			AssertEqual("renamed.exe", _LLM_Bridge_PrivacyAppCache["app"], Label . ": the new name is kept")
		}
		_LLM_Engine["disabled_apps"] := "not a list"
		SFD_FIELD_CACHE_TTL_MS := 600000
		AssertEqual("renamed.exe", _LLM_Bridge_ReadTypingPrivacy(_LBF_Source(), false)["source_app"], "a malformed list still names the application")
	}
}
Test("LLM bridge privacy: the application is looked up once per focus", _LBF_ReceiptReusesTheApplication)





; =========================================
; =========================================
; ======= 3/ What a receipt permits =======
; =========================================
; =========================================


_LBF_AllowedTable() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Engine
		Allowed(ForAgent, Changes*) => _LLM_Bridge_TypingPrivacyAllowed(_LBF_Receipt(Changes*), ForAgent) ? true : false
		AssertTrue(_LLM_Bridge_TypingPrivacyAllowed(_LBF_Receipt()), "an ordinary field feeds the predictions")
		AssertTrue(Allowed(true), "and the agent")
		for ForAgent in [false, true] {
			AssertFalse(Allowed(ForAgent, "source_secure", true), "a password field feeds nothing")
			AssertFalse(Allowed(ForAgent, "secure_focus_generation", 46), "nor a verdict from an older focus")
			_LLM_Engine["disabled_apps"] := ["FIXTURE"]
			AssertFalse(Allowed(ForAgent), "nor an excluded application")
			_LLM_Engine["disabled_apps"] := []
			_LLM_Engine.Delete("disable_password_fields")
			AssertFalse(Allowed(ForAgent, "source_secure", true), "the filter is on by default")
			_LLM_Engine["disable_password_fields"] := false
			AssertEqual(!ForAgent, Allowed(ForAgent, "source_secure", true), "turned off, it still protects the agent")
			AssertEqual(!ForAgent, Allowed(ForAgent, "secure_focus_generation", 46), "stale verdicts too")
			_LLM_Engine["disable_password_fields"] := true
		}
	}
}
Test("LLM bridge privacy: a secure, stale or excluded source feeds nothing", _LBF_AllowedTable)

_LBF_AgentExclusionTable() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Menu
		Allowed(Menu, Apps, App := "slack.exe", ForAgent := true) {
			_LLM_Menu := Menu
			return _LLM_Bridge_TypingPrivacyAllowed(_LBF_Receipt("agent_apps", Apps, "source_app", App), ForAgent) ? true : false
		}
		Listed(Apps) => Map("agent_disabled_apps", Apps)
		AssertFalse(Allowed(Listed(["slack"]), []), "the menu's live list excludes")
		AssertTrue(Allowed(Listed(["teams"]), ["slack"]), "and replaces the receipt's")
		AssertTrue(Allowed(Listed([]), ["slack"], ""), "an empty list excludes nothing, an unnamed application included")
		AssertFalse(Allowed(Listed("slack"), []), "a malformed list excludes everything")
		AssertFalse(Allowed(Map(), ["slack"]), "a menu without a list leaves the receipt's")
		AssertTrue(Allowed(Map(), ["teams"]))
		AssertFalse(Allowed(0, ["slack"]), "so does a menu not built yet")
		AssertFalse(Allowed(0, 0), "a receipt without a list excludes everything")
		AssertTrue(Allowed(Listed(["slack"]), ["slack"], , false), "the predictions ignore the agent's list")
		_LLM_Menu := unset
		AssertTrue(_LLM_Bridge_TypingPrivacyAllowed(_LBF_Receipt(), true), "no menu at all leaves the receipt's list")
	}
}
Test("LLM bridge privacy: the agent's own exclusions follow the live menu", _LBF_AgentExclusionTable)

_LBF_AdmittedTable() {
	_LBF_Run(_Body)
	_Body(State) {
		Agent := _LBF_Receipt("agent_apps", ["fixture"])
		AssertTrue(_LLM_Bridge_AdmittedTypingCurrent(() => true, _LBF_Receipt()), "current and allowed")
		AssertFalse(_LLM_Bridge_AdmittedTypingCurrent(() => false, _LBF_Receipt()), "no longer current")
		AssertFalse(_LLM_Bridge_AdmittedTypingCurrent(() => true, _LBF_Receipt("source_secure", true)), "no longer allowed")
		AssertTrue(_LLM_Bridge_AdmittedTypingCurrent(() => true, Agent), "the agent's exclusions are the agent's alone")
		AssertFalse(_LLM_Bridge_AdmittedTypingCurrent(() => true, Agent, true))
	}
}
Test("LLM bridge privacy: an admitted text is current and allowed", _LBF_AdmittedTable)

_LBF_RejectionClearsItsOwnContext() {
	for Active in [true, false]
		_LBF_Run(_Body.Bind(Active))
	_Body(Active, State) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer, _LLM_Engine
		global _LLM_Bridge_AgentBufferSource, _LLM_Bridge_AgentContentGeneration, _LLM_Bridge_ContentGeneration
		_LLM_Bridge_Active := Active
		_LLM_Bridge_Buffer := "typed", _LLM_Bridge_AgentBuffer := "typed"
		Generation := Active ? 5 : 7
		AssertEqual(0, _LLM_Bridge_RejectPrivateTyping(Active, _LBF_Source(), Generation - 1), "a refusal of an older text is void")
		AssertEqual("typed", _LLM_Bridge_Buffer), AssertEqual("typed", _LLM_Bridge_AgentBuffer)
		AssertEqual("", _LBF_Order(State), "and withdraws nothing")
		_LBF_AssertInterruptible(() => _LLM_Bridge_RejectPrivateTyping(Active, _LBF_Source(), Generation), "the thread is given back")
		AssertEqual(Active ? "" : "typed", _LLM_Bridge_Buffer, "the prediction context")
		AssertEqual(Active ? "typed" : "", _LLM_Bridge_AgentBuffer, "the agent context")
		AssertEqual(Active ? 6 : 5, _LLM_Bridge_ContentGeneration)
		AssertEqual(Active ? 7 : 8, _LLM_Bridge_AgentContentGeneration)
		AssertEqual(Active, IsObject(_LLM_Bridge_AgentBufferSource), "a rejected agent context has no owner")
		AssertEqual(Active ? 11 : 10, _LLM_Engine["request_id"], "a late prediction is refused")
		AssertEqual(Active ? "" : "seed", _LLM_Engine["last_buffer"])
		AssertEqual(Active ? "" : "signature", _LLM_Engine["active_request_signature"])
		AssertEqual(Active ? "LLM_Engine_CancelTimer,LLM_Agent_InvalidateTyping" : "LLM_Agent_InvalidateTyping",
			_LBF_Order(State), "the pending work is withdrawn, the agent's always")
		if Active {
			_LLM_Engine.Delete("request_id")
			_LLM_Bridge_RejectPrivateTyping(true, _LBF_Source(), 6)
			AssertEqual(1, _LLM_Engine["request_id"], "an engine that never asked starts at one")
		}
	}
}
Test("LLM bridge privacy: a rejected text leaves its context and its requests empty", _LBF_RejectionClearsItsOwnContext)

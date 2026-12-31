; tests/unit/ai/ui_mutation/test_profiles_labels.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: profile labels and rows
; DESCRIPTION:
; Labels, prompt choices, unique menu captions, the profile rows, the Ctrl+<n>
; order, the recommendation heuristic and the clone identifier, asserted on the
; exact values the production functions return.
; ==============================================================================

#Requires AutoHotkey v2.0




; =====================================
; =====================================
; ======= 1/ Shared fixture ===========
; =====================================
; =====================================

global _PRF_Stubs := []
global _PRF_Calls := []

; Replaces one function body for the current test; _PRF_Unstub restores it.
_PRF_Stub(Target, Callback) {
	global _PRF_Stubs
	if Target.HasOwnProp("Call")
		throw Error("The profile stub requires an unmodified function: " . Target.Name)
	Target.DefineProp("Call", {Call: (Self, Args*) => Callback(Args*)})
	_PRF_Stubs.Push(Target)
}

_PRF_Unstub() {
	global _PRF_Stubs
	while _PRF_Stubs.Length
		_PRF_Stubs.Pop().DeleteProp("Call")
}

_PRF_Profile(Id, Label := unset) {
	Profile := Map("id", Id, "system_single", "Prompt of " . Id, "system_multi", "", "batch", false)
	if IsSet(Label)
		Profile["label"] := Label
	return Profile
}

; Runs Body with a private menu fixture, then removes every stub it installed.
_PRF_With(Body) {
	global _LLM_Menu, _PRF_Calls
	Previous := _LMT_InstallFixture()
	_PRF_Calls := []
	try {
		_LLM_Menu["n_predictions"] := 1
		Body()
	} finally {
		_PRF_Unstub()
		_LMT_RestoreFixture(Previous)
	}
}

_PRF_Record(Name, Args*) {
	global _PRF_Calls
	Entry := [Name]
	Entry.Push(Args*)
	_PRF_Calls.Push(Entry)
	return "recorded:" . Name
}





; =====================================
; =====================================
; ======= 2/ Labels and choices =======
; =====================================
; =====================================

_PRF_LabelBody() {
	global _LLM_Menu
	_LLM_Menu["user_profiles"] := [Map("label", "No id"), _PRF_Profile("u1", "Mine"), _PRF_Profile("u2")]
	AssertEqual("Mine", LLM_Menu_GetProfileLabel("u1"), "a user label wins")
	AssertEqual("u2", LLM_Menu_GetProfileLabel("u2"), "a user profile without a label shows its id")
	AssertEqual("nobody", LLM_Menu_GetProfileLabel("nobody"), "an unknown id is shown as is")
	Raw := t("llm.profile.batch_advanced.label")
	AssertContains(Raw, "{n}", "the batch label must carry the count placeholder")
	AssertContains(Raw, "{s}", "the batch label must carry the plural placeholder")
	for Vector in [[1, ""], [2, "s"], [3, "s"]] {
		_LLM_Menu["n_predictions"] := Vector[1]
		Expected := StrReplace(StrReplace(Raw, "{n}", Vector[1]), "{s}", Vector[2])
		AssertEqual(Expected, LLM_Menu_GetProfileLabel("batch_advanced"), "count " . Vector[1])
	}
	_LLM_Menu["user_profiles"] := [_PRF_Profile("basic", "Overridden")]
	AssertEqual("Overridden", LLM_Menu_GetProfileLabel("basic"), "a user profile shadows the built-in label")
	_LLM_Menu["user_profiles"] := []
	AssertEqual(t("llm.profile.basic.label"), LLM_Menu_GetProfileLabel("basic"))
}
Test("profiles: the label of a user, built-in and unknown profile", _PRF_With.Bind(_PRF_LabelBody))

; One damaged entry of the registry must not cost the user the whole menu.
_PRF_DamagedRecordsBody() {
	global _LLM_Menu
	_LLM_Menu["user_profiles"] := ["u1", 5, [], _PRF_Profile("u1", "Mine")]
	AssertEqual("Mine", LLM_Menu_GetProfileLabel("u1"), "the profile after the damaged entries is found")
	AssertEqual("nobody", LLM_Menu_GetProfileLabel("nobody"), "an unknown id is still shown as is")
	AssertEqual(t("llm.profile.basic.label"), LLM_Menu_GetProfileLabel("basic"), "a built-in keeps its label")
	Rows := _LLM_Menu_ProfileCustomRows(Map(), Map("user_profiles", _LLM_Menu["user_profiles"]))
	AssertEqual(1, Rows.Length, "only the readable profile has a row")
	AssertEqual(1, InStr(Rows[1]["label"], "Mine"))
}
Test("profiles: a damaged entry of the registry is skipped (llm-profile-record-not-a-map)",
	_PRF_With.Bind(_PRF_DamagedRecordsBody))

_PRF_ChoicesBody() {
	global _LLM_Menu, LLM_PROFILE_BUILTIN_ORDER
	_LLM_Menu["user_profiles"] := [Map("label", "no id"), _PRF_Profile("u1", "Mine"), _PRF_Profile("u2")]
	Choices := LLM_Menu_PromptChoices()
	AssertEqual(LLM_PROFILE_BUILTIN_ORDER.Length + 2, Choices.Length, "only the built-ins and the two identified profiles")
	for Index, Id in LLM_PROFILE_BUILTIN_ORDER {
		AssertEqual(Id, Choices[Index]["value"])
		AssertEqual(LLM_Menu_GetProfileLabel(Id), Choices[Index]["label"])
	}
	Base := LLM_PROFILE_BUILTIN_ORDER.Length
	AssertEqual("u1", Choices[Base + 1]["value"])
	AssertEqual("Mine", Choices[Base + 1]["label"])
	AssertEqual("u2", Choices[Base + 2]["value"])
	AssertEqual("u2", Choices[Base + 2]["label"])
	Lines := StrSplit(LLM_Menu_PromptChoicesText(), "`n")
	AssertEqual(Choices.Length, Lines.Length, "one line per choice, without a leading or trailing break")
	for Index, Choice in Choices
		AssertEqual(Choice["value"] . " — " . Choice["label"], Lines[Index])
}
Test("profiles: the prompt choices and their one-per-line text", _PRF_With.Bind(_PRF_ChoicesBody))

_PRF_UniqueLabels() {
	Seen := Map()
	AssertEqual("A", _LLM_Menu_UniqueMenuLabel(Seen, "A"))
	AssertEqual("A #2", _LLM_Menu_UniqueMenuLabel(Seen, "A"))
	AssertEqual("A #3", _LLM_Menu_UniqueMenuLabel(Seen, "A"))
	AssertEqual("A #2 #2", _LLM_Menu_UniqueMenuLabel(Seen, "A #2"), "a typed label equal to a suffixed one is moved on")
	AssertEqual("B", _LLM_Menu_UniqueMenuLabel(Seen, "B"))
	AssertEqual("b #2", _LLM_Menu_UniqueMenuLabel(Seen, "b"), "menus compare captions without case")
	Other := Map()
	AssertEqual("A", _LLM_Menu_UniqueMenuLabel(Other, "A"), "each menu counts on its own")
	Reserved := Map()
	AssertEqual("C #2", _LLM_Menu_UniqueMenuLabel(Reserved, "C #2"))
	AssertEqual("C", _LLM_Menu_UniqueMenuLabel(Reserved, "C"))
	AssertEqual("C #3", _LLM_Menu_UniqueMenuLabel(Reserved, "C"), "a taken suffix is skipped")
}
Test("profiles: menu captions stay unique in a menu, case aside", _PRF_UniqueLabels)




; =====================================
; =====================================
; ======= 3/ Menu rows ================
; =====================================
; =====================================

_PRF_BuiltinRowsBody() {
	global _LLM_Menu, LLM_PROFILE_BUILTIN_ORDER
	_PRF_Stub(LLM_Menu_SetProfile, (Id) => _PRF_Record("set", Id))
	_LLM_Menu["user_profiles"] := []
	_LLM_Menu["profile_id"] := "advanced"
	Rows := _LLM_Menu_ProfileBuiltinRows(Map())
	AssertEqual(LLM_PROFILE_BUILTIN_ORDER.Length, Rows.Length)
	Checked := 0
	for Index, Id in LLM_PROFILE_BUILTIN_ORDER {
		Hint := LLM_Menu_GetProfileHotkeyHint(Id)
		Caption := LLM_Menu_GetProfileLabel(Id) . (Hint != "" ? "  (" . Hint . ")" : "")
		AssertEqual(Caption, Rows[Index]["label"], Id)
		AssertEqual(Id == "advanced" ? 1 : 0, Rows[Index]["checked"] ? 1 : 0, Id)
		Checked += Rows[Index]["checked"] ? 1 : 0
		Rows[Index]["action"].Call("", 0, 0)
		AssertEqual(Id, _PRF_Calls[_PRF_Calls.Length][2], "each row selects its own profile")
	}
	AssertEqual(1, Checked)
	AssertContains(Rows[1]["label"], "(Ctrl+1)")
	AssertFalse(InStr(Rows[6]["label"], "Ctrl+"), "the tone ladder has no hint")
}
Test("profiles: the built-in rows carry hint, check mark and their own action", _PRF_With.Bind(_PRF_BuiltinRowsBody))

_PRF_CustomRowsBody() {
	global _LLM_Menu, LLM_PROFILE_HOTKEY_LIMIT
	_PRF_Stub(LLM_Menu_OnUserProfileClick, (Profile, Args*) => _PRF_Record("click", Profile))
	First := _PRF_Profile("u1", "Same"), Second := _PRF_Profile("u2", "Same"), Third := _PRF_Profile("u3")
	NoId := Map("system_single", "x")
	_LLM_Menu["user_profiles"] := [First, Second, Third, NoId]
	_LLM_Menu["profile_id"] := "u2"
	State := Map()
	AssertTrue(_LLM_Menu_ProfileCustomPresent(State))
	AssertTrue(State["user_profiles"] == _LLM_Menu["user_profiles"])
	Rows := _LLM_Menu_ProfileCustomRows(Map(), State)
	AssertEqual(4, Rows.Length)
	AssertEqual("Same  (Ctrl+6)", Rows[1]["label"])
	AssertEqual("Same  (Ctrl+7)", Rows[2]["label"])
	AssertEqual("u3  (Ctrl+8)", Rows[3]["label"])
	AssertEqual("", Rows[4]["label"], "a profile without id nor label has no caption")
	for Index, Expected in [0, 1, 0, 0]
		AssertEqual(Expected, Rows[Index]["checked"] ? 1 : 0, "row " . Index)
	Rows[2]["action"].Call("", 0, 0)
	AssertTrue(_PRF_Calls[1][2] == Second, "the row opens its own profile")
	_LLM_Menu["user_profiles"] := [_PRF_Profile("a1", "Dup"), _PRF_Profile("a2", "Dup")]
	LLM_PROFILE_HOTKEY_LIMIT := 5
	State := Map("user_profiles", _LLM_Menu["user_profiles"])
	Rows := _LLM_Menu_ProfileCustomRows(Map(), State)
	AssertEqual("Dup", Rows[1]["label"], "past the hotkey limit there is no hint")
	AssertEqual("Dup #2", Rows[2]["label"])
	_LLM_Menu["user_profiles"] := []
	State := Map()
	AssertFalse(_LLM_Menu_ProfileCustomPresent(State), "an empty registry has no custom section")
	AssertEqual(0, State["user_profiles"].Length)
}
Test("profiles: the custom rows carry label, hint, check mark and their profile", _PRF_With.Bind(_PRF_CustomRowsBody))

_PRF_ClonePresentBody() {
	global _LLM_Menu
	for Vector in [["basic", 1], ["translate_ja", 1], ["user_one", 0], ["", 0]] {
		_LLM_Menu["profile_id"] := Vector[1]
		AssertEqual(Vector[2], _LLM_Menu_ProfileClonePresent() ? 1 : 0, Vector[1])
	}
}
Test("profiles: Clone is offered for a built-in active profile only", _PRF_With.Bind(_PRF_ClonePresentBody))




; =====================================
; =====================================
; ======= 4/ Hotkey order =============
; =====================================
; =====================================

_PRF_OrderBody() {
	global _LLM_Menu, LLM_PROFILE_HOTKEY_LIMIT
	_LLM_Menu["user_profiles"] := ["not a map", Map("label", "no id"),
		_PRF_Profile("u1"), _PRF_Profile("u2"), _PRF_Profile("u3"), _PRF_Profile("u4"), _PRF_Profile("u5")]
	Full := ["raw", "basic", "advanced", "batch_advanced", "rewrite", "u1", "u2", "u3", "u4"]
	Order := LLM_Menu_GetHotkeyProfileOrder()
	AssertEqual(9, Order.Length, "the number row has nine keys")
	for Index, Id in Full
		AssertEqual(Id, Order[Index])
	for Limit in [1, 4, 5, 6] {
		LLM_PROFILE_HOTKEY_LIMIT := Limit
		Order := LLM_Menu_GetHotkeyProfileOrder()
		AssertEqual(Limit, Order.Length, "limit " . Limit)
		AssertEqual(Full[Limit], Order[Limit])
	}
	LLM_PROFILE_HOTKEY_LIMIT := 9
	AssertEqual("Ctrl+1", LLM_Menu_GetProfileHotkeyHint("raw"))
	AssertEqual("Ctrl+9", LLM_Menu_GetProfileHotkeyHint("u4"))
	AssertEqual("", LLM_Menu_GetProfileHotkeyHint("u5"), "the tenth profile has no key")
	AssertEqual("", LLM_Menu_GetProfileHotkeyHint("tone_familiar"))
	AssertEqual("", LLM_Menu_GetProfileHotkeyHint("translate_en"))
	Given := Map("user_profiles", [_PRF_Profile("z1")])
	Order := LLM_Menu_GetHotkeyProfileOrder(Given)
	AssertEqual(6, Order.Length)
	AssertEqual("z1", Order[6], "a candidate state is read instead of the live menu")
	AssertEqual(0, LLM_Menu_GetHotkeyProfileOrder(Map("user_profiles", "none")).Length)
	AssertEqual(0, LLM_Menu_GetHotkeyProfileOrder(Map()).Length)
	_LLM_Menu := Map()
	AssertEqual(0, LLM_Menu_GetHotkeyProfileOrder().Length, "a live menu without profiles has no order")
}
Test("profiles: the Ctrl+digit order skips tones and translations up to the limit", _PRF_With.Bind(_PRF_OrderBody))

_PRF_CandidateIdsBody() {
	global LLM_PROFILE_BUILTIN_ORDER
	Ids := _LLM_Menu_ProfileCandidateIds(Map("user_profiles", [_PRF_Profile("u1")]))
	AssertEqual(LLM_PROFILE_BUILTIN_ORDER.Length + 1, Ids.Count)
	AssertTrue(Ids.Has("u1") && Ids.Has("raw") && Ids.Has("translate_ja"))
	for Bad in [0, Map(), Map("user_profiles", "x"), Map("user_profiles", ["text"]),
			Map("user_profiles", [Map("label", "x")]), Map("user_profiles", [Map("id", 5)]),
			Map("user_profiles", [Map("id", "")]), Map("user_profiles", [_PRF_Profile("u1"), _PRF_Profile("u1")]),
			Map("user_profiles", [_PRF_Profile("raw")])]
		AssertEqual(0, _LLM_Menu_ProfileCandidateIds(Bad))
	Saved := LLM_PROFILE_BUILTIN_ORDER
	try {
		for Order in [["a", "a"], [""], [7]] {
			LLM_PROFILE_BUILTIN_ORDER := Order
			AssertEqual(0, _LLM_Menu_ProfileCandidateIds(Map("user_profiles", [])))
		}
		LLM_PROFILE_BUILTIN_ORDER := ["a", "b"]
		AssertEqual(2, _LLM_Menu_ProfileCandidateIds(Map("user_profiles", [])).Count)
	} finally LLM_PROFILE_BUILTIN_ORDER := Saved
}
Test("profiles: candidate ids refuse malformed, empty and duplicate identities", _PRF_With.Bind(_PRF_CandidateIdsBody))




; =====================================
; =====================================
; ======= 5/ Recommendation ===========
; =====================================
; =====================================

_PRF_Info(Type, Params, Active := unset) {
	Info := Map("type", Type, "params_b", Params)
	if IsSet(Active)
		Info["active_b"] := Active
	return Info
}

_PRF_RecommendBody() {
	global _LLM_IndexCache
	Had := IsSet(_LLM_IndexCache)
	Saved := Had ? _LLM_IndexCache : 0
	try {
		_LLM_IndexCache := Map(
			"completion", _PRF_Info("completion", 9.0),
			"b199", _PRF_Info("chat", 1.99), "b200", _PRF_Info("chat", 2.0), "b201", _PRF_Info("chat", 2.01),
			"b399", _PRF_Info("chat", 3.99), "b400", _PRF_Info("chat", 4.0), "b401", _PRF_Info("chat", 4.01),
			"moe-small", _PRF_Info("chat", 40.0, 1.0), "moe-big", _PRF_Info("chat", 1.0, 40.0),
			"moe-half", _PRF_Info("chat", 40.0, 0.5), "moe-zero", _PRF_Info("chat", 40.0, 0.0))
		for Vector in [["completion", "raw"], ["b199", "basic"], ["b200", "advanced"], ["b201", "advanced"],
				["b399", "advanced"], ["b400", "batch_advanced"], ["b401", "batch_advanced"],
				["moe-small", "basic"], ["moe-big", "batch_advanced"], ["moe-half", "basic"],
				["moe-zero", "batch_advanced"], ["", "basic"]]
			AssertEqual(Vector[2], LLM_RecommendProfileForModel(Vector[1]), Vector[1])
		_LLM_IndexCache[""] := _PRF_Info("completion", 9.0)
		AssertEqual("basic", LLM_RecommendProfileForModel(""), "no model never consults the catalogue")

		State := Map("auto_profile_for_model", false, "profile_id", "raw", "model", "b400")
		AssertEqual("raw", LLM_Menu_AutoApplyProfileForModel(State))
		AssertEqual("raw", State["profile_id"], "auto-detection off leaves the choice")
		State["auto_profile_for_model"] := true
		AssertEqual("batch_advanced", LLM_Menu_AutoApplyProfileForModel(State))
		AssertEqual("batch_advanced", State["profile_id"])
		AssertEqual("batch_advanced", LLM_Menu_AutoApplyProfileForModel(State))
	} finally _LLM_IndexCache := Had ? Saved : unset
}
Test("profiles: the recommended profile follows the model size and auto-detection", _PRF_RecommendBody)

_PRF_Slugs() {
	for Vector in [["My Prompt", "my_prompt"], ["  ***Ab-12 !", "ab_12"], ["éà", "profile"], ["", "profile"],
			["___", "profile"], ["x", "x"], ["A  --  B", "a_b"]]
		AssertEqual(Vector[2], LLM_Menu_Slugify(Vector[1]), Vector[1])
}
Test("profiles: a label becomes a lowercase ASCII slug", _PRF_Slugs)

_PRF_SharedCaptionsBody() {
	global _LLM_Menu
	; The tone ladder rows have no hint, so a custom profile past the ninth key can repeat one.
	Twin := t("llm.profile.tone_familiar.label")
	_LLM_Menu["user_profiles"] := [_PRF_Profile("u1"), _PRF_Profile("u2"), _PRF_Profile("u3"),
		_PRF_Profile("u4"), _PRF_Profile("u5", Twin)]
	Count := 0, Suffixed := 0
	for Row in _LLM_Menu_ProfileRows() {
		if !(Row is Map)
			continue
		if Row.Get("label", "") == Twin
			Count += 1
		if Row.Get("label", "") == Twin . " #2"
			Suffixed += 1
	}
	AssertEqual(1, Count)
	AssertEqual(1, Suffixed, "built-in and custom rows share one caption register")
}
Test("profiles: a custom row never repeats a built-in caption", _PRF_With.Bind(_PRF_SharedCaptionsBody))

; tests/unit/ai/settings/test_profile_registry.ahk

; ==============================================================================
; MODULE: Prompt Profile Registry (Windows)
; DESCRIPTION:
; The profile a stored identifier gives, the prompt a profile makes for one or
; several predictions, and what a malformed profiles.json leaves.
;
; ROOT CAUSE ENCODED:
; A profile replaced by another without a word runs a prompt the user did not
; choose; a placeholder left in the prompt reaches the model as an instruction.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Finding a profile =======
; ====================================
; ====================================

; Runs Body with these profiles as the built-in ones.
_LPRG_WithBuiltIn(Profiles, Body) {
	global _LLM_ProfilesCache
	LLM_GetAllProfiles()
	Saved := _LLM_ProfilesCache
	try {
		_LLM_ProfilesCache := Profiles
		Body.Call()
	} finally _LLM_ProfilesCache := Saved
}

_LPRG_Find() {
	Basic := Map("id", "basic"), Other := Map("id", "other"), Mine := Map("id", "mine"), Twin := Map("id", "other", "mine", true)
	_LPRG_WithBuiltIn([Map("label", "no id"), Basic, Other], Body)
	Body() {
		AssertEqual(ObjPtr(Other), ObjPtr(LLM_GetActiveProfile("other")))
		AssertEqual(ObjPtr(Mine), ObjPtr(LLM_GetActiveProfile("mine", [Mine])), "the user's own")
		AssertEqual(ObjPtr(Other), ObjPtr(LLM_GetActiveProfile("other", [Twin])), "a built-in one keeps its name")
		AssertEqual(ObjPtr(Basic), ObjPtr(LLM_GetActiveProfile("gone")), "an absent one falls back to basic")
		AssertEqual(ObjPtr(Other), ObjPtr(LLM_FindProfile("other")))
		AssertEqual(ObjPtr(Mine), ObjPtr(LLM_FindProfile("mine", ["no profile", Mine])))
		for Absent in ["gone", "", 5, "OTHER"]
			AssertEqual("", LLM_FindProfile(Absent), "a named prompt is never replaced, case " . A_Index)
		AssertEqual(3, LLM_GetAllProfiles().Length)
		LLM_GetAllProfiles([Mine])
		AssertEqual(3, LLM_GetAllProfiles().Length, "a user's profile does not stay among the built-in ones")
		AssertEqual(ObjPtr(Mine), ObjPtr(LLM_GetAllProfiles([Mine])[4]), "it comes after them")
	}
	_LPRG_WithBuiltIn([Other], Bare)
	Bare() {
		Raw := LLM_GetActiveProfile("gone")
		AssertEqual("raw|{context}|0", Raw["id"] . "|" . Raw["system_single"] . "|" . Raw["batch"], "without a basic one, the bare context")
	}
}
Test("profile registry: a profile is found by its identifier, basic stands in", _LPRG_Find)

_LPRG_Legacy() {
	global LLM_LEGACY_IDS
	AssertTrue(LLM_LEGACY_IDS.Count > 0, "retired identifiers exist")
	for Old, New in LLM_LEGACY_IDS {
		Profile := Map("id", New)
		_LPRG_WithBuiltIn([Map("id", "decoy"), Profile], Gives.Bind(Profile, Old))
	}
	Gives(Expected, Id) {
		AssertEqual(ObjPtr(Expected), ObjPtr(LLM_GetActiveProfile(Id)), Id)
	}
	Numbered := Map("id", "7")
	_LPRG_WithBuiltIn([Numbered], () => AssertEqual(ObjPtr(Numbered), ObjPtr(LLM_GetActiveProfile(7)), "a number stored without quotes"))
}
Test("profile registry: a retired identifier gives the profile that took its place", _LPRG_Legacy)





; =============================
; =============================
; ======= 2/ The prompt =======
; =============================
; =============================

_LPRG_Prompts() {
	Basic := LLM_GetBasicPrompt()
	Filled := StrReplace(StrReplace(StrReplace(Basic, "{min_words}", "2"), "{max_words}", "9"), "{language}", "fr")
	for Row in [
		["no profile", 1, Filled], [Map(), 1, Filled], [Map(), 3, Filled],
		[Map("system_single", "one"), 1, "one"], [Map("system_single", "one"), 3, "one"],
		[Map("system_single", "one", "system_multi_template", "{n} of {n}"), 1, "one"],
		[Map("system_single", "one", "system_multi_template", "{n} of {n}"), 3, "one`n`n3 of 3"],
		[Map("system_multi_template", "{n}"), 2, "`n`n2"], [Map("system_single", "one", "system_multi_template", ""), 2, "one"],
		[Map("raw_prompt", "raw", "system_single", "one", "system_multi_template", "{n}"), 3, "raw"],
		[Map("raw_prompt", "", "system_single", "one"), 1, "one"],
	]
		AssertEqual(Row[3], LLM_ResolveSystemPrompt(Row[1], Row[2], 2, 9, "fr"), "prompt, case " . A_Index)
	Every := Map("system_single", "{min_words} {max_words} {language} {min_words}")
	AssertEqual("2 9 en 2", LLM_ResolveSystemPrompt(Every, 1, 2, 9), "English when no language is given")
	AssertEqual("0 1 fr 0", LLM_ResolveSystemPrompt(Every, 1, 0, 1, "fr"))
	for Endless in [0, -1]
		AssertEqual("2 unlimited fr 2", LLM_ResolveSystemPrompt(Every, 1, 2, Endless, "fr"), "no upper limit")
}
Test("profile registry: the prompt of a profile, its words filled in", _LPRG_Prompts)





; ===========================
; ===========================
; ======= 3/ The file =======
; ===========================
; ===========================

_LPRG_File() {
	Good := '[{"id":"a","label":"A","system_single":"s","batch":false}]'
	_LCMN_WithShared(Map("profiles.json", Good, "other.json", StrReplace(Good, '"a"', '"b"')), Body)
	Body() {
		global _SharedDir
		AssertEqual("a", LLM_LoadProfilesJSON()[1]["id"], "the shared file by default")
		AssertEqual("b", LLM_LoadProfilesJSON(_SharedDir . "\ai\data\other.json")[1]["id"])
	}
	for Text in ["{}", "[1,", '[{"id":"a"},{"id":"a"}]', "[5]"]
		_LCMN_WithShared(Map("profiles.json", Text), None.Bind("refused: " . Text))
	_LCMN_WithShared(Map(), None.Bind("no file, no profile"))
	None(Message) {
		AssertEqual(0, LLM_LoadProfilesJSON().Length, Message)
	}
}
Test("profile registry: a malformed file gives no profile", _LPRG_File)

; What each refused file leaves in the log: a file that is not there is no fault.
_LPRG_FileInLog() {
	Rejected := "rejected: a record is malformed or duplicated", Unread := "profiles.json parse failed"
	for Row in [[Map(), 0, 0], [Map("profiles.json", "{}"), 0, 0], [Map("profiles.json", "[1,"), 0, 1], [Map("profiles.json", "[5]"), 1, 0]] {
		Lines := _LACN_Logged(_LCMN_WithShared.Bind(Row[1], () => LLM_LoadProfilesJSON()))
		AssertEqual(Row[2], _LPP_LinesWith(Lines, "ERROR", Rejected), "file " . A_Index . ": a bad record")
		AssertEqual(Row[3], _LPP_LinesWith(Lines, "ERROR", Unread), "file " . A_Index . ": a text that is no JSON")
	}
}
Test("profile registry: the log tells why a file gave no profile", _LPRG_FileInLog)

_LPRG_FindOnlyByText() {
	Unnamed := Map("id", ""), Numbered := Map("id", "5")
	AssertEqual("", LLM_FindProfile("", [Unnamed]), "no identifier asks for no profile")
	AssertEqual("", LLM_FindProfile(5, [Numbered]), "a number is no identifier")
	AssertEqual(ObjPtr(Numbered), ObjPtr(LLM_FindProfile("5", [Numbered])), "its text is")
}
Test("profile registry: only a text that is not empty names a profile", _LPRG_FindOnlyByText)

_LPRG_Objects() {
	Raw := ' [ {"id":"a","in":{"x":1},"stop_sequences":["\n","\"q\""]} , } {"id":"b\u00e9","batch" : true} ]'
	Clean := StrReplace(Raw, " , } ", " , ")
	Profiles := LLM_ParseProfilesJSON(Clean)
	AssertEqual(2, Profiles.Length, "one record for each outer object")
	AssertEqual("a", Profiles[1]["id"])
	AssertEqual("bé", Profiles[2]["id"], "a text is decoded")
	AssertEqual(false, Profiles[1]["batch"])
	AssertEqual(true, Profiles[2]["batch"])
	AssertEqual("`n|" . Chr(34) . "q" . Chr(34), _LMCT_Joined(Profiles[1]["stop_sequences"]))
	AssertEqual(0, Profiles[2]["stop_sequences"].Length)
	AssertEqual(0, LLM_ParseProfilesJSON("[]").Length)
	Apart := LLM_ParseProfilesJSON('[{"id":"a"},{"id":"b"},{"label":"C","grid":"9"}]')
	AssertEqual("", Apart[1]["label"], "a record takes nothing from the next one")
	AssertEqual("", Apart[2]["label"], "wherever it stands")
	AssertEqual("", Apart[3]["id"], "nor a field from the end of a longer name")
	Whole := '{"id":"1","label":"2","system_single":"3","system_multi":"4","system_multi_template":"5","raw_prompt":"6"}'
	Profile := LLM_ParseProfileObject(Whole)
	for Index, Name in ["id", "label", "system_single", "system_multi", "system_multi_template", "raw_prompt"]
		AssertEqual(String(Index), Profile[Name], Name)
}
Test("profile registry: each record of a list keeps its own fields", _LPRG_Objects)

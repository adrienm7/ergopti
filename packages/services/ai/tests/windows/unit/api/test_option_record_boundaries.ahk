; tests/unit/ai/api/test_option_record_boundaries.ahk

; ==============================================================================
; MODULE: AI Option Record Boundaries
; DESCRIPTION:
; The record and application validators of ai/engine/api/option_validation.ahk:
; profiles, API entries and per-application overrides at their budgets, with
; the detached copy an accepted one becomes. Uses the helpers of
; test_option_validation_boundaries.ahk.
;
; ROOT CAUSE ENCODED:
; These records come from a hand-edited config.toml: one admitted half typed
; changes which profile or account a request uses.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Profile records =======
; ==================================
; ==================================

_LOVB_BuiltinIds() {
	for Id in ["raw", "basic", "advanced", "batch_advanced", "rewrite", "tone_familiar", "tone_neutral",
		"tone_formal", "tone_very_formal", "translate_en", "translate_ja"]
		AssertEqual(1, LLM_Option_IsBuiltinProfileId(Id), Id)
	for Id in ["", "Raw", "custom", 1]
		AssertEqual(0, LLM_Option_IsBuiltinProfileId(Id), "<" . Id . ">")
	global LLM_PROFILE_HOTKEY_LIMIT
	HadLimit := IsSet(LLM_PROFILE_HOTKEY_LIMIT)
	Saved := HadLimit ? LLM_PROFILE_HOTKEY_LIMIT : 0
	try {
		; The menu index, which the suite does not load, sets the number row's nine
		LLM_PROFILE_HOTKEY_LIMIT := 9
		AssertEqual("raw,basic,advanced,batch_advanced,rewrite,mine",
			_LOVB_Join(LLM_Menu_GetHotkeyProfileOrder(Map("user_profiles", [Map("id", "mine")]))),
			"the Ctrl+digit order leaves out the tones and the live translations")
	} finally {
		LLM_PROFILE_HOTKEY_LIMIT := HadLimit ? Saved : unset
	}
}
Test("LLM options: the built-in profile ids, in menu order", _LOVB_BuiltinIds)

_LOVB_ProfilesCopy() {
	Stops := ["x", "y"]
	Source := Map("id", "mine", "label", "L", "system_single", "", "batch", 1, "temp", 0.5, "count", 3,
		"gone", JSON_NULL, "stop_sequences", Stops)
	Out := LLM_Option_NormalizeUserProfiles([Source, Map("id", "Mine", "batch", 0)])
	AssertEqual(2, Out.Length, "ids differ by case")
	Copy := Out[1]
	AssertEqual(7, Copy.Count, "a null member means absent")
	AssertFalse(Copy.Has("gone"))
	AssertEqual("mine", Copy["id"])
	AssertEqual("", Copy["system_single"])
	AssertEqual(1, Copy["batch"])
	AssertEqual(0, Out[2]["batch"])
	AssertEqual(0.5, Copy["temp"])
	AssertEqual(3, Copy["count"])
	AssertEqual("x,y", _LOVB_Join(Copy["stop_sequences"]))
	Stops.Push("z")
	Source["label"] := "changed"
	AssertEqual(2, Copy["stop_sequences"].Length, "detached from the source")
	AssertEqual("L", Copy["label"])
	AssertEqual(0, LLM_Option_NormalizeUserProfiles([]).Length)
	Shipped := LLM_Option_NormalizeProfileRecords([Map("id", "raw")], true)
	AssertEqual("raw", Shipped[1]["id"], "the shipped registry defines the built-ins")
}
Test("LLM options: an accepted profile is a detached typed copy", _LOVB_ProfilesCopy)

_LOVB_ProfileRefusals() {
	Rows := ["x", ["x"], [Map()], [Map("id", 1)], [Map("id", "")], [Map("id", "raw")],
		[Map("id", "a"), Map("id", "a")], [Map("id", "a", "", 1)], [Map("id", "a", "o", Map())],
		[Map("id", "a", "o", [])], [Map("id", "a", "t", _LOVB_Text(65537))],
		[Map("id", "a", "stop_sequences", "x")], [Map("id", "a", "stop_sequences", [""])],
		[Map("id", "a", "stop_sequences", [1])], [Map("id", "a", "stop_sequences", _LOVB_Items(65))],
		[Map("id", "a", "batch", 2)], [Map("id", "a", "batch", -1)], [Map("id", "a", "batch", "1")],
		[Map("id", "a", "batch", 1.0)], [_LOVB_Fields(33, "id", "a")],
		[Map("id", "a"), Map("id", "b", "batch", 2)]]
	for Field in ["label", "system_single", "system_multi", "system_multi_template", "raw_prompt"]
		Rows.Push([Map("id", "a", Field, 5)])
	for Row in Rows
		AssertEqual(0, LLM_Option_NormalizeUserProfiles(Row), "row " . A_Index)
	Numbered := Map("id", "a")
	Numbered[7] := 1
	AssertEqual(0, LLM_Option_NormalizeUserProfiles([Numbered]), "a key that is no string")
	AssertEqual(1, LLM_Option_NormalizeUserProfiles([_LOVB_Fields(32, "id", "a")]).Length)
	AssertEqual(64, LLM_Option_NormalizeUserProfiles([Map("id", "a", "stop_sequences",
		_LOVB_Items(64))])[1]["stop_sequences"].Length)
	Records := []
	loop 64
		Records.Push(Map("id", "p" . A_Index))
	AssertEqual(64, LLM_Option_NormalizeUserProfiles(Records).Length)
	Records.Push(Map("id", "one_more"))
	AssertEqual(0, LLM_Option_NormalizeUserProfiles(Records))
	; Keys and values share one budget: "id" + "a" + "t" + the value
	Long := _LOVB_Text(65536)
	Full := Map("id", "a")
	loop 15
		Full["t" . Format("{:02}", A_Index)] := Long
	Full["u"] := _LOVB_Text(65536 - 3 - 15 * 3 - 1)
	AssertEqual(1, LLM_Option_NormalizeUserProfiles([Full]).Length, "exactly the whole budget")
	Full["u"] .= "a"
	AssertEqual(0, LLM_Option_NormalizeUserProfiles([Full]))
}
Test("LLM options: one bad profile refuses the whole set", _LOVB_ProfileRefusals)





; ==============================
; ==============================
; ======= 2/ API entries =======
; ==============================
; ==============================

_LOVB_ApiEntries() {
	Source := Map("Id", "a", "Name", "n", "Port", 5)
	Out := LLM_Option_NormalizeApiEntries([Source, {Id: "b", Token: "t"}, Map("Id", "A")])
	AssertEqual(3, Out.Length)
	AssertEqual(3, Out[1].Count)
	AssertEqual(5, Out[1]["Port"])
	AssertTrue(Out[2] is Map)
	AssertEqual("t", Out[2]["Token"])
	Source["Name"] := "changed"
	AssertEqual("n", Out[1]["Name"], "detached from the source")
	AssertEqual(0, LLM_Option_NormalizeApiEntries([]).Length)
	Numbered := Map("Id", "a")
	Numbered[7] := 1
	Rows := ["x", ["x"], [[1]], [Map()], [{Name: "n"}], [Map("Id", 1)], [Map("Id", "")], [{Id: ""}],
		[Map("Id", "a"), {Id: "a"}], [Map("Id", "a", "o", [])], [Map("Id", "a", "", 1)], [Numbered],
		[Map("Id", "a", "t", _LOVB_Text(65537))], [_LOVB_Fields(33, "Id", "a")],
		[Map("Id", "a"), Map("Id", "b", "o", Map())]]
	for Field in ["Name", "Provider", "BaseUrl", "Token", "Model"]
		Rows.Push([Map("Id", "a", Field, 5)])
	for Row in Rows
		AssertEqual(0, LLM_Option_NormalizeApiEntries(Row), "row " . A_Index)
	AssertEqual(1, LLM_Option_NormalizeApiEntries([_LOVB_Fields(32, "Id", "a")]).Length)
	Records := []
	loop 64
		Records.Push(Map("Id", "p" . A_Index))
	AssertEqual(64, LLM_Option_NormalizeApiEntries(Records).Length)
	Records.Push(Map("Id", "one_more"))
	AssertEqual(0, LLM_Option_NormalizeApiEntries(Records))
	Long := _LOVB_Text(65536)
	Full := Map("Id", "a")
	loop 15
		Full["t" . Format("{:02}", A_Index)] := Long
	Full["u"] := _LOVB_Text(65536 - 3 - 15 * 3 - 1)
	AssertEqual(1, LLM_Option_NormalizeApiEntries([Full]).Length, "exactly the whole budget")
	Full["u"] .= "a"
	AssertEqual(0, LLM_Option_NormalizeApiEntries([Full]))
}
Test("LLM options: an API entry is a detached typed record", _LOVB_ApiEntries)





; ===============================
; ===============================
; ======= 3/ Applications =======
; ===============================
; ===============================

_LOVB_AppIdentity() {
	for Row in [[" `t`r`nCode.EXE `t", "code"], ["a.exe.txt", "a.exe.txt"], ["xexe", "xexe"], ["exe", "exe"],
		[".exe", ""], ["", ""], [5, ""], ["a" . Chr(1), ""], ["a" . Chr(31) . "b", ""], ["a" . Chr(127), ""],
		["a b", "a b"]]
		AssertEqual(Row[2], LLM_AppIdentity_Normalize(Row[1]), "row " . A_Index)
	AssertEqual(_LOVB_Text(256), LLM_AppIdentity_Normalize(_LOVB_Text(256)))
	AssertEqual("", LLM_AppIdentity_Normalize(_LOVB_Text(257)))
}
Test("LLM options: an application is keyed without case or .exe", _LOVB_AppIdentity)

_LOVB_AppOverrides() {
	Source := Map()
	Source.CaseSense := false
	Source["Code"] := "raw"
	Out := LLM_Option_NormalizeAppProfileOverrides(Source)
	AssertEqual("raw", Out["CODE"], "the source's case rule is kept")
	Source["Code"] := "basic"
	AssertEqual("raw", Out["Code"], "detached from the source")
	AssertEqual(1, LLM_Option_NormalizeAppProfileOverrides(Map("a", "b")).CaseSense == "On")
	Numbered := Map()
	Numbered[7] := "raw"
	for Row in ["x", [], Map("", "raw"), Map("a", ""), Map("a", 1), Numbered]
		AssertEqual(0, LLM_Option_NormalizeAppProfileOverrides(Row), "row " . A_Index)
	Many := Map()
	loop 512
		Many["a" . A_Index] := "raw"
	AssertEqual(512, LLM_Option_NormalizeAppProfileOverrides(Many).Count)
	Many["one_more"] := "raw"
	AssertEqual(0, LLM_Option_NormalizeAppProfileOverrides(Many))
	Long := _LOVB_Text(65536)
	Full := Map()
	loop 8
		Full[_LOVB_Text(65535, "k") . A_Index] := Long
	AssertEqual(8, LLM_Option_NormalizeAppProfileOverrides(Full).Count, "exactly the whole budget")
	Full["z"] := "r"
	AssertEqual(0, LLM_Option_NormalizeAppProfileOverrides(Full))
}
Test("LLM options: per-application profiles are copied or refused whole", _LOVB_AppOverrides)

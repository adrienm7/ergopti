; tests/meta/ai/profiles/test_menu_unique_labels.ahk

; ==============================================================================
; MODULE: LLM Profile Menu Label-Uniqueness Guard Meta Test
; DESCRIPTION:
; Regression guard for duplicate-user-profile-label-menu-collapse.
;
; AHK v2's Menu.Add with an already-present label MODIFIES that item in place
; instead of appending: two Adds of the same text leave GetMenuItemCount at 1 and
; the second callback owns the row. RegisterMenuItem then sees the count did not
; grow, falls through to _FindUniqueMenuItemIdByName, gets the single surviving
; id and rebinds it - with a fresh token - to the newcomer. The earlier row's
; TrackedObj is orphaned for good.
;
; LLM_Menu_BuildProfileMenu builds its user rows straight from p["label"], which
; is free text the user typed in "Creer un profil" (that dialog performs no
; uniqueness check). The "  (Ctrl+n)" hint appended next to each row hides the
; collision for the first few profiles only: LLM_Menu_GetProfileHotkeyHint
; returns "" past LLM_PROFILE_HOTKEY_LIMIT, so from the sixth user profile
; onward two profiles named the same collapse into one row. The older one can
; never be selected, edited or deleted from the menu, and if it is the active
; one the checkmark is painted on the other profile's row.
;
; Nothing reports this. Menu.Add's in-place update is not an error, and
; RegisterMenuItem's "Ambiguous or unresolvable menu label" warning fires only
; when TWO items carry the text - here there is only ever one.
;
; THE FIX (the contract this test pins): every row label in the profile menu goes
; through a per-menu disambiguator that suffixes " #2", " #3"... to repeats,
; exactly like _HS_BuildDisambiguatedSectionLabels already does for personal
; hotstring sections.
;
; The frame tests below build the real profile rows and the Win32 menu from
; them: a builtin and three free-text duplicates beyond the hotkey hints stay
; four rows with their own callbacks and checkmark, through one shared counter.
; ==============================================================================

#Requires AutoHotkey v2.0





; Exercise actual provider data and Win32 row addition beyond the hotkey range.
_LPUL_ActualFrameKeepsDuplicateBuiltinAndUserRows() {
	global _LLM_Menu, LLM_PROFILE_BUILTIN_ORDER, LLM_PROFILE_HOTKEY_LIMIT
	global LLM_TONE_LADDER, LLM_PROFILE_LIVE_TRANSLATIONS
	Previous := _LLM_Menu
	SavedContext := Map("had_order", IsSet(LLM_PROFILE_BUILTIN_ORDER),
		"had_limit", IsSet(LLM_PROFILE_HOTKEY_LIMIT),
		"had_tone", IsSet(LLM_TONE_LADDER),
		"had_live", IsSet(LLM_PROFILE_LIVE_TRANSLATIONS))
	if IsSet(LLM_PROFILE_BUILTIN_ORDER)
		SavedContext["order"] := LLM_PROFILE_BUILTIN_ORDER
	if IsSet(LLM_PROFILE_HOTKEY_LIMIT)
		SavedContext["limit"] := LLM_PROFILE_HOTKEY_LIMIT
	if IsSet(LLM_TONE_LADDER)
		SavedContext["tone"] := LLM_TONE_LADDER
	if IsSet(LLM_PROFILE_LIVE_TRANSLATIONS)
		SavedContext["live"] := LLM_PROFILE_LIVE_TRANSLATIONS
	Built := false
	try {
		; The direct native fixture may start without its number-row context.
		; Use the actual declarations, then restore exact absent/value identities.
		LLM_PROFILE_BUILTIN_ORDER := _LPUL_NativeProfileArray("LLM_PROFILE_BUILTIN_ORDER")
		LLM_TONE_LADDER := _LPUL_NativeProfileArray("LLM_TONE_LADDER")
		LLM_PROFILE_LIVE_TRANSLATIONS := _LPUL_NativeProfileArray("LLM_PROFILE_LIVE_TRANSLATIONS")
		LLM_PROFILE_HOTKEY_LIMIT := _LPUL_NativeProfileHotkeyLimit()
		_LLM_Menu := _HSDeepCloneMap(Previous)
		_LLM_Menu["user_profiles"] := []
		; The complete native frame reaches the genuine empty per-app owner too.
		_LLM_Menu["app_profile_overrides"] := Map()
		BuiltinId := ""
		for Id in LLM_PROFILE_BUILTIN_ORDER {
			if LLM_Menu_GetProfileHotkeyHint(Id) == "" {
				BuiltinId := Id
				break
			}
		}
		AssertFalse(BuiltinId == "", "the genuine catalogue contains an unhinted builtin")
		SharedLabel := LLM_Menu_GetProfileLabel(BuiltinId)
		loop LLM_PROFILE_HOTKEY_LIMIT
			_LLM_Menu["user_profiles"].Push(Map("id", "lpul_filler_" . A_Index, "label", "LPUL filler " . A_Index))
		for Index in [1, 2, 3]
			_LLM_Menu["user_profiles"].Push(Map("id", "lpul_duplicate_" . Index, "label", SharedLabel))
		_LLM_Menu["profile_id"] := "lpul_duplicate_3"
		for Index in [1, 2, 3]
			AssertEqual("", LLM_Menu_GetProfileHotkeyHint("lpul_duplicate_" . Index),
				"the duplicate cases must really be beyond all native hotkey hints")
		Rows := _LLM_Menu_ProfileRows()
		AssertTrue(Rows is Array && Rows.Length > 0,
			"the genuine complete profile frame must be admitted before label enumeration")
		Seen := Map(), Matches := []
		for Row in Rows {
			if !Row.Has("label")
				continue
			AssertFalse(Seen.Has(Row["label"]), "every actual frame label remains unique")
			Seen[Row["label"]] := true
			for Expected in [SharedLabel, SharedLabel . " #2", SharedLabel . " #3", SharedLabel . " #4"] {
				if Row["label"] == Expected {
					AssertTrue(HasMethod(Row["action"], "Call"), "each colliding profile retains its native callback")
					Matches.Push(Row)
				}
			}
		}
		AssertEqual(4, Matches.Length, "one builtin and three free-text duplicates remain four rows")
		AssertFalse(Matches[1]["checked"])
		AssertFalse(Matches[2]["checked"])
		AssertFalse(Matches[3]["checked"])
		AssertTrue(Matches[4]["checked"], "the active third user profile owns its own checkmark")
		AssertFalse(Matches[2]["action"] == Matches[3]["action"], "distinct profile callbacks cannot collapse")
		Built := LLM_Menu_BuildProfileMenu()
		AssertEqual(Rows.Length, DllCall("GetMenuItemCount", "ptr", Built.Handle, "int"),
			"the actual Win32 menu appends every frame row rather than replacing duplicate text")
		for Expected in [SharedLabel, SharedLabel . " #2", SharedLabel . " #3", SharedLabel . " #4"] {
			Found := 0
			loop DllCall("GetMenuItemCount", "ptr", Built.Handle, "int")
				if _CTC_LabelAt(Built, A_Index - 1) == Expected
					Found += 1
			AssertEqual(1, Found, "each independently expected duplicate label exists exactly once in Win32")
		}
	} finally {
		try {
			if Built is Menu
				_CTC_ReleaseMenu(Built)
		} finally {
			_LLM_Menu := Previous
			LLM_PROFILE_BUILTIN_ORDER := SavedContext["had_order"] ? SavedContext["order"] : unset
			LLM_PROFILE_HOTKEY_LIMIT := SavedContext["had_limit"] ? SavedContext["limit"] : unset
			LLM_TONE_LADDER := SavedContext["had_tone"] ? SavedContext["tone"] : unset
			LLM_PROFILE_LIVE_TRANSLATIONS := SavedContext["had_live"] ? SavedContext["live"] : unset
		}
	}
}
Test("menu_profiles: actual Win32 frame preserves builtin and repeated user labels beyond hotkey hints",
	_LPUL_ActualFrameKeepsDuplicateBuiltinAndUserRows)


; Read only the genuine executable module constants through the canonical
; production census. This fixture never copies the native profile policies.
_LPUL_NativeProfileConstant(Name, ArrayValue) {
	Source := _DriverSourceNoComments()
	Code := _DriverMaskNonCode(&Source)
	Pattern := "m)^[ \t]*global[ \t]+" . Name . "[ \t]*:=[ \t]*"
		. (ArrayValue ? "(\[[\s\S]*?\])" : "([0-9]+)[ \t]*$")
	Position := RegExMatch(Source, Pattern, &Found)
	AssertTrue(Position > 0, "the actual native profile constant must exist: " . Name)
	AssertFalse(RegExMatch(Source, Pattern, , Position + StrLen(Found[0])) > 0,
		"the native profile constant must have one genuine declaration: " . Name)
	Offset := InStr(Found[0], Name, true)
	AssertEqual(Name, SubStr(Code, Position + Offset - 1, StrLen(Name)),
		"quoted or commented data cannot initialize a native constant")
	return Found[1]
}
_LPUL_NativeProfileArray(Name) {
	AssertTrue(Name == "LLM_PROFILE_BUILTIN_ORDER" || Name == "LLM_TONE_LADDER"
		|| Name == "LLM_PROFILE_LIVE_TRANSLATIONS", "only actual native profile arrays are fixture dependencies")
	Value := JsonParse(_LPUL_NativeProfileConstant(Name, true))
	AssertTrue(Value is Array && Value.Length > 0, "the genuine native profile dependency is a nonempty array")
	for Id in Value
		AssertTrue(Id is String && Id != "", "the genuine native profile dependency contains actual ids")
	return Value
}
_LPUL_NativeProfileHotkeyLimit() {
	Value := Integer(_LPUL_NativeProfileConstant("LLM_PROFILE_HOTKEY_LIMIT", false))
	AssertEqual(9, Value, "the actual native number-row protocol still owns nine hints")
	return Value
}


_LPUL_ActualFrameSuffixCollision(Order) {
	global _LLM_Menu, LLM_PROFILE_BUILTIN_ORDER, LLM_PROFILE_HOTKEY_LIMIT
	global LLM_TONE_LADDER, LLM_PROFILE_LIVE_TRANSLATIONS
	Previous := _LLM_Menu
	SavedContext := Map("had_order", IsSet(LLM_PROFILE_BUILTIN_ORDER),
		"had_limit", IsSet(LLM_PROFILE_HOTKEY_LIMIT),
		"had_tone", IsSet(LLM_TONE_LADDER),
		"had_live", IsSet(LLM_PROFILE_LIVE_TRANSLATIONS))
	if IsSet(LLM_PROFILE_BUILTIN_ORDER)
		SavedContext["order"] := LLM_PROFILE_BUILTIN_ORDER
	if IsSet(LLM_PROFILE_HOTKEY_LIMIT)
		SavedContext["limit"] := LLM_PROFILE_HOTKEY_LIMIT
	if IsSet(LLM_TONE_LADDER)
		SavedContext["tone"] := LLM_TONE_LADDER
	if IsSet(LLM_PROFILE_LIVE_TRANSLATIONS)
		SavedContext["live"] := LLM_PROFILE_LIVE_TRANSLATIONS
	Built := false
	try {
		; The direct native fixture may start without its number-row context.
		; Use the actual declarations, then restore exact absent/value identities.
		LLM_PROFILE_BUILTIN_ORDER := _LPUL_NativeProfileArray("LLM_PROFILE_BUILTIN_ORDER")
		LLM_TONE_LADDER := _LPUL_NativeProfileArray("LLM_TONE_LADDER")
		LLM_PROFILE_LIVE_TRANSLATIONS := _LPUL_NativeProfileArray("LLM_PROFILE_LIVE_TRANSLATIONS")
		LLM_PROFILE_HOTKEY_LIMIT := _LPUL_NativeProfileHotkeyLimit()
		_LLM_Menu := _HSDeepCloneMap(Previous)
		_LLM_Menu["user_profiles"] := []
		; The complete native frame reaches the genuine empty per-app owner too.
		_LLM_Menu["app_profile_overrides"] := Map()
		loop LLM_PROFILE_HOTKEY_LIMIT
			_LLM_Menu["user_profiles"].Push(Map("id", "lpul_suffix_filler_" . A_Index, "label", "LPUL suffix filler " . A_Index))
		Labels := Order == "generated-first" ? ["LPUL collision", "LPUL collision", "LPUL collision #2"]
			: Order == "literal-first" ? ["LPUL collision #2", "LPUL collision", "LPUL collision"]
			: Order == "case-generated-first" ? ["LPUL collision", "lpul collision", "LPUL COLLISION #2"]
			: ["LPUL COLLISION #2", "LPUL collision", "lpul collision"]
		for Index, Label in Labels {
			Id := "lpul_suffix_case_" . Index
			_LLM_Menu["user_profiles"].Push(Map("id", Id, "label", Label))
			AssertEqual("", LLM_Menu_GetProfileHotkeyHint(Id), "Each real custom profile must be beyond the hotkey range")
		}
		_LLM_Menu["profile_id"] := "lpul_suffix_case_2"
		Rows := _LLM_Menu_ProfileRows()
		AssertTrue(Rows is Array && Rows.Length > 0)
		Built := LLM_Menu_BuildProfileMenu()
		NativeCount := DllCall("GetMenuItemCount", "ptr", Built.Handle, "int")
		Collisions := 0, Seen := Map()
		Seen.CaseSense := false
		for Row in Rows {
			if !Row.Has("label") || Row["label"] == ""
				continue
			if Seen.Has(Row["label"])
				Collisions += 1
			Seen[Row["label"]] := true
		}
		_TestPrint("# profile-suffix order=" . Order . " rows=" . Rows.Length . " native=" . NativeCount . " collisions=" . Collisions)
		AssertEqual(0, Collisions, "A generated suffix cannot collide with an admitted literal profile label")
		AssertEqual(Rows.Length, NativeCount, "Every genuine frame row must survive actual Win32 Menu.Add")
	} finally {
		try {
			if Built is Menu
				_CTC_ReleaseMenu(Built)
		} finally {
			_LLM_Menu := Previous
			LLM_PROFILE_BUILTIN_ORDER := SavedContext["had_order"] ? SavedContext["order"] : unset
			LLM_PROFILE_HOTKEY_LIMIT := SavedContext["had_limit"] ? SavedContext["limit"] : unset
			LLM_TONE_LADDER := SavedContext["had_tone"] ? SavedContext["tone"] : unset
			LLM_PROFILE_LIVE_TRANSLATIONS := SavedContext["had_live"] ? SavedContext["live"] : unset
		}
	}
}
for _LPUL_Order in ["generated-first", "literal-first", "case-generated-first", "case-literal-first"]
	Test("menu_profiles: " . _LPUL_Order . " preserves literal suffix labels (profile-suffix-menu-owner)",
		_LPUL_ActualFrameSuffixCollision.Bind(_LPUL_Order))

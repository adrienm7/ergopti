; tests/unit/hotstrings/engine/engine/test_app_scope.ahk

; ==============================================================================
; MODULE: Applications With Personal Hotstrings Only (hotstrings-personal-only-apps)
; DESCRIPTION:
; Replays _shared/tests/corpus/hotstrings/app_scope_vectors.json through
; hotstrings/engine/catalogue/app_scope.ahk (macOS and Linux replay it against the
; shared Lua module), each source of hotstrings as the Spec its registrar makes,
; then the real matcher: a silenced pack entry leaves its place to a personal one,
; and the repeat key is off.
; ==============================================================================

#Requires AutoHotkey v2.0

_ASC_Corpus() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\app_scope_vectors.json", "UTF-8"))
}

TestAppScope_Vectors() {
	for Vec in _ASC_Corpus()["scopes"] {
		App := Vec.Has("app") ? Vec["app"] : ""
		AssertEqual(Vec["scope"] == "none" ? 1 : 0,
			GameChat_AppListed(Vec["disabled"], Vec["platform"], App) ? 1 : 0, Vec["name"] . ": silenced")
		AssertEqual(Vec["scope"] == "personal" ? 1 : 0,
			HotstringAppPersonalOnly(Vec["disabled"], Vec["personal_only"], Vec["platform"], App) ? 1 : 0,
			Vec["name"] . ": personal only")
	}
}
Test("application scope: the shared vectors (hotstrings-personal-only-apps)", TestAppScope_Vectors)

; The Spec a source registers, 0 for one that is no Spec of the matcher's index.
_ASC_SpecOf(Source) {
	Meta(Category, IsPrivate := false) => _MakeHotstringMeta("x", "adr", true, false, 0, false, Category, "s", 10, IsPrivate, false)
	switch Source {
		case "personal_file": return Meta("personal")
		case "extra_personal_file":
			return _MakeHotstringMeta("x", "adr", true, false, 0, false, "Mail", "s", 10, false, false, unset,
				PersonalFileDescribe(["work", "mail.toml"]))
		case "personal_tag": return Meta("personal", true)
		case "personal_prefix": return Meta("dynamichotstrings", true)
		case "shipped_catalogue": return Meta("rolls")
		case "language_pack": return Meta("french_autocorrection")
		case "extension_pack": return Meta("ext:demo:phrases")
		case "date": return Meta("dynamichotstrings")
	}
	return 0
}

TestAppScope_Owners() {
	Checked := 0
	for Vec in _ASC_Corpus()["sources"] {
		Spec := _ASC_SpecOf(Vec["source"])
		; The user's code runs outside the matcher and the repeat has its own gate, tested below.
		if !IsObject(Spec) {
			AssertTrue(Vec["source"] == "user_code" || Vec["source"] == "repeat_key", "no Spec for " . Vec["source"])
			continue
		}
		Checked += 1
		AssertEqual(Vec["personal"] ? 1 : 0, HotstringSpecIsPersonal(Spec) ? 1 : 0, Vec["source"])
	}
	AssertEqual(8, Checked, "every source that registers a Spec")
}
Test("application scope: a Spec names its owner (hotstrings-personal-only-apps)", TestAppScope_Owners)

TestAppScope_Matcher() {
	global HSE_PersonalOnly, HSE_RepeatEnabled, HSE_WORD_TERMINATORS, _HotstringRegistrar
	Saved := [HSE_RepeatEnabled, HSE_WORD_TERMINATORS, _HotstringRegistrar]
	_HotstringRegistrar := 0, HSE_WORD_TERMINATORS := " `t`n", HSE_RepeatEnabled := true
	HSE_RegistryClear()
	HSE_HardReset()
	HSE_FeedReset(true)
	Type(Text) {
		HSE_FeedReset(true)
		Match := ""
		for Char in StrSplit(Text)
			Match := HSE_FeedChar(Char, true)
		return IsObject(Match) ? Match.Replacement : ""
	}
	try {
		CreateHotstring("*", "adr", "adresse", Map("Category", "rolls", "Priority", 90))
		CreateHotstring("*", "adr", "12 rue des Lilas", Map("Category", "personal", "Priority", 10))
		HotstringScopePublish(false)
		AssertEqual("adresse", Type("adr"), "elsewhere the pack entry wins")
		HotstringScopePublish(true)
		AssertEqual("12 rue des Lilas", Type("adr"), "the personal entry fires behind the silenced one")
		Type("poz")
		AssertFalse(IsObject(HSE_TryRepeatKey("z")), "the repeat key is not the user's own hotstring")
		HotstringScopePublish(false)
		Type("poz")
		AssertTrue(IsObject(HSE_TryRepeatKey("z")), "and repeats again elsewhere")
	} finally {
		HotstringScopePublish(false)
		HSE_RepeatEnabled := Saved[1], HSE_WORD_TERMINATORS := Saved[2], _HotstringRegistrar := Saved[3]
		HSE_RegistryClear()
		HSE_HardReset()
	}
}
Test("application scope: the matcher silences the packs (hotstrings-personal-only-apps)", TestAppScope_Matcher)

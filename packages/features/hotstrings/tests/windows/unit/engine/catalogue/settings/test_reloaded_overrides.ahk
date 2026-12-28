; tests/unit/hotstrings/engine/catalogue/settings/test_reloaded_overrides.ahk

; ==============================================================================
; MODULE: Reading the Override File Again
; DESCRIPTION:
; A file changed by another program is read again as a whole. When it cannot be
; read, the settings in use stay as they are and the log says why. The settings
; of the default delimiters are read from their shared list.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ A second reading =======
; ===================================
; ===================================

_ORD_Reads() {
	Body(Path, Logged) {
		global _HotstringsOverrides
		_ORL_Write(Path, "[rolls]`ndelay = 2`n[rolls.names]`ndelay = 0.5`n[magickey]`ndelay_offset = 1`n[_global]`npriority = 1`n")
		AssertTrue(HotstringsConfigReload() == true)
		AssertExact("DEBUG HotstringsConfig: Overrides reloaded from disk.", _PRS_Take(Logged))
		AssertExact("2 0.5 1.75", _OLD_Delays(), "older delays included")
		AssertExact("", _HotstringsOverrides["rolls"].LegacyDelay . _HotstringsOverrides["rolls"].Sections["names"].LegacyDelay)
		AssertTrue(HotstringsClearOverride("rolls", "", "delay"))
		AssertEqual(0.75, HotstringsResolve("rolls").Delay)
		Held := _ConfigWriteLeaseTryAcquire(Path, "probe")
		AssertTrue(Held is Object, "the file is free again")
		_PRS_Take(Logged)
		AssertTrue(HotstringsConfigReload() == false)
		AssertExact("ERROR HotstringsConfig: Cannot reload overrides for 'FILE': another configuration transaction already owns the path. The change is NOT persisted.",
			_PRS_Take(Logged))
		_ConfigWriteLeaseRelease(Held)
		Seen := []
		Parse(Given) {
			Seen.Push(Given == Path, A_IsCritical, _ConfigWriteLeaseTryAcquire(Path, "probe") is Object)
			return _ParseOverrides(Given)
		}
		Critical(40)
		Done := HotstringsConfigReload(Parse), After := A_IsCritical
		Critical("Off")
		AssertExact("1 40 1 0 0", Done . " " . After . " " . _HUI_Join(Seen, " "), "keys go through during the reading")
	}
	_ORL_With("", Body)
}
Test("override reload: the whole file is taken, older delays included (override-reload)", _ORD_Reads)

_ORD_Refusals() {
	Body(Path, Logged) {
		global _HotstringsOverridesPath, _HotstringsOverrides
		Live := _HotstringsOverrides
		Refused(Why, Parse := 0) {
			AssertTrue(HotstringsConfigReload(Parse) == false)
			AssertExact("ERROR HotstringsConfig: " . Why, _PRS_Take(Logged))
			AssertTrue(_HotstringsOverrides == Live, "the settings in use stay")
			_HotstringsOverridesPath := Path
		}
		Refused("Cannot reload overrides from 'FILE': no luck. The live catalogue is unchanged.", Broken)
		for Answer in [0, "", []]
			Refused("Cannot reload overrides from 'FILE': the parser returned no Map. The live catalogue is unchanged.", ((Value, *) => Value).Bind(Answer))
		Refused("Cannot reload overrides without the exact parsed source receipt.", (*) => Map())
		Refused("Cannot reload overrides without the exact parsed source receipt.", (*) => _ParseOverrides(Path . ".other"))
		Refused("Cannot reload overrides from 'FILE': the admitted owner no longer owns the exact path. The live catalogue is unchanged.", Relocated)
		_ORL_Write(Path, "[_global]`ndelay = 1`n")
		Refused("Cannot reload overrides before the legacy default delay is migrated at startup. The source and live state are unchanged.")
		_ORL_Write(Path, "")
		for Answer in [0, "1", 2]
			_HUI_With([[_HotstringsPublishOverrideCandidate, ((Value, *) => Value).Bind(Answer)]],
				() => Refused("Cannot reload overrides from 'FILE': live publication was refused."))
		_HotstringsOverridesPath := ""
		Refused("Cannot reload overrides: HotstringsConfigInit has not provided an override path. The change is NOT persisted.")
		AssertEqual(0, A_IsCritical)
		Broken(*) {
			throw Error("no luck")
		}
		Relocated(Given) {
			Read := _ParseOverrides(Given)
			_HotstringsOverridesPath := Given . ".other"
			return Read
		}
	}
	_ORL_With("[rolls]`npriority = 3`n", Body)
}
Test("override reload: an unreadable file changes nothing and says why (override-reload)", _ORD_Refusals)

_ORD_Publication() {
	Body(Path, Logged) {
		global _HotstringsOverrides
		Before := HotstringsResolve("rolls").Delay
		Next := _ParseOverrides(Path)
		AssertTrue(_HotstringsPublishOverrideCandidate(Next) == 1)
		AssertTrue(_HotstringsOverrides == Next)
		AssertExact("1.75 2.75", Before . " " . Format("{:g}", (_ORL_Write(Path, "[rolls]`ndelay_offset = 2`n"), _HotstringsPublishOverrideCandidate(_ParseOverrides(Path)), HotstringsResolve("rolls").Delay)))
	}
	_ORL_With("[rolls]`ndelay_offset = 1`n", Body)
}
Test("override reload: new settings are in use at once (override-reload)", _ORD_Publication)





; =====================================
; =====================================
; ======= 2/ Default delimiters =======
; =====================================
; =====================================

_ORD_Delimiters() {
	for Row in [[[], "ab", 0, 0], [["a"], "ab", 1, 1], [["a", "b"], "ab", 1, 1], [["a", "c"], "ab", 0, 1], [["c"], "ab", 0, 0], [["A"], "ab", 0, 0], [["a"], "", 0, 0]] {
		AssertTrue(HSE_TerminatorEntryEnabled(Row[1], Row[2]) == Row[3], "whole " . A_Index)
		AssertTrue(HSE_TerminatorAnyCharIn(Row[1], Row[2]) == Row[4], "any " . A_Index)
	}
}
Test("delimiters: one of several characters needs all of them to be on (override-reload)", _ORD_Delimiters)

_ORD_DefaultDelimiters() {
	global HSE_Terminators
	Shipped := _HSE_TerminatorShippedKeys()
	AssertExact("space", Shipped["space"]["key"])
	Keys := []
	for Key in Shipped
		if (Key != "separator")
			Keys.Push(Key)
	Row(Key, Chars, On, Consume, Kind := "") {
		Entry := Map("key", Key, "chars", Chars, "default_enabled", On, "consume", Consume)
		if Kind != ""
			Entry["type"] := Kind
		return Entry
	}
	Rows := [Row(Keys[1], ["a", "b"], true, true), Row(Keys[2], ["c"], true, true, "separator"), Row(Keys[3], ["d"], false, true), Row(Keys[4], ["e"], true, false, "other"),
		Row("mine", ["f"], true, true), Row(Keys[5], ["g"], true, true)]
	Saved := HSE_Terminators
	Fake := {}
	Fake.DefineProp("all", { Call: (This) => Rows })
	try {
		HSE_Terminators := Fake
		AssertExact("abeg", HSE_TerminatorDefaultWordDelimiters())
		AssertExact("abg", HSE_TerminatorDefaultConsumedDelimiters())
		Rows := []
		AssertExact("|", HSE_TerminatorDefaultWordDelimiters() . "|" . HSE_TerminatorDefaultConsumedDelimiters(), "none at all")
	} finally HSE_Terminators := Saved
}
Test("delimiters: only the shipped ones are on by default (override-reload)", _ORD_DefaultDelimiters)

; The shipped terminators are read once from the generated catalogue.
_ORD_ShippedOnce() {
	First := _HSE_TerminatorShippedKeys()
	Later := _HUI_With([[Terminators.Prototype, "all", () => [Map("key", "added_later")]]], _HSE_TerminatorShippedKeys)
	AssertTrue(Later == First, "the same keys every time")
	AssertTrue(First.Has("space") && !First.Has("added_later"), "never one added later")
}
Test("delimiters: the shipped ones are read once (override-reload)", _ORD_ShippedOnce)

; The magic key of the settings ends a word and is taken away with it.
_ORD_MagicKey() {
	global HSE_Terminators, HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS
	Saved := [HSE_Terminators, HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS]
	try {
		HSE_Terminators := Terminators()
		HSE_WORD_TERMINATORS := "old", HSE_CONSUMED_DELIMITERS := "old"
		HotstringsConfigApplyMagicKey("😀")
		AssertExact(HotstringsGetWordDelimiters() . "|" . HotstringsGetConsumedDelimiters(), HSE_WORD_TERMINATORS . "|" . HSE_CONSUMED_DELIMITERS)
		AssertTrue(InStr(HSE_WORD_TERMINATORS, "😀") > 0 && InStr(HSE_CONSUMED_DELIMITERS, "😀") > 0)
	} finally HSE_Terminators := Saved[1], HSE_WORD_TERMINATORS := Saved[2], HSE_CONSUMED_DELIMITERS := Saved[3]
}
Test("delimiters: the magic key is one of them (override-reload)", _ORD_MagicKey)

; The shared defaults and the older delimiter strings start empty until boot
; loads them, so a missing load fails fast instead of using an invented value.
; The load replaces them before any runtime call can look, so the declarations
; themselves are read.
_ORD_DefaultsStartEmpty() {
	Source := _DriverSourceNoComments()
	Declared(Name) {
		Found := [], Position := 1
		while Position := RegExMatch(Source, "m)^global " . Name . " := (.*)$", &Match, Position)
			Found.Push(Match[1]), Position += Match.Len
		AssertExact(1, Found.Length, Name . " has one declaration")
		return _HUI_Join(Found, " ")
	}
	for Name in ["GLOBAL_DEFAULT_DELAY", "GLOBAL_DEFAULT_COLOR", "DYN_HOTSTRINGS_DEFAULT_DELAY"]
		AssertExact('""', Declared(Name), Name . " is declared once, empty")
	AssertExact('{ Word: "", Consumed: "" }', Declared("_HotstringsLegacyDelimiters"), "no older delimiter is known before the file is read")
}
Test("delimiters: the shared defaults start empty until boot loads them (override-reload)", _ORD_DefaultsStartEmpty)

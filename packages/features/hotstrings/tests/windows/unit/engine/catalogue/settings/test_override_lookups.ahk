; tests/unit/hotstrings/engine/catalogue/settings/test_override_lookups.ahk

; ==============================================================================
; MODULE: Looking Up and Moving Hotstring Settings
; DESCRIPTION:
; A category is not mistaken for one of its sections whatever their names, a
; start without all of its settings still moves the delays of an earlier version,
; a copied setting keeps all it held, and nobody may write a file with no place.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Which level =======
; ==============================
; ==============================

; No section name is kept for « the whole category »: each name has its settings.
_OLK_EveryName() {
	for Name in ["names", "mutated", "none", "0"]
		_ORL_With("[rolls]`ncolor = '#000001'`n[rolls." . Name . "]`ncolor = '#000002'`n[ext.demo]`ncolor = '#000003'`n[ext.demo." . Name . "]`ncolor = '#000004'`n",
			Body.Bind(Name))
	Body(Name, Path, Logged) {
		Ask(Section*) => HotstringsResolve("rolls", Section*).Color
		AssertExact("#000001 #000002 #000001", Ask("") . " " . Ask(Name) . " " . Ask(), "the category, then « " . Name . " »")
		HotstringsResolveBumpGen()
		AssertExact("#000002 #000001", Ask(Name) . " " . Ask(""), "in the other order")
		AssertExact("#000001 #000002", _HotstringsResolveUncached("rolls").Color . " " . _HotstringsResolveUncached("rolls", Name).Color)
		Shipped(Delay) => { Delay: Delay, Color: "", ShowTooltip: "", Priority: "", Sections: Map() }
		HotstringGroupConfig["rolls"] := Shipped(3)
		HotstringGroupConfig["rolls"].Sections[Name] := Shipped(2)
		HotstringsResolveBumpGen()
		AssertExact("3 2", HotstringsResolve("rolls").Delay . " " . HotstringsResolve("rolls", Name).Delay, "and in the shipped file")
		Pack(Section*) => HotstringsResolveExt("demo", Path . ".pack", Section*).Color
		AssertExact("#000003 #000004", Pack() . " " . Pack(Name), "the same in an extension")
		_ORL_Write(Path . ".pack", "[_meta.sections." . Name . ']`ncolor = "#000005"`n')
		_ParseTomlGroupConfig_InvalidatePath(Path . ".pack")
		AssertExact("#000005", HotstringsResolveExt("other", Path . ".pack", Name).Color, "an extension the user never changed, by its file's section")
	}
}
Test("override lookups: a section of any name is not its category (override-lookups)", _OLK_EveryName)

; An extension's own settings are read from its file alone, not by a category.
_OLK_ExtensionFile() {
	Read := [], Config := { Delay: "", Color: "#000006", ShowTooltip: "", Priority: "", Sections: Map() }
	Body(Path, Logged) => HotstringsResolveExt("demo", Path . ".pack", "names").Color
	Found := _ORL_With("", Body, [ParseTomlGroupConfig, _HUI_Note(Read, "read", Config)])
	AssertExact("#000006", Found)
	AssertExact(1, Read.Length)
	AssertExact("read:|", SubStr(Read[1], 1, 6), "no category name")
}
Test("override lookups: an extension is read from its file alone (override-lookups)", _OLK_ExtensionFile)

; Before the settings are read a section waits the delay it was shipped with.
_OLK_SettingsNotRead() {
	Row := Map("section", "hotstrings.rolls", "id", "names", "path", "hotstrings.rolls.names", "default", Map("time_activation_seconds", 0.4))
	Body(Path, Logged) {
		global Features
		Features := unset
		AssertEqual(0.4, HotstringsSectionDeclaredDelay("rolls", "names"))
		AssertExact("", HotstringsSectionDeclaredDelay("rolls", "other"))
	}
	_ORL_With(0, Body, [ManifestFeatures, () => [Row]])
}
Test("override lookups: a shipped delay needs no settings (override-lookups)", _OLK_SettingsNotRead)





; ==========================
; ==========================
; ======= 2/ Records =======
; ==========================
; ==========================

_OLK_Show(Record) {
	Text := ""
	for Name in ["Delay", "PendingOffset", "StoredOffset", "LegacyDelay", "Color", "ShowTooltip", "Priority"]
		Text .= (A_Index == 1 ? "" : "|") . Record.%Name%
	return Text
}

; A copy holds what its source held, and nothing for what it never had.
_OLK_Copies() {
	Full() => { Delay: 1, PendingOffset: 2, StoredOffset: 3, LegacyDelay: 4, Color: "#123", ShowTooltip: 0, Priority: 5, Sections: Map("names", 6) }
	Bare() => { Delay: 1, Color: "#123", ShowTooltip: 0, Sections: Map() }
	for Copy in [_HotstringsCloneOverrideCategory, _HotstringsCloneOverrideSection] {
		AssertExact("1|2|3|4|#123|0|5", _OLK_Show(Copy(Full())), "copy " . A_Index)
		AssertExact("1||||#123|0|", _OLK_Show(Copy(Bare())), "copy of an older record " . A_Index)
	}
	Source := Full(), Copied := _HotstringsCloneOverrideCategory(Source)
	Copied.Sections["other"] := 7
	AssertEqual(1, Source.Sections.Count, "the source keeps its own sections")
	Never := { Delay: "", PendingOffset: "" }
	_HotstringsRecordAdoptLegacy(Never)
	AssertExact("0", String(Never.HasOwnProp("LegacyDelay")), "a record without an older delay is left as it is")
	AssertExact("", Never.Delay)
}
Test("override lookups: a copied setting keeps all of it (override-lookups)", _OLK_Copies)





; ===============================
; ===============================
; ======= 3/ Older delays =======
; ===============================
; ===============================

global _OLK_OLDER := "[_global]`ndelay = 1.5`n[rolls]`ndelay = 2.0`n"

; Settings with no hotstrings at all, or something else in their place.
_OLK_NoHotstrings() {
	global _OLK_OLDER
	for Tree in [Map(), Map("hotstrings", 5)]
		_ORL_With(_OLK_OLDER, Body.Bind(Tree))
	Body(Tree, Path, Logged) {
		global Features
		Features := Tree, Asked := []
		AssertTrue(HotstringsOverridesBoot((Seconds) => (Asked.Push(Seconds), Features := Map("hotstrings", Map("expansion_delay", Seconds)), 1)) == true, _PRS_Take(Logged))
		AssertExact("1.5", _HUI_Join(Asked))
		AssertExact("[rolls] delay_offset = 0.500", _OLD_Stored(Path))
	}
}
Test("override lookups: older delays move without any hotstring setting (override-lookups)", _OLK_NoHotstrings)

; The move writes the file the driver's own safe way.
_OLK_SafeWriting() {
	Text := "[rolls]`ndelay = 2.0`n"
	Body(Path, Logged) {
		Asked := []
		Publish(_This, Target, Content, Suffix, &Detail, StageFn, Preflight, Admission, Replaces, &Publication) {
			Asked.Push(Target), Detail := "no luck", Publication := { renamed: false, durable: false }
			return 0
		}
		_EXP_WithPorts(Map(FSWriteReplaceOwned, Publish), () => AssertTrue(HotstringsOverridesBoot() == false))
		AssertExact(Path, _HUI_Join(Asked))
		AssertExact(Text, FSReadUtf8Exact(Path))
	}
	_ORL_With(Text, Body)
}
Test("override lookups: older delays are rewritten the safe way (override-lookups)", _OLK_SafeWriting)

; A « _global » record that holds no older default is not kept for a next move.
_OLK_NothingWaits() {
	Body(Path, Logged) {
		AssertTrue(HotstringsOverridesBoot(_ORL_Never) == false)
		AssertFalse(_HotstringsOverrides.Has("_global"))
		AssertEqual(2, HotstringsResolve("rolls").Delay, "the delay applies in this session")
	}
	_ORL_With("[_global]`npriority = 1`n[rolls]`ndelay = 2.0`n", Body, [_HotstringsPersistOverrideCandidate, (*) => 0])
}
Test("override lookups: only an older default waits for the next start (override-lookups)", _OLK_NothingWaits)





; =========================
; =========================
; ======= 4/ Rights =======
; =========================
; =========================

; Without a place, no right is even looked at.
_OLK_NoPlace() {
	Body(Path, Logged) {
		global _HotstringsOverridesPath
		Asked := []
		Allowed(Where) {
			_HotstringsOverridesPath := Where
			return _HUI_With([[_ConfigWriteLeaseOwns, (*) => (Asked.Push("asked"), 1)]], () => _HotstringsAuthorizeOverrideCommit({}, Where)) . " " . _PRS_Take(Asked)
		}
		AssertExact("1 asked", Allowed(Path), "control: a file with a place")
		AssertExact("0 ", Allowed(""))
		AssertExact("0 ", Allowed(3))
	}
	_ORL_With("", Body)
}
Test("override lookups: a file without a place cannot be written (override-lookups)", _OLK_NoPlace)

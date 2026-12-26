; tests/unit/hotstrings/engine/catalogue/settings/test_older_delays.ahk

; ==============================================================================
; MODULE: Delays of an Earlier Version
; DESCRIPTION:
; Earlier versions stored whole delays and a default in the override file. The
; first start turns them into distances from the base delay. When a step fails
; the user keeps the same delays and the next start tries again.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Moved delays =======
; ===============================
; ===============================

; Adopting one record: delay, distance waiting, older delay.
_OLD_Record() {
	Of(Delay, Pending, Older) => { Delay: Delay, PendingOffset: Pending, LegacyDelay: Older }
	for Row in [[Of("", "", 2), "2||", 1], [Of(0, "", 2), "0||", 1], [Of("", 0.5, 2), "|0.5|", 1], [Of("", "", 0), "0||", 1], [Of("", 1, ""), "|1|", 0], [Of(3, "", ""), "3||", 0]] {
		AssertEqual(Row[3], _HotstringsRecordIsLegacy(Row[1]))
		_HotstringsRecordAdoptLegacy(Row[1])
		AssertExact(Row[2], Row[1].Delay . "|" . Row[1].PendingOffset . "|" . Row[1].LegacyDelay, "record " . A_Index)
	}
	AssertEqual(0, _HotstringsRecordIsLegacy({ Delay: 1 }))
}
Test("older delays: a delay already kept the new way wins (older-delays)", _OLD_Record)

; The delays in effect: the category, its section, another category; then the
; delay settings of the file, one after the other.
_OLD_Delays() => Format("{:g} {:g} {:g}", HotstringsResolve("rolls").Delay, HotstringsResolve("rolls", "names").Delay, HotstringsResolve("magickey").Delay)

_OLD_Stored(Path) {
	Text := ""
	for Line in StrSplit(FileRead(Path, "UTF-8"), "`n")
		if (Line != "" && SubStr(Line, 1, 1) != "#")
			Text .= (Text == "" ? "" : " ") . Line
	return Text
}

global _OLD_FILE := "[_global]`ndelay = 1.5`n[rolls]`ndelay = 2.0`npriority = 4`n[rolls.names]`ndelay = 0.5`n[magickey]`ndelay_offset = 0.25`n"

_OLD_Moves() {
	global _OLD_FILE
	Asked := []
	Store(Tree, Key, Seconds, *) {
		Asked.Push((Tree == Features) . " " . Key . " " . Seconds)
		Tree["hotstrings"]["expansion_delay"] := Seconds
		return true
	}
	Body(Path, Logged) {
		global _HotstringsOverrides
		AssertTrue(HotstringsOverridesBoot() == true)
		AssertExact("1 hotstrings.expansion_delay 1.5", _HUI_Join(Asked, ", "), "the older default becomes the base")
		AssertExact("2 0.5 1.75", _OLD_Delays())
		AssertExact("[magickey] delay_offset = 0.250 [rolls] delay_offset = 0.500 priority = 4 [rolls.names] delay_offset = -1.000", _OLD_Stored(Path))
		AssertFalse(_HotstringsOverrides.Has("_global"))
		AssertExact("DEBUG HotstringsConfig: Override file written: 'FILE'. | INFO HotstringsConfig: Delay overrides migrated to offsets of the base expansion delay.",
			_PRS_Take(Logged))
		Probe := _ConfigWriteLeaseTryAcquire(Path, "probe")
		AssertTrue(Probe is Object, "the file is free again")
		_ConfigWriteLeaseRelease(Probe)
	}
	_ORL_With(_OLD_FILE, Body, [WriteFeatureV2, Store])
	for Text, Expected in Map("[rolls]`ndelay = 2.0`n", "[rolls] delay_offset = 1.250", "[rolls.names]`ndelay = 2.0`n", "[rolls.names] delay_offset = 1.250",
		"[rolls]`ndelay = 2.0`ndelay_offset = 0.5`n", "[rolls] delay_offset = 0.500", "[rolls]`ndelay = 0`n", "[rolls] delay_unlimited = true")
		_ORL_With(Text, Alone.Bind(Expected))
	Alone(Expected, Path, Logged) {
		AssertTrue(HotstringsOverridesBoot(_ORL_Never) == true, "no older default, so no new base")
		AssertExact(Expected, _OLD_Stored(Path))
	}
}
Test("older delays: the first start keeps every delay and rewrites the file (older-delays)", _OLD_Moves)





; ===============================
; ===============================
; ======= 2/ Failed steps =======
; ===============================
; ===============================

_OLD_CHANGED() => "ERROR HotstringsConfig: Cannot migrate legacy delays because the admitted source changed or is unavailable. Reload is required."
_OLD_UNSTORED() => "ERROR HotstringsConfig: The default expansion delay of the override file could not be moved to config.toml (hotstrings.expansion_delay); it applies for this session and the move is retried at the next start."
_OLD_UNWRITTEN() => "ERROR HotstringsConfig: The delay overrides could not be rewritten as offsets of the base expansion delay; they apply for this session and the rewrite is retried at the next start."

_OLD_ChangedFile() {
	global _OLD_FILE
	Body(Path, Logged) {
		global _HotstringsOverrides
		_ORL_Write(Path, "[rolls]`n")
		AssertTrue(HotstringsOverridesBoot(_ORL_Never) == false)
		AssertExact(_OLD_CHANGED(), _PRS_Take(Logged))
		_ORL_Write(Path, _OLD_FILE)
		_HotstringsOverrides := _HotstringsOverrides.Clone()
		AssertTrue(HotstringsOverridesBoot(_ORL_Never) == false, "delays that come from no known file")
		AssertExact(_OLD_CHANGED(), _PRS_Take(Logged))
	}
	_ORL_With(_OLD_FILE, Body)
}
Test("older delays: a file changed since it was read is left alone (older-delays)", _OLD_ChangedFile)

_OLD_BaseNotStored() {
	global _OLD_FILE
	for Answer in [0, "1", 2, ""]
		_ORL_With(_OLD_FILE, Body.Bind(Answer))
	Body(Answer, Path, Logged) {
		global Features, _HotstringsOverrides
		AssertTrue(HotstringsOverridesBoot((*) => Answer) == false)
		AssertExact(_OLD_UNSTORED(), _PRS_Take(Logged))
		AssertExact("1.5 2 0.5 1.75", Format("{:g} ", HotstringsBaseDelay()) . _OLD_Delays(), "this session runs on the older default")
		AssertEqual(1.5, _HotstringsOverrides["_global"].LegacyDelay, "which still waits for its move")
		AssertTrue(FileRead(Path, "UTF-8") == _OLD_FILE)
		AssertTrue(IsObject(_HotstringsOverrideSourceFor(_HotstringsOverrides, Path)))
		AssertEqual(0, A_IsCritical)
		AssertTrue(HotstringsSetOverride("rolls", "", "priority", 5), "a later change is still saved")
		AssertContains(_OLD_Stored(Path), "[_global] delay = 1.500")
	}
	; Without any base stored before, the session has the older one too.
	_ORL_With(_OLD_FILE, NoBase)
	NoBase(Path, Logged) {
		global Features
		Features := Map("hotstrings", Map())
		AssertTrue(HotstringsOverridesBoot((*) => 0) == false)
		AssertEqual(1.5, Features["hotstrings"]["expansion_delay"])
	}
}
Test("older delays: a default that could not be stored is kept for the session (older-delays)", _OLD_BaseNotStored)

; Something else changed the settings while the default was being stored.
_OLD_Meddled() {
	global _OLD_FILE
	Tree() => Map("hotstrings", Map("expansion_delay", 0.75))
	for Name in ["nothing", "other settings", "another group", "no group", "no base", "another base", "a base of another kind", "another settings file",
		"another override file", "other overrides"]
		_ORL_With(_OLD_FILE, Body.Bind(Name))
	Body(Name, Path, Logged) {
		global ConfigurationFile, _HotstringsOverrides, Features
		Saved := ConfigurationFile
		try AssertTrue(HotstringsOverridesBoot((*) => (Apply(Name, Path), 0)) == false)
		finally ConfigurationFile := Saved
		AssertExact(Name == "nothing" ? "" : "2", _HotstringsOverrides["rolls"].LegacyDelay == "" ? "" : Format("{:g}", _HotstringsOverrides["rolls"].LegacyDelay), Name)
		Base := Features.Has("hotstrings") ? Features["hotstrings"].Get("expansion_delay", "none") : "none"
		AssertEqual(Name == "nothing", Base == 1.5 && !(Base is String), Name)
	}
	Apply(Name, Path) {
		global Features, ConfigurationFile, _HotstringsOverridesPath, _HotstringsOverrides
		switch Name {
			case "other settings": Features := Tree()
			case "another group": Features["hotstrings"] := Tree()["hotstrings"]
			case "no group": Features.Delete("hotstrings")
			case "no base": Features["hotstrings"].Delete("expansion_delay")
			case "another base": Features["hotstrings"]["expansion_delay"] := 0.5
			case "a base of another kind": Features["hotstrings"]["expansion_delay"] := "0.75"
			case "another settings file": ConfigurationFile := Path . ".other"
			case "another override file": _HotstringsOverridesPath := Path . ".other"
			case "other overrides": _HotstringsOverrides := _ParseOverrides(Path)
		}
	}
}
Test("older delays: settings changed meanwhile are never replaced (older-delays)", _OLD_Meddled)

_OLD_FileNotWritten() {
	global _OLD_FILE
	Refused(Args*) => 0
	Stored(Seconds) => Features["hotstrings"]["expansion_delay"] := Seconds
	for Text in [_OLD_FILE, "[rolls]`ndelay = 2.0`n[rolls.names]`ndelay = 0.5`n[magickey]`ndelay_offset = 1.0`n"]
		_ORL_With(Text, Body.Bind(Text), [_HotstringsPersistOverrideCandidate, Refused])
	Body(Text, Path, Logged) {
		global _HotstringsOverrides
		AssertTrue(HotstringsOverridesBoot((Seconds) => (Stored(Seconds), 1)) == false)
		AssertExact(_OLD_UNWRITTEN(), _PRS_Take(Logged))
		AssertExact("2 0.5 1.75", _OLD_Delays(), "the same delays in this session")
		AssertEqual(Text == _OLD_FILE, _HotstringsOverrides.Has("_global"), "an older default still waits")
		AssertTrue(FileRead(Path, "UTF-8") == Text)
		AssertTrue(IsObject(_HotstringsOverrideSourceFor(_HotstringsOverrides, Path)))
		AssertEqual(0, A_IsCritical)
	}
	; The file is being saved elsewhere.
	_ORL_With("[rolls]`ndelay = 2.0`n", Busy)
	Busy(Path, Logged) {
		Other := _ConfigWriteLeaseTryAcquire(Path, "probe")
		AssertTrue(HotstringsOverridesBoot() == false)
		_ConfigWriteLeaseRelease(Other)
		AssertExact("ERROR HotstringsConfig: Cannot migrate delay overrides for 'FILE': another configuration transaction already owns the path. The change is NOT persisted. | "
			. _OLD_UNWRITTEN(), _PRS_Take(Logged))
		AssertEqual(2, HotstringsResolve("rolls").Delay)
	}
	; Other overrides came in meanwhile: they stay.
	Swap(*) {
		global _HotstringsOverrides
		_HotstringsOverrides := _ParseOverrides(_HotstringsOverridesPath)
		return 0
	}
	_ORL_With("[rolls]`ndelay = 2.0`n", Kept, [_HotstringsPersistOverrideCandidate, Swap])
	Kept(Path, Logged) {
		AssertTrue(HotstringsOverridesBoot() == false)
		AssertEqual(2, _HotstringsOverrides["rolls"].LegacyDelay)
	}
}
Test("older delays: a file that could not be rewritten keeps its delays for the session (older-delays)", _OLD_FileNotWritten)

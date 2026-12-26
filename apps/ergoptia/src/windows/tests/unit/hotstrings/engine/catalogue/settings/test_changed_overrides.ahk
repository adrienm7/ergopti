; tests/unit/hotstrings/engine/catalogue/settings/test_changed_overrides.ahk

; ==============================================================================
; MODULE: Changing and Clearing One Hotstring Setting
; DESCRIPTION:
; Each setting the user changes is written alone, and clearing it gives the
; default back. A wrong field, value or name is refused with its reason, and so
; is a change to a file that moved since it was read.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Valid values =======
; ===============================
; ===============================

_OCH_Values() {
	for Row in [[0, 1], [100, 1], [50, 1], [-1, 0], [101, 0], [5.0, 0], ["5", 0], ["", 0]] {
		AssertEqual(Row[2], HotstringsTryPriority(Row[1], &Priority), "priority " . A_Index)
		AssertExact(Row[2] ? Row[1] : "", Priority)
	}
	for Row in [[0, 1], [1, 1], [2, 0], [-1, 0], ["true", 0], ["1", 0], [1.0, 0], ["", 0]] {
		AssertEqual(Row[2], HotstringsTryBooleanOverride(Row[1], &Shown), "tooltip " . A_Index)
		AssertExact(Row[2] ? Row[1] : "", Shown)
	}
	for Text, Valid in Map("#123", 1, "123", 1, "#aBcF", 1, "#1234567", 0, "#12345678", 1, "#123456", 1, "#12345", 0, "#12", 0, "#123456789", 0, "#12345g", 0, "##123", 0,
		"#123 ", 0, "", 0, "x#123456", 0, "123456", 1, "1234", 1, "ABCDEF01", 1)
		AssertEqual(Valid, HotstringsIsHexColor(Text) ? 1 : 0, "colour « " . Text . " »")
	AssertEqual(0, HotstringsIsHexColor(123))
}
Test("override changes: a rank, a tooltip and a colour have their own valid values (override-changes)", _OCH_Values)

; What a refused change says; nothing is written or stored.
_OCH_Refusals() {
	Body(Path, Logged) {
		Refused(Why, Result) {
			AssertTrue(Result == false, Why)
			AssertExact("ERROR HotstringsConfig: " . Why, _PRS_Take(Logged))
			AssertFalse(FileExist(Path))
		}
		for Field in ["", "Delay ", "tooltip"]
			Refused("SetOverride: field must be 'delay', 'color', 'show_tooltip', or 'priority', got '" . Field . "'.", HotstringsSetOverride("rolls", "", Field, 1))
		for Value in [-1, "1", 4294968]
			Refused("SetOverride: delay must fit the elapsed-tick domain, got '" . Value . "'.", HotstringsSetOverride("rolls", "", "delay", Value))
		Refused("SetOverride: delay is refused by its shared declaration, got '3601'.", HotstringsSetOverride("rolls", "", "delay", 3601))
		for Value in [101, "5", ""]
			Refused("SetOverride: priority must be an integer from 0 through 100, got '" . Value . "'.", HotstringsSetOverride("rolls", "", "priority", Value))
		for Value in ["true", 2, ""]
			Refused("SetOverride: show_tooltip must be a Boolean, got '" . Value . "'.", HotstringsSetOverride("rolls", "", "show_tooltip", Value))
		for Value in ["red", ""]
			Refused("SetOverride: color must have 3, 4, 6 or 8 hexadecimal digits.", HotstringsSetOverride("rolls", "", "color", Value))
		for Names in [["a b", ""], ["__global__", ""], ["ext", ""], ["rolls", "a b"], ["rolls", 3], [3, ""]] {
			Refused("SetOverride: category or section identifier is invalid.", HotstringsSetOverride(Names[1], Names[2], "delay", 1))
			Refused("ClearOverride: category or section identifier is invalid.", HotstringsClearOverride(Names[1], Names[2]))
		}
		for Field in ["other", 0, 3]
			Refused("ClearOverride: field must be empty, 'delay', 'color', 'show_tooltip', or 'priority'.", HotstringsClearOverride("rolls", "", Field))
	}
	_ORL_With(0, Body)
}
Test("override changes: a wrong field, value or name is refused with its reason (override-changes)", _OCH_Refusals)





; ================================
; ================================
; ======= 2/ Saved changes =======
; ================================
; ================================

; The settings of the file, then what was logged about the change itself.
_OCH_Saved(Path, Logged) {
	Said := _PRS_Take(Logged), Start := "DEBUG HotstringsConfig: Override file written: 'FILE'."
	AssertExact(Start, SubStr(Said, 1, StrLen(Start)))
	return _OLD_Stored(Path) . " > " . SubStr(Said, StrLen(Start) + 4)
}

_OCH_Changes() {
	Body(Path, Logged) {
		Change(Expected, Args*) {
			AssertTrue(HotstringsSetOverride(Args*) == true)
			AssertExact(Expected, _OCH_Saved(Path, Logged))
			AssertEqual(1, _ConfigWriteLeaseRelease(_ConfigWriteLeaseTryAcquire(Path, "probe")), "the file is free again")
		}
		Clear(Expected, Args*) {
			AssertTrue(HotstringsClearOverride(Args*) == true)
			AssertExact(Expected, _OCH_Saved(Path, Logged))
		}
		Told := "DEBUG HotstringsConfig: Override "
		Change("[rolls] delay_offset = 1.250 > " . Told . "set: rolls.delay = 2.", "Rolls", "", "delay", 2)
		Change("[rolls] delay_offset = 1.250 [rolls.names] priority = 7 > " . Told . "set: rolls.names.priority = 7.", "Rolls", "Names", "priority", 7)
		Change("[rolls] delay_offset = 1.250 show_tooltip = false [rolls.names] priority = 7 > " . Told . "set: rolls.show_tooltip = 0.", "rolls", "", "show_tooltip", 0)
		Change("[rolls] delay_offset = 1.250 show_tooltip = false [rolls.names] color = " . Chr(34) . "#123" . Chr(34) . " priority = 7 > "
			. Told . "set: rolls.names.color = #123.", "rolls", "names", "color", "#123")
		AssertExact("2 " . GLOBAL_DEFAULT_COLOR . " 0 10 1", _ORL_Show(HotstringsResolve("rolls")), "known at once")
		AssertExact("2 #123 0 7 1", _ORL_Show(HotstringsResolve("rolls", "names")))
		Clear("[rolls] delay_offset = 1.250 show_tooltip = false [rolls.names] priority = 7 > " . Told . "cleared: rolls.names.color.", "ROLLS", "NAMES", "color")
		Clear("[rolls] delay_offset = 1.250 [rolls.names] priority = 7 > " . Told . "cleared: rolls.show_tooltip.", "rolls", "", "show_tooltip")
		Clear("[rolls] delay_offset = 1.250 > " . Told . "cleared: rolls.names.priority.", "rolls", "names", "priority")
		Change("[rolls] delay_unlimited = true > " . Told . "set: rolls.delay = 0.", "rolls", "", "delay", 0)
		Clear(" > " . Told . "cleared: rolls.delay.", "rolls", "", "delay")
		Change("[rolls] delay_offset = 0.250 > " . Told . "set: rolls.delay = 1.", "rolls", "", "delay", 1)
		Change(" > " . Told . "set: rolls.delay = .", "rolls", "", "delay", "")
		for Row in [["delay", 1], ["color", "#123"], ["show_tooltip", 1], ["priority", 3]]
			AssertTrue(HotstringsSetOverride("rolls", "names", Row*))
		_PRS_Take(Logged)
		Clear(" > " . Told . "cleared: rolls.names.", "rolls", "names")
		for Names in [["magickey", ""], ["rolls", "other"], ["magickey", "names"]] {
			AssertTrue(HotstringsClearOverride(Names*) == true, "nothing to clear")
			AssertEqual(0, Logged.Length, "so nothing is written")
		}
	}
	_ORL_With(0, Body)
}
Test("override changes: one setting is written, the others stay (override-changes)", _OCH_Changes)

; Clearing one setting leaves the three others.
_OCH_ClearsOne() {
	Body(Path, Logged) {
		for Section in ["", "names"]
			for Row in [["delay", "cx,t0,r3"], ["color", "d1.75,s1,t0,r3"], ["show_tooltip", "d1.75,s1,cx,r3"], ["priority", "d1.75,s1,cx,t0"]] {
				_ORL_Write(Path, "[rolls" . (Section == "" ? "" : ".names") . "]`ndelay_offset = 1`ncolor = 'x'`nshow_tooltip = false`npriority = 3`n")
				_ORL_Read(Path)
				AssertTrue(HotstringsClearOverride("rolls", Section, Row[1]) == true)
				Left := _HotstringsOverrides["rolls"]
				AssertExact("(" . Row[2] . ")", _ORF_Fields(Section == "" ? Left : Left.Sections["names"]), Row[1] . " of « " . Section . " »")
			}
	}
	_ORL_With("", Body)
}
Test("override changes: clearing one setting keeps the others (override-changes)", _OCH_ClearsOne)

; Asked while the keys are held back, a change still reads the file with the keys
; going through, then gives the caller its hold back.
_OCH_KeysGoThrough() {
	Body(Path, Logged) {
		for Action in [() => HotstringsSetOverride("rolls", "", "priority", 4), () => HotstringsClearOverride("rolls", "", "priority")] {
			Seen := []
			_HUI_With([[_FSSourceIsUnchanged, (*) => (Seen.Push(A_IsCritical), 0)]], Held.Bind(Action, Seen))
			AssertExact("0", _HUI_Join(Seen), "change " . A_Index)
		}
	}
	Held(Action, Seen) {
		Critical(40)
		Done := Action.Call(), After := A_IsCritical
		Critical("Off")
		AssertExact("0 40", Done . " " . After)
	}
	_ORL_With("[rolls]`npriority = 3`n", Body)
}
Test("override changes: keys go through while the file is read (override-changes)", _OCH_KeysGoThrough)

; An older or a waiting delay never comes back after a change.
_OCH_OlderDelay() {
	Body(Path, Logged) {
		global _HotstringsOverrides
		for Section in ["", "names"]
			for Action in [(S) => HotstringsSetOverride("rolls", S, "delay", 2), (S) => HotstringsClearOverride("rolls", S, "delay"), (S) => HotstringsClearOverride("rolls", S)] {
				_ORL_Write(Path, "[rolls]`ndelay = 5`ndelay_offset = 1`n[rolls.names]`ndelay = 5`ndelay_offset = 1`n")
				_HotstringsOverrides := _ParseOverrides(Path)
				AssertTrue(Action.Call(Section))
				Changed := Section == "" ? _HotstringsOverrides["rolls"] : _HotstringsOverrides["rolls"].Sections["names"]
				AssertExact(A_Index == 1 ? "2||1.25|" : "|||", _OBD_Show(Changed) . "|" . Changed.LegacyDelay)
				Other := Section == "" ? _HotstringsOverrides["rolls"].Sections["names"] : _HotstringsOverrides["rolls"]
				AssertExact("1.75||1|5", _OBD_Show(Other) . "|" . Other.LegacyDelay, "the other one is as it was")
			}
	}
	_ORL_With("", Body)
}
Test("override changes: an older delay does not come back (override-changes)", _OCH_OlderDelay)





; ==============================
; ==============================
; ======= 3/ Moved files =======
; ==============================
; ==============================

_OCH_Moved() {
	Text := "[rolls]`npriority = 3`n"
	Actions := Map("set", () => HotstringsSetOverride("rolls", "", "priority", 4), "clear", () => HotstringsClearOverride("rolls", "", "priority"))
	Body(Name, Action, Path, Logged) {
		global _HotstringsOverridesPath, _HotstringsOverrides
		Refused(Why) {
			AssertTrue(Action.Call() == false)
			AssertExact("ERROR HotstringsConfig: " . Why, _PRS_Take(Logged))
			AssertEqual(3, _HotstringsOverrides["rolls"].Priority)
		}
		Other := _ConfigWriteLeaseTryAcquire(Path, "probe")
		Refused("Cannot " . Name . " override for 'FILE': another configuration transaction already owns the path. The change is NOT persisted.")
		_ConfigWriteLeaseRelease(Other)
		_HotstringsOverridesPath := ""
		Refused("Cannot " . Name . " override: HotstringsConfigInit has not provided an override path. The change is NOT persisted.")
		_HotstringsOverridesPath := Path
		_ORL_Write(Path, Text . "# more`n")
		Refused("Cannot " . Name . " an override because the admitted source changed or is unavailable. Reload is required.")
		_ORL_Write(Path, Text)
		_HUI_With([[_HotstringsAuthorizeOverrideCommit, (*) => 0]],
			() => Refused("Cannot " . Name . " override: the admitted owner no longer owns the exact override path. The change is NOT persisted."))
		_HUI_With([[_HotstringsPersistOverrideCandidate, (*) => 0]], () => AssertTrue(Action.Call() == false, "a save that failed"))
		Held := []
		_HUI_With([[_ConfigWriteLeaseRelease, (Owner) => (Held.Push(Owner), 0)]], () => Action.Call())
		AssertEqual(1, Held.Length)
		_ConfigWriteLeaseRelease(Held[1])
		AssertContains(_PRS_Take(Logged), "ERROR HotstringsConfig: Failed to release the hotstrings override write lease; later changes may be refused.")
		AssertTrue(FSReadUtf8Exact(Path) != Text)
	}
	for Name, Action in Actions
		_ORL_With(Text, Body.Bind(Name, Action))
}
Test("override changes: a file saved elsewhere, moved or changed is left alone (override-changes)", _OCH_Moved)

_OCH_Owner() {
	Body(Path, Logged) {
		global _HotstringsOverridesPath
		Mine := _ConfigWriteLeaseTryAcquire(Path, "probe")
		for Where in ["", 3, Path . ".other"]
			AssertEqual(0, _HotstringsAuthorizeOverrideCommit(Mine, Where))
		AssertEqual(1, _HotstringsAuthorizeOverrideCommit(Mine, Path))
		AssertEqual(0, _HotstringsAuthorizeOverrideCommit(0, Path))
		_HotstringsOverridesPath := Path . ".other"
		AssertEqual(0, _HotstringsAuthorizeOverrideCommit(Mine, Path), "the settings folder moved")
		_HotstringsOverridesPath := Path
		AssertTrue(_HotstringsOverrideLeaseRelease(Mine) == true)
		AssertTrue(_HotstringsOverrideLeaseRelease(Mine) == false)
		AssertExact(Path, HotstringsConfigPath())
		Asked := []
		_HUI_With([[_ConfigWriteLeaseTryAcquire, _HUI_Note(Asked, "hold", 0)]], () => AssertTrue(_HotstringsOverrideLeaseAcquire("x") == false))
		AssertExact("hold:" . Path . "|hotstrings-overrides", _HUI_Join(Asked), "the holder is named")
		_HotstringsOverridesPath := ""
		AssertTrue(_HotstringsOverrideLeaseAcquire("x") == false)
	}
	_ORL_With("", Body)
}
Test("override changes: only the one who holds the file may write it (override-changes)", _OCH_Owner)

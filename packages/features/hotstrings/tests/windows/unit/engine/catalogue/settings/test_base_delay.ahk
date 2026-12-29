; tests/unit/hotstrings/engine/catalogue/settings/test_base_delay.ahk

; ==============================================================================
; MODULE: The Base Delay and the Delays Kept Beside It
; DESCRIPTION:
; Every delay the user chose is kept as a distance from the base delay, so all
; of them move with it. « No limit » stays without a limit, and a wrong value
; is refused with its reason.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ The base =======
; ===========================
; ===========================

_OBD_Base() {
	Body(Path, Logged) {
		global Features
		for Tree in [0, "x", Map(), Map("hotstrings", 5), Map("hotstrings", Map())] {
			Features := Tree
			AssertEqual(GLOBAL_DEFAULT_DELAY, HotstringsBaseDelay(), "no choice " . A_Index)
		}
		for Value in [2, 0, 0.001, 3600] {
			Features := Map("hotstrings", Map("expansion_delay", Value))
			AssertEqual(Value, HotstringsBaseDelay())
		}
		AssertEqual(0, Logged.Length)
		for Row in [[-0.0625, "-0.0625", "below_minimum"], [3600.0625, "3600.0625", "above_maximum"], ["a while", "a while", "wrong_type"], [Buffer(1), "Buffer", "wrong_type"]] {
			Features := Map("hotstrings", Map("expansion_delay", Row[1]))
			loop 2
				AssertEqual(GLOBAL_DEFAULT_DELAY, HotstringsBaseDelay(), Row[2])
			AssertExact("WARN HotstringsConfig: [hotstrings] expansion_delay = '" . Row[2] . "' is refused (" . Row[3] . ", 0 to 3600 s): the default "
				. GLOBAL_DEFAULT_DELAY . " s applies.", _PRS_Take(Logged), "said once")
		}
	}
	_ORL_With(0, Body)
}
Test("base delay: a wrong stored value is said once and the default applies (base-delay)", _OBD_Base)

_OBD_Offsets() {
	for Row in [[0.75, 0.25, "1.000"], [0.75, -0.75, "0.001"], [0.75, -5, "0.001"], [1, 0.0004, "1.000"], [1, 0.0006, "1.001"], [0, 0.002, "0.002"],
		[4294967, 1, "4294967.295"], [4294966, 1, "4294967.000"]]
		AssertExact(Row[3], Format("{:.3f}", HotstringsDelayFromOffset(Row[1], Row[2])), Row[1] . " and " . Row[2])
}
Test("base delay: a distance never makes a delay unlimited, nor too long to wait (base-delay)", _OBD_Offsets)





; =================================
; =================================
; ======= 2/ Kept distances =======
; =================================
; =================================

; Delay, distance read from the file, distance kept; « - » for a field it lacks.
_OBD_Row(Delay, Rest*) {
	Record := { Delay: Delay }
	if Rest.Length
		Record.PendingOffset := Rest[1], Record.StoredOffset := Rest[2]
	return Record
}

_OBD_Show(Record) {
	Text := ""
	for Name in ["Delay", "PendingOffset", "StoredOffset"] {
		Value := Record.HasOwnProp(Name) ? Record.%Name% : "-"
		Text .= (A_Index == 1 ? "" : "|") . (Value is Number ? Format("{:g}", Value) : Value)
	}
	return Text
}

_OBD_Records() {
	for Row in [[[0, 1, 2], "0||"], [[0], "0|-|-"], [["", 0.25, ""], "1||0.25"], [["", 0.25, 3], "1||0.25"], [["", 0, ""], "0.75||0"], [[5, "", 0.5], "1.25||0.5"],
		[[5, "", ""], "5||"], [["", "", ""], "||"], [[3], "3|-|-"]] {
		Record := _OBD_Row(Row[1]*)
		_HotstringsRecordApplyBase(Record, 0.75)
		AssertExact(Row[2], _OBD_Show(Record), "read " . A_Index)
	}
	for Row in [[["", "", 1], "||1"], [[0, "", 1], "0||1"], [[1, "", 0.25], "2.25||0.25"], [[1, "", ""], "2.25||0.25"], [[1], "2.25|-|0.25"], [[0.5, "", -9], "0.001||-9"]] {
		Record := _OBD_Row(Row[1]*)
		_HotstringsRecordRebase(Record, 0.75, 2)
		AssertExact(Row[2], _OBD_Show(Record), "moved " . A_Index)
	}
}
Test("base delay: each delay keeps its distance from the base (base-delay)", _OBD_Records)

_OBD_WholeFile() {
	global Features
	Text := "[rolls]`ndelay_offset = 0.25`n[rolls.names]`ndelay_offset = -0.25`n[magickey]`ndelay_unlimited = true`n"
	All() => Format("{:g} {:g} {:g}", HotstringsResolve("rolls").Delay, HotstringsResolve("rolls", "names").Delay, HotstringsResolve("magickey").Delay)
	Body(Path, Logged) {
		global Features, _HotstringsOverrides
		AssertExact("1 0.5 0", All())
		Kept := Critical("Off")
		HotstringsOverridesRebase(0.75, 2)
		AssertExact("2.25 1.75 0", All(), "every delay moves, known at once")
		Features["hotstrings"]["expansion_delay"] := 3
		_HotstringsOverrides := _ParseOverrides(Path)
		AssertTrue(HotstringsOverridesBoot(_ORL_Never) == true)
		AssertExact("3.25 2.75 0", All(), "a start reads them from the file")
		Other := _ParseOverrides(Path)
		HotstringsOverridesApplyBase(Other)
		AssertEqual(3.25, Other["rolls"].Delay)
		AssertEqual(2.75, Other["rolls"].Sections["names"].Delay)
		AssertTrue(FileRead(Path, "UTF-8") == Text, "the file does not change")
		Critical(Kept)
	}
	_ORL_With(Text, Body)
}
_ORL_Never(*) => AssertTrue(false, "nothing to move")
Test("base delay: a file's delays follow the base at every start (base-delay)", _OBD_WholeFile)





; =============================
; =============================
; ======= 3/ A new base =======
; =============================
; =============================

_OBD_Set() {
	Asked := [], Answer := { stored: true, critical: "" }
	Store(Tree, Key, Seconds, *) {
		Asked.Push((Tree == Features) . " " . Key . " " . Seconds)
		if Answer.stored
			Tree["hotstrings"]["expansion_delay"] := Seconds
		return Answer.stored
	}
	Body(Path, Logged) {
		Delay() => Format("{:g}", HotstringsResolve("rolls").Delay)
		for Row in [[-1, "-1"], [3601, "3601"], ["2", "2"], ["", ""], [Map(), "Map"]] {
			AssertTrue(HotstringsSetBaseDelay(Row[1]) == false)
			AssertExact("ERROR HotstringsConfig: SetBaseDelay: the base delay is refused by its shared declaration, got '" . Row[2] . "'.", _PRS_Take(Logged))
		}
		AssertEqual(0, Asked.Length)
		Answer.stored := false
		AssertTrue(HotstringsSetBaseDelay(2) == false)
		AssertExact("1 0", Delay() . " " . Logged.Length, "a base that was not stored moves nothing")
		Answer.stored := true
		AssertTrue(HotstringsSetBaseDelay(2) == true)
		AssertExact("2.25", Delay())
		AssertExact("INFO HotstringsConfig: Base expansion delay set to 2 s.", _PRS_Take(Logged))
		AssertEqual(0, A_IsCritical)
		AssertTrue(HotstringsSetBaseDelay(0) == true, "no limit is a choice")
		AssertExact("0.25", Delay())
		AssertExact("1 hotstrings.expansion_delay 2, 1 hotstrings.expansion_delay 2, 1 hotstrings.expansion_delay 0", _HUI_Join(Asked, ", "))
	}
	_ORL_With("[rolls]`ndelay_offset = 0.25`n", Body, [WriteFeatureV2, Store])
	Moved(Previous, Next) => Answer.critical := Previous . " " . Next . " " . (A_IsCritical > 0)
	_ORL_With("", (*) => HotstringsSetBaseDelay(2), [WriteFeatureV2, Store], [HotstringsOverridesRebase, Moved])
	AssertExact("0.75 2 1", Answer.critical, "no key is read while the delays move")
}
Test("base delay: a new base is stored, then every delay follows (base-delay)", _OBD_Set)

; An older default still waiting in the override file is moved first.
_OBD_Pending() {
	Order := [], Answer := { boot: false }
	Boot(*) => (Order.Push("move"), Answer.boot)
	Store(*) => (Order.Push("store"), true)
	Run(Text) {
		Order.Length := 0
		Result := _ORL_With(Text, (*) => HotstringsSetBaseDelay(2), [HotstringsOverridesBoot, Boot], [WriteFeatureV2, Store])
		return Result . " " . _HUI_Join(Order, " ")
	}
	AssertExact("0 move", Run("[_global]`ndelay = 1`n"))
	Answer.boot := true
	AssertExact("1 move store", Run("[_global]`ndelay = 1`n"))
	AssertExact("1 store", Run("[_global]`npriority = 1`n"))
	AssertExact("1 store", Run("[rolls]`ndelay = 1`n"))
}
Test("base delay: an older default is moved before a new one is stored (base-delay)", _OBD_Pending)

; A delay chosen in the menu keeps its distance from the base it was chosen over.
_OBD_Chosen() {
	Body(Path, Logged) {
		global Features
		AssertTrue(HotstringsSetOverride("rolls", "", "delay", 1))
		Features := Map("hotstrings", Map("expansion_delay", 0.5))
		HotstringsOverridesApplyBase()
		HotstringsResolveBumpGen()
		AssertExact("0.75", Format("{:g}", HotstringsResolve("rolls").Delay), "1 s chosen over a base of 0.75 s")
	}
	_ORL_With("", Body)
}
Test("base delay: a chosen delay moves with the base (base-delay)", _OBD_Chosen)

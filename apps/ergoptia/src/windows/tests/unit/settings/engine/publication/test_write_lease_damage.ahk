; tests/unit/settings/engine/publication/test_write_lease_damage.ahk

; ==============================================================================
; MODULE: Configuration Write Lease Damage
; DESCRIPTION:
; A lease or a reload barrier whose object, receipt or public table was altered
; writes nothing, frees nothing and becomes valid again once it is repaired.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ One altered =======
; ==============================
; ==============================

; Sets one field of Subject while Body runs, then puts the original back.
_WLD_With(Subject, Field, Value, Body) {
	Original := Subject.%Field%
	Subject.%Field% := Value
	try Body.Call()
	finally Subject.%Field% := Original
}

; Runs Body(Token) on an ordinary lease, which must leave it releasable.
_WLD_Ordinary(Body, Kind := "Targeted") {
	Token := _ConfigWriteLeaseTryAcquire(_WLA_Path("damaged"), Kind)
	AssertTrue(Token is Object)
	try Body.Call(Token)
	finally AssertTrue(_ConfigWriteLeaseRelease(Token), "the repaired lease is released once")
}

; Runs Body(Bundle) on a barrier over Names, which must leave it releasable.
_WLD_Barrier(Names, Body) {
	Paths := []
	for Name in Names
		Paths.Push(_WLA_Path(Name))
	Bundle := _ConfigWriteTerminalTryAcquire(Paths)
	AssertTrue(Bundle is Object)
	try Body.Call(Bundle)
	finally AssertTrue(_ConfigWriteTerminalRelease(Bundle), "the repaired barrier is released once")
}

_WLD_TokenFields(Token) {
	for Row in [["id", String(Token.id)], ["id", Token.id + 1], ["id", {}],
			["key", StrUpper(Token.key)], ["key", {}], ["key", "Z:\zz.toml"], ["key", "a"],
			["kind", StrUpper(Token.kind)], ["kind", {}], ["kind", "zz"], ["kind", "A"]] {
		Text := Row[1] . " #" . A_Index
		_WLD_With(Token, Row[1], Row[2], () => (
			AssertEqual(0, _ConfigWriteLeaseOwns(Token), Text),
			AssertEqual(0, _ConfigWriteLeaseRelease(Token), Text)))
		AssertTrue(_ConfigWriteLeaseOwns(Token), Text . " repaired")
	}
}
Test("config lease damage: an altered lease owns nothing until repaired",
	_WLD_Ordinary.Bind(_WLD_TokenFields))

_WLD_TokenAgainstTable(Token) {
	State := _ConfigWriteLeaseState()
	for Row in [["next_id", -1], ["next_id", "5"], ["terminal", {}], ["terminal", 1], ["owners", Map()]] {
		Text := Row[1] . " #" . A_Index
		_WLD_With(State, Row[1], Row[2], () => (
			AssertEqual(0, _ConfigWriteLeaseOwns(Token), Text),
			AssertEqual(0, _ConfigWriteLeaseRelease(Token), Text)))
	}
	AssertTrue(_ConfigWriteLeaseOwns(Token))
}
Test("config lease damage: a lease owns nothing under an altered table",
	_WLD_Ordinary.Bind(_WLD_TokenAgainstTable))

_WLD_BundleFields(Bundle) {
	Tokens := Bundle.tokens
	for Row in [["id", String(Bundle.id)], ["id", Bundle.id + 1], ["id", {}],
			["kind", "TERMINAL_BUNDLE"], ["kind", {}], ["kind", "zz"], ["kind", ""], ["kind", 5],
			["authorized", "0"], ["authorized", 2], ["authorized", -1], ["authorized", {}],
			["shutdown_claimed", "0"], ["shutdown_claimed", 2], ["shutdown_claimed", -1],
			["shutdown_claimed", {}], ["tokens", Tokens.Clone()], ["tokens", 5]] {
		Text := Row[1] . " #" . A_Index
		_WLD_With(Bundle, Row[1], Row[2], () => _WLD_AssertNoAuthority(Bundle, Text))
		AssertEqual(1, _ConfigWriteTerminalTryAcquire([], Bundle), Text . " repaired")
	}
	for Flag in ["authorized", "shutdown_claimed"]
		_WLD_With(Bundle, Flag, true, () => AssertEqual(1, _ConfigWriteTerminalTryAcquire([], Bundle),
			"both states of a flag are ordinary"))
}
_WLD_AssertNoAuthority(Bundle, Text) {
	AssertEqual(0, _ConfigWriteTerminalTryAcquire([], Bundle), Text)
	AssertEqual(0, _ConfigWriteTerminalAuthorize(Bundle), Text)
	AssertEqual(0, _ConfigWriteTerminalClaimShutdown(Bundle), Text)
	AssertEqual(0, _ConfigWriteTerminalCancelShutdown(Bundle), Text)
	AssertEqual(0, _ConfigWriteTerminalRelease(Bundle), Text)
	AssertTrue(_ConfigWriteTerminalIsActive(), Text . " keeps the barrier")
}
Test("config lease damage: an altered barrier authorizes and frees nothing",
	_WLD_Barrier.Bind(["a", "b"], _WLD_BundleFields))

_WLD_MemberFields(Bundle) {
	Member := Bundle.tokens[1]
	for Row in [["id", String(Member.id)], ["id", Member.id + 1], ["id", {}],
			["key", StrUpper(Member.key)], ["key", {}], ["key", "Z:\zz.toml"], ["key", "a"],
			["kind", "TERMINAL"], ["kind", {}], ["kind", "zz"], ["kind", "a"], ["kind", 5]] {
		Text := Row[1] . " #" . A_Index
		_WLD_With(Member, Row[1], Row[2], () => _WLD_AssertNoAuthority(Bundle, Text))
	}
	State := _ConfigWriteLeaseState()
	for Row in [["next_id", -1], ["terminal", {}], ["terminal", false], ["owners", Map()]] {
		Text := Row[1] . " #" . A_Index
		_WLD_With(State, Row[1], Row[2], () => _WLD_AssertNoAuthority(Bundle, Text))
	}
}
Test("config lease damage: one altered member withdraws the whole barrier",
	_WLD_Barrier.Bind(["a", "b"], _WLD_MemberFields))

_WLD_MemberList(Bundle) {
	Tokens := Bundle.tokens, Second := Tokens[2]
	Tokens.Push(Second)
	try _WLD_AssertNoAuthority(Bundle, "one entry too many")
	finally Tokens.Pop()
	Tokens.Delete(2)
	try _WLD_AssertNoAuthority(Bundle, "an entry removed in place")
	finally Tokens[2] := Second
	Owners := _ConfigWriteLeaseOwners()
	Owners[Second.key] := { key: Second.key, id: Second.id, kind: Second.kind }
	try _WLD_AssertNoAuthority(Bundle, "a copy in the table")
	finally Owners[Second.key] := Second
}
Test("config lease damage: a barrier needs its exact list of members",
	_WLD_Barrier.Bind(["a", "b"], _WLD_MemberList))





; ===================================
; ===================================
; ======= 2/ Barrier and rank =======
; ===================================
; ===================================

; A member proves that its barrier is alive, but it is not the barrier.
_WLD_MemberIsNotTheBarrier(Bundle) {
	for Member in Bundle.tokens {
		AssertEqual(1, _ConfigWriteTerminalTryAcquire([], Member))
		AssertEqual(1, _ConfigWriteTerminalTryAcquire([], Member, true), "a member can be asked to retire")
		AssertEqual(0, _ConfigWriteTerminalAuthorize(Member))
		AssertEqual(0, _ConfigWriteTerminalClaimShutdown(Member))
		AssertEqual(0, _ConfigWriteTerminalCancelShutdown(Member))
		AssertEqual(0, _ConfigWriteTerminalRelease(Member), "a member cannot open the barrier")
		AssertEqual(0, _ConfigWriteLeaseRelease(Member))
	}
	AssertTrue(_ConfigWriteTerminalOwnsExact(Bundle, _WLA_Path("a")), "the barrier is intact")
	AssertEqual(2, _ConfigWriteLeaseOwners().Count)
}
Test("config lease damage: a member never acts for its barrier",
	_WLD_Barrier.Bind(["a", "b"], _WLD_MemberIsNotTheBarrier))

; Zero asks whether anything is held; any other number is no lease.
_WLD_NumbersOwnNothing() {
	_WLD_Ordinary((*) => (
		AssertEqual(1, _ConfigWriteLeaseTryAcquire("", "", 0)),
		AssertEqual(0, _ConfigWriteLeaseTryAcquire("", "", 5))))
	_WLD_Barrier(["a"], (*) => (
		AssertEqual(1, _ConfigWriteTerminalTryAcquire([], 0)),
		AssertEqual(0, _ConfigWriteTerminalTryAcquire([], 5))))
}
Test("config lease damage: a number is no lease and no barrier", _WLD_NumbersOwnNothing)

; What is not an object is refused before the public table is read.
_WLD_ZeroIsNoBarrier(Bundle) {
	State := _ConfigWriteLeaseState()
	State.DeleteProp("terminal")
	try {
		for Action in [_ConfigWriteTerminalRelease, _ConfigWriteTerminalAuthorize,
				_ConfigWriteTerminalClaimShutdown, _ConfigWriteTerminalCancelShutdown]
			AssertEqual(0, Action.Call(0), Action.Name)
	} finally State.terminal := Bundle
}
Test("config lease damage: zero is no barrier, even while one is held",
	_WLD_Barrier.Bind(["a"], _WLD_ZeroIsNoBarrier))

_WLD_Numbers(Bundle) {
	AssertEqual(Bundle.tokens[1].id + 1, Bundle.tokens[2].id, "each owner gets the next number")
	AssertEqual(Bundle.tokens[2].id + 1, Bundle.id)
	AssertEqual(Bundle.id, _ConfigWriteLeaseState().next_id)
}
Test("config lease damage: the numbers of a barrier follow each other",
	_WLD_Barrier.Bind(["a", "b"], _WLD_Numbers))

_WLD_NumbersOfWriters() {
	First := _ConfigWriteLeaseTryAcquire(_WLA_Path("a"))
	Second := _ConfigWriteLeaseTryAcquire(_WLA_Path("b"))
	try AssertEqual(First.id + 1, Second.id)
	finally {
		_ConfigWriteLeaseRelease(First)
		_ConfigWriteLeaseRelease(Second)
	}
}
Test("config lease damage: the numbers of two writers follow each other", _WLD_NumbersOfWriters)

; The driver takes thousands of leases in one session: none may stay in memory.
_WLD_NothingIsKept() {
	Token := _ConfigWriteLeaseTryAcquire(_WLA_Path("kept"))
	AssertTrue(_ConfigWriteLeaseRelease(Token))
	Address := ObjPtr(Token)
	ObjAddRef(Address)
	AssertEqual(1, ObjRelease(Address), "only this test still holds the released lease")
}
Test("config lease damage: a released lease is not kept in memory", _WLD_NothingIsKept)





; ============================
; ============================
; ======= 3/ Admission =======
; ============================
; ============================

; A foreign entry or barrier in the table, which no issuer knows, still refuses.
_WLD_ForeignTable() {
	State := _ConfigWriteLeaseState(), Path := _WLA_Path("foreign"), Key := _ConfigWriteLeaseKey(Path)
	State.owners[Key] := { key: Key, id: 1, kind: "foreign" }
	try {
		AssertEqual(0, _ConfigWriteLeaseTryAcquire(Path), "the table names another owner")
		AssertEqual(0, _ConfigWriteTerminalTryAcquire(_WLA_Path("other")), "one owner is enough")
	} finally State.owners.Delete(Key)
	_WLD_With(State, "terminal", {}, () => (
		AssertEqual(0, _ConfigWriteLeaseTryAcquire(Path)),
		AssertEqual(0, _ConfigWriteTerminalTryAcquire(Path))))
	AssertFalse(ConfigWriteLeaseBusy())
}
Test("config lease damage: an owner of unknown origin still refuses writers", _WLD_ForeignTable)

; The refusal comes before the damaged table or the asked path is read.
_WLD_DamagedTableIsNotRead() {
	State := _ConfigWriteLeaseState(), Reads := 0
	Path := { ToString: (*) => (Reads += 1, _WLA_Path("unread")) }
	Descriptor := Object.Prototype.GetOwnPropDesc.Call(State, "owners")
	Owners := State.owners
	State.DefineProp("owners", { Get: (*) => (Reads += 1, Owners) })
	try {
		AssertEqual(0, _ConfigWriteLeaseTryAcquire(Path))
		AssertEqual(0, _ConfigWriteTerminalTryAcquire([Path]))
	} finally State.DefineProp("owners", Descriptor)
	AssertEqual(0, Reads)
}
Test("config lease damage: a damaged table is refused without being read", _WLD_DamagedTableIsNotRead)

_WLD_OnlyPlainLists() {
	Decorated := [_WLA_Path("a")]
	Decorated.Note := 1
	AssertEqual(0, _ConfigWriteTerminalTryAcquire(Decorated), "a list with its own members is no list of paths")
	AssertFalse(_ConfigWriteTerminalIsActive())
}
Test("config lease damage: only a plain list names the files of a barrier", _WLD_OnlyPlainLists)

; The hotkey conditions are asked before the start has read the configuration path.
_WLD_BeforeTheConfiguration() {
	global ConfigurationFile
	Saved := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	ConfigurationFile := unset
	try AssertEqual(0, ConfigWriteAcquireLifecycleBundle(_WLA_Path("p")))
	finally ConfigurationFile := IsSet(Saved) ? Saved : unset
}
Test("config lease damage: no lifecycle barrier before the configuration path is known",
	_WLD_BeforeTheConfiguration)

_WLD_AnyTargetName() {
	global ConfigurationFile
	Saved := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	ConfigurationFile := _WLA_Path("config")
	Bundle := false
	try {
		Bundle := ConfigWriteAcquireLifecycleBundle("mutated")
		AssertEqual(2, Bundle.tokens.Length, "a relative name is a target too")
	} finally {
		_ConfigWriteTerminalRelease(Bundle)
		ConfigurationFile := IsSet(Saved) ? Saved : unset
	}
}
Test("config lease damage: a lifecycle barrier takes any named target", _WLD_AnyTargetName)

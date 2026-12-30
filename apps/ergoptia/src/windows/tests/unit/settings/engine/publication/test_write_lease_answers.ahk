; tests/unit/settings/engine/publication/test_write_lease_answers.ahk

; ==============================================================================
; MODULE: Configuration Write Lease Answers
; DESCRIPTION:
; What the lease answers to writers, to commands that must defer, and to a
; reload that wants every configuration path at once.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\long_temp.ahk





; ===========================
; ===========================
; ======= 1/ Ordinary =======
; ===========================
; ===========================

_WLA_Path(Name) {
	return TestLongTemp() . "\write_lease_" . A_ScriptHwnd . "\" . Name . ".toml"
}

_WLA_OneOwnerPerPath() {
	First := _ConfigWriteLeaseTryAcquire(_WLA_Path("a"), "full")
	Other := false
	try {
		AssertTrue(First is Object)
		AssertEqual("full", First.kind)
		AssertEqual(0, _ConfigWriteLeaseTryAcquire(StrUpper(_WLA_Path("a"))),
			"case and slash aliases are one file")
		AssertEqual(0, _ConfigWriteLeaseTryAcquire(StrReplace(_WLA_Path("a"), "\", "/")))
		Other := _ConfigWriteLeaseTryAcquire(_WLA_Path("b"))
		AssertTrue(Other is Object, "another file stays writable")
		AssertEqual("targeted", Other.kind)
		AssertTrue(Other.id > First.id)
		AssertTrue(_ConfigWriteLeaseCurrent(_WLA_Path("a")) == First)
		AssertEqual(0, _ConfigWriteLeaseCurrent(_WLA_Path("none")))
		AssertTrue(_ConfigWriteLeaseOwns(First))
		AssertTrue(_ConfigWriteLeaseOwns(First, _WLA_Path("a")))
		AssertFalse(_ConfigWriteLeaseOwns(First, _WLA_Path("b")))
		AssertFalse(_ConfigWriteLeaseOwns(0))
		AssertTrue(_ConfigWriteLeaseSelectOwner(First, _WLA_Path("a")) == First)
		AssertEqual(0, _ConfigWriteLeaseSelectOwner(First, _WLA_Path("b")))
		AssertEqual(0, _ConfigWriteLeaseSelectOwner("token", _WLA_Path("a")))
		AssertTrue(ConfigWriteLeaseBusy())
		AssertTrue(ConfigMutationBusy())
		AssertEqual(0, _ConfigWriteTerminalTryAcquire(_WLA_Path("c")),
			"a reload waits for every writer")
		AssertTrue(_ConfigWriteLeaseRelease(First))
		AssertFalse(_ConfigWriteLeaseRelease(First), "a release happens once")
		AssertFalse(_ConfigWriteLeaseOwns(First))
		AssertEqual(0, _ConfigWriteLeaseCurrent(_WLA_Path("a")))
		AssertTrue(ConfigWriteLeaseBusy(), "the other writer is still in")
	} finally {
		_ConfigWriteLeaseRelease(First)
		_ConfigWriteLeaseRelease(Other)
	}
	AssertFalse(ConfigWriteLeaseBusy())
	AssertFalse(ConfigMutationBusy())
}
Test("config lease answers: one owner per physical file (write-lease-owner)",
	_WLA_OneOwnerPerPath)

_WLA_ReadersBlockWriters() {
	Path := _WLA_Path("read")
	Activity := FileReadActivityEnter(Path)
	AssertTrue(Activity is Object)
	try {
		AssertEqual(0, _ConfigWriteLeaseTryAcquire(Path), "no write under a read")
		AssertEqual(0, _ConfigWriteTerminalTryAcquire(_WLA_Path("c")))
		AssertTrue(ConfigMutationBusy(), "a command defers during a read")
		AssertFalse(ConfigWriteLeaseBusy(), "but no write is in progress")
	} finally FileReadActivityLeave(Activity)
	Token := _ConfigWriteLeaseTryAcquire(Path)
	AssertTrue(Token is Object)
	_ConfigWriteLeaseRelease(Token)
}
Test("config lease answers: a file being read cannot be written (write-lease-read)",
	_WLA_ReadersBlockWriters)

_WLA_DamagedStateDefers() {
	State := _ConfigWriteLeaseState()
	Saved := State.next_id
	for Bad in [-1, "1"] {
		State.next_id := Bad
		try {
			AssertTrue(ConfigWriteLeaseBusy(), "an unreadable table defers")
			AssertEqual(0, _ConfigWriteLeaseTryAcquire(_WLA_Path("d")))
			AssertEqual(0, _ConfigWriteTerminalTryAcquire(_WLA_Path("d")))
		} finally State.next_id := Saved
	}
	SavedTerminal := State.terminal
	State.terminal := 1
	try AssertFalse(_ConfigWriteLeaseStateIsData(State))
	finally State.terminal := SavedTerminal
	AssertTrue(_ConfigWriteLeaseStateIsData(State))
	State.next_id := 0
	try AssertTrue(_ConfigWriteLeaseStateIsData(State), "zero is a fresh table")
	finally State.next_id := Saved
}
Test("config lease answers: a damaged table admits no writer (write-lease-damaged)",
	_WLA_DamagedStateDefers)

_WLA_DataShapes() {
	Fields := ["id", "kind"]
	AssertTrue(_ConfigWriteLeaseDataObject({id: 1, kind: "a"}, Fields))
	AssertFalse(_ConfigWriteLeaseDataObject({id: 1}, Fields))
	AssertFalse(_ConfigWriteLeaseDataObject({id: 1, other: 2}, Fields))
	AssertFalse(_ConfigWriteLeaseDataObject({id: 1, kind: "a", other: 2}, Fields))
	AssertFalse(_ConfigWriteLeaseDataObject(Map(), []))
	AssertFalse(_ConfigWriteLeaseDataObject("text", []))
	AssertTrue(_ConfigWriteLeasePlainContainer(Map(), Map.Prototype))
	AssertFalse(_ConfigWriteLeasePlainContainer([], Map.Prototype))
	AssertFalse(_ConfigWriteLeasePlainContainer("x", Map.Prototype))
	Decorated := Map()
	Decorated.Note := 1
	AssertFalse(_ConfigWriteLeasePlainContainer(Decorated, Map.Prototype))
}
Test("config lease answers: only plain data passes as ownership (write-lease-shape)",
	_WLA_DataShapes)





; ===========================
; ===========================
; ======= 2/ Terminal =======
; ===========================
; ===========================

_WLA_TerminalPaths() {
	A := _WLA_Path("a"), B := _WLA_Path("b")
	for Bad in ["", [], [A, ""]]
		AssertEqual(0, _ConfigWriteTerminalTryAcquire(Bad))
	AssertFalse(_ConfigWriteTerminalIsActive())
	Bundle := _ConfigWriteTerminalTryAcquire([A, StrUpper(A), B])
	try {
		AssertTrue(Bundle is Object)
		AssertEqual(2, Bundle.tokens.Length, "aliases of one file are one target")
		AssertEqual(0, Bundle.authorized)
		AssertEqual(0, Bundle.shutdown_claimed)
		AssertTrue(_ConfigWriteTerminalIsActive())
		AssertFalse(ConfigWriteLeaseBusy(), "waiting would not help, so no deferral")
		AssertEqual(0, _ConfigWriteTerminalTryAcquire(_WLA_Path("c")))
		AssertTrue(_ConfigWriteTerminalOwnsExact(Bundle, A))
		AssertTrue(_ConfigWriteTerminalOwnsExact(Bundle, B))
		AssertFalse(_ConfigWriteTerminalOwnsExact(Bundle, _WLA_Path("c")))
		AssertFalse(_ConfigWriteTerminalOwnsExact(Bundle.tokens[1], A))
		AssertFalse(_ConfigWriteTerminalOwnsExact(0, A))
		Selected := _ConfigWriteLeaseSelectOwner(Bundle, B)
		AssertTrue(Selected == Bundle.tokens[2])
		AssertEqual(0, _ConfigWriteLeaseSelectOwner(Bundle, _WLA_Path("c")))
		AssertFalse(_ConfigWriteLeaseRelease(Bundle.tokens[1]),
			"a member cannot leave the barrier on its own")
		AssertTrue(_ConfigWriteTerminalOwnsExact(Bundle, A))
		AssertFalse(_ConfigWriteTerminalClaimShutdown(Bundle), "not yet authorized")
		AssertFalse(_ConfigWriteTerminalAuthorize(0))
		AssertFalse(_ConfigWriteTerminalClaimShutdown(0))
		AssertFalse(_ConfigWriteTerminalCancelShutdown(0))
		AssertFalse(_ConfigWriteTerminalRelease(0))
		AssertTrue(_ConfigWriteTerminalRelease(Bundle))
		AssertFalse(_ConfigWriteTerminalRelease(Bundle))
		AssertFalse(_ConfigWriteTerminalIsActive())
		AssertEqual(0, _ConfigWriteLeaseCurrent(A))
		AssertEqual(0, _ConfigWriteLeaseOwners().Count)
	} finally _ConfigWriteTerminalRelease(Bundle)
}
Test("config lease answers: a reload owns every declared file (write-lease-terminal)",
	_WLA_TerminalPaths)

_WLA_ReadDefersShutdown() {
	Bundle := _ConfigWriteTerminalTryAcquire(_WLA_Path("a"))
	Activity := false
	try {
		Activity := FileReadActivityEnter(_WLA_Path("z"))
		AssertFalse(_ConfigWriteTerminalAuthorize(Bundle), "a read is still open")
		FileReadActivityLeave(Activity)
		AssertTrue(_ConfigWriteTerminalAuthorize(Bundle))
		Activity := FileReadActivityEnter(_WLA_Path("z"))
		AssertFalse(_ConfigWriteTerminalClaimShutdown(Bundle))
		FileReadActivityLeave(Activity)
		AssertTrue(_ConfigWriteTerminalClaimShutdown(Bundle))
		AssertEqual(1, Bundle.shutdown_claimed)
	} finally {
		FileReadActivityLeave(Activity)
		_ConfigWriteTerminalRelease(Bundle)
	}
}
Test("config lease answers: an open read defers the shutdown (write-lease-shutdown-read)",
	_WLA_ReadDefersShutdown)

_WLA_LifecycleBundle() {
	global ConfigurationFile
	Had := IsSet(ConfigurationFile)
	Saved := Had ? ConfigurationFile : ""
	ConfigurationFile := _WLA_Path("config")
	Bundle := false
	try {
		for Case_ in [[0, 1], ["", 0], [_WLA_Path("p"), 2],
			[[_WLA_Path("p"), _WLA_Path("q")], 3], [1, 0], [Map(), 0]] {
			Bundle := ConfigWriteAcquireLifecycleBundle(Case_[1])
			if Case_[2] == 0 {
				AssertEqual(0, Bundle, "a malformed target list is refused")
				continue
			}
			AssertEqual(Case_[2], Bundle.tokens.Length)
			AssertTrue(_ConfigWriteTerminalOwnsExact(Bundle, ConfigurationFile))
			AssertTrue(_ConfigWriteTerminalRelease(Bundle))
		}
		Bundle := ConfigWriteAcquireLifecycleBundle()
		AssertEqual(1, Bundle.tokens.Length, "the config file alone by default")
	} finally {
		_ConfigWriteTerminalRelease(Bundle)
		ConfigurationFile := Saved
	}
}
Test("config lease answers: the lifecycle barrier covers the config and its targets (write-lease-lifecycle)",
	_WLA_LifecycleBundle)

; A bundle whose token list was emptied names no file it could prove it owns.
_WLA_EmptiedBundle() {
	Bundle := _ConfigWriteTerminalTryAcquire([_WLA_Path("emptied")])
	AssertTrue(Bundle is Object)
	Tokens := Bundle.tokens
	try {
		Bundle.tokens := []
		AssertFalse(_ConfigWriteTerminalAuthorize(Bundle), "an emptied bundle authorizes no shutdown")
		AssertEqual(0, Bundle.authorized)
	} finally {
		Bundle.tokens := Tokens
		_ConfigWriteTerminalRelease(Bundle)
	}
}
Test("config lease answers: an altered bundle authorizes nothing (write-lease-altered)",
	_WLA_EmptiedBundle)




; ============================================
; ============================================
; ======= 3/ An owner lost on the way ========
; ============================================
; ============================================

; Another thread may take a file over between the moment its owner is admitted and
; the moment it lets go: the release then refuses and leaves the table as it is.
_WLA_LostRelease() {
	Path := _WLA_Path("lost"), State := _ConfigWriteLeaseState()
	Token := _ConfigWriteLeaseTryAcquire(Path)
	AssertTrue(Token is Object)
	Asked := 0
	Once(*) => ++Asked == 1
	Refused(Answer, Why) {
		_LMDB_Watching(Map("_ConfigWriteLeaseOwns", Answer), (*) => AssertFalse(_ConfigWriteLeaseRelease(Token), Why))
		AssertEqual(1, State.owners.Count, Why . ": the table keeps its owner")
	}
	Saved := State.terminal
	try {
		Refused(Once, "taken over while it was asked")
		AssertEqual(2, Asked, "the owner is proved again once nothing can interrupt")
		State.terminal := {}
		Refused((*) => true, "a reload nobody issued holds the table")
		State.terminal := Saved
		State.owners[Token.key] := { key: Token.key, id: Token.id + 1, kind: Token.kind }
		Refused((*) => true, "another owner holds the file")
		Forged := { key: Token.key, id: Token.id, kind: Token.kind }
		State.owners[Token.key] := Forged
		_LMDB_Watching(Map("_ConfigWriteLeaseOwns", (*) => true),
			(*) => AssertFalse(_ConfigWriteLeaseRelease(Forged), "a copy was never issued"))
		AssertTrue(State.owners[Token.key] == Forged)
		State.owners.Delete(Token.key)
		_LMDB_Watching(Map("_ConfigWriteLeaseOwns", (*) => true),
			(*) => AssertFalse(_ConfigWriteLeaseRelease(Token), "nobody holds the file any more"))
	} finally {
		State.terminal := Saved, State.owners[Token.key] := Token
		AssertTrue(_ConfigWriteLeaseRelease(Token), "the real owner still lets go")
	}
}
Test("config lease answers: a file taken over is not released (write-lease-lost)", _WLA_LostRelease)

_WLA_LostTerminal() {
	Decorated := [_WLA_Path("decorated")]
	Decorated.Note := 1
	AssertFalse(_ConfigWriteTerminalTryAcquire(Decorated), "a list that carries more than paths is refused")
	Bundle := _ConfigWriteTerminalTryAcquire([_WLA_Path("member")])
	AssertTrue(Bundle is Object)
	Lost(Fn, Why) => _LMDB_Watching(Map("_ConfigWriteLeaseOwns", (*) => false), (*) => AssertFalse(Fn.Call(Bundle), Why))
	try {
		Lost(_ConfigWriteTerminalAuthorize, "no shutdown is authorized over a lost file")
		AssertFalse(Bundle.authorized)
		AssertTrue(_ConfigWriteTerminalAuthorize(Bundle))
		Lost(_ConfigWriteTerminalClaimShutdown, "nor claimed")
		AssertFalse(Bundle.shutdown_claimed)
		AssertTrue(_ConfigWriteTerminalClaimShutdown(Bundle))
		Lost(_ConfigWriteTerminalCancelShutdown, "nor given back")
		AssertTrue(Bundle.authorized && Bundle.shutdown_claimed, "a refused cancel leaves the claim")
		_LMDB_Watching(Map("_ConfigWriteTerminalTryAcquire", (Paths, Owner := 0, Retire := false) => !Retire),
			(*) => AssertFalse(_ConfigWriteTerminalRelease(Bundle), "a barrier that cannot be retired stays"))
		AssertTrue(_ConfigWriteTerminalIsActive(), "every file is still held")
		AssertEqual(1, _ConfigWriteLeaseOwners().Count)
	} finally AssertTrue(_ConfigWriteTerminalRelease(Bundle))
}
Test("config lease answers: a reload that lost a file stops nothing (write-lease-lost-terminal)", _WLA_LostTerminal)

; The first messages of a start arrive before the configuration path is known.
_WLA_BeforeConfiguration() {
	global ConfigurationFile
	Had := IsSet(ConfigurationFile), Saved := Had ? ConfigurationFile : ""
	try {
		ConfigurationFile := unset
		AssertFalse(ConfigWriteAcquireLifecycleBundle(_WLA_Path("early")), "no path is known yet")
		AssertFalse(_ConfigWriteTerminalIsActive())
	} finally ConfigurationFile := Had ? Saved : unset
}
Test("config lease answers: no reload before the configuration is known (write-lease-early)", _WLA_BeforeConfiguration)

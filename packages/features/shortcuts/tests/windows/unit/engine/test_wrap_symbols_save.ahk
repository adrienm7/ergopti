; packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_save.ahk

; ==============================================================================
; MODULE: Wrap-symbol save admission
; DESCRIPTION:
; What _WS_Save asks before it touches the disk: a whole transaction identity, the
; right to write this file, a state read from it, a whole candidate and adapters
; that can be called. Each missing part is refused with its reason, and the file
; and the live symbols stay as they were. Runs in the private world of
; test_wrap_symbols_catalogue.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Shared fixtures =======
; ==================================
; ==================================

; Runs Body(World, Save) while the test owns the settings file. Save(Changes) calls
; _WS_Save with the whole, admissible arguments, those named in Changes replaced.
_WSV_Owned(Body, World) {
	global _WS_StateEpoch
	Owner := _ConfigWriteLeaseTryAcquire(World.Path, "test")
	AssertTrue(Owner is Object, "the test owns the settings file")
	Whole := Map("disabled", Map("(", true), "custom", [], "active", Map(), "owner", Owner, "path", World.Path,
		"epoch", _WS_StateEpoch, "writer", 0, "replace", 0, "delete", 0, "before", 0,
		"source", _WS_CurrentSourceReceipt(World.Path))
	try Body.Call(World, _WSV_Save.Bind(Whole))
	finally _ConfigWriteLeaseRelease(Owner)
}

_WSV_Save(Whole, Changes) {
	Of := (Name) => Changes.Has(Name) ? Changes[Name] : Whole[Name]
	return _WS_Save(Of("disabled"), Of("custom"), Of("active"), Of("owner"), Of("path"), Of("epoch"),
		Of("writer"), Of("replace"), Of("delete"), Of("before"), Of("source"))
}

; Replaces what a function does while Body runs.
_WSV_Instead(Fn, Replacement, Body) {
	Had := Object.Prototype.HasOwnProp.Call(Fn, "Call")
	Saved := Had ? Object.Prototype.GetOwnPropDesc.Call(Fn, "Call") : 0
	Object.Prototype.DefineProp.Call(Fn, "Call", {Call: Replacement})
	try return Body.Call()
	finally {
		if Had
			Object.Prototype.DefineProp.Call(Fn, "Call", Saved)
		else
			Object.Prototype.DeleteProp.Call(Fn, "Call")
	}
}





; ================================
; ================================
; ======= 2/ Refused saves =======
; ================================
; ================================

_WSV_Identity(World, Save) {
	global _WS_Config_Path
	Owner := _ConfigWriteLeaseCurrent(World.Path)
	Identity := "incomplete transaction identity", Stale := "stale target owner"
	_WSW_Refuses(World, () => _WS_Save(unset, unset, unset, Owner), Identity, "no file named")
	_WSW_Refuses(World, () => _WS_Save(unset, unset, unset, Owner, World.Path), Identity, "no state named")
	for Name, Values in Map("path", ["", 5], "epoch", ["", "1"])
		for Value in Values
			_WSW_Refuses(World, Save.Bind(Map(Name, Value)), Identity, Name . " <" . Value . ">")
	_WSW_Refuses(World, Save.Bind(Map("path", World.Root . "\other.toml")), Stale, "another file than the one owned")
	_WS_Config_Path := World.Root . "\other.toml"
	_WSW_Refuses(World, Save.Bind(Map()), Stale, "a driver now on another file")
	_WS_Config_Path := World.Path
	_ConfigWriteLeaseRelease(Owner)
	_WSW_Refuses(World, Save.Bind(Map()), Stale, "an owner that gave the file back")
}
Test("wrap symbols save: only the owner of the current file may write it",
	_WSW_Run.Bind(_WSV_Owned.Bind(_WSV_Identity), _WSM_SETTINGS))

_WSV_State(World, Save) {
	global _WS_LoadFailed, _WS_Custom
	Suspend(1)
	try _WSW_Refuses(World, Save.Bind(Map()), "The wrap symbols save was refused while paused", "a paused driver")
	finally Suspend(0)
	_WS_LoadFailed := true
	_WSW_Refuses(World, Save.Bind(Map()), "could not be read at load", "an unreadable file")
	_WS_LoadFailed := false
	_WSW_Refuses(World, Save.Bind(Map("source", 0)), "no longer owned by this loaded projection", "no receipt")
	_WS_Custom.Push("damaged")
	_WSW_Refuses(World, () => _WS_Save(unset, unset, unset, _ConfigWriteLeaseCurrent(World.Path), World.Path,
		_WS_StateEpoch, 0, 0, 0, 0, _WS_CurrentSourceReceipt(World.Path)), "malformed detached", "a damaged live pair")
	_WS_Custom.Pop()
	_WSW_Write(World.Path, _WSM_SETTINGS . "# edited meanwhile`n")
	_WSW_Refuses(World, Save.Bind(Map()), "no longer owned by this loaded projection", "a file edited meanwhile")
}
Test("wrap symbols save: a state that is paused, unread or outdated is not written",
	_WSW_Run.Bind(_WSV_Owned.Bind(_WSV_State), _WSM_SETTINGS))

_WSV_Candidate(World, Save) {
	Owner := _ConfigWriteLeaseCurrent(World.Path)
	Part := (Disabled?, Custom?, Active?) => _WS_Save(Disabled?, Custom?, Active?, Owner, World.Path,
		_WS_StateEpoch, 0, 0, 0, 0, _WS_CurrentSourceReceipt(World.Path))
	Partial := [() => Part(Map()), () => Part(, []), () => Part(, , Map()), () => Part(Map(), []), () => Part(Map(), , Map())]
	for Index, Fn in Partial
		_WSW_Refuses(World, Fn, "incomplete detached", "part of a candidate, " . Index)
	for Name in ["disabled", "custom", "active"]
		_WSW_Refuses(World, Save.Bind(Map(Name, "damaged")), "malformed detached", "damaged " . Name)
	for Name, Words in Map("writer", "non-callable stage writer", "replace", "non-callable replace adapter",
		"delete", "non-callable cleanup adapter")
		for Value in ["x", 5]
			_WSW_Refuses(World, Save.Bind(Map(Name, Value)), Words, Name . " <" . Value . ">")
	_WSW_Refuses(World, Save.Bind(Map("disabled", Map(Chr(0xD83D), true))), "outside the native text domain",
		"half a character")
	_WSW_Refuses(World, Save.Bind(Map("custom", [Map("left", "ab", "right", "c")])), "serialize malformed",
		"a pair of two characters")
}
Test("wrap symbols save: only a whole candidate and real adapters are used",
	_WSW_Run.Bind(_WSV_Owned.Bind(_WSV_Candidate), _WSM_SETTINGS))





; ========================================
; ========================================
; ======= 3/ Saving the live state =======
; ========================================
; ========================================

_WSV_LiveState(World) {
	global _WS_Config_Path, _WS_Disabled
	for Missing in ["", 5] {
		_WS_Config_Path := Missing
		_WSW_Refuses(World, () => _WS_Save(), "before initialization", "no settings path <" . Missing . ">")
	}
	_WS_Config_Path := World.Path
	Owner := _ConfigWriteLeaseTryAcquire(World.Path, "test")
	try _WSW_Refuses(World, () => _WS_Save(), "another configuration transaction", "another writer")
	finally _ConfigWriteLeaseRelease(Owner)
	Seen := []
	Before := () => Seen.Push(_ConfigWriteLeaseCurrent(World.Path).kind)
	_WS_Disabled["("] := true
	AssertEqual(1, _WS_Save(, , , , , , , , , Before), "the live state is written")
	AssertEqual("wrap-symbols-compatibility", Seen[1], "the owner of the file says who writes")
	AssertEqual(1, WrapSymbols_Init(World.Root . "\"))
	AssertEqual("(:1 [:1 | ab", _WSM_State(), "and found after a restart")
	AssertEqual(1, WrapSymbols_Toggle("(", (Path, Text) => (Seen.Push(_ConfigWriteLeaseCurrent(World.Path).kind),
		FSWriteDurable(Path, Text))))
	AssertEqual("wrap-symbols", Seen[2], "so does a change of the menu")
	AssertEqual(0, _ConfigWriteLeaseCurrent(World.Path) is Object, "the file is given back")
}
Test("wrap symbols save: without a candidate the live state is written",
	_WSW_Run.Bind(_WSV_LiveState, _WSM_SETTINGS))

_WSV_Publication(World) {
	global _WS_StateEpoch, _WS_Custom
	Start := _WS_StateEpoch, Live := _WS_Custom
	for Args in [["x", [], Map()], [Map(), "x", Map()], [Map(), [], "x"]]
		AssertEqual(0, _WS_PublishCandidate(Args[1], Args[2], Args[3], Start), "a damaged candidate")
	AssertEqual(0, _WS_PublishCandidate(Map(), [], Map(), Start - 1), "a candidate built on an older state")
	AssertTrue(_WS_Custom == Live && _WS_StateEpoch == Start, "nothing was published")
	AssertEqual(1, _WS_PublishCandidate(Map(), [], Map(), Start))
	AssertTrue(_WS_StateEpoch > Start, "a published state is a new one")
}
Test("wrap symbols save: only a whole candidate of the current state goes live",
	_WSW_Run.Bind(_WSV_Publication, _WSM_SETTINGS))

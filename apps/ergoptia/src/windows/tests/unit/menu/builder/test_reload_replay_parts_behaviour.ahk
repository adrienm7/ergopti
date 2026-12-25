; tests/unit/menu/builder/test_reload_replay_parts_behaviour.ahk

; ==============================================================================
; MODULE: Menu Reload Replay Part Tests
; DESCRIPTION:
; The row-path validation, context comparison, identity registry and file
; location of menu/engine/reload_replay.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_TRRP_Path(Labels, Props := 0) {
	if Props
		for Name, Value in Props
			Labels.%Name% := Value
	return Labels
}

_TRRP_RequirePath() {
	_MenuReloadReplayRequirePath(["a"])
	_MenuReloadReplayRequirePath(_TRRP_Path(["a", "b"], Map("ReplayDesired", 0)))
	_MenuReloadReplayRequirePath(_TRRP_Path(["a", "b"], Map("ReplayDesired", 1)))
	_MenuReloadReplayRequirePath(_TRRP_Path(["a", "b"], Map("ReplayIdentity", "i", "ReplayContext", ["x"])))
	Bad := [[], "a", [""], [5], _TRRP_Path(["a"], Map("ReplayDesired", 2)),
		_TRRP_Path(["a"], Map("ReplayDesired", -1)), _TRRP_Path(["a"], Map("ReplayDesired", "1")),
		_TRRP_Path(["a", "b"], Map("ReplayIdentity", "")),
		_TRRP_Path(["a", "b"], Map("ReplayIdentity", "i")),
		_TRRP_Path(["a", "b"], Map("ReplayIdentity", "i", "ReplayContext", [])),
		_TRRP_Path(["a", "b"], Map("ReplayIdentity", "i", "ReplayContext", ["x", "y"])),
		_TRRP_Path(["a", "b"], Map("ReplayIdentity", "i", "ReplayContext", [""]))]
	for Index, Path in Bad
		AssertThrows(_MenuReloadReplayRequirePath.Bind(Path), "malformed path " . Index)
}
Test("reload replay: a row path is validated before it is trusted", _TRRP_RequirePath)

_TRRP_Context() {
	AssertTrue(_MenuReloadReplayContextMatches([], []))
	AssertTrue(_MenuReloadReplayContextMatches(["a", "b"], ["a", "b"]))
	AssertFalse(_MenuReloadReplayContextMatches(["a", "b"], ["a", "c"]))
	AssertFalse(_MenuReloadReplayContextMatches(["a", "B"], ["a", "b"]), "case matters")
	AssertFalse(_MenuReloadReplayContextMatches(["a"], ["a", "b"]))
	AssertFalse(_MenuReloadReplayContextMatches(["a", "b"], ["a"]))
	AssertEqual("", MenuReloadReplay_Describe([]))
	AssertEqual("A > B > C", MenuReloadReplay_Describe(["A", "B", "C"]))
}
Test("reload replay: context is compared part by part and a path is described", _TRRP_Context)

_TRRP_Identities() {
	global _MenuReloadReplayIdentities, _MenuDispatchTokens
	SavedIds := _MenuReloadReplayIdentities, SavedTokens := _MenuDispatchTokens
	try {
		_MenuReloadReplayIdentities := Map()
		_MenuDispatchTokens := Map(1, 10, 2, 20)
		MenuReloadReplay_RegisterIdentity(1, 10, "one")
		MenuReloadReplay_RegisterIdentity(2, 19, "two")
		AssertEqual("one", _MenuReloadReplayIdentityOf(1))
		AssertEqual("", _MenuReloadReplayIdentityOf(2), "a retired registration token owns nothing")
		AssertEqual("", _MenuReloadReplayIdentityOf(3))
		MenuReloadReplay_RegisterIdentity(1, 10, "")
		AssertEqual("", _MenuReloadReplayIdentityOf(1), "an empty identity forgets the row")
		AssertThrows(() => MenuReloadReplay_RegisterIdentity(1, 10, 5))
		MenuReloadReplay_RegisterIdentity(1, 10, "again")
		MenuReloadReplay_ForgetIdentity(1)
		AssertEqual("", _MenuReloadReplayIdentityOf(1))
		MenuReloadReplay_ForgetIdentity(99)
		MenuReloadReplay_ClearIdentities()
		AssertEqual(0, _MenuReloadReplayIdentities.Count)
	} finally {
		_MenuReloadReplayIdentities := SavedIds
		_MenuDispatchTokens := SavedTokens
	}
}
Test("reload replay: an identity belongs to one registration token", _TRRP_Identities)

_TRRP_Release() {
	global _MenuReloadReplayHeld
	Saved := _MenuReloadReplayHeld
	try {
		_MenuReloadReplayHeld := Map(3, ["a"], 4, ["b"])
		MenuReloadReplay_Release(3)
		MenuReloadReplay_Release(7)
		AssertEqual(1, MenuReloadReplay_HeldCount(), "only the named entry is withdrawn")
		AssertTrue(_MenuReloadReplayHeld.Has(4))
	} finally _MenuReloadReplayHeld := Saved
}
Test("reload replay: a held command is withdrawn by its key", _TRRP_Release)

_TRRP_Hold() {
	global _MenuReloadReplayHeld, _ReloadTerminalHandoff, _MenuReloadReplayPublished
	Saved := _MenuReloadReplayHeld, SavedHandoff := _ReloadTerminalHandoff
	SavedPublished := _MenuReloadReplayPublished
	try {
		_MenuReloadReplayHeld := Map()
		_ReloadTerminalHandoff := false
		_MenuReloadReplayPublished := false
		AssertEqual(0, MenuReloadReplay_Hold(0, 0, &Refused), "no reload pending: run here")
		AssertThrows(() => MenuReloadReplay_Hold(-1, 0), "a key is never negative")
		AssertThrows(() => MenuReloadReplay_Hold("1", 0))
		AssertThrows(() => MenuReloadReplay_Hold(5, 0), "a held key that vanished without a publication")
		_MenuReloadReplayPublished := true
		AssertEqual(-1, MenuReloadReplay_Hold(5, 0), "a published key belongs to the successor")
		_ReloadTerminalHandoff := Map("state", "pending")
		AssertEqual(-1, MenuReloadReplay_Hold(0, {ItemId: 1, Token: 1}), "after publication nothing is taken")
		_MenuReloadReplayPublished := false
		AssertEqual(0, MenuReloadReplay_Hold(0, 0), "a command without registration runs here")
		AssertEqual(0, _MenuReloadReplayHeld.Count)
		_MenuReloadReplayHeld[5] := ["x"]
		AssertEqual(5, MenuReloadReplay_Hold(5, 0), "still pending: keep looking")
		_ReloadTerminalHandoff := false
		AssertEqual(0, MenuReloadReplay_Hold(5, 0, &Path), "refused reload: resolve here")
		AssertEqual("x", Path[1])
		AssertEqual(0, _MenuReloadReplayHeld.Count, "and give up the entry")
	} finally {
		_MenuReloadReplayHeld := Saved
		_ReloadTerminalHandoff := SavedHandoff
		_MenuReloadReplayPublished := SavedPublished
	}
}
Test("reload replay: a click is run, held or dropped according to the reload's state", _TRRP_Hold)

_TRRP_FilePath() {
	global _PathsFile
	Saved := IsSet(_PathsFile) ? _PathsFile : unset
	try {
		_PathsFile := A_Temp . "\menu_trrp\paths.toml"
		Path := MenuReloadReplay_FilePath()
		AssertEqual(A_Temp . "\menu_trrp\menu_reload_replay.json", Path, "beside the locator")
		_PathsFile := ""
		AssertThrows(() => MenuReloadReplay_FilePath())
	} finally _PathsFile := IsSet(Saved) ? Saved : unset
}
Test("reload replay: the hand-off file sits beside the configuration locator", _TRRP_FilePath)

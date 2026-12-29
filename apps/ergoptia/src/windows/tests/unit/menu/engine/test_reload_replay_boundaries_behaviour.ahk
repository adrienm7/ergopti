; tests/unit/menu/engine/test_reload_replay_boundaries_behaviour.ahk

; ==============================================================================
; MODULE: Menu Reload Replay Boundary Tests
; DESCRIPTION:
; How an instance starts before any reload, what a row without an identity
; leaves behind, and the reason written when a hand-off cannot be published or
; read (menu/engine/reload_replay.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

; What a freshly started instance holds, read before any test can change it.
global _RRB_AtStart := {Key: _MenuReloadReplayNextKey, Published: _MenuReloadReplayPublished,
	Consumed: _MenuReloadReplayConsumed, Root: _MenuReloadReplayRoot, Held: MenuReloadReplay_HeldCount()}

_RRB_FreshInstance() {
	global _RRB_AtStart
	AssertEqual(0, _RRB_AtStart.Held, "no command waits")
	AssertEqual(0, _RRB_AtStart.Key, "no command was ever held")
	AssertEqual(false, _RRB_AtStart.Published, "nothing was handed to a successor")
	AssertEqual(false, _RRB_AtStart.Consumed, "the predecessor's file is still to be read")
	AssertEqual(0, _RRB_AtStart.Root, "the root is the tray itself")
	AssertTrue(_MenuReloadReplayRootMenu() == A_TrayMenu)
}
Test("reload replay: a started instance holds, handed over and consumed nothing (reload-replay-boundaries)",
	_RRB_FreshInstance)

_RRB_Identities(Menus) {
	global _MenuReloadReplayIdentities
	AssertEqual("A menu replay identity must be a String.",
		_RRA_Message(() => MenuReloadReplay_RegisterIdentity(7, 1, 5)))
	MenuReloadReplay_RegisterIdentity(7, 1, "menu/row")
	AssertTrue(_MenuReloadReplayIdentities.Has(7))
	MenuReloadReplay_RegisterIdentity(7, 2, "")
	AssertFalse(_MenuReloadReplayIdentities.Has(7), "a row without an identity keeps nothing of the one before it")
}
Test("reload replay: only a named row keeps an identity (reload-replay-boundaries)",
	(*) => _DRB_Isolated(_RRB_Identities))

_RRB_NothingFound(Fixture) {
	global _MenuReloadReplayRoot
	Tray := _MRR_BuildTray(Fixture, "here")
	_MenuReloadReplayRoot := Tray.Root
	Gone := ["Features", "Toggle"]
	Gone.ReplayIdentity := "menu/removed", Gone.ReplayContext := ["LFeatures"]
	AssertEqual(false, MenuReloadReplay_Resolve(Gone), "a removed action has no row, whatever its caption")
	AssertEqual(false, _MenuReloadReplayResolveLabels([]), "no label names no row")
}
Test("reload replay: an action no row declares any more is not found (reload-replay-boundaries)",
	(*) => _MRR_Run(_RRB_NothingFound))

_RRB_DocumentMembers() {
	global MENU_RELOAD_REPLAY_SCHEMA
	Shape := "the document must hold exactly a schema and its commands"
	for Text in ['{"schema":' . JsonStringLiteral(MENU_RELOAD_REPLAY_SCHEMA) . ',"other":[["a"]]}',
			'{"other":1,"commands":[["a"]]}']
		AssertEqual(Shape, _RRA_Message(_MenuReloadReplayDecode.Bind(Text)), Text)
}
Test("reload replay: a document lacking either member says so (reload-replay-boundaries)", _RRB_DocumentMembers)

_RRB_RefusedWrite(Fixture) {
	global _MenuReloadReplayHeld, _MenuStartupCommands
	_MenuStartupCommands := 0
	_MenuReloadReplayHeld := Map(1, ["a"])
	Lines := _DRB_Logged(() => AssertEqual(false, MenuReloadReplay_Publish(Fixture.Dir)))
	AssertEqual(1, _DRB_Count(Lines,
		"handed to the reload successor: the staged hand-off could not be published: "))
}
Test("reload replay: a hand-off that cannot be written says which step failed (reload-replay-boundaries)",
	(*) => _MRR_Run(_RRB_RefusedWrite))

_RRB_RebuiltUnderWalk(Fixture) {
	global _MenuReloadReplayRoot
	Tray := _MRR_BuildTray(Fixture, "here")
	_MenuReloadReplayRoot := Tray.Root
	; A menu rebuilt between two reads of one row answers no item, or the failure value.
	for Answer in [0, 0xFFFFFFFF]
		AssertEqual(false, _MWT_Override(TrayMenuHandleItemId, ((Value, *) => Value).Bind(Answer),
			() => MenuReloadReplay_Resolve(["Features", "Toggle"])), "item " . Answer)
	AssertEqual(2, MenuReloadReplay_Resolve(["Features", "Toggle"]).Position)
}
Test("reload replay: a row rebuilt while it is read is not replayed (reload-replay-boundaries)",
	(*) => _MRR_Run(_RRB_RebuiltUnderWalk))

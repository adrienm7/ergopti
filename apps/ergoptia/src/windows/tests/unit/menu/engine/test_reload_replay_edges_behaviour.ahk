; tests/unit/menu/engine/test_reload_replay_edges_behaviour.ahk

; ==============================================================================
; MODULE: Menu Reload Replay Edge Tests
; DESCRIPTION:
; Capacity, unreadable and unreachable rows, the bytes of the hand-off file, each
; refused document and the lines menu/engine/reload_replay.ahk logs.
; ==============================================================================

#Requires AutoHotkey v2.0

_RRE_Hold(Fixture) {
	global _MenuReloadReplayRoot, _MenuReloadReplayHeld, _MenuReloadReplayNextKey, MENU_STARTUP_MAX_PENDING
	Tray := _MRR_BuildTray(Fixture, "here")
	_MenuReloadReplayRoot := Tray.Root
	_MRR_ReloadPending()
	_MenuReloadReplayNextKey := 40
	Result := Map()
	Registration := {ItemId: Tray.Identity.ItemId, Token: Tray.Identity.Token, Desired: 1}
	Lines := _DRB_Logged(() => (Result["key"] := MenuReloadReplay_Hold(0, Registration)))
	AssertEqual(41, Result["key"])
	AssertEqual(1, _DRB_Count(Lines, "Menu command 'Features > Toggle' waits for the reload successor; 1 held."))
	AssertEqual(1, _MenuReloadReplayHeld[41].ReplayDesired, "the asked state travels with the row")
	Lines := _DRB_Logged(() => (Result["absent"] := MenuReloadReplay_Hold(0, {ItemId: 999999, Token: 1})))
	AssertEqual(0, Result["absent"])
	AssertEqual(1, _DRB_Count(Lines, "Menu item 999999 is not reachable from the tray"))
	Lines := _DRB_Logged(() => (Result["bad"] := MenuReloadReplay_Hold(0, {ItemId: 0, Token: 1})))
	AssertEqual(0, Result["bad"])
	AssertEqual(1, _DRB_Count(Lines, "The tray could not be read to hand a menu command"))
	Lines := _DRB_Logged(() => (Result["none"] := MenuReloadReplay_Hold(0, 0)))
	AssertEqual(0, Result["none"])
	AssertEqual(1, _DRB_Count(Lines, "without a native registration cannot wait"))
	loop MENU_STARTUP_MAX_PENDING - 2
		_MenuReloadReplayHeld[100 + A_Index] := ["x"]
	AssertTrue(MenuReloadReplay_Hold(0, Registration) > 0, "the sixteenth is still held")
	Lines := _DRB_Logged(() => (Result["full"] := MenuReloadReplay_Hold(0, Registration)))
	AssertEqual(0, Result["full"])
	AssertEqual(MENU_STARTUP_MAX_PENDING, _MenuReloadReplayHeld.Count)
	AssertEqual(1, _DRB_Count(Lines, "16 menu commands already wait for the reload successor"))
	_MRR_ReloadEnded()
	Lines := _DRB_Logged(() => MenuReloadReplay_Hold(41, 0))
	AssertEqual(1, _DRB_Count(Lines, "the held menu command 'Features > Toggle' resolves against the current tray"))
}
Test("reload replay: a click is held up to sixteen rows, else runs here and says why", (*) => _MRR_Run(_RRE_Hold))

_RRE_Carry() {
	Path := ["a"]
	MenuReloadReplay_CarryDesired(Path, 0)
	MenuReloadReplay_CarryDesired(Path, {ItemId: 1})
	AssertFalse(Path.HasOwnProp("ReplayDesired"))
	MenuReloadReplay_CarryDesired(Path, {Desired: 0})
	AssertEqual(0, Path.ReplayDesired)
}
Test("reload replay: only a registration that asked a state carries it", _RRE_Carry)

_RRE_Context(Fixture) {
	global _MenuReloadReplayRoot, MENU_RELOAD_REPLAY_MENU_PROPERTY
	Root := Menu(), Sub := Menu(), Deep := Menu()
	RegisterMenuItem(Deep, "Leaf", NoAction, "id/leaf")
	Sub.Add("Deep", Deep)
	Root.Add("Sub", Sub)
	Fixture.Menus.Push(Deep, Sub, Root)
	_MenuReloadReplayRoot := Root
	AssertThrows(() => MenuReloadReplay_SetMenuIdentity(Sub, ""), "an identity is not empty")
	AssertThrows(() => MenuReloadReplay_SetMenuIdentity(Sub, 5))
	AssertThrows(() => MenuReloadReplay_SetMenuIdentity({}, "x"), "only a menu carries one")
	MenuReloadReplay_SetMenuIdentity(Sub, "parent")
	Path := MenuReloadReplay_PathOf(_MenuItemIdAtPosition(Deep, 0))
	AssertEqual("Sub > Deep > Leaf", MenuReloadReplay_Describe(Path))
	AssertEqual("id/leaf", Path.ReplayIdentity)
	AssertEqual("Iparent", Path.ReplayContext[1], "a declared parent is named by its identity")
	AssertEqual("LDeep", Path.ReplayContext[2], "an undeclared one by its caption")
	AssertEqual(2, Path.ReplayContext.Length)
	Deep.DefineProp(MENU_RELOAD_REPLAY_MENU_PROPERTY, {Get: (*) => "never"})
	AssertEqual("LDeep", _MenuReloadReplayContextPart(Deep.Handle, "Deep"), "a getter is not an identity")
	Deep.DefineProp(MENU_RELOAD_REPLAY_MENU_PROPERTY, {Value: ""})
	AssertEqual("LDeep", _MenuReloadReplayContextPart(Deep.Handle, "Deep"))
	for Bad in [0, -1, "1"]
		AssertThrows(MenuReloadReplay_PathOf.Bind(Bad), "a positive integer id")
	AssertEqual(false, MenuReloadReplay_PathOf(999999))
	Matches := []
	_MenuReloadReplayFindIdentity(Root.Handle, "id/leaf", ["LSub", "LDeep"], [], Matches, Map())
	AssertEqual(0, Matches.Length, "a parent identity is part of the context")
	Path.ReplayContext := ["Iparent", "LDeep"]
	Target := MenuReloadReplay_Resolve(Path)
	AssertEqual(Deep.Handle, Target.Handle)
	AssertEqual(1, Target.Position)
	AssertEqual("Leaf", Target.Label)
}
Test("reload replay: a path records its identity and each parent's context", (*) => _MRR_Run(_RRE_Context))

_RRE_Labels(Fixture) {
	global _MenuReloadReplayRoot
	Root := Menu(), Sub := Menu()
	RegisterMenuItem(Root, "Sub2", NoAction)
	RegisterMenuItem(Sub, "Leaf", NoAction)
	RegisterMenuItem(Sub, "Off", NoAction)
	Sub.Disable("Off")
	Root.Add("Sub", Sub)
	Fixture.Menus.Push(Sub, Root)
	_MenuReloadReplayRoot := Root
	AssertEqual(1, MenuReloadReplay_Resolve(["Sub", "Leaf"]).Position)
	AssertEqual(Sub.Handle, MenuReloadReplay_Resolve(["Sub", "Leaf"]).Handle)
	AssertFalse(MenuReloadReplay_Resolve(["Sub2", "Leaf"]), "a command is no parent")
	AssertFalse(MenuReloadReplay_Resolve(["Sub", "Off"]), "a grayed row is not replayed")
	AssertFalse(MenuReloadReplay_Resolve(["Sub"]), "a submenu is no command")
	AssertFalse(MenuReloadReplay_Resolve(["Nothing", "Leaf"]))
	Root.Disable("Sub")
	AssertFalse(MenuReloadReplay_Resolve(["Sub", "Leaf"]), "a grayed parent hides its rows")
	AssertThrows(() => _MenuReloadReplayCount(0), "an unreadable menu is an error")
}
Test("reload replay: labels match one enabled row at each level", (*) => _MRR_Run(_RRE_Labels))

_RRE_Encode() {
	global MENU_RELOAD_REPLAY_SCHEMA
	Plain := ["a", 'q"uote']
	Both := ["P", "Leaf"]
	Both.ReplayIdentity := "id", Both.ReplayContext := ["LP"], Both.ReplayDesired := 0
	Desired := ["D"]
	Desired.ReplayDesired := 1
	Text := _MenuReloadReplayEncode([Plain, Both, Desired])
	AssertEqual('{"schema":"ergopti.menu_reload_replay.v3","commands":[["a","q\"uote"],'
		. '{"labels":["P","Leaf"],"identity":"id","context":["LP"],"desired":0},'
		. '{"labels":["D"],"desired":1}]}' . "`n", Text)
	Paths := _MenuReloadReplayDecode(Text)
	AssertEqual(3, Paths.Length)
	AssertEqual('q"uote', Paths[1][2])
	AssertFalse(Paths[1].HasOwnProp("ReplayIdentity"))
	AssertFalse(Paths[1].HasOwnProp("ReplayDesired"))
	AssertEqual("id", Paths[2].ReplayIdentity)
	AssertEqual("LP", Paths[2].ReplayContext[1])
	AssertEqual(0, Paths[2].ReplayDesired)
	AssertEqual(1, Paths[3].ReplayDesired)
	AssertFalse(Paths[3].HasOwnProp("ReplayIdentity"))
	AssertThrows(() => _MenuReloadReplayEncode([[]]), "an invalid row is never written")
}
Test("reload replay: the hand-off file holds rows, identities, contexts and asked states", _RRE_Encode)

_RRE_Decode() {
	global MENU_RELOAD_REPLAY_SCHEMA, MENU_STARTUP_MAX_PENDING
	Schema := JsonStringLiteral(MENU_RELOAD_REPLAY_SCHEMA)
	Wrap := (Commands) => '{"schema":' . Schema . ',"commands":' . Commands . '}'
	AssertThrows(() => _MenuReloadReplayDecode(5), "no text")
	for Text in ['[1]', '{"schema":' . Schema . '}', '{"schema":' . Schema . ',"other":[["a"]]}',
			'{"other":1,"commands":[["a"]]}', '{"schema":5,"commands":[["a"]]}',
			'{"schema":"ergopti.menu_reload_replay.v2","commands":[["a"]]}',
			Wrap.Call('"a"'), Wrap.Call('[]'), Wrap.Call('["a"]'),
			Wrap.Call('[{"labels":["a"]}]'), Wrap.Call('[{"desired":1,"extra":1}]'),
			Wrap.Call('[{"labels":["a"],"desired":1,"extra":1}]'),
			Wrap.Call('[{"labels":["a","b"],"identity":"i"}]'),
			Wrap.Call('[{"labels":["a","b"],"context":["La"]}]'),
			Wrap.Call('[{"labels":["a","b"],"identity":"","context":["La"]}]'),
			Wrap.Call('[{"labels":["a","b"],"identity":5,"context":["La"]}]'),
			Wrap.Call('[{"labels":["a","b"],"identity":"i","context":[]}]'),
			Wrap.Call('[{"labels":[],"desired":1}]'), Wrap.Call('[{"labels":["a"],"desired":2}]')]
		AssertThrows(_MenuReloadReplayDecode.Bind(Text), "refused: " . Text)
	Full := ""
	loop MENU_STARTUP_MAX_PENDING
		Full .= (Full == "" ? "" : ",") . '["a"]'
	AssertEqual(MENU_STARTUP_MAX_PENDING, _MenuReloadReplayDecode(Wrap.Call("[" . Full . "]")).Length)
}
Test("reload replay: a document that is not exactly a hand-off is refused", _RRE_Decode)

_RRE_Publish(Fixture) {
	global _MenuReloadReplayHeld, _MenuStartupCommands, _MenuReloadReplayPublished, MENU_STARTUP_MAX_PENDING
	global _MenuReloadReplayRoot, _MenuReloadReplayConsumed
	Owner := MenuStartupCommands(() => false, (Fn, Delay) => 0)
	Owner.AdoptReplay([["retained"]])
	_MenuStartupCommands := Owner
	loop MENU_STARTUP_MAX_PENDING + 1
		_MenuReloadReplayHeld[A_Index] := ["held " . A_Index]
	Result := Map()
	Lines := _DRB_Logged(() => (Result["ok"] := MenuReloadReplay_Publish(Fixture.File)))
	_MenuStartupCommands := 0
	AssertTrue(Result["ok"])
	AssertEqual(1, _DRB_Count(Lines, "18 menu commands wait for the reload successor; only the first 16"))
	AssertEqual(1, _DRB_Count(Lines, "Handing 16 menu command(s) to the reload successor"))
	AssertEqual(1, _DRB_Count(Lines, "16 menu command(s) handed to the reload successor."))
	Lines := _DRB_Logged(() => (Result["paths"] := MenuReloadReplay_Consume(Fixture.File,
		_MRR_Notify.Bind(Fixture))))
	Paths := Result["paths"]
	AssertEqual(16, Paths.Length)
	AssertEqual("retained", Paths[1][1], "retained startup selections come first")
	AssertEqual("held 1", Paths[2][1])
	AssertEqual("held 15", Paths[16][1])
	AssertEqual(1, _DRB_Count(Lines, "16 menu command(s) from the previous instance wait for input readiness."))
	; A target that cannot be replaced is a refused publication.
	_MenuReloadReplayPublished := false
	_MenuReloadReplayHeld := Map(1, ["a"])
	Lines := _DRB_Logged(() => (Result["refused"] := MenuReloadReplay_Publish(Fixture.Dir)))
	AssertFalse(Result["refused"])
	AssertEqual(1, _DRB_Count(Lines, "could not be handed to the reload successor"))
}
Test("reload replay: publication keeps the first sixteen rows and reports a refused write",
	(*) => _MRR_Run(_RRE_Publish))

_RRE_Run(Fixture) {
	global _MenuReloadReplayRoot, _MenuDispatchCallbacks, _MenuDispatchTokens
	Live := Map("value", false)
	Root := Menu()
	RegisterMenuItem(Root, "Check", _MRR_Command.Bind(Fixture.Runs, "check"), "", () => Live["value"])
	Fixture.Menus.Push(Root)
	_MenuReloadReplayRoot := Root
	Notify := _MRR_Notify.Bind(Fixture)
	Path := ["Check"]
	Path.ReplayDesired := 1
	Result := Map()
	Lines := _DRB_Logged(() => (Result["run"] := MenuReloadReplay_Run(Path, Notify)))
	AssertEqual("ran", Result["run"])
	AssertEqual(1, _DRB_Count(Lines, "Menu command 'Check' from before the reload replays."))
	Live["value"] := true
	AssertEqual("", MenuReloadReplay_Run(Path, Notify), "an already applied state is not toggled back")
	AssertEqual(1, Fixture.Runs.Length)
	AssertFalse(MenuReloadReplay_Run(["Gone"], Notify))
	AssertEqual(t("menu.reload_replay.lost"), Fixture.Notices[1].Message)
	AssertEqual("error", Fixture.Notices[1].Level)
	Id := _MenuItemIdAtPosition(Root, 0)
	Kept := _MenuDispatchCallbacks[Id]
	_MenuDispatchCallbacks.Delete(Id)
	AssertFalse(MenuReloadReplay_Run(["Check"], Notify), "a row without a command")
	_MenuDispatchCallbacks[Id] := Kept
	Token := _MenuDispatchTokens[Id]
	_MenuDispatchTokens.Delete(Id)
	AssertFalse(MenuReloadReplay_Run(["Check"], Notify), "a row without a registration")
	_MenuDispatchTokens[Id] := Token
	Lines := _DRB_Logged(() => (Result["bad"] := MenuReloadReplay_Run([""], Notify)))
	AssertFalse(Result["bad"])
	AssertEqual(1, _DRB_Count(Lines, "The tray could not be read to replay"))
	AssertEqual(4, Fixture.Notices.Length)
}
Test("reload replay: a replay keeps the asked state and reports every row it cannot run",
	(*) => _MRR_Run(_RRE_Run))

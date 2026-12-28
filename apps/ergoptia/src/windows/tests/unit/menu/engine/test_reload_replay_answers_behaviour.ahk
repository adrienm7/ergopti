; tests/unit/menu/engine/test_reload_replay_answers_behaviour.ahk

; ==============================================================================
; MODULE: Menu Reload Replay Answer Tests
; DESCRIPTION:
; The reason menu/engine/reload_replay.ahk gives for each refusal, what it says
; when the hand-off cannot be read or consumed, and what it does with a tray
; that answers wrongly in the middle of a walk.
; ==============================================================================

#Requires AutoHotkey v2.0

_RRA_Message(Fn) {
	try Fn()
	catch as Err
		return Err.Message
	return ""
}

_RRA_HoldSaysWhy() {
	global _MenuReloadReplayPublished, _ReloadTerminalHandoff
	Saved := {Published: _MenuReloadReplayPublished, Handoff: _ReloadTerminalHandoff}
	try {
		_MenuReloadReplayPublished := false
		_ReloadTerminalHandoff := false
		Refused := "stale"
		AssertEqual(0, MenuReloadReplay_Hold(0, 0, &Refused))
		AssertEqual(0, Refused, "no earlier refused path is handed back")
		for Key in [-1, "1", 1.5]
			AssertEqual("A held menu command key must be a nonnegative integer.",
				_RRA_Message(MenuReloadReplay_Hold.Bind(Key, 0)))
		AssertEqual("A held menu command lost its reload hand-off entry.",
			_RRA_Message(() => MenuReloadReplay_Hold(987654, 0)))
		_MenuReloadReplayPublished := true
		_ReloadTerminalHandoff := Map("state", "pending")
		Lines := _DRB_Logged(() => MenuReloadReplay_Hold(0, {ItemId: 1, Token: 1}))
		AssertEqual(1, _DRB_Count(Lines, "the reload successor already received the held commands."))
	} finally {
		_MenuReloadReplayPublished := Saved.Published
		_ReloadTerminalHandoff := Saved.Handoff
	}
}
Test("reload replay: each refused hold says why (reload-replay-answers)", _RRA_HoldSaysWhy)

_RRA_RowRefusalsSayWhy() {
	AssertEqual("A declared replay parent requires a native menu and its identity.",
		_RRA_Message(() => MenuReloadReplay_SetMenuIdentity({}, "x")))
	AssertEqual("A menu row path requires a positive native item identifier.",
		_RRA_Message(() => MenuReloadReplay_PathOf(0)))
	Path := "A menu row path must be a non-empty array of labels."
	Label := "A menu row path holds only non-empty labels."
	State := "A replayed click's requested check state must be 0 or 1."
	Context := "A canonical menu replay identity requires its exact parent context."
	Part := "A canonical replay context must hold nonempty String parts."
	for Sample in [[[], Map(), Path], [["a", ""], Map(), Label], [["a"], Map("ReplayDesired", 2), State],
			[["a", "b"], Map("ReplayIdentity", 5, "ReplayContext", ["x"]), Context],
			[["a", "b"], Map("ReplayIdentity", "", "ReplayContext", ["x"]), Context],
			[["a", "b"], Map("ReplayIdentity", "i"), Context],
			[["a", "b"], Map("ReplayIdentity", "i", "ReplayContext", "x"), Context],
			[["a", "b"], Map("ReplayIdentity", "i", "ReplayContext", ["x", "y"]), Context],
			[["a", "b"], Map("ReplayIdentity", "i", "ReplayContext", [7]), Part]] {
		Labels := Sample[1]
		for Name, Value in Sample[2]
			Labels.%Name% := Value
		AssertEqual(Sample[3], _RRA_Message(_MenuReloadReplayRequirePath.Bind(Labels)))
	}
}
Test("reload replay: a malformed row path says what it lacks (reload-replay-answers)", _RRA_RowRefusalsSayWhy)

_RRA_DocumentRefusalsSayWhy() {
	global MENU_RELOAD_REPLAY_SCHEMA, MENU_STARTUP_MAX_PENDING
	Schema := JsonStringLiteral(MENU_RELOAD_REPLAY_SCHEMA)
	Wrap := (Commands) => '{"schema":' . Schema . ',"commands":' . Commands . '}'
	Shape := "the document must hold exactly a schema and its commands"
	Count := "the command list must hold 1 to " . MENU_STARTUP_MAX_PENDING . " rows"
	Object := "a command object holds its labels, an identity with its context, and an optional requested check state"
	Canonical := "a canonical command requires labels and its nonempty identity"
	AssertEqual("the file could not be read", _RRA_Message(() => _MenuReloadReplayDecode(5)))
	for Sample in [['[1]', Shape], ['{"schema":' . Schema . '}', Shape],
			['{"schema":' . Schema . ',"commands":[["a"]],"extra":1}', Shape],
			['{"schema":"other","commands":[["a"]]}', "unknown schema"],
			[Wrap.Call('[]'), Count], [Wrap.Call('"a"'), Count],
			[Wrap.Call('[{"labels":["a"]}]'), Object],
			[Wrap.Call('[{"labels":["a","b"],"identity":"i","extra":1}]'), Canonical],
			[Wrap.Call('[{"labels":["a","b"],"context":["La"],"extra":1}]'), Canonical],
			[Wrap.Call('[{"labels":["a","b"],"identity":"","context":["La"]}]'), Canonical],
			[Wrap.Call('[{"labels":["a","b"],"identity":5,"context":["La"]}]'), Canonical]]
		AssertEqual(Sample[2], _RRA_Message(_MenuReloadReplayDecode.Bind(Sample[1])), Sample[1])
}
Test("reload replay: a refused hand-off document says why (reload-replay-answers)", _RRA_DocumentRefusalsSayWhy)

_RRA_UnreadableTray(Fixture) {
	global _MenuReloadReplayRoot, MENU_RELOAD_REPLAY_MENU_PROPERTY
	Tray := _MRR_BuildTray(Fixture, "here")
	_MenuReloadReplayRoot := Tray.Root
	Path := MenuReloadReplay_PathOf(Tray.Identity.ItemId)
	Path.ReplayIdentity := "id/none", Path.ReplayContext := ["LFeatures"]
	Unread := "The replay row's current state could not be read."
	_MWT_Override(TrayMenuHandleItemState, (*) => 0xFFFFFFFF, _Body)
	_Body() {
		AssertEqual(Unread, _RRA_Extra(() => MenuReloadReplay_Resolve(["Features", "Toggle"])))
		AssertEqual(Unread, _RRA_Extra(() => MenuReloadReplay_Resolve(Path)))
	}
	AssertEqual("GetMenuItemCount failed for a tray menu.", _RRA_Extra(() => _MenuReloadReplayCount(0)))
	Empty := Menu()
	Fixture.Menus.Push(Empty)
	AssertEqual(0, _MenuReloadReplayCount(Empty.Handle), "an empty menu is readable")
	AssertEqual(false, MenuReloadReplay_PathOf(1), "one is an identifier like another")
}
Test("reload replay: a row whose state cannot be read is an error (reload-replay-answers)",
	(*) => _MRR_Run(_RRA_UnreadableTray))

_RRA_NamelessRows(Fixture) {
	global _MenuReloadReplayRoot
	Tray := _MRR_BuildTray(Fixture, "here")
	_MenuReloadReplayRoot := Tray.Root
	Root := Tray.Root.Handle
	Real(Self, Handle, Position) => Func.Prototype.Call.Call(Self, Handle, Position)
	_MWT_Override(_MenuReloadReplayLabel, (Self, Handle, Position) => Handle == Root ? "" : Real(Self, Handle, Position),
		() => AssertEqual(false, MenuReloadReplay_PathOf(Tray.Identity.ItemId), "a nameless parent cannot be found again"))
	_MWT_Override(_MenuReloadReplayLabel, (Self, Handle, Position) => Handle == Root ? Real(Self, Handle, Position) : "",
		() => AssertEqual(false, MenuReloadReplay_PathOf(Tray.Identity.ItemId), "nor can a nameless row"))
}
Test("reload replay: a row without a caption has no path (reload-replay-answers)", (*) => _MRR_Run(_RRA_NamelessRows))

; An OS refusal carries the module's words beside the system's.
_RRA_Extra(Fn) {
	try Fn()
	catch OSError as Err
		return Err.Extra
	return ""
}

; A menu rebuilt under the walk can answer a submenu handle already entered.
_RRA_Cycle(Fixture) {
	global _MenuReloadReplayRoot
	Root := Menu()
	Root.Add("Row", NoAction)
	Fixture.Menus.Push(Root)
	_MenuReloadReplayRoot := Root
	Asked := {Count: 0}
	Back(*) => ++Asked.Count > 20 ? 0 : Root.Handle
	_MWT_Override(TrayMenuSubmenuHandle, Back,
		() => AssertEqual(false, MenuReloadReplay_PathOf(999999)))
	AssertEqual(1, Asked.Count, "a menu already walked is not walked again")
	Asked.Count := 0
	Matches := []
	_MWT_Override(TrayMenuSubmenuHandle, Back,
		() => _MenuReloadReplayFindIdentity(Root.Handle, "id/none", [], [], Matches, Map()))
	AssertEqual(1, Asked.Count, "nor by the identity walk")
}
Test("reload replay: a walk never enters the same menu twice (reload-replay-answers)", (*) => _MRR_Run(_RRA_Cycle))

_RRA_DeferredLabels(Fixture) {
	global _MenuReloadReplayRoot, _MenuPopulationPublished
	Tray := _MRR_BuildTray(Fixture, "here")
	_MenuReloadReplayRoot := Tray.Root
	Asked := []
	Population := {base: MenuPopulation.Prototype}
	Population.DefineProp("Complete", {Call: (Self, Handle, Reason) => Asked.Push(Reason)})
	_MenuPopulationPublished := Population
	AssertTrue(MenuReloadReplay_Resolve(["Features", "Toggle"]) != false)
	AssertEqual("reload replay|reload replay", _TSCS_Join(Asked), "each level is completed before it is searched")
}
Test("reload replay: deferred rows are completed before a label search (reload-replay-answers)",
	(*) => _MRR_Run(_RRA_DeferredLabels))

_RRA_ExactlyFull(Fixture) {
	global _MenuReloadReplayHeld, _MenuStartupCommands, MENU_STARTUP_MAX_PENDING
	_MenuStartupCommands := 0
	loop MENU_STARTUP_MAX_PENDING
		_MenuReloadReplayHeld[A_Index] := ["held " . A_Index]
	Lines := _DRB_Logged(() => AssertTrue(MenuReloadReplay_Publish(Fixture.File)))
	AssertEqual(0, _DRB_Count(Lines, "only the first"), "a full list is handed whole")
	AssertEqual("Menu commands were already handed to the reload successor.",
		_RRA_Message(() => MenuReloadReplay_Publish(Fixture.File)))
}
Test("reload replay: a full list is handed over once (reload-replay-answers)", (*) => _MRR_Run(_RRA_ExactlyFull))

_RRA_DefaultFile(Fixture) {
	global _PathsFile, _MenuReloadReplayHeld, _MenuReloadReplayConsumed, _MenuStartupCommands
	Saved := IsSet(_PathsFile) ? _PathsFile : unset
	try {
		_PathsFile := 5
		AssertEqual("The menu reload hand-off requires the configuration locator.",
			_RRA_Message(() => MenuReloadReplay_FilePath()))
		_PathsFile := Fixture.Dir . "\paths.toml"
		_MenuStartupCommands := 0
		_MenuReloadReplayHeld := Map(1, ["a"])
		AssertTrue(MenuReloadReplay_Publish())
		AssertTrue(FileExist(Fixture.Dir . "\menu_reload_replay.json") != "", "published beside the locator")
		_MenuReloadReplayConsumed := false
		Paths := MenuReloadReplay_Consume()
		AssertEqual(1, Paths.Length, "and consumed from there")
		AssertEqual("The menu reload hand-off was already consumed by this instance.",
			_RRA_Message(() => MenuReloadReplay_Consume()))
	} finally _PathsFile := IsSet(Saved) ? Saved : unset
}
Test("reload replay: the successor reads where the instance wrote (reload-replay-answers)",
	(*) => _MRR_Run(_RRA_DefaultFile))

_RRA_Fail(*) {
	throw Error("the disk refused")
}

_RRA_ConsumeFailures(Fixture) {
	global _MenuReloadReplayConsumed
	Notify := _MRR_Notify.Bind(Fixture)
	Result := Map()
	Consume(File) {
		_MenuReloadReplayConsumed := false
		return _DRB_Logged(() => Result["paths"] := MenuReloadReplay_Consume(File, Notify))
	}
	Lines := Consume(Fixture.Dir . "\absent.json")
	AssertEqual(0, Fixture.Notices.Length, "no hand-off is the usual start")
	AssertEqual(0, _DRB_Count(Lines, "Reading the menu commands"))
	Checks := [["was consumed by nobody", FSStrictExists, "could not be probed: the disk refused; nothing is replayed."],
		["cannot be deleted", FSDeleteStrict, "could not be consumed: the disk refused; nothing is replayed."]]
	for Check in Checks {
		FileAppend("{}", Fixture.File, "UTF-8-RAW")
		Lines := []
		_MWT_Override(Check[2], _RRA_Fail, () => Lines := Consume(Fixture.File))
		AssertTrue(Result["paths"] is Array, Check[1])
		AssertEqual(0, Result["paths"].Length, Check[1])
		AssertEqual(1, _DRB_Count(Lines, Check[3]), Check[1])
		AssertEqual(A_Index, Fixture.Notices.Length, "the user learns the clicks were lost: " . Check[1])
		FileDelete(Fixture.File)
	}
	FileAppend("{}", Fixture.File, "UTF-8-RAW")
	Lines := Consume(Fixture.File)
	AssertEqual(1, _DRB_Count(Lines, "Reading the menu commands handed over by the previous instance"))
	AssertEqual(1, _DRB_Count(Lines, "is invalid: the document must hold exactly"))
	AssertTrue(Result["paths"] is Array)
	AssertEqual(3, Fixture.Notices.Length)
}
Test("reload replay: a hand-off that cannot be taken is reported and dropped (reload-replay-answers)",
	(*) => _MRR_Run(_RRA_ConsumeFailures))

_RRA_ReplayedCommand(Fixture) {
	global _MenuReloadReplayRoot
	Tray := _MRR_BuildTray(Fixture, "here")
	_MenuReloadReplayRoot := Tray.Root
	Seen := []
	Record(Self, Callback, Args, Attempt, BusyFn, ArmFn, Registration, *) => Seen.Push(Attempt)
	_MWT_Override(MenuCommandRun, Record, () => MenuReloadReplay_Run(["Features", "Toggle"]))
	AssertEqual(1, Seen.Length)
	AssertEqual(0, Seen[1], "a replayed command has its whole retry allowance")
	Lines := _DRB_Logged(() => MenuReloadReplay_Run(["Features", "Gone"], _MRR_Notify.Bind(Fixture)))
	AssertEqual(1, _DRB_Count(Lines, "'Features > Gone' from before the reload matches no single row"))
	Told := []
	_MenuReloadReplayNotifyLost((Message, Options) => Told.Push(Options["title"]))
	AssertEqual(t("menu.reload_replay.lost_title"), Told[1])
}
Test("reload replay: a replay runs as a fresh command and a lost one is titled (reload-replay-answers)",
	(*) => _MRR_Run(_RRA_ReplayedCommand))

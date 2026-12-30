; tests/unit/menu/engine/test_startup_commands_boundaries_behaviour.ahk

; ==============================================================================
; MODULE: Menu Startup Command Boundary Tests
; DESCRIPTION:
; The reason each refusal of menu/engine/startup_commands.ahk gives, and the
; cases at its limits: one handed-over row, the smallest identity, an idle
; lifecycle owner and a canceled one.
; ==============================================================================

#Requires AutoHotkey v2.0

_SCB_WrapperReasons() {
	Callback := (*) => 0
	AssertEqual("Startup-safe menu commands must be callable", _RRA_Message(() => MenuStartupSafeCommand("x")))
	AssertEqual("Early UI commands require their own readiness owner",
		_RRA_Message(() => MenuStartupUiCommand(Callback, "x")))
	Toggle := "Repeatable startup selection requires the declared AI toggle"
	AssertEqual(Toggle, _RRA_Message(() => MenuStartupRepeatableToggleCommand("reload", Callback)))
	AssertEqual(Toggle, _RRA_Message(() => MenuStartupRepeatableToggleCommand(MenuCommand.LLM_TOGGLE, "x")))
}
Test("menu startup: a refused wrapper says what it lacks (menu-startup-boundaries)", _SCB_WrapperReasons)

_SCB_OwnerReasons() {
	global MENU_STARTUP_MAX_PENDING
	Fresh := () => MenuStartupCommands(() => false, (*) => 0)
	AssertEqual("Menu startup admission requires a readiness owner", _RRA_Message(() => MenuStartupCommands("x")))
	AssertEqual("Handed-over menu commands must be an array of row paths",
		_RRA_Message(() => Fresh.Call().AdoptReplay("x")))
	Adopted := Fresh.Call()
	Adopted.AdoptReplay([])
	AssertEqual("Handed-over menu commands were already adopted", _RRA_Message(() => Adopted.AdoptReplay([])))
	Late := Fresh.Call()
	Late.Retain((*) => 0, [])
	AssertEqual("Handed-over menu commands precede every startup selection",
		_RRA_Message(() => Late.AdoptReplay([])))
	Callable := "A startup menu selection requires a callable and arguments"
	AssertEqual(Callable, _RRA_Message(() => Late.Retain("x", [])))
	AssertEqual(Callable, _RRA_Message(() => Late.Retain((*) => 0, "x")))
	AssertEqual("Menu selections cannot be released before input readiness", _RRA_Message(() => Late.NotifyReady()))
	loop MENU_STARTUP_MAX_PENDING - 1
		Late.Retain((*) => 0, [])
	AssertEqual("Startup menu selection capacity was exceeded", _RRA_Message(() => Late.Retain((*) => 0, [])))
	Late.Cancel()
	AssertEqual("Startup menu selection ownership was canceled", _RRA_Message(() => Late.Retain((*) => 0, [])))
	AssertEqual("Canceled startup menu selections cannot be released", _RRA_Message(() => Late.NotifyReady()))
}
Test("menu startup: a refused selection says why (menu-startup-boundaries)", _SCB_OwnerReasons)

_SCB_SingleOwner() {
	global _MenuStartupCommands
	Saved := _MenuStartupCommands
	try {
		_MenuStartupCommands := 5
		AssertEqual("Startup menu command admission already has an owner",
			_RRA_Message(() => MenuStartupCommands_Begin(() => true, [])))
		AssertEqual("Startup menu commands require a valid admission owner",
			_RRA_Message(() => MenuStartupCommands_Defer((*) => 0, [])))
	} finally _MenuStartupCommands := Saved
}
Test("menu startup: a second or damaged admission owner is refused by name (menu-startup-boundaries)",
	_SCB_SingleOwner)

_SCB_OneRow() {
	Owner := MenuStartupCommands(() => true, (*) => 0)
	Lines := _DRB_Logged(() => Owner.AdoptReplay([["only"]]))
	AssertEqual(1, _DRB_Count(Lines, "1 menu command(s) from before the reload retained"),
		"a single handed-over command is said too")
	Owner.Draining := [{ReplayPath: ["draining"]}]
	Owner.Canceled := true
	AssertEqual(0, Owner.TakeForReload().Length, "a canceled owner hands nothing over")
	AssertEqual(1, Owner.Draining.Length)
}
Test("menu startup: one handed-over row is reported, a canceled owner hands none (menu-startup-boundaries)",
	_SCB_OneRow)

_SCB_SmallestIdentity() {
	Owner := MenuStartupCommands(() => false, (*) => 0)
	Toggle := MenuStartupRepeatableToggleCommand(MenuCommand.LLM_TOGGLE, (*) => 0)
	loop 2
		Owner.Retain(Toggle, [], {ItemId: 1, Token: 6})
	AssertEqual(1, Owner.Pending.Length, "item 1 is a row like another")
	loop 2
		Owner.Retain(Toggle, [], {ItemId: 6, Token: 1})
	AssertEqual(2, Owner.Pending.Length, "so is the first registration")
}
Test("menu startup: the first item and the first registration join their repeat (menu-startup-boundaries)",
	_SCB_SmallestIdentity)

_SCB_IdleLifecycle() {
	global _TrayStartupCommands
	Saved := IsSet(_TrayStartupCommands) ? _TrayStartupCommands : false
	Runs := []
	try {
		_TrayStartupCommands := TrayStartupCommands(() => false, (*) => 0, (*) => 0)
		Owner := MenuStartupCommands(() => true, (Fn, Delay) => Fn.Call())
		Owner.Retain((*) => Runs.Push(1), [])
		Lines := _DRB_Logged(() => Owner.NotifyReady())
		AssertEqual(1, Runs.Length, "no lifecycle command waits, so the selection runs")
		AssertEqual(0, _DRB_Count(Lines, "superseded"))
		AssertEqual(0, _DRB_Count(Lines, "Deferred menu command runs"), "it waited for no write")
	} finally _TrayStartupCommands := Saved
}
Test("menu startup: an idle lifecycle owner supersedes nothing (menu-startup-boundaries)", _SCB_IdleLifecycle)

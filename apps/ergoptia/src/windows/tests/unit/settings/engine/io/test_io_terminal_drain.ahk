; tests/unit/settings/engine/io/test_io_terminal_drain.ahk

; ==============================================================================
; MODULE: What an exit owes the configuration
; DESCRIPTION:
; Whether the process may end: which accepted saves it writes first, which it
; may drop, and which make it refuse, with who was asked on the way.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Settles through Bundle: the answer, the log and the collaborators asked, in
; order. Hooks names what another thread does when one of them is asked.
_TITD_Settle(World, Bundle, Hooks := Map()) {
	Told := { answer: "", asked: "", log: "" }
	Note(Name, Count, Args*) {
		Told.asked .= (Told.asked == "" ? "" : ",") . Name
		return Hooks.Has(Name) ? Hooks[Name].Call(Args*) : ""
	}
	Run() {
		Told.answer := _ConfigFullSaveSettleTerminal(Bundle, World.write, _TIOQ_Timer, World.collect)
	}
	Watched := Run
	for Name, Fn in Map("abandon", _ConfigFullSaveAbandonThrough, "drain", _ConfigDrainFullSave,
			"owner", _ConfigWriteLeaseSelectOwner)
		Watched := _TICA_Watch.Bind(Fn, Note.Bind(Name), Watched)
	Told.log := _TIFW_Logged(Watched)
	return Told
}

; Body(World, Bundle) under the terminal bundle of a shutdown.
_TITD_Case(Name, Body) {
	Run(World) {
		Bundle := _ConfigWriteTerminalTryAcquire([World.path])
		AssertTrue(Bundle is Object)
		try Body.Call(World, Bundle)
		finally _ConfigWriteTerminalRelease(Bundle)
	}
	Test("io terminal drain: " . Name, _TISD_With.Bind(Run))
}

_TITD_AssertRefused(Told, Asked, Sentence := "") {
	AssertEqual(0, Told.answer, "the exit must wait")
	AssertEqual(Asked, Told.asked)
	if Sentence != ""
		AssertContains(Told.log, Sentence)
}





; ===================================
; ===================================
; ======= 2/ Owed and dropped =======
; ===================================
; ===================================

_TITD_Mandatory(World, Bundle) {
	Told := _TITD_Settle(World, Bundle)
	AssertEqual(1, Told.answer)
	AssertEqual("owner,drain", Told.asked)
	AssertEqual("cw", World.steps)
	AssertEqual(1, World.state.committed_generation)
	Told := _TITD_Settle(World, Bundle)
	AssertEqual(1, Told.answer)
	AssertEqual("", Told.asked, "with nothing owed, nobody is asked")
}
_TITD_Case("a mandatory save is written before the exit", _TITD_Mandatory)

_TITD_Interruptible(World, Bundle) {
	Seen := []
	Free := Map("drain", (*) => Seen.Push(A_IsCritical))
	AssertEqual(1, _TICA_Critical(() => _TITD_Settle(World, Bundle, Free)).answer)
	AssertEqual(0, Seen[1], "the last write never freezes the input")
}
_TITD_Case("an exit asked by a Critical thread stays interruptible", _TITD_Interruptible)

_TITD_StillPending(World, Bundle) {
	World.write := (*) => (World.steps .= "w", World.state.requested_generation += 1, 1)
	Told := _TITD_Settle(World, Bundle)
	_TITD_AssertRefused(Told, "owner,drain")
	AssertEqual("cw", World.steps)
}
_TITD_Case("a save accepted during the last write is still owed", _TITD_StillPending)

_TITD_Damaged(World, Bundle) {
	_ConfigFullSaveCoordinator(_TIOQ_Fresh()).reload_required := 5
	_TITD_AssertRefused(_TITD_Settle(World, Bundle), "")
}
_TITD_Case("a damaged record lets no exit through", _TITD_Damaged)





; =====================================
; =====================================
; ======= 3/ Path and ownership =======
; =====================================
; =====================================

_TITD_NoOwner(World, Bundle) {
	Told := _TITD_Settle(World, 0)
	_TITD_AssertRefused(Told, "owner", "Terminal full-save drain refused a bundle that did not own config.toml.")
	AssertEqual("", World.steps)
}
_TITD_Case("a shutdown that owns nothing writes nothing", _TITD_NoOwner)

_TITD_Moved(World, Bundle) {
	global ConfigurationFile
	Sentence := "Refusing mandatory terminal full save after the selected configuration path changed."
	Move := (*) => _TISD_Move(World.path)
	Told := _TICA_Watch(_ConfigFullSavePathMatches, Move, () => _TITD_Settle(World, Bundle))
	_TITD_AssertRefused(Told, "", Sentence)
	ConfigurationFile := World.path
	_TITD_AssertRefused(_TITD_Settle(World, Bundle, Map("owner", Move)), "owner", Sentence)
	ConfigurationFile := World.path
	AssertEqual("", World.steps, "neither file is written")
	AssertEqual(1, _TITD_Settle(World, Bundle).answer)
}
_TITD_Case("a configuration that moves during the exit stops it", _TITD_Moved)





; ==================================
; ==================================
; ======= 4/ Retained writes =======
; ==================================
; ==================================

; Two public states that hide a retained write, then the genuine one.
_TITD_Debt(Path) {
	State := _ConfigFullSaveCoordinator(_TIOQ_Fresh())
	AssertEqual(1, _ConfigFullSaveRequest(true, Path))
	_TICA_Debt(Path)
	World := { path: Path, state: State, write: 0, collect: 0, steps: "" }
	Bundle := _ConfigWriteTerminalTryAcquire([Path])
	try {
		_ConfigFullSaveCoordinator(State.Clone())
		_TITD_AssertRefused(_TITD_Settle(World, Bundle), "")
		_ConfigFullSaveCoordinator(_TIOQ_Fresh())
		_TITD_AssertRefused(_TITD_Settle(World, Bundle), "")
		_ConfigFullSaveCoordinator(State)
		State.terminal_required_generation := 0
		_TITD_AssertRefused(_TITD_Settle(World, Bundle), "")
		State.terminal_required_generation := 1
		AssertEqual(1, _TITD_Settle(World, Bundle).answer)
		AssertFalse(_ConfigPublicationHasRecoveryDebt(Path))
	} finally {
		_ConfigFullSaveCoordinator(State)
		_ConfigWriteTerminalRelease(Bundle)
	}
}
Test("io terminal drain: a retained write is settled, never dropped",
	_CFGFS_DurableDebtFixture.Bind(_TITD_Debt))

; tests/unit/diagnostics/engine/field_run/test_startup_smoke_refusals.ahk

; ==============================================================================
; MODULE: Startup Receipt Refusal Tests
; DESCRIPTION:
; Each refusal of a startup receipt names what was missing, and the receipts of a
; released build name its own program.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\platform_child.ahk
#Include %A_LineFile%\..\..\..\..\..\support\core\compiled_child.ahk

_SSM_Identity() {
	PlatformChildExpect("startup_identity.ahk", "identity", "compiled=0 own=1 script=0")
	AssertEqual("compiled=1 own=1 script=1`n", CompiledChildRun("startup_identity.ahk", "identity"))
}
Test("startup receipts: a released build names its own program (startup-identity)", _SSM_Identity)

Test("startup receipts: the observer has ten seconds, looked for every ten milliseconds (startup-await)",
	() => PlatformChildExpect("startup_identity.ahk", "await", "budget 10000", "sleep 10", "budget 10000",
		"The startup observer did not acknowledge readiness before the timeout."))

_SSM_Said(Message, Fn) {
	AssertEqual(Message, _LXO_Message(Fn))
}

; Runs Body in a fresh folder with a ready boot and its own save coordinator.
_SSM_With(Body) {
	Folder := _SSR_Folder(), Saved := _SSR_Boot(), Owner := _ConfigFullSaveCoordinator()
	try Body.Call(Folder)
	finally {
		_ConfigFullSaveCoordinator(Owner)
		_SSR_Restore(Saved)
		DirDelete(Folder, true)
	}
}

_SSM_Ready(Folder) {
	global _SSR_Nonce
	_SSM_Said("Invalid startup smoke nonce.", StartupSmokePublishReady.Bind(Folder, "short", true))
	_SSM_Said("Startup readiness is incomplete or its logs are not durable.",
		StartupSmokePublishReady.Bind(Folder, _SSR_Nonce, false))
	StartupSmokePublishReady(Folder, _SSR_Nonce, true)
	_SSM_Said("The startup readiness receipt could not be created durably.",
		StartupSmokePublishReady.Bind(Folder, _SSR_Nonce, true))
}
Test("startup receipts: a refused readiness is named (startup-ready-refused)", _SSM_With.Bind(_SSM_Ready))

_SSM_Uncommitted := "The startup boot full-save generation is not committed."

_SSM_FullSave(Folder) {
	global _SSR_Nonce, _DriverReady, _SSM_Uncommitted
	Publish := StartupSmokePublishFullSave.Bind(Folder, _SSR_Nonce)
	_SSM_Said("Invalid startup smoke nonce.", StartupSmokePublishFullSave.Bind(Folder, "short"))
	_DriverReady := false
	_SSM_Said("The startup full save requires complete driver readiness.", Publish)
	_DriverReady := true
	for Requested in [0, "1"] {
		_ConfigFullSaveCoordinator(_SSR_Coordinator(1, 1, 1))
		_ConfigFullSaveCoordinator().requested_generation := Requested
		_SSM_Said("The startup probe has no accepted boot full-save generation.", Publish)
	}
	_ConfigFullSaveCoordinator(_SSR_Coordinator(3, 3, 2))
	_SSM_Said(_SSM_Uncommitted, Publish)
	_ConfigFullSaveCoordinator(_SSR_Coordinator(1, 1, 1))
	Publish()
	_SSM_Said("The startup full-save receipt could not be created durably.", Publish)
}
Test("startup receipts: a refused full save is named (startup-full-save-refused)", _SSM_With.Bind(_SSM_FullSave))

; The pending boot generation is drained once, and what the drain left is judged.
_SSM_Drained(Folder) {
	global _SSR_Nonce, _SSM_Uncommitted, CONFIG_SAVE_OK
	Publish := StartupSmokePublishFullSave.Bind(Folder, _SSR_Nonce)
	Drains := 0
	Drain(Result, Requested, Committed, Settled, *) {
		Drains += 1
		State := _ConfigFullSaveCoordinator()
		State.requested_generation := Requested, State.committed_generation := Committed
		State.settled_generation := Settled
		return Result
	}
	Run(Result, After*) {
		_ConfigFullSaveCoordinator(_SSR_Coordinator(3, 2, 2))
		return _LXO_With(_ConfigDrainFullSave, Drain.Bind(Result, After*), Publish)
	}
	Unacknowledged := "The startup full save did not acknowledge its existing boot generation."
	_SSM_Said(Unacknowledged, () => Run(CONFIG_SAVE_OK + 1, 3, 3, 3))
	_SSM_Said(Unacknowledged, () => Run(String(CONFIG_SAVE_OK), 3, 3, 3))
	for After in [[2, 3, 3], ["3", 3, 3], [4, 3, 4], [4, 4, 3], [3, "3", 3], [3, 3, "3"]]
		_SSM_Said(_SSM_Uncommitted, Run.Bind(CONFIG_SAVE_OK, After*))
	_LXO_With(_ConfigFullSaveHasPending, (*) => true,
		() => _SSM_Said(_SSM_Uncommitted, Run.Bind(CONFIG_SAVE_OK, 3, 3, 3)))
	_LXO_With(_ConfigFullSaveHasPending, (*) => false,
		() => _SSM_Said(_SSM_Uncommitted, Run.Bind(CONFIG_SAVE_OK, 4, 4, 3)))
	Path := Run(CONFIG_SAVE_OK, 4, 5, 6)
	AssertContains(FSReadUtf8Exact(Path), '"requested":4,"committed":5,"settled":6')
	AssertEqual(11, Drains)
}
Test("startup receipts: a pending boot generation is saved before its receipt (startup-full-save-drain)",
	_SSM_With.Bind(_SSM_Drained))

; A released build's receipts, and a coordinator that notes who may interrupt its reader.
_SSM_Released(Folder) {
	global _SSR_Nonce
	Loose := 0
	Read(Value, *) {
		Loose += A_IsCritical ? 0 : 1
		return Value
	}
	State := {}
	for Name in ["requested_generation", "committed_generation", "settled_generation"]
		State.DefineProp(Name, { Get: Read.Bind(1) })
	Built := (*) => { pid: 5, executable: "D:\a.exe", compiled: true }
	Publish := () => [StartupSmokePublishReady(Folder, _SSR_Nonce, true), StartupSmokePublishFullSave(Folder, _SSR_Nonce)]
	PreviousCritical := Critical("Off")
	try Paths := _LXO_With(_ConfigFullSaveHasPending, (*) => false, () => _LXO_With(_ConfigFullSaveCoordinator,
		(*) => State, () => _LXO_With(_StartupSmokeRuntimeIdentity, Built, Publish)))
	finally Critical(PreviousCritical)
	for Path in Paths
		AssertContains(FSReadUtf8Exact(Path), '"pid":5,"executable":"D:\\a.exe","compiled":true,')
	AssertEqual(0, Loose, "the generations are read together")
}
Test("startup receipts: a released build says so, over one state of its saves (startup-released)",
	_SSM_With.Bind(_SSM_Released))

_SSM_Await(Folder) {
	global _SSR_Nonce
	_SSM_Said("Invalid startup smoke nonce.", StartupSmokeAwaitObserver.Bind(Folder, "short"))
	Started := A_TickCount
	_SSM_Said("The startup observer did not acknowledge readiness before the timeout.",
		StartupSmokeAwaitObserver.Bind(Folder, _SSR_Nonce, 80, 1))
	AssertTrue(A_TickCount - Started >= 80, "the whole wait is given")
	FileAppend("another run", Folder . "\ack.txt", "UTF-8-RAW")
	_SSM_Said("The startup observer acknowledgment belongs to another run.",
		StartupSmokeAwaitObserver.Bind(Folder, _SSR_Nonce))
}
Test("startup receipts: a missing or foreign observer is named (startup-observer-refused)", _SSM_With.Bind(_SSM_Await))

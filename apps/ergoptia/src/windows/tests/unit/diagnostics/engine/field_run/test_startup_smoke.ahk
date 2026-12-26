; tests/unit/diagnostics/engine/field_run/test_startup_smoke.ahk

; ==============================================================================
; MODULE: Startup Receipt Tests (Windows)
; DESCRIPTION:
; The receipts an isolated startup probe publishes: exact content, and nothing
; before readiness.
; ==============================================================================

#Requires AutoHotkey v2.0

_SSR_Folder() {
	Folder := A_Temp . "\startup_receipts_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Folder)
	return Folder
}

global _SSR_Nonce := "0123456789abcdef0123456789abcdef"

; Sets the boot state a receipt requires; returns what to restore.
_SSR_Boot(Ready := true, Menu := true, Phase := "ready") {
	global _DriverReady, _DriverMenuReady, _DriverBootPhase
	Saved := [IsSet(_DriverReady) ? _DriverReady : unset, IsSet(_DriverMenuReady) ? _DriverMenuReady : unset,
		IsSet(_DriverBootPhase) ? _DriverBootPhase : unset]
	_DriverReady := Ready, _DriverMenuReady := Menu, _DriverBootPhase := Phase
	return Saved
}

_SSR_Restore(Saved) {
	global _DriverReady, _DriverMenuReady, _DriverBootPhase
	_DriverReady := Saved.Has(1) ? Saved[1] : unset
	_DriverMenuReady := Saved.Has(2) ? Saved[2] : unset
	_DriverBootPhase := Saved.Has(3) ? Saved[3] : unset
}

_SSR_Head() {
	global _SSR_Nonce, BUNDLE_COMMIT
	return '{"schema_version":1,"nonce":"' . _SSR_Nonce . '","pid":' . ProcessExist() . ',"executable":'
		. JsonStringLiteral(A_AhkPath) . ',"compiled":false,"build_commit":' . JsonStringLiteral(BUNDLE_COMMIT)
		. ',"bundle_identity":' . JsonStringLiteral(_Bundle_BuildMarker())
}

_SSR_Ready() {
	global _SSR_Nonce
	Folder := _SSR_Folder()
	Saved := _SSR_Boot()
	try {
		Identity := _StartupSmokeRuntimeIdentity()
		AssertEqual(ProcessExist(), Identity.pid)
		AssertEqual(A_AhkPath, Identity.executable, "a source run names the interpreter")
		AssertFalse(Identity.compiled)
		Path := StartupSmokePublishReady(Folder, _SSR_Nonce, true)
		AssertEqual(Folder . "\ready.json", Path)
		AssertEqual(_SSR_Head() . ',"phase":"ready","driver_ready":true,"menu_ready":true,"logs_flushed":true}' . "`n",
			FSReadUtf8Exact(Path))
		AssertThrows(() => StartupSmokePublishReady(Folder, _SSR_Nonce, true), "a receipt is never overwritten")
	} finally {
		_SSR_Restore(Saved)
		DirDelete(Folder, true)
	}
}
Test("startup receipts: readiness names the booted process exactly", _SSR_Ready)

_SSR_ReadyRefused() {
	global _SSR_Nonce
	Folder := _SSR_Folder()
	try {
		for Bad in ["", SubStr(_SSR_Nonce, 2), _SSR_Nonce . "0", StrUpper(_SSR_Nonce), "g" . SubStr(_SSR_Nonce, 2)]
			AssertThrows(StartupSmokePublishReady.Bind(Folder, Bad, true), "nonce " . Bad)
		for State in [[false, true, "ready", true], [true, false, "ready", true], [true, true, "boot", true],
				[true, true, "ready", false]] {
			Saved := _SSR_Boot(State[1], State[2], State[3])
			try
				AssertThrows(StartupSmokePublishReady.Bind(Folder, _SSR_Nonce, State[4]), "incomplete " . A_Index)
			finally
				_SSR_Restore(Saved)
		}
		AssertFalse(FileExist(Folder . "\ready.json"), "nothing was written")
	} finally
		DirDelete(Folder, true)
}
Test("startup receipts: nothing is published before the whole startup contract holds", _SSR_ReadyRefused)

_SSR_Coordinator(Requested, Committed, Settled) {
	return {requested_generation: Requested, committed_generation: Committed, settled_generation: Settled,
		terminal_required_generation: 0, bound_path: "", bound_path_key: "", reload_required: 0, timer_armed: 0,
		reported_failure_generation: 0}
}

_SSR_FullSave() {
	global _SSR_Nonce
	Folder := _SSR_Folder()
	Saved := _SSR_Boot()
	Owner := _ConfigFullSaveCoordinator()
	try {
		_ConfigFullSaveCoordinator(_SSR_Coordinator(3, 4, 5))
		Path := StartupSmokePublishFullSave(Folder, _SSR_Nonce)
		AssertEqual(Folder . "\full-save.json", Path)
		AssertEqual(_SSR_Head() . ',"requested":3,"committed":4,"settled":5,"pending":false}' . "`n",
			FSReadUtf8Exact(Path))
		AssertThrows(() => StartupSmokePublishFullSave(Folder, _SSR_Nonce), "a receipt is never overwritten")
		FileDelete(Path)
		for Generations in [[0, 0, 0], [3, 3, 2]] {
			_ConfigFullSaveCoordinator(_SSR_Coordinator(Generations*))
			AssertThrows(() => StartupSmokePublishFullSave(Folder, _SSR_Nonce), "generations " . A_Index)
		}
		_ConfigFullSaveCoordinator(_SSR_Coordinator(1, 1, 1))
		AssertContains(FSReadUtf8Exact(StartupSmokePublishFullSave(Folder, _SSR_Nonce)), '"requested":1,"committed":1')
		FileDelete(Path)
		for Bad in ["", "g" . SubStr(_SSR_Nonce, 2)]
			AssertThrows(StartupSmokePublishFullSave.Bind(Folder, Bad), "nonce")
		for State in [[false, true, "ready"], [true, false, "ready"], [true, true, "boot"]] {
			Inner := _SSR_Boot(State*)
			try
				AssertThrows(StartupSmokePublishFullSave.Bind(Folder, _SSR_Nonce), "incomplete " . A_Index)
			finally
				_SSR_Restore(Inner)
		}
		AssertFalse(FileExist(Path))
	} finally {
		_ConfigFullSaveCoordinator(Owner)
		_SSR_Restore(Saved)
		DirDelete(Folder, true)
	}
}
Test("startup receipts: the full-save receipt needs a committed boot generation", _SSR_FullSave)

_SSR_Await() {
	global _SSR_Nonce
	Folder := _SSR_Folder()
	Ack := Folder . "\ack.txt"
	Publish := () => FileAppend(_SSR_Nonce, Ack, "UTF-8-RAW")
	try {
		AssertThrows(() => StartupSmokeAwaitObserver(Folder, "short"), "nonce")
		AssertThrows(() => StartupSmokeAwaitObserver(Folder, _SSR_Nonce, 0, 1), "no observer")
		SetTimer(Publish, -60)
		AssertTrue(StartupSmokeAwaitObserver(Folder, _SSR_Nonce, 5000, 10), "it waits for the observer")
		AssertTrue(StartupSmokeAwaitObserver(Folder, _SSR_Nonce, 0, 1), "a published ack beats the deadline")
		AssertThrows(() => StartupSmokeAwaitObserver(Folder, "ffffffffffffffffffffffffffffffff", 0, 1),
			"another run's ack")
	} finally {
		SetTimer(Publish, 0)
		DirDelete(Folder, true)
	}
}
Test("startup receipts: the observer's acknowledgment must be this run's", _SSR_Await)

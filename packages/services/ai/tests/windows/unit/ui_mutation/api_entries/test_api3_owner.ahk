; tests/unit/ai/ui_mutation/test_api3_owner.ahk

; ==============================================================================
; MODULE: API Entries Mutation Tests: Private Source Owner
; DESCRIPTION:
; Shutdown attempts, receipt lifetime, the owner's ports, its Critical and pause
; scopes, and each condition that admits a source operation.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Shutdown Attempts =========
; =====================================
; =====================================

; Runs Body(State) on the live shutdown state, then puts back its counters.
_API3_WithShutdownState(Body) {
	State := _LLM_Menu_ApiPrivateLifecycleState()
	Saved := State.Clone()
	try Body.Call(State)
	finally {
		if State.HasOwnProp("__Item")
			State.DeleteProp("__Item")
		State["generation"] := Saved["generation"], State["attempt"] := Saved["attempt"]
	}
}

_API3_ShutdownCounters(State) {
	AssertTrue(_LLM_Menu_ApiPrivateLifecycleState() == State, "one state is shared by every caller")
	State["generation"] := 0, State["attempt"] := 0
	AssertEqual(1, LLM_Menu_ApiPrivateBeginShutdown(), "the first attempt is 1")
	AssertEqual(1, State["generation"])
	AssertEqual(1, State["attempt"])
	AssertEqual(true, LLM_Menu_ApiPrivateRefuseShutdown(1), "the first attempt can be refused")
	AssertEqual(2, State["generation"], "a refusal revokes the receipts of the attempt too")
	AssertEqual(0, State["attempt"], "no attempt is left")
	AssertEqual(3, LLM_Menu_ApiPrivateBeginShutdown())
	AssertEqual(4, LLM_Menu_ApiPrivateBeginShutdown())
	for Wrong in [3, 5, 4.0, "4", 0, -4, {}] {
		AssertEqual(false, LLM_Menu_ApiPrivateRefuseShutdown(Wrong), "only the exact live attempt is refused")
		AssertEqual(4, State["generation"], "a wrong refusal changes nothing")
		AssertEqual(4, State["attempt"])
	}
	AssertEqual(true, LLM_Menu_ApiPrivateRefuseShutdown(4))
	AssertEqual(false, LLM_Menu_ApiPrivateRefuseShutdown(0), "no attempt is live, and 0 does not name one")
	AssertEqual(5, State["generation"])
	State["attempt"] := -1
	AssertEqual(false, LLM_Menu_ApiPrivateRefuseShutdown(-1), "an attempt is positive")
	AssertEqual(-1, State["attempt"])
}
Test("api3 owner: shutdown attempts count up and only the live one is refused",
	(*) => _API3_WithShutdownState(_API3_ShutdownCounters))

; Reads and writes of the state must happen under Critical: a menu thread
; between two of them would hand out one attempt twice.
_API3_ShutdownCritical(State) {
	State["generation"] := 20, State["attempt"] := 0
	Levels := []
	Read := (This, Key) => (Levels.Push(A_IsCritical), Map.Prototype.Get.Call(This, Key))
	Write := (This, Value, Key) => (Levels.Push(A_IsCritical), Map.Prototype.Set.Call(This, Key, Value))
	Prior := Critical("Off")
	try {
		State.DefineProp("__Item", { Get: Read, Set: Write })
		Attempt := LLM_Menu_ApiPrivateBeginShutdown()
		AssertEqual(0, A_IsCritical, "beginning leaves no Critical behind")
		Begun := Levels.Length
		AssertTrue(Begun >= 4, "the state was observed while beginning")
		AssertEqual(true, LLM_Menu_ApiPrivateRefuseShutdown(Attempt))
		AssertEqual(0, A_IsCritical, "refusing leaves no Critical behind")
		AssertTrue(Levels.Length > Begun, "the state was observed while refusing")
		AssertEqual(false, LLM_Menu_ApiPrivateRefuseShutdown(Attempt))
		AssertEqual(0, A_IsCritical, "a wrong refusal leaves no Critical behind")
		for Level in Levels
			AssertTrue(Level > 0, "every read and write of the state is under Critical")
		Critical(17)
		Attempt := LLM_Menu_ApiPrivateBeginShutdown()
		AssertEqual(17, A_IsCritical, "beginning gives back the caller's Critical")
		LLM_Menu_ApiPrivateRefuseShutdown(Attempt)
		AssertEqual(17, A_IsCritical, "refusing gives back the caller's Critical")
	} finally Critical(Prior)
}
Test("api3 owner: shutdown counters change under Critical and give it back",
	(*) => _API3_WithShutdownState(_API3_ShutdownCritical))





; ===================================
; ===================================
; ======= 2/ Receipt Lifetime =======
; ===================================
; ===================================

_API3_ReceiptLifetime() {
	Records := _LLM_Menu_ApiPrivateSourceReceipts()
	AssertTrue(Records == _LLM_Menu_ApiPrivateSourceReceipts(), "one registry holds the private records")
	for Kind in [LLM_Menu_ApiPrivateSourceReceipt, LLM_Menu_ApiPrivateCandidateReceipt] {
		Before := Records.Count
		Kept := Kind(), Dropped := Kind()
		KeptKey := ObjPtr(Kept), DroppedKey := ObjPtr(Dropped)
		Records[KeptKey] := "kept", Records[DroppedKey] := "dropped"
		Dropped := 0
		AssertFalse(Records.Has(DroppedKey), "a dropped receipt takes its private record away")
		AssertEqual("kept", Records[KeptKey], "another receipt keeps its own")
		Kept.__Delete()
		AssertFalse(Records.Has(KeptKey))
		Kept.__Delete()
		AssertEqual(Before, Records.Count, "a receipt without record ends quietly")
		Kept := 0
	}
}
Test("api3 owner: a receipt's private record ends with it", _API3_ReceiptLifetime)





; ==================================
; ==================================
; ======= 3/ Owner And Ports =======
; ==================================
; ==================================

_API3_OwnerState() {
	for Wrong in ["text", 5, []]
		_LSER_ExpectedRefusal(ObjBindMethod(LLM_Menu_ApiPrivateSourceOwner, "Call", Wrong), "TypeError", "Private API ownership requires a native options Map.")
	Bare := LLM_Menu_ApiPrivateSourceOwner()
	AssertTrue(Bare.Options is Map)
	AssertEqual(0, Bare.Options.Count, "no options is an empty set of options")
	AssertTrue(Bare.Port == ConfigTransitionProductionPort(), "the production files are the default")
	AssertEqual(0, Bare.Bundle)
	AssertEqual(0, Bare.BoundReceipt)
	AssertEqual(false, Bare.Writing)
	AssertEqual(false, Bare.SweepAdmission)
	AssertEqual(false, Bare.PausedRead)
	AssertEqual(0, Bare.RegistryProof.registry)
	AssertEqual(0, Bare.RegistryProof.shadow)
	Port := ConfigTransitionProductionPort().Clone(), Options := Map("port", Port)
	Owner := LLM_Menu_ApiPrivateSourceOwner(Options)
	AssertTrue(Owner.Port == Port, "the given port is used")
	Options["port"] := 0
	AssertTrue(Owner.Options["port"] == Port, "the owner keeps its own copy of the options")
}
Test("api3 owner: construction takes a Map of options and starts idle", _API3_OwnerState)

_API3_OwnerPorts(World) {
	Ports := World.Owner.Ports()
	AssertEqual(8, Ports.Count)
	Receipt := Ports["capture_source"].Call()
	AssertTrue(Receipt is LLM_Menu_ApiPrivateSourceReceipt, "capture_source captures")
	AssertEqual(true, Ports["source_current"].Call(Receipt))
	AssertEqual(false, Ports["source_current"].Call(LLM_Menu_ApiPrivateSourceReceipt()))
	AssertEqual("native-active", Ports["entry"].Call("lmstudio")["Id"])
	AssertEqual("native-active", Ports["entry_bound"].Call("lmstudio", Receipt)["Id"])
	AssertEqual("native-active", Ports["entries_bound"].Call(["lmstudio"], Receipt)["entries"]["lmstudio"]["Id"])
	AssertEqual("lmstudio", Ports["views_bound"].Call(Receipt, ["lmstudio"])["order"][1])
	AssertEqual(true, Ports["admit"].Call())
	World.Receipt := Receipt
	Saved := Ports["apply"].Call("lmstudio", World.Fields(), Receipt, ObjBindMethod(World, "Admission"), true)
	AssertTrue(Saved is Map, "apply writes")
	AssertEqual("native-active", Saved["entry_id"])
	AssertEqual(true, Saved["saved"])
	AssertEqual(true, Saved["selected"])
}
Test("api3 owner: each port reaches its own operation", (*) => _LSP_WithWorld(_API3_OwnerPorts))

; Calls Callback and says whether it threw.
_API3_Threw(Callback) {
	try Callback.Call()
	catch
		return true
	return false
}

; A pause between a capture and a read does not retire what the local server
; owner reads; everything that can write keeps the fence.
_API3_PausedPorts(World) {
	Receipt := World.Capture(), Owner := World.Owner, Ports := Owner.Ports()
	Paused := A_IsSuspended
	try {
		Suspend(true)
		AssertEqual(false, Owner.Current(Receipt), "a pause retires an ordinary receipt")
		AssertEqual(true, Ports["source_current"].Call(Receipt))
		AssertEqual("native-active", Ports["entry_bound"].Call("lmstudio", Receipt)["Id"])
		AssertTrue(Ports["entries_bound"].Call(["lmstudio"], Receipt) is Map)
		AssertTrue(Ports["views_bound"].Call(Receipt, ["lmstudio"]) is Map)
		AssertEqual(false, Owner.PausedRead, "a paused read ends with its call")
		AssertEqual(false, Owner.SweepAdmission, "a sweep's admission ends with its call")
		AssertEqual(false, Owner.Current(Receipt), "the ordinary fence is back")
		AssertTrue(_API3_Threw(() => Ports["entries_bound"].Call([], Receipt)))
		AssertEqual(false, Owner.PausedRead, "a refused read ends too")
		AssertEqual(false, Ports["apply"].Call("lmstudio", World.Fields(), Receipt, ObjBindMethod(World, "Admission"), true),
			"a write keeps the pause fence")
		World.AssertUnchanged()
		During := Owner.Capture()
		AssertTrue(During is LLM_Menu_ApiPrivateSourceReceipt, "a capture made while paused is admitted")
		AssertEqual(true, Owner.Current(During))
		Suspend(false)
		AssertEqual(false, Owner.Current(During), "the resume retires a paused capture")
		AssertEqual(true, Owner.Current(Receipt), "the first capture was made unpaused")
	} finally Suspend(Paused)
}
Test("api3 owner: the local server's reads cross a pause, its writes do not",
	(*) => _LSP_WithWorld(_API3_PausedPorts))

; The scopes nest: an inner call restores what the outer one set.
_API3_NestedScopes() {
	Owner := LLM_Menu_ApiPrivateSourceOwner()
	Seen := []
	Operation := (*) => (Seen.Push([Owner.SweepAdmission, Owner.PausedRead]), "result")
	AssertEqual("result", Owner._WithSweepAdmission(Operation), "the operation's answer comes back")
	AssertEqual(true, Seen[1][1])
	AssertEqual(true, Seen[1][2])
	AssertEqual(false, Owner.SweepAdmission)
	AssertEqual(false, Owner.PausedRead)
	Outer := (*) => (Owner._WithSweepAdmission(Operation), Operation.Call())
	Owner._WithSweepAdmission(Outer)
	AssertEqual(true, Seen[3][1], "the outer sweep is still open after an inner one")
	AssertEqual(true, Seen[3][2], "the outer paused read is still open after an inner one")
	AssertTrue(_API3_Threw(() => Owner._WithSweepAdmission((*) => _LSP_RaisePrivateError())))
	AssertEqual(false, Owner.SweepAdmission, "a failed operation closes the sweep")
	AssertEqual(false, Owner.PausedRead)
	Owner.DefineProp("Echo", { Call: (This, Args*) => Args })
	Echoed := Owner._PausedReadPort("Echo", "one", "two")
	AssertEqual(2, Echoed.Length, "a port hands its arguments on")
	AssertEqual("two", Echoed[2])
}
Test("api3 owner: sweep and paused-read scopes nest and always close", _API3_NestedScopes)

; Every public operation leaves Critical while it reads files, then gives the
; caller's level back, and hands its arguments and answer through unchanged.
_API3_CriticalWrappers() {
	Owner := LLM_Menu_ApiPrivateSourceOwner()
	Cases := [["Admit", "_AdmitNonCritical", 0], ["Capture", "_CaptureNonCritical", 0], ["Current", "_CurrentNonCritical", 1],
		["Entry", "_EntryNonCritical", 1], ["EntryBound", "_EntryBoundNonCritical", 2], ["Apply", "_ApplyNonCritical", 5],
		["CaptureCandidate", "_CaptureCandidateNonCritical", 4], ["CandidateCurrent", "_CandidateCurrentNonCritical", 1],
		["CandidateAdmitted", "_CandidateAdmittedNonCritical", 2], ["PublishCandidate", "_PublishCandidateNonCritical", 4]]
	Prior := Critical("Off")
	try {
		for Row in Cases {
			Seen := Map(), Args := []
			loop Row[3]
				Args.Push("argument-" . A_Index)
			Owner.DefineProp(Row[2], { Call: _API3_RecordWrapped.Bind(Seen) })
			for Level in [0, 17] {
				Critical(Level ? Level : "Off")
				Answer := Owner.%Row[1]%(Args*)
				Restored := A_IsCritical
				Critical("Off")
				AssertEqual("answer", Answer, Row[1] . " hands the answer back")
				AssertEqual(Level, Restored, Row[1] . " restores the caller's Critical")
				AssertEqual(0, Seen["critical"], Row[1] . " works outside Critical")
				AssertEqual(Row[3], Seen["args"].Length, Row[1] . " hands every argument on")
				for Index, Value in Args
					AssertEqual(Value, Seen["args"][Index], Row[1] . " keeps the order of its arguments")
			}
		}
		for Row in [["EntriesBound", [["lmstudio"], "receipt"]], ["ViewsBound", ["receipt", ["lmstudio"]]]] {
			Seen := Map()
			Owner.DefineProp("_Held", { Call: _API3_RecordHeld.Bind(Seen) })
			for Level in [0, 17] {
				Critical(Level ? Level : "Off")
				Answer := Owner.%Row[1]%(Row[2]*)
				Restored := A_IsCritical
				Critical("Off")
				AssertEqual(false, Answer, Row[1] . " refuses a receipt it does not hold")
				AssertEqual(Level, Restored, Row[1] . " restores the caller's Critical")
				AssertEqual(0, Seen["critical"], Row[1] . " works outside Critical")
				AssertEqual("receipt", Seen["receipt"])
			}
		}
	} finally Critical(Prior)
}
Test("api3 owner: operations read files outside Critical and give it back", _API3_CriticalWrappers)

_API3_RecordWrapped(Seen, Owner, Args*) {
	Seen["critical"] := A_IsCritical, Seen["args"] := Args
	return "answer"
}

_API3_RecordHeld(Seen, Owner, Receipt) {
	Seen["critical"] := A_IsCritical, Seen["receipt"] := Receipt
	return false
}





; ============================
; ============================
; ======= 4/ Admission =======
; ============================
; ============================

_API3_AdmissionFences(World) {
	global _LLM_Menu_Loaded, _LifecycleLatestTransition, _ReloadTerminalHandoff, _ConfigBootReadFailed
	Owner := World.Owner
	SavedBoot := _ConfigBootReadFailed, SavedHandoff := _ReloadTerminalHandoff
	AssertEqual(true, Owner.Admit(), "the fixture is admitted")
	try {
		_LLM_Menu_Loaded := false
		AssertEqual(false, Owner.Admit(), "a menu not loaded is refused")
		_LLM_Menu_Loaded := unset
		AssertEqual(false, Owner.Admit(), "a menu never initialized is refused")
		_LLM_Menu_Loaded := true
		_ConfigBootReadFailed := true
		AssertEqual(false, Owner.Admit(), "a configuration not read at boot is refused")
		_ConfigBootReadFailed := SavedBoot
		_LifecycleLatestTransition := { finished: false }
		AssertEqual(false, Owner.Admit(), "an unfinished transition is refused")
		_LifecycleLatestTransition := { finished: true }
		AssertEqual(true, Owner.Admit(), "a finished transition is admitted")
		_LifecycleLatestTransition := unset
		AssertEqual(true, Owner.Admit(), "no transition at all is admitted")
		_LifecycleLatestTransition := 0
		_ReloadTerminalHandoff := Map("state", "armed")
		AssertEqual(false, Owner.Admit(), "a reload under way is refused")
		_ReloadTerminalHandoff := Map("state", "cancel_failed")
		AssertEqual(true, Owner.Admit(), "a reload that ended without successor is admitted")
		_ReloadTerminalHandoff := SavedHandoff
		Attempt := LLM_Menu_ApiPrivateBeginShutdown()
		AssertEqual(false, Owner.Admit(), "a shutdown under way is refused")
		AssertEqual(true, LLM_Menu_ApiPrivateRefuseShutdown(Attempt))
		Token := _ConfigWriteLeaseTryAcquire(World.ConfigPath)
		AssertTrue(Token is Object)
		try AssertEqual(false, Owner.Admit(), "another writer is refused")
		finally _ConfigWriteLeaseRelease(Token)
		AssertEqual(true, Owner.Admit(), "every fence is lifted again")
	} finally {
		_LLM_Menu_Loaded := true, _LifecycleLatestTransition := 0
		_ReloadTerminalHandoff := SavedHandoff, _ConfigBootReadFailed := SavedBoot
	}
}
Test("api3 owner: each lifecycle fence refuses a source operation alone",
	(*) => _LSP_WithWorld(_API3_AdmissionFences))

; While a terminal write lease stands, only the owner bound to it goes on, and
; only when that lease covers both private files.
_API3_AdmissionBundle(World) {
	Owner := World.Owner
	Cases := [[[World.ConfigPath, World.ApiPath], true, "both files"], [[World.ConfigPath], false, "the configuration only"],
		[[World.ApiPath], false, "the API entries only"]]
	for Row in Cases {
		Bundle := _ConfigWriteTerminalTryAcquire(Row[1])
		AssertTrue(Bundle is Object)
		try {
			AssertEqual(false, Owner.Admit(), "a foreign lease over " . Row[3])
			Owner.Bundle := Bundle
			AssertEqual(Row[2], Owner.Admit(), "the owner's lease over " . Row[3])
			Owner.Bundle := { tokens: [] }
			AssertEqual(false, Owner.Admit(), "another lease than the owner's over " . Row[3])
		} finally {
			Owner.Bundle := 0
			_ConfigWriteTerminalRelease(Bundle)
		}
	}
	AssertEqual(true, Owner.Admit())
}
Test("api3 owner: a terminal lease admits only its owner over both files",
	(*) => _LSP_WithWorld(_API3_AdmissionBundle))

; A sweep reuses its last registry comparison; a bound owner never does.
_API3_AdmissionProof(World) {
	global ConfigMigrateRegistryDeepCompares
	Owner := World.Owner
	AssertEqual(true, Owner.Admit())
	Before := ConfigMigrateRegistryDeepCompares
	AssertEqual(true, Owner.SweepAdmit())
	AssertEqual(Before, ConfigMigrateRegistryDeepCompares, "a sweep reuses the last comparison")
	World.Capture()
	Before := ConfigMigrateRegistryDeepCompares
	AssertEqual(true, Owner.SweepCurrent(World.Receipt))
	AssertEqual(Before, ConfigMigrateRegistryDeepCompares, "a sweep's recheck reuses it too")
	Bundle := _ConfigWriteTerminalTryAcquire([World.ConfigPath, World.ApiPath])
	try {
		Owner.Bundle := Bundle
		AssertEqual(true, Owner.SweepAdmit())
		AssertTrue(ConfigMigrateRegistryDeepCompares > Before, "a bound owner compares again even in a sweep")
	} finally {
		Owner.Bundle := 0
		_ConfigWriteTerminalRelease(Bundle)
	}
	Owner.RegistryProof.registry := "stale", Owner.RegistryProof.shadow := "stale"
	Before := ConfigMigrateRegistryDeepCompares
	AssertEqual(true, Owner.Admit())
	AssertTrue(ConfigMigrateRegistryDeepCompares > Before, "a full admission drops the proof first")
}
Test("api3 owner: only an unbound sweep reuses the registry comparison",
	(*) => _LSP_WithWorld(_API3_AdmissionProof))

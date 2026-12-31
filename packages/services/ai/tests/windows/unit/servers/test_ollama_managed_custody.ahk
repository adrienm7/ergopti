; tests/unit/ai/servers/test_ollama_managed_custody.ahk

; ==============================================================================
; MODULE: Managed Ollama Custody Tests
; DESCRIPTION:
; Proves what the managed Ollama flow still owns and when it lets go: file
; receipts and private cleanup debts, the runtime receipt, and a cancellation
; with each owner outstanding.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ File receipts =======
; ================================
; ================================

_NBC_Terminal(Stdout, ExitCode := 0) {
	return Map("exit", ExitCode, "stdout", Stdout, "exit_observed", true, "output_observed", true)
}

_NBC_ReceiptAdoption(Rig) {
	Request := Map("TicketId", "t1")
	Flow := Rig.Flow
	AssertEqual(true, Flow._Physical("download", Request, Map("kind", "undispatched", "dispatched", false)), "nothing ran, nothing to adopt")
	AssertEqual(0, Flow.LastReceipt)
	for Terminal in [Map("kind", "undispatched"), Map("kind", "undispatched", "dispatched", true), Map("dispatched", false),
			Map("kind", "native_quiescence", "dispatched", false)]
		AssertEqual(false, Flow._Physical("download", Request, Terminal), "unproved ending " . A_Index)
	Good := '{"ok":true,"ticket":"t1","phase":"downloaded"}'
	for Name in ["exit_observed", "output_observed"] {
		for Value in [false, "1", 2] {
			Terminal := _NBC_Terminal(Good)
			Terminal[Name] := Value
			AssertEqual(false, Flow._Physical("download", Request, Terminal), Name . " " . A_Index)
		}
		Terminal := _NBC_Terminal(Good)
		Terminal.Delete(Name)
		AssertEqual(false, Flow._Physical("download", Request, Terminal), "without " . Name)
	}
	for Text in ['{"ok":"1","ticket":"t1"}', '{"ok":2,"ticket":"t1"}', '{"ticket":"t1"}', '[1]', '{"ok":true,"ticket":"t2"}', '{"ok":true}']
		AssertEqual(false, Flow._Physical("download", Request, _NBC_Terminal(Text)), "receipt " . Text)
	AssertEqual(0, Flow.LastReceipt, "no refused receipt is kept")
	AssertEqual(0, Rig.Logged("file_receipt", "ERROR"))
	AssertEqual(false, Flow._Physical("download", Request, _NBC_Terminal("not json")))
	AssertEqual(1, Rig.Logged("Managed file_receipt failed:", "ERROR"), "an unreadable receipt is logged")
	; Progress lines come first, the receipt last; the line ends are the console's.
	Flow.CleanupRunning := true
	AssertEqual(true, Flow._Physical("download", Request, _NBC_Terminal('{"phase":"transfer"}' . "`r`n" . Good)))
	AssertEqual("downloaded", Flow.LastReceipt["phase"])
	AssertEqual(false, Flow.CleanupRunning)
	AssertEqual(true, Flow._Physical("download", Request, _NBC_Terminal('{"ok":false,"ticket":"t1"}', 1)), "a refusal is a receipt too")
	AssertEqual(false, Flow.LastReceipt["ok"])
	AssertEqual(true, Flow._Physical("inspect", Map(), _NBC_Terminal('{"ok":true,"ticket":"other"}')), "an inspection owns no ticket")
	AssertEqual(0, Flow.Debts.Count, "none of these left private files")
}
Test("managed custody: only an observed and exact receipt is adopted", _NBF_With.Bind(_NBC_ReceiptAdoption))

_NBC_SilentHelper(Rig) {
	Unwritten := _NBC_Terminal("")
	Unwritten.Delete("stdout")
	Expected := Refusal(_NBC_Terminal(""))
	AssertTrue(Expected != "", "a helper that wrote nothing is logged")
	AssertEqual(Expected, Refusal(Unwritten), "an ending without its output reads the same")
	Refusal(Terminal) {
		global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		Rig.Lines.Length := 0
		AssertEqual(false, Rig.Flow._Physical("inspect", Map(), Terminal))
		for Line in Rig.Lines
			if At := InStr(Line, "Managed file_receipt failed:", true)
				return SubStr(Line, At)
		return ""
	}
}
Test("managed custody: a helper that wrote nothing is refused as such", _NBF_With.Bind(_NBC_SilentHelper))

_NBC_Debt(Ticket) {
	return '{"ok":true,"phase":"prepared","ticket":"' . Ticket . '","creation_wal_identity":"id-' . Ticket . '","creation_wal_sha256":"sha-' . Ticket . '"}'
}

_NBC_DebtRecords(Rig) {
	Flow := Rig.Flow
	AssertEqual(true, Flow._Physical("prepare", Map("TicketId", "t1"), _NBC_Terminal(_NBC_Debt("t1"))))
	_NFP_AssertMap(Map("ManagedRoot", "C:\managed", "TicketId", "t1", "CreationWalIdentity", "id-t1", "CreationWalSha256", "sha-t1"),
		Flow.Debts["t1"], "debt")
	; A failed step can still have created files, named in its nested receipt.
	AssertEqual(true, Flow._Physical("download", Map("TicketId", "t2"),
		_NBC_Terminal('{"ok":false,"ticket":"t2","creation_receipt":' . _NBC_Debt("t3") . '}', 1)))
	AssertEqual("id-t3", Flow.Debts["t3"]["CreationWalIdentity"])
	AssertEqual(2, Flow.Debts.Count)
	for Text in ['{"ok":true,"ticket":"t4","creation_wal_identity":"x"}', '{"ok":true,"ticket":"t4","creation_wal_sha256":"x"}',
			'{"ok":true,"ticket":"t4","creation_receipt":null}']
		AssertEqual(true, Flow._Physical("prepare", Map("TicketId", "t4"), _NBC_Terminal(Text)))
	AssertEqual(2, Flow.Debts.Count, "half a creation identity is no debt")
	; Only a successful cleanup of that ticket pays it.
	Paid := Map("TicketId", "t1")
	AssertEqual(true, Flow._Physical("cleanup_partial", Paid, _NBC_Terminal('{"ok":true,"ticket":"t1"}', 1)))
	AssertEqual(true, Flow._Physical("cleanup_partial", Paid, _NBC_Terminal('{"ok":false,"ticket":"t1"}')))
	AssertEqual(true, Flow._Physical("prepare", Paid, _NBC_Terminal('{"ok":true,"ticket":"t1"}')))
	AssertEqual(2, Flow.Debts.Count, "a refused cleanup or another action pays nothing")
	AssertEqual(true, Flow._Physical("cleanup_partial", Paid, _NBC_Terminal('{"ok":true,"ticket":"t1"}')))
	AssertEqual(1, Flow.Debts.Count)
	AssertTrue(Flow.Debts.Has("t3"))
	AssertEqual(true, Flow._Physical("cleanup_partial", Paid, _NBC_Terminal('{"ok":true,"ticket":"t1"}')), "a second payment is harmless")
	; The runtime's own receipt.
	Retire := Map("TicketId", "t9")
	Flow._Physical("retire_runtime", Retire, _NBC_Terminal('{"ok":true,"ticket":"t9"}', 1))
	Flow._Physical("retire_runtime", Retire, _NBC_Terminal('{"ok":false,"ticket":"t9"}'))
	Flow._Physical("inspect", Retire, _NBC_Terminal('{"ok":true,"ticket":"t9"}'))
	AssertEqual(false, Flow.RuntimeRetired)
	Flow._Physical("retire_runtime", Retire, _NBC_Terminal('{"ok":true,"ticket":"t9"}'))
	AssertEqual(true, Flow.RuntimeRetired)
}
Test("managed custody: private files are owed until their exact cleanup", _NBF_With.Bind(_NBC_DebtRecords))

_NBC_DrainBeforeStart(Rig) {
	Rig.Reach("publish")
	for Ticket in ["t1", "t2"]
		Rig.Flow._Physical("prepare", Map("TicketId", Ticket), _NBC_Terminal(_NBC_Debt(Ticket)))
	Rig.Finish(Rig.Published())
	AssertEqual("inspect download prepare publish cleanup_partial", Rig.Actions(), "private files go before the start")
	AssertEqual(0, Rig.Runtime.Starts.Length)
	AssertTrue(Rig.Flow.CleanupRunning)
	_NFP_AssertMap(Map("ManagedRoot", "C:\managed", "TicketId", "t1", "CreationWalIdentity", "id-t1", "CreationWalSha256", "sha-t1"),
		Rig.Files.Last()["request"], "cleanup request")
	Rig.Finish(Map("ok", true))
	AssertEqual("t2", Rig.Files.Last()["request"]["TicketId"], "each one in turn")
	AssertEqual(1, Rig.Flow.Debts.Count)
	Rig.Finish(Map("ok", true))
	AssertEqual(0, Rig.Flow.Debts.Count)
	AssertEqual(1, Rig.Runtime.Starts.Length, "then the published runtime starts")
	AssertEqual("22222222222222222222222222222222", Rig.Runtime.Starts[1]["target"]["ticket"])
}
Test("managed custody: private files are cleaned before the runtime starts", _NBF_With.Bind(_NBC_DrainBeforeStart))

_NBC_DrainRefused() {
	for Row in [[Map("ok", true), 1], [Map("ok", false), 0], [Map("ok", "1"), 0], [Map(), 0]] {
		Rig := _NBF_Rig()
		try {
			Rig.Reach("publish")
			Rig.Flow._Physical("prepare", Map("TicketId", "t1"), _NBC_Terminal(_NBC_Debt("t1")))
			Rig.Finish(Rig.Published())
			Rig.Finish(Row[1], Row[2])
			Rig.AssertFailed("private_cleanup", "ollama.runtime_repair_failed", "cleanup receipt " . A_Index)
			AssertEqual(1, Rig.Flow.Debts.Count, "the files are still owed")
			AssertEqual(false, Rig.Flow.CanReplace())
			AssertEqual(0, Rig.Runtime.Starts.Length)
		} finally Rig.Close()
	}
	Rig := _NBF_Rig()
	try {
		Calls := 0
		Rig.Files.Owned := true
		AssertEqual(false, Rig.Flow._Drain((*) => Calls += 1), "a busy helper cleans nothing")
		AssertEqual(0, Calls + Rig.Files.Runs.Length)
		Rig.Files.Owned := false
		AssertEqual("continued", Rig.Flow._Drain((*) => (Calls += 1, "continued")))
		AssertEqual(1, Calls)
	} finally Rig.Close()
}
Test("managed custody: a refused cleanup keeps the files owed", _NBC_DrainRefused)





; ==================================
; ==================================
; ======= 2/ Runtime receipt =======
; ==================================
; ==================================

_NBC_WaitForRuns(Rig, Count) {
	Started := A_TickCount
	while Rig.Files.Runs.Length < Count && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(10)
	AssertEqual(Count, Rig.Files.Runs.Length, "the deferred file action is dispatched")
}

_NBC_RuntimeReceipt(Rig) {
	Rig.MakeReady()
	Target := Rig.Flow.Target
	Rig.Files.Owned := true
	AssertEqual(false, Rig.Flow._RuntimeRetired(Target), "a busy helper cannot retire the receipt yet")
	AssertEqual(false, Rig.Flow.RuntimeRetiring)
	Rig.Files.Owned := false
	AssertEqual(false, Rig.Flow._RuntimeRetired(Target))
	AssertEqual(true, Rig.Flow.RuntimeRetiring)
	AssertEqual(false, Rig.Flow._RuntimeRetired(Target), "one retirement at a time")
	_NBC_WaitForRuns(Rig, 2)
	AssertEqual("inspect retire_runtime", Rig.Actions())
	AssertTrue(Rig.Flow.CleanupRunning, "a cancellation must not stop it")
	_NFP_AssertMap(Map("ManagedRoot", "C:\managed", "RootIdentity", Target["root_identity"], "TicketId", Target["ticket"],
		"RuntimeTicket", Target["runtime_ticket"], "ReadyFileIdentity", "45678901:4567890123456789", "ReadyImageSha256", _NBF_IMAGE),
		Rig.Files.Last()["request"], "runtime retirement request")
	for Row in [[Map("ok", false), 0], [Map("ok", true), 1], [Map("ok", "1"), 0], [Map(), 0]] {
		Rig.Flow.RuntimeRetiring := true
		Rig.Finish(Row[1], Row[2])
		AssertEqual(false, Rig.Flow.RuntimeRetiring, "a refused retirement may be tried again")
		AssertEqual(false, Rig.Flow.RuntimeRetired)
		AssertEqual(0, Rig.Runtime.Stops)
	}
	AssertEqual(0, Rig.Logged("retirement was refused..", "ERROR"), "one period ends the line")
	AssertEqual(1, Rig.Logged("Managed runtime_receipt_cleanup failed: Exact runtime receipt retirement was refused.", "ERROR"),
		"the refusal is logged")
	Rig.Finish(Map("ok", true))
	AssertEqual(true, Rig.Flow.RuntimeRetired)
	AssertEqual(1, Rig.Runtime.Stops)
	AssertTrue(Rig.Flow.Cancelled, "the flow ends with its runtime")
	AssertEqual(true, Rig.Flow._RuntimeRetired(Target), "a retired receipt is acknowledged")
	AssertEqual(2, Rig.Files.Runs.Length)
}
Test("managed custody: the runtime receipt is retired once, by its exact identity", _NBF_With.Bind(_NBC_RuntimeReceipt))





; ===============================
; ===============================
; ======= 3/ Cancellation =======
; ===============================
; ===============================

_NBC_CancelWithOwners() {
	; Each owner alone blocks the replacement until it answers exactly.
	for Kind in ["files", "runtime", "pull", "building pull", "cleanup"]
		for Answer in [false, "1"] {
			Rig := _NBF_Rig()
			try {
				Rig.MakeReady()
				Stops := 0, Reply := Answer
				Task := {requestTerminate: (*) => (Stops += 1, Reply)}
				if Kind == "files" || Kind == "cleanup"
					Rig.Files.Owned := true, Rig.Files.CancelAnswer := Answer
				Rig.Flow.CleanupRunning := Kind == "cleanup"
				if Kind == "runtime"
					Rig.Runtime.StopAnswer := Answer
				if InStr(Kind, "pull")
					Rig.Flow.PullTask := Map("task", Task, "building", Kind == "building pull", "accepted", true, "terminal", 0)
				AssertEqual(false, Rig.Flow.Cancel(), Kind . " still running")
				AssertEqual(false, Rig.Flow.CanReplace())
				AssertTrue(IsObject(Rig.Flow.Timer), "the poll stays to settle it")
				AssertEqual(Kind == "files" ? 1 : 0, Rig.Files.Cancels, "a cleanup is never interrupted")
				AssertEqual(InStr(Kind, "pull") ? 1 : 0, Stops)
				AssertEqual(false, Rig.Flow.Ready)
				Reply := true
				Rig.Files.CancelAnswer := true, Rig.Runtime.StopAnswer := true
				if Kind == "cleanup"
					Rig.Files.Owned := false
				if Kind == "building pull" {
					AssertEqual(false, Rig.Flow.Cancel(), "a pull still being built is kept until its frame ends")
					AssertTrue(IsObject(Rig.Flow.PullTask))
					Rig.Flow.PullTask["building"] := false
				}
				AssertEqual(true, Rig.Flow.Cancel(), Kind . " settled")
				AssertEqual(true, Rig.Flow.CanReplace())
				AssertEqual(0, Rig.Flow.Timer)
			} finally Rig.Close()
		}
	Rig := _NBF_Rig()
	try {
		Rig.MakeReady()
		Rig.Flow.PullTask := Map("task", 0, "building", false)
		AssertEqual(true, Rig.Flow.Cancel(), "a pull without a task has nothing left to stop")
		AssertEqual(0, Rig.Flow.PullTask)
	} finally Rig.Close()
}
Test("managed custody: each outstanding owner blocks the end until its exact answer", _NBC_CancelWithOwners)

_NBC_CancelDrains(Rig) {
	Rig.Reach("prepare")
	Rig.Flow._Physical("prepare", Map("TicketId", "t1"), _NBC_Terminal(_NBC_Debt("t1")))
	Rig.Files.Owned := false
	AssertEqual(false, Rig.Flow.Cancel(), "owed files keep the flow")
	AssertEqual("inspect download prepare cleanup_partial", Rig.Actions(), "and are cleaned at once")
	AssertEqual(false, Rig.Flow.Cancel())
	AssertEqual(0, Rig.Files.Cancels, "the running cleanup is left alone")
	AssertEqual(4, Rig.Files.Runs.Length, "and not started twice")
	Rig.Finish(Map("ok", true))
	AssertEqual(true, Rig.Flow.Cancel())
	AssertEqual(true, Rig.Flow.CanReplace())
}
Test("managed custody: a canceled flow cleans the private files it owes", _NBF_With.Bind(_NBC_CancelDrains))

_NBC_CancelPublication() {
	global _LLM_ManagedBootstrap, _LLM_Deps_State
	Rig := _NBF_Rig()
	try {
		Rig.MakeReady()
		_LLM_ManagedBootstrap := Rig.Flow
		AssertEqual("ready", _LLM_Deps_State)
		AssertEqual(true, LLM_ManagedBootstrapCancel())
		AssertEqual("pending", _LLM_Deps_State, "the runtime in use is no longer ready")
		_LLM_Deps_State := "ready"
		AssertEqual(true, LLM_ManagedBootstrapCancel())
		AssertEqual("ready", _LLM_Deps_State, "a flow already ended owns that state no more")
		_LLM_ManagedBootstrap := 0
		AssertEqual(true, LLM_ManagedBootstrapCancel(), "without a flow there is nothing to cancel")
	} finally Rig.Close()
	for Other in ["another flow", "another state"] {
		Rig := _NBF_Rig()
		try {
			Rig.MakeReady()
			_LLM_ManagedBootstrap := Other == "another flow" ? Map() : Rig.Flow
			_LLM_Deps_State := Other == "another flow" ? "ready" : "failed"
			Rig.Flow.Cancel()
			AssertEqual(Other == "another flow" ? "ready" : "failed", _LLM_Deps_State, Other . " is left alone")
		} finally Rig.Close()
	}
	Rig := _NBF_Rig()
	try {
		Rig.Launch()
		Rig.Runtime.StopAnswer := false
		_LLM_ManagedBootstrap := Rig.Flow
		AssertEqual(false, LLM_ManagedBootstrapCancel(), "the caller learns that the runtime still runs")
	} finally Rig.Close()
}
Test("managed custody: canceling withdraws the ready state of its own runtime", _NBC_CancelPublication)

; Lets a settings save hold config.toml while the returned state says so.
_NBC_HoldSource(Rig) {
	Held := OSError(32)
	State := {Held: true}
	Source := Map("path", "C:\config.toml", "bytes", Buffer(1, 65))
	Read() {
		if State.Held
			throw Held
		return Source
	}
	Menu := Map("backend", "ollama", "model", "m", "enabled", false)
	Rig.Port["read_source"] := Read, Rig.Port["menu_intent"] := (*) => Menu, Rig.Port["aux_generation"] := (*) => 5
	Rig.Flow.Source := Source, Rig.Flow.MenuIntent := Menu.Clone(), Rig.Flow.AuxGeneration := 5
	return State
}

_NBC_HeldSourceLog(Rig) {
	Rig.Launch()
	State := _NBC_HoldSource(Rig)
	Rig.Now := 2000
	AssertEqual(true, Rig.Flow._Tick())
	Rig.Now := 2100
	AssertEqual(true, Rig.Flow._Tick())
	AssertEqual(1, Rig.Logged("config.toml is held by a settings save;", "START"), "one save is announced once")
	AssertEqual(0, Rig.Runtime.Observes, "nothing advances on an unreadable source")
	AssertEqual(false, Rig.Flow._Current(), "a step fails closed")
	AssertEqual(1, Rig.Logged("met config.toml held by a save; this step stops.", "WARNING"))
	State.Held := false
	Rig.Now := 2250
	Rig.Flow._Tick()
	AssertEqual(1, Rig.Logged("config.toml is readable again after 250 ms.", "SUCCESS"))
	AssertEqual(0, Rig.Flow.SourceBusySince)
	AssertEqual(1, Rig.Runtime.Observes)
	State.Held := true
	Rig.Flow._Tick()
	Rig.Flow.Cancel()
	AssertEqual(1, Rig.Logged("ended while config.toml was still held by a save.", "WARNING"))
	AssertEqual(0, Rig.Flow.SourceBusySince)
}
Test("managed custody: a save holding the settings is announced, timed and closed", _NBF_With.Bind(_NBC_HeldSourceLog))

_NBC_HeldAtClockStart(Rig) {
	Rig.Now := 1
	Rig.Launch()
	State := _NBC_HoldSource(Rig)
	Rig.Flow._Tick()
	State.Held := false
	Rig.Now := 251
	Rig.Flow._Tick()
	AssertEqual(1, Rig.Logged("config.toml is readable again after 250 ms.", "SUCCESS"))
}
Test("managed custody: a save is timed from the first instant of the clock", _NBF_With.Bind(_NBC_HeldAtClockStart))

_NBC_HeldUntilDeadline(Rig) {
	Rig.Launch()
	Rig.Flow.SourceBusySince := 2000
	Rig.Now := 10000
	Rig.Flow._Tick()
	AssertEqual(1, Rig.Logged("config.toml stayed held by a save until the managed deadline.", "ERROR"))
	AssertEqual(0, Rig.Logged("ended while config.toml was still held", "WARNING"), "the wait is closed once")
	Rig.AssertFailed("bootstrap_timeout", "ollama.runtime_repair_failed", "a save that never ends")
}
Test("managed custody: a save that outlasts the install is named at its deadline", _NBF_With.Bind(_NBC_HeldUntilDeadline))

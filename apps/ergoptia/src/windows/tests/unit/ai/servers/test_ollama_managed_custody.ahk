; tests/unit/ai/servers/test_ollama_managed_custody.ahk

; ==============================================================================
; MODULE: Managed Ollama Custody Tests
; DESCRIPTION:
; Proves what the managed Ollama flow still owns and when it lets go: file
; receipts and private cleanup debts, the runtime receipt, cancellation with
; each owner outstanding, the enable handoff and the listener's origin.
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
Test("managed custody: a cancelled flow cleans the private files it owes", _NBF_With.Bind(_NBC_CancelDrains))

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
Test("managed custody: cancelling withdraws the ready state of its own runtime", _NBC_CancelPublication)

_NBC_HeldSourceLog(Rig) {
	Rig.Launch()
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





; =================================
; =================================
; ======= 4/ Enable handoff =======
; =================================
; =================================

_NBC_Source(Text) {
	Bytes := Buffer(StrLen(Text), 0)
	Loop StrLen(Text)
		NumPut("UChar", Ord(SubStr(Text, A_Index, 1)), Bytes, A_Index - 1)
	return Map("path", "C:\config.toml", "bytes", Bytes)
}

/** A ready flow bound to a settings image and a menu the case can edit. */
_NBC_WithSource(Body) {
	Rig := _NBF_Rig()
	try {
		Rig.Launch()
		Rig.Text := "off", Rig.Generation := 5
		Rig.Menu := Map("backend", "ollama", "model", "m", "enabled", false, "api_entry_id", "")
		Rig.Port["read_source"] := (*) => _NBC_Source(Rig.Text)
		Rig.Port["menu_intent"] := (*) => Rig.Menu, Rig.Port["aux_generation"] := (*) => Rig.Generation
		Rig.Flow.Source := _NBC_Source("off"), Rig.Flow.MenuIntent := Rig.Menu.Clone(), Rig.Flow.AuxGeneration := 5
		Rig.Answer(), Rig.Version()
		SetTimer(Rig.Flow.Timer, 0)
		AssertTrue(Rig.Flow.Ready)
		Body.Call(Rig)
	} finally Rig.Close()
}

_NBC_HandoffPrepared(Rig) {
	Flow := Rig.Flow
	Foreign := _NBC_Source("on"), Foreign["path"] := "C:\other.toml"
	for Expected in [0, Map("path", "C:\config.toml"), Map("path", "C:\config.toml", "bytes", "on"), Foreign]
		AssertEqual(0, Flow.PrepareEnableHandoff(_NBC_Source("off"), Expected), "expected image " . A_Index)
	AssertEqual(0, Flow.PrepareEnableHandoff(_NBC_Source("old"), _NBC_Source("on")), "a source the flow never read")
	for Value in [true, "0", ""] {
		Flow.MenuIntent["enabled"] := Value, Rig.Menu["enabled"] := Value
		AssertEqual(0, Flow.PrepareEnableHandoff(_NBC_Source("off"), _NBC_Source("on")), "an AI not exactly off " . A_Index)
	}
	Flow.MenuIntent["enabled"] := false, Rig.Menu["enabled"] := false
	Token := Flow.PrepareEnableHandoff(_NBC_Source("off"), _NBC_Source("on"))
	AssertTrue(Token is Map)
	AssertEqual(5, Token["generation"])
	AssertEqual(true, Token["menu"]["enabled"])
	AssertEqual("m", Token["menu"]["model"])
	AssertEqual(false, Flow.MenuIntent["enabled"], "the flow's own intent is not edited")
	AssertEqual(0, Flow.PrepareEnableHandoff(_NBC_Source("off"), _NBC_Source("on")), "one handoff at a time")
	Flow.AbortEnableHandoff(Map())
	AssertTrue(Flow.EnableHandoff == Token, "a foreign token aborts nothing")
	Flow.AbortEnableHandoff(Token)
	AssertEqual(0, Flow.EnableHandoff)
	AssertEqual(false, Flow.FinishEnableHandoff(Token), "an aborted handoff cannot finish")
	Flow.Ready := false
	AssertEqual(0, Flow.PrepareEnableHandoff(_NBC_Source("off"), _NBC_Source("on")), "a runtime that is not ready")
}
Test("managed custody: an enable is handed off from its exact settings alone", _NBC_WithSource.Bind(_NBC_HandoffPrepared))

_NBC_HandoffFinished(Rig) {
	Flow := Rig.Flow
	Token := Flow.PrepareEnableHandoff(_NBC_Source("off"), _NBC_Source("on"))
	AssertEqual(false, Flow.FinishEnableHandoff(0))
	AssertEqual(false, Flow.FinishEnableHandoff(Token.Clone()), "a copy of the token")
	AssertEqual(false, Flow.FinishEnableHandoff(Token), "the settings are not written yet")
	; The file is written before the menu changes: both moments stay current.
	Rig.Text := "on"
	AssertEqual(true, Flow._Current())
	AssertEqual(false, Flow.FinishEnableHandoff(Token), "the menu is not on yet")
	Rig.Menu["enabled"] := true
	AssertEqual(true, Flow._Current())
	AssertEqual(true, Flow.FinishEnableHandoff(Token))
	AssertEqual(0, Flow.EnableHandoff)
	AssertEqual(true, Flow.MenuIntent["enabled"])
	AssertEqual(true, Flow._Current(), "the written settings are now the flow's own")
	Rig.Text := "off"
	AssertEqual(false, Flow._Current(), "the former ones are not")
	Rig.Text := "on", Rig.Generation := 6
	AssertEqual(false, Flow._Current(), "a new auxiliary generation withdraws the flow")
}
Test("managed custody: a finished enable replaces the settings the flow follows", _NBC_WithSource.Bind(_NBC_HandoffFinished))

_NBC_Intent(Rig) {
	Flow := Rig.Flow
	for Row in [["model", "other"], ["backend", "api"], ["enabled", "0"], ["enabled", true], ["api_entry_id", 0]] {
		Rig.Menu := Flow.MenuIntent.Clone()
		AssertEqual(true, Flow._Current())
		Rig.Menu[Row[1]] := Row[2]
		AssertEqual(false, Flow._Current(), "the menu's " . Row[1] . " " . A_Index)
	}
	Rig.Menu := Flow.MenuIntent.Clone()
	Rig.Menu["unrelated"] := 1
	AssertEqual(true, Flow._Current(), "another menu value is not its concern")
	; Once ready, the running daemon follows the intent and not the file.
	AssertEqual(true, Flow._ReadyIntentCurrent(Rig.Menu, 5))
	AssertEqual(false, Flow._ReadyIntentCurrent(Rig.Menu, 6))
	On := Flow.MenuIntent.Clone()
	On["enabled"] := true
	AssertEqual(false, Flow._ReadyIntentCurrent(On, 5))
	Flow.PrepareEnableHandoff(_NBC_Source("off"), _NBC_Source("on"))
	AssertEqual(true, Flow._ReadyIntentCurrent(On, 5), "the prepared enable is the flow's own")
	On["model"] := "other"
	AssertEqual(false, Flow._ReadyIntentCurrent(On, 5))
	AssertEqual(false, Flow._ConfigCurrent(_NBC_Source("other"), Rig.Menu, 5), "a handoff admits its own image alone")
	AssertEqual(false, Flow._ConfigCurrent(_NBC_Source("on"), On, 5))
}
Test("managed custody: a changed AI intent withdraws the flow, type included", _NBC_WithSource.Bind(_NBC_Intent))





; ==================================
; ==================================
; ======= 5/ Listener origin =======
; ==================================
; ==================================

_NBC_OriginAdmission(Rig) {
	global _LLM_ManagedBootstrap, LLM_OLLAMA_BASE_URL
	Refusal := "The exact managed Ollama listener is not currently admitted."
	AssertEqual("http://localhost:23456", LLM_OllamaRequestOrigin(), "without a flow, the configured port")
	AssertEqual(false, LLM_OllamaManagedOriginRequired())
	_LLM_ManagedBootstrap := Rig.Flow
	AssertEqual("http://localhost:23456", LLM_OllamaRequestOrigin(), "a flow that owns no runtime")
	AssertEqual(false, LLM_OllamaManagedOriginRequired())
	Rig.Launch()
	AssertEqual(true, LLM_OllamaManagedOriginRequired())
	AssertEqual(Refusal, _NFP_Caught(LLM_OllamaRequestOrigin, "a starting listener").Message)
	AssertEqual(false, LLM_OllamaOriginMatches("http://127.0.0.1:23456"), "a starting listener matches nothing")
	Rig.Answer(), Rig.Version()
	SetTimer(Rig.Flow.Timer, 0)
	AssertEqual("http://127.0.0.1:23456", LLM_OllamaRequestOrigin())
	AssertEqual(true, LLM_OllamaOriginMatches("http://127.0.0.1:23456"))
	for Other in ["http://localhost:23456", "HTTP://127.0.0.1:23456", 0, ""]
		AssertEqual(false, LLM_OllamaOriginMatches(Other), "origin " . A_Index)
	Rig.Runtime.Identity := false
	AssertEqual(Refusal, _NFP_Caught(LLM_OllamaRequestOrigin, "a dead listener").Message)
	Rig.Runtime.Identity := true
	Rig.CurrentValue := false
	AssertEqual(Refusal, _NFP_Caught(LLM_OllamaRequestOrigin, "a withdrawn listener").Message)
}
Test("managed custody: requests go to the admitted listener or nowhere", _NBF_With.Bind(_NBC_OriginAdmission))

_NBC_ProbeOwner(Rig) {
	global _LLM_ManagedBootstrap
	Origin := "http://127.0.0.1:23456"
	Rig.MakeReady()
	_LLM_ManagedBootstrap := Rig.Flow
	Kinds := ["nbc_probe_version", "nbc_probe_models", "nbc_probe_other"]
	Owners := []
	try {
		for Kind in Kinds
			Owners.Push(LLM_AuxBegin(Kind, Map("endpoint", Origin)))
		AssertEqual(false, Rig.Flow.OwnsProbe(Owners[1], Origin), "a flow without its probe prefix owns none")
		Rig.Flow.AuxPrefix := "nbc_probe_"
		AssertEqual(true, LLM_ManagedBootstrapOriginIsCurrent(Owners[1], Origin))
		AssertEqual(true, LLM_ManagedBootstrapOriginIsCurrent(Owners[2], Origin))
		AssertEqual(false, LLM_ManagedBootstrapOriginIsCurrent(Owners[3], Origin), "another probe")
		AssertEqual(false, LLM_ManagedBootstrapOriginIsCurrent(0, Origin))
		AssertEqual(false, LLM_ManagedBootstrapOriginIsCurrent(Owners[1], "http://127.0.0.1:23457"))
		AssertEqual(true, LLM_OllamaProbeOriginCurrent(Owners[1], Origin))
		AssertEqual(false, LLM_OllamaProbeOriginCurrent(Owners[3], Origin), "a stranger's probe of a managed listener")
		Owners[2]["endpoint"] := "http://127.0.0.1:23457"
		AssertEqual(false, Rig.Flow.OwnsProbe(Owners[2], Origin), "a probe begun for another endpoint")
		Rig.Flow.ServerReady := false
		AssertEqual(false, Rig.Flow.OwnsProbe(Owners[1], Origin), "a server that has not answered")
		Rig.Flow.ServerReady := true
		Rig.Runtime.Identity := false
		AssertEqual(false, Rig.Flow.OwnsProbe(Owners[1], Origin))
		Rig.Runtime.Identity := true, Rig.CurrentValue := false
		AssertEqual(false, Rig.Flow.OwnsProbe(Owners[1], Origin))
		Rig.CurrentValue := true, Rig.Runtime.Owned := false
		AssertEqual(false, Rig.Flow.OwnsProbe(Owners[1], Origin))
		Rig.Runtime.Owned := true
		AssertEqual(true, Rig.Flow.OwnsProbe(Owners[1], Origin))
		LLM_AuxFinish(Owners[1])
		AssertEqual(false, Rig.Flow.OwnsProbe(Owners[1], Origin), "a finished probe")
		AssertEqual(false, LLM_OllamaProbeOriginCurrent(Owners[1], Origin))
		; Without a managed runtime, the configured origin alone is probed.
		_LLM_ManagedBootstrap := 0
		AssertEqual(true, LLM_OllamaProbeOriginCurrent(Owners[3], "http://localhost:23456"))
		AssertEqual(false, LLM_OllamaProbeOriginCurrent(Owners[3], Origin))
		AssertEqual(false, LLM_OllamaProbeOriginCurrent(Owners[3], "HTTP://localhost:23456"))
		Owners[3]["origin_custody"] := (Action, Expected) => Action == "current" && Expected == Origin
		AssertEqual(true, LLM_OllamaProbeOriginCurrent(Owners[3], Origin), "a probe's own custody decides")
		AssertEqual(false, LLM_OllamaProbeOriginCurrent(Owners[3], "http://localhost:23456"))
	} finally
		for Owner in Owners
			LLM_AuxFinish(Owner)
}
Test("managed custody: only its own two probes reach the managed listener", _NBF_With.Bind(_NBC_ProbeOwner))

_NBC_CustodyReceipts(Rig) {
	global LLM_OLLAMA_BASE_URL, _LLM_ManagedBootstrap, _LLM_AuxGeneration
	Configured := "http://localhost:23456"
	Custody := LLM_OllamaCaptureOriginCustody()
	AssertEqual(false, Custody.Call("owned"))
	AssertEqual(Configured, Custody.Call("origin"))
	AssertEqual(true, Custody.Call("current", Configured))
	AssertEqual(false, Custody.Call("current", "HTTP://localhost:23456"))
	AssertEqual(false, Custody.Call("current"))
	AssertEqual("Unknown origin currency operation.", _NFP_Caught(() => Custody.Call("renew"), "an unknown operation").Message)
	AssertEqual(true, LLM_OllamaOriginCustodyCurrent(Custody, Configured))
	for Fake in [0, (*) => "1", (*) => 2, (*) => false, (*) => _NFS_Throw("custody gone")]
		AssertEqual(false, LLM_OllamaOriginCustodyCurrent(Fake, Configured), "custody " . A_Index)
	Seen := []
	AssertEqual(true, LLM_OllamaInvokeOriginCurrent(Custody, Configured, (Values*) => Seen.Push(Values), "nbc", 1, "two"))
	AssertEqual(1, Seen.Length)
	AssertEqual("two", Seen[1][2], "the delivery keeps its arguments")
	AssertEqual(false, LLM_OllamaInvokeOriginCurrent(Custody, "http://localhost:1", (Values*) => Seen.Push(Values), "nbc"))
	AssertEqual(1, Seen.Length)
	; Readers.
	AssertEqual("Origin reader must be callable.", _NFP_Caught(() => LLM_OllamaCaptureOriginCustody("reader"), "a textual reader").Message)
	for Answer in ["http://localhost:1", 0, "HTTP://localhost:23456"] {
		Reply := Answer
		AssertEqual("Origin reader replaced its captured ownership.",
			_NFP_Caught(() => LLM_OllamaCaptureOriginCustody((*) => Reply), "reader " . A_Index).Message)
	}
	AssertEqual(Configured, LLM_OllamaCaptureOriginCustody((*) => Configured).Call("origin"))
	; The endpoint, the generation or a new managed runtime withdraw it.
	LLM_OLLAMA_BASE_URL := "http://localhost:23457"
	AssertEqual(false, Custody.Call("current", Configured))
	AssertEqual("The original origin owner is no longer current.", _NFP_Caught(() => Custody.Call("origin"), "a moved endpoint").Message)
	LLM_OLLAMA_BASE_URL := Configured
	AssertEqual(true, Custody.Call("current", Configured))
	Generation := _LLM_AuxGeneration
	try {
		_LLM_AuxGeneration += 1
		AssertEqual(false, Custody.Call("current", Configured))
	} finally _LLM_AuxGeneration := Generation
	Rig.MakeReady()
	_LLM_ManagedBootstrap := Rig.Flow
	AssertEqual(false, Custody.Call("current", Configured), "a runtime started since")
	Managed := LLM_OllamaCaptureOriginCustody()
	AssertEqual(true, Managed.Call("owned"))
	AssertEqual("http://127.0.0.1:23456", Managed.Call("origin"))
	LLM_OLLAMA_BASE_URL := ""
	_LLM_ManagedBootstrap := 0
	AssertEqual("Origin ownership changed before its reader.", _NFP_Caught(() => LLM_OllamaCaptureOriginCustody(), "no endpoint").Message)
}
Test("managed custody: a captured origin lasts as long as its owner", _NBF_With.Bind(_NBC_CustodyReceipts))

_NBC_CustodyTickets() {
	global _LLM_ManagedBootstrap
	Origin := "http://127.0.0.1:23456"
	Rows := [["generation", 0], ["generation", 2], ["ownership", "1"]]
	for Name in ["origin", "runtime_ticket", "ticket", "root_identity", "version_identity", "manifest_sha256"]
		Rows.Push(["target", Name], ["record", Name], ["both", Name])
	for Row in Rows {
		Rig := _NBF_Rig()
		try {
			Rig.MakeReady()
			_LLM_ManagedBootstrap := Rig.Flow
			Custody := LLM_OllamaCaptureOriginCustody()
			AssertEqual(true, Custody.Call("current", Origin))
			switch Row[1] {
				case "generation": Rig.Runtime.Generation := Row[2]
				case "ownership": Rig.Runtime.DefineProp("HasOwner", {Call: (*) => "1"})
				default:
					if Row[1] != "record"
						Rig.Flow.Target[Row[2]] := "moved"
					if Row[1] != "target"
						Rig.Runtime.Record["target"][Row[2]] := "moved"
			}
			if Row[1] == "ownership"
				AssertEqual("Managed origin ownership must return an exact Boolean.",
					_NFP_Caught(() => LLM_OllamaCaptureOriginCustody(), "a textual ownership").Message)
			else
				AssertEqual(false, Custody.Call("current", Origin), Row[1] . " " . Row[2])
		} finally Rig.Close()
	}
}
Test("managed custody: a managed origin is bound to every ticket of its runtime", _NBC_CustodyTickets)

_NBC_CustodyGenerations() {
	global _LLM_ManagedBootstrap
	for Value in [0, -1, "1", 1] {
		Rig := _NBF_Rig()
		try {
			Rig.MakeReady()
			_LLM_ManagedBootstrap := Rig.Flow
			Rig.Runtime.Generation := Value
			if Value is Integer && Value == 1
				AssertEqual(true, LLM_OllamaCaptureOriginCustody().Call("current", "http://127.0.0.1:23456"))
			else
				AssertEqual("Origin ownership changed before its reader.",
					_NFP_Caught(() => LLM_OllamaCaptureOriginCustody(), "generation " . A_Index).Message)
		} finally Rig.Close()
	}
}
Test("managed custody: a managed origin needs a numbered runtime", _NBC_CustodyGenerations)

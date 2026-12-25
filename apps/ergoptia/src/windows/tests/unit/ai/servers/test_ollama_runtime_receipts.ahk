; tests/unit/ai/servers/test_ollama_runtime_receipts.ahk

; ==============================================================================
; MODULE: Owned Ollama Runtime Receipts
; DESCRIPTION:
; What the runtime owner believes of the launcher's readiness receipt: each
; field at its boundary, the original deadline, who may be told, and the exact
; files its retirement may touch. The recording runtime of the admission tests
; answers every port; only a scratch receipt file is written.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Receipt Content =======
; ==================================
; ==================================

/** @returns {Array} [name, change of the world, admitted] for one receipt field at a time. */
_LORR_ReceiptRows() {
	Rows := []
	Field(Name, Values, Admitted := false) {
		for Value in Values
			Rows.Push([Name . " " . A_Index, _LORR_SetField.Bind(Name, Value), Admitted])
	}
	; A number equal to the captured digits is still not the captured text.
	Field("ticket", ["", _LORO_Digits("8", 32), Float(_LORO_Digits("6", 32)), 0])
	Field("runtime_ticket", ["", _LORO_Digits("8", 32), Float(_LORO_Digits("7", 32)), 0])
	Field("root_identity", ["", "0A1b2c3d:0123456789abcdef", 1])
	Field("version_identity", ["", "1a1b2c3d:1123456789ABCDEF", 1])
	Field("manifest_sha256", ["", _LORO_Digits("C", 64), 1])
	Field("origin", ["", "http://localhost:23456", 23456])
	Field("launcher_pid", [0, 5000, 5002, "5001", 5001.0])
	Field("child_pid", [0, -1, "5002", 5002.0, 5001])
	Field("child_pid", [1], true)
	Field("child_created_filetime", [0, -1, "77", 77.0])
	Field("child_created_filetime", [1], true)
	Field("leases_held", [0, 2, "1", 1.0, ""])
	Field("ready_file_identity", ["", 0, "2a1b2c3:2123456789abcdef", "22a1b2c3d:2123456789abcdef",
		"2a1b2c3d:2123456789abcde", "2a1b2c3d:2123456789abcdef0", "2A1b2c3d:2123456789abcdef"])
	Processes(Launcher, Task, W) {
		W.Receipt["launcher_pid"] := Launcher
		W.Pid := Task
	}
	Rows.Push(["process zero", Processes.Bind(0, 0), false], ["a negative process", Processes.Bind(-7, -7), false],
		["a textual task process", Processes.Bind(5001, "5001"), false], ["a decimal task process", Processes.Bind(5001, 5001.0), false],
		["the first process", Processes.Bind(1, 1), true])
	Remove(Name, Extra, W) {
		W.Receipt.Delete(Name)
		if Extra
			W.Receipt["unknown"] := 1
	}
	for Name in ["runtime_ticket", "ticket", "root_identity", "version_identity", "manifest_sha256", "origin", "launcher_pid",
			"child_pid", "child_created_filetime", "ready_file_identity", "leases_held", "proxy_mode", "proxy_tunnel", "proxy_relay"]
		Rows.Push([Name . " absent", Remove.Bind(Name, false), false], [Name . " replaced", Remove.Bind(Name, true), false])
	Rows.Push(["one more field", (W) => W.Receipt["unknown"] := 1, false])
	for Value in ["receipt", {}, 0, []]
		Rows.Push(["a receipt that is no map " . A_Index, _LORR_SetObserved.Bind("receipt", Value), false])
	for Value in _LORO_BadDigests()
		Rows.Push(["image digest " . A_Index, _LORR_SetObserved.Bind("image_sha256", Value), false])
	Rows.Push(["no image digest", (W) => W.Observation.Delete("image_sha256"), false],
		["no receipt", (W) => W.Observation.Delete("receipt"), false],
		["a third observation", (W) => W.Observation["more"] := 1, false],
		["no observation", (W) => W.Observation := false, false], ["an unknown observation", (W) => W.Observation := {}, false])
	return Rows
}

_LORR_SetField(Name, Value, W) {
	W.Receipt[Name] := Value
}

_LORR_SetObserved(Name, Value, W) {
	W.Observation[Name] := Value
}

/** Starts a runtime over a changed receipt. */
_LORR_Started(Change) {
	W := _LORO_World()
	Change.Call(W)
	AssertEqual(true, W.Run(), "the receipt is read only after the launch")
	W.Take()
	return W
}

_LORR_Admitted() {
	for Row in _LORR_ReceiptRows() {
		W := _LORR_Started(Row[2])
		try {
			AssertEqual(Row[3], W.Owner.ObserveReady(), Row[1])
			AssertEqual(Row[3] ? 1 : 0, W.Counts.Get("ready", 0), Row[1] . " tells the observer only when admitted")
			AssertEqual(Row[3], W.Owner.Record["ready"], Row[1])
			AssertEqual(0, W.Errors.Length, Row[1] . " is no failure")
			AssertEqual(Row[3], W.Owner.IdentityReady(), Row[1])
			AssertEqual(true, W.Owner.Stop(), Row[1])
			AssertEqual(Row[3] ? "2a1b2c3d:2123456789abcdef" : "", W.RetiredTarget["ready_file_identity"],
				Row[1] . " names a file to clean up only when admitted")
			AssertEqual(Row[3] ? _LORO_Digits("d", 64) : "", W.RetiredTarget["ready_image_sha256"], Row[1])
		} finally W.Close()
	}
}
Test("owned runtime receipts: readiness believes only the exact receipt (ollama-runtime-receipt-content)", _LORR_Admitted)

_LORR_Retired() {
	for Row in _LORR_ReceiptRows() {
		W := _LORR_Started(Row[2])
		try {
			Record := W.Owner.Record
			AssertEqual(Row[3], W.Owner._CaptureRetirementReceipt(Record, W.Task), Row[1])
			AssertEqual(Row[3] ? "2a1b2c3d:2123456789abcdef" : "", Record["ready_file_identity"], Row[1])
			AssertEqual(Row[3] ? _LORO_Digits("d", 64) : "", Record["ready_image_sha256"], Row[1])
			AssertEqual(0, W.Counts.Get("ready", 0) + W.Errors.Length, Row[1] . " tells no one")
			AssertEqual(false, Record["ready"], Row[1] . " admits no request")
			AssertEqual(true, W.Owner.Stop(), Row[1])
		} finally W.Close()
	}
}
Test("owned runtime receipts: a cancelled runtime cleans up only what its exact receipt names (ollama-runtime-receipt-content)", _LORR_Retired)

_LORR_ReadFailures() {
	W := _LORR_Started((W) => W.Observation := OSError("unreadable"))
	try {
		AssertEqual(false, W.Owner.ObserveReady())
		AssertEqual("current clock read", W.Take())
		AssertEqual("readiness receipt: OSError: unreadable", _LORO_Join(W.Errors, "|"))
		AssertEqual(true, W.Owner.Stop(), "an unreadable receipt never holds the runtime")
		AssertEqual("retirement receipt: OSError: unreadable", W.Errors[2])
		AssertEqual("read terminate retire", W.Take())
		AssertEqual("", W.RetiredTarget["ready_file_identity"])
	} finally W.Close()
}
Test("owned runtime receipts: an unreadable receipt is reported and still retires (ollama-runtime-receipt-content)", _LORR_ReadFailures)

/** Another record, task or an admitted receipt grants no second cleanup authority. */
_LORR_ForeignCapture() {
	W := _LORR_Started((W) => 0)
	try {
		Record := W.Owner.Record
		AssertEqual(false, W.Owner._CaptureRetirementReceipt(Record.Clone(), W.Task), "another record")
		AssertEqual(false, W.Owner._CaptureRetirementReceipt(Record, W.Task.Clone()), "another task")
		AssertEqual("", W.Take(), "neither reads anything")
		AssertEqual("", Record["ready_file_identity"])
		AssertEqual(true, W.Owner.ObserveReady())
		W.Take()
		W.Receipt["ready_file_identity"] := "3a1b2c3d:3123456789abcdef"
		AssertEqual(false, W.Owner._CaptureRetirementReceipt(Record, W.Task), "an admitted receipt is kept")
		AssertEqual(true, W.Owner.Stop())
		AssertEqual("terminate retire", W.Take(), "a ready runtime reads its receipt no more")
		AssertEqual("2a1b2c3d:2123456789abcdef", W.RetiredTarget["ready_file_identity"])
	} finally W.Close()
}
Test("owned runtime receipts: the first admitted receipt keeps the cleanup authority (ollama-runtime-receipt-content)", _LORR_ForeignCapture)

/** The task or its owner leaves while the retirement receipt is read. */
_LORR_CaptureInterrupted() {
	for Port in ["read", "pid"] {
		W := _LORR_Started((W) => 0)
		try {
			Record := W.Owner.Record
			W.At(Port, () => (W.RetireAnswer := false, W.Done.Call(4, "", "")))
			AssertEqual(false, W.Owner._CaptureRetirementReceipt(Record, W.Task), Port . ": the task ended meanwhile")
			AssertEqual("", Record["ready_file_identity"], Port)
			AssertEqual("", Record["ready_image_sha256"], Port)
		} finally W.Close()
		W := _LORR_Started((W) => 0)
		try {
			Record := W.Owner.Record
			W.At(Port, () => W.Owner.Stop())
			AssertEqual(true, W.Owner.Stop(), Port . ": the nested stop settled the runtime")
			AssertEqual(1, W.Counts["retire"], Port . ": its files are released once")
			AssertEqual(false, W.Owner.HasOwner(), Port)
		} finally W.Close()
	}
}
Test("owned runtime receipts: a task that ends during the capture grants nothing (ollama-runtime-receipt-content)", _LORR_CaptureInterrupted)





; ==============================
; ==============================
; ======= 2/ Publication =======
; ==============================
; ==============================

_LORR_PublishedOnce() {
	W := _LORR_Started((W) => 0)
	try {
		W.At("read", () => W.ReadTarget["origin"] := "changed by the reader")
		W.At("ready", () => (W.ReadyTarget["port"] := 1, W.ReadyReceipt["child_pid"] := 1))
		AssertEqual(true, W.Owner.ObserveReady())
		AssertEqual("current clock read current clock pid current clock ready", W.Take())
		W.Receipt["child_pid"] := 6000
		AssertEqual(true, W.Owner.IdentityReady())
		AssertEqual("current live current", W.Take())
		AssertEqual(5002, W.LiveReceipt["child_pid"], "the admitted receipt is kept, whoever changes a copy")
		AssertEqual(23456, W.LiveTarget["port"])
		AssertEqual("http://127.0.0.1:23456", W.LiveTarget["origin"])
		AssertEqual(false, W.Owner.ObserveReady(), "readiness is published once")
		AssertEqual("", W.Take(), "a second look asks nothing")
	} finally W.Close()
	; An observer is optional.
	W := _LORO_World()
	try {
		AssertEqual(false, W.Owner.ObserveReady(), "nothing runs yet")
		AssertEqual(false, W.Owner.IdentityReady())
		AssertEqual(true, W.Owner.Start(W.Target, W.Authority))
		AssertEqual(false, W.Owner.IdentityReady(), "a launched runtime is not ready")
		AssertEqual(0, W.Counts.Get("live", 0))
		AssertEqual(true, W.Owner.ObserveReady())
		W.Done.Call(0, "", "")
		AssertEqual(false, W.Owner.HasOwner(), "nor is an exit observer needed")
	} finally W.Close()
}
Test("owned runtime receipts: readiness is told once, on copies (ollama-runtime-ready-publication)", _LORR_PublishedOnce)

_LORR_Deadline() {
	; The target started at 1000 and may take 500: 1499 is its last instant.
	for Row in [[999, false], [1000, true], [1499, true], [1500, false], [1501, false]] {
		W := _LORR_Started((W) => 0)
		W.Now := Row[1]
		try {
			AssertEqual(Row[2], W.Owner.ObserveReady(), "clock " . Row[1])
			AssertEqual(Row[2] ? 3 : 1, W.Counts["clock"], "clock " . Row[1])
			AssertEqual(Row[2] ? 1 : 0, W.Counts.Get("read", 0), "an expired start reads no receipt")
		} finally W.Close()
	}
	; The time runs out after the read, then after the commit.
	for Port in ["read", "pid"] {
		W := _LORR_Started((W) => 0)
		try {
			W.At(Port, () => W.Now := 1500)
			AssertEqual(false, W.Owner.ObserveReady(), "expired during " . Port)
			AssertEqual(0, W.Counts.Get("ready", 0))
			AssertEqual(Port == "read" ? 0 : 1, W.Counts.Get("pid", 0))
		} finally W.Close()
	}
	for Now in ["1100", 1100.0, ""] {
		W := _LORR_Started((W) => 0)
		W.Now := Now
		try {
			Caught := 0
			try W.Owner.ObserveReady()
			catch Any as Err
				Caught := Err
			AssertTrue(Caught is TypeError, "clock answer " . A_Index)
			AssertEqual("Runtime readiness requires an exact monotonic observation.", Caught.Message)
		} finally W.Close()
	}
}
Test("owned runtime receipts: readiness ends with the launch's own deadline (ollama-runtime-ready-publication)", _LORR_Deadline)

_LORR_DefaultClock() {
	W := _LORO_World()
	W.Owner.Options.Delete("clock")
	try {
		Before := DllCall("kernel32\GetTickCount64", "UInt64")
		Now := OllamaRuntime_Now()
		AssertTrue(Now is Integer && Now >= Before && Now <= DllCall("kernel32\GetTickCount64", "UInt64"),
			"the owner's clock is the system's uptime")
		W.Target["started_tick"] := Before, W.Target["deadline_ms"] := 600000
		AssertEqual(true, W.Run())
		AssertEqual(true, W.Owner.ObserveReady(), "a launch of this instant is within its deadline")
	} finally W.Close()
}
Test("owned runtime receipts: the default clock is the system's uptime (ollama-runtime-ready-publication)", _LORR_DefaultClock)

_LORR_WithdrawnDuringObservation() {
	; Calls of the launch come first: four currentness questions, no clock.
	for Row in [["current", 1], ["clock", 1], ["read", 1], ["current", 2], ["clock", 2], ["pid", 1], ["current", 3], ["clock", 3]]
		for Kind in ["stop", "refused stop", "end", "held end", "pause", "stale"] {
			Label := Kind . " during " . Row[1] . " " . Row[2]
			W := _LORR_Started((W) => 0)
			try {
				W.At(Row[1], _LORO_Withdrawals(W)[Kind], Row[2])
				Expected := Kind == "stale" && Row[1] == "clock" && Row[2] == 3
				AssertEqual(Expected, W.Owner.ObserveReady(), Label)
				AssertEqual(Expected ? 1 : 0, W.Counts.Get("ready", 0), Label . " tells no one")
				AssertEqual(0, W.Errors.Length, Label . " is no failure")
				Suspend(false)
				W.StopAnswer := true, W.RetireAnswer := true, W.Current := true
				AssertEqual(true, W.Owner.Stop(), Label)
				AssertEqual(Kind == "held end" ? 2 : 1, W.Counts["retire"], Label . " releases the files once")
			} finally W.Close()
		}
	; A nested observation that wins leaves nothing for the outer one.
	W := _LORR_Started((W) => 0)
	try {
		Nested := []
		W.At("pid", () => Nested.Push(W.Owner.ObserveReady()))
		AssertEqual(false, W.Owner.ObserveReady(), "the outer observation finds readiness published")
		AssertEqual(true, Nested[1])
		AssertEqual(1, W.Counts["ready"])
	} finally W.Close()
}
Test("owned runtime receipts: a source withdrawn at any observation step is never told ready (ollama-runtime-ready-publication)",
	_LORR_WithdrawnDuringObservation)

_LORR_LiveIdentity() {
	for Answer in [false, "1", 1.0, 2, "true", ""] {
		W := _LORR_Started((W) => 0)
		try {
			AssertEqual(true, W.Owner.ObserveReady())
			W.LiveAnswer := Answer
			AssertEqual(false, W.Owner.IdentityReady(), "probe answer " . A_Index)
			W.LiveAnswer := true
			AssertEqual(true, W.Owner.IdentityReady(), "an earlier refusal is not kept")
		} finally W.Close()
	}
	W := _LORR_Started((W) => 0)
	try {
		AssertEqual(true, W.Owner.ObserveReady())
		W.LiveAnswer := OSError("no table")
		AssertEqual(false, W.Owner.IdentityReady())
		AssertEqual("live identity: OSError: no table", _LORO_Join(W.Errors, "|"))
		; The real probe: process 5002 of the receipt is no listener of this computer.
		W.Owner.Options.Delete("live_identity")
		AssertEqual(false, W.Owner.IdentityReady(), "the default probe asks Windows")
		AssertEqual(1, W.Errors.Length)
	} finally W.Close()
	for Row in [["current", 1], ["live", 1], ["current", 2]]
		for Kind in ["stop", "refused stop", "end", "held end", "pause", "stale"] {
			Label := Kind . " during " . Row[1] . " " . Row[2]
			W := _LORR_Started((W) => 0)
			try {
				AssertEqual(true, W.Owner.ObserveReady())
				W.At(Row[1], _LORO_Withdrawals(W)[Kind], Row[2])
				AssertEqual(false, W.Owner.IdentityReady(), Label)
				AssertEqual(Row[1] == "current" && Row[2] == 1 ? 0 : 1, W.Counts.Get("live", 0), Label)
				AssertEqual(0, W.Errors.Length, Label)
				if InStr(Kind, "refused") || InStr(Kind, "held") {
					Asked := W.Counts["current"]
					AssertEqual(false, W.Owner.IdentityReady(), Label . ": a held cleanup authorizes no request")
					AssertEqual(Asked, W.Counts["current"], Label)
				}
			} finally W.Close()
		}
}
Test("owned runtime receipts: a request needs a live, current and strict identity (ollama-runtime-ready-publication)", _LORR_LiveIdentity)





; ===============================
; ===============================
; ======= 3/ Receipt File =======
; ===============================
; ===============================

_LORR_ReceiptFile() {
	Root := A_Temp . "\ergopti_lorr_" . A_TickCount . "_" . Random(1000, 9999)
	Path := Root . "\.runtime-" . _LORO_Digits("7", 32) . ".json"
	Owner := _LORO_World().Owner
	Target := Map("managed_root", Root, "runtime_ticket", _LORO_Digits("7", 32))
	DirCreate(Root)
	try {
		AssertEqual(false, Owner._NativeReadReady(Target), "no file yet")
		FileAppend('{"a":1}', Path, "UTF-8-RAW")
		Observation := Owner._NativeReadReady(Target)
		AssertEqual(2, Observation.Count)
		AssertEqual(1, Observation["receipt"]["a"])
		; sha256 of the seven bytes {"a":1}
		AssertEqual("015abd7f5cc57a2dd94b7590f04ad8084273905ee33ec5cebeae62276a97f862", Observation["image_sha256"])
		; 4096 bytes is the largest receipt read.
		for Row in [[4096, true], [4097, false]] {
			FileDelete(Path)
			FileAppend('{"a":1}' . _LORO_Digits(" ", Row[1] - 7), Path, "UTF-8-RAW")
			AssertEqual(Row[1], FileGetSize(Path))
			Observation := Owner._NativeReadReady(Target)
			AssertEqual(Row[2], Observation is Map, Row[1] . " bytes")
			if !Row[2]
				AssertEqual(false, Observation)
		}
	} finally DirDelete(Root, true)
}
Test("owned runtime receipts: the receipt file is read whole, up to 4096 bytes (ollama-runtime-receipt-content)", _LORR_ReceiptFile)

/** Without its port, both readings use the launcher's file under the managed root. */
_LORR_DefaultReader() {
	Root := A_Temp . "\ergopti_lorr_default_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Root)
	try {
		for Observed in [true, false] {
			W := _LORO_World()
			W.Owner.Options.Delete("read_ready")
			W.Target["managed_root"] := Root, W.Target["models_dir"] := Root . "\models"
			try {
				AssertEqual(true, W.Run())
				AssertEqual(false, W.Owner.ObserveReady(), "no receipt was written yet")
				Text := ""
				for Name, Value in W.Receipt
					Text .= (Text == "" ? "{" : ",") . '"' . Name . '":'
						. (Name == "leases_held" ? "true" : Value is Integer ? Value : '"' . Value . '"')
				Path := Root . "\.runtime-" . _LORO_Digits("7", 32) . ".json"
				if FileExist(Path)
					FileDelete(Path)
				FileAppend(Text . "}", Path, "UTF-8-RAW")
				if Observed
					AssertEqual(true, W.Owner.ObserveReady(), "the launcher's own file is admitted")
				AssertEqual(true, W.Owner.Stop())
				AssertEqual("2a1b2c3d:2123456789abcdef", W.RetiredTarget["ready_file_identity"])
				AssertEqual(CryptoSha256(Text . "}"), W.RetiredTarget["ready_image_sha256"])
				FileDelete(Path)
			} finally W.Close()
		}
	} finally DirDelete(Root, true)
}
Test("owned runtime receipts: the launcher's file is the default receipt (ollama-runtime-receipt-content)", _LORR_DefaultReader)

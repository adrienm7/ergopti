; tests/unit/ai/servers/test_ollama_managed_install_receipts.ahk

; ==============================================================================
; MODULE: Managed Ollama Install Receipt Tests
; DESCRIPTION:
; Walks the managed Ollama install from its download to the runtime start: the
; exact request of each action, the receipts that stop it, and a source
; withdrawn or a flow cancelled during each one.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================================================
; ========================================================
; ======= 1/ Download, preparation and publication =======
; ========================================================
; ========================================================

_NBF_Requests(Rig) {
	Rig.Reach("inspect")
	Rig.Now := 1200
	AssertEqual(true, Rig.Finish(Map("ok", true, "phase", "missing")))
	Download := Rig.Files.Last()["request"]
	_NBF_AssertTicket(Download["TicketId"])
	_NFP_AssertMap(Map("ManagedRoot", "C:\managed", "ReleaseHost", "github.example", "TicketId", Download["TicketId"],
		"StartedTick", 1200), Download, "download request")
	AssertEqual(2, Rig.Flow.Plan["download"].Count, "the captured plan is not edited")
	AssertEqual(true, Rig.Finish(Map("ok", true, "phase", "downloaded", "archive", "C:\managed\a.zip")))
	AssertEqual(0, Rig.Logged("Automatic proxy configuration unusable", "WARNING"))
	Prepare := Rig.Files.Last()["request"]
	_NBF_AssertTicket(Prepare["TicketId"])
	AssertTrue(Prepare["TicketId"] != Download["TicketId"], "each step owns its own ticket")
	_NFP_AssertMap(Map("ManagedRoot", "C:\managed", "CataloguePath", "C:\catalogue.json", "CatalogueSha256", _NBF_DIGEST,
		"AssetId", "windows-amd64", "TicketId", Prepare["TicketId"], "ArchivePath", "C:\managed\a.zip"), Prepare, "preparation request")
	AssertEqual(true, Rig.Finish(Rig.Prepared()))
	_NFP_AssertMap(Map("ManagedRoot", "C:\managed", "TicketId", "11111111111111111111111111111111",
		"StageIdentity", "23456789:2345678901234567", "ManifestSha256", _NBF_MANIFEST), Rig.Files.Last()["request"], "publication request")
	; The published leaf keeps the identities the preparation proved.
	Published := Rig.Published()
	Published["root_identity"] := "claimed by the publication", Published["manifest_sha256"] := "claimed too"
	Rig.Now := 3000
	AssertEqual(true, Rig.Finish(Published))
	AssertEqual("inspect download prepare publish", Rig.Actions())
	AssertEqual(1, Rig.Runtime.Starts.Length)
	Target := Rig.Runtime.Starts[1]["target"]
	_NBF_AssertTicket(Target["runtime_ticket"])
	_NFP_AssertMap(Map("managed_root", "C:\managed", "version_path", "C:\managed\versions\v",
		"executable", "C:\managed\versions\v\ollama.exe", "root_identity", "12345678:1234567890123456",
		"version_identity", "34567890:3456789012345678", "ticket", "22222222222222222222222222222222",
		"manifest_sha256", _NBF_MANIFEST, "runtime_ticket", Target["runtime_ticket"], "port", 23456,
		"origin", "http://127.0.0.1:23456", "models_dir", "C:\managed\models", "started_tick", 3000, "deadline_ms", 7000),
		Target, "runtime target")
	AssertEqual("install", Rig.Consents[1])
	AssertEqual("start", Rig.Consents[2])
	AssertEqual(2, Rig.Consents.Length)
	for Name in ["authorize", "is_current"] {
		Rig.CurrentValue := true
		AssertEqual(true, Rig.Runtime.Starts[1]["authority"][Name].Call(Target))
		Rig.CurrentValue := false
		AssertEqual(false, Rig.Runtime.Starts[1]["authority"][Name].Call(Target), "a withdrawn source starts no server")
	}
}
Test("managed install steps: each action carries the receipt of the one before it", _NBF_With.Bind(_NBF_Requests))

_NBF_PacFallback(Rig) {
	Rig.Reach("download")
	Rig.Finish(Map("ok", true, "phase", "downloaded", "archive", "C:\managed\a.zip", "pac_fallback_stage", "pac_fetch"))
	AssertEqual(1, Rig.Logged("Automatic proxy configuration unusable at pac_fetch; the download went direct.", "WARNING"))
	AssertEqual("inspect download prepare", Rig.Actions(), "the fallback still installs")
}
Test("managed install steps: a download that bypassed an unusable proxy script says so", _NBF_With.Bind(_NBF_PacFallback))

_NBF_StepRefusals() {
	; Step, phase of its own receipt, failure name.
	for Step in [["download", "downloaded", "download"], ["prepare", "prepared", "preparation"], ["publish", "published", "publication"]] {
		for Row in [[true, 1, true], ["1", 0, true], [true, 0, false], [true, "0", true]] {
			Rig := _NBF_Rig()
			try {
				Rig.Reach(Step[1])
				Receipt := Rig.Published()
				Receipt["ok"] := Row[1], Receipt["phase"] := Row[3] ? Step[2] : "refused", Receipt["archive"] := "C:\managed\a.zip"
				Receipt["stage_identity"] := "23456789:2345678901234567"
				Receipt["failure_evidence"] := "stage=file_write reason=download win32=112 There is not enough space on the disk."
				Runs := Rig.Files.Runs.Length
				AssertEqual(false, Rig.Finish(Receipt, Row[2]))
				Rig.AssertFailed(Step[3], "ollama.install_error.disk_full", Step[1] . " receipt " . A_Index)
				AssertEqual(1, Rig.Logged("Managed install failure of class disk_full: stage=file_write", "ERROR"), "the evidence is logged")
				AssertEqual(Runs, Rig.Files.Runs.Length, "no later step runs")
				AssertEqual(0, Rig.Runtime.Starts.Length)
			} finally Rig.Close()
		}
		; Without any evidence the cause is unknown, never guessed.
		for Receipt in [0, Map("ok", false), Map("ok", false, "failure_evidence", ""), Map("ok", false, "failure_evidence", 112)] {
			Rig := _NBF_Rig()
			try {
				Rig.Reach(Step[1])
				Rig.Finish(Receipt, 1)
				Rig.AssertFailed(Step[3], "ollama.install_error.unknown", Step[1] . " evidence " . A_Index)
				AssertEqual(1, Rig.Logged("Managed install failure of class unknown: receipt_without_evidence.", "ERROR"))
			} finally Rig.Close()
		}
	}
}
Test("managed install steps: a refused step names its phase and its cause", _NBF_StepRefusals)

_NBF_DispatchRefused() {
	for Answer in [false, "1", 2] {
		Rig := _NBF_Rig()
		try {
			Rig.Files.Admit := Answer
			AssertEqual(false, Rig.Flow.Begin())
			Rig.AssertFailed("file_dispatch", "ollama.runtime_repair_failed", "dispatch answer " . A_Index)
		} finally Rig.Close()
	}
	Rig := _NBF_Rig()
	try {
		Rig.Reach("inspect")
		Rig.Files.Admit := false
		AssertEqual(false, Rig.Finish(Map("ok", true, "phase", "missing")), "a refused download is reported to the inspection")
		Rig.AssertFailed("file_dispatch", "ollama.runtime_repair_failed", "a refused download")
	} finally Rig.Close()
}
Test("managed install steps: a helper that refuses the dispatch fails the flow", _NBF_DispatchRefused)

_NBF_WithdrawnAtEachStep() {
	; A receipt can be exact and its source gone: nothing after it may run.
	for Step in ["inspect", "download", "prepare", "publish"] {
		Rig := _NBF_Rig()
		try {
			Rig.Reach(Step)
			Runs := Rig.Files.Runs.Length
			Rig.CurrentValue := false
			Receipt := Rig.Published(), Receipt["archive"] := "C:\managed\a.zip"
			Receipt["phase"] := Map("inspect", "missing", "download", "downloaded", "prepare", "prepared", "publish", "published")[Step]
			Rig.Finish(Receipt)
			AssertEqual(Runs, Rig.Files.Runs.Length, Step . " is the last step of a withdrawn source")
			AssertEqual(0, Rig.Runtime.Starts.Length)
			AssertTrue(Rig.Flow.Cancelled)
			AssertEqual(0, Rig.Ready)
		} finally Rig.Close()
	}
}
Test("managed install steps: a source withdrawn during a step runs no later one", _NBF_WithdrawnAtEachStep)

_NBF_CancelledAtEachStep() {
	for Step in ["inspect", "download", "prepare", "publish"] {
		Rig := _NBF_Rig()
		try {
			Rig.Reach(Step)
			Runs := Rig.Files.Runs.Length
			AssertEqual(true, Rig.Flow.Cancel(), Step . " is cancelled with its helper")
			AssertEqual(1, Rig.Files.Cancels)
			Receipt := Rig.Published(), Receipt["archive"] := "C:\managed\a.zip"
			Receipt["phase"] := Map("inspect", "missing", "download", "downloaded", "prepare", "prepared", "publish", "published")[Step]
			AssertEqual(false, Rig.Finish(Receipt), "a late receipt of " . Step . " changes nothing")
			AssertEqual(Runs, Rig.Files.Runs.Length)
			AssertEqual(0, Rig.Runtime.Starts.Length)
			AssertEqual(0, Rig.Failures.Length, "a cancelled step reports no failure")
			AssertEqual(0, Rig.Ready)
		} finally Rig.Close()
	}
}
Test("managed install steps: a cancellation during a step ignores its late receipt", _NBF_CancelledAtEachStep)

_NBF_StartRefused() {
	for Answer in [false, "1", 2] {
		Rig := _NBF_Rig()
		try {
			Rig.Runtime.Admit := Answer
			Rig.Flow.Begin()
			AssertEqual(false, Rig.Finish(Rig.Published()))
			Rig.AssertFailed("runtime_start", "ollama.runtime_repair_failed", "start answer " . A_Index)
		} finally Rig.Close()
	}
	Rig := _NBF_Rig()
	try {
		Rig.Decline := "start"
		Rig.Flow.Begin()
		Rig.Finish(Rig.Published())
		AssertEqual(0, Rig.Runtime.Starts.Length)
		Rig.AssertDeclined("a declined start")
	} finally Rig.Close()
}
Test("managed install steps: only an accepted runtime launch is polled", _NBF_StartRefused)

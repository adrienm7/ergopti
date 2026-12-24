; tests/unit/ai/servers/test_ollama_managed_install_steps.ahk

; ==============================================================================
; MODULE: Managed Ollama Install Step Tests
; DESCRIPTION:
; Walks the managed Ollama install one file action at a time: the exact request
; of each step, the receipts that stop it, the consents, the free-space check,
; the private cleanup and the runtime target handed to the start.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Stepped rig =======
; ==============================
; ==============================

global _NBF_DIGEST := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
global _NBF_MANIFEST := "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
global _NBF_IMAGE := "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"

/** A file port that holds each action until the test delivers its receipt. */
class _NBF_Files {
	__New() {
		this.Runs := []
		this.Owned := false
		this.Admit := true
		this.CancelAnswer := true
		this.Cancels := 0
		this.Tail := ""
		this.Tails := []
	}
	HasOwner() {
		return this.Owned
	}
	Cancel() {
		this.Cancels += 1
		if this.CancelAnswer is Integer && this.CancelAnswer == true
			this.Owned := false
		return this.CancelAnswer
	}
	Run(Action, Request, Authority, Done) {
		this.Runs.Push(Map("action", Action, "request", Request, "authority", Authority, "done", Done))
		this.Owned := this.Admit is Integer && this.Admit == true
		return this.Admit
	}
	OutputTail(Action, Ticket, MaxBytes) {
		this.Tails.Push([Action, Ticket, MaxBytes])
		if this.Tail is Error
			throw this.Tail
		return this.Tail
	}
	Last() {
		return this.Runs[this.Runs.Length]
	}
}

/** A runtime owner whose readiness, identity and stop the test decides. */
class _NBF_Runtime {
	__New() {
		this.Starts := []
		this.Owned := false
		this.Admit := true
		this.StopAnswer := true
		this.Stops := 0
		this.Observes := 0
		this.Identity := true
		this.Generation := 1
		this.Record := 0
	}
	Start(Target, Authority, Ready, Exit) {
		this.Starts.Push(Map("target", Target, "authority", Authority, "ready", Ready, "exit", Exit))
		this.Owned := this.Admit is Integer && this.Admit == true
		this.Record := Map("target", Target.Clone(), "accepted", true, "ready", false, "cancelled", false, "terminal", false,
			"ready_image_sha256", _NBF_IMAGE)
		return this.Admit
	}
	ObserveReady() {
		this.Observes += 1
		return false
	}
	Stop() {
		if this.Owned
			this.Stops += 1
		if this.StopAnswer is Integer && this.StopAnswer == true
			this.Owned := false
		return this.StopAnswer
	}
	HasOwner() {
		return this.Owned
	}
	IdentityReady() {
		return this.Identity
	}
}

/** One flow over the two fakes, with its logs, callbacks and dependency state. */
class _NBF_Rig {
	__New(Model := "", Silent := false) {
		global _LLM_Deps_Epoch, LLM_OLLAMA_BASE_URL, _LLM_Deps_State, _LLM_Deps_Checking, _LLM_Deps_FailureMessage
		global _LLM_ManagedBootstrap, LLM_PULL_PERCENT_LISTENER, _TimingsCache
		this.Saved := [_LLM_Deps_Epoch, LLM_OLLAMA_BASE_URL, _LLM_Deps_State, _LLM_Deps_Checking, _LLM_Deps_FailureMessage,
			_LLM_ManagedBootstrap, LLM_PULL_PERCENT_LISTENER, _TimingsCache]
		if !(_TimingsCache is Map)
			TimingsLoadShared()
		_LLM_Deps_Epoch := 7301
		LLM_OLLAMA_BASE_URL := "http://localhost:23456"
		_LLM_Deps_State := "pending"
		_LLM_Deps_Checking := true
		_LLM_Deps_FailureMessage := ""
		_LLM_ManagedBootstrap := 0
		LLM_PULL_PERCENT_LISTENER := 0
		this.Files := _NBF_Files()
		this.Runtime := _NBF_Runtime()
		this.Now := 1000
		this.CurrentValue := true
		this.Consents := []
		this.Decline := ""
		this.FreeBytes := 450
		this.FreeRoots := []
		this.Versions := []
		this.Models := []
		this.Pulls := []
		this.PullAnswer := true
		this.Leaves := []
		this.Ready := 0
		this.Failures := []
		this.Lines := []
		LoggerSetTestSink((Line) => this.Lines.Push(Line))
		this.Port := Map("files", this.Files, "runtime", this.Runtime, "plan", Map("ManagedRoot", "C:\managed",
				"CataloguePath", "C:\catalogue.json", "CatalogueSha256", _NBF_DIGEST, "AssetId", "windows-amd64",
				"port", 23456, "version", "0.24.0", "deadline_ms", 9000, "pull_deadline_ms", 50000,
				"free_space", Map("asset_bytes", 100, "unpacked_bytes", 300, "margin_bytes", 50),
				"download", Map("ManagedRoot", "C:\managed", "ReleaseHost", "github.example")),
			"current", (*) => this.CurrentValue, "clock", (*) => this.Now, "consent", ObjBindMethod(this, "Consent"),
			"free_bytes", ObjBindMethod(this, "Free"), "version", (Done) => this.Versions.Push(Done),
			"models", (Done) => this.Models.Push(Done), "pull", ObjBindMethod(this, "Pull"),
			"version_leaves", (*) => this.Leaves)
		this.Flow := OllamaManagedBootstrap(Model, 7301, (*) => this.Ready += 1, (Message, *) => this.Failures.Push(Message),
			this.Port, Silent)
	}
	Consent(Kind, Model) {
		this.Consents.Push(Kind . (Model == "" ? "" : ":" . Model))
		if this.HasOwnProp("OnConsent")
			this.OnConsent.Call(Kind)
		return this.HasOwnProp("ConsentAnswer") ? this.ConsentAnswer : Kind != this.Decline
	}
	Free(Root) {
		this.FreeRoots.Push(Root)
		if this.FreeBytes is Error
			throw this.FreeBytes
		return this.FreeBytes
	}
	Pull(Target, Model, Done) {
		this.Pulls.Push(Map("target", Target, "model", Model, "done", Done))
		return this.PullAnswer
	}
	/** Delivers the running action's receipt, then its completion. */
	Finish(Receipt, ExitCode := 0) {
		Run := this.Files.Last()
		this.Files.Owned := false
		this.Flow.LastReceipt := Receipt
		return Run["done"].Call(Map("exit", ExitCode))
	}
	/** Runs the steps up to the named action, which is left running. */
	Reach(Action) {
		this.Flow.Begin()
		if Action == "inspect"
			return
		this.Finish(Map("ok", true, "phase", "missing"))
		if Action == "download"
			return
		this.Finish(Map("ok", true, "phase", "downloaded", "archive", "C:\managed\a.zip"))
		if Action == "prepare"
			return
		this.Finish(this.Prepared())
	}
	Prepared() {
		return Map("ok", true, "phase", "prepared", "ticket", "11111111111111111111111111111111",
			"root_identity", "12345678:1234567890123456", "stage_identity", "23456789:2345678901234567",
			"manifest_sha256", _NBF_MANIFEST)
	}
	Published() {
		return Map("ok", true, "phase", "published", "ticket", "22222222222222222222222222222222",
			"root_identity", "12345678:1234567890123456", "version_identity", "34567890:3456789012345678",
			"manifest_sha256", _NBF_MANIFEST, "version_path", "C:\managed\versions\v", "executable", "C:\managed\versions\v\ollama.exe")
	}
	/** Starts the installed runtime; the server has not answered yet. */
	Launch() {
		this.Flow.Begin()
		this.Finish(this.Published())
		if IsObject(this.Flow.Timer)
			SetTimer(this.Flow.Timer, 0)
	}
	/** Publishes the running server's receipt. */
	Answer(Relay := "not_applicable") {
		this.Runtime.Record["ready"] := true
		return this.Runtime.Starts[1]["ready"].Call(this.Runtime.Starts[1]["target"].Clone(),
			Map("ready_file_identity", "45678901:4567890123456789", "proxy_relay", Relay))
	}
	Version(Text := "0.24.0") {
		return this.Versions[this.Versions.Length].Call(Map("ok", true, "status", 200, "body", '{"version":"' . Text . '"}'))
	}
	Tags(Names*) {
		Set := Map()
		for Name in Names
			Set[LLM_LocalModelNormalize(Name)] := true
		return this.Models[this.Models.Length].Call(Map("ok", true, "names", Set))
	}
	/** An installed runtime that answered, with the poll driven by hand. */
	MakeReady() {
		this.Launch()
		this.Answer()
		this.Version()
		if this.Flow.Model != ""
			this.Tags(this.Flow.Model)
		if IsObject(this.Flow.Timer)
			SetTimer(this.Flow.Timer, 0)
	}
	Actions() {
		Text := ""
		for Run in this.Files.Runs
			Text .= (Text == "" ? "" : " ") . Run["action"]
		return Text
	}
	/** The number of log lines holding Text at Level. */
	Logged(Text, Level) {
		Count := 0
		for Line in this.Lines
			if InStr(Line, Text, true) && InStr(Line, "[" . Level . "]")
				Count += 1
		return Count
	}
	AssertFailed(Phase, Key, Label := "", Level := "ERROR") {
		global _LLM_Deps_FailureMessage, _LLM_Deps_State
		AssertEqual(1, this.Logged("Managed bootstrap failed at " . Phase . ";", Level), Label . " fails at " . Phase)
		AssertEqual(1, this.Failures.Length, Label . " tells its caller once")
		AssertEqual(t(Key), this.Failures[1], Label . " shows its own message")
		AssertEqual("failed", _LLM_Deps_State)
		AssertTrue(this.Flow.Failed && this.Flow.Cancelled, Label . " ends the flow")
		AssertEqual(0, this.Ready, Label . " is never ready")
	}
	AssertDeclined(Label := "") {
		global _LLM_Deps_State, _LLM_Deps_Checking
		AssertEqual(0, this.Failures.Length, Label . " is no failure")
		AssertTrue(this.Flow.Cancelled, Label . " ends the flow")
		AssertFalse(this.Flow.Failed)
		AssertEqual("pending", _LLM_Deps_State)
		AssertEqual(false, _LLM_Deps_Checking, Label . " lets the user try again")
		AssertEqual(0, this.Ready)
	}
	Close() {
		global _LLM_Deps_Epoch, LLM_OLLAMA_BASE_URL, _LLM_Deps_State, _LLM_Deps_Checking, _LLM_Deps_FailureMessage
		global _LLM_ManagedBootstrap, LLM_PULL_PERCENT_LISTENER, _TimingsCache
		LoggerClearTestSink()
		if IsObject(this.Flow.Timer)
			SetTimer(this.Flow.Timer, 0)
		this.Files.CancelAnswer := true, this.Runtime.StopAnswer := true
		this.Flow.Debts := Map(), this.Flow.PullTask := 0
		this.Flow.Cancel()
		_LLM_Deps_Epoch := this.Saved[1], LLM_OLLAMA_BASE_URL := this.Saved[2], _LLM_Deps_State := this.Saved[3]
		_LLM_Deps_Checking := this.Saved[4], _LLM_Deps_FailureMessage := this.Saved[5], _LLM_ManagedBootstrap := this.Saved[6]
		LLM_PULL_PERCENT_LISTENER := this.Saved[7], _TimingsCache := this.Saved[8]
	}
}

/** Runs one case over its own rig and always restores what the rig replaced. */
_NBF_With(Body, Model := "", Silent := false) {
	Rig := _NBF_Rig(Model, Silent)
	try Body.Call(Rig)
	finally Rig.Close()
}

_NBF_AssertTicket(Ticket) {
	AssertTrue(RegExMatch(Ticket, "^[0-9a-f]{32}$") > 0, "the step owns a private ticket: " . Ticket)
	AssertFalse(RegExMatch(Ticket, "^0+$") > 0, "the ticket is not blank")
}





; =========================================
; =========================================
; ======= 2/ Inspection and consent =======
; =========================================
; =========================================

_NBF_Inspection(Rig) {
	AssertEqual(true, Rig.Flow.Begin(), "the inspection is dispatched")
	AssertEqual("inspect", Rig.Actions())
	_NFP_AssertMap(Map("ManagedRoot", "C:\managed", "CataloguePath", "C:\catalogue.json", "CatalogueSha256", _NBF_DIGEST,
		"AssetId", "windows-amd64"), Rig.Files.Last()["request"], "inspection request")
	Authority := Rig.Files.Last()["authority"]
	for Name in ["authorize", "is_current"] {
		Rig.CurrentValue := true
		AssertEqual(true, Authority[Name].Call("inspect", Map()), Name . " follows the live source")
		Rig.CurrentValue := false
		AssertEqual(false, Authority[Name].Call("inspect", Map()), Name . " refuses a withdrawn source")
		; Cleanups outlive their source, for this managed root alone.
		for Action in ["cleanup_partial", "retire_runtime"] {
			AssertEqual(true, Authority[Name].Call(Action, Map("ManagedRoot", "C:\managed")), Action . " of this root")
			AssertEqual(false, Authority[Name].Call(Action, Map("ManagedRoot", "C:\foreign")), Action . " of another root")
			AssertEqual(false, Authority[Name].Call(Action, Map()), Action . " of no root")
		}
	}
	AssertEqual(0, Rig.Consents.Length, "looking asks nothing")
}
Test("managed install steps: the inspection carries the pinned catalogue and asks nothing", _NBF_With.Bind(_NBF_Inspection))

_NBF_InspectionReceipts() {
	for Row in [[0, 0, "inspection"], [Map("ok", true, "phase", "missing"), 1, "inspection"],
			[Map("ok", true, "phase", "missing"), "0", "inspection"], [Map("ok", false, "phase", "missing"), 0, "inspection"],
			[Map("ok", "1", "phase", "missing"), 0, "inspection"], [Map("phase", "missing"), 0, "inspection"],
			[Map("ok", true, "phase", "prepared"), 0, "inspection_receipt"]] {
		Rig := _NBF_Rig()
		try {
			Rig.Reach("inspect")
			AssertEqual(false, Rig.Finish(Row[1], Row[2]))
			Rig.AssertFailed(Row[3], "ollama.runtime_repair_failed", "inspection receipt " . A_Index)
			AssertEqual(0, Rig.Consents.Length, "a failed inspection offers nothing")
			AssertEqual("inspect", Rig.Actions())
		} finally Rig.Close()
	}
}
Test("managed install steps: an inexact inspection receipt stops the flow", _NBF_InspectionReceipts)

_NBF_ConsentAnswers() {
	for Answer in [false, "1", 2, ""] {
		Rig := _NBF_Rig()
		try {
			Rig.ConsentAnswer := Answer
			Rig.Reach("inspect")
			Rig.Finish(Map("ok", true, "phase", "missing"))
			AssertEqual("inspect", Rig.Actions(), "answer " . A_Index . " downloads nothing")
			AssertEqual(0, Rig.FreeRoots.Length)
			Rig.AssertDeclined("answer " . A_Index)
		} finally Rig.Close()
	}
	; The source goes while the question is open.
	Rig := _NBF_Rig()
	try {
		Rig.OnConsent := (Kind) => Rig.CurrentValue := false
		Rig.Reach("inspect")
		Rig.Finish(Map("ok", true, "phase", "missing"))
		AssertEqual("inspect", Rig.Actions())
		Rig.AssertDeclined("an answer to a withdrawn question")
	} finally Rig.Close()
	; A source already gone is not asked about.
	Rig := _NBF_Rig()
	try {
		AssertEqual(true, Rig.Flow._Consent("install"))
		Rig.CurrentValue := false
		AssertEqual(false, Rig.Flow._Consent("install"))
		AssertEqual(1, Rig.Consents.Length, "a withdrawn source opens no question")
	} finally Rig.Close()
}
Test("managed install steps: only an exact consent downloads", _NBF_ConsentAnswers)

_NBF_SilentRestart() {
	; The silent restart of an AI already on starts what is installed and no more.
	Rig := _NBF_Rig("qwen3:0.6b", true)
	try {
		Rig.Launch()
		AssertEqual(0, Rig.Consents.Length, "a silent restart asks nothing")
		AssertEqual(1, Rig.Runtime.Starts.Length)
		Rig.Answer(), Rig.Version(), Rig.Tags()
		AssertEqual(1, Rig.Ready, "a missing model does not stop the restart")
		AssertEqual(0, Rig.Pulls.Length, "nor is it downloaded")
		AssertEqual(false, Rig.Flow.Silent, "once ready, the questions come back")
	} finally Rig.Close()
	Rig := _NBF_Rig("", true)
	try {
		Rig.Reach("inspect")
		Rig.Finish(Map("ok", true, "phase", "missing"))
		AssertEqual("inspect", Rig.Actions(), "a silent restart installs nothing")
		AssertEqual(0, Rig.Consents.Length)
		Rig.AssertDeclined("a missing runtime")
	} finally Rig.Close()
}
Test("managed install steps: a silent restart starts the installed runtime and nothing else", _NBF_SilentRestart)





; =============================
; =============================
; ======= 3/ Free space =======
; =============================
; =============================

_NBF_FreeSpace() {
	for Row in [[449, false], [450, true], [451, true]] {
		Rig := _NBF_Rig()
		try {
			Rig.FreeBytes := Row[1]
			Rig.Reach("inspect")
			AssertEqual(Row[2], Rig.Finish(Map("ok", true, "phase", "missing")), Row[1] . " free bytes")
			AssertEqual(1, Rig.FreeRoots.Length)
			AssertEqual("C:\managed", Rig.FreeRoots[1])
			AssertEqual(Row[2] ? "inspect download" : "inspect", Rig.Actions())
			if !Row[2] {
				Rig.AssertFailed("free_space", "ollama.install_error.disk_full", "a full volume")
				AssertEqual(1, Rig.Logged("has 449 free bytes; the runtime needs 450.", "ERROR"), "the log names both sizes")
			}
		} finally Rig.Close()
	}
	Rig := _NBF_Rig()
	try {
		Rig.FreeBytes := OSError("volume gone")
		Rig.Reach("inspect")
		AssertEqual(false, Rig.Finish(Map("ok", true, "phase", "missing")))
		Rig.AssertFailed("free_space_unreadable", "ollama.install_error.unknown", "an unreadable volume")
		AssertEqual("inspect", Rig.Actions())
	} finally Rig.Close()
}
Test("managed install steps: the download needs the archive, its unpacked size and the margin", _NBF_FreeSpace)





; ========================================================
; ========================================================
; ======= 4/ Download, preparation and publication =======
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

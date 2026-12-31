; diagnostics/engine/field_run/field_run.ahk

; ==============================================================================
; MODULE: Developer Field Run (Windows)
; DESCRIPTION:
; Runs the driver's Debug tray checks for tools/dev/field-report/collect-windows-field-report.ps1
; with no person: the collector writes a request file in the clone's field run
; folder, this developer driver picks it up, runs each declared step without
; its window, writes one result per step and a done marker, and the collector
; copies them. The protocol (files, verdicts, refusal reasons, identifiers,
; required keys) is _shared/diagnostics/data/field_run_protocol.json, the one the macOS
; field run (macos/diagnostics/engine/field_run/field_run.lua) and the Linux one implement; the steps
; are windows/diagnostics/data/field_run_steps.json.
;
; FEATURES & RATIONALE:
; 1. Developer source mode only, like macOS: an installed driver never runs
;    checks a file in a folder asked for, and the composer check installs and
;    removes a layout.
; 2. One run at a time. A request arriving while a run is going is refused as
;    busy, a request whose results folder exists as a duplicate, and a request
;    that does not parse names its reason in refused.json.
; 3. Every step settles once: its own deadline (never past the request's) is a
;    timeout verdict, a late answer is logged and dropped, a step that raises
;    fails with the code "raised".
; 4. Closed values only: a code outside the protocol's code grammar is written
;    as "redacted", so no path, URL or user text reaches a result file.
; 5. Each file is replaced whole (a staged copy then one rename), so the
;    collector never reads half a result.
; 6. A "reload" step reloads the driver on purpose, as macOS and Linux do: it
;    writes the run's state to the resume file and asks the reload owner
;    (ReloadPreservingSuspend). The successor reads the resume file once at its
;    start, records the step with the reload's duration
;    (core/timing/engine/reload_timing.ahk, launch to boot complete) and runs
;    the next step. A reload refused, or accepted and never started, fails by
;    name; a run with no usable resume file is closed as interrupted.
; 7. In-app run (maintainer decision, 2026-11-24): Débogage's « Lancer le
;    field report » hands the session its field check steps in-process
;    (SubmitInApp), with no request file, and watches it through an observer:
;    each step's start and result, then the end of the run. The results land in
;    the same files as a collector's run. Without a clone (an installed
;    driver) the session is started on demand on the installed folder the
;    shared protocol declares (folder.windows, FieldRun_StartInApp). The timed
;    reload is left out (it ends the driver that shows the run) and listed back
;    as not run; the person can cancel the run, which closes it as interrupted.
;    The macOS and Linux sessions share the same rules
;    (_shared/diagnostics/engine/field_run/in_app.lua).
; ==============================================================================

#Requires AutoHotkey v2.0

; 0 until FieldRun_Start creates the session: the init guard of FieldRun_Stop.
global _FieldRun := 0

; Logger tag of every line the field run writes.
global FIELD_RUN_TAG := "FieldRun"

; A JSON value written as it is (true, false), which an AHK value cannot carry.
class FieldRunJsonLiteral {
	__New(Text) {
		this.Text := Text
	}
}





; ==============================
; ==============================
; ======= 1/ Declaration =======
; ==============================
; ==============================

/**
 * Reads and checks the shared protocol; a malformed one stops the caller.
 * @param {String} Path - field_run_protocol.json.
 * @returns {Map}
 */
FieldRun_LoadProtocol(Path) {
	Text := FSReadUtf8Exact(Path)
	if !(Text is String)
		throw Error("The field run protocol could not be read: " . Path)
	Spec := JsonParse(Text)
	if !(Spec is Map) || Spec.Get("schema", 0) != 1
		throw Error("The field run protocol has an unsupported shape.")
	for Key in ["files", "max_request_bytes", "request_id_pattern", "step_id_pattern", "code_pattern",
			"verdicts", "reasons", "step_kinds", "folder", "steps_file", "all_steps", "in_app_prefix", "report"]
		if !Spec.Has(Key)
			throw Error("The field run protocol lacks " . Key . ".")
	for Kind in ["ready", "request", "refused", "running", "results", "accepted", "done", "resume"]
		if !(Spec["files"] is Map) || !RegExMatch(Spec["files"].Get(Kind, ""), "D)^[A-Za-z0-9_.]+$")
			throw Error("The field run file " . Kind . " must be a plain name.")
	if !(Spec["max_request_bytes"] is Integer) || Spec["max_request_bytes"] < 128
		throw Error("The field run request bound must be an integer of at least 128 bytes.")
	Spec["verdict_set"] := _FieldRun_NameSet(Spec["verdicts"], "verdicts")
	Spec["reason_set"] := _FieldRun_NameSet(Spec["reasons"], "reasons")
	Spec["kind_set"] := _FieldRun_NameSet(Spec["step_kinds"], "step_kinds")
	for Verdict in ["pass", "fail", "timeout"]
		if !Spec["verdict_set"].Has(Verdict)
			throw Error("The field run verdict " . Verdict . " is not declared.")
	for Reason in ["malformed", "unknown_step", "bad_deadline", "busy", "duplicate_request"]
		if !Spec["reason_set"].Has(Reason)
			throw Error("The field run refusal reason " . Reason . " is not declared.")
	return Spec
}

; A set of unique nonempty names; a duplicate or empty name stops the caller.
_FieldRun_NameSet(Names, Label) {
	if !(Names is Array) || Names.Length == 0
		throw Error("The field run " . Label . " must be a nonempty list.")
	Set := Map()
	for Name in Names {
		if !(Name is String) || Name == "" || Set.Has(Name)
			throw Error("The field run " . Label . " hold an invalid or duplicate name.")
		Set[Name] := true
	}
	return Set
}

/**
 * Reads and checks this driver's steps; a step without a runner stops the caller.
 * @param {String} Path - windows/diagnostics/data/field_run_steps.json.
 * @param {Map} Spec - From FieldRun_LoadProtocol.
 * @param {Map} Runners - Check name -> runner.
 * @returns {Map} "steps" (Array of Map), "by_id" (Map), "deadline" (Map default, min, max).
 */
FieldRun_LoadSteps(Path, Spec, Runners) {
	Text := FSReadUtf8Exact(Path)
	if !(Text is String)
		throw Error("The field run steps could not be read: " . Path)
	Declared := JsonParse(Text)
	if !(Declared is Map) || !(Declared.Get("steps", 0) is Array) || Declared["steps"].Length == 0
		throw Error("The field run steps must be a nonempty list.")
	Deadline := Declared.Get("deadline_seconds", 0)
	if !(Deadline is Map)
		throw Error("The field run steps declare no request deadline.")
	for Key in ["default", "min", "max"]
		if !(Deadline.Get(Key, "") is Integer) || Deadline[Key] <= 0
			throw Error("The field run request deadline " . Key . " must be a positive integer.")
	if Deadline["min"] > Deadline["default"] || Deadline["default"] > Deadline["max"]
		throw Error("The field run request deadline default must lie between its min and max.")
	ById := Map()
	for Step in Declared["steps"] {
		Id := (Step is Map) ? Step.Get("id", "") : ""
		if !RegExMatch(Id, "D)" . Spec["step_id_pattern"]) || Id == Spec["all_steps"] || ById.Has(Id)
			throw Error("The field run step identity " . Id . " is invalid or repeated.")
		Kind := Step.Get("kind", "")
		if !Spec["kind_set"].Has(Kind) || (Kind != "field_check" && Kind != "reload")
			throw Error("The field run step " . Id . " has a kind this driver does not run.")
		if (Kind == "field_check") && !Runners.Has(Step.Get("check", ""))
			throw Error("The field run step " . Id . " names a check without a runner.")
		if !(Step.Get("deadline_seconds", "") is Integer) || Step["deadline_seconds"] <= 0
			throw Error("The field run step " . Id . " has no positive deadline.")
		ById[Id] := Step
	}
	return Map("steps", Declared["steps"], "by_id", ById, "deadline", Deadline)
}

/**
 * Parses one request; a refusal sets Reason and returns 0.
 * @param {Map} Spec - The protocol.
 * @param {Map} Steps - From FieldRun_LoadSteps.
 * @param {Any} Text - The request file's text, or false when unreadable or too large.
 * @param {VarRef} Reason - Receives the refusal reason.
 * @param {VarRef} Echoed - Receives the request identifier when it is valid.
 * @returns {Map|Integer} "request_id", "steps" (Array of Map), "deadline_seconds"; 0 on a refusal.
 */
FieldRun_ParseRequest(Spec, Steps, Text, &Reason, &Echoed) {
	Reason := "malformed", Echoed := ""
	if !(Text is String) || Text == ""
		return 0
	try Request := JsonParse(Text)
	catch
		return 0
	if !(Request is Map)
		return 0
	Id := Request.Get("request_id", "")
	if (Id is String) && RegExMatch(Id, "D)" . Spec["request_id_pattern"])
		Echoed := Id
	Names := Request.Get("steps", 0)
	if Request.Get("schema", 0) != Spec["schema"] || Echoed == "" || !(Names is Array) || Names.Length == 0
		return 0
	Deadline := Request.Has("deadline_seconds") ? Request["deadline_seconds"] : Steps["deadline"]["default"]
	if !(Deadline is Integer) || Deadline < Steps["deadline"]["min"] || Deadline > Steps["deadline"]["max"] {
		Reason := "bad_deadline"
		return 0
	}
	Chosen := []
	if Names.Length == 1 && Names[1] == Spec["all_steps"] {
		Chosen := Steps["steps"]
	} else {
		for Name in Names {
			if !(Name is String) || !Steps["by_id"].Has(Name) {
				Reason := "unknown_step"
				return 0
			}
			Chosen.Push(Steps["by_id"][Name])
		}
	}
	Reason := ""
	return Map("request_id", Echoed, "steps", Chosen, "deadline_seconds", Deadline)
}

/**
 * The code a check's report step becomes: id_state[:value], or "redacted".
 * @param {Map} Spec - The protocol.
 * @param {String} Text - The candidate code.
 * @returns {String}
 */
FieldRun_Code(Spec, Text) {
	return ((Text is String) && RegExMatch(Text, "D)" . Spec["code_pattern"])) ? Text : "redacted"
}

; The verdict and codes of a finished tray check report (ComposerCheck_NewReport);
; the report itself goes on to the in-app run's observer.
_FieldRun_ReportOutcome(Spec, Report, Done) {
	Codes := []
	for Step in Report["steps"]
		Codes.Push(FieldRun_Code(Spec, Step["id"] . "_" . Step["state"] . (Step["value"] != "" ? ":" . Step["value"] : "")))
	Done.Call(ComposerCheck_Passed(Report) ? "pass" : "fail", Codes, Report)
}

/**
 * The runner of each declared check name: Runner(Spec, Done) calls
 * Done(Verdict, Codes) once, now or later.
 * @returns {Map}
 */
FieldRun_Runners() {
	return Map(
		"boot_cost", _FieldRun_RunBootCost,
		"network", (Spec, Done) => NetworkCheck_Run(_FieldRun_ReportOutcome.Bind(Spec, , Done))
			|| Done.Call("fail", ["busy"]),
		"composer", (Spec, Done) => ComposerCheck_Run(_FieldRun_ReportOutcome.Bind(Spec, , Done))
			|| Done.Call("fail", ["busy"]),
		"send_probe", _FieldRun_RunInputProbe.Bind(InputProbe_RunSendComparison, _FieldRun_SendProbeCodes), ; config-key-literal-ok: a step check name
		"hook_probe", _FieldRun_RunInputProbe.Bind(InputProbe_RunHookOrder, _FieldRun_HookProbeCodes)) ; config-key-literal-ok: a step check name
}

/**
 * Runs one input probe of the Tests menu as a step: a notice first asks the
 * person not to type, since the probe types into a window of its own and any
 * key pressed meanwhile spoils it (maintainer, 2026-11-24), then the probe
 * runs once that notice had time to be read.
 * @param {Func} Probe - InputProbe_RunSendComparison or InputProbe_RunHookOrder.
 * @param {Func} CodesFn - Result -> Array of closed codes.
 * @param {Map} Spec - The shared protocol.
 * @param {Func} Done - Settles the step: verdict, codes.
 */
_FieldRun_RunInputProbe(Probe, CodesFn, Spec, Done) {
	NotifierSend(t("field_check.all.input_probe_notice"), Map("title", t("input_probe.title"), "level", "warning"))
	SetTimer(_FieldRun_InputProbeAfterNotice.Bind(Probe, CodesFn, Done), -TimingsGet("ui", "field_run_input_notice_ms"))
}

; The probe itself, once the notice was shown. A probe that could not start
; (busy, paused, keys held, no focus) is a skip with its reason; one the person
; skipped from its window (« Passer ce test ») is a skip that says so.
_FieldRun_InputProbeAfterNotice(Probe, CodesFn, Done) {
	try Result := Probe.Call()
	catch as Err {
		LoggerError(FIELD_RUN_TAG, "Field run input probe raised: {1}", Err.Message)
		return Done.Call("fail", ["raised"])
	}
	if Result["state"] != "done" && Result["reason"] == "skipped"
		return Done.Call("skip", ["skipped_by_person"])
	if Result["state"] != "done"
		return Done.Call("skip", ["not_started_" . Result["reason"]])
	Done.Call(Result["pass"] ? "pass" : "fail", CodesFn.Call(Result))
}

; The send comparison's codes: how many scenario rows ran and how many were exact.
_FieldRun_SendProbeCodes(Result) {
	Exact := 0
	for Row in Result["rows"]
		if InputProbe_RowPasses(Row)
			Exact += 1
	return ["rows_" . Result["rows"].Length, "exact_rows_" . Exact]
}

; The hook check's codes: which hook ran first before and after the SendInput.
_FieldRun_HookProbeCodes(Result) {
	Verdict := Result["verdict"]
	return ["before_" . Verdict["before"], "after_" . Verdict["after"], "rehook_" . Verdict["rehook"]]
}

; The boot that started this driver, against [budgets] boot_total_ms.
_FieldRun_RunBootCost(Spec, Done) {
	Total := Round(BootProfile_CompletedBootMs())
	if Total < 0
		return Done.Call("fail", ["boot_not_complete"])
	Budget := TimingsGet("budgets", "boot_total_ms")
	Done.Call(Total <= Budget ? "pass" : "fail", ["boot_ms_" . Total, "budget_ms_" . Budget])
}





; ============================
; ============================
; ======= 2/ Documents =======
; ============================
; ============================

/**
 * Encodes a Map (in insertion order), an Array, a String, a number or a
 * FieldRunJsonLiteral as JSON.
 * @param {Any} Value
 * @returns {String}
 */
FieldRun_Json(Value) {
	if Value is FieldRunJsonLiteral
		return Value.Text
	if Value is Map {
		Parts := ""
		for Key, Item in Value
			Parts .= (Parts == "" ? "" : ",") . JsonStringLiteral(Key) . ":" . FieldRun_Json(Item)
		return "{" . Parts . "}"
	}
	if Value is Array {
		Parts := ""
		for Item in Value
			Parts .= (Parts == "" ? "" : ",") . FieldRun_Json(Item)
		return "[" . Parts . "]"
	}
	if Value is Number
		return String(Value)
	if Value is String
		return JsonStringLiteral(Value)
	throw TypeError("A field run document holds a value JSON cannot carry.")
}

; One UTC snapshot, as the macOS field run writes it. An optional captured
; instant lets boundary tests format a deterministic value without changing the OS clock.
_FieldRun_IsoNow(NowUtc := unset) {
	if !IsSet(NowUtc)
		NowUtc := A_NowUTC
	return FormatTime(NowUtc, "yyyy-MM-dd") . "T" . FormatTime(NowUtc, "HH:mm:ss") . "Z"
}





; ==========================
; ==========================
; ======= 3/ Session =======
; ==========================
; ==========================

class FieldRunSession {
	/**
	 * @param {Map} Spec - The protocol.
	 * @param {Map} Steps - From FieldRun_LoadSteps.
	 * @param {String} Folder - The field run folder of the clone.
	 * @param {Integer} Pid - This process.
	 * @param {Map} Deps - "poll_ms", "runners", "reload" (asks the reload, true when
	 *   accepted) and "reload_ms" (the reload this boot completed: -1 while the
	 *   boot runs, "" when unmeasured, else its duration).
	 */
	__New(Spec, Steps, Folder, Pid, Deps) {
		this.Spec := Spec
		this.Steps := Steps
		this.Folder := Folder
		this.Pid := Pid
		this.Deps := Deps
		this.Run := 0
		this.PollTimer := 0
		this.Started := false
		this.ResumeRead := false
	}

	Path(Kind) {
		return this.Folder . "\" . this.Spec["files"][Kind]
	}

	/** Prepares the folder, closes a run a reload cut short, then watches for requests. */
	Start() {
		if this.Started
			throw Error("The field run session cannot be started twice.")
		this.Started := true
		FSEnsureDirectoryStrict(this.Path("results"))
		Resumed := this.ReadResume()
		if !IsObject(Resumed)
			this.CloseInterrupted()
		; Held before the poll starts, so no request is taken while it waits.
		this.Run := Resumed
		; A request left from an earlier session was written for a driver that is gone
		if FileExist(this.Path("request")) {
			LoggerWarn(FIELD_RUN_TAG, "A stale field run request was left by an earlier session; removed.")
			FSDelete(this.Path("request"))
		}
		this.PollTimer := ObjBindMethod(this, "Poll")
		SetTimer(this.PollTimer, this.Deps["poll_ms"])
		Ids := []
		for Step in this.Steps["steps"]
			Ids.Push(Step["id"])
		; Published last: it is the collector's readiness receipt
		this.Publish(this.Path("ready"), Map("schema", this.Spec["schema"], "driver", "windows",
			"pid", this.Pid, "steps", Ids))
		; Consumed only now, so a collector always finds the resume file or this
		; successor's readiness while it follows the reload.
		if (this.ResumeRead)
			FSDelete(this.Path("resume"))
		if IsObject(Resumed)
			SetTimer(ObjBindMethod(this, "Resume"), -1)
	}

	/**
	 * Stops watching; a running run is closed as interrupted, unless its own reload stops it.
	 * @param {Map|Integer} Cause - "kind", "reason" of the teardown (FieldRun_ShutdownCause); 0 when unknown.
	 */
	Stop(Cause := 0) {
		if this.PollTimer
			SetTimer(this.PollTimer, 0)
		this.PollTimer := 0
		if IsObject(this.Run) && this.Run.Reloading {
			; The resume file carries the run on in the successor, and the running
			; marker stays for the successor to match it against.
			if this.Run.ActiveStep && this.Run.ActiveStep.Timer
				SetTimer(this.Run.ActiveStep.Timer, 0)
			LoggerInfo(FIELD_RUN_TAG, "Field run {1} suspended for its timed reload.", this.Run.Request["request_id"])
			this.Run := 0
		} else if IsObject(this.Run)
			this.Finish(true, (Cause is Map) ? Cause : Map("kind", "unknown", "reason", "unknown"))
		; A successor may already have published its own readiness: only ours is withdrawn.
		ReadyPid := 0
		try {
			Ready := JsonParse(FSReadUtf8Exact(this.Path("ready")))
			ReadyPid := (Ready is Map) ? Ready.Get("pid", 0) : 0
		}
		if (ReadyPid == this.Pid)
			FSDelete(this.Path("ready"))
	}

	/**
	 * Reads the resume file a timed reload left. An unusable one closes its run
	 * as interrupted, so its collector stops waiting.
	 * @returns {Object|Integer} The suspended run to carry on, or 0.
	 */
	ReadResume() {
		Path := this.Path("resume")
		this.ResumeRead := false
		if !FileExist(Path)
			return 0
		this.ResumeRead := true
		Resume := 0, Running := 0
		try Resume := JsonParse(FSReadUtf8Exact(Path))
		try Running := JsonParse(FSReadUtf8Exact(this.Path("running")))
		Usable := (Resume is Map) && Resume.Get("schema", 0) == this.Spec["schema"]
			&& RegExMatch(Resume.Get("request_id", ""), "D)" . this.Spec["request_id_pattern"])
			&& (Running is Map) && Running.Get("request_id", "") == Resume["request_id"]
			&& (Resume.Get("steps", 0) is Array) && (Resume.Get("index", "") is Integer)
			&& (Resume.Get("deadline_seconds", "") is Integer) && (Resume.Get("elapsed_ms", "") is Integer)
			&& Resume["elapsed_ms"] >= 0 && (Resume.Get("started_at", 0) is String)
			&& (Resume.Get("verdicts", 0) is Map) && (Resume.Get("order", 0) is Array)
			&& (Resume.Get("codes", 0) is Array)
		Steps := []
		if Usable {
			for Id in Resume["steps"] {
				if !(Id is String) || !this.Steps["by_id"].Has(Id) {
					Usable := false
					break
				}
				Steps.Push(this.Steps["by_id"][Id])
			}
		}
		if Usable
			Usable := Resume["index"] >= 1 && Resume["index"] <= Steps.Length
				&& Steps[Resume["index"]]["kind"] == "reload" && Steps[Resume["index"]]["id"] == Resume.Get("step", "")
		if Usable {
			for Id, Verdict in Resume["verdicts"]
				if !this.Steps["by_id"].Has(Id) || !this.Spec["verdict_set"].Has(Verdict)
					Usable := false
		}
		if !Usable {
			LoggerWarn(FIELD_RUN_TAG, "An unusable field run resume file was left; the run is closed as interrupted.")
			return 0
		}
		Request := Map("request_id", Resume["request_id"], "steps", Steps,
			"deadline_seconds", Resume["deadline_seconds"])
		StartTick := A_TickCount - Resume["elapsed_ms"]
		Verdicts := Map()
		for Id, Verdict in Resume["verdicts"]
			Verdicts[Id] := Verdict
		Order := []
		for Id in Resume["order"]
			Order.Push(Id)
		Codes := []
		for Code in Resume["codes"]
			Codes.Push(Code)
		; Only a collector's request reloads (an in-app run lists the reload as not run), so a
		; resumed run has no observer; Notify still reads the field.
		return {Request: Request, Dir: this.Path("results") . "\" . Request["request_id"], Index: Resume["index"],
			Verdicts: Verdicts, Order: Order, StartedAt: Resume["started_at"], StartTick: StartTick,
			DeadlineTick: StartTick + Request["deadline_seconds"] * 1000, ActiveStep: 0, Reloading: false,
			ResumeCodes: Codes, ResumeSince: A_TickCount, Observer: 0}
	}

	/**
	 * Carries on the run its timed reload suspended once this boot is complete:
	 * records the reload step with its duration and runs the next step.
	 */
	Resume() {
		Active := this.Run
		if !IsObject(Active) || Active.ActiveStep
			return
		Step := Active.Request["steps"][Active.Index]
		ReloadMs := this.Deps["reload_ms"].Call()
		; The boot still runs: the reload is judged at its completion.
		if (ReloadMs is Integer) && ReloadMs < 0 && TickElapsed(Active.ResumeSince) < Step["deadline_seconds"] * 1000 {
			SetTimer(ObjBindMethod(this, "Resume"), -this.Deps["poll_ms"])
			return
		}
		Measured := (ReloadMs is Integer) && ReloadMs >= 0
		this.Publish(this.Path("running"), Map("schema", this.Spec["schema"], "request_id", Active.Request["request_id"]))
		; The restart counts against the request deadline.
		if Measured {
			Active.StartTick -= ReloadMs
			Active.DeadlineTick -= ReloadMs
		}
		Codes := ["reloaded"]
		for Code in Active.ResumeCodes
			Codes.Push(Code)
		if !Measured
			Codes.Push("reload_unmeasured")
		LoggerInfo(FIELD_RUN_TAG, "Field run {1} resumed after its timed reload ({2}).", Active.Request["request_id"],
			Measured ? ReloadMs . " ms" : "unmeasured")
		Token := {Step: Step, Settled: false, StartTick: A_TickCount - (Measured ? ReloadMs : 0),
			StartedAt: _FieldRun_IsoNow(), DeadlineMs: Step["deadline_seconds"] * 1000, Timer: 0}
		Active.ActiveStep := Token
		this.Settle(Token, Codes.Length > 1 ? "fail" : "pass", Codes)
	}

	/**
	 * The timed reload: writes the run's state to the resume file and asks the
	 * reload owner. The successor records the step (Resume); a reload refused,
	 * or accepted and never started within the step's deadline, is recorded here.
	 * @param {Object} Token - The step's settlement token.
	 */
	ReloadStep(Token) {
		Active := this.Run
		Ids := []
		for Item in Active.Request["steps"]
			Ids.Push(Item["id"])
		ResumePath := this.Path("resume")
		try this.Publish(ResumePath, Map("schema", this.Spec["schema"], "request_id", Active.Request["request_id"],
			"index", Active.Index, "step", Token.Step["id"], "steps", Ids,
			"deadline_seconds", Active.Request["deadline_seconds"], "started_at", Active.StartedAt,
			"elapsed_ms", TickElapsed(Active.StartTick), "verdicts", Active.Verdicts, "order", Active.Order,
			"codes", []))
		catch as Err {
			LoggerError(FIELD_RUN_TAG, "The field run resume file could not be written: {1}", Err.Message)
			return this.Settle(Token, "fail", ["resume_unwritten"])
		}
		Active.Reloading := true
		LoggerInfo(FIELD_RUN_TAG, "Field run step {1}/{2} '{3}': asking for the timed reload.", Active.Index,
			Active.Request["steps"].Length, Token.Step["id"])
		Accepted := false
		try Accepted := this.Deps["reload"].Call()
		catch as Err
			LoggerError(FIELD_RUN_TAG, "The timed reload raised: {1}", Err.Message)
		if !((Accepted is Integer) && Accepted == 1) {
			Active.Reloading := false
			FSDelete(ResumePath)
			LoggerError(FIELD_RUN_TAG, "The timed reload was refused.")
			return this.Settle(Token, "fail", ["reload_refused"])
		}
		Token.Timer := this.ReloadNotStarted.Bind(this, Token)
		SetTimer(Token.Timer, -Token.DeadlineMs)
	}

	; The reload was accepted but this instance never stopped within the step's deadline.
	ReloadNotStarted(Token) {
		Active := this.Run
		if !IsObject(Active) || !Active.Reloading || Active.ActiveStep !== Token
			return
		Active.Reloading := false
		FSDelete(this.Path("resume"))
		LoggerError(FIELD_RUN_TAG, "The timed reload was accepted but never stopped this driver.")
		Token.Timer := 0
		this.Settle(Token, "timeout", ["reload_not_started"])
	}

	/** Closes the run an earlier session of this driver left open. */
	CloseInterrupted() {
		Path := this.Path("running")
		if !FileExist(Path)
			return
		Id := ""
		try {
			Running := JsonParse(FSReadUtf8Exact(Path))
			Id := (Running is Map) ? Running.Get("request_id", "") : ""
		}
		if (Id is String) && RegExMatch(Id, "D)" . this.Spec["request_id_pattern"]) {
			Done := this.Path("results") . "\" . Id . "\" . this.Spec["files"]["done"]
			if DirExist(this.Path("results") . "\" . Id) && !FileExist(Done) {
				this.Publish(Done, Map("schema", this.Spec["schema"], "request_id", Id, "pid", this.Pid,
					"interrupted", FieldRunJsonLiteral("true"), "finished_at", _FieldRun_IsoNow(),
					"verdicts", Map(), "order", []))
				LoggerWarn(FIELD_RUN_TAG, "Field run {1} was cut short by a reload; closed as interrupted.", Id)
			}
		} else {
			LoggerWarn(FIELD_RUN_TAG, "An unreadable running marker was left by an earlier field run; removed.")
		}
		FSDelete(Path)
	}

	/** Timer: takes one request when no run is going. */
	Poll() {
		if IsObject(this.Run) || !FileExist(this.Path("request"))
			return
		try this.Handle()
		catch as Err
			LoggerError(FIELD_RUN_TAG, "The field run request could not be handled: {1}", Err.Message)
	}

	Handle() {
		Path := this.Path("request")
		Text := FSReadUtf8ExactBounded(Path, this.Spec["max_request_bytes"])
		FSDelete(Path)
		Request := FieldRun_ParseRequest(this.Spec, this.Steps, Text, &Reason, &Echoed)
		if !IsObject(Request)
			return this.Refuse(Echoed, Reason)
		Dir := this.Path("results") . "\" . Request["request_id"]
		if DirExist(Dir)
			return this.Refuse(Request["request_id"], "duplicate_request")
		DirCreate(Dir)
		this.Begin(Request, Dir)
	}

	Refuse(Id, Reason) {
		LoggerWarn(FIELD_RUN_TAG, "Field run request {1} refused: {2}.", Id == "" ? "without an identifier" : Id, Reason)
		; A request without a valid identifier is refused without one, as on macOS and Linux
		Refusal := Map("schema", this.Spec["schema"], "reason", Reason)
		if Id != ""
			Refusal["request_id"] := Id
		this.Publish(this.Path("refused"), Refusal)
	}

	; Observer: the in-app run's (SubmitInApp), 0 for a collector's request.
	Begin(Request, Dir, Observer := 0) {
		Ids := []
		for Step in Request["steps"]
			Ids.Push(Step["id"])
		this.Run := {Request: Request, Dir: Dir, Index: 0, Verdicts: Map(), Order: [],
			StartedAt: _FieldRun_IsoNow(), StartTick: A_TickCount,
			DeadlineTick: A_TickCount + Request["deadline_seconds"] * 1000, ActiveStep: 0, Reloading: false,
			Observer: Observer}
		this.Publish(this.Path("running"), Map("schema", this.Spec["schema"], "request_id", Request["request_id"]))
		this.Publish(Dir . "\" . this.Spec["files"]["accepted"], Map("schema", this.Spec["schema"],
			"request_id", Request["request_id"], "pid", this.Pid, "steps", Ids,
			"deadline_seconds", Request["deadline_seconds"], "started_at", this.Run.StartedAt))
		LoggerStart(FIELD_RUN_TAG, "Field run {1} started: {2} step(s) within {3} s.", Request["request_id"],
			Ids.Length, Request["deadline_seconds"])
		this.Next()
	}

	/** Starts the next step, or closes the run after the last one. */
	Next() {
		Active := this.Run
		if !IsObject(Active)
			return
		Active.Index += 1
		if Active.Index > Active.Request["steps"].Length
			return this.Finish(false)
		Step := Active.Request["steps"][Active.Index]
		LeftMs := Active.DeadlineTick - A_TickCount
		DeadlineMs := Min(Step["deadline_seconds"] * 1000, Max(LeftMs, 1))
		Token := {Step: Step, Settled: false, StartTick: A_TickCount, StartedAt: _FieldRun_IsoNow(),
			DeadlineMs: DeadlineMs, Timer: 0}
		Active.ActiveStep := Token
		LoggerInfo(FIELD_RUN_TAG, "Field run step {1}/{2} '{3}' started.", Active.Index, Active.Request["steps"].Length, Step["id"])
		this.Notify(Active, "step_started", Active.Index, Step)
		if LeftMs <= 0
			return this.Settle(Token, "timeout", ["request_deadline"])
		if (Step["kind"] == "reload")
			return this.ReloadStep(Token)
		Token.Timer := this.Settle.Bind(this, Token, "timeout", ["deadline_" . Floor(DeadlineMs / 1000) . "s"])
		SetTimer(Token.Timer, -DeadlineMs)
		Runner := this.Deps["runners"][Step["check"]]
		try Runner.Call(this.Spec, this.Settle.Bind(this, Token))
		catch as Err {
			LoggerError(FIELD_RUN_TAG, "Field run step '{1}' raised: {2}", Step["id"], Err.Message)
			this.Settle(Token, "fail", ["raised"])
		}
	}

	/**
	 * Records a step's verdict once, then starts the next step on a fresh thread.
	 * @param {Map} Report - The tray check's own report, for the in-app observer; 0 when none.
	 */
	Settle(Token, Verdict, Codes, Report := 0) {
		if Token.Settled {
			LoggerInfo(FIELD_RUN_TAG, "Field run step '{1}' answered {2} after it was settled; dropped.",
				Token.Step["id"], Verdict)
			return
		}
		Token.Settled := true
		if Token.Timer
			SetTimer(Token.Timer, 0)
		Active := this.Run
		if !IsObject(Active) || Active.ActiveStep !== Token
			return
		if !this.Spec["verdict_set"].Has(Verdict) {
			LoggerError(FIELD_RUN_TAG, "Field run step '{1}' gave an undeclared verdict {2}.", Token.Step["id"], Verdict)
			Verdict := "fail", Codes := ["undeclared_verdict"]
		}
		Clean := []
		for Code in (Codes is Array ? Codes : [])
			Clean.Push(FieldRun_Code(this.Spec, Code))
		Step := Token.Step
		this.Publish(Format("{1}\{2:02d}_{3}.json", Active.Dir, Active.Index, Step["id"]), Map(
			"schema", this.Spec["schema"], "request_id", Active.Request["request_id"], "index", Active.Index,
			"step", Step["id"], "kind", Step["kind"], "verdict", Verdict, "codes", Clean,
			"started_at", Token.StartedAt, "finished_at", _FieldRun_IsoNow(),
			"elapsed_ms", TickElapsed(Token.StartTick), "deadline_ms", Token.DeadlineMs))
		Active.Verdicts[Step["id"]] := Verdict
		Active.Order.Push(Step["id"])
		Joined := ""
		for Code in Clean
			Joined .= (Joined == "" ? "" : ",") . Code
		LoggerEvidence(FIELD_RUN_TAG, "Field run step result: step={1} verdict={2} codes={3}", Step["id"], Verdict,
			Joined == "" ? "none" : Joined)
		this.Notify(Active, "step_recorded", Active.Index, Step,
			Map("step", Step["id"], "verdict", Verdict, "codes", Clean, "report", Report))
		SetTimer(ObjBindMethod(this, "Next"), -1)
	}

	/**
	 * Publishes the done marker and frees the session for the next request.
	 * @param {Boolean} Interrupted
	 * @param {Map|Integer} Cause - "kind", "reason" of an interrupted run; the done
	 *   marker names it with the step it stopped at, as macOS and Linux write it.
	 */
	Finish(Interrupted, Cause := 0) {
		Active := this.Run
		this.Run := 0
		StepId := (Active.ActiveStep && !Active.ActiveStep.Settled) ? Active.ActiveStep.Step["id"] : "none"
		if Active.ActiveStep && Active.ActiveStep.Timer
			SetTimer(Active.ActiveStep.Timer, 0)
		Counts := Map()
		for _, Verdict in Active.Verdicts
			Counts[Verdict] := Counts.Get(Verdict, 0) + 1
		Done := Map("schema", this.Spec["schema"], "request_id", Active.Request["request_id"], "pid", this.Pid,
			"interrupted", FieldRunJsonLiteral(Interrupted ? "true" : "false"), "started_at", Active.StartedAt,
			"finished_at", _FieldRun_IsoNow(), "elapsed_ms", TickElapsed(Active.StartTick),
			"verdicts", Active.Verdicts, "counts", Counts, "order", Active.Order)
		if Interrupted {
			if !(Cause is Map)
				throw ValueError("An interrupted field run needs its cause.")
			Done["cause"] := Map("kind", FieldRun_Code(this.Spec, Cause["kind"]),
				"reason", FieldRun_Code(this.Spec, Cause["reason"]), "step", StepId)
		}
		this.Publish(Active.Dir . "\" . this.Spec["files"]["done"], Done)
		FSDelete(this.Path("running"))
		if Interrupted
			LoggerWarn(FIELD_RUN_TAG, "Field run {1} cut short by a {2} ({3}) during step '{4}'; closed as interrupted.",
				Active.Request["request_id"], Done["cause"]["kind"], Done["cause"]["reason"], StepId)
		else
			LoggerSuccess(FIELD_RUN_TAG, "Field run {1} finished.", Active.Request["request_id"])
		this.Notify(Active, "finished", Map("request_id", Active.Request["request_id"], "interrupted", Interrupted),
			Active.Dir)
	}

	/** Tells the in-app run's observer about one event; an observer that raises never stops the run. */
	Notify(Active, Event, Args*) {
		Observer := Active.Observer
		if !(Observer is Map) || !Observer.Has(Event)
			return
		try Observer[Event].Call(Args*)
		catch as Err
			LoggerError(FIELD_RUN_TAG, "The field run observer raised on {1}: {2}", Event, Err.Message)
	}

	/**
	 * Runs the session's field check steps in-process for Débogage's « Lancer le
	 * field report »: no request file, the same results. The other steps are
	 * listed back as not run (the timed reload ends the driver that shows it).
	 * @param {Map} Observer - "step_started" (Index, Step), "step_recorded" (Index,
	 *   Step, Result), "finished" (Done, Dir); each optional.
	 * @param {VarRef} Reason - Receives why nothing started: "busy" or "duplicate_request".
	 * @returns {Map|Integer} "request_id", "dir", "steps", "not_run" (Array of Map step,
	 *   reason); 0 when nothing started.
	 */
	SubmitInApp(Observer, &Reason) {
		Reason := ""
		if IsObject(this.Run) || FileExist(this.Path("request")) {
			Reason := "busy"
			return 0
		}
		Steps := [], NotRun := []
		for Step in this.Steps["steps"] {
			if Step["kind"] == "field_check"
				Steps.Push(Step)
			else
				NotRun.Push(Map("step", Step["id"], "reason", "needs_collector"))
		}
		Id := this.Spec["in_app_prefix"] . FormatTime(A_NowUTC, "yyyyMMdd") . "T" . FormatTime(A_NowUTC, "HHmmss") . "Z"
		if !RegExMatch(Id, "D)" . this.Spec["request_id_pattern"])
			throw Error("The in-app field run id breaks the shared rule: " . Id)
		Dir := this.Path("results") . "\" . Id
		if DirExist(Dir) {
			Reason := "duplicate_request"
			return 0
		}
		DirCreate(Dir)
		LoggerInfo(FIELD_RUN_TAG, "In-app field run {1} requested from the menu.", Id)
		this.Begin(Map("request_id", Id, "steps", Steps, "deadline_seconds", this.Steps["deadline"]["default"]),
			Dir, Observer)
		return Map("request_id", Id, "dir", Dir, "steps", Steps, "not_run", NotRun)
	}

	/** Cancels the in-app run the person stopped: it is closed as interrupted. */
	CancelInApp() {
		if !IsObject(this.Run) || !(this.Run.Observer is Map)
			return false
		Id := this.Run.Request["request_id"]
		this.Finish(true, Map("kind", "cancelled", "reason", "user_cancelled"))
		LoggerInfo(FIELD_RUN_TAG, "In-app field run {1} cancelled by the person.", Id)
		return true
	}

	; Each file is replaced whole, so the collector never reads half a document.
	Publish(Target, Document) {
		_FieldRun_Publish(Target, Document, this.Pid)
	}
}

/**
 * Replaces one field run file whole: a staged copy, then one rename.
 * @param {String} Target
 * @param {Map} Document
 * @param {Integer} Pid - The writer, which names the staged copy.
 */
_FieldRun_Publish(Target, Document, Pid) {
	FieldRun_PublishText(Target, FieldRun_Json(Document) . "`n", Pid)
}

/**
 * Replaces one file of a run's folder whole: a staged copy, then one rename,
 * so a reader never sees half of it (the field run's documents, and the field
 * report's aggregate, diagnostics/ui/field_check/field_report.ahk).
 * @param {String} Target
 * @param {String} Content
 * @param {Integer} Pid - The writer, which names the staged copy.
 */
FieldRun_PublishText(Target, Content, Pid) {
	Stage := Target . ".tmp-" . Pid
	if !FSWriteDurable(Stage, Content)
		throw Error("The field run file could not be staged: " . Target)
	if !FSAtomicMoveReplace(Stage, Target, &NativeError) {
		FSDelete(Stage)
		throw OSError(NativeError, -1, "The field run file could not be published: " . Target)
	}
}





; ============================
; ============================
; ======= 4/ Lifecycle =======
; ============================
; ============================

/**
 * Starts the developer field run of a driver run from a clone.
 * @param {String} CloneRoot - DevSource_Root().
 * @param {Func} ReloadFn - The reload owner a reload step asks, true when accepted.
 */
FieldRun_Start(CloneRoot, ReloadFn) {
	global _FieldRun, _SharedDir
	if IsObject(_FieldRun)
		throw Error("The field run already has an owner.")
	if !(CloneRoot is String) || CloneRoot == ""
		throw ValueError("The field run runs only in developer source mode.")
	LoggerStart(FIELD_RUN_TAG, "Starting the developer field run…")
	Spec := FieldRun_LoadProtocol(_SharedDir . "\diagnostics\data\field_run_protocol.json")
	Runners := FieldRun_Runners()
	Steps := FieldRun_LoadSteps(CloneRoot . "\" . StrReplace(Spec["steps_file"]["windows"], "/", "\"), Spec, Runners)
	Folder := CloneRoot . "\" . StrReplace(Spec["folder"]["clone"], "/", "\")
	Session := FieldRunSession(Spec, Steps, Folder, ProcessExist(),
		Map("poll_ms", TimingsGet("ui", "field_run_poll_ms"), "runners", Runners, "reload", ReloadFn,
			"reload_ms", ReloadTimingResult))
	_FieldRun := Session
	Session.Start()
	LoggerSuccess(FIELD_RUN_TAG, "Developer field run ready ({1} step(s)).", Steps["steps"].Length)
}

/**
 * The field run session for Débogage's « Lancer le field report »: the running
 * one (a developer driver), or one started on demand on the installed folder
 * the shared protocol declares (folder.windows) with the shipped steps.
 * @returns {FieldRunSession}
 * @throws {Error} When the installed folder cannot be resolved or the session cannot start.
 */
FieldRun_StartInApp() {
	global _FieldRun, _SharedDir, _DriverDir
	if IsObject(_FieldRun)
		return _FieldRun
	LoggerStart(FIELD_RUN_TAG, "Starting the in-app field run session…")
	Spec := FieldRun_LoadProtocol(_SharedDir . "\diagnostics\data\field_run_protocol.json")
	Runners := FieldRun_Runners()
	Steps := FieldRun_LoadSteps(_DriverDir . "\diagnostics\data\field_run_steps.json", Spec, Runners)
	Folder := _FieldRun_InstalledFolder(Spec)
	Session := FieldRunSession(Spec, Steps, Folder, ProcessExist(),
		Map("poll_ms", TimingsGet("ui", "field_run_poll_ms"), "runners", Runners,
			"reload", () => ReloadPreservingSuspend(), "reload_ms", ReloadTimingResult))
	Session.Start()
	_FieldRun := Session
	LoggerSuccess(FIELD_RUN_TAG, "In-app field run session ready ({1} step(s)).", Steps["steps"].Length)
	return Session
}

/**
 * The installed field run folder the shared protocol declares (folder.windows).
 * @param {Map} Spec - The protocol.
 * @returns {String}
 * @throws {Error} When its base variable is empty.
 */
_FieldRun_InstalledFolder(Spec) {
	Installed := Spec["folder"]["windows"]
	Base := EnvGet(Installed["base"])
	if Base == ""
		throw Error("The in-app field run folder is unresolved: %" . Installed["base"] . "% is empty.")
	Folder := Base
	for Segment in Installed["segments"]
		Folder .= "\" . Segment
	return Folder
}

/**
 * The cause a run cut short by this driver's exit is closed with, as macOS and
 * Linux name it: a reload, else an exit, with AutoHotkey's exit reason.
 * @param {String} Reason - The OnExit reason (Reload, Exit, Menu, Logoff, …).
 * @returns {Map} "kind", "reason".
 */
FieldRun_ShutdownCause(Reason) {
	Code := (Reason is String) ? StrLower(Reason) : ""
	if !RegExMatch(Code, "D)^[a-z]{1,32}$")
		Code := "unknown"
	return Map("kind", Code == "reload" ? "reload" : "exit", "reason", Code)
}

/**
 * Retires the field run; a run still going is closed as interrupted with Cause.
 * @param {Map|Integer} Cause - From FieldRun_ShutdownCause; 0 when unknown.
 */
FieldRun_Stop(Cause := 0) {
	global _FieldRun
	if !IsObject(_FieldRun)
		return
	_FieldRun.Stop(Cause)
	_FieldRun := 0
	LoggerInfo(FIELD_RUN_TAG, "Developer field run retired.")
}





; =========================================
; =========================================
; ======= 5/ Interrupted in-app run =======
; =========================================
; =========================================

; The causes a run is not told for at the next start: the person stopped it
; and saw its end in the window.
global FIELD_RUN_QUIET_CAUSES := Map("cancelled", true)

/**
 * The in-app run a reload, a quit or a crash cut short that nobody was told
 * about yet, as _shared/diagnostics/engine/field_run/in_app.lua interrupted_run
 * finds it: the latest in-app results folder whose done marker is absent, or
 * interrupted and not yet reported. The step it stopped at is the one its
 * done marker names, else the first accepted step without a result file. A
 * done marker without a cause (closed by the next session, CloseInterrupted)
 * or none at all is a run lost without a teardown.
 * @param {String} Results - The results folder.
 * @param {Map} Spec - The protocol.
 * @returns {Map|Integer} "request_id", "dir", "index", "step", "total", "kind",
 *   "reason", "done" (the parsed done marker or 0); 0 when there is none to tell.
 */
FieldRun_InterruptedRun(Results, Spec) {
	Latest := ""
	Prefix := Spec["in_app_prefix"]
	if DirExist(Results)
		Loop Files Results . "\*", "D"
			if (SubStr(A_LoopFileName, 1, StrLen(Prefix)) == Prefix) && (Latest == "" || StrCompare(A_LoopFileName, Latest) > 0)
				Latest := A_LoopFileName
	if Latest == ""
		return 0
	Dir := Results . "\" . Latest
	Accepted := _FieldRun_ReadDocument(Dir . "\" . Spec["files"]["accepted"])
	if !(Accepted is Map) || !(Accepted.Get("steps", 0) is Array)
		return 0
	Done := 0
	if FileExist(Dir . "\" . Spec["files"]["done"]) {
		Done := _FieldRun_ReadDocument(Dir . "\" . Spec["files"]["done"])
		if !(Done is Map) || Done.Get("interrupted", 0) != true || Done.Get("reported", 0) == true
			return 0
	}
	Cause := (Done is Map) && (Done.Get("cause", 0) is Map) ? Done["cause"]
		: Map("kind", "lost", "reason", "no_teardown")
	if FIELD_RUN_QUIET_CAUSES.Has(Cause.Get("kind", ""))
		return 0
	Index := 0, Step := ""
	for Position, Id in Accepted["steps"] {
		if !FileExist(Format("{1}\{2:02d}_{3}.json", Dir, Position, Id)) {
			Index := Position, Step := Id
			break
		}
	}
	; Without a step the marker names none: an empty text would match an empty step
	Named := Cause.Get("step", "none")
	if (Named is String) && Named != "none" {
		for Position, Id in Accepted["steps"]
			if (Id is String) && Id == Named
				Index := Position, Step := Id
	}
	return Map("request_id", Latest, "dir", Dir, "index", Index, "step", Step, "total", Accepted["steps"].Length,
		"kind", Cause.Get("kind", "lost"), "reason", Cause.Get("reason", "no_teardown"), "done", Done)
}

; One field run document, or 0 when it is absent or does not parse.
_FieldRun_ReadDocument(Path) {
	try Text := FSReadUtf8Exact(Path)
	catch
		return 0
	if !(Text is String)
		return 0
	try return JsonParse(Text)
	catch
		return 0
}

/**
 * The done marker that marks an interrupted run reported, so it is told once:
 * its own marker with reported set, or, for a run that has none, an
 * interrupted one with its lost cause.
 * @param {Map} Run - From FieldRun_InterruptedRun.
 * @param {Map} Spec - The protocol.
 * @param {Integer} Pid - This process.
 * @returns {Map}
 */
FieldRun_ReportedDone(Run, Spec, Pid) {
	Document := Map()
	if Run["done"] is Map {
		for Key, Value in Run["done"]
			Document[Key] := Value
		; The parse made JSON true a number, and may read an empty list as an object
		Document["interrupted"] := FieldRunJsonLiteral("true")
		for Key in ["verdicts", "counts"]
			if Document.Has(Key) && !(Document[Key] is Map)
				Document[Key] := Map()
		if !(Document.Get("order", 0) is Array)
			Document["order"] := []
	} else {
		Document := Map("schema", Spec["schema"], "request_id", Run["request_id"], "pid", Pid,
			"interrupted", FieldRunJsonLiteral("true"),
			"cause", Map("kind", Run["kind"], "reason", Run["reason"], "step", Run["step"] == "" ? "none" : Run["step"]),
			"finished_at", _FieldRun_IsoNow(), "verdicts", Map(), "order", [])
	}
	Document["reported"] := FieldRunJsonLiteral("true")
	return Document
}

/**
 * Takes the in-app run its driver died under from a field run folder and marks
 * its done marker reported, so the next start tells it once. Read at boot,
 * before any run of this lifecycle: the window of that run died with its driver.
 * @param {String} Folder - The field run folder; "" for the running session's,
 *   else the installed one (folder.windows).
 * @returns {Map|Integer} From FieldRun_InterruptedRun, 0 when there is none.
 */
FieldRun_TakeInterruptedInApp(Folder := "") {
	global _FieldRun, _SharedDir
	Spec := IsObject(_FieldRun) ? _FieldRun.Spec
		: FieldRun_LoadProtocol(_SharedDir . "\diagnostics\data\field_run_protocol.json")
	if Folder == ""
		Folder := IsObject(_FieldRun) ? _FieldRun.Folder : _FieldRun_InstalledFolder(Spec)
	Interrupted := FieldRun_InterruptedRun(Folder . "\" . Spec["files"]["results"], Spec)
	if !IsObject(Interrupted)
		return 0
	try _FieldRun_Publish(Interrupted["dir"] . "\" . Spec["files"]["done"], FieldRun_ReportedDone(Interrupted, Spec, ProcessExist()),
		ProcessExist())
	catch as Err
		LoggerError(FIELD_RUN_TAG, "The interrupted field run {1} could not be marked reported: {2}", Interrupted["request_id"],
			Err.Message)
	LoggerWarn(FIELD_RUN_TAG, "In-app field run {1} was cut short at step {2} ({3}: {4}).", Interrupted["request_id"],
		Interrupted["step"] == "" ? "none" : Interrupted["step"], Interrupted["kind"], Interrupted["reason"])
	return Interrupted
}

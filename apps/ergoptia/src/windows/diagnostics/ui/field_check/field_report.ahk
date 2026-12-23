; diagnostics/ui/field_check/field_report.ahk

; ==============================================================================
; MODULE: In-App Field Report (Windows)
; DESCRIPTION:
; Débogage's « Lancer le field report (tous les tests) »: a click hands the
; driver's own field run session its field check steps in-process
; (diagnostics/engine/field_run/field_run.ahk SubmitInApp; the session is started on
; demand on the installed folder when no clone opened one), so the run is the
; field report's own, with no clone and no collector: the same steps,
; verdicts and result files. The shared progress window (_shared/ui/field_report/,
; FieldReportWindow below) shows each step as it goes; when the run ends it
; holds the report, opens its folder in Explorer, copies it and opens the
; GitHub issue form, and one evidence line goes to the log.
;
; FEATURES & RATIONALE:
; 1. The report reads as the macOS and Linux one
;    (_shared/diagnostics/engine/field_check/field_report.lua): the verdict
;    counts, each step's verdict with the TODO-tests field points it decides
;    (diagnostics/data/field_todo_coverage.json), the steps not run here with
;    their reason and points, the Tests rows a person runs separately, and the
;    folder of the result files to attach to an issue.
; 2. The window behaves as the macOS and Linux ones
;    (macos/diagnostics/ui/field_check/field_report_progress.lua,
;    linux/diagnostics/ui/field_check/field_report.lua): a page that loads late
;    gets the step states so far; the page names actions only; « Create a
;    GitHub issue » goes through HealthCheck_ReportFieldRun (the evidence line
;    in the form, the redacted report on the clipboard).
; 3. The window is the run's only view, so a run never goes on without it
;    (field report 2026-12-09, macOS: one key on the focused « Fermer » button
;    cancelled the run and closed the window with nothing said). During the
;    run, Close, Escape and the close box ask first (« Continuer » is the
;    default): stopping closes the run as interrupted (CancelInApp), continuing
;    keeps the window where it is, and a window closed by something else opens
;    again with every state replayed. A window that cannot open, or open again,
;    stops the run, whose report then opens in the one-click dialog.
; 4. Each step brings the window back in front, except the input probes that
;    need their own window's focus.
; 5. A run its driver died under (a reload, a quit, a crash) is told once at
;    the next start (FieldReport_ShowInterruptedRun): the step it stopped at,
;    why, and the folder of its partial report.
; 6. Nothing is pushed or committed: the results stay in the session folder.
; 7. One run at a time: a click while it runs only says so.
; 8. One aggregate per run (maintainer, 2026-12-21: one JSON file per step meant
;    opening each one to share a run): report.json, built from the accepted,
;    result and done files the session wrote, and report.txt, the text « Copy
;    the report » copies, both named by the shared protocol's report section
;    (as _shared/diagnostics/engine/field_check/field_report.lua writes them on
;    macOS and Linux). « Show in Explorer » selects report.json, and the window
;    shows under each step that did not pass its own report lines.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Constants and state =======
; ======================================
; ======================================

; Logger tag of every line the report writes.
global FIELD_REPORT_TAG := "FieldReport"

; Locale key of the row and of the report's title (the row's own label).
global FIELD_REPORT_TITLE := "menu.debug." . MenuCommand.FIELD_REPORT

; The verdicts of the shared protocol, in the order the counts read.
global FIELD_REPORT_VERDICTS := ["pass", "fail", "timeout", "skip", "needs_person", "needs_typing"]

; The Windows Tests rows and the field run check each runs alone, as the Debug
; menu wires them (_MI_BuildDebuggingMenu); a probe the field run has no step
; for maps to "". A row whose check no step of the run takes is run separately.
; The two input probes are steps since 2026-11-24 (maintainer), after a notice
; asking not to type.
FieldReport_RowChecks() {
	return Map(MenuCommand.FIELD_CHECK_NETWORK, "network", MenuCommand.COMPOSER_CHECK, "composer",
		MenuCommand.SEND_PROBE, "send_probe", MenuCommand.HOOK_PROBE, "hook_probe") ; config-key-literal-ok: check names
}

; The checks that type into a window of their own, which needs the focus: the
; field report window is not raised over them.
global FIELD_REPORT_TYPING_CHECKS := Map("send_probe", true, "hook_probe", true) ; config-key-literal-ok: check names

; The causes of an interrupted run the notice names; another reads as unknown.
global FIELD_REPORT_INTERRUPTED_CAUSES := Map("reload", true, "exit", true, "lost", true)





; ===========================
; ===========================
; ======= 2/ The text =======
; ===========================
; ===========================

; The mark of a verdict; an undeclared one is a defect of the caller.
_FieldReport_Mark(Verdict) {
	static Marks := Map("pass", "[OK]", "fail", "[X]", "timeout", "[T]", "skip", "[-]",
		"needs_person", "[?]", "needs_typing", "[K]")
	if !Marks.Has(Verdict)
		throw ValueError("Field report: undeclared verdict.", -1, Verdict)
	return Marks[Verdict]
}

/**
 * Lists, for each field run step, the TODO-tests field points one of whose
 * checks names it, in the coverage file's order (the shared report's
 * points_by_step).
 * @param {Map} Coverage - Decoded field_todo_coverage.json.
 * @returns {Map} Step id -> Array of point ids.
 * @throws {ValueError} When a point has no id or the file has no points.
 */
FieldReport_PointsByStep(Coverage) {
	ByStep := Map()
	if !(Coverage is Map) || !(Coverage.Get("points", 0) is Array)
		throw ValueError("Field report: the coverage file has no points.", -1)
	for Point in Coverage["points"] {
		Id := (Point is Map) ? Point.Get("id", "") : ""
		if !(Id is String) || Id == ""
			throw ValueError("Field report: a coverage point has no id.", -1)
		Seen := Map()
		for Check in Point.Get("checks", []) {
			Step := (Check is Map) ? Check.Get("step", "") : ""
			if !(Step is String) || Step == "" || Seen.Has(Step)
				continue
			Seen[Step] := true
			if !ByStep.Has(Step)
				ByStep[Step] := []
			ByStep[Step].Push(Id)
		}
	}
	return ByStep
}

; Reads this driver's TODO-tests coverage; an unreadable file stops the caller.
FieldReport_LoadCoverage() {
	global _DriverDir
	Path := _DriverDir . "\diagnostics\data\field_todo_coverage.json"
	Text := FSReadUtf8Exact(Path)
	if !(Text is String)
		throw Error("The field report coverage could not be read: " . Path)
	return JsonParse(Text)
}

/**
 * Builds the summary of one in-app run.
 * @param {Array} Results - The step results the observer received, in order.
 * @param {Array} NotRun - Maps "step", "reason" the session left out.
 * @param {Array} Steps - The steps the run took.
 * @param {Map} Done - "request_id", "interrupted".
 * @param {String} Dir - The results folder.
 * @param {Map} Points - Step id -> its field points (FieldReport_PointsByStep).
 * @returns {Map}
 */
FieldReport_Summary(Results, NotRun, Steps, Done, Dir, Points) {
	Counts := Map(), Passed := !Done["interrupted"]
	for Result in Results {
		Counts[Result["verdict"]] := Counts.Get(Result["verdict"], 0) + 1
		if Result["verdict"] != "pass" && Result["verdict"] != "skip"
			Passed := false
	}
	Taken := Map()
	for Step in Steps
		Taken[Step["check"]] := Step["id"]
	Rows := Map(), Separate := []
	for Row, Check in FieldReport_RowChecks() {
		if Check != "" && Taken.Has(Check)
			Rows[Taken[Check]] := Row
		else
			Separate.Push(Row)
	}
	return Map("passed", Passed, "interrupted", Done["interrupted"], "counts", Counts, "results", Results,
		"not_run", NotRun, "separate", Separate, "rows", Rows, "points", Points, "dir", Dir,
		"request_id", Done["request_id"])
}

/**
 * The one evidence line, in the macOS and Linux grammar:
 * check=field_report verdict=fail request=app-… pass=2 fail=1 not_run=1 field_network=pass …
 * @param {Map} Summary - From FieldReport_Summary.
 * @returns {String}
 */
FieldReport_LogLine(Summary) {
	global FIELD_REPORT_VERDICTS
	Parts := ""
	for Verdict in FIELD_REPORT_VERDICTS
		if Summary["counts"].Has(Verdict)
			Parts .= " " . Verdict . "=" . Summary["counts"][Verdict]
	Parts .= " not_run=" . Summary["not_run"].Length
	for Result in Summary["results"]
		Parts .= " " . Result["step"] . "=" . Result["verdict"]
	Verdict := Summary["interrupted"] ? "interrupted" : Summary["passed"] ? "pass" : "fail"
	return "check=field_report verdict=" . Verdict . " request=" . Summary["request_id"] . Parts
}

; A step's heading, as the shared report's: its title when it has one, else its
; id, then the id and the field points it decides.
_FieldReport_Heading(Title, Step, Points) {
	Tags := Title == "" ? "" : Step
	for Point in Points
		Tags .= (Tags == "" ? "" : ", ") . Point
	Name := Title == "" ? Step : Title
	return Tags == "" ? Name : Name . " — " . Tags
}

/**
 * Each step's own report lines, as the text shows them under its heading: a
 * step a Tests row also runs alone reads as that row's sentences, another step
 * as its closed codes; a step without any has none.
 * @param {Map} Summary - From FieldReport_Summary.
 * @param {Func} TranslateFn - Locale key -> text.
 * @returns {Map} Step id -> Array of lines.
 */
FieldReport_StepDetails(Summary, TranslateFn) {
	Details := Map()
	for Result in Summary["results"] {
		Row := Summary["rows"].Get(Result["step"], "")
		Report := Result["report"]
		Lines := []
		if (Row != "") && (Report is Map) && Report.Has("steps") {
			; The row's own text, without its verdict line and the blank line after it
			RowLines := StrSplit(ComposerCheck_Text(Report, TranslateFn), "`n")
			loop RowLines.Length - 2
				Lines.Push(RowLines[A_Index + 2])
		} else if Result["codes"].Length > 0 {
			Joined := ""
			for Code in Result["codes"]
				Joined .= (Joined == "" ? "" : ", ") . Code
			Lines.Push(Joined)
		}
		if Lines.Length > 0
			Details[Result["step"]] := Lines
	}
	return Details
}

/**
 * The window and clipboard text: the verdict and the counts, each step with its
 * title, its field points and its own report beneath it
 * (FieldReport_StepDetails), the steps not run with their reason and points,
 * the rows to run separately and the folder.
 * @param {Map} Summary - From FieldReport_Summary.
 * @param {Func} TranslateFn - Locale key -> text.
 * @returns {String}
 */
FieldReport_Text(Summary, TranslateFn) {
	global FIELD_REPORT_VERDICTS
	Indent := "    "
	Details := FieldReport_StepDetails(Summary, TranslateFn)
	Key := Summary["interrupted"] ? "field_check.all.interrupted"
		: Summary["passed"] ? "field_check.all.verdict_pass" : "field_check.all.verdict_fail"
	Counts := ""
	for Verdict in FIELD_REPORT_VERDICTS
		if Summary["counts"].Has(Verdict)
			Counts .= (Counts == "" ? "" : " · ") . _FieldReport_Mark(Verdict) . " " . Summary["counts"][Verdict]
	if Summary["not_run"].Length > 0
		Counts .= (Counts == "" ? "" : " · ") . "[-] " . Summary["not_run"].Length
	Text := TranslateFn.Call(Key) . "`n" . Counts
	for Result in Summary["results"] {
		Row := Summary["rows"].Get(Result["step"], "")
		Title := TranslateFn.Call(Row == "" ? "field_report.step_title." . Result["step"] : "menu.debug." . Row)
		Heading := _FieldReport_Heading(Title, Result["step"], Summary["points"].Get(Result["step"], []))
		Text .= "`n`n" . _FieldReport_Mark(Result["verdict"]) . " " . Heading
		for Line in Details.Get(Result["step"], [])
			Text .= "`n" . Indent . Line
	}
	if Summary["not_run"].Length > 0 {
		Text .= "`n`n" . TranslateFn.Call("field_check.all.not_run_header")
		for Item in Summary["not_run"]
			Text .= "`n" . LabelValue("[-] " . _FieldReport_Heading("", Item["step"],
				Summary["points"].Get(Item["step"], [])), TranslateFn.Call("field_check.all.reason." . Item["reason"]),
				TranslateFn)
	}
	if Summary["separate"].Length > 0 {
		Text .= "`n`n" . TranslateFn.Call("field_check.all.separate_header")
		for Row in Summary["separate"]
			Text .= "`n[-] " . TranslateFn.Call("menu.debug." . Row)
	}
	Text .= "`n`n" . StrReplace(TranslateFn.Call("field_check.all.saved_in"), "{1}", Summary["dir"])
	Text .= "`n" . TranslateFn.Call("field_check.all.attach")
	return Text
}





; ================================
; ================================
; ======= 3/ The aggregate =======
; ================================
; ================================

; One JSON document of the run's folder; an absent one is 0 unless it is required.
_FieldReport_ReadRunFile(Dir, Name, Required) {
	Path := Dir . "\" . Name
	if !FileExist(Path) {
		if Required
			throw Error("Field report: the run has no " . Name . ".")
		return 0
	}
	Text := FSReadUtf8Exact(Path)
	if !(Text is String)
		throw Error("Field report: " . Name . " could not be read.")
	Document := JsonParse(Text)
	if !(Document is Map)
		throw Error("Field report: " . Name . " is not a JSON object.")
	return Document
}

; A step's title in the aggregate: its localized title, else its id.
_FieldReport_TitleOr(TitleFn, Id) {
	Title := TitleFn.Call(Map("id", Id))
	return Title == "" ? Id : Title
}

/**
 * Builds the run's report.json document from the files its session wrote: the
 * accepted steps in order, each with its whole result document, title, field
 * points and report lines; an accepted step without a result file is
 * unfinished (an interrupted run). Its keys are the shared protocol's
 * report.keys, as the macOS and Linux one (field_report.lua M.aggregate).
 * @param {Map} Summary - From FieldReport_Summary.
 * @param {Map} Details - From FieldReport_StepDetails.
 * @param {Map} Spec - The shared protocol (FieldRun_LoadProtocol).
 * @param {Func} TitleFn - Step -> localized title, or "" for its id.
 * @returns {Map}
 * @throws {Error} When the accepted or done file is unreadable, or a result file does not parse.
 */
FieldReport_Aggregate(Summary, Details, Spec, TitleFn) {
	Dir := Summary["dir"]
	Accepted := _FieldReport_ReadRunFile(Dir, Spec["files"]["accepted"], true)
	Done := _FieldReport_ReadRunFile(Dir, Spec["files"]["done"], true)
	if !(Accepted.Get("steps", 0) is Array)
		throw Error("Field report: the accepted file lists no steps.")
	Steps := [], Unfinished := []
	for Index, Id in Accepted["steps"] {
		StepFile := Format("{1:02d}_{2}.json", Index, Id)
		Result := _FieldReport_ReadRunFile(Dir, StepFile, false)
		if !IsObject(Result) {
			Unfinished.Push(Id)
			continue
		}
		Steps.Push(Map("file", StepFile, "title", _FieldReport_TitleOr(TitleFn, Id),
			"points", Summary["points"].Get(Id, []), "details", Details.Get(Id, []), "result", Result))
	}
	NotRun := []
	for Item in Summary["not_run"]
		NotRun.Push(Map("step", Item["step"], "title", _FieldReport_TitleOr(TitleFn, Item["step"]),
			"reason", Item["reason"], "points", Summary["points"].Get(Item["step"], [])))
	Report := Spec["report"]
	Document := Map("schema", Report["schema"], "request_id", Summary["request_id"], "driver", "windows",
		"verdict", Summary["interrupted"] ? "interrupted" : Summary["passed"] ? "pass" : "fail",
		"interrupted", FieldRunJsonLiteral(Summary["interrupted"] ? "true" : "false"),
		"started_at", Accepted.Get("started_at", ""), "finished_at", Done.Get("finished_at", ""),
		"counts", Summary["counts"], "steps", Steps, "unfinished", Unfinished, "not_run", NotRun,
		"separate", Summary["separate"], "text_file", Report["text"])
	if Done.Get("cause", 0) is Map
		Document["cause"] := Done["cause"]
	return Document
}

/**
 * Writes the run's report.txt (the text the window copies) and report.json
 * beside its result files, each replaced whole.
 * @param {Map} Summary - From FieldReport_Summary.
 * @param {String} Text - From FieldReport_Text.
 * @param {Map} Details - From FieldReport_StepDetails.
 * @param {Map} Spec - The shared protocol.
 * @param {Func} TitleFn - Step -> localized title, or "".
 * @param {Integer} Pid - The writer, which names the staged copies.
 * @returns {String} The report.json written.
 * @throws {Error} When a file cannot be built or written.
 */
FieldReport_SaveAggregate(Summary, Text, Details, Spec, TitleFn, Pid) {
	Report := Spec["report"]
	Document := FieldReport_Aggregate(Summary, Details, Spec, TitleFn)
	JsonPath := Summary["dir"] . "\" . Report["json"]
	FieldRun_PublishText(Summary["dir"] . "\" . Report["text"], Text . "`n", Pid)
	FieldRun_PublishText(JsonPath, FieldRun_Json(Document) . "`n", Pid)
	return JsonPath
}





; ====================================
; ====================================
; ======= 4/ The page messages =======
; ====================================
; ====================================

; The actions the page may send.
global FIELD_REPORT_ACTIONS := Map("cancel", true, "close", true, "open_folder", true, "copy", true, "issue", true)

/**
 * The init message: the steps of the run with their state so far, the steps
 * not run here and the label of the open-folder button.
 * @param {Map} Run - "steps", "not_run" as SubmitInApp returns it.
 * @param {Map} States - Step id -> "running" or a verdict; absent is pending.
 * @param {Func} TitleFn - Step -> localized title, or "" for its id.
 * @returns {String} JSON.
 */
FieldReport_InitJson(Run, States, TitleFn) {
	Steps := ""
	for Step in Run["steps"] {
		Title := TitleFn.Call(Step)
		Steps .= (Steps == "" ? "" : ",") . '{"id":' . JsonStringLiteral(Step["id"]) . ',"title":'
			. JsonStringLiteral(Title == "" ? Step["id"] : Title) . ',"state":'
			. JsonStringLiteral(States.Get(Step["id"], "pending")) . "}"
	}
	NotRun := ""
	for Item in Run["not_run"] {
		Title := TitleFn.Call(Map("id", Item["step"]))
		NotRun .= (NotRun == "" ? "" : ",") . '{"id":' . JsonStringLiteral(Item["step"]) . ',"title":'
			. JsonStringLiteral(Title == "" ? Item["step"] : Title) . ',"reason":'
			. JsonStringLiteral(Item["reason"]) . "}"
	}
	return '{"type":"init","steps":[' . Steps . '],"not_run":[' . NotRun
		. '],"open_key":"field_report.open_explorer"}'
}

; One step's new state ("running" or a verdict of the shared protocol).
FieldReport_StepJson(Id, State) {
	return '{"type":"step","id":' . JsonStringLiteral(Id) . ',"state":' . JsonStringLiteral(State) . "}"
}

; The end of the run: its verdict, its counts, its folder, its aggregate's
; report.json ("" when it could not be saved) and each step's report lines.
FieldReport_DoneJson(Summary) {
	Counts := ""
	for Verdict, Count in Summary["counts"]
		Counts .= (Counts == "" ? "" : ",") . JsonStringLiteral(Verdict) . ":" . Count
	Details := ""
	for Step, Lines in Summary.Get("details", Map()) {
		Joined := ""
		for Line in Lines
			Joined .= (Joined == "" ? "" : ",") . JsonStringLiteral(Line)
		Details .= (Details == "" ? "" : ",") . JsonStringLiteral(Step) . ":[" . Joined . "]"
	}
	return '{"type":"done","passed":' . (Summary["passed"] ? "true" : "false")
		. ',"interrupted":' . (Summary["interrupted"] ? "true" : "false")
		. ',"counts":{' . Counts . '},"folder":' . JsonStringLiteral(Summary["dir"])
		. ',"report_file":' . JsonStringLiteral(Summary.Get("report_file", ""))
		. ',"details":{' . Details . "}}"
}

; The outcome of an action.
FieldReport_ActionJson(Action, Ok) {
	return '{"type":"action","action":' . JsonStringLiteral(Action) . ',"ok":' . (Ok ? "true" : "false") . "}"
}





; ===============================
; ===============================
; ======= 5/ The progress =======
; ===============================
; ===============================

; The progress of one in-app run as its window shows it: fed by the observer,
; replayed to a page that loads late, and the actions of its buttons.
class FieldReportProgress {
	/**
	 * @param {Map} Effects - "open_folder" (Dir, File) -> Boolean showing the folder with
	 *   File selected ("" for none), "copy" (Text) -> Boolean,
	 *   "issue" (Line, Text) -> Boolean (HealthCheck_ReportFieldRun).
	 * @param {Func} TitleFn - Step -> localized title, or "".
	 * @param {Func} CancelFn - () -> Boolean, the session's CancelInApp.
	 * @param {Map} Ports - "confirm_stop" (Done) asking whether to stop the running
	 *   run, Done(true) to stop; "reopen" () -> Boolean opening the window again;
	 *   "raise" (Step) bringing the window in front as a step starts.
	 */
	__New(Effects, TitleFn, CancelFn, Ports) {
		for Name in ["open_folder", "copy", "issue"]
			if !Effects.Has(Name)
				throw ValueError("Field report window: no effect.", -1, Name)
		for Name in ["confirm_stop", "reopen", "raise"]
			if !(Ports is Map) || !Ports.Has(Name)
				throw ValueError("Field report window: no port.", -1, Name)
		this.Effects := Effects
		this.TitleFn := TitleFn
		this.CancelFn := CancelFn
		this.Ports := Ports
		this.Asking := false
		this.Run := 0
		this.States := Map()
		this.Done := ""
		this.Summary := 0
		this.Text := ""
		this.Window := 0
		this.Ready := false
	}

	; Records the run the session admitted.
	Attach(Run) {
		if IsObject(this.Run)
			throw Error("Field report window: a run is already attached.")
		this.Run := Run
	}

	; Gives the progress its window (Push(Json) -> Boolean, Close()).
	Bind(Window) {
		if IsObject(this.Window)
			throw Error("Field report window: a window is already bound.")
		this.Window := Window
	}

	; Forgets a window that never opened, without touching the run: the run
	; goes on and its report opens in the one-click dialog.
	Detach(Window) {
		if this.Window !== Window
			return
		this.Window := 0
		this.Ready := false
	}

	; Pushes one message when the page is up; it is replayed at ready otherwise.
	_Push(Json) {
		if !IsObject(this.Window) || !this.Ready
			return false
		return this.Window.Push(Json) ? true : false
	}

	Started(Step) {
		this.States[Step["id"]] := "running"
		this._Push(FieldReport_StepJson(Step["id"], "running"))
		if IsObject(this.Window)
			this.Ports["raise"].Call(Step)
	}

	; Whether the run is still going on.
	Running() {
		return (this.Done == "") && IsObject(this.Run)
	}

	Recorded(Id, Verdict) {
		this.States[Id] := Verdict
		this._Push(FieldReport_StepJson(Id, Verdict))
	}

	Finished(Summary, Text) {
		this.Summary := Summary
		this.Text := Text
		this.Done := FieldReport_DoneJson(Summary)
		this._Push(this.Done)
	}

	; The page loaded: brings it up to date.
	OnReady() {
		if !IsObject(this.Run)
			return
		this.Ready := true
		this._Push(FieldReport_InitJson(this.Run, this.States, this.TitleFn))
		if this.Done != ""
			this._Push(this.Done)
	}

	; The window closed (by its owner after a stop, or by something else): a
	; run still going asks whether to stop, and opens it again otherwise.
	OnClosed() {
		global FIELD_REPORT_TAG
		if !IsObject(this.Window)
			return
		this.Window := 0
		this.Ready := false
		LoggerInfo(FIELD_REPORT_TAG, "Field report window closed.")
		if this.Running()
			this._AskStop(true)
	}

	; The window could not open, or open again: the run never goes on unseen,
	; so it stops.
	Lost(Why) {
		global FIELD_REPORT_TAG
		this.Window := 0
		this.Ready := false
		if this._CancelRun()
			LoggerWarn(FIELD_REPORT_TAG, "The field report run stopped: its window is gone ({1}).", Why)
	}

	/**
	 * Asks the person whether to stop the running run, once at a time.
	 * @param {Boolean} WindowGone - True when the window is already closed.
	 */
	_AskStop(WindowGone) {
		if this.Asking
			return
		this.Asking := true
		this.Ports["confirm_stop"].Call(ObjBindMethod(this, "_Answered", WindowGone))
	}

	; The person's answer to _AskStop.
	_Answered(WindowGone, Stop) {
		global FIELD_REPORT_TAG
		this.Asking := false
		if !this.Running()
			return
		if Stop {
			LoggerInfo(FIELD_REPORT_TAG, "The person stopped the field report run from its window.")
			Window := this.Window
			this.Window := 0
			this.Ready := false
			this._CancelRun()
			if IsObject(Window)
				Window.Close()
		} else if WindowGone {
			this._Reopen()
		} else {
			LoggerInfo(FIELD_REPORT_TAG, "The person kept the field report run going.")
		}
	}

	; Opens the window again for the running run; the run stops when it cannot.
	_Reopen() {
		global FIELD_REPORT_TAG
		if !this.Running()
			return
		Opened := false
		try Opened := this.Ports["reopen"].Call() ? true : false
		catch as Err
			LoggerError(FIELD_REPORT_TAG, "The field report window raised as it opened again: {1}", Err.Message)
		if Opened {
			LoggerInfo(FIELD_REPORT_TAG, "Field report window opened again; the run goes on.")
			return
		}
		LoggerError(FIELD_REPORT_TAG, "The field report window could not open again; the run stops.")
		this.Lost("reopen_failed")
	}

	; Cancels the run while it goes on.
	_CancelRun() {
		global FIELD_REPORT_TAG
		if !this.Running()
			return false
		Cancelled := this.CancelFn.Call() ? true : false
		if !Cancelled
			LoggerWarn(FIELD_REPORT_TAG, "The field report run could not be cancelled: it is not going on.")
		return Cancelled
	}

	/**
	 * One action of the page; an unknown one is refused, a failure answered.
	 * @param {String} Name
	 */
	OnAction(Name) {
		global FIELD_REPORT_ACTIONS, FIELD_REPORT_TAG
		if !(Name is String) || !FIELD_REPORT_ACTIONS.Has(Name) {
			LoggerWarn(FIELD_REPORT_TAG, "Refused a field report window message that is not one of its actions.")
			return
		}
		LoggerInfo(FIELD_REPORT_TAG, "Field report window action: {1}.", Name)
		try Ok := this._Perform(Name)
		catch as Err {
			LoggerError(FIELD_REPORT_TAG, "The field report window action '{1}' failed: {2}", Name, Err.Message)
			Ok := false
		}
		if !Ok || (Name != "cancel" && Name != "close")
			this._Push(FieldReport_ActionJson(Name, Ok))
	}

	_Perform(Name) {
		global FIELD_REPORT_TAG
		switch Name {
			case "cancel":
				this._CancelRun()
				return true
			case "close":
				; During the run Close asks first and the window stays meanwhile
				if this.Running() {
					this._AskStop(false)
					return true
				}
				Window := this.Window
				this.OnClosed()
				if IsObject(Window)
					Window.Close()
				return true
			case "open_folder":
				if !IsObject(this.Summary)
					throw Error("the run has no results folder yet")
				return this.Effects["open_folder"].Call(this.Summary["dir"], this.Summary.Get("report_file", ""))
					? true : false
			case "copy":
				if !IsObject(this.Summary)
					throw Error("the run has no report yet")
				Ok := this.Effects["copy"].Call(this.Text) ? true : false
				LoggerInfo(FIELD_REPORT_TAG, "Field report copy {1}.", Ok ? "done" : "refused")
				return Ok
			case "issue":
				if !IsObject(this.Summary)
					throw Error("the run has no report yet")
				Opened := this.Effects["issue"].Call(FieldReport_LogLine(this.Summary), this.Text) ? true : false
				if Opened
					LoggerSuccess(FIELD_REPORT_TAG, "Field report issue form opened.")
				else
					LoggerError(FIELD_REPORT_TAG, "The field report issue form could not be opened.")
				return Opened
		}
		throw Error("no handler for the action " . Name)
	}
}





; =============================
; =============================
; ======= 6/ The window =======
; =============================
; =============================

; The shared progress page in a WebView2 window: the WebViewHost base sizes it
; from the manifest entry, seeds the locale and tracks the reading choices
; (ReadingPrefs_Track). The page answers while paused: it only shows a run.
class FieldReportWindow extends WebViewHost {
	static Current := 0
	Owner := 0
	; Whether the window opened: one that never did is no close of the person's
	Opened := false

	/**
	 * Opens the window of one run; a window left open by a finished run is replaced.
	 * @param {FieldReportProgress} Owner
	 * @returns {Boolean} opened
	 */
	static Open(Owner) {
		global FIELD_REPORT_TAG
		Previous := FieldReportWindow.Current
		if IsObject(Previous) && !Previous.ResetDone
			Previous.Close()
		; Without WebView2 the user is told how to recover (maintainer decision 2026-11-21).
		if !WebView_RequireAvailable("field report window")
			return false
		LoggerStart(FIELD_REPORT_TAG, "Opening the field report window…")
		WebViewHost._LoadManifest()
		Host := FieldReportWindow()
		Host.AppId := "field_report" ; config-key-literal-ok: the window's app id, named like the menu row
		Host.Owner := Owner
		Host.Opts := Map("RunsWhilePaused", true,
			"OnReady", (ReadyHost) => ReadyHost._Owned("OnReady"),
			"OnMessage", (MessageHost, Message) => MessageHost._Owned("OnAction",
				(Message is Map) ? Message.Get("action", "") : ""))
		Owner.Bind(Host)
		FieldReportWindow.Current := Host
		try Built := Host._Build()
		catch as Err {
			LoggerError(FIELD_REPORT_TAG, "The field report window could not be created: {1}.", Err.Message)
			Built := false
		}
		if !Built {
			; The caller stops the run (Lost), whose report opens in the one-click dialog
			Owner.Detach(Host)
			Host.Close()
			LoggerError(FIELD_REPORT_TAG, "The field report window could not open.")
			return false
		}
		Host.Opened := true
		Host.Gui.OnEvent("Escape", (*) => Host._Owned("OnAction", "close"))
		LoggerSuccess(FIELD_REPORT_TAG, "Field report window opened.")
		return true
	}

	; Brings the open window back in front, for a click on the row while it runs.
	static BringToFront() {
		Current := FieldReportWindow.Current
		if !IsObject(Current) || Current.ResetDone || Current.CloseRequested || !Current.Gui
			return false
		WMPresentWindow(Current.Gui)
		return true
	}

	; The close box during the run asks first and keeps the window where it is
	; (the base class would destroy it); after the run it closes as any window.
	_OnClose(*) {
		if IsObject(this.Owner) && !this.ResetDone && !this.CloseRequested && this.Owner.Running() {
			this.Owner.OnAction("close")
			return true
		}
		return super._OnClose()
	}

	; Calls the owner while this window is still its own.
	_Owned(Method, Args*) {
		if !IsObject(this.Owner) || this.ResetDone || this.CloseRequested
			return
		this.Owner.%Method%(Args*)
	}

	; Pushes one message into this page.
	Push(Json) {
		if this.ResetDone || this.CloseRequested
			return false
		this.Eval("if(window.receiveFieldReport)window.receiveFieldReport(" . Json . ")")
		return true
	}

	; Closes the window and tells its owner once, whoever closed it; a window
	; that never opened tells nobody (the build's own cleanup closes it too).
	Close() {
		Owner := this.Owner
		this.Owner := 0
		if FieldReportWindow.Current == this
			FieldReportWindow.Current := 0
		if IsObject(Owner) && this.Opened
			Owner.OnClosed()
		super.Close()
	}
}





; ==========================
; ==========================
; ======= 7/ The run =======
; ==========================
; ==========================

; The real collaborators: the session, the notices, the window and its effects,
; and the one-click checks' dialog for a run without a window.
_FieldReport_DefaultDeps() {
	global FIELD_REPORT_TITLE
	return Map(
		"session", FieldRun_StartInApp,
		"coverage", FieldReport_LoadCoverage,
		"busy", (Text) => Ui_MsgBox(Text, t(FIELD_REPORT_TITLE), "Icon!"),
		"window", (Owner) => FieldReportWindow.Open(Owner),
		"front", () => FieldReportWindow.BringToFront(),
		"ask", FieldReport_Ask,
		"show", 0,
		"save", _FieldReport_SaveRun,
		"effects", Map(
			"open_folder", _FieldReport_OpenFolder,
			"copy", CB_Write,
			"issue", (Line, Text) => HealthCheck_ReportFieldRun(Line, Text)))
}

; Opens the results folder in Explorer, with the run's report.json selected
; when it was saved.
_FieldReport_OpenFolder(Dir, File := "") {
	global FIELD_REPORT_TAG
	try {
		if (File != "") && FileExist(File)
			ShellRunner_RevealFile(File)
		else
			ShellRunner_OpenFolder(Dir)
	} catch as Err {
		LoggerWarn(FIELD_REPORT_TAG, "Explorer could not open the results folder: {1}", Err.Message)
		return false
	}
	return true
}

/**
 * Saves the run's aggregate beside its result files; a run whose aggregate
 * cannot be saved is still shown, and the log says why.
 * @param {Object} Session - The field run session (its Spec).
 * @param {Map} Summary
 * @param {String} Text
 * @param {Map} Details
 * @returns {String} The report.json written, "" when it could not be.
 */
_FieldReport_SaveRun(Session, Summary, Text, Details) {
	global FIELD_REPORT_TAG
	try Path := FieldReport_SaveAggregate(Summary, Text, Details, Session.Spec, _FieldReport_StepTitle, ProcessExist())
	catch as Err {
		LoggerError(FIELD_REPORT_TAG, "The field report aggregate could not be saved: {1}", Err.Message)
		return ""
	}
	LoggerInfo(FIELD_REPORT_TAG, "Field report aggregate saved: {1}.", Path)
	return Path
}

/**
 * A question with two labelled buttons that does not wait: the first is the
 * default; Escape and the close box answer "". The open field report window owns
 * it, so a step that brings that window in front never hides it, and nothing is
 * kept on top (core/ui/adapters/choice_question.ahk).
 * @param {String} Title - Brandless caption.
 * @param {String} Text
 * @param {String} First - The default button's label.
 * @param {String} Second
 * @param {Func} Done - (Label) once, with the clicked label or "".
 */
FieldReport_Ask(Title, Text, First, Second, Done) {
	Current := FieldReportWindow.Current
	Owner := (IsObject(Current) && !Current.ResetDone && Current.Gui) ? Current.Gui : 0
	ChoiceQuestion_Ask(Title, Text, First, Second, Done, Owner)
}

; Asks whether to stop the running field report: « Continuer » is the default,
; and Escape or the close box keeps it going.
_FieldReport_ConfirmStop(Ask, Done) {
	global FIELD_REPORT_TITLE
	Stop := t("field_report.confirm_stop.stop")
	Ask.Call(t(FIELD_REPORT_TITLE), t("field_report.confirm_stop.body"), t("field_report.confirm_stop.continue"),
		Stop, (Label) => Done.Call(Label == Stop))
}

; A step reads as its own localized title in the window, never its id (field
; report 2026-12-09, macOS: most steps showed their raw id).
_FieldReport_StepTitle(Step) {
	return t("field_report.step_title." . Step["id"])
}

/**
 * Debug menu: « Lancer le field report (tous les tests) ». Hands the field run
 * session its steps and follows the run in the progress window.
 * @param {Map} Deps - Collaborators (tests) over the real ones: "session" (() ->
 *   session), "coverage" (() -> decoded field_todo_coverage.json), "busy" (Text), "window" (Owner -> Boolean), "front" (() -> Boolean),
 *   "ask" (FieldReport_Ask's), "show" (Title, Text), "effects" (the window's).
 * @returns {Boolean} False when nothing started.
 */
FieldReport_Command(Deps := 0, *) {
	global FIELD_REPORT_TAG
	Real := _FieldReport_DefaultDeps()
	if (Deps is Map)
		for Key, Value in Deps
			Real[Key] := Value
	if _FieldReport_Busy() {
		LoggerWarn(FIELD_REPORT_TAG, "The field report refused: it is still running.")
		if !Real["front"].Call()
			Real["busy"].Call(t("field_check.busy"))
		return false
	}
	try {
		Session := Real["session"].Call()
		Points := FieldReport_PointsByStep(Real["coverage"].Call())
	} catch as Err {
		LoggerError(FIELD_REPORT_TAG, "The field report cannot run: no field run session or coverage ({1}).",
			Err.Message)
		Real["busy"].Call(t("field_check.all.unavailable"))
		return false
	}
	State := {Results: [], Run: 0, Windowed: false, Session: Session}
	Progress := 0
	Ports := Map(
		; From a fresh thread: the close box and the page's message would wait on it
		"confirm_stop", (Done) => TimerArmOneShotMs(_FieldReport_ConfirmStop.Bind(Real["ask"], Done), 1),
		"reopen", () => (State.Windowed := Real["window"].Call(Progress) ? true : false),
		; An input probe takes its own window's focus: raising this one would steal it
		"raise", (Step) => (FIELD_REPORT_TYPING_CHECKS.Has(Step.Get("check", "")) ? false : Real["front"].Call()))
	Progress := FieldReportProgress(Real["effects"], _FieldReport_StepTitle, () => Session.CancelInApp(), Ports)
	Observer := Map(
		"step_started", (Index, Step) => Progress.Started(Step),
		"step_recorded", (Index, Step, Result) => (State.Results.Push(Result),
			Progress.Recorded(Result["step"], Result["verdict"])),
		"finished", _FieldReport_Finish.Bind(Real, Progress, State, Points))
	_FieldReport_SetBusy(true)
	LoggerStart(FIELD_REPORT_TAG, "In-app field report started…")
	State.Run := Session.SubmitInApp(Observer, &Reason)
	if !IsObject(State.Run) {
		_FieldReport_SetBusy(false)
		LoggerWarn(FIELD_REPORT_TAG, "The field report refused by the field run session: {1}.", Reason)
		Real["busy"].Call(t(Reason == "busy" ? "field_check.busy" : "field_check.all.unavailable"))
		return false
	}
	Progress.Attach(State.Run)
	State.Windowed := Real["window"].Call(Progress) ? true : false
	if !State.Windowed {
		; Never unseen: the run stops, and its end opens the report dialog
		LoggerError(FIELD_REPORT_TAG, "The field report window could not open; the run stops.")
		Progress.Lost("window_unavailable")
	}
	return true
}

; Logs the evidence line, saves the run's aggregate and hands the report to the
; window once the run ended, or to the one-click checks' dialog when no window
; opened.
_FieldReport_Finish(Deps, Progress, State, Points, Done, Dir) {
	global FIELD_REPORT_TAG, FIELD_REPORT_TITLE
	_FieldReport_SetBusy(false)
	Summary := FieldReport_Summary(State.Results, State.Run["not_run"], State.Run["steps"], Done, Dir, Points)
	LoggerEvidence(FIELD_REPORT_TAG, "Field report result: {1}", FieldReport_LogLine(Summary))
	LoggerSuccess(FIELD_REPORT_TAG, "In-app field report finished: {1}.",
		Summary["interrupted"] ? "interrupted" : Summary["passed"] ? "pass" : "fail")
	Text := FieldReport_Text(Summary, t)
	Details := FieldReport_StepDetails(Summary, t)
	Summary["details"] := Details
	Summary["report_file"] := Deps["save"].Call(State.Session, Summary, Text, Details)
	Progress.Finished(Summary, Text)
	if !State.Windowed {
		LoggerWarn(FIELD_REPORT_TAG, "The field report window is not open; the report opens in a dialog.")
		ComposerCheck_ShowText(Text, Deps["show"], FIELD_REPORT_TITLE)
	}
}

/**
 * The busy flag of the one in-app run: true while it goes on. A re-entrancy
 * flag that starts false, held in this function rather than a module global,
 * so there is no initialization for a state guard to wait on.
 * @param {Boolean} Value - The new state; omitted, the flag is only read.
 * @returns {Boolean} The flag after the call.
 */
_FieldReport_Busy(Value := unset) {
	static Busy := false
	if IsSet(Value)
		Busy := Value
	return Busy
}

; Sets the busy flag of the one run.
_FieldReport_SetBusy(Value) {
	_FieldReport_Busy(Value)
}





; ================================================
; ================================================
; ======= 8/ The run its driver died under =======
; ================================================
; ================================================

/**
 * The text of the notice of a run its driver died under.
 * @param {Map} Run - From FieldRun_TakeInterruptedInApp.
 * @param {Func} TranslateFn - Locale key -> text.
 * @returns {String}
 */
FieldReport_InterruptedText(Run, TranslateFn) {
	global FIELD_REPORT_INTERRUPTED_CAUSES
	Step := Run["step"] != "" ? TranslateFn.Call("field_report.step_title." . Run["step"])
		: TranslateFn.Call("field_report.interrupted.no_step")
	Kind := FIELD_REPORT_INTERRUPTED_CAUSES.Has(Run["kind"]) ? Run["kind"] : "unknown"
	Cause := TranslateFn.Call("field_report.interrupted.cause." . Kind) . " (" . Run["reason"] . ")"
	return Format(TranslateFn.Call("field_report.interrupted.body"), Run["index"] > 0 ? Run["index"] : "?",
		Run["total"], Step, Cause, Run["dir"])
}

/**
 * Tells the person, once, about the in-app run a reload, a quit or a crash
 * cut short: the step it stopped at, why, and the folder of its partial
 * report, with a button that shows it in Explorer. Called at boot.
 * @param {Map} Deps - Collaborators (tests) over the real ones: "interrupted"
 *   (() -> Run or 0), "ask" (FieldReport_Ask's), "open_folder" (Dir -> Boolean).
 * @returns {Boolean} Whether a notice was shown.
 */
FieldReport_ShowInterruptedRun(Deps := 0) {
	global FIELD_REPORT_TAG
	Real := Map("interrupted", () => FieldRun_TakeInterruptedInApp(), "ask", FieldReport_Ask,
		"open_folder", _FieldReport_OpenFolder)
	if (Deps is Map)
		for Key, Value in Deps
			Real[Key] := Value
	try Interrupted := Real["interrupted"].Call()
	catch as Err {
		LoggerError(FIELD_REPORT_TAG, "The interrupted field report could not be read: {1}", Err.Message)
		return false
	}
	if !IsObject(Interrupted)
		return false
	Open := t("field_report.open_explorer")
	Real["ask"].Call(t("field_report.interrupted.title"), FieldReport_InterruptedText(Interrupted, t), Open,
		t("field_check.close"), _FieldReport_InterruptedAnswer.Bind(Real["open_folder"], Interrupted["dir"], Open))
	LoggerInfo(FIELD_REPORT_TAG, "The interrupted field report {1} is told.", Interrupted["request_id"])
	return true
}

; Shows the partial report's folder when the person asked for it.
_FieldReport_InterruptedAnswer(OpenFn, Dir, Open, Label) {
	global FIELD_REPORT_TAG
	if Label != Open
		return
	if !OpenFn.Call(Dir)
		LoggerError(FIELD_REPORT_TAG, "The interrupted field report folder could not be shown.")
}

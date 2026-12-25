; hotstrings/engine/template/expansion.ahk

; ==============================================================================
; MODULE: Hotstring Template Expansion (Windows)
; DESCRIPTION:
; The join between the matcher and the template owners: the loader admission
; of a `template = true` entry (the AutoHotkey twin of
; _shared/hotstrings/engine/template/entry.lua), and the run of a fired template
; entry: secure-field gate, prefetch under one deadline, render, then the
; operation executor (executor.ahk) and the counters commit (counters.ahk).
;
; FEATURES & RATIONALE:
; 1. Order of events (packages/features/hotstrings/docs/hotstring-templates.md): the gate first, no
;    source is read in a secure field; a refusal of the prefetch or the render
;    leaves the trigger as typed, logs ONE warning (reason and variable name,
;    never a value) and shows the translated notice; only then is the trigger
;    erased and the operations performed.
; 2. The run is deferred to a timer turn: the matcher's key callback never
;    waits for a copy, the UIA worker or a file. A key the driver holds back
;    (Enter, Tab) is owned by the expansion and typed back on a refusal, so it
;    never submits a form before the template's text.
;    In a known browser the erase reads the field's selection first, as a
;    plain replacement does (inline_completion.ahk): an address bar's inline
;    completion takes one more Backspace.
; 3. A physical key, a focus change or a pause between the trigger and the
;    output cancels the run (one WARNING): the erase count would be wrong.
; 4. A newer template cancels an older one still waiting.
; 5. Counters are committed after the last operation succeeded, never before.
; 6. Every desktop call is a port (HsTplDefaultPorts), so the suite drives the
;    ordering, the refusals and the commit rule with fakes.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\api.ahk
#Include %A_LineFile%\..\results.ahk
#Include %A_LineFile%\..\draws.ahk
#Include %A_LineFile%\..\counters.ahk
#Include %A_LineFile%\..\sources.ahk
#Include %A_LineFile%\..\keystrokes.ahk
#Include %A_LineFile%\..\executor.ahk
#Include %A_LineFile%\..\..\..\adapters\template_desktop.ahk

; Bumped by each template run that starts its output: an older run still
; waiting (a {wait}) compares it with the one it started under.
global _HsTplGeneration := 0





; =======================================
; =======================================
; ======= 1/ The loader admission =======
; =======================================
; =======================================

/**
 * Decides whether a `template = true` entry is admitted, and compiles it.
 * @param {String} Output The entry's output, as decoded from the TOML.
 * @param {Any} Template The flag: true or false (1 or 0); anything else is refused.
 * @param {Boolean} HasAction Whether the entry also names an action.
 * @param {Map} Entry Holds `alternatives` and `pick` when the entry names them, else 0.
 * @param {Map} Refusal Set to Map(reason, pos, name, result) when refused; result is the
 *   place of the broken text in an entry with several, else 0.
 * @returns {Map|Integer} The compiled template, or 0 when refused.
 */
HsTplAdmitEntry(Output, Template, HasAction, &Refusal := 0, Entry := 0) {
	Refusal := 0
	if !(Template is Integer) || (Template != 0 && Template != 1) {
		Refusal := Map("reason", "template_not_boolean", "pos", 0, "name", "", "result", 0)
		return 0
	}
	if HasAction {
		Refusal := Map("reason", "template_with_action", "pos", 0, "name", "", "result", 0)
		return 0
	}
	if !(Output is String) {
		Refusal := Map("reason", "template_not_boolean", "pos", 0, "name", "", "result", 0)
		return 0
	}
	Several := HsTplHasSeveral(Entry)
	if (Several && !Template) {
		Refusal := Map("reason", "alternatives_without_template", "pos", 0, "name", "", "result", 0)
		return 0
	}
	Compiled := Several
		? HsTplCompileResults(HsTplSharedRegistry(), Output, Entry.Get("alternatives", ""), Entry.Get("pick", "choose"), "windows")
		: HsTplCompile(HsTplSharedRegistry(), Output, "windows")
	if !Compiled["ok"] {
		Refusal := Map("reason", Compiled["reason"], "pos", Compiled.Get("pos", 0), "name", Compiled.Get("name", ""),
			"result", Compiled.Get("result", 0))
		return 0
	}
	return Compiled
}





; ===================================
; ===================================
; ======= 2/ The template run =======
; ===================================
; ===================================

/**
 * One fired template entry, from the gate to the counters commit.
 * Options: "erase", "tail" (the injection plan of the trigger), "held" (an end
 * key the expansion owns, typed back on a refusal), "private".
 * Ports: see HsTplDefaultPorts.
 */
class HsTplExpansion {
	__New(Compiled, Options, Ports) {
		this.MarkTyped := () => 0
		this.Options := Options
		this.Ports := Ports
		this.Compiled := this.Take(Compiled)
		this.Registry := Ports.Has("registry") ? Ports["registry"] : HsTplSharedRegistry()
		this.Started := 0
		this.Capture := 0
		this.Done := false
		this.Outcome := ""
	}

	; An entry with several results in random mode types one of them.
	Take(Compiled) {
		Taken := HsTplTakeResult(Compiled, this.Ports["random"], &Typed)
		this.MarkTyped := Typed
		return Taken
	}

	; Milliseconds left on the one prefetch deadline.
	Remaining() {
		return this.Ports["deadline_ms"] - (this.Ports["now_ms"].Call() - this.Started)
	}

	; The first timer turn after the trigger: captures the destination, then the gate.
	Run(*) {
		this.Started := this.Ports["now_ms"].Call()
		this.Capture := this.Ports["capture"].Call()
		this.Gate()
	}

	; Waits for the secure-field verdict: an unclassified field is secure until
	; its UIA probe answers, so it is asked again until the deadline.
	Gate(*) {
		if this.Done
			return
		if !this.Ports["same"].Call(this.Capture)
			return this.Cancel()
		if this.Ports["secure"].Call() {
			if (this.Remaining() > this.Ports["poll_ms"])
				return this.Ports["arm"].Call(ObjBindMethod(this, "Gate"), this.Ports["poll_ms"])
			return this.Refuse("secure_field", "")
		}
		this.Admitted()
	}

	; The gate is open: reads the values, then renders.
	Admitted() {
		Requirements := HsTplRequirements(this.Compiled)
		if (Requirements.Length > 0 || HsTplIsSecret(this.Compiled))
			this.Options["private"] := true
		this.Prefetch(Requirements, ObjBindMethod(this, "Render"))
	}

	; Reads values under what is left of the deadline, then calls Answer(Values).
	Prefetch(Requirements, Answer) {
		Fetch := HsTplFetch(Requirements, Map("deadline_ms", Max(1, this.Remaining()), "ports", this.Ports["sources"],
			"limits", this.Registry.Limits, "poll_ms", this.Ports["poll_ms"], "arm", this.Ports["arm"],
			"now", this.Ports["now_ms"]), Answer)
		Fetch.Start()
	}

	; What a template is rendered with, over the fetched values.
	EnvOf(Values) {
		return {Os: "windows", Now: this.Ports["now"].Call(), Timestamp: this.Ports["timestamp"].Call(),
			Lang: this.Ports["language"].Call(), Provider: HsTplValuesProvider(Values), Uuid: this.Ports["uuid"],
			Random: this.Ports["random"], SecureRandom: this.Ports["secure_random"], Counter: this.Ports["counter"]}
	}

	; The values are in: renders, then runs the operations.
	Render(Values) {
		if this.Done
			return
		if !this.Ports["same"].Call(this.Capture)
			return this.Cancel()
		Result := HsTplRender(this.Registry, this.Compiled, this.EnvOf(Values))
		if !Result["ok"]
			return this.Refuse(Result["reason"], Result.Get("name", ""))
		this.TypeOut(Result)
	}

	; Erases the trigger and runs an operation list.
	TypeOut(Result) {
		; A browser's address bar may hold an inline completion the first
		; Backspace would only clear: the port reads it, then the output runs
		; with its count. Not asked, the exact count is typed at once.
		Erase := this.Options["erase"]
		if !this.Ports["inline"].Call(Erase, ObjBindMethod(this, "Output", Result))
			this.Output(Result, Erase)
	}

	; Types the rendered operations after an erase of Erase Backspaces.
	Output(Result, Erase) {
		global _HsTplGeneration
		if this.Done
			return
		if !this.Ports["same"].Call(this.Capture)
			return this.Cancel()
		_HsTplGeneration += 1
		Generation := _HsTplGeneration
		this.Commits := Result["commits"]
		this.Ports["reset"].Call()
		LoggerDebug("HsTemplate", "Running a template of {1} operation(s).", Result["ops"].Length)
		Sink := this.Ports["sink"].Call(this.Options["private"], this.Capture, Generation)
		HsTplRun(Result["ops"], Map("erase", Erase, "tail", this.Options["tail"],
			"paste_text", this.Ports["paste_text"].Call(), "insertion_rule", this.Ports["insertion_rule"].Call(), "sink", Sink,
			"finished", ObjBindMethod(this, "Finished"))).Start()
	}

	; The executor ended: counters only after a success.
	Finished(Ok, Reason, Index) {
		this.Done := true
		if !Ok {
			this.Outcome := "failed"
			LoggerError("HsTemplate", "The template stopped at operation {1}; no counter was committed.", Index)
			return
		}
		this.Outcome := "done"
		this.MarkTyped.Call()
		if !this.Ports["commit"].Call(this.Commits)
			LoggerError("HsTemplate", "The template ran but its counters were not saved.")
		LoggerDebug("HsTemplate", "The template ran {1} operation(s).", Index)
	}

	; Nothing typed: the trigger stays, one warning, one notice, the held key back.
	Refuse(Reason, Name) {
		this.Done := true
		this.Outcome := "refused:" . Reason
		LoggerWarn("HsTemplate", "A template hotstring was not expanded: {1} (variable {2}, {3} character(s)).",
			Reason, Name != "" ? Name : "-", StrLen(Name))
		this.Ports["notice"].Call(StrReplace(this.Ports["translate"].Call("hotstring_template.refusal." . Reason),
			"%1", Name))
		if (this.Options["held"] != "")
			this.Ports["retype"].Call(this.Options["held"])
	}

	; The user acted between the trigger and the output: nothing is typed.
	Cancel() {
		this.Done := true
		this.Outcome := "cancelled"
		LoggerWarn("HsTemplate", "A template hotstring was cancelled: the input or the focus changed before its output.")
	}
}





; =====================================
; =====================================
; ======= 3/ The driver's ports =======
; =====================================
; =====================================

; The destination and the input state a run is held to.
_HsTplCapture() {
	return Map("hwnd", WinExist("A"), "control", WIGetFocusedControlToken(),
		"physical", KS_GetPhysicalInputGeneration())
}

; Whether nothing changed since the capture: no pause, no focus change, no key.
_HsTplSameInput(Capture) {
	return !A_IsSuspended && _HsTplSameDestination(Capture)
		&& KS_GetPhysicalInputGeneration() == Capture["physical"]
}

; Whether the output may continue after a wait: same window and control, no
; pause, no newer template. Keys typed during a wait reach the field normally.
_HsTplSameDestination(Capture, Generation := -1) {
	global _HsTplGeneration
	return !A_IsSuspended && WinExist("A") == Capture["hwnd"]
		&& WIGetFocusedControlToken() == Capture["control"]
		&& (Generation < 0 || Generation == _HsTplGeneration)
}

; Sends one Send string of the template as a hotstring burst: one SendInput,
; marked synthetic for the keystats (private when the template read a value)
; and hidden from the prefix watcher, like every expansion.
_HsTplSendKeys(IsPrivate, Keys) {
	global _SendHook, HSE_SUPPRESS_RELEASE_DELAY_MS
	if IsSet(PrefixWatcherSuppress)
		PrefixWatcherSuppress(true)
	else
		HSE_Suppress(true)
	Owner := 0
	try Owner := KL_MarkSynthetic("hotstring", IsPrivate)
	Sent := false
	try {
		PreviousCritical := Critical("On")
		try {
			if _SendHook
				Sent := _SendVerdictSucceeded(_SendHook("SendFinalResult", Keys, false))
			else
				Sent := _HSE_SendWithAltGrUp(() => (_HSE_SendBurstUnpaced(Keys), true))
		} finally Critical(PreviousCritical)
	} catch as Err {
		LoggerError("HsTemplate", "A template burst was refused by Windows ({1}).", Type(Err))
		Sent := false
	} finally {
		Release := IsSet(PrefixWatcherSuppress) ? PrefixWatcherSuppress.Bind(false) : HSE_Suppress.Bind(false)
		SetTimer(Release, -HSE_SUPPRESS_RELEASE_DELAY_MS)
		SetTimer(KL_ClearSynthetic.Bind(Owner), -HSE_SUPPRESS_RELEASE_DELAY_MS)
	}
	if Sent
		_LSCResetFrom([])
	return Sent ? true : false
}

; Reads a browser field's inline completion before a template's erase, through
; the plain replacement's selection request (inline_completion.ahk).
; @param Erase {Integer} The Backspaces the plan sends.
; @param Proceed {Func} (Backspaces) once the selection was read.
; @param Host {Map|Integer} The output-host receipt; 0 reads the foreground.
; @returns {Boolean} Whether Proceed will be called; false types the exact count now.
_HsTplInlineCompletion(Erase, Proceed, Host := 0) {
	if !(Host is Map)
		Host := OutputHostResolve()
	if !HSE_InlineCompletionWanted(Host, Erase)
		return false
	Owner := Map("Backspaces", Erase)
	return HSE_InlineCompletionSchedule(Owner, Host, () => Proceed.Call(Owner["Backspaces"]), 0)
}

; The executor's sink over the driver's existing output paths.
_HsTplDefaultSink(IsPrivate, Capture, Generation) {
	return Map(
		"burst", _HsTplSendKeys.Bind(IsPrivate),
		"paste", (Text, Done) => TextSend(Text, Map("mode", "clipboard"), Done),
		"notify", (Text) => NotifierSend(Text, Map("level", "info")),
		"beep", HsTplDesktopBeep,
		"open", _HsTplOpenUrl,
		"workflow", (Id) => WorkflowsRunEntryAction(Map("action", "run_workflow", "workflow", Id)),
		"after", (Ms, Fn) => TimerArmOneShotMs(Fn, Max(1, Ms)),
		"current", _HsTplSameDestination.Bind(Capture, Generation),
		"chord", HsTplChordKeys)
}

; Opens an http or https address in the default browser, as the shell does.
_HsTplOpenUrl(Url) {
	if !HsTplIsWebUrl(Url)
		return false
	try {
		SystemControl().Launch(Url)
		return true
	} catch as Err {
		LoggerWarn("HsTemplate", "The shell refused to open a template address ({1}).", Type(Err))
		return false
	}
}

; Forgets the typed context: a template types keys and text the matcher cannot
; follow, like an action entry.
_HsTplResetMatcher() {
	global HSE_Buffer, HSE_PrivateAncestry, HSE_StartIsWordBoundary
	TypedWord_Leave("gone")
	HSE_Buffer := ""
	HSE_PrivateAncestry := ""
	HSE_StartIsWordBoundary := false
	if IsSet(_ResetPrefixBuffer)
		_ResetPrefixBuffer(true)
}

; The local wall clock, read once, with the Lua field names.
_HsTplNow() {
	Stamp := A_Now
	return Map("year", Integer(SubStr(Stamp, 1, 4)), "month", Integer(SubStr(Stamp, 5, 2)),
		"day", Integer(SubStr(Stamp, 7, 2)), "hour", Integer(SubStr(Stamp, 9, 2)),
		"min", Integer(SubStr(Stamp, 11, 2)), "sec", Integer(SubStr(Stamp, 13, 2)))
}

/**
 * The driver's ports of a template run. A test replaces any of them.
 * @returns {Map}
 */
HsTplDefaultPorts() {
	return Map(
		"deadline_ms", TimingsGet("hotstrings", "template_prefetch_deadline_ms"),
		"poll_ms", TimingsGet("hotstrings", "template_prefetch_poll_ms"),
		"now_ms", () => A_TickCount,
		"arm", _HsTplArmOnce,
		"capture", _HsTplCapture,
		"same", _HsTplSameInput,
		"back", (Capture) => _HsTplSameDestination(Capture),
		"palette", Map("catalogue", HotstringPalette_Catalogue, "open", HotstringPalette_Pick,
			"choose", HotstringPalette_Choose),
		"secure", () => SFD_IsSecureField(),
		"sources", HsTplDefaultSources(),
		"now", _HsTplNow,
		"timestamp", () => DateDiff(A_NowUTC, "19700101000000", "Seconds"),
		"language", () => I18nGetLocale(),
		"uuid", HsTplDesktopUuid,
		"random", (Low, High) => Random(Low, High),
		"secure_random", CryptoRandomInteger,
		"counter", (Name) => HsTplCountersNext(HsTplCountersPath(), Name),
		"commit", (Commits) => HsTplCountersCommit(HsTplCountersPath(), Commits),
		"reset", _HsTplResetMatcher,
		"sink", _HsTplDefaultSink,
		"inline", _HsTplInlineCompletion,
		"paste_text", () => OutputHostTakesTextByPaste(OutputHostResolve()),
		"insertion_rule", () => InsertionPolicyRule(OutputHostResolve()["Exe"]),
		"notice", (Text) => NotifierSend(Text, Map("level", "warning")),
		"translate", (Key) => t(Key),
		"retype", (Text) => _HsTplSendKeys(false, HsTplLiteralKeys(Text)))
}

; Test seam: replaces the ports of the next dispatched runs (0 restores them).
global _HsTplPortsOverride := 0

/**
 * Hands a fired template entry to its run, on the next timer turn.
 * @param {Object} Spec The matched spec, with EntryTemplate.
 * @param {String} EndChar The end character, "" on the auto path.
 * @param {Boolean} ForceConsumeEndChar The caller swallows the end character.
 * @param {Boolean} EndCharOnScreen Whether the application already holds it.
 * @param {Integer} ExtraErase Characters to erase beyond the trigger's own, over a
 *   shorter hotstring (longer_match.ahk).
 * @returns {Map|Boolean} Map("Pending", true, "Run", run) once scheduled, false when paused.
 */
HsTplDispatch(Spec, EndChar, ForceConsumeEndChar, EndCharOnScreen, ExtraErase := 0) {
	global HSE_TypoNbspStripped, _HsTplPortsOverride
	if A_IsSuspended
		return false
	; The erasure an action entry plans with its trigger erased (action_entry.ahk):
	; the trigger, the end character when it is on screen, a stripped no-break space.
	Plan := HSE_ActionEntryPlan(Map("path", _HSE_ExpansionPath(EndChar),
		"trigger_len", _TextCodepointLength(Spec.Trigger), "event_len", _TextCodepointLength(EndChar),
		"event_on_screen", EndCharOnScreen ? 1 : 0, "event_text", EndChar, "terminator", EndChar,
		"consume_terminator", _HSE_EndCharConsumed(EndChar, ForceConsumeEndChar),
		"nbsp_stripped", HSE_TypoNbspStripped, "output", "", "erase_trigger", true))
	Held := (!EndCharOnScreen && EndChar != "") ? EndChar : ""
	; The driver's own ports unless a test installed its fakes; a seam that is
	; neither 0 nor a Map is a broken test setup, refused instead of half-used.
	if !_HsTplPortsOverride
		Ports := HsTplDefaultPorts()
	else if (_HsTplPortsOverride is Map)
		Ports := _HsTplPortsOverride
	else
		throw TypeError("the template ports override must be a Map or 0")
	Runner := HsTplAsks(Spec.EntryTemplate) ? HsTplChoiceRun : HsTplExpansion
	Expansion := Runner(Spec.EntryTemplate, Map("erase", Plan["erase"] + ExtraErase, "held", Held,
		; What was typed while the entry waited is typed back with the end character.
		"tail", (Spec.HasOwnProp("TypedBack") ? Spec.TypedBack : "") . Plan["tail"],
		"private", Spec.HasOwnProp("IsPrivate") && Spec.IsPrivate ? true : false), Ports)
	Ports["arm"].Call(ObjBindMethod(Expansion, "Run"), 1)
	return Map("Pending", true, "Run", Expansion)
}

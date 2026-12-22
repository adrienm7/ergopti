; hotstrings/engine/template/sources.ahk

; ==============================================================================
; MODULE: Hotstring Template Providers (Windows)
; DESCRIPTION:
; Resolves the provider variables of a hotstring output template (clipboard,
; selection, url, title, app, user, host, locale, lang, battery,
; clipboard_history, pi, file) before the shared renderer runs, under the one
; prefetch deadline of packages/features/hotstrings/docs/hotstring-templates.md. Each value is text;
; a source Windows cannot give is a reason of the registry's vocabulary.
;
; FEATURES & RATIONALE:
; 1. Every source is a port: Func(Argument, Request, Answer), Answer called
;    once with Map("value", text) or Map("reason", reason), at once or later.
;    The suite drives each refusal through fakes; HsTplDefaultSources() wires
;    the driver's own owners (the clipboard adapter, GetSelectionAsync, the UIA
;    probe worker, the window manager, the personal information, the desktop
;    adapter).
; 2. One deadline for the whole fetch: past it every unanswered source is
;    `cancelled` and a late answer is ignored.
; 3. `selection` is the copy-and-restore of GetSelectionAsync, never in a
;    terminal, where Ctrl+C would interrupt the running program (not_supported).
; 4. `url` reads the address bar of the foreground Chrome, Edge, Firefox or
;    Brave window in the UIA probe worker; any other window is no_browser_url.
; 5. `file` reads only below the personal hotstrings folder, through the real
;    path: a link or junction that leads out is refused.
; 6. Nothing here logs a value: a variable name, a reason or a length only.
; ==============================================================================

#Requires AutoHotkey v2.0

/**
 * One fetch of the values a template needs.
 * Options: "deadline_ms" (Integer), "ports" (Map name -> Func(Argument,
 * Request, Answer)), "now" (Func -> milliseconds, A_TickCount by default),
 * "arm" (Func(Fn, Ms) -> cancel Func, a one-shot timer by default), plus any
 * field the ports read from the Request (limits, poll_ms).
 */
class HsTplFetch {
	__New(Requirements, Options, Done) {
		this.Requirements := Requirements
		this.Options := Options
		this.Done := Done
		this.Values := Map()
		this.Index := 0
		this.Finished := false
		this.Waiting := false
		this.Now := Options.Get("now", () => A_TickCount)
		this.Started := this.Now.Call()
		this.CancelTimer := 0
		this.Calling := false
	}

	; Starts the fetch; Done(Values) runs once, possibly before Start returns.
	Start() {
		if (this.Requirements.Length > 0) {
			Arm := this.Options.Get("arm", _HsTplArmOnce)
			this.CancelTimer := Arm.Call(ObjBindMethod(this, "Expire"), this.Options["deadline_ms"])
		}
		this.Next()
	}

	; Milliseconds left on the deadline.
	Remaining() {
		return this.Options["deadline_ms"] - (this.Now.Call() - this.Started)
	}

	Next() {
		while !this.Finished && !this.Waiting {
			this.Index += 1
			if (this.Index > this.Requirements.Length)
				return this.Finish()
			Requirement := this.Requirements[this.Index]
			Key := HsTplProviderKey(Requirement["name"], Requirement.Get("argument", ""))
			if this.Values.Has(Key)
				continue
			if (this.Remaining() <= 0)
				return this.Expire()
			Ports := this.Options["ports"]
			if !Ports.Has(Requirement["name"])
				throw ValueError("template provider has no source for " . Requirement["name"])
			this.Waiting := true
			Answer := ObjBindMethod(this, "Answer", this.Index, Key, Requirement["name"])
			; An answer given inside the call is taken by this loop, not by a
			; nested one, so the requirements advance one at a time.
			this.Calling := true
			try {
				Ports[Requirement["name"]].Call(Requirement.Get("argument", ""), this, Answer)
			} catch as Err {
				; The message could name a path or hold a value: the name only.
				LoggerError("HsTemplate", "The source of '{1}' raised ({2}).", Requirement["name"], Type(Err))
				Answer.Call(Map("reason", "unavailable"))
			} finally {
				this.Calling := false
			}
		}
	}

	; A source's answer; a late or repeated one is ignored.
	Answer(Index, Key, Name, Result) {
		if (this.Finished || Index != this.Index || !this.Waiting)
			return
		this.Values[Key] := HsTplNormalizeAnswer(Result)
		this.Waiting := false
		if !this.Calling
			this.Next()
	}

	; The deadline passed: every unanswered source is cancelled.
	Expire(*) {
		if this.Finished
			return
		for Requirement in this.Requirements {
			Key := HsTplProviderKey(Requirement["name"], Requirement.Get("argument", ""))
			if !this.Values.Has(Key) {
				this.Values[Key] := Map("reason", "cancelled")
				LoggerWarn("HsTemplate", "The template deadline passed before '{1}' was read.", Requirement["name"])
			}
		}
		this.Finish()
	}

	Finish() {
		if this.Finished
			return
		this.Finished := true
		if HasMethod(this.CancelTimer)
			this.CancelTimer.Call()
		this.Done.Call(this.Values)
	}
}

; A one-shot timer; the answer cancels it.
_HsTplArmOnce(Fn, Ms) {
	Bound := () => Fn.Call()
	TimerArmOneShotMs(Bound, Max(1, Ms))
	return () => TimerSetCallback(Bound, 0)
}

; A source's answer in the contract's shape: a text value, or a reason of the
; registry's provider vocabulary (any other reason reads as unavailable).
; @param {Map} Result
; @returns {Map}
HsTplNormalizeAnswer(Result) {
	if (Result is Map) && Result.Has("value") && (Result["value"] is String)
		return Map("value", Result["value"])
	Reason := (Result is Map) ? Result.Get("reason", "") : ""
	if !HsTplSharedRegistry().ProviderReason.Has(Reason)
		Reason := "unavailable"
	return Map("reason", Reason)
}





; =======================================
; =======================================
; ======= 2/ The driver's sources =======
; =======================================
; =======================================

; The browsers whose address bar the UIA worker reads, by process name. The
; names are only compared with the foreground window's process: the driver
; never starts a browser here, so the table keeps the one-name-per-row shape the
; owned runtimes inventory reads as a comparison, not a launch.
_HsTplBrowserProcesses() {
	static Names := Map(
		"chrome.exe", true,
		"msedge.exe", true,
		"firefox.exe", true,
		"brave.exe", true)
	return Names
}

; Whether the personal information family is on.
_HsTplPersonalInfoEnabled() {
	global Features
	if !IsSet(Features)
		return false
	try return Features["hotstrings"]["dynamic"][ConfigLeaf.TEXT_EXPANSION_PERSONAL_INFORMATION]["enabled"] ? true : false
	catch
		return false
}

_HsTplSourceClipboard(Argument, Request, Answer) {
	; While a paste or a text action borrows the clipboard it holds Ergopti's own
	; payload, never the user's: the value would be a lie.
	if CB_IsDriverPasteActive()
		return Answer.Call(Map("reason", "unavailable"))
	Answer.Call(Map("value", CB_Read()))
}

_HsTplSourceSelection(Argument, Request, Answer) {
	Host := OutputHostResolve(_HSE_OutputHostNeedsTitle)
	if !Host["Valid"]
		return Answer.Call(Map("reason", "unavailable"))
	if _HSE_IsTerminalInputHost(Host["Exe"], Host["Title"])
		return Answer.Call(Map("reason", "not_supported"))
	Started := GetSelectionAsync((Text) => Answer.Call(Map("value", Text)),
		Map("on_empty", () => Answer.Call(Map("value", ""))))
	if !Started
		Answer.Call(Map("reason", "unavailable"))
}

_HsTplSourceUrl(Argument, Request, Answer) {
	Hwnd := WinExist("A")
	try Process := StrLower(WinGetProcessName("ahk_id " . Hwnd))
	catch
		return Answer.Call(Map("reason", "no_browser_url"))
	if !_HsTplBrowserProcesses().Has(Process)
		return Answer.Call(Map("reason", "no_browser_url"))
	if !IsSet(UIA)
		return Answer.Call(Map("reason", "not_supported"))
	Context := Map("Hwnd", Hwnd, "Control", WIGetFocusedControlToken(),
		"InputEpoch", KS_GetPhysicalInputGeneration(), "ProcName", Process)
	OnTerminal(Status, Context, Result) {
		if (Status == "ok")
			return Answer.Call(Map("value", Result.Get("Text", "")))
		if (Status == "denied")
			return Answer.Call(Map("reason", "permission_missing"))
		if (Status == "timeout")
			return Answer.Call(Map("reason", "cancelled"))
		if (Status == "no_url")
			return Answer.Call(Map("reason", "no_browser_url"))
		Answer.Call(Map("reason", "unavailable"))
	}
	Ask(*) {
		if Request.Finished
			return
		if !UIASW_IsIdle() {
			if !UIASW_IsReady() && !UIASW_StartWhenQuiet(false)
				return Answer.Call(Map("reason", "not_supported"))
			if (Request.Remaining() <= Request.Options["poll_ms"])
				return Answer.Call(Map("reason", "cancelled"))
			return _HsTplArmOnce(Ask, Request.Options["poll_ms"])
		}
		if !UIASW_RequestUrl(Context, OnTerminal, Max(1, Request.Remaining()))
			Answer.Call(Map("reason", "unavailable"))
	}
	Ask()
}

_HsTplSourceTitle(Argument, Request, Answer) {
	Answer.Call(Map("value", WMGetFocused()["title"]))
}

_HsTplSourceApp(Argument, Request, Answer) {
	Process := WMGetFocused()["process"]
	if (Process == "")
		return Answer.Call(Map("reason", "unavailable"))
	Answer.Call(Map("value", RegExReplace(Process, "i)\.exe$")))
}

_HsTplSourceUser(Argument, Request, Answer) {
	Answer.Call(A_UserName == "" ? Map("reason", "unavailable") : Map("value", A_UserName))
}

_HsTplSourceHost(Argument, Request, Answer) {
	Answer.Call(A_ComputerName == "" ? Map("reason", "unavailable") : Map("value", A_ComputerName))
}

_HsTplSourceLang(Argument, Request, Answer) {
	Code := I18nGetLocale()
	Answer.Call((Code is String) && Code != "" ? Map("value", Code) : Map("reason", "unavailable"))
}

_HsTplSourceClipboardHistory(Argument, Request, Answer) {
	Answer.Call(HsTplDesktopClipboardHistory(Integer(Argument), A_TickCount + Max(1, Request.Remaining()),
		Request.Options["poll_ms"]))
}

_HsTplSourcePersonalInfo(Argument, Request, Answer) {
	global PersonalInformation
	if !_HsTplPersonalInfoEnabled() || !IsSet(PersonalInformation)
		return Answer.Call(Map("reason", "unavailable"))
	if !PersonalInformation.Has(Argument)
		return Answer.Call(Map("reason", "not_found"))
	Answer.Call(Map("value", String(PersonalInformation[Argument])))
}

/**
 * Reads a file below a folder, by its real path.
 * @param {String} Folder The personal folder.
 * @param {String} Relative Relative path, already checked by the template parser.
 * @param {Integer} MaxBytes limits.file_max_bytes.
 * @param {Func} RealPath (Path) -> Map("path") or Map("reason").
 * @param {Func} ReadFile (Path, MaxBytes) -> String, or a non-String on failure.
 * @returns {Map} value or reason.
 */
HsTplPersonalFile(Folder, Relative, MaxBytes, RealPath, ReadFile) {
	Root := RealPath.Call(Folder)
	if !Root.Has("path")
		return Map("reason", "unavailable")
	Real := RealPath.Call(RTrim(Folder, "\") . "\" . StrReplace(Relative, "/", "\"))
	if !Real.Has("path")
		return Map("reason", Real["reason"] == "not_found" ? "not_found" : "unavailable")
	; The parser refuses `..`; a link or junction can still lead out.
	Prefix := RTrim(Root["path"], "\") . "\"
	if (SubStr(Real["path"], 1, StrLen(Prefix)) != Prefix)
		return Map("reason", "unavailable")
	Content := ReadFile.Call(Real["path"], MaxBytes)
	if !(Content is String)
		return Map("reason", "unavailable")
	return Map("value", Content)
}

_HsTplSourceFile(Argument, Request, Answer) {
	SplitPath(PersonalTomlPath(), , &Folder)
	Answer.Call(HsTplPersonalFile(Folder, Argument, Request.Options["limits"]["file_max_bytes"],
		HsTplDesktopRealPath, FSReadUtf8ExactBounded))
}

; The driver's sources, by provider name.
; @returns {Map}
HsTplDefaultSources() {
	return Map(
		"clipboard", _HsTplSourceClipboard,
		"selection", _HsTplSourceSelection,
		"url", _HsTplSourceUrl,
		"title", _HsTplSourceTitle,
		"app", _HsTplSourceApp,
		"user", _HsTplSourceUser,
		"host", _HsTplSourceHost,
		"locale", (Argument, Request, Answer) => Answer.Call(HsTplDesktopLocale()),
		"lang", _HsTplSourceLang,
		"battery", (Argument, Request, Answer) => Answer.Call(HsTplDesktopBattery()),
		"clipboard_history", _HsTplSourceClipboardHistory,
		"pi", _HsTplSourcePersonalInfo,
		"file", _HsTplSourceFile)
}

; The month and weekday names of the driver language (Sunday and January
; first): the full months are the template's own keys, the short months and the
; full weekdays the metrics calendar's, as on macOS.
; @param {Func} Translate (Key) -> text, t() by default.
; @returns {Map} months, weekdays, months_short.
HsTplLanguageNames(Translate := 0) {
	if !HasMethod(Translate)
		Translate := t
	Names := Map("months", [], "weekdays", [], "months_short", [])
	loop 12 {
		Names["months"].Push(Translate.Call("hotstring_template.month_" . (A_Index - 1)))
		Names["months_short"].Push(Translate.Call("ui_typing.calendar_month_" . (A_Index - 1)))
	}
	loop 7
		Names["weekdays"].Push(Translate.Call("ui_typing.day_" . (A_Index - 1)))
	return Names
}

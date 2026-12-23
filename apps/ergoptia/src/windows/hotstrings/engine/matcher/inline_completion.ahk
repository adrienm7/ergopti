; hotstrings/engine/matcher/inline_completion.ahk

; ==============================================================================
; MODULE: Browser Inline Completion before an Expansion's Erase
; DESCRIPTION:
; A browser's address bar completes « abc » to « abc|def.com » with the proposed
; suffix selected. The expansion's first Backspace then only clears that
; selection and the trigger keeps its first character (« abc★ » left « ab »,
; maintainer, macOS, 2026-12-09). In a known browser the expansion therefore
; reads the focused field's selection before it erases, and sends one more
; Backspace when a selection is there
; (_shared/tests/corpus/hotstrings/inline_completion_erase_vectors.json).
;
; FEATURES & RATIONALE:
; 1. Asked only when a replacement fires, never per key, and only in a known
;    browser: a Chromium page (Chrome_RenderWidgetHostHWND) has no inline
;    completion and is not asked either.
; 2. The read is the UIA probe worker's selection request (out of process, its
;    60 ms deadline). The key callback never waits for it: the expansion goes
;    out through the deferred output owner (dispatch.ahk), whose native capture
;    holds the keys typed meanwhile and types them after the expansion.
; 3. A worker that is busy or not started leaves the expansion immediate with
;    its exact count; a browser whose provider exceeded the deadline is not
;    asked again for _HSE_INLINE_BACKOFF_MS.
; ==============================================================================

#Requires AutoHotkey v2.0

; The known browsers are the template's table (_HsTplBrowserProcesses): every
; host that loads the matcher gets it here, not only the full driver.
#Include %A_LineFile%\..\..\template\sources.ahk





; ====================================
; ====================================
; ======= 1/ Constants & ports =======
; ====================================
; ====================================

; How long a browser whose provider exceeded the worker deadline is not asked.
global _HSE_INLINE_BACKOFF_MS := 30000
; Test seam: Map("ready", () => Boolean, "ask", (Host, OnAnswer) => Boolean,
; "control_class", () => String, "run", (Fn) => void). 0 uses the desktop.
global _HSE_INLINE_PORTS := 0

; Installs the test ports, or restores the desktop with 0.
; @param Ports {Map|Integer} The ports named above, or 0.
HSE_InlineCompletionConfigure(Ports := 0) {
	global _HSE_INLINE_PORTS
	if Ports != 0 {
		if !(Ports is Map)
			throw TypeError("HSE_InlineCompletionConfigure expects a Map of ports or 0.")
		for Name in ["ready", "ask", "control_class", "run"]
			if !Ports.Has(Name) || !HasMethod(Ports[Name], "Call")
				throw ValueError("The inline completion port '" . Name . "' must be callable.")
	}
	_HSE_INLINE_PORTS := Ports
	_HSE_InlineBackoff().Clear()
}

; Process name → tick of its last timeout: a cache created with its first
; lookup, so it needs no initialization.
; @returns {Map}
_HSE_InlineBackoff() {
	static Ticks := Map()
	return Ticks
}





; ===============================
; ===============================
; ======= 2/ The decision =======
; ===============================
; ===============================

; The Backspaces an erase of Erase characters needs in a field whose selection
; after the caret holds SelectedLength characters: one more clears the selection
; first; a field with nothing selected keeps the exact count.
; @param Erase {Integer} Characters of typed text to erase.
; @param SelectedLength {Integer} Characters selected after the caret.
; @returns {Integer} The Backspaces to send.
HSE_InlineCompletionBackspaces(Erase, SelectedLength) {
	if !(Erase is Integer) || Erase < 0 || !(SelectedLength is Integer) || SelectedLength < 0
		throw ValueError("HSE_InlineCompletionBackspaces expects two non-negative integers.")
	if Erase < 1 || SelectedLength < 1
		return Erase
	return Erase + 1
}

; Whether an expansion in this host reads the field's selection first.
; @param Exe {String} The foreground process name.
; @param ControlClass {String} The focused control's class, "" when unreadable.
; @param Erase {Integer} Characters the expansion erases.
; @returns {Boolean}
HSE_InlineCompletionHostAsks(Exe, ControlClass, Erase) {
	if !(Exe is String) || !(ControlClass is String) || !(Erase is Integer)
		throw TypeError("HSE_InlineCompletionHostAsks expects a name, a class and a count.")
	if Erase < 1 || !_HsTplBrowserProcesses().Has(StrLower(Exe))
		return false
	; Web content has its render widget; the address bar focuses the browser's
	; own top-level window. Firefox has one window class for both and is asked.
	return ControlClass != "Chrome_RenderWidgetHostHWND"
}





; ====================================
; ====================================
; ======= 3/ The desktop ports =======
; ====================================
; ====================================

_HSE_InlineDefaultPorts() {
	static Ports := Map(
		"ready", _HSE_InlineWorkerReady,
		"ask", _HSE_InlineAskWorker,
		"control_class", _HSE_InlineFocusedClass,
		"run", (Fn) => SetTimer(Fn, -1))
	return Ports
}

_HSE_InlinePorts() {
	global _HSE_INLINE_PORTS
	return _HSE_INLINE_PORTS is Map ? _HSE_INLINE_PORTS : _HSE_InlineDefaultPorts()
}

; An idle worker answers at once; one not started yet is started off this key
; callback, and this expansion keeps its exact count.
_HSE_InlineWorkerReady() {
	if UIASW_IsIdle()
		return true
	if !UIASW_IsReady()
		SetTimer(UIASW_WarmStart, -1)
	return false
}

_HSE_InlineFocusedClass() {
	ClassName := _WIReadClassNameLocal(WIGetFocusedControlToken())
	return ClassName is String ? ClassName : ""
}

; Posts the worker's selection request for the output host.
; @param Host {Map} The output-host receipt.
; @param OnAnswer {Func} (SelectedLength, Status) once the worker answered or timed out.
; @returns {Boolean} Whether the request was posted.
_HSE_InlineAskWorker(Host, OnAnswer) {
	Context := Map("Hwnd", Host["Hwnd"], "Control", WIGetFocusedControlToken(),
		"InputEpoch", KS_GetPhysicalInputGeneration(), "ProcName", Host["Exe"])
	OnTerminal(Status, Context, Result) {
		Text := (Status == "ok" && Result is Map) ? Result.Get("Text", "") : ""
		OnAnswer.Call(Text is String ? StrLen(Text) : 0, Status)
	}
	return UIASW_Request(Context, OnTerminal)
}





; =====================================
; =====================================
; ======= 4/ The deferred erase =======
; =====================================
; =====================================

; Whether this expansion reads the field's selection before it erases.
; @param Host {Map} The output-host receipt.
; @param Erase {Integer} The Backspaces the plan sends.
; @returns {Boolean}
HSE_InlineCompletionWanted(Host, Erase) {
	global _HSE_INLINE_BACKOFF_MS
	Process := StrLower(Host["Exe"])
	; The process name first: any other application pays no window read.
	if Erase < 1 || !_HsTplBrowserProcesses().Has(Process)
		return false
	Ports := _HSE_InlinePorts()
	if !HSE_InlineCompletionHostAsks(Host["Exe"], Ports["control_class"].Call(), Erase)
		return false
	Backoff := _HSE_InlineBackoff()
	if Backoff.Has(Process) {
		if !TickExpired64(Backoff[Process], _HSE_INLINE_BACKOFF_MS)
			return false
		Backoff.Delete(Process)
	}
	return Ports["ready"].Call() ? true : false
}

; The deferred owner's scheduler: asks the worker, sets the owner's Backspaces
; from its answer, then runs the owner on the next timer turn.
; @param Owner {Map} The deferred output owner, with "Backspaces".
; @param Host {Map} The output-host receipt.
; @param Runner {Func} The owner's transaction.
; @param DelayMs {Integer} Unused: the worker's answer is the delay.
; @returns {Boolean} Whether the request was posted.
HSE_InlineCompletionSchedule(Owner, Host, Runner, DelayMs) {
	Ports := _HSE_InlinePorts()
	Answered := false
	OnAnswer(SelectedLength, Status) {
		if Answered
			return
		Answered := true
		Erase := Owner["Backspaces"]
		Owner["Backspaces"] := HSE_InlineCompletionBackspaces(Erase, SelectedLength)
		if Owner["Backspaces"] != Erase
			try LoggerDebug("HSE", "An inline completion of {1} character(s) is selected: one more Backspace clears it.",
				SelectedLength)
		if (Status == "timeout") {
			_HSE_InlineBackoff()[StrLower(Host["Exe"])] := A_TickCount
			try LoggerInfo("HSE", "The inline completion of '{1}' was not read in time; it is not asked for {2} ms.",
				Host["Exe"], _HSE_INLINE_BACKOFF_MS)
		} else if (Status == "failed")
			try LoggerWarn("HSE", "The inline completion of '{1}' could not be read; the exact erase is typed.",
				Host["Exe"])
		Ports["run"].Call(Runner)
	}
	return Ports["ask"].Call(Host, OnAnswer) ? true : false
}

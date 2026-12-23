; hotstrings/ui/hotstring_editor_shortcut.ahk

; ==============================================================================
; MODULE: Shortcut of the Hotstring Editor (Windows)
; DESCRIPTION:
; The shortcut open_hotstrings_editor starts a new hotstring with the text
; selected when it was pressed, else with the word at the caret, else with the
; last word typed (typed_word.ahk). UI Automation says which, in the driver's probe worker; a selection is then read whole by the
; driver's one selection reader (GetSelectionAsync), which copies it and gives
; the clipboard back. All of it comes before the editor takes the focus.
;
; FEATURES & RATIONALE:
; 1. With no text from any of the three an empty form opens, or an editor already
;    open is toggled. Each wait is bounded
;    by hotstrings.editor_selection_timeout_ms, which stays under what a user feels.
; 2. A field that says it holds no selection is not copied from: VS Code copies
;    its whole line then. An empty field is not believed (VS Code shows one until
;    a screen reader runs); its editors mark such a copy, which is then refused.
; 3. Never copied from: a terminal, where Ctrl+C stops the running program; the
;    desktop and the Explorer's file lists, where it takes the files; a password
;    field, or one not yet classified.
; 4. From the editor itself the shortcut closes it and reads nothing.
; 5. The text never reaches the log.
; ==============================================================================

; Runs the shortcut that opens the editor.
; @param {Func} Toggle The window toggle, run when there is no text.
; @param {Map} Ports Test ports: "in_editor", "may_copy", "secure", "field",
;   "capture", "arm", "typed", "is_open", "open".
HotstringEditorShortcut_Run(Toggle, Ports := 0) {
	HotstringEditorShortcut(Toggle, (Ports is Map) ? Ports : HotstringEditorShortcut.DefaultPorts()).Start()
}

class HotstringEditorShortcut {
	__New(Toggle, Ports) {
		this.Toggle := Toggle
		this.Ports := Ports
		this.Done := false
		this.PollMs := TimingsGet("hotstrings", "template_prefetch_poll_ms")
		this.WaitMs := TimingsGet("hotstrings", "editor_selection_timeout_ms")
		this.SecureWaitMs := this.WaitMs
	}

	static DefaultPorts() {
		return Map(
			"in_editor", _HSES_InEditor,
			"may_copy", _HSES_MayCopy,
			"secure", () => SFD_IsSecureField(),
			"field", _HSES_AskField,
			"capture", GetSelectionAsync,
			"arm", _HsTplArmOnce,
			"typed", TypedWord_Find,
			"is_open", _HSES_IsOpen,
			"open", HsEdWeb_OpenWithIntent
		)
	}

	Start() {
		if this.Ports["in_editor"].Call()
			return this.Toggle.Call()
		; Asked before the wait for the field: what is typed meanwhile is not it.
		this.Typed := this.Ports["typed"].Call()
		if !this.Ports["may_copy"].Call()
			return this.Finish("", "not read")
		this.WaitForVerdict()
	}

	; A field's first verdict can come a moment after the press.
	WaitForVerdict() {
		if !this.Ports["secure"].Call()
			return this.AskField()
		if (this.SecureWaitMs <= 0)
			return this.Finish("", "withheld")
		this.SecureWaitMs -= this.PollMs
		this.Ports["arm"].Call(ObjBindMethod(this, "WaitForVerdict"), this.PollMs)
	}

	AskField() {
		if !this.Ports["field"].Call((Field) => this.OnField(Field), this.WaitMs)
			this.Read()
	}

	; Field is 0 when the application does not say.
	OnField(Field) {
		if (Field is Map) && !Field["selected"] && Field["before"] . Field["after"] != ""
			return this.Finish(CaretWord_Find(Field), "caret", "word")
		this.Read()
	}

	; A capture the user interrupts (a key, another window) calls nothing back:
	; the guard opens the editor then.
	Read() {
		Options := Map("timeout_ms", this.WaitMs, "is_selection", _HSES_IsSelectionCopy,
			"on_empty", () => this.Finish("", "nothing copied"))
		if !this.Ports["capture"].Call((Text) => this.Finish(Text, "copied"), Options)
			return this.Finish("", "unavailable")
		this.Ports["arm"].Call(ObjBindMethod(this, "Finish", "", "no answer"), 2 * this.WaitMs)
	}

	Finish(Text, How, Source := "selection") {
		if this.Done
			return
		this.Done := true
		; UTF-16 units: a text of rarer characters counts twice, still a long one.
		TooLong := StrLen(Text) > TimingsGet("hotstrings", "editor_selection_max_chars")
		HasText := !TooLong && Trim(Text, " `t`r`n") != ""
		if (!TooLong && !HasText && this.Typed != "")
			Text := this.Typed, Source := "typed", HasText := true
		try LoggerDebug("HsEditor", "Selection for a new hotstring: {1} ({2}).",
			TooLong ? "too_long" : HasText ? Source : "none", How)
		if !TooLong && !HasText {
			if this.Ports["is_open"].Call()
				return this.Toggle.Call()
			Text := "", Source := "none"
		}
		this.Ports["open"].Call("{" . _HSP_Pair("kind", "create") . "," . _HSP_Pair("trigger", "") . ","
			. _HSP_Pair("output", TooLong ? "" : Text) . "," . _HSP_Pair("source", Source)
			. (TooLong ? ',"too_long":true' : "") . "}")
	}
}

; Whether the editor is the window in front.
_HSES_InEditor() {
	global _HsEdWeb_Gui
	return IsSet(_HsEdWeb_Gui) && _HsEdWeb_Gui is Gui && WIGetForegroundHwnd() == _HsEdWeb_Gui.Hwnd
}

_HSES_IsOpen() {
	global _HsEdWeb_Gui
	return IsSet(_HsEdWeb_Gui) && _HsEdWeb_Gui is Gui
}

; Whether Ctrl+C takes a text in the window in front.
_HSES_MayCopy() {
	Host := OutputHostResolve(_HSE_OutputHostNeedsTitle)
	if !Host["Valid"] || _HSE_IsTerminalInputHost(Host["Exe"], Host["Title"])
		return false
	return StrLower(Host["Exe"]) != "explorer.exe" || _HSES_InTextBox()
}

; Whether the focus is in a text box, such as the Explorer's address bar.
_HSES_InTextBox() {
	try return RegExMatch(ControlGetClassNN(ControlGetFocus("A")), "i)^(Rich)?Edit") > 0
	catch
		return false
}

; Asks the focused field, through the probe worker, whether it holds a selection
; and what is at its caret.
; @param {Func} Answer Receives UIASW_ParseCaretText's result, or 0; called once.
; @param {Integer} DeadlineMs
; @returns {Boolean} False when the worker cannot be asked now: Answer is not called.
_HSES_AskField(Answer, DeadlineMs) {
	Hwnd := WIGetForegroundHwnd()
	Context := Map("Hwnd", Hwnd, "Control", WIGetFocusedControlToken(),
		"InputEpoch", KS_GetPhysicalInputGeneration(), "ProcName", "")
	return UIASW_RequestCaretText(Context, _HSES_FieldAnswered.Bind(Answer),
		TimingsGet("hotstrings", "editor_caret_context_chars"), DeadlineMs)
}

_HSES_FieldAnswered(Answer, Status, Context, Result) {
	Live := Map("Hwnd", WIGetForegroundHwnd(), "Control", WIGetFocusedControlToken(),
		"InputEpoch", KS_GetPhysicalInputGeneration())
	Answer.Call(Status == "ok" && UIASW_ContextMatches(Context, Result, Live)
		? UIASW_ParseCaretText(Result["Text"]) : 0)
}

; Whether the copy now on the clipboard is one of a selection. VS Code and the
; editors built on it copy the whole line without one, and say so in the data
; Chromium keeps for a page. An unreadable clipboard is not refused here.
_HSES_IsSelectionCopy() {
	return !CB_FormatContains("Chromium Web Custom MIME Data Format", '"isFromEmptySelection":true')
}

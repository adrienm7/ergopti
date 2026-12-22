; hotstrings/ui/hotstring_editor_shortcut.ahk

; ==============================================================================
; MODULE: Shortcut of the Hotstring Editor (Windows)
; DESCRIPTION:
; The shortcut open_hotstrings_editor starts a new hotstring with the text
; selected when it was pressed. The text is read before the editor takes the
; focus, by the driver's one selection reader (GetSelectionAsync), which copies
; it and gives the clipboard back.
;
; FEATURES & RATIONALE:
; 1. With nothing selected, or whenever the text cannot be read, the shortcut is
;    the toggle it always was. Only a copy can tell, so that opening waits for
;    hotstrings.editor_selection_timeout_ms, which stays under what a user feels.
; 2. Never copied from: a terminal, where Ctrl+C stops the running program; the
;    desktop and the Explorer's file lists, where it takes the files; a password
;    field, or one not yet classified.
; 3. From the editor itself the shortcut closes it and reads nothing.
; 4. The text never reaches the log.
; ==============================================================================

; Runs the shortcut that opens the editor.
; @param {Func} Toggle The window toggle, run when no text is selected.
; @param {Map} Ports Test ports: "in_editor", "may_copy", "secure", "capture",
;   "arm", "open".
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
			"capture", GetSelectionAsync,
			"arm", _HsTplArmOnce,
			"open", HsEdWeb_OpenWithIntent
		)
	}

	Start() {
		if this.Ports["in_editor"].Call() || !this.Ports["may_copy"].Call()
			return this.Finish("", "not read")
		this.WaitForVerdict()
	}

	; A field's first verdict can come a moment after the press.
	WaitForVerdict() {
		if !this.Ports["secure"].Call()
			return this.Read()
		if (this.SecureWaitMs <= 0)
			return this.Finish("", "withheld")
		this.SecureWaitMs -= this.PollMs
		this.Ports["arm"].Call(ObjBindMethod(this, "WaitForVerdict"), this.PollMs)
	}

	; A capture the user interrupts (a key, another window) calls nothing back:
	; the guard opens the editor then.
	Read() {
		Options := Map("timeout_ms", this.WaitMs, "on_empty", () => this.Finish("", "nothing copied"))
		if !this.Ports["capture"].Call((Text) => this.Finish(Text, "copied"), Options)
			return this.Finish("", "unavailable")
		this.Ports["arm"].Call(ObjBindMethod(this, "Finish", "", "no answer"), 2 * this.WaitMs)
	}

	Finish(Text, How) {
		if this.Done
			return
		this.Done := true
		; UTF-16 units: a text of rarer characters counts twice, still a long one.
		TooLong := StrLen(Text) > TimingsGet("hotstrings", "editor_selection_max_chars")
		HasText := !TooLong && Trim(Text, " `t`r`n") != ""
		try LoggerDebug("HsEditor", "Selection for a new hotstring: {1} ({2}).",
			TooLong ? "too_long" : HasText ? "text" : "none", How)
		if !TooLong && !HasText
			return this.Toggle.Call()
		this.Ports["open"].Call("{" . _HSP_Pair("kind", "create") . "," . _HSP_Pair("trigger", "") . ","
			. _HSP_Pair("output", TooLong ? "" : Text) . "," . _HSP_Pair("source", "selection")
			. (TooLong ? ',"too_long":true' : "") . "}")
	}
}

; Whether the editor is the window in front.
_HSES_InEditor() {
	global _HsEdWeb_Gui
	return IsSet(_HsEdWeb_Gui) && _HsEdWeb_Gui is Gui && WIGetForegroundHwnd() == _HsEdWeb_Gui.Hwnd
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

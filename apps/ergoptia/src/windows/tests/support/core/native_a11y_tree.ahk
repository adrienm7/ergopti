; tests/support/core/native_a11y_tree.ahk

; ==============================================================================
; MODULE: Native Accessibility Tree Check
; DESCRIPTION:
; What NVDA, Narrator and JAWS would say for a native driver window, asserted.
; JAWS cannot run on a CI runner; it reads a Win32 dialog through the same MSAA
; view NVDA does, so the MSAA name, role and state stand in for it, and the UI
; Automation view stands for Narrator. A child process reads both
; (tests/support/core/native_a11y_reader.ahk explains why it cannot be this one)
; while this thread keeps pumping, and every control a keyboard user can reach
; is checked:
;
; 1. A non-empty accessible name in both views (WCAG 4.1.2).
; 2. The name holds the control's visible label (2.5.3, label in name): a
;    button's, check box's or radio button's own text; for an edit, combo box,
;    list or other control labelled by the text before it, the name is that
;    caption.
; 3. A control type and role that match the control's class and style.
; 4. States that match the control: enabled or not, checked or not, and the
;    keyboard focus on the control Tab reached (the walk calls back). Windows
;    tells a reader about the focus of the foreground window only, and the
;    walk never takes the foreground from the desktop, so an inactive
;    window's stop must be announced focusable; once the window is in front
;    (the --interactive case) it must be announced focused.
; 5. The window's name is its title.
; ==============================================================================

#Requires AutoHotkey v2.0

; How long the reader may take to start (UI Automation loads) and to answer.
global NATIVE_A11Y_START_TIMEOUT_MS := TEST_NATIVE_SETTLE_TIMEOUT_MS
global NATIVE_A11Y_READ_TIMEOUT_MS := TEST_NATIVE_SETTLE_TIMEOUT_MS
; UI Automation control types and MSAA roles each control may show.
global NATIVE_A11Y_UIA_WINDOW := 50032
global NATIVE_A11Y_MSAA_UNAVAILABLE := 0x1
global NATIVE_A11Y_MSAA_FOCUSED := 0x4
global NATIVE_A11Y_MSAA_FOCUSABLE := 0x100000
global NATIVE_A11Y_MSAA_CHECKED := 0x10
global NATIVE_A11Y_MSAA_MIXED := 0x20
; Button styles (low nibble) by what a reader must call them.
global NATIVE_A11Y_CHECK_KINDS := Map(0x2, true, 0x3, true, 0x5, true, 0x6, true)
global NATIVE_A11Y_RADIO_KINDS := Map(0x4, true, 0x9, true)
global NATIVE_A11Y_PUSH_KINDS := Map(0x0, true, 0x1, true, 0xB, true, 0xC, true, 0xD, true, 0xE, true, 0xF, true)
; Expected UIA control types and MSAA roles by class; a Button is resolved by kind.
global NATIVE_A11Y_KINDS := Map(
	"push", { Uia: [50000, 50031], Msaa: [43, 56], Says: "button" },
	"check", { Uia: [50002], Msaa: [44], Says: "check box" },
	"radio", { Uia: [50013], Msaa: [45], Says: "radio button" },
	"Edit", { Uia: [50004, 50030], Msaa: [42], Says: "edit" },
	"RICHEDIT50W", { Uia: [50004, 50030], Msaa: [42], Says: "edit" },
	"msctls_hotkey32", { Uia: [50004], Msaa: [42], Says: "edit" },
	"ComboBox", { Uia: [50003], Msaa: [46], Says: "combo box" },
	"ListBox", { Uia: [50008], Msaa: [33], Says: "list" },
	"SysListView32", { Uia: [50008, 50028], Msaa: [33, 24], Says: "list" },
	"SysTreeView32", { Uia: [50023], Msaa: [35], Says: "tree" },
	"msctls_trackbar32", { Uia: [50015], Msaa: [51], Says: "slider" },
	"SysLink", { Uia: [50005, 50033], Msaa: [30, 10], Says: "link" },
	"SysTabControl32", { Uia: [50018], Msaa: [60], Says: "tab list" })





; =============================
; =============================
; ======= 1/ The reader =======
; =============================
; =============================

; The child process that reads the accessibility tree, and its private folder.
class NativeA11yReader {
	__New() {
		global NATIVE_A11Y_START_TIMEOUT_MS
		this.Dir := A_Temp . "\ergopti-a11y-reader-" . ProcessExist() . "-" . A_TickCount
		DirCreate(this.Dir)
		this.Sequence := 0
		Pid := 0
		Run(Format('"{1}" /ErrorStdOut "{2}" "{3}" {4}', A_AhkPath, A_ScriptDir . "\support\core\native_a11y_reader.ahk",
			this.Dir, ProcessExist()), , "Hide", &Pid)
		this.Pid := Pid
		this._Await(this.Dir . "\ready", NATIVE_A11Y_START_TIMEOUT_MS)
	}

	; The records of the given window handles.
	; @param Hwnds {Array}
	; @returns {Map} Handle to a Map of the reader's fields.
	Read(Hwnds) {
		global NATIVE_A11Y_READ_TIMEOUT_MS
		static Names := ["hwnd", "status", "uia_name", "uia_type", "enabled", "focused", "focusable", "toggle", "selected",
			"msaa_name", "msaa_role", "msaa_state"]
		this.Sequence += 1
		Request := ""
		for Hwnd in Hwnds
			Request .= Hwnd . "`n"
		Name := this.Dir . "\req-" . this.Sequence . ".txt"
		FileAppend(Request, Name . ".tmp", "UTF-8-RAW")
		FileMove(Name . ".tmp", Name)
		Text := this._Await(this.Dir . "\res-" . this.Sequence . ".txt", NATIVE_A11Y_READ_TIMEOUT_MS)
		Records := Map()
		loop parse, Text, "`n", "`r" {
			if (A_LoopField == "")
				continue
			Fields := StrSplit(A_LoopField, "`t")
			if (Fields.Length != Names.Length)
				throw Error("The accessibility reader wrote a malformed line: " . A_LoopField)
			Record := Map()
			for Index, Field in Names
				Record[Field] := (Field ~= "name|status") ? Fields[Index] : Integer(Fields[Index])
			Records[Record["hwnd"]] := Record
		}
		for Hwnd in Hwnds
			if !Records.Has(Hwnd)
				throw Error("The accessibility reader skipped window " . Hwnd . ".")
		return Records
	}

	; Waits, pumping this thread's messages (the reader's questions to our
	; windows arrive as messages), until the reader publishes File. A scanner
	; may hold a file just renamed into place: a refused read is retried.
	_Await(File, TimeoutMs) {
		Started := A_TickCount
		loop {
			if FileExist(this.Dir . "\error")
				throw Error("The accessibility reader failed: " . FileRead(this.Dir . "\error", "UTF-8"))
			if FileExist(File) {
				try return FileRead(File, "UTF-8")
				catch OSError
					Sleep(5)
			} else if !ProcessExist(this.Pid)
				throw Error("The accessibility reader ended without an answer.")
			if (A_TickCount - Started > TimeoutMs)
				throw Error("The accessibility reader did not answer within " . TimeoutMs . " ms.")
			Sleep(5)
		}
	}

	; Stops the reader (the process this object started) and removes its folder.
	Close() {
		FileAppend("", this.Dir . "\stop")
		if ProcessWaitClose(this.Pid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000) != 0
			ProcessClose(this.Pid)
		DirDelete(this.Dir, true)
	}
}

; Runs Body with a reader, which is closed afterwards.
NativeA11yReader_With(Body) {
	Reader := NativeA11yReader()
	try return Body(Reader)
	finally Reader.Close()
}





; =========================================
; =========================================
; ======= 2/ What the tree must say =======
; =========================================
; =========================================

; A visible text with its mnemonic markers removed and its spaces collapsed.
NativeA11y_Normalize(Text) {
	Text := StrReplace(Text, "&&", Chr(1))
	Text := StrReplace(Text, "&", "")
	Text := StrReplace(Text, Chr(1), "&")
	return Trim(RegExReplace(Text, "\s+", " "))
}

; What kind of control a reader should announce, "" when unchecked.
_NativeA11y_Kind(Class, Style) {
	global NATIVE_A11Y_CHECK_KINDS, NATIVE_A11Y_RADIO_KINDS, NATIVE_A11Y_PUSH_KINDS, NATIVE_A11Y_KINDS
	if (Class == "Button") {
		Kind := Style & 0xF
		return NATIVE_A11Y_CHECK_KINDS.Has(Kind) ? "check" : NATIVE_A11Y_RADIO_KINDS.Has(Kind) ? "radio"
			: NATIVE_A11Y_PUSH_KINDS.Has(Kind) ? "push" : ""
	}
	return NATIVE_A11Y_KINDS.Has(Class) ? Class : ""
}

; The label a sighted user reads for a control: its own text for buttons,
; check boxes, radio buttons and links, else the visible static text just
; before it in tab order (its caption), "" when there is none.
NativeA11y_VisibleLabel(Hwnd, Kind) {
	if (Kind == "push" || Kind == "check" || Kind == "radio")
		return NativeA11y_Normalize(ControlGetText(Hwnd))
	if (Kind == "SysLink")
		return NativeA11y_Normalize(RegExReplace(ControlGetText(Hwnd), "<[^>]*>"))
	Previous := DllCall("GetWindow", "Ptr", Hwnd, "UInt", 3, "Ptr")   ; GW_HWNDPREV
	if Previous && WinGetClass("ahk_id " . Previous) == "Static" && DllCall("IsWindowVisible", "Ptr", Previous)
		return NativeA11y_Normalize(ControlGetText(Previous))
	return ""
}

_NativeA11y_Has(List, Value) {
	for Each in List
		if (Each == Value)
			return true
	return false
}

; The controls of a window a reader must describe: every visible control of
; a focusable class, enabled or not, a group box aside.
NativeA11y_Controls(GuiObj) {
	global NATIVE_WALK_FOCUSABLE_CLASSES, NATIVE_WALK_BS_GROUPBOX
	Controls := []
	Child := DllCall("GetWindow", "Ptr", GuiObj.Hwnd, "UInt", 5, "Ptr")   ; GW_CHILD
	while Child {
		Class := WinGetClass("ahk_id " . Child)
		if NATIVE_WALK_FOCUSABLE_CLASSES.Has(Class) && DllCall("IsWindowVisible", "Ptr", Child)
				&& !(Class == "Button" && (WinGetStyle("ahk_id " . Child) & 0xF) == NATIVE_WALK_BS_GROUPBOX)
			Controls.Push(Child)
		Child := DllCall("GetWindow", "Ptr", Child, "UInt", 2, "Ptr")   ; GW_HWNDNEXT
	}
	return Controls
}

; Reads a shown window and every control it holds, and names each way the
; tree fails a reader.
; @param GuiObj {Gui}
; @param Reader {NativeA11yReader}
; @returns {Map} "title", "controls" (count read), "named", "focus_checks",
;   "focused_checks" (those made in the foreground window), "problems" (an
;   empty Array when the tree is clean), "records".
NativeA11yTree_Audit(GuiObj, Reader) {
	global NATIVE_A11Y_UIA_WINDOW
	Title := WinGetTitle("ahk_id " . GuiObj.Hwnd)
	Controls := NativeA11y_Controls(GuiObj)
	Records := Reader.Read([GuiObj.Hwnd, Controls*])
	Tree := Map("title", Title, "controls", Controls.Length, "named", 0, "focus_checks", 0, "focused_checks", 0,
		"problems", [],
		"records", Records)
	Problems := Tree["problems"]
	Window := Records[GuiObj.Hwnd]
	if (Window["status"] != "ok")
		Problems.Push(Title . ": the window cannot be read (" . Window["status"] . ")")
	if (Title == "")
		Problems.Push("a window has no title, so no name")
	if (Window["uia_name"] != Title || Window["msaa_name"] != Title)
		Problems.Push(Title . ": the window is named « " . Window["uia_name"] . " » (UIA), « " . Window["msaa_name"]
			. " » (MSAA), not its title")
	if (Window["uia_type"] != NATIVE_A11Y_UIA_WINDOW)
		Problems.Push(Title . ": the window is a UIA type " . Window["uia_type"] . ", not a window")
	for Hwnd in Controls {
		_NativeA11y_CheckControl(Title, Hwnd, Records[Hwnd], Problems)
		if (Records[Hwnd]["uia_name"] != "" && Records[Hwnd]["msaa_name"] != "")
			Tree["named"] += 1
	}
	return Tree
}

_NativeA11y_CheckControl(Title, Hwnd, Record, Problems) {
	global NATIVE_A11Y_KINDS, NATIVE_A11Y_MSAA_UNAVAILABLE, NATIVE_A11Y_MSAA_CHECKED, NATIVE_A11Y_MSAA_MIXED
	Class := WinGetClass("ahk_id " . Hwnd)
	Kind := _NativeA11y_Kind(Class, WinGetStyle("ahk_id " . Hwnd))
	Label := NativeA11y_VisibleLabel(Hwnd, Kind)
	Who := Title . ": " . Class . (Label != "" ? " « " . Label . " »" : " without a visible label")
	if (Record["status"] != "ok") {
		Problems.Push(Who . " cannot be read (" . Record["status"] . ")")
		return
	}
	for View in ["uia", "msaa"] {
		Name := NativeA11y_Normalize(Record[View . "_name"])
		Says := StrUpper(View)
		if (Name == "") {
			Problems.Push(Who . " has no accessible name (" . Says . ")")
			continue
		}
		if (Label == "")
			continue
		if (Kind == "push" || Kind == "check" || Kind == "radio" || Kind == "SysLink") {
			if !InStr(Name, Label)
				Problems.Push(Who . " is named « " . Name . " » (" . Says . "), which does not hold its visible label")
		} else if (Name != Label)
			Problems.Push(Who . " is named « " . Name . " » (" . Says . "), not its caption « " . Label . " »")
	}
	if (Kind != "") {
		Expected := NATIVE_A11Y_KINDS[Kind]
		if !_NativeA11y_Has(Expected.Uia, Record["uia_type"])
			Problems.Push(Who . " is a UIA type " . Record["uia_type"] . ", not a " . Expected.Says)
		if !_NativeA11y_Has(Expected.Msaa, Record["msaa_role"])
			Problems.Push(Who . " has the MSAA role " . Record["msaa_role"] . ", not a " . Expected.Says)
	}
	Enabled := DllCall("IsWindowEnabled", "Ptr", Hwnd) ? 1 : 0
	if (Record["enabled"] != Enabled)
		Problems.Push(Who . " is " . (Enabled ? "enabled" : "disabled") . " but UIA says otherwise")
	if (((Record["msaa_state"] & NATIVE_A11Y_MSAA_UNAVAILABLE) ? 0 : 1) != Enabled)
		Problems.Push(Who . " is " . (Enabled ? "enabled" : "disabled") . " but MSAA says otherwise")
	if (Kind == "check" || Kind == "radio") {
		Check := SendMessage(0xF0, 0, 0, Hwnd)   ; BM_GETCHECK: 0, 1, or 2 (indeterminate)
		Said := Kind == "check" ? Record["toggle"] : Record["selected"]
		if (Said != Check)
			Problems.Push(Who . " is " . (Check ? "checked" : "unchecked") . " but UIA says " . Said)
		MsaaCheck := (Record["msaa_state"] & NATIVE_A11Y_MSAA_MIXED) ? 2
			: (Record["msaa_state"] & NATIVE_A11Y_MSAA_CHECKED) ? 1 : 0
		if (MsaaCheck != Check)
			Problems.Push(Who . " is " . (Check ? "checked" : "unchecked") . " but MSAA says " . MsaaCheck)
	}
}

; The control Tab just reached must tell a reader it holds the focus: in the
; foreground window, focused; in a window behind, focusable.
; @param Tree {Map} From NativeA11yTree_Audit; its problems and counts grow.
; @param Focused {Integer} The handle GetFocus names.
NativeA11yTree_CheckFocus(Tree, Reader, Focused) {
	global NATIVE_A11Y_MSAA_FOCUSED, NATIVE_A11Y_MSAA_FOCUSABLE
	Record := Reader.Read([Focused])[Focused]
	Front := DllCall("GetAncestor", "Ptr", Focused, "UInt", 2, "Ptr") == DllCall("GetForegroundWindow", "Ptr")
	Tree["focus_checks"] += 1
	Tree["focused_checks"] += Front ? 1 : 0
	Said := Front ? Record["focused"] && (Record["msaa_state"] & NATIVE_A11Y_MSAA_FOCUSED)
		: Record["focusable"] && (Record["msaa_state"] & NATIVE_A11Y_MSAA_FOCUSABLE)
	if !Said
		Tree["problems"].Push(Tree["title"] . ": Tab focuses " . WinGetClass("ahk_id " . Focused) . " « "
			. Record["uia_name"] . " » but a reader is not told it is " . (Front ? "focused" : "focusable")
			. " (UIA " . Record[Front ? "focused" : "focusable"] . ", MSAA state "
			. Format("0x{:X}", Record["msaa_state"]) . ")")
}

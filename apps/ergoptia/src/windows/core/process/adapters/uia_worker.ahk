; core/process/adapters/uia_worker.ahk

; ==============================================================================
; MODULE: UIA Probe Worker Adapter
; DESCRIPTION:
; Owns every Win32/process/UIA operation used by the disposable selection,
; password and focused-element-bounds probes. Resident modules keep only
; request ownership and cache policy; this adapter owns cross-process transport,
; unsafe provider calls and the minimal source-mode worker entry.
; ==============================================================================

#Requires AutoHotkey v2.0+
; The worker process loads no registry: the values it needs are generated here,
; so its start parses one small file and reads none.
#Include %A_LineFile%\..\..\..\..\_generated\registry_limits.ahk
; DllCall unloads a library it had to load as soon as it returns, and the
; accessible object Oleacc hands out runs Oleacc's own code: kept loaded, or the
; next call on that object reads freed memory and ends the process.
#DllLoad "Oleacc.dll"





; ==================================
; ==================================
; ======= 1/ Protocol state ========
; ==================================
; ==================================

global UIASW_READY_RETRY_MS := 50
global UIASW_SEND_TIMEOUT_MS := 25
global UIASW_MAX_TEXT_CHARS := 8192
; Transport discriminators outside the valid selection-length domain.
; PostMessage gives the worker only one integer payload field, so these values
; request typed probes while 1..UIASW_MAX_TEXT_CHARS remain selection requests.
global UIASW_PASSWORD_REQUEST_CODE := UIASW_MAX_TEXT_CHARS + 1
global UIASW_BOUNDS_REQUEST_CODE := UIASW_MAX_TEXT_CHARS + 2
; The address of the foreground browser window, read from its address bar (a
; hotstring template's {url}): Chromium's omnibox (Chrome, Edge, Brave) and
; Firefox's urlbar input. A value without a scheme is never completed into one.
global UIASW_URL_REQUEST_CODE := UIASW_MAX_TEXT_CHARS + 3
; The caret text request: whether the focused field holds a selection, else the
; text on both sides of its caret. The code is this base + the characters wanted
; on each side; it sits past every other typed code.
global UIASW_CARET_TEXT_REQUEST_BASE := UIASW_MAX_TEXT_CHARS + 256
; The bounds probe locates the caret itself, not the focused element: the
; element of an Electron or Chromium editor is the whole editor, so its
; rectangle put the tooltip under the middle of the field. The caret sources,
; cheapest first: MSAA's OBJID_CARET is one cross-process call answered by the
; application's own caret object (Win32, Office, Firefox, and Chromium once its
; accessibility is on); TextPattern2's caret range costs a pattern, a range and
; a rectangle read; TextPattern's selection is the older form of the same. The
; element rectangle comes last and is reported as such.
global UIASW_CARET_LAYERS := ["msaa_caret", "uia_caret", "uia_selection"]
; A bounds request may name the source that last answered for the process:
; code UIASW_CARET_HINT_BASE + its index in UIASW_CARET_LAYERS. The base sits
; past the other typed codes, outside the selection-length domain.
global UIASW_CARET_HINT_BASE := UIASW_MAX_TEXT_CHARS + 16
; The caret sources stop being asked once this much of the request has passed,
; leaving the element read inside the parent's UIASW_DEADLINE_MS (60 ms): a
; request that reaches that deadline kills the worker and silences UIA for the
; process, a worse outcome than one coarse placement.
global UIASW_CARET_LAYER_BUDGET_MS := RegistryEarlyGet("tooltip", "caret_layer_budget_ms")
; The caret feed: once subscribed, the worker sends the caret rectangle by
; itself each time the system announces a caret move, so the driver neither
; polls nor waits for idle time. Requests keep their own message; the feed has
; its own, versioned in its registered name and in each payload.
global UIASW_FOLLOW_PROTOCOL_VERSION := 1
; The WM_COPYDATA tag of a pushed caret. 0 is the ready handshake and request
; generations count up from 1, so the largest positive value is never one.
global UIASW_CARET_PUSH_TAG := 0x7FFFFFFF
; A push the driver did not take in time is replaced by the newest one, later.
global UIASW_FOLLOW_RETRY_MS := RegistryEarlyGet("tooltip", "caret_follow_retry_ms")

; The worker's caret feed. Nothing here runs in the driver.
class UIASWFollowState {
	static parent_hwnd := 0
	; The driver's subscription, 0 when there is none.
	static generation := 0
	static interval_ms := 0
	static callback := 0
	static foreground_hook := 0
	; The hooks of the process that owns the focus, and its id.
	static process_hooks := []
	static process_id := 0
	static rescope := true
	static armed := false
	static last_flush_tick := 0
	; The last payload the driver answered, so an unmoved caret is not sent again.
	static sent := ""
}

class UIASWWorkerState {
	; A request is being answered: the feed waits rather than lengthen it.
	static busy := false
	; A ready send can arrive while the parent is temporarily uninterruptible.
	; Retry until its WM_COPYDATA handler returns the explicit acknowledgement;
	; the parent startup watchdog remains the final bound.
	static ready_acknowledged := false
}

UIASW_RequestMessage() {
	static MessageId := DllCall("User32\RegisterWindowMessageW",
		"Str", "Ergopti.UIA.Selection.Request.v1", "UInt")
	return MessageId
}

; wParam is the subscription's generation, lParam its shortest interval between
; two pushes in milliseconds, 0 to unsubscribe.
UIASW_FollowMessage() {
	static MessageId := DllCall("User32\RegisterWindowMessageW",
		"Str", "Ergopti.UIA.Caret.Follow.v1", "UInt")
	return MessageId
}

UIASW_IsWorkerInvocation() {
	for _, Arg in A_Args {
		if (Arg = "--uia-selection-worker")
			return true
	}
	return false
}





; ======================================
; ======================================
; ======= 2/ Resident Win32 port =======
; ======================================
; ======================================

UIAW_CloseProcessHandle(ProcessHandle) {
	if !ProcessHandle
		return true
	return DllCall("Kernel32\CloseHandle", "Ptr", ProcessHandle, "Int") != 0
}

UIAW_WorkerParentPid(ProcessHandle) {
	; PROCESS_BASIC_INFORMATION is six pointer-sized fields; the final field is
	; InheritedFromUniqueProcessId. Querying the already-open child handle avoids
	; WMI/COM and binds the ready HWND to this driver's native child.
	Info := Buffer(6 * A_PtrSize, 0)
	ReturnLength := 0
	Status := DllCall("Ntdll\NtQueryInformationProcess",
		"Ptr", ProcessHandle, "UInt", 0,
		"Ptr", Info.Ptr, "UInt", Info.Size,
		"UInt*", &ReturnLength, "Int")
	return Status = 0 ? NumGet(Info, 5 * A_PtrSize, "UPtr") : 0
}

UIAW_OpenVerifiedWorkerProcess(WorkerHwnd, ExpectedRootPid,
		RejectedReleaseFn) {
	if !HasMethod(RejectedReleaseFn, "Call")
		throw TypeError("RejectedReleaseFn must own rejected process handles.")
	if !WorkerHwnd || !ExpectedRootPid
		return 0
	WorkerPid := 0
	DllCall("User32\GetWindowThreadProcessId", "Ptr", WorkerHwnd,
		"UInt*", &WorkerPid, "UInt")
	if !WorkerPid || WorkerPid != ExpectedRootPid
		return 0
	; PROCESS_TERMINATE | PROCESS_QUERY_LIMITED_INFORMATION = 0x1001.
	ProcessHandle := DllCall("Kernel32\OpenProcess", "UInt", 0x1001,
		"Int", false, "UInt", WorkerPid, "Ptr")
	if !ProcessHandle
		return 0
	if UIAW_WorkerParentPid(ProcessHandle) != DllCall("Kernel32\GetCurrentProcessId", "UInt") {
		RejectedReleaseFn.Call(ProcessHandle)
		return 0
	}
	return ProcessHandle
}

UIAW_TerminateProcessHandle(ProcessHandle) {
	return DllCall("Kernel32\TerminateProcess",
		"Ptr", ProcessHandle, "UInt", 1, "Int") != 0
}

/**
 * The transport code of a bounds request.
 * @param {String} Hint - The caret source that last answered for the process, or "".
 * @returns {Integer}
 */
UIASW_BoundsRequestCode(Hint) {
	global UIASW_BOUNDS_REQUEST_CODE, UIASW_CARET_LAYERS, UIASW_CARET_HINT_BASE
	for Index, Layer in UIASW_CARET_LAYERS {
		if (Hint != "" && Layer == Hint)
			return UIASW_CARET_HINT_BASE + Index
	}
	return UIASW_BOUNDS_REQUEST_CODE
}

/**
 * The caret source a bounds request code names.
 * @param {Integer} Code - A request code.
 * @returns {String|Integer} The source, "" for a bounds request without one,
 *   -1 when the code is not a bounds request.
 */
UIASW_CaretHintFromCode(Code) {
	global UIASW_BOUNDS_REQUEST_CODE, UIASW_CARET_LAYERS, UIASW_CARET_HINT_BASE
	if (Code = UIASW_BOUNDS_REQUEST_CODE)
		return ""
	Index := Code - UIASW_CARET_HINT_BASE
	if (Index >= 1 && Index <= UIASW_CARET_LAYERS.Length)
		return UIASW_CARET_LAYERS[Index]
	return -1
}

UIAW_PostRequest(WorkerHwnd, RequestGeneration, MaxTextChars) {
	if !WorkerHwnd
		return false
	return DllCall("User32\PostMessageW", "Ptr", WorkerHwnd,
		"UInt", UIASW_RequestMessage(), "UPtr", RequestGeneration,
		"Ptr", MaxTextChars, "Int") != 0
}

; Asks the worker to push caret moves, or to stop with an interval of 0. Posted:
; the driver never waits for the worker.
UIAW_PostFollow(WorkerHwnd, FollowGeneration, IntervalMs) {
	if !WorkerHwnd
		return false
	return DllCall("User32\PostMessageW", "Ptr", WorkerHwnd,
		"UInt", UIASW_FollowMessage(), "UPtr", FollowGeneration,
		"Ptr", IntervalMs, "Int") != 0
}





; =====================================
; =====================================
; ======= 3/ Worker process ===========
; =====================================
; =====================================

UIASW_WorkerSendReady(ParentHwnd, WorkerGeneration) {
	global UIASW_SEND_TIMEOUT_MS
	Data := Buffer((StrLen(WorkerGeneration) + 1) * 2, 0)
	StrPut(WorkerGeneration, Data, "UTF-16")
	StructSize := (A_PtrSize = 8) ? 24 : 12
	CopyData := Buffer(StructSize, 0)
	; dwData = 0 is the ready tag. Real request generations start at one.
	NumPut("UPtr", 0, CopyData, 0)
	NumPut("UInt", Data.Size, CopyData, A_PtrSize)
	NumPut("Ptr", Data.Ptr, CopyData, (A_PtrSize = 8) ? 16 : 8)
	Result := 0
	; WM_COPYDATA is the same bounded, cross-process channel as normal results. A
	; successful parent claim returns 1; timeout/rejection simply causes a retry
	; until the parent-owned startup watchdog expires and terminates this process.
	Sent := DllCall("User32\SendMessageTimeoutW",
		"Ptr", ParentHwnd, "UInt", 0x004A,
		"UPtr", A_ScriptHwnd, "Ptr", CopyData.Ptr,
		"UInt", 0x0003, "UInt", UIASW_SEND_TIMEOUT_MS,
		"UPtr*", &Result, "Ptr")
	return Sent != 0 && Result = 1
}

UIASW_WorkerMain() {
	global UIASW_READY_RETRY_MS
	if !UIASW_IsWorkerInvocation()
		return false
	if (A_Args.Length < 3)
		ExitApp(2)
	try {
		ParentHwnd := Integer(A_Args[2])
		WorkerGeneration := Integer(A_Args[3])
	} catch {
		ExitApp(2)
	}
	if !ParentHwnd || !DllCall("User32\IsWindow", "Ptr", ParentHwnd, "Int")
		ExitApp(2)

	UIASWWorkerState.ready_acknowledged := false
	OnMessage(UIASW_RequestMessage(), UIASW_WorkerHandleRequest.Bind(ParentHwnd))
	OnMessage(UIASW_FollowMessage(), UIASW_WorkerHandleFollow.Bind(ParentHwnd))
	while DllCall("User32\IsWindow", "Ptr", ParentHwnd, "Int") {
		if !UIASWWorkerState.ready_acknowledged {
			UIASWWorkerState.ready_acknowledged := UIASW_WorkerSendReady(
				ParentHwnd, WorkerGeneration)
			Sleep(UIASW_READY_RETRY_MS)
		} else {
			Sleep(250)
		}
	}
	ExitApp(0)
}

; Reads and answers in physical pixels. AutoHotkey is only system DPI aware, so
; Windows would scale the window rectangles of a monitor of another scale while
; MSAA and UIA answer pixels, and the plausibility test would compare the two.
; Set on each entry: a message handler starts in the DPI context its window was
; created in. Windows before 10 1607 has one space and no such function.
UIASW_WorkerUsePhysicalPixels() {
	static DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE := -3
	try DllCall("User32\SetThreadDpiAwarenessContext",
		"Ptr", DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE, "Ptr")
}

UIASW_WorkerHandleRequest(ParentHwnd, RequestGeneration, RequestCode, Msg, ReceiverHwnd) {
	global UIASW_MAX_TEXT_CHARS, UIASW_PASSWORD_REQUEST_CODE
	global UIASW_BOUNDS_REQUEST_CODE, UIASW_URL_REQUEST_CODE, UIASW_CARET_TEXT_REQUEST_BASE
	try RequestCode := Integer(RequestCode)
	catch {
		UIASW_WorkerSendResult(ParentHwnd, RequestGeneration,
			"failed`n0`n0`nInvalid request code.")
		return 0
	}
	UIASWWorkerState.busy := true
	try {
		UIASW_WorkerUsePhysicalPixels()
		StartHwnd := DllCall("User32\GetForegroundWindow", "Ptr")
		StartControl := WIGetFocusedControlToken()
		Status := "empty"
		Body := ""
		try {
			if !IsSet(UIA)
				throw Error("UIA library is unavailable.")
			; The one focused-element read of the worker. The address request reads the
			; browser window instead: its address bar is not focused while the user
			; types in the page.
			Element := (RequestCode = UIASW_URL_REQUEST_CODE) ? 0 : UIA.GetFocusedElement()
			if (RequestCode = UIASW_URL_REQUEST_CODE) {
				Body := UIASW_WorkerBrowserAddress(StartHwnd)
				Status := (Body == "denied") ? "denied" : (Body == "" ? "no_url" : "ok")
				if (Status == "denied")
					Body := ""
			} else if (RequestCode = UIASW_PASSWORD_REQUEST_CODE) {
				ElementId := Element.RuntimeId
				if !(ElementId is String) || ElementId = ""
					throw Error("Focused UIA element has no RuntimeId.")
				Secure := Element.GetCurrentPropertyValue(UIA.Property.IsPassword)
				Body := (Secure ? "1" : "0") . "`n" . ElementId
				WindowName := UIASW_WorkerWindowName(StartHwnd)
				if WindowName != ""
					Body .= "`n" . WindowName
				Status := "ok"
			} else if (UIASW_CaretHintFromCode(RequestCode) != -1) {
				Body := UIASW_WorkerCaretBounds(Element, StartHwnd,
					UIASW_CaretHintFromCode(RequestCode))
				Status := "ok"
			} else if (RequestCode > UIASW_CARET_TEXT_REQUEST_BASE) {
				Body := UIASW_WorkerCaretText(Element, RequestCode - UIASW_CARET_TEXT_REQUEST_BASE)
				Status := (Body == "") ? "no_text_pattern" : "ok"
			} else {
				MaxTextChars := Min(Max(1, RequestCode), UIASW_MAX_TEXT_CHARS)
				if !Element.IsTextPatternAvailable {
					Status := "no_text_pattern"
				} else {
					Pattern := Element.GetPattern("Text")
					Ranges := Pattern.GetSelection()
					if (Ranges.Length > 0) {
						Body := Ranges[1].GetText(MaxTextChars)
						; GetText stops at the cap without saying so, so a result that
						; fills it may be only the head of a longer selection. The output
						; replaces the WHOLE selection, so such a capture is withheld
						; ("empty") and the caller takes its complete-selection route.
						if (StrLen(Body) >= MaxTextChars)
							Body := ""
						if (Body != "" && !RegExMatch(Body, "^(\r\n|\r|\n)+$"))
							Status := "ok"
					}
				}
			}
		} catch as Err {
			Status := "failed"
			Body := StrReplace(StrReplace(Err.Message, "`r", " "), "`n", " ")
		}
		EndHwnd := DllCall("User32\GetForegroundWindow", "Ptr")
		EndControl := WIGetFocusedControlToken()
		if !StartHwnd || !StartControl || StartHwnd != EndHwnd || StartControl != EndControl {
			Status := "stale"
			Body := ""
		}
		Payload := Status . "`n" . StartHwnd . "`n" . StartControl . "`n" . Body
		UIASW_WorkerSendResult(ParentHwnd, RequestGeneration, Payload)
		return 0
	} finally UIASWWorkerState.busy := false
}

; The caret rectangle of the focused field, as the bounds payload: left, top,
; right, bottom and the source that answered ("msaa_caret", "uia_caret",
; "uia_selection"), or the focused element's rectangle tagged "element" when no
; caret source answered a plausible rectangle.
; @param {Object} Element - The focused UIA element.
; @param {Integer} TopHwnd - The foreground window, whose frame bounds the caret.
; @param {String} Hint - The source to ask first, or "".
; @param {Func} ReadFn - (Layer, Element, TopHwnd) => one source's rectangle.
; @returns {String}
UIASW_WorkerCaretBounds(Element, TopHwnd, Hint, ReadFn := UIASW_WorkerCaretFrom) {
	global UIASW_CARET_LAYERS, UIASW_CARET_LAYER_BUDGET_MS
	Frame := 0
	try {
		WinGetPos(&Wx, &Wy, &Ww, &Wh, "ahk_id " . TopHwnd)
		if (Ww > 0 && Wh > 0)
			Frame := { X: Wx, Y: Wy, W: Ww, H: Wh }
	}
	; The worker does not hold the shared max_caret_height: the window height
	; bounds the rectangle here, and the parent applies the caret limit.
	MaxHeight := IsObject(Frame) ? Frame.H : 0
	StartTick := A_TickCount
	for Layer in CaretGeomOrderLayers(UIASW_CARET_LAYERS, Hint) {
		if (A_TickCount - StartTick >= UIASW_CARET_LAYER_BUDGET_MS)
			break
		Rect := 0
		try Rect := ReadFn.Call(Layer, Element, TopHwnd)
		if IsObject(Rect) && CaretGeomIsPlausible(Rect, Frame, MaxHeight > 0 ? MaxHeight : Rect.H)
			return Rect.X . "`n" . Rect.Y . "`n" . (Rect.X + Max(1, Rect.W)) . "`n"
				. (Rect.Y + Rect.H) . "`n" . Layer
	}
	Box := Element.BoundingRectangle
	return Box.l . "`n" . Box.t . "`n" . Box.r . "`n" . Box.b . "`nelement"
}

; One caret source's rectangle { X, Y, W, H } in physical screen pixels, or 0.
UIASW_WorkerCaretFrom(Layer, Element, TopHwnd) {
	if (Layer = "msaa_caret")
		return UIASW_WorkerMsaaCaret(TopHwnd)
	if (Layer = "uia_caret") {
		Pattern := Element.GetPattern(UIA.Pattern.Text2)
		IsActive := 0
		return UIASW_WorkerRangeCaret(Pattern.GetCaretRange(&IsActive))
	}
	if (Layer = "uia_selection") {
		Ranges := Element.GetPattern(UIA.Pattern.Text).GetSelection()
		if (Ranges.Length = 0)
			return 0
		; A selection made forward ends at the caret, the usual case while typing.
		Range := Ranges[1].Clone()
		Range.MoveEndpointByRange(UIA.TextPatternRangeEndpoint.Start, Ranges[1],
			UIA.TextPatternRangeEndpoint.End)
		return UIASW_WorkerRangeCaret(Range)
	}
	throw ValueError("Unknown caret source.", -1, Layer)
}

; The caret text payload of the focused field: "selected" when it holds a
; selection, whose text is not sent, else "caret", whether more text exists
; before and after what was read (0 or 1), the length of the text before the
; caret, and the two texts. "" when the field does not say, or is a password.
; @param {Object} Element - The focused UIA element.
; @param {Integer} Limit - Characters wanted on each side.
; @param {Object} Names - The UIA enumerations, the vendored library's by default.
; @returns {String}
UIASW_WorkerCaretText(Element, Limit, Names := 0) {
	if !IsObject(Names)
		Names := UIA
	if !Element.IsTextPatternAvailable || Element.GetCurrentPropertyValue(Names.Property.IsPassword)
		return ""
	Ranges := Element.GetPattern("Text").GetSelection()
	if (Ranges.Length = 0)
		return ""
	if (Ranges[1].GetText(1) != "")
		return "selected"
	Start := Names.TextPatternRangeEndpoint.Start, End := Names.TextPatternRangeEndpoint.End
	Before := Ranges[1].Clone(), After := Ranges[1].Clone()
	CutBefore := Abs(Before.MoveEndpointByUnit(Start, Names.TextUnit.Character, -Limit)) >= Limit
	CutAfter := Abs(After.MoveEndpointByUnit(End, Names.TextUnit.Character, Limit)) >= Limit
	Left := Before.GetText(-1)
	return "caret`n" . (CutBefore ? 1 : 0) . "`n" . (CutAfter ? 1 : 0) . "`n" . StrLen(Left) . "`n"
		. Left . After.GetText(-1)
}

; The caret of a collapsed range. Chromium, Electron and Word answer the bounds
; of a collapsed range with nothing or a zero-height box; the neighbouring
; characters' boxes stand in (caret_geometry.ahk). The previous character is
; dropped when it is a line break: its box lies on the line above the caret.
; @param {Object} Names - The UIA enumerations, the vendored library's by default.
UIASW_WorkerRangeCaret(Range, Names := 0) {
	if !IsObject(Names)
		Names := UIA
	Caret := UIASW_WorkerRangeBox(Range, false)
	if CaretGeomIsUsableBox(Caret)
		return CaretGeomRectFromBoxes(Caret, 0, 0)
	Previous := 0
	Before := Range.Clone()
	if Before.MoveEndpointByUnit(Names.TextPatternRangeEndpoint.Start, Names.TextUnit.Character, -1)
			&& !RegExMatch(Before.GetText(1), "^[\r\n]")
		Previous := UIASW_WorkerRangeBox(Before, true)
	After := Range.Clone()
	After.MoveEndpointByUnit(Names.TextPatternRangeEndpoint.End, Names.TextUnit.Character, 1)
	return CaretGeomRectFromBoxes(0, Previous, UIASW_WorkerRangeBox(After, false))
}

; The first (or last) line box of a range, { X, Y, W, H }, or 0 when the
; provider returns none.
UIASW_WorkerRangeBox(Range, Last) {
	Boxes := []
	try Boxes := Range.GetBoundingRectangles()
	if !(Boxes is Array) || Boxes.Length = 0
		return 0
	Box := Last ? Boxes[Boxes.Length] : Boxes[1]
	return { X: Box.x, Y: Box.y, W: Box.w, H: Box.h }
}

; The caret object MSAA exposes for the focused window (OBJID_CARET), whose
; accLocation is in screen pixels. Chromium and Electron create theirs only
; while their accessibility is on: the first query of a Chromium window asks
; for its client object, the documented way an assistive technology switches
; it on (UIA clients do the same implicitly).
; @param {Integer} TopHwnd - The foreground window.
; @param {Func} AccessibleFn - Reads one object of a window; replaced by the tests.
; @returns {Object} { X, Y, W, H }, or 0.
UIASW_WorkerMsaaCaret(TopHwnd, AccessibleFn := UIASW_WorkerAccessible) {
	static OBJID_CLIENT := 0xFFFFFFFC, OBJID_CARET := 0xFFFFFFF8
	static Activated := Map()
	FocusHwnd := UIASW_WorkerFocusHwnd(TopHwnd)
	for Hwnd in (FocusHwnd && FocusHwnd != TopHwnd) ? [FocusHwnd, TopHwnd] : [TopHwnd] {
		WindowClass := ""
		try WindowClass := WinGetClass("ahk_id " . Hwnd)
		if !Activated.Has(Hwnd) && InStr(WindowClass, "Chrome_") = 1 {
			Activated[Hwnd] := true
			try {
				Client := AccessibleFn.Call(Hwnd, OBJID_CLIENT)
				ComCall(8, Client, "Int*", &Children := 0)
			}
		}
		Caret := 0
		try Caret := AccessibleFn.Call(Hwnd, OBJID_CARET)
		; A hidden caret keeps its last location: never place a tooltip there.
		if !Caret || UIASW_WorkerAccInvisible(Caret)
			continue
		Rect := UIASW_WorkerAccLocation(Caret)
		if CaretGeomIsUsableBox(Rect)
			return Rect
	}
	return 0
}

; The focused child window of the foreground window's GUI thread.
UIASW_WorkerFocusHwnd(TopHwnd) {
	static InfoSize := A_PtrSize == 8 ? 72 : 48
	static FocusOffset := 8 + A_PtrSize
	ThreadId := DllCall("User32\GetWindowThreadProcessId", "Ptr", TopHwnd, "Ptr", 0, "UInt")
	Info := Buffer(InfoSize, 0)
	NumPut("UInt", InfoSize, Info, 0)
	if !ThreadId || !DllCall("User32\GetGUIThreadInfo", "UInt", ThreadId, "Ptr", Info, "Int")
		return 0
	return NumGet(Info, FocusOffset, "Ptr")
}

; IAccessible of one object of a window, as a released-on-scope ComValue.
UIASW_WorkerAccessible(Hwnd, ObjectId) {
	static IID_IAccessible := 0
	if !IID_IAccessible {
		IID_IAccessible := Buffer(16)
		DllCall("Ole32\CLSIDFromString", "WStr", "{618736E0-3C3D-11CF-810C-00AA00389B71}",
			"Ptr", IID_IAccessible, "HRESULT")
	}
	Pointer := 0
	if DllCall("Oleacc\AccessibleObjectFromWindow", "Ptr", Hwnd, "UInt", ObjectId,
			"Ptr", IID_IAccessible, "Ptr*", &Pointer, "Int") != 0 || !Pointer
		return 0
	return ComValue(13, Pointer)
}

; The name a window of Chrome, or of a browser built on it, gives to screen readers: its
; title, and after it the mark of a private window the title itself lacks. Asked by the
; accessible object the focused element of such a window was reached through.
; @param {Integer} Hwnd The top-level window.
; @returns {String} "" for another program, or when the window gives none.
UIASW_WorkerWindowName(Hwnd, AccessibleFn := UIASW_WorkerAccessible) {
	static OBJID_CLIENT := 0xFFFFFFFC ; system-api: WinUser.h
	try {
		if InStr(WinGetClass("ahk_id " . Hwnd), "Chrome_WidgetWin_") != 1
			return ""
		Accessible := AccessibleFn.Call(Hwnd, OBJID_CLIENT)
		return Accessible ? StrReplace(StrReplace(UIASW_WorkerAccName(Accessible), "`r", " "), "`n", " ") : ""
	}
	; The answer about the field stands without the name.
	return ""
}

; IAccessible::get_accName (vtable slot 10) of CHILDID_SELF.
UIASW_WorkerAccName(Accessible) {
	Child := Buffer(24, 0)
	NumPut("UShort", 3, Child, 0) ; VT_I4, lVal 0 = CHILDID_SELF
	Text := 0
	if (A_PtrSize = 8)
		ComCall(10, Accessible, "Ptr", Child, "Ptr*", &Text)
	else
		ComCall(10, Accessible, "Int64", NumGet(Child, 0, "Int64"), "Int64", NumGet(Child, 8, "Int64"), "Ptr*", &Text)
	if !Text
		return ""
	try return StrGet(Text, "UTF-16")
	finally DllCall("OleAut32\SysFreeString", "Ptr", Text)
}

; Whether IAccessible::get_accState (vtable slot 14) of CHILDID_SELF holds
; STATE_SYSTEM_INVISIBLE.
UIASW_WorkerAccInvisible(Accessible) {
	static STATE_SYSTEM_INVISIBLE := 0x8000
	Child := Buffer(24, 0)
	NumPut("UShort", 3, Child, 0) ; VT_I4, lVal 0 = CHILDID_SELF
	State := Buffer(24, 0)
	if (A_PtrSize = 8)
		ComCall(14, Accessible, "Ptr", Child, "Ptr", State)
	else
		ComCall(14, Accessible, "Int64", NumGet(Child, 0, "Int64"),
			"Int64", NumGet(Child, 8, "Int64"), "Ptr", State)
	return NumGet(State, 0, "UShort") = 3
		&& (NumGet(State, 8, "Int") & STATE_SYSTEM_INVISIBLE) != 0
}

; IAccessible::accLocation (vtable slot 22) of CHILDID_SELF.
UIASW_WorkerAccLocation(Accessible) {
	Child := Buffer(24, 0)
	NumPut("UShort", 3, Child, 0) ; VT_I4, lVal 0 = CHILDID_SELF
	Left := 0, Top := 0, Width := 0, Height := 0
	if (A_PtrSize = 8)
		ComCall(22, Accessible, "Int*", &Left, "Int*", &Top, "Int*", &Width, "Int*", &Height, "Ptr", Child)
	else
		ComCall(22, Accessible, "Int*", &Left, "Int*", &Top, "Int*", &Width, "Int*", &Height,
			"Int64", NumGet(Child, 0, "Int64"), "Int64", NumGet(Child, 8, "Int64"))
	return { X: Left, Y: Top, W: Width, H: Height }
}

; The address of the page a browser window shows: "" when there is none,
; "denied" when Windows refuses the window to this process (an elevated browser).
; The address bar first (Edge and Firefox show the scheme there). Chrome hides
; it ("example.com/x"): the address is then the web document's own, read once
; Chromium's page accessibility is on, and kept only when it holds what the bar
; shows, so a dialog's document is never taken and no scheme is ever guessed.
; @param {Integer} Hwnd The browser's top-level window.
; @returns {String}
UIASW_WorkerBrowserAddress(Hwnd) {
	; « localhost:8080 » is a host and its port: no page has a digit after its scheme.
	static SchemePattern := "i)^[a-z][a-z0-9+.\-]*:[^\s\d]"
	try {
		; No Chromium accessibility activation: the address bar belongs to the
		; browser's own views, which UIA reads without it (and without its wait).
		Root := UIA.ElementFromHandle(Hwnd, , false)
		Condition := UIA.CreateOrCondition(
			UIA.CreatePropertyCondition(UIA.Property.ClassName, "OmniboxViewViews"),
			UIA.CreatePropertyCondition(UIA.Property.AutomationId, "urlbar-input"))
		Shown := Root.FindFirst(Condition).GetPropertyValue(UIA.Property.ValueValue)
		if !(Shown is String) || Shown == ""
			return ""
		if RegExMatch(Shown, SchemePattern)
			return Shown
		Page := UIA.ElementFromHandle(Hwnd, , true)
		for Document in Page.FindAll(UIA.CreatePropertyCondition(UIA.Property.ControlType, UIA.Type.Document)) {
			try Address := Document.GetPropertyValue(UIA.Property.ValueValue)
			catch
				continue
			if (Address is String) && RegExMatch(Address, SchemePattern) && InStr(Address, Shown, true)
				return Address
		}
	} catch as Err {
		; E_ACCESSDENIED: UIPI keeps an elevated window from a normal process.
		return InStr(Err.Message, "0x80070005") ? "denied" : ""
	}
	return ""
}

; Subscribes the driver to caret moves, or unsubscribes it (interval 0).
; @param {Integer} FollowGeneration - The driver's subscription.
; @param {Integer} IntervalMs - Shortest time between two pushes; 0 stops.
UIASW_WorkerHandleFollow(ParentHwnd, FollowGeneration, IntervalMs, Msg, ReceiverHwnd) {
	static EVENT_SYSTEM_FOREGROUND := 0x0003
	UIASW_WorkerStopFollow()
	if (FollowGeneration <= 0 || IntervalMs <= 0)
		return 0
	UIASWFollowState.parent_hwnd := ParentHwnd
	UIASWFollowState.generation := FollowGeneration
	UIASWFollowState.interval_ms := IntervalMs
	if !UIASWFollowState.callback
		UIASWFollowState.callback := CallbackCreate(UIASW_WorkerOnWinEvent, "F", 7)
	UIASWFollowState.foreground_hook := UIASW_WorkerHookEvent(EVENT_SYSTEM_FOREGROUND, 0)
	UIASWFollowState.rescope := true
	UIASW_WorkerArmFollow(1)
	return 0
}

; Removes every hook and forgets the subscription. The callback stays: it is
; allocated once for the worker's life.
UIASW_WorkerStopFollow() {
	UIASWFollowState.generation := 0
	UIASWFollowState.sent := ""
	SetTimer(UIASW_WorkerFlushFollow, 0)
	UIASWFollowState.armed := false
	if UIASWFollowState.foreground_hook
		DllCall("User32\UnhookWinEvent", "Ptr", UIASWFollowState.foreground_hook)
	UIASWFollowState.foreground_hook := 0
	UIASW_WorkerDropProcessHooks()
}

UIASW_WorkerDropProcessHooks() {
	for Hook in UIASWFollowState.process_hooks
		DllCall("User32\UnhookWinEvent", "Ptr", Hook)
	UIASWFollowState.process_hooks := []
	UIASWFollowState.process_id := 0
}

; An out-of-context hook of one event, of one process or of all (0): Windows
; queues its events to this worker, and nothing is loaded into the application.
; @returns {Integer} The hook, 0 when Windows refuses it.
UIASW_WorkerHookEvent(Event, ProcessId) {
	static WINEVENT_OUTOFCONTEXT := 0
	return DllCall("User32\SetWinEventHook", "UInt", Event, "UInt", Event, "Ptr", 0,
		"Ptr", UIASWFollowState.callback, "UInt", ProcessId, "UInt", 0,
		"UInt", WINEVENT_OUTOFCONTEXT, "Ptr")
}

; Follows the process that owns the focus only: location changes of every other
; process (animations, the mouse pointer) then never reach the worker.
UIASW_WorkerScopeFollow() {
	static EVENT_OBJECT_FOCUS := 0x8005, EVENT_OBJECT_LOCATIONCHANGE := 0x800B
	ProcessId := 0
	Control := WIGetFocusedControlToken()
	if Control
		DllCall("User32\GetWindowThreadProcessId", "Ptr", Control, "UInt*", &ProcessId, "UInt")
	if (ProcessId && ProcessId = UIASWFollowState.process_id)
		return
	UIASW_WorkerDropProcessHooks()
	if !ProcessId
		return
	for Event in [EVENT_OBJECT_FOCUS, EVENT_OBJECT_LOCATIONCHANGE] {
		Hook := UIASW_WorkerHookEvent(Event, ProcessId)
		if Hook
			UIASWFollowState.process_hooks.Push(Hook)
	}
	UIASWFollowState.process_id := ProcessId
}

; WinEventProc. It only notes that something moved: the caret is read once the
; interval allows it, however many events arrive meanwhile.
UIASW_WorkerOnWinEvent(Hook, Event, Hwnd, ObjectId, ChildId, EventThread, EventTime) {
	static EVENT_SYSTEM_FOREGROUND := 0x0003, EVENT_OBJECT_LOCATIONCHANGE := 0x800B
	static OBJID_CARET := 0xFFFFFFF8
	HotPath_NoteWinEvent()
	Event &= 0xFFFFFFFF
	if (Event = EVENT_OBJECT_LOCATIONCHANGE && (ObjectId & 0xFFFFFFFF) != OBJID_CARET)
		return
	if (Event = EVENT_SYSTEM_FOREGROUND)
		UIASWFollowState.rescope := true
	UIASW_WorkerArmFollow()
}

; Arms one read, at once after a quiet interval and at its end otherwise.
; @param {Integer} DelayMs - A fixed delay, or 0 for the bounded rate.
UIASW_WorkerArmFollow(DelayMs := 0) {
	if (!UIASWFollowState.generation || UIASWFollowState.armed)
		return
	UIASWFollowState.armed := true
	if (DelayMs <= 0)
		DelayMs := Max(1, UIASWFollowState.interval_ms
			- (A_TickCount - UIASWFollowState.last_flush_tick))
	SetTimer(UIASW_WorkerFlushFollow, -DelayMs)
}

; Reads the caret the events announced and pushes it when it moved.
UIASW_WorkerFlushFollow() {
	global UIASW_CARET_PUSH_TAG, UIASW_FOLLOW_RETRY_MS
	UIASWFollowState.armed := false
	Generation := UIASWFollowState.generation
	if !Generation
		return
	UIASWFollowState.last_flush_tick := A_TickCount
	if UIASWWorkerState.busy {
		UIASW_WorkerArmFollow()
		return
	}
	UIASW_WorkerUsePhysicalPixels()
	if UIASWFollowState.rescope {
		UIASWFollowState.rescope := false
		UIASW_WorkerScopeFollow()
	}
	Payload := UIASW_WorkerCaretPush(Generation)
	; The read may have pumped messages: a subscription change owns the next push.
	if (Payload == "" || Payload == UIASWFollowState.sent
			|| Generation != UIASWFollowState.generation)
		return
	Answer := UIASW_WorkerSendText(UIASWFollowState.parent_hwnd, UIASW_CARET_PUSH_TAG, Payload)
	if (Answer < 0)
		UIASW_WorkerArmFollow(UIASW_FOLLOW_RETRY_MS)
	else if (Generation = UIASWFollowState.generation)
		UIASWFollowState.sent := Payload
}

; The payload of one push: protocol version, subscription, window, control, then
; the four coordinates and their source, or nothing more when the focused field
; has no caret, so the driver drops the one it keeps.
; @returns {String} "" when the focus changed during the read: its own event
;   brings the next one.
UIASW_WorkerCaretPush(Generation) {
	global UIASW_FOLLOW_PROTOCOL_VERSION
	TopHwnd := DllCall("User32\GetForegroundWindow", "Ptr")
	Control := WIGetFocusedControlToken()
	if !TopHwnd || !Control
		return ""
	; The system's own caret first: the kernel answers it without a message to the
	; application, so a busy one cannot hold the worker. Chromium and Electron draw
	; their caret themselves and expose it through MSAA only.
	Source := "gui_caret"
	Rect := UIASW_WorkerGuiCaret()
	if !IsObject(Rect) {
		Source := "msaa_caret"
		try Rect := UIASW_WorkerMsaaCaret(TopHwnd)
	}
	Frame := 0
	try {
		WinGetPos(&Wx, &Wy, &Ww, &Wh, "ahk_id " . TopHwnd)
		if (Ww > 0 && Wh > 0)
			Frame := { X: Wx, Y: Wy, W: Ww, H: Wh }
	}
	if (TopHwnd != DllCall("User32\GetForegroundWindow", "Ptr")
			|| Control != WIGetFocusedControlToken())
		return ""
	Head := UIASW_FOLLOW_PROTOCOL_VERSION . "`n" . Generation . "`n" . TopHwnd . "`n" . Control . "`n"
	if !IsObject(Rect) || !IsObject(Frame) || !CaretGeomIsPlausible(Rect, Frame, Frame.H)
		return Head
	return Head . Rect.X . "`n" . Rect.Y . "`n" . (Rect.X + Max(1, Rect.W)) . "`n"
		. (Rect.Y + Rect.H) . "`n" . Source
}

; The Win32 caret of the foreground thread { X, Y, W, H } in screen pixels, or 0
; when the application has none.
UIASW_WorkerGuiCaret() {
	static InfoSize := A_PtrSize == 8 ? 72 : 48
	static CaretHwndOffset := 8 + 5 * A_PtrSize
	static RectOffset := 8 + 6 * A_PtrSize
	Info := Buffer(InfoSize, 0)
	NumPut("UInt", InfoSize, Info, 0)
	if !DllCall("User32\GetGUIThreadInfo", "UInt", 0, "Ptr", Info, "Int")
		return 0
	CaretHwnd := NumGet(Info, CaretHwndOffset, "Ptr")
	; The caret rectangle is in client coordinates of its window: its two corners
	; are one POINT each.
	if !CaretHwnd || !DllCall("User32\ClientToScreen", "Ptr", CaretHwnd, "Ptr", Info.Ptr + RectOffset, "Int")
			|| !DllCall("User32\ClientToScreen", "Ptr", CaretHwnd, "Ptr", Info.Ptr + RectOffset + 8, "Int")
		return 0
	Rect := { X: NumGet(Info, RectOffset, "Int"), Y: NumGet(Info, RectOffset + 4, "Int") }
	; A right-to-left window mirrors x: the corners may come back swapped.
	Right := NumGet(Info, RectOffset + 8, "Int")
	Rect.W := Abs(Right - Rect.X)
	Rect.X := Min(Rect.X, Right)
	Rect.H := NumGet(Info, RectOffset + 12, "Int") - Rect.Y
	return CaretGeomIsUsableBox(Rect) ? Rect : 0
}

UIASW_WorkerSendResult(ParentHwnd, RequestGeneration, Payload) {
	return UIASW_WorkerSendText(ParentHwnd, RequestGeneration, Payload) >= 0
}

; Sends one text to the driver over WM_COPYDATA, bounded by UIASW_SEND_TIMEOUT_MS.
; @returns {Integer} The driver's answer, -1 when it did not answer in time.
UIASW_WorkerSendText(ParentHwnd, Tag, Payload) {
	global UIASW_SEND_TIMEOUT_MS
	Data := Buffer((StrLen(Payload) + 1) * 2, 0)
	StrPut(Payload, Data, "UTF-16")
	StructSize := (A_PtrSize = 8) ? 24 : 12
	CopyData := Buffer(StructSize, 0)
	NumPut("UPtr", Tag, CopyData, 0)
	NumPut("UInt", Data.Size, CopyData, A_PtrSize)
	NumPut("Ptr", Data.Ptr, CopyData, (A_PtrSize = 8) ? 16 : 8)
	Result := 0
	Sent := DllCall("User32\SendMessageTimeoutW",
		"Ptr", ParentHwnd, "UInt", 0x004A,
		"UPtr", A_ScriptHwnd, "Ptr", CopyData.Ptr,
		"UInt", 0x0003, "UInt", UIASW_SEND_TIMEOUT_MS,
		"UPtr*", &Result, "Ptr")
	return Sent ? Result : -1
}

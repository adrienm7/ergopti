; tests/unit/gestures/engine/test_window_cycle_world.ahk

; ==============================================================================
; MODULE: Window Cycle in a Scripted Desktop: Listing and Activation
; DESCRIPTION:
; Which windows the cycle offers and in what order, and what activating one
; does. The desktop is scripted: a child process loads the real window_cycle.ahk
; beside stand-ins for the window functions (an AutoHotkey function of the same
; name replaces a built-in), so hidden, cloaked, vanishing and refusing windows
; are exact and no real window is focused.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ The child desktop =======
; ====================================
; ====================================

; Globals, stand-ins and the reset of the scripted desktop.
_GWCW_Fakes() {
	return "
	( `
#Requires AutoHotkey v2.0
global _GestureWinOrder := [], _GestureCycling := false, _GestureSelfActivated := Map()
global _GestureWinHook := 0, _GestureCallbackPtr := 0
global GESTURE_SELF_ACTIVATE_TTL_MS := 60000, GESTURE_WIN_ORDER_MAX := 4
global World := 0, Failures := ""

Reset() {
	global
	World := {List: [], Of: Map(), Active: 0, ReleaseOk: true, Log: [], OnLog: 0, Activations: [],
		Seen: [], Restored: [], Events: 0, Left: 0, Right: 0, Unhooks: []}
	_GestureWinOrder := [], _GestureCycling := false, _GestureSelfActivated := Map()
	_GestureWinHook := 0, _GestureCallbackPtr := 0
	GESTURE_SELF_ACTIVATE_TTL_MS := 60000, GESTURE_WIN_ORDER_MAX := 4
}
Window(Id, Extra := 0) {
	W := {Title: "w" . Id, Style: 0x10000000, ExStyle: 0, Class: "App", Process: "a.exe",
		Cloaked: false, MinMax: 0, Accepts: true, Gone: false}
	if IsObject(Extra)
		for Name, Value in Extra.OwnProps()
			W.%Name% := Value
	World.Of[Id] := W
	World.List.Push(Id)
}
Of(Spec) {
	if SubStr(Spec, 1, 7) != "ahk_id " || !World.Of.Has(Integer(SubStr(Spec, 8))) || World.Of[Integer(SubStr(Spec, 8))].Gone
		throw TargetError("gone")
	return World.Of[Integer(SubStr(Spec, 8))]
}
WMGetList() => World.List.Clone()
WinGetTitle(Spec) => Of(Spec).Title
WinGetStyle(Spec) => Of(Spec).Style
WinGetExStyle(Spec) => Of(Spec).ExStyle
WinGetClass(Spec) => Of(Spec).Class
WinGetProcessName(Spec) => Of(Spec).Process
WinGetMinMax(Spec) => Of(Spec).MinMax
WinRestore(Spec) => World.Restored.Push(Spec)
WinExist(Title) => Title == "A" ? World.Active : 0
WMIsCloaked(Id) => World.Of[Id].Cloaked
WMForceForeground(Id) {
	World.Activations.Push(Id)
	World.Seen.Push({Cycling: _GestureCycling, Critical: A_IsCritical != 0})
	return World.Of[Id].Accepts
}
GestureReleaseOwnedCarrierModifiers() => World.ReleaseOk
GestureReleaseLeftClick() => World.Left += 1
GestureReleaseRightClick() => World.Right += 1
WMUnhookWinEvent(Hook) {
	World.Unhooks.Push(Hook)
	return true
}
HotPath_NoteWinEvent() => World.Events += 1
Note(Level, Message, Args*) {
	Text := Level . " " . (Args.Length ? Format(Message, Args*) : Message)
	World.Log.Push(Text)
	if World.OnLog
		World.OnLog.Call(Text)
}
LoggerDebug(Tag, Message, Args*) => Note("DEBUG", Message, Args*)
LoggerWarn(Tag, Message, Args*) => Note("WARN", Message, Args*)
LoggerError(Tag, Message, Args*) => Note("ERROR", Message, Args*)
Logged(Text) {
	Count := 0
	for Line in World.Log
		Count += InStr(Line, Text, true) ? 1 : 0
	return Count
}
Join(Values) {
	Out := ""
	for Value in Values
		Out .= (A_Index > 1 ? "," : "") . Value
	return Out
}
Eq(Expected, Actual, What) {
	global Failures
	if (String(Expected) !== String(Actual))
		Failures .= What . " expected <" . Expected . "> got <" . Actual . ">; "
}
	)"
}

; Runs the named child functions once, each on a fresh desktop.
; @returns {Map} Name to "ok" or what differed.
_GWCW_Run(Scenarios, Names) {
	Root := A_Temp . "\ergopti_window_cycle_" . A_TickCount . "_" . Names[1]
	DirCreate(Root)
	try {
		List := ""
		for Name in Names
			List .= (A_Index > 1 ? ", " : "") . '"' . Name . '"'
		Main := '`nfor Name in [' . List . '] {`n'
			. '`tReset()`n'
			. '`tFailures := ""`n'
			. '`ttry %Name%()`n'
			. '`tcatch Any as Err`n'
			. '`t`tFailures .= "raised " . Err.Message`n'
			. '`tSuspend(false)`n'
			. '`tFileAppend(Name . "|" . (Failures == "" ? "ok" : StrReplace(Failures, "``n", " ")) . "``n", A_Args[1], "UTF-8")`n'
			. '}`nExitApp(0)`n'
		Source := _DriverProductionFileForSymbol("GestureCycleWindows")
		FileAppend(_GWCW_Fakes() . "`n#Include " . Source . "`n" . Scenarios . Main, Root . "\child.ahk", "UTF-8")
		Run('"' . A_AhkPath . '" /ErrorStdOut=UTF-8 "' . Root . '\child.ahk" "' . Root . '\result.txt"', , "Hide", &Pid)
		if ProcessWaitClose(Pid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000) {
			ProcessClose(Pid)
			throw Error("The scripted desktop did not finish.")
		}
		Verdicts := Map()
		for Line in StrSplit(FileExist(Root . "\result.txt") ? FileRead(Root . "\result.txt", "UTF-8") : "", "`n", "`r")
			if Line != "" {
				Parts := StrSplit(Line, "|", , 2)
				Verdicts[Parts[1]] := Parts[2]
			}
		return Verdicts
	} finally DirDelete(Root, true)
}





; ============================================
; ============================================
; ======= 2/ Listing and recency order =======
; ============================================
; ============================================

_GWCW_ListingScenarios() {
	return "
	( `
ListsUserWindows() {
	for Id in [50, 30, 40, 10, 20]
		Window(Id)
	Eq("10,20,30,40,50", Join(GestureGetCyclableWindows()), "stable ascending order")
	Reset()
	for Id in [50, 40, 30, 20, 10]
		Window(Id)
	Eq("10,20,30,40,50", Join(GestureGetCyclableWindows()), "the same order from the opposite one")
}
LeavesOthersOut() {
	Window(1, {Title: ""})
	Window(2, {Style: 0x1})
	Window(3, {ExStyle: 0x80})
	Window(4, {Class: "Progman"})
	Window(5, {Class: "WorkerW"})
	Window(6, {Class: "Shell_TrayWnd"})
	Window(7, {Cloaked: true})
	Window(8, {ExStyle: 0x1})
	Window(9)
	Eq("8,9", Join(GestureGetCyclableWindows()), "only user windows of this desktop")
	Eq(0, Logged("skipped"), "a filtered window is no failure")
}
KeepsOneProcess() {
	Window(1), Window(2, {Process: "b.exe"}), Window(3)
	Eq("1,3", Join(GestureGetCyclableWindows("a.exe")), "one application")
	Eq("2", Join(GestureGetCyclableWindows("b.exe")), "the other application")
}
SkipsVanishedWindow() {
	Window(1), Window(2, {Gone: true}), Window(3)
	Eq("1,3", Join(GestureGetCyclableWindows()), "a closing window drops out alone")
	Eq(1, Logged("skipped ahk_id 2: gone."), "and is named in the log")
}
EmptyDesktop() {
	Eq("", Join(GestureGetCyclableWindows()), "no window")
}
RecencyFirst() {
	global _GestureWinOrder
	for Id in [10, 20, 30, 40]
		Window(Id)
	Eq("10,20,30,40", Join(_GestureOrderedWindows()), "nothing tracked yet")
	_GestureWinOrder := [30]
	Eq("30,10,20,40", Join(_GestureOrderedWindows()), "one tracked window leads")
	_GestureWinOrder := [40, 99, 10]
	Eq("40,10,20,30", Join(_GestureOrderedWindows()), "recency, then the unseen, without the closed")
}
	)"
}





; =================================
; =================================
; ======= 3/ Activating one =======
; =================================
; =================================

_GWCW_ActivationScenarios() {
	return "
	( `
RestoresMinimized() {
	Window(1, {MinMax: -1}), Window(2, {MinMax: 1}), Window(3)
	Eq(1, GestureActivateWindow(1), "an accepted activation")
	Eq("ahk_id 1", Join(World.Restored), "a minimized window is restored")
	GestureActivateWindow(2), GestureActivateWindow(3)
	Eq("ahk_id 1", Join(World.Restored), "a maximized or normal one is left as it is")
	Eq("1,2,3", Join(World.Activations), "each one brought forward")
}
MarksItsOwnActivation() {
	global _GestureSelfActivated
	Window(1), Window(2, {Accepts: false}), Window(3, {Gone: true})
	Eq(1, GestureActivateWindow(1), "accepted")
	Eq(1, _GestureSelfActivated.Has(1), "its foreground event is expected")
	Eq(0, GestureActivateWindow(2), "refused")
	Eq(0, _GestureSelfActivated.Has(2), "no event is expected after a refusal")
	Eq(1, _GestureSelfActivated.Has(1), "the other expectation stays")
	Eq(0, GestureActivateWindow(3), "vanished")
	Eq(0, _GestureSelfActivated.Has(3), "no event is expected for a vanished window")
	Eq(1, Logged("WARN WinActivate failed for HWND 3: gone."), "the failure is logged")
}
ForgetsOldExpectations() {
	global _GestureSelfActivated
	Window(1)
	_GestureSelfActivated[7] := A_TickCount - 70000
	_GestureSelfActivated[8] := A_TickCount - 1000
	GestureActivateWindow(1)
	Eq(0, _GestureSelfActivated.Has(7), "an expectation past its delay is dropped")
	Eq(1, _GestureSelfActivated.Has(8), "a recent one is kept")
}
ExpiresOnTheDelay() {
	global _GestureSelfActivated, GESTURE_SELF_ACTIVATE_TTL_MS
	Window(1)
	GESTURE_SELF_ACTIVATE_TTL_MS := 0
	loop 100 {
		Tick := A_TickCount
		_GestureSelfActivated[7] := Tick
		GestureActivateWindow(1)
		if A_TickCount == Tick
			break
	}
	Eq(0, _GestureSelfActivated.Has(7), "an expectation as old as the delay is dropped")
}
	)"
}

_GWCW_Expect(Name) {
	static Verdicts := 0
	if !IsObject(Verdicts)
		Verdicts := _GWCW_Run(_GWCW_ListingScenarios() . "`n" . _GWCW_ActivationScenarios(),
			["ListsUserWindows", "LeavesOthersOut", "KeepsOneProcess", "SkipsVanishedWindow", "EmptyDesktop",
				"RecencyFirst", "RestoresMinimized", "MarksItsOwnActivation", "ForgetsOldExpectations",
				"ExpiresOnTheDelay"])
	AssertEqual("ok", Verdicts.Get(Name, "the scenario did not run"), Name)
}

for _GWCW_Name, _GWCW_Label in Map(
	"ListsUserWindows", "offers the user's windows in a stable order",
	"LeavesOthersOut", "leaves out untitled, hidden, tool, shell and other-desktop windows",
	"KeepsOneProcess", "can keep the windows of one application",
	"SkipsVanishedWindow", "skips a window that closes while listed",
	"EmptyDesktop", "offers nothing on an empty desktop",
	"RecencyFirst", "orders by the user's own activations first",
	"RestoresMinimized", "restores only a minimized window",
	"MarksItsOwnActivation", "expects an event only for an accepted activation",
	"ForgetsOldExpectations", "forgets expectations past their delay",
	"ExpiresOnTheDelay", "drops an expectation exactly as old as the delay")
	Test("window cycle: " . _GWCW_Label, _GWCW_Expect.Bind(_GWCW_Name))

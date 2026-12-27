; tests/unit/gestures/engine/test_window_cycle_actions.ahk

; ==============================================================================
; MODULE: Window Cycle in a Scripted Desktop: Gestures and Tracker
; DESCRIPTION:
; The win-next and cycle-app-windows gestures, the activation tracker and the
; release of its WinEvent hook, on the scripted desktop of
; test_window_cycle_world.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ The gestures =======
; ===============================
; ===============================

_GWCA_CycleScenarios() {
	return "
	( `
Three(Active) {
	Window(10), Window(20), Window(30)
	World.Active := Active
}
Settled(What) {
	Eq(0, _GestureCycling, What . ": the tracker listens again")
	Eq(0, A_IsCritical, What . ": the thread is interruptible again")
}
StepsBothWays() {
	Three(20)
	GestureCycleWindows(true)
	Eq("30", Join(World.Activations), "next window")
	Eq(1, World.Seen[1].Cycling, "our activation is hidden from the tracker")
	Eq(1, World.Seen[1].Critical, "no second gesture can interleave")
	Settled("after an activation")
	Eq(1, Logged("CycleWindows: 3 window(s), active idx=2, forward=1."), "what was cycled")
	Eq(1, Logged("Activated HWND 30 (idx=3)."), "what was reached")
	Eq(0, Logged("could be activated"), "no failure")
	World.Activations := []
	GestureCycleWindows(false)
	Eq("10", Join(World.Activations), "previous window")
}
StartsFromOutside() {
	Three(99)
	GestureCycleWindows(true)
	Eq("10", Join(World.Activations), "from outside the list, the first window")
}
PassesARefusingWindow() {
	Three(20)
	World.Of[30].Accepts := false
	GestureCycleWindows(true)
	Eq("30,10", Join(World.Activations), "the next one is tried")
	Settled("after a retry")
}
ReportsNoActivation() {
	Three(20)
	World.Of[10].Accepts := false
	World.Of[30].Accepts := false
	GestureCycleWindows(true)
	Eq("30,10", Join(World.Activations), "every other window tried once")
	Eq(1, Logged("WARN CycleWindows: no candidate could be activated."), "the failure is said")
}
NothingElseToReach() {
	Window(10)
	World.Active := 10
	GestureCycleWindows(true)
	Eq("", Join(World.Activations), "the only window stays")
	Eq(1, Logged("CycleWindows: no alternative target to cycle."), "and it is said")
	Eq(0, Logged("could be activated"), "without a failure")
}
StuckModifierStops() {
	Three(20)
	World.ReleaseOk := false
	GestureCycleWindows(true)
	GestureCycleAppWindows(true)
	Eq("", Join(World.Activations), "no activation with a modifier that stayed down")
	Eq(0, World.Log.Length, "nothing was listed")
}
PauseStops() {
	Three(20)
	World.OnLog := (Line) => InStr(Line, "window(s)") ? Suspend(true) : 0
	GestureCycleWindows(true)
	Eq("", Join(World.Activations), "a paused driver activates nothing")
	Settled("after a pause")
	Suspend(false)
	GestureCycleAppWindows(true)
	Eq("", Join(World.Activations), "nor for one application")
	Settled("after a pause, one application")
}
Apps() {
	Window(10), Window(20, {Process: "b.exe"}), Window(30), Window(40)
	World.Active := 30
}
StaysInTheApplication() {
	Apps()
	GestureCycleAppWindows(true)
	Eq("40", Join(World.Activations), "next window of the application")
	Eq(1, World.Seen[1].Cycling, "our activation is hidden from the tracker")
	Eq(1, World.Seen[1].Critical, "no second gesture can interleave")
	Settled("after an activation")
	Eq(1, Logged("CycleAppWindows 'a.exe': 3 window(s), active idx=2, forward=1."), "what was cycled")
	Eq(1, Logged("Activated HWND 40 (idx=3)."), "what was reached")
	World.Activations := []
	GestureCycleAppWindows(false)
	Eq("10", Join(World.Activations), "previous window of the application")
}
ApplicationOutsideTheList() {
	Window(10), Window(20), Window(30, {Title: ""})
	World.Active := 30
	GestureCycleAppWindows(true)
	Eq("10", Join(World.Activations), "from an unlisted window of the application, the first one")
}
ApplicationRefusals() {
	Apps()
	World.Of[10].Accepts := false, World.Of[40].Accepts := false
	GestureCycleAppWindows(true)
	Eq("40,10", Join(World.Activations), "each other window tried once")
	Eq(1, Logged("WARN CycleAppWindows: no candidate could be activated."), "the failure is said")
}
SingleWindowApplication() {
	Apps()
	World.Active := 20
	GestureCycleAppWindows(true)
	Eq("", Join(World.Activations), "nothing else in the application")
	Eq(1, Logged("CycleAppWindows: no alternative target for 'b.exe'."), "and it is said")
	Eq(0, Logged("could be activated"), "without a failure")
}
NoForegroundWindow() {
	Apps()
	World.Active := 0
	GestureCycleAppWindows(true)
	World.Active := 77
	GestureCycleAppWindows(true)
	Eq("", Join(World.Activations), "no application, no cycle")
	Eq(0, World.Log.Length, "and no noise")
}
	)"
}





; ===========================================
; ===========================================
; ======= 2/ The tracker and its hook =======
; ===========================================
; ===========================================

_GWCA_TrackerScenarios() {
	return "
	( `
Arrive(Id, ObjectId := 0) => _GestureOnForeground(0, 3, Id, ObjectId, 0, 0, 0)
RecordsUserActivations() {
	global _GestureWinOrder, _GestureCycling
	Arrive(1), Arrive(2), Arrive(3), Arrive(1)
	Eq("1,3,2", Join(_GestureWinOrder), "newest first, each window once")
	Eq(4, World.Events, "each event counted for the hot path")
	Arrive(4, -4)
	Eq("1,3,2", Join(_GestureWinOrder), "a menu or scrollbar is no window")
	_GestureCycling := true
	Arrive(5)
	Eq("1,3,2", Join(_GestureWinOrder), "our own cycling records nothing")
}
IgnoresItsOwnEvents() {
	global _GestureWinOrder, _GestureSelfActivated
	_GestureSelfActivated[1] := A_TickCount - 1000
	Arrive(1)
	Eq("", Join(_GestureWinOrder), "the late event of our own activation")
	Eq(0, _GestureSelfActivated.Has(1), "is consumed")
	Arrive(1)
	Eq("1", Join(_GestureWinOrder), "the next one is the user's")
	_GestureSelfActivated[2] := A_TickCount - 70000
	Arrive(2)
	Eq("2,1", Join(_GestureWinOrder), "past the delay it is the user's")
	Eq(0, _GestureSelfActivated.Has(2), "and the old expectation goes")
}
ExpectationEndsOnTheDelay() {
	global _GestureWinOrder, _GestureSelfActivated, GESTURE_SELF_ACTIVATE_TTL_MS
	GESTURE_SELF_ACTIVATE_TTL_MS := 0
	loop 100 {
		_GestureWinOrder := []
		Tick := A_TickCount
		_GestureSelfActivated[1] := Tick
		Arrive(1)
		if A_TickCount == Tick
			break
	}
	Eq("1", Join(_GestureWinOrder), "an expectation as old as the delay is over")
}
RefusesUnusablePorts() {
	for Ports in [[5, (*) => 1], [(*) => 1, 5]] {
		Message := ""
		try _GestureReleaseWinHook(Ports*)
		catch TypeError as Err
			Message := Err.Message
		Eq("Gesture WinEvent teardown requires callable native ports.", Message, "a port that cannot be called")
	}
}
ReleasesOnlyWhatIsHeld() {
	Calls := []
	Eq(1, _GestureReleaseWinHook((Hook) => (Calls.Push("unhook"), 1), (Ptr) => Calls.Push("free")), "nothing held")
	Eq("", Join(Calls), "no native call")
}
ReportsFailedRelease() {
	global _GestureWinHook, _GestureCallbackPtr
	_GestureWinHook := 5, _GestureCallbackPtr := 6
	Critical("Off")
	Seen := []
	Eq(0, _GestureReleaseWinHook((Hook) => Fail("unhook broke"), (Ptr) => 0), "a throwing unhook")
	Eq(1, Logged("ERROR Foreground WinEvent unhook failed: unhook broke."), "is logged")
	Eq(0, _GestureReleaseWinHook((Hook) => (Seen.Push(A_IsCritical != 0), 0), (Ptr) => 0), "a refused unhook")
	Eq("1", Join(Seen), "the teardown cannot be interrupted")
	Eq(1, Logged("ERROR Foreground WinEvent unhook was refused; retaining callback ownership."), "is logged")
	Eq(5, _GestureWinHook, "the hook is kept for a retry")
	Eq(0, _GestureReleaseWinHook((Hook) => 1, (Ptr) => Fail("free broke")), "a throwing release")
	Eq(1, Logged("ERROR Foreground WinEvent callback release failed: free broke."), "is logged")
	Eq(6, _GestureCallbackPtr, "the callback is kept for a retry")
	Eq(0, A_IsCritical, "and the thread is interruptible again")
}
Fail(Text) {
	throw Error(Text)
}
ExitReleasesTheMouse() {
	global _GestureWinHook
	_GestureWinHook := 5
	Eq(1, _GestureUnhook("Exit", 0), "a clean teardown")
	Eq(1, World.Left, "the left button is let go")
	Eq(1, World.Right, "the right button is let go")
	Eq("5", Join(World.Unhooks), "the hook is removed")
	Eq(0, _GestureWinHook, "and forgotten")
}
	)"
}

_GWCA_Expect(Name) {
	static Verdicts := 0
	if !IsObject(Verdicts)
		Verdicts := _GWCW_Run(_GWCA_CycleScenarios() . "`n" . _GWCA_TrackerScenarios(),
			["StepsBothWays", "StartsFromOutside", "PassesARefusingWindow", "ReportsNoActivation",
				"NothingElseToReach", "StuckModifierStops", "PauseStops", "StaysInTheApplication",
				"ApplicationOutsideTheList", "ApplicationRefusals", "SingleWindowApplication", "NoForegroundWindow",
				"RecordsUserActivations", "IgnoresItsOwnEvents", "ExpectationEndsOnTheDelay",
				"RefusesUnusablePorts", "ReleasesOnlyWhatIsHeld", "ReportsFailedRelease", "ExitReleasesTheMouse"])
	AssertEqual("ok", Verdicts.Get(Name, "the scenario did not run"), Name)
}

for _GWCA_Name, _GWCA_Label in Map(
	"StepsBothWays", "goes to the next and previous window",
	"StartsFromOutside", "starts at the first window from an unlisted foreground",
	"PassesARefusingWindow", "passes a window that refuses activation",
	"ReportsNoActivation", "says when no window could be activated",
	"NothingElseToReach", "leaves the only window in place",
	"StuckModifierStops", "does nothing while a carrier modifier stays down",
	"PauseStops", "activates nothing once paused",
	"StaysInTheApplication", "cycles the windows of one application",
	"ApplicationOutsideTheList", "starts at the application's first window",
	"ApplicationRefusals", "says when no application window could be activated",
	"SingleWindowApplication", "leaves a single-window application in place",
	"NoForegroundWindow", "does nothing without a foreground application",
	"RecordsUserActivations", "tracks the user's activations",
	"IgnoresItsOwnEvents", "ignores the events of its own activations",
	"ExpectationEndsOnTheDelay", "takes an event as the user's once the delay is reached",
	"RefusesUnusablePorts", "refuses a teardown it cannot perform",
	"ReleasesOnlyWhatIsHeld", "tears down nothing when nothing is held",
	"ReportsFailedRelease", "keeps and reports what it could not release",
	"ExitReleasesTheMouse", "lets the mouse buttons go and removes the hook at exit")
	Test("window cycle: " . _GWCA_Label, _GWCA_Expect.Bind(_GWCA_Name))

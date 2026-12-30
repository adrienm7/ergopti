; tests/unit/layouts/engine/keylayout/test_emulation_interrupted_behaviour.ahk

; ==============================================================================
; MODULE: Emulated Layout Interruption Behavior Tests
; DESCRIPTION:
; What the emulated layout answers when what it reads changes under it: the
; watched reset of a dead key whose layout went away, a transition that is no
; transition, and which Ctrl is really held according to the driver's own keys.
; ==============================================================================

#Requires AutoHotkey v2.0

_KEI_ResetObserver() => _KLTR_WithObserver(_KEI_ResetObserverCase)
_KEI_ResetObserverCase() {
	global _KLE_ResetObserverCohort
	Gone(*) {
		throw Error("the layout is being replaced")
	}
	_KLTR_Register(_KLTR_Port())
	_LMDB_Watching(Map("KeylayoutEmulation_IsActive", Gone), (Log) =>
		AssertEqual(0, KeylayoutEmulation_CaptureResetObserver("SC00E"), "a layout that cannot say it is active gives no recipe"))
	Recipe := KeylayoutEmulation_CaptureResetObserver("SC00E")
	AssertTrue(HasMethod(Recipe, "Call"), "control: it gives one otherwise")
	_LMDB_Watching(Map("_KLE_ResetDeadKeyTransition", (*) => "grave"), (Log) =>
		AssertEqual("The captured reset observer changed its source.", _EKT_Thrown(() => Recipe.Call(_KLTR_Event("SC00E"), "acute")).Message))
	AssertEqual("none", Recipe.Call(_KLTR_Event("SC00E"), "acute")["Next"], "control: the dead key is let go")
	_KLE_ResetObserverCohort["bindings"]["SC00E"] := 5
	AssertEqual(0, KeylayoutEmulation_CaptureResetObserver("SC00E"), "a damaged binding gives none")
}
Test("emulated layout interruption: a dead key's reset needs the layout it was read from", _KEI_ResetObserver)

_KEI_Graph() {
	_LMDB_Watching(Map("Keylayout_Step", (*) => Map()), (Log) =>
		AssertEqual("The canonical graph transition is invalid.", _EKT_Thrown(() => _KGB_Fixed()).Message))
}
Test("emulated layout interruption: a graph is never built over a step without an answer", _KEI_Graph)

_KEI_RealCtrl() {
	Held := "", Known := 0, Fakes := true
	Body(Log) {
		Asked(Key, Ledger, Fake) {
			Held := Key, Known := Ledger, Fakes := Fake
			return _KLE_RealCtrlHeld()
		}
		AssertTrue(Asked("RCtrl", 0, true), "a right Ctrl is a real one")
		AssertFalse(Asked("LCtrl", 0, true), "AltGr's own is not")
		AssertTrue(Asked("LCtrl", 1, true), "a left Ctrl the driver saw pressed is")
		AssertTrue(Asked("LCtrl", 0, false), "on a layout whose AltGr adds none, any is")
	}
	_LMDB_Watching(Map("KS_IsDown", (Key, *) => Key == Held, "KS_RealPressState", (*) => Known, "KS_AltGrAddsFakeLCtrl", (*) => Fakes), Body)
}
Test("emulated layout interruption: the Ctrl of a shortcut is the key the user holds", _KEI_RealCtrl)

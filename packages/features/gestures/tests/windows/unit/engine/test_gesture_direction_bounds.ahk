; tests/unit/gestures/engine/test_gesture_direction_bounds.ahk

; ==============================================================================
; MODULE: Gesture Direction Boundaries (Windows)
; DESCRIPTION:
; What the direction classifier and the incremental step rule answer exactly at
; each of their thresholds: the straight sectors are inclusive, the minimum and
; the diagonal minimum are reached and not exceeded, and every input the shared
; rule refuses is refused with its own reason.
;
; FEATURES & RATIONALE:
; 1. The two ratios below put a displacement exactly on a sector edge in double
;    precision (atan of each, in degrees, is exactly the sector angle).
; 2. A refusal is checked by its class and its message, so that a later failure
;    of another check cannot stand in for it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Refusals and edges ========
; ======================================
; ======================================

_GDB_Refused(Callback, Class, Fragment, Label) {
	Raised := ""
	try Callback()
	catch as Err
		Raised := Err
	AssertTrue(IsObject(Raised), Label . ": it must be refused")
	AssertEqual(Class, Type(Raised), Label . ": the kind of refusal")
	AssertContains(Raised.Message, Fragment, Label . ": the reason")
}

_GDB_Near(Expected, Actual, Label) {
	AssertTrue(Abs(Expected - Actual) < 1e-9, Label . ": expected " . Expected . ", got " . Actual)
}

_GDB_SectorEdges() {
	AxisMax := GestureDirectionAxisMaxDegrees()
	AssertEqual(25, AxisMax, "the shipped straight sector")
	; atan(Flat) is exactly 25 degrees and atan(Steep) exactly 65.
	Flat := 0.4663076581549986, Steep := 2.144506920509558
	AssertEqual(25.0, ATan(Flat) * 180 / 3.141592653589793, "the flat edge is exact")
	AssertEqual(65.0, ATan(Steep) * 180 / 3.141592653589793, "the steep edge is exact")
	AssertEqual("horiz", GestureDirectionDecidedAxis(100, 100 * 0.46, 1, 1.5), "inside the flat sector")
	AssertEqual("horiz", GestureDirectionDecidedAxis(1, Flat, 1, 1.4), "on the flat edge")
	AssertEqual("diag", GestureDirectionDecidedAxis(1, Flat + 0.001, 1, 1.4), "past the flat edge")
	AssertEqual("vert", GestureDirectionDecidedAxis(1, Steep, 1, 1.5), "on the steep edge")
	AssertEqual("diag", GestureDirectionDecidedAxis(1, Steep - 0.001, 1, 1.5), "short of the steep edge")
	; The signs do not move the sectors, and a swipe with no horizontal travel
	; is vertical.
	AssertEqual("vert", GestureDirectionDecidedAxis(0, -5, 1, 1.5), "straight up")
	AssertEqual("vert", GestureDirectionDecidedAxis(-1, -Steep, 1, 1.5), "on the steep edge, up left")
	AssertEqual("horiz", GestureDirectionDecidedAxis(-1, -Flat, 1, 1.4), "on the flat edge, up left")
}
Test("gesture direction: the straight sectors include their edges", _GDB_SectorEdges)

_GDB_Minimums() {
	AssertEqual("horiz", GestureDirectionDecidedAxis(2, 0, 2, 3), "a swipe at its minimum")
	AssertEqual("", GestureDirectionDecidedAxis(1.999, 0, 2, 3), "a swipe under it")
	AssertEqual("", GestureDirectionAxis(1.999, 0, 2, 3), "a finished swipe under it")
	AssertEqual("horiz", GestureDirectionAxis(2, 0, 2, 3), "a finished swipe at it")
	AssertEqual("diag", GestureDirectionDecidedAxis(1, 1, 1, 2), "a diagonal at its minimum")
	AssertEqual("", GestureDirectionDecidedAxis(1, 1, 1, 2.001), "a diagonal under it")
	AssertEqual("horiz", GestureDirectionAxis(1, 1, 2, 4), "a short diagonal tie ends horizontal")
	AssertEqual("vert", GestureDirectionAxis(1, 1.2, 2, 4), "a short diagonal ends on its longer axis")
	AssertEqual("horiz", GestureDirectionAxis(-1.2, 1, 2, 4), "whatever its signs")
	AssertEqual("diag", GestureDirectionDecidedAxis(1, 1, 2, 2), "both minimums may be equal")
	AssertEqual("", GestureDirectionClassify(0.4, 0.4, 1, 2), "no direction under the minimum")
	AssertEqual("", GestureDirectionClassify(0, 0, 1, 2), "no travel")
	AssertEqual("left_up", GestureDirectionClassify(-2, -2, 1, 2), "a diagonal names both parts")
	AssertEqual("right_down", GestureDirectionClassify(2, 2, 1, 2), "the opposite one")
	AssertEqual("down", GestureDirectionClassify(0.1, 5, 1, 2), "a straight swipe names one")
	AssertEqual("left", GestureDirectionName("horiz", 0, 3), "no horizontal travel reads as left")
	AssertEqual("up", GestureDirectionName("vert", 3, 0), "no vertical travel reads as up")
	AssertEqual("right", GestureDirectionName("horiz", 0.5, -9), "rightward")
	AssertEqual("down", GestureDirectionName("vert", -9, 0.5), "downward")
}
Test("gesture direction: each minimum is reached, not exceeded", _GDB_Minimums)

_GDB_Refusals() {
	_GDB_Refused(() => GestureDirectionDecidedAxis("1", 1, 1, 2), "TypeError", "numeric dx and dy", "a text dx")
	_GDB_Refused(() => GestureDirectionDecidedAxis(1, "1", 1, 2), "TypeError", "numeric dx and dy", "a text dy")
	_GDB_Refused(() => GestureDirectionDecidedAxis(1, 1, 0, 2), "ValueError", "swipe minimum must be", "a zero minimum")
	_GDB_Refused(() => GestureDirectionDecidedAxis(1, 1, -1, 2), "ValueError", "swipe minimum must be", "a negative minimum")
	_GDB_Refused(() => GestureDirectionDecidedAxis(1, 1, "a", 2), "ValueError", "swipe minimum must be", "a text minimum")
	AssertEqual("diag", GestureDirectionDecidedAxis(1, 1, 0.5, 0.5), "a minimum under one millimeter is one")
	_GDB_Refused(() => GestureDirectionDecidedAxis(1, 1, 2, 1.9), "ValueError", "diagonal minimum", "a smaller diagonal")
	_GDB_Refused(() => GestureDirectionDecidedAxis(1, 1, 2, "a"), "ValueError", "diagonal minimum", "a text diagonal")
	_GDB_Refused(() => GestureDirectionDominant("1", 1), "TypeError", "numeric dx and dy", "dominant of a text dx")
	_GDB_Refused(() => GestureDirectionDominant(1, "1"), "TypeError", "numeric dx and dy", "dominant of a text dy")
	AssertEqual("down", GestureDirectionDominant(1, 2), "the longer axis wins")
	AssertEqual("right", GestureDirectionDominant(2, -1), "horizontal when longer")
	AssertEqual("down", GestureDirectionDominant(-1, 2), "by length, not by sign")
	AssertEqual("left", GestureDirectionDominant(-2, 1), "by length, not by sign, leftward")
	for _, Bad in ["HORIZ", "Vert", "DIAG", ""]
		_GDB_Refused(GestureDirectionName.Bind(Bad, 1, 1), "ValueError", "Unknown swipe axis", "axis [" . Bad . "]")
	for _, Bad in ["RIGHT", "Down", "sideways", ""]
		_GDB_Refused(GestureDirectionAlong.Bind(Bad, 1, 1), "ValueError", "Unknown swipe direction", "direction [" . Bad . "]")
}
Test("gesture direction: every input the shared rule refuses is refused", _GDB_Refusals)

_GDB_Along() {
	Half := 1 / Sqrt(2)
	for _, Row in [["right", 3], ["left", 3], ["down", 8], ["up", 8], ["right_down", 11 * Half],
		["left_up", 11 * Half], ["right_up", -5 * Half], ["left_down", -5 * Half]]
		_GDB_Near(Row[2], GestureDirectionAlong(Row[1], 3, 8), Row[1])
}
Test("gesture direction: travel is projected on the direction's own axis", _GDB_Along)

_GDB_RegistryMinimums() {
	Full := Map("swipe_minimum_mm", 2, "pair_swipe_minimum_mm", 3.0, "pair_diagonal_minimum_mm", 5.0)
	GestureDirectionMinimumsMm(4, Full, &Minimum, &Diagonal)
	AssertEqual(2, Minimum, "four fingers")
	AssertEqual(2 * GestureDirectionDiagonalFactor(), Diagonal, "four fingers' diagonal")
	_GDB_Refused((*) => GestureDirectionMinimumsMm(1, Full, &A, &B), "ValueError", "two fingers", "one finger")
	_GDB_Refused((*) => GestureDirectionMinimumsMm(2.5, Full, &A, &B), "ValueError", "two fingers", "half a finger")
	_GDB_Refused((*) => GestureDirectionMinimumsMm("3", Full, &A, &B), "ValueError", "two fingers", "a text count")
	_GDB_Refused((*) => GestureDirectionMinimumsMm(3, [], &A, &B), "TypeError", "timings registry", "no registry")
	for _, Key in ["swipe_minimum_mm", "pair_swipe_minimum_mm", "pair_diagonal_minimum_mm"] {
		for _, Bad in [0, -1, "2"] {
			Registry := Full.Clone()
			Registry[Key] := Bad
			_GDB_Refused(GestureDirectionMinimumsMm.Bind(3, Registry, &A, &B), "ValueError", "The timings registry has no " . Key . ".", Key . " = " . Bad)
		}
		Registry := Full.Clone()
		Registry.Delete(Key)
		_GDB_Refused(GestureDirectionMinimumsMm.Bind(3, Registry, &A, &B), "ValueError", "The timings registry has no " . Key . ".", Key . " missing")
		Small := Full.Clone()
		Small[Key] := 0.5
		GestureDirectionMinimumsMm(3, Small, &Minimum, &Diagonal)
		AssertEqual(Small["swipe_minimum_mm"], Minimum, Key . " under one millimeter is accepted")
	}
}
Test("gesture direction: the swipe minimums refuse a registry without them", _GDB_RegistryMinimums)





; =============================
; =============================
; ======= 2/ Step rule ========
; =============================
; =============================

_GDB_Steps() {
	AssertEqual(0, GestureIncrementalSteps(0, 10), "no travel earns nothing")
	First := GestureIncrementalFirstStep()
	AssertEqual(0, GestureIncrementalSteps(First - 0.001, 10), "under the first step")
	AssertEqual(1, GestureIncrementalSteps(First, 10), "at the first step")
	AssertEqual(2, GestureIncrementalSteps(First + 10, 10), "one more step")
	AssertEqual(0, GestureIncrementalSteps(0.4, 0.5), "a step under the first step is the first")
	AssertEqual(1, GestureIncrementalSteps(0.5, 0.5), "and fires at itself")
	_GDB_Refused(() => GestureIncrementalSteps(-0.1, 10), "ValueError", "distance", "a negative distance")
	_GDB_Refused(() => GestureIncrementalSteps(5, 0), "ValueError", "step", "a zero step")
	_GDB_Refused(() => GestureIncrementalSteps(5, -1), "ValueError", "step", "a negative step")
	_GDB_Refused(() => GestureIncrementalSteps(1.0e308, 1.0e-320), "ValueError", "count", "an endless count")
	AssertEqual(5, GestureIncrementalReverseMin(10, 1), "half the step")
	AssertEqual(1, GestureIncrementalReverseMin(1, 1), "never under the floor")
	AssertTrue(GestureIncrementalIsFinite(-3.5), "a negative number is finite")
	AssertFalse(GestureIncrementalIsFinite("3"), "a text is not a number")
}
Test("gesture direction: the step rule at its edges", _GDB_Steps)

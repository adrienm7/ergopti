; tests/unit/gestures/engine/test_incremental_direction_matrix.ahk

; ==============================================================================
; MODULE: Regression — an incremental swipe steps by its direction's distance
;         (incremental-step-by-direction, Windows)
; DESCRIPTION:
; The macOS and Linux matrix replayed through the Windows tracker
; (gestures/engine/incremental_tracker.ahk) with the manifest's shipped steps:
; a short or normal swipe runs one action, a long sweep three, jitter none, and
; drift back after the sweep adds nothing.
;
; WHAT WINDOWS CAN READ: the Precision Touchpad settings route three- and
; four-finger swipes only, and have no diagonal; the two- and five-finger and
; diagonal slots are not Windows slots (manifest platforms without "ahk",
; reason platform_reason.windows_touchpad_slots_are_three_and_four_fingers),
; and the tracker hands a diagonal to its dominant straight slot (SlotOf).
;
; ROOT CAUSES ENCODED:
; 1. Every slot stepped 3.5 mm; the shipped steps are now each direction
;    family's, 25 mm horizontal and 20 vertical.
; 2. The first action waited for 3.5 mm; it fires at the swipe minimum.
; 3. A reversal needed half the first step; it needs half the slot's step.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Tracker harness =======
; ==================================
; ==================================

_GIM_Vectors() => Map("left", [-1, 0], "right", [1, 0], "up", [0, -1], "down", [0, 1])
_GIM_Opposite() => Map("left", "right", "right", "left", "up", "down", "down", "up")
_GIM_Perpendicular() => Map("left", "up", "right", "down", "up", "left", "down", "right")

; Plays legs of travel through a tracker whose bound slots run incremental at
; their manifest step, half a millimetre a frame on a pad of one unit per mm.
; @param Fingers {Integer} Finger count.
; @param Bound {Map} The slots that run incremental.
; @param Legs {Array} Arrays of [direction, millimetres].
; @returns {Map} slot -> actions fired.
_GIM_Play(Fingers, Bound, Legs) {
	Counts := Map()
	Fire(Slot, FireFingers, Direction, Count) {
		if !Bound.Has(Slot)
			return 0
		Counts[Slot] := (Counts.Has(Slot) ? Counts[Slot] : 0) + Count
		return Count
	}
	Minimums := Map()
	for Key in ["swipe_minimum_mm", "pair_swipe_minimum_mm", "pair_diagonal_minimum_mm"]
		Minimums[Key] := TimingsGetNumber("gestures", Key)
	Tracker := GestureIncrementalTracker(Map("units_x", 1, "units_y", 1, "minimums", Minimums,
		"mode_of", (Slot) => Bound.Has(Slot) ? "incremental" : "x1",
		"step_of", (Slot) => ManifestDefaultFor(ConfigKey.GESTURES_SENSITIVITIES . "." . Slot),
		"slot_of", (Slot, SlotFingers, Direction, Dominant) => {slot: Slot, direction: Direction},
		"fire", Fire))
	X := 0, Y := 0
	Vectors := _GIM_Vectors()
	for Leg in Legs {
		Vector := Vectors[Leg[1]], Remaining := Leg[2]
		while (Remaining > 0) {
			Part := Min(0.5, Remaining)
			X += Vector[1] * Part, Y += Vector[2] * Part, Remaining -= Part
			Tracker.Update({fingers: Fingers, dx: X, dy: Y})
		}
	}
	Tracker.Finish()
	return Counts
}

; One cell of the matrix: a swipe kind on a finger count and direction.
_GIM_Case(Fingers, Direction, Kind) {
	Opposite := _GIM_Opposite()[Direction]
	Slot := Format("swipe_{1}_{2}", Fingers, Direction)
	Back := Format("swipe_{1}_{2}", Fingers, Opposite)
	Bound := Map(Slot, true, Back, true)
	; 60 mm at a 25 mm step fires at 1.5, 26.5 and 51.5; 50 mm at 20 at 1.5,
	; 21.5 and 41.5.
	Long := (Direction = "up" || Direction = "down") ? 50 : 60
	switch Kind {
		case "short":
			Legs := [[Direction, 2.5]], Want := 1
		case "normal":
			Legs := [[Direction, 15]], Want := 1
		case "long":
			Legs := [[Direction, Long]], Want := 3
		case "jitter":
			Legs := [[Direction, 0.5], [Opposite, 1.0], [Direction, 0.5]], Want := 0
		case "drift":
			Legs := [[Direction, Long], [Opposite, 8]], Want := 3
		case "perpendicular":
			Bound := Map(Slot, true), Legs := [[_GIM_Perpendicular()[Direction], 30]], Want := 0
	}
	Counts := _GIM_Play(Fingers, Bound, Legs)
	Label := Format("{1} fingers {2} {3}", Fingers, Direction, Kind)
	AssertEqual(Want, Counts.Has(Slot) ? Counts[Slot] : 0, Label)
	AssertEqual(0, Counts.Has(Back) ? Counts[Back] : 0, Label . ": nothing in the opposite direction")
}





; =======================================
; =======================================
; ======= 2/ The direction matrix =======
; =======================================
; =======================================

_GIM_Describe() {
	Kinds := Map("short", "a short swipe runs one action", "normal", "a normal 15 mm swipe runs one action",
		"long", "a long sweep runs three actions", "jitter", "jitter runs nothing",
		"drift", "drift back after a long sweep adds nothing", "perpendicular", "a perpendicular swipe runs nothing")
	for Fingers in [3, 4] {
		for Direction in ["left", "right", "up", "down"] {
			for Kind in ["short", "normal", "long", "jitter", "drift", "perpendicular"]
				Test(Format("incremental matrix: {1} fingers {2}: {3} (incremental-step-by-direction)",
					Fingers, Direction, Kinds[Kind]), _GIM_Case.Bind(Fingers, Direction, Kind))
		}
	}
}
_GIM_Describe()

; core/ui/engine/caret_geometry.ahk

; ==============================================================================
; MODULE: Caret Geometry
; DESCRIPTION:
; The Windows port of _shared/core/ui/data/tooltip/caret.js: one caret
; rectangle out of what MSAA or UI Automation answered, its plausibility, and
; the per-process order in which the tooltip asks its caret sources.
;
; FEATURES & RATIONALE:
; 1. Pure: no Win32 or COM call, so the disposable UIA worker and the resident
;    driver share it, and tests/meta/corpus/test_corpus_tooltip_caret.ahk
;    replays _shared/tests/corpus/tooltip/caret_vectors.json against it.
; 2. A collapsed caret range has no width, and Chromium, Electron and Word
;    answer its bounding rectangles with nothing or a zero-height box. The
;    previous character's right edge, or the next one's left edge, stands in;
;    the caller drops a previous character that is a line break.
; 3. An implausible rectangle (taller than a caret, at the bare origin, outside
;    the focused window) falls through to the next source, never placing the
;    tooltip in the wrong place silently.
; ==============================================================================

#Requires AutoHotkey v2.0+




; ===============================================
; ===============================================
; ======= 1/ Rectangles =========================
; ===============================================
; ===============================================

/**
 * Whether a box can locate a caret: four numbers, a positive height, a
 * non-negative width, and not the all-zero origin providers answer for "unknown".
 * @param {Object} Box - { X, Y, W, H }, or 0.
 * @returns {Boolean}
 */
CaretGeomIsUsableBox(Box) {
	if !IsObject(Box)
		return false
	for Name in ["X", "Y", "W", "H"] {
		if !Box.HasOwnProp(Name) || !IsNumber(Box.%Name%)
			return false
	}
	if (Box.H <= 0 || Box.W < 0)
		return false
	return !(Box.X = 0 && Box.Y = 0)
}

/**
 * The caret rectangle from the collapsed range's box and its neighbours'.
 * @param {Object} Caret - Box of the collapsed range, or 0.
 * @param {Object} Previous - Box of the character before, or 0 (a line break).
 * @param {Object} Next - Box of the character after, or 0.
 * @returns {Object} { X, Y, W: 0, H, From }, or 0.
 */
CaretGeomRectFromBoxes(Caret, Previous, Next) {
	if CaretGeomIsUsableBox(Caret)
		return { X: Caret.X, Y: Caret.Y, W: 0, H: Caret.H, From: "caret" }
	if CaretGeomIsUsableBox(Previous)
		return { X: Previous.X + Previous.W, Y: Previous.Y, W: 0, H: Previous.H,
			From: "previous" }
	if CaretGeomIsUsableBox(Next)
		return { X: Next.X, Y: Next.Y, W: 0, H: Next.H, From: "next" }
	return 0
}

/**
 * Whether a caret rectangle may place the tooltip.
 * @param {Object} Rect - { X, Y, W, H }.
 * @param {Object} Frame - Focused window { X, Y, W, H }, or 0 when unknown.
 * @param {Number} MaxHeight - Shared max_caret_height, in the rect's units.
 * @returns {Boolean}
 */
CaretGeomIsPlausible(Rect, Frame, MaxHeight) {
	if !CaretGeomIsUsableBox(Rect) || Rect.H > MaxHeight
		return false
	if !IsObject(Frame)
		return true
	Slack := MaxHeight
	MidY := Rect.Y + Rect.H / 2
	return Rect.X >= Frame.X - Slack && Rect.X <= Frame.X + Frame.W + Slack
		&& MidY >= Frame.Y - Slack && MidY <= Frame.Y + Frame.H + Slack
}




/**
 * The caret rectangle in the coordinates the driver places windows in: the
 * Windows port of caretRectToDriver. MSAA and UI Automation answer physical
 * pixels to the worker, while this process is system DPI aware (AutoHotkey's
 * manifest): on a monitor of another scale than the primary one Windows gives
 * it scaled coordinates, and scales what it draws there back.
 * @param {Object} Rect - Physical { X, Y, W, H }.
 * @param {Array} Monitors - { Physical, Driver } rectangles of each monitor;
 *   empty when the two spaces are one.
 * @returns {Object} { X, Y, W, H } in driver units.
 */
CaretGeomToDriver(Rect, Monitors) {
	MidY := Rect.Y + Rect.H / 2
	Nearest := 0
	NearestDistance := 0
	for Monitor in Monitors {
		P := Monitor.Physical
		Distance := Max(P.X - Rect.X, 0, Rect.X - (P.X + P.W - 1))
			+ Max(P.Y - MidY, 0, MidY - (P.Y + P.H - 1))
		if (!IsObject(Nearest) || Distance < NearestDistance) {
			Nearest := Monitor
			NearestDistance := Distance
		}
	}
	if !IsObject(Nearest)
		return { X: Rect.X, Y: Rect.Y, W: Rect.W, H: Rect.H }
	P := Nearest.Physical
	D := Nearest.Driver
	ScaleX := D.W / P.W
	ScaleY := D.H / P.H
	return { X: D.X + (Rect.X - P.X) * ScaleX, Y: D.Y + (Rect.Y - P.Y) * ScaleY,
		W: Rect.W * ScaleX, H: Rect.H * ScaleY }
}




; ===============================================
; ===============================================
; ======= 2/ Source order =======================
; ===============================================
; ===============================================

/**
 * The sources in asking order: the remembered one first, then the default order.
 * @param {Array} Layers - Default order.
 * @param {String} Learned - Remembered source of the process, or "".
 * @returns {Array}
 */
CaretGeomOrderLayers(Layers, Learned) {
	Known := false
	for Layer in Layers {
		if (Learned != "" && Layer == Learned)
			Known := true
	}
	Ordered := []
	if Known
		Ordered.Push(Learned)
	for Layer in Layers {
		if !(Known && Layer == Learned)
			Ordered.Push(Layer)
	}
	return Ordered
}

/**
 * The remembered source, or "" once it is as old as the TTL.
 * @param {Object} Entry - { Layer, AtMs }, or 0.
 * @param {Number} NowMs - Monotonic now.
 * @param {Number} TtlMs - [tooltip] caret_layer_memory_ms.
 * @returns {String}
 */
CaretGeomLearnedLayer(Entry, NowMs, TtlMs) {
	if !IsObject(Entry) || !Entry.HasOwnProp("Layer") || !Entry.HasOwnProp("AtMs")
			|| !(Entry.Layer is String) || !IsNumber(Entry.AtMs)
		return ""
	Age := NowMs - Entry.AtMs
	return (Age >= 0 && Age < TtlMs) ? Entry.Layer : ""
}

; A bounded per-process memory of the caret source that last answered. Expired
; entries go on each write, so a long session keeps only the processes seen
; within the TTL.
class CaretGeomMemory {
	/**
	 * @param {Number} TtlMs - Lifetime of one entry; positive.
	 * @param {Func} ClockFn - Monotonic milliseconds.
	 */
	__New(TtlMs, ClockFn) {
		if !IsNumber(TtlMs) || TtlMs <= 0
			throw ValueError("CaretGeomMemory needs a positive TTL", -1, TtlMs)
		if !HasMethod(ClockFn, "Call")
			throw ValueError("CaretGeomMemory needs a clock", -1)
		this.TtlMs := TtlMs
		this.ClockFn := ClockFn
		this.Entries := Map()
	}

	; The source remembered for Key, or "" (an expired entry is dropped).
	Learned(Key) {
		Entry := (Key != "" && this.Entries.Has(Key)) ? this.Entries[Key] : 0
		Learned := CaretGeomLearnedLayer(Entry, this.ClockFn.Call(), this.TtlMs)
		if IsObject(Entry) && Learned == ""
			this.Entries.Delete(Key)
		return Learned
	}

	Order(Key, Layers) {
		return CaretGeomOrderLayers(Layers, this.Learned(Key))
	}

	Remember(Key, Layer) {
		if (Key == "")
			return
		Now := this.ClockFn.Call()
		Expired := []
		for Other, Entry in this.Entries {
			if CaretGeomLearnedLayer(Entry, Now, this.TtlMs) == ""
				Expired.Push(Other)
		}
		for Other in Expired
			this.Entries.Delete(Other)
		this.Entries[Key] := { Layer: Layer, AtMs: Now }
	}

	Forget(Key) {
		if this.Entries.Has(Key)
			this.Entries.Delete(Key)
	}
}

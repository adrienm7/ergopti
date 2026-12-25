; shortcuts/engine/sequences/release_chord.ahk

; ==============================================================================
; MODULE: Release Chord
; DESCRIPTION:
; Recognizes two modifier keys pressed together and let go quickly with nothing
; else in between (ADR 013). Port of
; _shared/shortcuts/engine/sequences/release_chord.lua; the shared corpus
; release_chord_vectors.json replays both.
;
; FEATURES & RATIONALE:
; 1. It only watches: both keys reach the application, so Ctrl+Shift+T stays
;    exactly what it was.
; 2. The gesture lasts from the first key-down until every key is up. It counts
;    when it held these two keys only, each once and each no longer than a lone
;    modifier tap.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ The recognizer =======
; =================================
; =================================

class ReleaseChord {
	/**
	 * @param {Array} Pairs The bound pairs, each [Key, Key].
	 * @param {Integer} PressMaxMs The longest press of each key.
	 */
	__New(Pairs, PressMaxMs) {
		if !(Pairs is Array)
			throw TypeError("release chord: the bound pairs are required", -1)
		if !(PressMaxMs is Integer) || PressMaxMs < 1
			throw ValueError("release chord: PressMaxMs must be positive", -1, PressMaxMs)
		this.Pairs := Pairs, this.PressMaxMs := PressMaxMs
		this.DownAt := Map(), this.Pressed := Map(), this.Count := 0, this.Clean := false
	}

	; A modifier key went down; a key no pair names still spoils a gesture.
	Down(Key, NowMs) {
		if this.DownAt.Count == 0
			this.Pressed := Map(), this.Count := 0, this.Clean := true
		this.DownAt[Key] := NowMs, this.Pressed[Key] := true
		this.Count += 1
	}

	/**
	 * A modifier key came up.
	 * @returns {Array|String} The bound pair this release completes, "" for none.
	 */
	Up(Key, NowMs) {
		if !this.DownAt.Has(Key)
			return ""
		if NowMs - this.DownAt.Delete(Key) > this.PressMaxMs
			this.Clean := false
		if this.DownAt.Count > 0 || !this.Clean || this.Count != 2
			return ""
		for Pair in this.Pairs {
			if this.Pressed.Has(Pair[1]) && this.Pressed.Has(Pair[2])
				return Pair
		}
		return ""
	}

	; Any other key went down, or a button or the wheel was used.
	Spoil() => this.Clean := false
}

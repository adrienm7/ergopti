; keyboard/engine/multi_tap.ahk

; ==============================================================================
; MODULE: Multi-Tap Counter
; DESCRIPTION:
; Counts how many times the same key, chord or lone modifier was tapped in a
; row, each tap within a window of the previous one: the one detector behind
; the double-tap shortcuts and the tap dance. Port of
; _shared/keyboard/engine/multi_tap.lua; the corpus
; _shared/tests/corpus/keyboard/multi_tap_vectors.json replays both.
;
; FEATURES & RATIONALE:
; 1. Pure and tick-free: every time is passed in, so a replay of a timed
;    stream decides exactly as the live keyboard does.
; 2. A run restarts at 1 for another id, after the window, after an interrupt
;    (fast typing) and after an auto-repeat (a held key is never a tap).
; 3. Fails fast on a window or maximum that is not a positive whole number.
; ==============================================================================

class MultiTapCounter {
	/**
	 * @param {Integer} WindowMs The longest gap between two taps of one run.
	 * @param {Integer} MaxCount The longest run; the next tap starts a new one.
	 */
	__New(WindowMs, MaxCount) {
		if !(WindowMs is Integer) || WindowMs < 1
			throw ValueError("multi_tap: WindowMs must be a positive whole number, got " . String(WindowMs), -1)
		if !(MaxCount is Integer) || MaxCount < 1
			throw ValueError("multi_tap: MaxCount must be a positive whole number, got " . String(MaxCount), -1)
		this.WindowMs := WindowMs
		this.MaxCount := MaxCount
		this.Id := ""
		this.Count := 0
		this.LastMs := ""
	}

	/**
	 * Records one tap.
	 * @param {String} Id The key, chord or modifier tapped.
	 * @param {Integer} NowMs The tap's time.
	 * @returns {Integer} 1 for a first tap, up to MaxCount.
	 */
	Tap(Id, NowMs) {
		if !(Id is String) || Id == ""
			throw ValueError("multi_tap: tap id required", -1)
		Continues := this.Id == Id && this.LastMs != ""
			&& NowMs - this.LastMs <= this.WindowMs && this.Count < this.MaxCount
		this.Count := Continues ? this.Count + 1 : 1
		this.Id := Id
		this.LastMs := NowMs
		return this.Count
	}

	/**
	 * The key of the current run came up: the window to the next tap runs from
	 * its release (the tap dance; a caller that counts a press once it is over
	 * has no use for it).
	 * @param {Integer} NowMs The release's time.
	 */
	Released(NowMs) {
		if this.Id != ""
			this.LastMs := NowMs
	}

	; Another key went down between two taps: the next tap is a first tap.
	Interrupt() {
		this.Id := ""
		this.Count := 0
		this.LastMs := ""
	}

	; The key auto-repeats: it is held, so the run it was part of ends.
	RepeatSeen(Id) {
		if this.Id == Id
			this.Interrupt()
	}

	/**
	 * Whether a further tap can still extend the current run.
	 * @param {Integer} NowMs The current time.
	 * @returns {Map} Map("id", Id or "", "count", Count, "deadline", Ms or "").
	 */
	Pending(NowMs) {
		if this.Id == "" || this.Count >= this.MaxCount
			return Map("id", "", "count", this.Count, "deadline", "")
		Deadline := this.LastMs + this.WindowMs
		if NowMs > Deadline
			return Map("id", "", "count", this.Count, "deadline", "")
		return Map("id", this.Id, "count", this.Count, "deadline", Deadline)
	}

	; Forgets the current run.
	Reset() {
		this.Interrupt()
	}
}

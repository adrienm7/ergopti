// packages/services/metrics/src/web/live_wpm.js

/**
 * ==============================================================================
 * MODULE: Live Typing Speed (Web)
 * DESCRIPTION:
 * The number the WPM readouts show while text appears: the browser port of
 * the speed part of the shared Lua tracker wpm/live_wpm.lua (its
 * record, retract and stats), which the Linux driver runs and macOS
 * transcribes. The burst visibility of that tracker (wpm/activity.lua) is the
 * widget's business and stays out.
 *
 * FEATURES & RATIONALE:
 * 1. Effective speed: every character that reaches the page counts, typed,
 *    expanded or generated; the characters a producer erased are taken back
 *    first, the newest at or before its time (MET-17, 2026-11-21).
 * 2. One formula: the speed is the metrics canon computeWpmFromEvents
 *    (metrics_wpm.js), handed in by the caller, over max(now - oldest stamp,
 *    min_duration_ms) and rounded half up, as the Lua tracker does.
 * 3. Zero after a pause: past idle_reset_ms without a character it reads 0.
 * 4. Pinned: the unit test replays
 *    _shared/tests/corpus/metrics/live_wpm_produced_text_vectors.json, the
 *    file the Linux and Windows suites replay.
 * 5. One clock, the caller's: every function takes `nowMs`.
 * ==============================================================================
 */

// ============================
// ======= 1/ Tracker =========
// ============================

/**
 * Throws unless a value is a whole, non-negative character count.
 * @param {unknown} count - The value.
 * @param {string} what - The caller, for the message.
 */
function requireCount(count, what) {
	if (!Number.isInteger(count) || count < 0)
		throw new Error(`live wpm: ${what} needs a whole character count, got ${count}`);
}

/**
 * A fresh live-speed tracker.
 * @param {{window_ms: number, min_duration_ms: number, idle_reset_ms: number}} opts
 *   - From the shared timings ([keystats] wpm_window_ms, wpm_min_duration_ms,
 *   wpm_idle_reset_ms).
 * @param {{computeWpmFromEvents: (typedChars: number, elapsedMs: number) => number}} wpm - The
 *   metrics canon (metrics_wpm.js METRICS_WPM).
 * @returns {{record: (count: number, nowMs: number) => void,
 *   retract: (count: number, nowMs: number) => void, wpm: (nowMs: number) => number,
 *   count: (nowMs: number) => number}} The tracker.
 * @throws {Error} On a missing timing or canon.
 */
export function createLiveWpm(opts, wpm) {
	if (!opts || typeof opts !== 'object') throw new Error('live wpm: the timings are required');
	for (const key of ['window_ms', 'min_duration_ms', 'idle_reset_ms'])
		if (typeof opts[key] !== 'number' || !(opts[key] > 0))
			throw new Error(`live wpm: ${key} must be a positive number`);
	if (!wpm || typeof wpm.computeWpmFromEvents !== 'function')
		throw new Error('live wpm: the metrics canon computeWpmFromEvents is required');
	const { window_ms: windowMs, min_duration_ms: minDurationMs, idle_reset_ms: idleResetMs } = opts;
	let stamps = [];
	let lastActiveMs = null;

	// Drops the stamps that left the window.
	const prune = (nowMs) => {
		let keepFrom = 0;
		while (keepFrom < stamps.length && nowMs - stamps[keepFrom] > windowMs) keepFrom++;
		if (keepFrom > 0) stamps = stamps.slice(keepFrom);
	};

	return Object.freeze({
		/**
		 * Counts `count` characters that reached the page at `nowMs`.
		 * @param {number} count - Characters.
		 * @param {number} nowMs - The caller's time.
		 */
		record(count, nowMs) {
			requireCount(count, 'record');
			if (count === 0) return;
			for (let i = 0; i < count; i++) stamps.push(nowMs);
			lastActiveMs = nowMs;
			prune(nowMs);
		},

		/**
		 * Takes back `count` characters a producer erased at `nowMs`: the
		 * newest stamps at or before that time leave the window.
		 * @param {number} count - Characters erased.
		 * @param {number} nowMs - The caller's time.
		 */
		retract(count, nowMs) {
			requireCount(count, 'retract');
			let left = count;
			for (let index = stamps.length - 1; left > 0 && index >= 0; index--) {
				if (stamps[index] <= nowMs) {
					stamps.splice(index, 1);
					left--;
				}
			}
		},

		/**
		 * The characters left in the window at `nowMs`.
		 * @param {number} nowMs - The caller's time.
		 * @returns {number} The count.
		 */
		count(nowMs) {
			prune(nowMs);
			return stamps.length;
		},

		/**
		 * The readout at `nowMs`: 0 when idle or with fewer than two characters.
		 * @param {number} nowMs - The caller's time.
		 * @returns {number} Whole words per minute.
		 */
		wpm(nowMs) {
			prune(nowMs);
			const idle = lastActiveMs === null || nowMs - lastActiveMs > idleResetMs;
			if (idle || stamps.length <= 1) return 0;
			const window = Math.max(nowMs - stamps[0], minDurationMs);
			return Math.floor(wpm.computeWpmFromEvents(stamps.length, window) + 0.5);
		}
	});
}

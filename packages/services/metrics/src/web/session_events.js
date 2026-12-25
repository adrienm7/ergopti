// packages/services/metrics/src/web/session_events.js

/**
 * ==============================================================================
 * MODULE: Typing Session Events (Web)
 * DESCRIPTION:
 * When a typing session starts and ends, and the short idle spans inside it:
 * the browser port of the shared Lua state machine
 * system/session_events.lua, which Linux runs and macOS and
 * Windows mirror. The web recorder drives it so a simulated session starts,
 * idles and ends exactly as a driver's would.
 *
 * FEATURES & RATIONALE:
 * 1. Same rules: a keystroke starts a session; any input keeps it alive and
 *    ends an idle span; after micro_idle_ms of silence a tick starts an idle
 *    span once; after session_timeout_ms the session ends, its duration from
 *    its first to its last input. Pointer input alone starts nothing.
 * 2. Pinned: the unit test replays the shared corpus
 *    _shared/tests/corpus/keystats/session_events_vectors.json, the file the
 *    Lua, Windows and macOS suites replay.
 * 3. One clock, the caller's: every function takes `nowMs`.
 * ==============================================================================
 */

// ============================
// ======= 1/ Constants =======
// ============================

/** The kinds events_session's CHECK constraint accepts, as the Lua module names them. */
export const SESSION_START = 'session_start';
export const SESSION_END = 'session_end';
export const IDLE_START = 'idle_start';
export const IDLE_END = 'idle_end';

// ============================
// ======= 2/ Tracker =========
// ============================

/**
 * Throws unless a value is a finite time in milliseconds.
 * @param {unknown} nowMs - The value.
 * @param {string} what - The caller, for the message.
 */
function requireTime(nowMs, what) {
	if (typeof nowMs !== 'number' || !Number.isFinite(nowMs))
		throw new Error(`session events: ${what} needs a time, got ${nowMs}`);
}

/** @typedef {{kind: string, duration_ms?: number}} SessionEvent */

/**
 * A fresh session tracker.
 * @param {{micro_idle_ms: number, session_timeout_ms: number}} opts - From the
 *   shared timings ([keystats] micro_idle_timeout_ms and session_timeout_ms).
 * @returns {{input: (nowMs: number, isKeystroke: boolean) => SessionEvent[],
 *   tick: (nowMs: number) => SessionEvent[], stop: () => SessionEvent[]}} Each call returns
 *   the events it produced, in order.
 * @throws {Error} On a missing or non-positive timing, or a timeout not above the idle one.
 */
export function createSessionTracker(opts) {
	if (!opts || typeof opts !== 'object')
		throw new Error('session events: the timings are required');
	for (const key of ['micro_idle_ms', 'session_timeout_ms'])
		if (typeof opts[key] !== 'number' || !(opts[key] > 0))
			throw new Error(`session events: ${key} must be a positive number`);
	if (opts.session_timeout_ms <= opts.micro_idle_ms)
		throw new Error('session events: the session timeout must exceed the idle timeout');
	const microIdleMs = opts.micro_idle_ms;
	const sessionTimeoutMs = opts.session_timeout_ms;
	let startedAt = null;
	let lastActive = null;
	let idle = false;

	const endSession = (events) => {
		events.push({ kind: SESSION_END, duration_ms: Math.max(0, lastActive - startedAt) });
		startedAt = null;
		lastActive = null;
		idle = false;
		return events;
	};

	return Object.freeze({
		/**
		 * Records one input.
		 * @param {number} nowMs - The caller's time.
		 * @param {boolean} isKeystroke - A key typed, as opposed to pointer activity.
		 * @returns {object[]} The events.
		 */
		input(nowMs, isKeystroke) {
			requireTime(nowMs, 'input');
			const events = [];
			if (startedAt !== null && nowMs - lastActive > sessionTimeoutMs) endSession(events);
			if (idle) {
				events.push({
					kind: IDLE_END,
					duration_ms: Math.max(0, nowMs - (lastActive + microIdleMs))
				});
				idle = false;
			}
			if (startedAt === null) {
				if (!isKeystroke) return events;
				startedAt = nowMs;
				events.push({ kind: SESSION_START });
			}
			lastActive = nowMs;
			return events;
		},

		/**
		 * Evaluates the silence since the last input.
		 * @param {number} nowMs - The caller's time.
		 * @returns {object[]} The events.
		 */
		tick(nowMs) {
			requireTime(nowMs, 'tick');
			const events = [];
			if (startedAt === null) return events;
			const silentMs = nowMs - lastActive;
			if (silentMs > sessionTimeoutMs) return endSession(events);
			if (!idle && silentMs > microIdleMs) {
				idle = true;
				events.push({ kind: IDLE_START });
			}
			return events;
		},

		/**
		 * Closes an open session, as at shutdown.
		 * @returns {object[]} The events.
		 */
		stop() {
			if (startedAt === null) return [];
			return endSession([]);
		}
	});
}

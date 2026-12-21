// packages/services/metrics/src/web/recorder.js

/**
 * ==============================================================================
 * MODULE: Web Typing Recorder
 * DESCRIPTION:
 * The metrics a driver captures, recorded on what a visitor typed in the
 * browser emulation: the page text and its character, bigram and trigram
 * tables for the layout analyser, per-key and per-finger counts, corrections,
 * hotstring and repeat-key savings, the live and the session typing speed and
 * the typing-session events. It is fed events with timestamps and holds no
 * clock, no DOM and no storage.
 *
 * FEATURES & RATIONALE:
 * 1. No second counter: the n-gram tables are the analyser's own
 *    ngramsFromText (analysis_engine.js) on the page text, handed in by the
 *    caller, so analyse(layout, recorder.ngrams()) reads exactly what the
 *    analyser reads on the same text.
 * 2. No second formula: every speed is the metrics canon computeWpmFromEvents
 *    (metrics_wpm.js), handed in by the caller.
 * 3. The drivers' rules: the live speed is live_wpm.js (port of
 *    live_wpm.lua), the session events session_events.js (port of
 *    session_events.lua); the session speed is a typing entry's (manual
 *    keystrokes over their inter-key delays, each capped at
 *    max_keystroke_delay_ms, as Linux keystats.lua and macOS log_manager.lua
 *    compute it), and a pause of max_keystroke_delay_ms or more cuts the n-gram
 *    chain as the shared walker.lua does. Every timing is the shared [keystats]
 *    canon (_generated/web/recorder_timings.js).
 * 4. Fingers from the board: a key's hand and finger come from the keyviz
 *    geometry the page draws, so the counts follow the board on screen.
 * 5. Fail fast: an unknown kind, a time that goes backwards, a missing
 *    dependency or timing throws.
 * ==============================================================================
 */

import { createLiveWpm } from './live_wpm.js';
import { createSessionTracker } from './session_events.js';

// ============================
// ======= 1/ Constants =======
// ============================

/** The event kinds the recorder accepts. */
export const EVENT_KINDS = Object.freeze(['char', 'backspace', 'hotstring', 'repeat']);

/** The [keystats] timings the recorder reads, all in milliseconds. */
export const REQUIRED_TIMINGS = Object.freeze([
	'wpm_window_ms',
	'wpm_min_duration_ms',
	'wpm_idle_reset_ms',
	'micro_idle_timeout_ms',
	'session_timeout_ms',
	'max_keystroke_delay_ms'
]);

// The kinds a physical key press makes; a hotstring is the driver's output.
const MANUAL_KINDS = new Set(['char', 'backspace', 'repeat']);

/** A text's code points, so an astral character counts once. */
const codePoints = (text) => Array.from(text);

// ============================
// ======= 2/ Helpers =========
// ============================

/**
 * Adds one n-gram table into another, key by key.
 * @param {object} into - The running table.
 * @param {object} table - The table added.
 */
function addTable(into, table) {
	for (const [gram, n] of Object.entries(table)) into[gram] = (into[gram] || 0) + n;
}

/**
 * The hand and finger of every code of a keyviz geometry.
 * @param {{keys: Array<{code?: string, hand?: string, finger?: string}>}} geometry - The board.
 * @returns {Map<string, string>} code → "hand.finger".
 * @throws {Error} On a geometry without keys.
 */
function fingerMap(geometry) {
	if (!geometry || !Array.isArray(geometry.keys))
		throw new Error('metrics recorder: a keyviz geometry with its keys is required');
	const out = new Map();
	for (const key of geometry.keys)
		if (typeof key.code === 'string' && key.hand && key.finger)
			out.set(key.code, `${key.hand}.${key.finger}`);
	return out;
}

// ============================
// ======= 3/ Recorder ========
// ============================

/**
 * A recorder for one simulated typing run.
 * @param {object} deps - What the recorder reuses.
 * @param {{computeWpmFromEvents: function(number, number): number}} deps.wpm - The
 *   metrics canon (metrics_wpm.js METRICS_WPM).
 * @param {function(string): object} deps.ngramsFromText - The analyser's counter
 *   (LAYOUT_ANALYSIS.ngramsFromText).
 * @param {object} deps.timings - The [keystats] timings (REQUIRED_TIMINGS;
 *   RECORDER_TIMINGS of _generated/web/recorder_timings.js).
 * @param {object} deps.geometry - The keyviz geometry the page draws.
 * @returns {object} record, tick, stop, text, ngrams, liveWpm, summary, sessionEvents.
 * @throws {Error} On a missing dependency or timing.
 */
export function createRecorder(deps) {
	if (!deps || typeof deps !== 'object')
		throw new Error('metrics recorder: dependencies are required');
	const { wpm, ngramsFromText, timings, geometry } = deps;
	if (!wpm || typeof wpm.computeWpmFromEvents !== 'function')
		throw new Error('metrics recorder: the metrics canon computeWpmFromEvents is required');
	if (typeof ngramsFromText !== 'function')
		throw new Error("metrics recorder: the analyser's ngramsFromText is required");
	if (!timings || typeof timings !== 'object')
		throw new Error('metrics recorder: the timings are required');
	for (const key of REQUIRED_TIMINGS)
		if (typeof timings[key] !== 'number' || !(timings[key] > 0))
			throw new Error(`metrics recorder: timing ${key} must be a positive number`);
	const fingerOf = fingerMap(geometry);
	const live = createLiveWpm(
		{
			window_ms: timings.wpm_window_ms,
			min_duration_ms: timings.wpm_min_duration_ms,
			idle_reset_ms: timings.wpm_idle_reset_ms
		},
		wpm
	);
	const session = createSessionTracker({
		micro_idle_ms: timings.micro_idle_timeout_ms,
		session_timeout_ms: timings.session_timeout_ms
	});
	const maxDelayMs = timings.max_keystroke_delay_ms;

	// The page text, cut where a pause broke the n-gram chain: each segment
	// is a list of code points; an erase may reach into an earlier segment.
	const segments = [[]];
	const sessionEvents = [];
	const perKey = {};
	const perFinger = {};
	const unplaced = {};
	const counts = { keystrokes: 0, backspaces: 0, erasedChars: 0, typedChars: 0 };
	const hotstrings = { uses: 0, chars: 0, erased: 0 };
	const repeats = { uses: 0, chars: 0 };
	let entryEvents = 0;
	let entryTimeMs = 0;
	let lastManualAt = null;
	let lastEntryAt = null;
	let lastAt = null;

	const logSession = (events, at) => {
		for (const event of events) sessionEvents.push({ ...event, at });
	};

	// Erases up to `count` characters from the end of the page text.
	const erase = (count) => {
		let left = count;
		for (let s = segments.length - 1; left > 0 && s >= 0; s--) {
			const taken = Math.min(left, segments[s].length);
			segments[s].length -= taken;
			left -= taken;
		}
		return count - left;
	};

	const append = (text) => {
		const points = codePoints(text);
		segments[segments.length - 1].push(...points);
		return points.length;
	};

	const countKey = (code) => {
		perKey[code] = (perKey[code] || 0) + 1;
		const finger = fingerOf.get(code);
		if (finger) perFinger[finger] = (perFinger[finger] || 0) + 1;
		else unplaced[code] = (unplaced[code] || 0) + 1;
	};

	/**
	 * Records one event.
	 * @param {{kind: string, at: number, code?: string|null, text?: string, deletes?: number}} event
	 *   - kind 'char' (a key that typed `text`, empty for a pending dead key),
	 *   'backspace' (erases one character), 'hotstring' (the driver's output
	 *   `text` after erasing `deletes` characters, its trigger) or 'repeat' (the
	 *   repeat key typing `text`); `code` is the physical KeyboardEvent.code of a
	 *   key press, `at` the caller's time in milliseconds.
	 * @throws {Error} On an unknown kind, a missing field or a time going back.
	 */
	function record(event) {
		if (!event || typeof event !== 'object')
			throw new Error('metrics recorder: an event is required');
		const { kind, at } = event;
		if (!EVENT_KINDS.includes(kind))
			throw new Error(`metrics recorder: unknown event kind ${kind}`);
		if (typeof at !== 'number' || !Number.isFinite(at))
			throw new Error(`metrics recorder: the ${kind} event needs its time`);
		if (lastAt !== null && at < lastAt)
			throw new Error(`metrics recorder: time went back from ${lastAt} to ${at}`);
		lastAt = at;
		if (kind !== 'backspace' && typeof event.text !== 'string')
			throw new Error(`metrics recorder: the ${kind} event needs its text`);
		const manual = MANUAL_KINDS.has(kind);
		if (manual && (typeof event.code !== 'string' || event.code === ''))
			throw new Error(`metrics recorder: the ${kind} event needs its physical code`);

		if (manual) {
			counts.keystrokes++;
			countKey(event.code);
			logSession(session.input(at, true), at);
			const gap = lastManualAt === null ? 0 : at - lastManualAt;
			// A long pause: the characters either side are no sequence (walker.lua).
			if (lastManualAt !== null && gap >= maxDelayMs && segments[segments.length - 1].length > 0)
				segments.push([]);
			lastManualAt = at;
			// A typing entry holds the keys that typed or erased text, each with
			// its delay since the previous one (a pending dead key is no entry).
			if (kind === 'backspace' || event.text !== '') {
				if (lastEntryAt !== null) entryTimeMs += Math.min(at - lastEntryAt, maxDelayMs);
				entryEvents++;
				lastEntryAt = at;
			}
		}

		if (kind === 'char' || kind === 'repeat') {
			const typed = append(event.text);
			counts.typedChars += typed;
			live.record(typed, at);
			if (kind === 'repeat') {
				repeats.uses++;
				repeats.chars += typed;
			}
		} else if (kind === 'backspace') {
			// A correction types nothing: no readout counts it (keystats.lua).
			counts.backspaces++;
			counts.erasedChars += erase(1);
		} else {
			const deletes = event.deletes;
			if (!Number.isInteger(deletes) || deletes < 0)
				throw new Error(
					'metrics recorder: a hotstring event needs the count of characters it erased'
				);
			erase(deletes);
			const produced = append(event.text);
			live.retract(deletes, at);
			live.record(produced, at);
			hotstrings.uses++;
			hotstrings.chars += produced;
			hotstrings.erased += deletes;
		}
	}

	/**
	 * Evaluates the silence at `at`, as a driver's idle watcher does.
	 * @param {number} at - The caller's time.
	 */
	function tick(at) {
		logSession(session.tick(at), at);
	}

	/** Closes an open session, as at shutdown. */
	function stop() {
		logSession(session.stop(), lastAt);
	}

	/**
	 * The text on the page.
	 * @returns {string} Every segment, joined.
	 */
	function text() {
		return segments.map((segment) => segment.join('')).join('');
	}

	/**
	 * The page text's n-gram tables in the analyser's shape (ngramsFromText),
	 * no n-gram spanning a pause that cut the chain.
	 * @returns {{chars: object, bigrams: object, trigrams: object, breaks: object}} Counts.
	 */
	function ngrams() {
		const out = {
			chars: {},
			bigrams: {},
			trigrams: {},
			breaks: { chars: {}, bigrams: {}, trigrams: {} }
		};
		for (const segment of segments) {
			if (segment.length === 0) continue;
			const table = ngramsFromText(segment.join(''));
			for (const field of ['chars', 'bigrams', 'trigrams']) {
				addTable(out[field], table[field]);
				addTable(out.breaks[field], table.breaks[field]);
			}
		}
		return out;
	}

	/**
	 * The live readout at `at` (live_wpm.lua's rule).
	 * @param {number} at - The caller's time.
	 * @returns {number} Whole words per minute.
	 */
	function liveWpm(at) {
		return live.wpm(at);
	}

	/**
	 * Every count recorded so far.
	 * @returns {object} keystrokes, typedChars, backspaces, erasedChars, perKey
	 *   (code → presses), perFinger ("hand.finger" → presses), unplaced (codes
	 *   the board does not draw → presses), hotstrings {uses, chars, erased,
	 *   savedChars}, repeats {uses, chars, savedKeystrokes} and wpm (the
	 *   session speed: entryEvents over entryTimeMs).
	 */
	function summary() {
		return {
			...counts,
			perKey: { ...perKey },
			perFinger: { ...perFinger },
			unplaced: { ...unplaced },
			// net_saved_chars of events_hotstring: the output less its trigger (keystats.lua).
			hotstrings: { ...hotstrings, savedChars: hotstrings.chars - hotstrings.erased },
			// One key press typed `chars` characters.
			repeats: { ...repeats, savedKeystrokes: repeats.chars - repeats.uses },
			entryEvents,
			entryTimeMs,
			wpm: wpm.computeWpmFromEvents(entryEvents, entryTimeMs)
		};
	}

	return Object.freeze({
		record,
		tick,
		stop,
		text,
		ngrams,
		liveWpm,
		summary,
		sessionEvents: () => sessionEvents.map((event) => ({ ...event }))
	});
}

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
 *    caller (page_text.js), so analyse(layout, recorder.ngrams()) reads
 *    exactly what the analyser reads on the same text.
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
import { createPageText } from './page_text.js';
import { createSessionTracker } from './session_events.js';

// ============================
// ======= 1/ Constants =======
// ============================

// The event kinds the recorder accepts.
const EVENT_KINDS = Object.freeze(['char', 'backspace', 'hotstring', 'repeat']);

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

// ============================
// ======= 2/ Helpers =========
// ============================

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

/**
 * Requires every dependency of a recorder.
 * @param {object} deps - createRecorder's argument.
 * @throws {Error} On a missing dependency or timing.
 */
function requireDependencies(deps) {
	if (!deps || typeof deps !== 'object')
		throw new Error('metrics recorder: dependencies are required');
	const { wpm, ngramsFromText, timings } = deps;
	if (!wpm || typeof wpm.computeWpmFromEvents !== 'function')
		throw new Error('metrics recorder: the metrics canon computeWpmFromEvents is required');
	if (typeof ngramsFromText !== 'function')
		throw new Error("metrics recorder: the analyser's ngramsFromText is required");
	if (!timings || typeof timings !== 'object')
		throw new Error('metrics recorder: the timings are required');
	for (const key of REQUIRED_TIMINGS)
		if (typeof timings[key] !== 'number' || !(timings[key] > 0))
			throw new Error(`metrics recorder: timing ${key} must be a positive number`);
}

/**
 * Requires a known kind and a time that does not go back.
 * @param {{kind: string, at: number}} event - The event.
 * @param {number|null} lastAt - The time of the event before it.
 * @throws {Error} On an unknown kind or a bad time.
 */
function requireMoment(event, lastAt) {
	if (!event || typeof event !== 'object')
		throw new Error('metrics recorder: an event is required');
	const { kind, at } = event;
	if (!EVENT_KINDS.includes(kind)) throw new Error(`metrics recorder: unknown event kind ${kind}`);
	if (typeof at !== 'number' || !Number.isFinite(at))
		throw new Error(`metrics recorder: the ${kind} event needs its time`);
	if (lastAt !== null && at < lastAt)
		throw new Error(`metrics recorder: time went back from ${lastAt} to ${at}`);
}

/**
 * Requires the fields the event's kind reads.
 * @param {{kind: string, code?: string|null, text?: string, deletes?: number}} event - The event.
 * @throws {Error} On a missing field.
 */
function requireFields({ kind, code, text, deletes }) {
	if (kind !== 'backspace' && typeof text !== 'string')
		throw new Error(`metrics recorder: the ${kind} event needs its text`);
	if (MANUAL_KINDS.has(kind) && (typeof code !== 'string' || code === ''))
		throw new Error(`metrics recorder: the ${kind} event needs its physical code`);
	if (kind === 'hotstring' && (!Number.isInteger(deletes) || deletes < 0))
		throw new Error('metrics recorder: a hotstring event needs the count of characters it erased');
}

// ============================
// ======= 3/ Key Presses =====
// ============================

/**
 * The counts of the physical keys pressed: per key, per finger of the board,
 * and the codes the board does not draw.
 * @param {object} geometry - The keyviz geometry the page draws.
 * @returns {{count: function(string): void, tables: function(): object}} The counter.
 * @throws {Error} On a geometry without keys.
 */
function createKeyCounts(geometry) {
	const fingerOf = fingerMap(geometry);
	const perKey = {};
	const perFinger = {};
	const unplaced = {};
	const add = (table, id) => {
		table[id] = (table[id] || 0) + 1;
	};
	return {
		count(code) {
			add(perKey, code);
			const finger = fingerOf.get(code);
			if (finger) add(perFinger, finger);
			else add(unplaced, code);
		},
		tables: () => ({
			perKey: { ...perKey },
			perFinger: { ...perFinger },
			unplaced: { ...unplaced }
		})
	};
}

/**
 * The typing entry the session speed reads: the keys that typed or erased
 * text, each with its delay since the previous one.
 * @param {number} maxDelayMs - The cap of each delay.
 * @returns {{add: function(number): void, events: number, timeMs: number}} The entry.
 */
function createTypingEntry(maxDelayMs) {
	let lastAt = null;
	const entry = {
		events: 0,
		timeMs: 0,
		add(at) {
			if (lastAt !== null) entry.timeMs += Math.min(at - lastAt, maxDelayMs);
			entry.events++;
			lastAt = at;
		}
	};
	return entry;
}

// ============================
// ======= 4/ Events ==========
// ============================

/**
 * @typedef {object} RecorderRun
 * @property {ReturnType<typeof createPageText>} page - The page text (page_text.js).
 * @property {ReturnType<typeof createLiveWpm>} live - The live speed (live_wpm.js).
 * @property {ReturnType<typeof createSessionTracker>} session - The session tracker (session_events.js).
 * @property {object[]} sessionEvents - The session events so far.
 * @property {object} keys - createKeyCounts().
 * @property {object} entry - createTypingEntry().
 * @property {{keystrokes: number, backspaces: number, erasedChars: number, typedChars: number}} counts
 * @property {{uses: number, chars: number, erased: number}} hotstrings
 * @property {{uses: number, chars: number}} repeats
 * @property {number} maxDelayMs - The pause that cuts the n-gram chain.
 * @property {number|null} lastManualAt - The time of the last key press.
 * @property {number|null} lastAt - The time of the last event.
 */

/** Stores the events the session tracker returned, with their time. */
function logSession(run, events, at) {
	for (const event of events) run.sessionEvents.push({ ...event, at });
}

/** Counts a physical key press, before what it typed. */
function pressKey(run, { kind, at, code, text }) {
	run.counts.keystrokes++;
	run.keys.count(code);
	logSession(run, run.session.input(at, true), at);
	// A long pause: the characters either side are no sequence (walker.lua).
	if (run.lastManualAt !== null && at - run.lastManualAt >= run.maxDelayMs) run.page.cut();
	run.lastManualAt = at;
	// A pending dead key is no entry.
	if (kind === 'backspace' || text !== '') run.entry.add(at);
}

/** Types the text of a key, and counts it. */
function typeText(run, { at, text }) {
	const typed = run.page.append(text);
	run.counts.typedChars += typed;
	run.live.record(typed, at);
	return typed;
}

// What each kind does to the page text and the counts.
const APPLY_KIND = Object.freeze({
	char: typeText,
	repeat(run, event) {
		run.repeats.uses++;
		run.repeats.chars += typeText(run, event);
	},
	// A correction types nothing: no readout counts it (keystats.lua).
	backspace(run) {
		run.counts.backspaces++;
		run.counts.erasedChars += run.page.erase(1);
	},
	hotstring(run, { at, text, deletes }) {
		run.page.erase(deletes);
		const produced = run.page.append(text);
		run.live.retract(deletes, at);
		run.live.record(produced, at);
		run.hotstrings.uses++;
		run.hotstrings.chars += produced;
		run.hotstrings.erased += deletes;
	}
});

/**
 * Records one event.
 * @param {RecorderRun} run - The recorder's state.
 * @param {{kind: string, at: number, code?: string|null, text?: string, deletes?: number}} event
 *   - kind 'char' (a key that typed `text`, empty for a pending dead key),
 *   'backspace' (erases one character), 'hotstring' (the driver's output
 *   `text` after erasing `deletes` characters, its trigger) or 'repeat' (the
 *   repeat key typing `text`); `code` is the physical KeyboardEvent.code of a
 *   key press, `at` the caller's time in milliseconds.
 * @throws {Error} On an unknown kind, a missing field or a time going back.
 */
function record(run, event) {
	requireMoment(event, run.lastAt);
	run.lastAt = event.at;
	requireFields(event);
	if (MANUAL_KINDS.has(event.kind)) pressKey(run, event);
	APPLY_KIND[event.kind](run, event);
}

/**
 * Every count recorded so far.
 * @param {RecorderRun} run - The recorder's state.
 * @param {{computeWpmFromEvents: (typedChars: number, elapsedMs: number) => number}} wpm - The metrics canon.
 * @returns {{keystrokes: number, typedChars: number, backspaces: number, erasedChars: number,
 *   perKey: Record<string, number>, perFinger: Record<string, number>,
 *   unplaced: Record<string, number>, wpm: number, entryEvents: number, entryTimeMs: number,
 *   hotstrings: {uses: number, chars: number, erased: number, savedChars: number},
 *   repeats: {uses: number, chars: number, savedKeystrokes: number}}} keystrokes, typedChars, backspaces, erasedChars, perKey
 *   (code → presses), perFinger ("hand.finger" → presses), unplaced (codes
 *   the board does not draw → presses), hotstrings {uses, chars, erased,
 *   savedChars}, repeats {uses, chars, savedKeystrokes} and wpm (the
 *   session speed: entryEvents over entryTimeMs).
 */
function summary({ counts, keys, hotstrings, repeats, entry }, wpm) {
	return {
		...counts,
		...keys.tables(),
		// net_saved_chars of events_hotstring: the output less its trigger (keystats.lua).
		hotstrings: { ...hotstrings, savedChars: hotstrings.chars - hotstrings.erased },
		// One key press typed `chars` characters.
		repeats: { ...repeats, savedKeystrokes: repeats.chars - repeats.uses },
		entryEvents: entry.events,
		entryTimeMs: entry.timeMs,
		wpm: wpm.computeWpmFromEvents(entry.events, entry.timeMs)
	};
}

// ============================
// ======= 5/ Recorder ========
// ============================

/**
 * A recorder for one simulated typing run.
 * @param {object} deps - What the recorder reuses.
 * @param {{computeWpmFromEvents: (typedChars: number, elapsedMs: number) => number}} deps.wpm - The
 *   metrics canon (metrics_wpm.js METRICS_WPM).
 * @param {(text: string) => object} deps.ngramsFromText - The analyser's counter
 *   (LAYOUT_ANALYSIS.ngramsFromText).
 * @param {object} deps.timings - The [keystats] timings (REQUIRED_TIMINGS;
 *   RECORDER_TIMINGS of _generated/web/recorder_timings.js).
 * @param {object} deps.geometry - The keyviz geometry the page draws.
 * @returns The recorder: record, tick, stop, text, ngrams, liveWpm, summary, sessionEvents.
 * @throws {Error} On a missing dependency or timing.
 */
export function createRecorder(deps) {
	requireDependencies(deps);
	const { wpm, ngramsFromText, timings, geometry } = deps;
	/** @type {RecorderRun} */
	const run = {
		page: createPageText(ngramsFromText),
		keys: createKeyCounts(geometry),
		live: createLiveWpm(
			{
				window_ms: timings.wpm_window_ms,
				min_duration_ms: timings.wpm_min_duration_ms,
				idle_reset_ms: timings.wpm_idle_reset_ms
			},
			wpm
		),
		session: createSessionTracker({
			micro_idle_ms: timings.micro_idle_timeout_ms,
			session_timeout_ms: timings.session_timeout_ms
		}),
		sessionEvents: [],
		entry: createTypingEntry(timings.max_keystroke_delay_ms),
		counts: { keystrokes: 0, backspaces: 0, erasedChars: 0, typedChars: 0 },
		hotstrings: { uses: 0, chars: 0, erased: 0 },
		repeats: { uses: 0, chars: 0 },
		maxDelayMs: timings.max_keystroke_delay_ms,
		lastManualAt: null,
		lastAt: null
	};
	return Object.freeze({
		/**
		 * Records one event.
		 * @param {{kind: string, at: number, code?: string|null, text?: string, deletes?: number}} event
		 * @returns {void}
		 */
		record: (event) => record(run, event),
		/** Evaluates the silence at `at`, as a driver's idle watcher does. @param {number} at */
		tick: (at) => logSession(run, run.session.tick(at), at),
		/** Closes an open session, as at shutdown. */
		stop: () => logSession(run, run.session.stop(), run.lastAt),
		/** The text on the page. @returns {string} */
		text: run.page.text,
		/** The page text's n-gram tables in the analyser's shape (page_text.js). @returns {object} */
		ngrams: run.page.ngrams,
		/** The live readout at `at` (live_wpm.lua's rule). @param {number} at @returns {number} Whole words per minute. */
		liveWpm: (at) => run.live.wpm(at),
		/** Every count so far. @returns {ReturnType<typeof summary>} */
		summary: () => summary(run, wpm),
		/** A copy of the session events so far. @returns {object[]} */
		sessionEvents: () => run.sessionEvents.map((event) => ({ ...event }))
	});
}

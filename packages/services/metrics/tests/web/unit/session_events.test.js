// packages/services/metrics/tests/web/unit/session_events.test.js

/**
 * The web session tracker replays the shared session vectors the Lua,
 * Windows and macOS suites replay, and the recorder logs the same events for
 * the keystroke-only cases. The corpus timings are the shared canon's.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createSessionTracker } from '../../../src/web/session_events.js';
import { createRecorder } from '../../../src/web/recorder.js';
import { RECORDER_TIMINGS } from '../../../_generated/web/recorder_timings.js';
import { corpus, keystatsTimings, loadWpmCanon } from './fixtures.js';

const VECTORS = corpus('keystats', 'session_events_vectors.json');
const TIMINGS = keystatsTimings();
const WPM = loadWpmCanon();

test('the corpus timings are the shared canon', () => {
	assert.equal(VECTORS.timings.micro_idle_ms, TIMINGS.micro_idle_timeout_ms);
	assert.equal(VECTORS.timings.session_timeout_ms, TIMINGS.session_timeout_ms);
	assert.ok(VECTORS.cases.length >= 5, 'the corpus has its cases');
});

for (const vector of VECTORS.cases) {
	test(`session tracker: ${vector.id}`, () => {
		const tracker = createSessionTracker({
			micro_idle_ms: TIMINGS.micro_idle_timeout_ms,
			session_timeout_ms: TIMINGS.session_timeout_ms
		});
		for (const [index, step] of vector.steps.entries()) {
			const events =
				step.op === 'input'
					? tracker.input(step.at, step.keystroke)
					: step.op === 'tick'
						? tracker.tick(step.at)
						: tracker.stop();
			assert.deepEqual(events, step.expected, `step ${index + 1} (${step.op})`);
		}
	});

	// The recorder sees key presses only; a pointer step has no event to feed it.
	if (vector.steps.some((step) => step.op === 'input' && !step.keystroke)) continue;
	test(`recorder: ${vector.id}`, () => {
		const recorder = createRecorder({
			wpm: WPM,
			ngramsFromText: () => ({}),
			timings: RECORDER_TIMINGS,
			geometry: { keys: [] }
		});
		const expected = [];
		for (const step of vector.steps) {
			if (step.op === 'input')
				recorder.record({ kind: 'char', code: 'KeyA', text: 'a', at: step.at });
			else if (step.op === 'tick') recorder.tick(step.at);
			else recorder.stop();
			expected.push(...step.expected);
		}
		assert.deepEqual(
			recorder.sessionEvents().map(({ at, ...event }) => event),
			expected
		);
	});
}

test('the tracker refuses bad timings and times', () => {
	assert.throws(() => createSessionTracker({ micro_idle_ms: 10, session_timeout_ms: 5 }), /exceed/);
	assert.throws(
		() => createSessionTracker({ micro_idle_ms: 0, session_timeout_ms: 5 }),
		/micro_idle_ms/
	);
	const tracker = createSessionTracker({ micro_idle_ms: 1, session_timeout_ms: 2 });
	assert.throws(() => tracker.input(Number.NaN, true), /needs a time/);
});

const short = () => createSessionTracker({ micro_idle_ms: 100, session_timeout_ms: 1000 });

test('the tracker names what it refuses', () => {
	for (const bad of [undefined, null, 5])
		assert.throws(() => createSessionTracker(bad), /the timings are required/);
	assert.throws(
		() => createSessionTracker({ micro_idle_ms: 5, session_timeout_ms: 5 }),
		/must exceed/
	);
	assert.throws(() => short().input(Infinity, true), /input needs a time/);
	assert.throws(() => short().tick(Number.NaN), /tick needs a time/);
});

test('a session holds up to its timeout exactly', () => {
	const tracker = short();
	tracker.input(5000, true);
	assert.deepEqual(tracker.input(6000, true), []);
	assert.deepEqual(tracker.tick(7000), [{ kind: 'idle_start' }]);
});

test('an idle span ends once, with its own length', () => {
	const tracker = short();
	tracker.input(0, true);
	tracker.tick(100.5);
	assert.deepEqual(tracker.input(100.5, false), [{ kind: 'idle_end', duration_ms: 0.5 }]);
	assert.deepEqual(tracker.input(101, true), []);
});

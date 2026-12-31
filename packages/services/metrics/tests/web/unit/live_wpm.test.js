// packages/services/metrics/tests/web/unit/live_wpm.test.js

/**
 * The live readout of the web recorder replays the shared produced-text
 * vectors (MET-17) the Linux and Windows suites replay, on the tracker and
 * through the recorder, under the shared [keystats] timings.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createLiveWpm } from '../../../src/web/live_wpm.js';
import { createRecorder } from '../../../src/web/recorder.js';
import { RECORDER_TIMINGS } from '../../../_generated/web/recorder_timings.js';
import { corpus, keystatsTimings, loadWpmCanon } from './fixtures.js';

const WPM = loadWpmCanon();
const TIMINGS = keystatsTimings();
const VECTORS = corpus('metrics', 'live_wpm_produced_text_vectors.json');
const GEOMETRY = { keys: [{ code: 'KeyA', hand: 'left', finger: 'pinky' }] };

const tracker = () =>
	createLiveWpm(
		{
			window_ms: TIMINGS.wpm_window_ms,
			min_duration_ms: TIMINGS.wpm_min_duration_ms,
			idle_reset_ms: TIMINGS.wpm_idle_reset_ms
		},
		WPM
	);

test('the produced-text vectors are read', () => {
	assert.ok(VECTORS.cases.length >= 4, 'the corpus has its cases');
});

for (const vector of VECTORS.cases) {
	test(`live tracker: ${vector.id}`, () => {
		const live = tracker();
		for (const step of vector.steps) {
			if (step.typed) live.record(step.typed, step.at);
			else {
				live.retract(step.deletes, step.at);
				live.record(step.produced, step.at);
			}
		}
		assert.equal(live.count(vector.read_at), vector.count);
		assert.equal(live.wpm(vector.read_at), vector.wpm);
	});

	test(`recorder: ${vector.id}`, () => {
		const recorder = createRecorder({
			wpm: WPM,
			ngramsFromText: () => ({}),
			timings: RECORDER_TIMINGS,
			geometry: GEOMETRY
		});
		for (const step of vector.steps) {
			if (step.typed)
				for (let i = 0; i < step.typed; i++)
					recorder.record({ kind: 'char', code: 'KeyA', text: 'a', at: step.at });
			else
				recorder.record({
					kind: 'hotstring',
					code: null,
					text: 'x'.repeat(step.produced),
					deletes: step.deletes,
					at: step.at
				});
		}
		assert.equal(recorder.liveWpm(vector.read_at), vector.wpm);
	});
}

test('the readout reads 0 after the idle reset and ignores a correction', () => {
	const recorder = createRecorder({
		wpm: WPM,
		ngramsFromText: () => ({}),
		timings: RECORDER_TIMINGS,
		geometry: GEOMETRY
	});
	recorder.record({ kind: 'char', code: 'KeyA', text: 'a', at: 0 });
	recorder.record({ kind: 'char', code: 'KeyA', text: 'a', at: 100 });
	const before = recorder.liveWpm(200);
	assert.ok(before > 0, 'two characters read a speed');
	recorder.record({ kind: 'backspace', code: 'Backspace', at: 150 });
	assert.equal(recorder.liveWpm(200), before, 'a held Backspace is no burst of typing');
	assert.equal(recorder.liveWpm(100 + RECORDER_TIMINGS.wpm_idle_reset_ms + 1), 0);
});

test('the tracker refuses missing timings, canon and counts', () => {
	assert.throws(() => createLiveWpm({}, WPM), /window_ms/);
	assert.throws(
		() => createLiveWpm({ window_ms: 1, min_duration_ms: 1, idle_reset_ms: 1 }, {}),
		/computeWpmFromEvents/
	);
	assert.throws(() => tracker().record(1.5, 0), /whole character count/);
});

// Round timings, so every bound below is a plain number.
const ROUND = { window_ms: 10000, min_duration_ms: 1000, idle_reset_ms: 5000 };
const round = (overrides = {}) => createLiveWpm({ ...ROUND, ...overrides }, WPM);

test('the tracker refuses timings that are no positive numbers', () => {
	for (const bad of [undefined, null, 5])
		assert.throws(() => createLiveWpm(bad, WPM), /the timings are required/);
	assert.throws(() => round({ window_ms: '10' }), /window_ms must be a positive number/);
	assert.throws(() => round({ idle_reset_ms: 0 }), /idle_reset_ms must be a positive number/);
	assert.throws(() => round().record(-1, 0), /record needs a whole character count/);
	assert.throws(() => round().retract(1.5, 0), /retract needs a whole character count/);
});

test('a character leaves the count once the window has passed it', () => {
	const live = round();
	live.record(1, 0);
	assert.equal(live.count(10000), 1, 'still inside at the window exactly');
	assert.equal(live.count(10001), 0);
	live.record(1, 20000);
	live.record(1, 21000);
	assert.equal(live.count(30500), 1, 'only the older one has left');
});

test('a character that left the window stays out, even for a time before', () => {
	const live = round();
	live.record(1, 0);
	live.record(1, 10001);
	assert.equal(live.count(5000), 1);
});

test('a retraction takes back only characters already typed at its time', () => {
	const live = round();
	live.record(1, 10);
	live.record(1, 20);
	live.retract(1, 5);
	assert.equal(live.count(30), 2);
	live.retract(1, 10);
	assert.equal(live.count(30), 1, 'the later character stays');
});

test('the readout is measured from the oldest character in the window', () => {
	const live = round();
	live.record(1, 1000);
	assert.equal(live.wpm(1001), 0, 'one character is no speed');
	live.record(1, 3000);
	assert.equal(live.wpm(6000), 5, '2 characters over 5 s');
	live.record(0, 8001);
	assert.equal(live.wpm(8000), 3, 'idle only past the reset');
	assert.equal(live.wpm(8001), 0, 'an empty record is no activity');
});

test('the readout forgets the characters outside the window before it reads', () => {
	const live = round({ idle_reset_ms: 60000 });
	live.record(2, 0);
	assert.equal(live.wpm(10001), 0);
});

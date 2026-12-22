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

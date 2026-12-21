// packages/services/metrics/tests/web/unit/recorder.test.js

/**
 * The web recorder: its timings are the shared [keystats] canon (and the
 * generated projection is fresh), its session speed replays the shared WPM
 * vectors through the metrics canon, and its key, finger, correction,
 * hotstring and repeat counts follow the drivers' rules.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { getGeometry } from '../../../../../layout/keyviz/src/common/index.js';
import { createRecorder, REQUIRED_TIMINGS } from '../../../src/web/recorder.js';
import { RECORDER_TIMINGS } from '../../../_generated/web/recorder_timings.js';
import { corpus, keystatsTimings, loadWpmCanon, timingsGenerator } from './fixtures.js';

const WPM = loadWpmCanon();
const ISO = getGeometry('iso');
const make = (overrides = {}) =>
	createRecorder({
		wpm: WPM,
		ngramsFromText: () => ({}),
		timings: RECORDER_TIMINGS,
		geometry: ISO,
		...overrides
	});

test('the timings are the shared canon and the projection is fresh', () => {
	const canon = keystatsTimings();
	for (const key of REQUIRED_TIMINGS) assert.equal(RECORDER_TIMINGS[key], canon[key], key);
	const generator = timingsGenerator();
	assert.deepEqual([...generator.KEYS], [...REQUIRED_TIMINGS], 'the generator writes every timing');
	assert.equal(
		fs.readFileSync(generator.OUT, 'utf8'),
		generator.render(generator.collect()),
		'run node tools/build/gen-metrics-web-recorder-timings.cjs'
	);
});

test('the session speed replays the shared WPM vectors through the canon', () => {
	const vectors = corpus('keystats', 'wpm_vectors.json');
	assert.equal(WPM.DEFAULT_CHARS_PER_WORD, vectors.chars_per_word);
	let replayed = 0;
	for (const vector of vectors.vectors) {
		// A recorded run has a forward clock and the canon's word length.
		if (vector.ms < 0 || vector.chars_per_word !== undefined) continue;
		const recorder = make();
		const step = vector.chars > 1 ? vector.ms / (vector.chars - 1) : 0;
		// Typed under the delay cap, so each inter-key delay counts whole.
		assert.ok(step < RECORDER_TIMINGS.max_keystroke_delay_ms, `${vector.id} fits under the cap`);
		for (let i = 0; i < vector.chars; i++)
			recorder.record({ kind: 'char', code: 'KeyA', text: 'a', at: i * step });
		const { wpm } = recorder.summary();
		assert.ok(Math.abs(wpm - vector.wpm) < 1e-9, `${vector.id}: ${wpm}`);
		replayed++;
	}
	assert.ok(replayed >= 5, 'the vectors are replayed');
});

test('a pause counts only up to the delay cap, a backspace counts, a dead key does not', () => {
	const recorder = make();
	const cap = RECORDER_TIMINGS.max_keystroke_delay_ms;
	recorder.record({ kind: 'char', code: 'KeyA', text: 'a', at: 0 });
	recorder.record({ kind: 'char', code: 'BracketLeft', text: '', at: 100 });
	recorder.record({ kind: 'char', code: 'KeyE', text: 'ê', at: 200 });
	recorder.record({ kind: 'backspace', code: 'Backspace', at: 300 });
	recorder.record({ kind: 'char', code: 'KeyB', text: 'b', at: 300 + 3 * cap });
	const summary = recorder.summary();
	assert.equal(summary.keystrokes, 5);
	assert.equal(summary.entryEvents, 4);
	assert.equal(summary.entryTimeMs, 200 + 100 + cap);
	assert.equal(summary.wpm, WPM.computeWpmFromEvents(4, 300 + cap));
});

test('keys and fingers come from the keyviz geometry', () => {
	const recorder = make();
	recorder.record({ kind: 'char', code: 'KeyF', text: 'f', at: 0 });
	recorder.record({ kind: 'char', code: 'KeyF', text: 'f', at: 10 });
	recorder.record({ kind: 'char', code: 'KeyJ', text: 'j', at: 20 });
	recorder.record({ kind: 'char', code: 'NotAKey', text: 'x', at: 30 });
	const summary = recorder.summary();
	const finger = (code) => {
		const key = ISO.keys.find((k) => k.code === code);
		return `${key.hand}.${key.finger}`;
	};
	assert.deepEqual(summary.perKey, { KeyF: 2, KeyJ: 1, NotAKey: 1 });
	assert.deepEqual(summary.perFinger, { [finger('KeyF')]: 2, [finger('KeyJ')]: 1 });
	assert.notEqual(finger('KeyF'), finger('KeyJ'));
	assert.deepEqual(summary.unplaced, { NotAKey: 1 }, 'a key off the board is counted apart');
});

test('corrections, hotstrings and the repeat key shape the page text and the savings', () => {
	const recorder = make();
	let at = 0;
	const type = (text) => {
		for (const char of text)
			recorder.record({ kind: 'char', code: 'KeyA', text: char, at: (at += 50) });
	};
	type('bonjoru');
	recorder.record({ kind: 'backspace', code: 'Backspace', at: (at += 50) });
	recorder.record({ kind: 'backspace', code: 'Backspace', at: (at += 50) });
	type('ur ');
	type('btw');
	recorder.record({
		kind: 'hotstring',
		code: null,
		text: 'by the way',
		deletes: 3,
		at: (at += 50)
	});
	type(' al');
	recorder.record({ kind: 'repeat', code: 'KeyQ', text: 'l', at: (at += 50) });
	assert.equal(recorder.text(), 'bonjour by the way all');
	const summary = recorder.summary();
	assert.equal(summary.backspaces, 2);
	assert.equal(summary.erasedChars, 2);
	assert.deepEqual(summary.hotstrings, { uses: 1, chars: 10, erased: 3, savedChars: 7 });
	assert.deepEqual(summary.repeats, { uses: 1, chars: 1, savedKeystrokes: 0 });
	assert.equal(summary.keystrokes, 7 + 2 + 3 + 3 + 3 + 1, 'a hotstring is no key press');
});

test('the recorder fails fast', () => {
	assert.throws(() => make({ wpm: undefined }), /computeWpmFromEvents/);
	assert.throws(() => make({ ngramsFromText: undefined }), /ngramsFromText/);
	assert.throws(
		() => make({ timings: { ...RECORDER_TIMINGS, wpm_window_ms: 0 } }),
		/wpm_window_ms/
	);
	assert.throws(() => make({ geometry: {} }), /geometry/);
	const recorder = make();
	assert.throws(() => recorder.record({ kind: 'mouse', at: 0 }), /unknown event kind/);
	assert.throws(() => recorder.record({ kind: 'char', text: 'a', at: 0 }), /physical code/);
	assert.throws(
		() => recorder.record({ kind: 'hotstring', code: null, text: 'a', at: 0 }),
		/characters it erased/
	);
	recorder.record({ kind: 'char', code: 'KeyA', text: 'a', at: 10 });
	assert.throws(
		() => recorder.record({ kind: 'char', code: 'KeyA', text: 'a', at: 5 }),
		/time went back/
	);
});

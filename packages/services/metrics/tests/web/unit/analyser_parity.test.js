// packages/services/metrics/tests/web/unit/analyser_parity.test.js

/**
 * The recorder's n-gram tables are what the layout analyser counts itself:
 * a French corpus typed with typos, corrections and a hotstring gives the
 * same analyse() result as the analyser's own ngramsFromText on the final
 * text, and a pause past max_keystroke_delay_ms cuts the chain as the
 * shared walker does.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRecorder } from '../../../src/web/recorder.js';
import { RECORDER_TIMINGS } from '../../../_generated/web/recorder_timings.js';
import { frenchText, loadAnalyser, loadWpmCanon } from './fixtures.js';

const E = loadAnalyser();
const WPM = loadWpmCanon();
// Enough text for every table, small enough for a quick test.
const TEXT_CHARS = 4000;
const STEP_MS = 120;
const QWERTY = E.libraryLayouts().find((layout) => layout.id === 'qwerty');

// The engine runs in a vm context: its objects have that realm's prototypes.
const plain = (value) => JSON.parse(JSON.stringify(value));

const make = () =>
	createRecorder({
		wpm: WPM,
		ngramsFromText: E.ngramsFromText,
		timings: RECORDER_TIMINGS,
		geometry: { keys: [] }
	});

test('the typed corpus scores as the analyser scores its text', () => {
	assert.ok(QWERTY, 'the library has QWERTY');
	const text = Array.from(frenchText()).slice(0, TEXT_CHARS).join('');
	const recorder = make();
	let at = 0;
	let index = 0;
	for (const char of text) {
		// Every 97th character: a typo, then its correction.
		if (index++ % 97 === 0) {
			recorder.record({ kind: 'char', code: 'KeyZ', text: 'z', at: (at += STEP_MS) });
			recorder.record({ kind: 'backspace', code: 'Backspace', at: (at += STEP_MS) });
		}
		recorder.record({ kind: 'char', code: 'KeyA', text: char, at: (at += STEP_MS) });
	}
	// A hotstring at the end: its trigger is erased, its output stays.
	for (const char of ' btw')
		recorder.record({ kind: 'char', code: 'KeyA', text: char, at: (at += STEP_MS) });
	recorder.record({
		kind: 'hotstring',
		code: null,
		text: 'by the way',
		deletes: 3,
		at: (at += STEP_MS)
	});
	const finalText = `${text} by the way`;
	assert.equal(recorder.text(), finalText);
	const own = E.ngramsFromText(finalText);
	assert.deepEqual(recorder.ngrams(), plain(own), 'the same tables');
	const fromRecorder = E.analyse(QWERTY, recorder.ngrams(), { keyboard: 'iso' });
	const fromText = E.analyse(QWERTY, own, { keyboard: 'iso' });
	assert.deepEqual(plain(fromRecorder.metrics), plain(fromText.metrics));
	assert.deepEqual(plain(fromRecorder.score), plain(fromText.score));
});

test('a long pause cuts the n-gram chain', () => {
	const recorder = make();
	recorder.record({ kind: 'char', code: 'KeyA', text: 'a', at: 0 });
	recorder.record({ kind: 'char', code: 'KeyB', text: 'b', at: 100 });
	recorder.record({
		kind: 'char',
		code: 'KeyC',
		text: 'c',
		at: 100 + RECORDER_TIMINGS.max_keystroke_delay_ms
	});
	recorder.record({
		kind: 'char',
		code: 'KeyD',
		text: 'd',
		at: 200 + RECORDER_TIMINGS.max_keystroke_delay_ms
	});
	const ngrams = recorder.ngrams();
	assert.equal(recorder.text(), 'abcd');
	assert.deepEqual(ngrams.bigrams, { ab: 1, cd: 1 });
	assert.deepEqual(ngrams.trigrams, {});
	assert.deepEqual(ngrams.chars, plain(E.ngramsFromText('abcd').chars));
});

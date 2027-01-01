// packages/features/handwriting/tests/common/unit/handwriting.test.js

/**
 * ==============================================================================
 * MODULE: Data of the Handwriting Package
 * DESCRIPTION:
 * Holds the model to what model.json says of it and to its size budget and
 * the shared cases to what both phones can replay.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const MODULE = path.join(__dirname, '..', '..', '..');
const read = (...parts) => fs.readFileSync(path.join(MODULE, ...parts));
const json = (...parts) => JSON.parse(read(...parts).toString('utf8'));
/** What the reader may add to each app, in bytes. */
const MODEL_BUDGET = 400_000;
/** The orders a stroke may give, as both ports name them. */
const GESTURES = ['none', 'erase', 'join', 'space', 'enter'];

test('the model is the one its description measured, within its size budget', () => {
	const model = read('catalog', 'common', 'model.bin');
	const about = json('catalog', 'common', 'model.json');
	assert.equal(crypto.createHash('sha256').update(model).digest('hex'), about.sha256);
	assert.ok(model.length <= MODEL_BUDGET, `${model.length} bytes`);
});

test('the shared cases hold readings with their costs and every order', () => {
	const cases = json('tests', 'common', 'unit', 'reading.cases.json');
	for (const [name, ink, expected] of cases.reading) {
		for (const stroke of ink.split(';'))
			assert.match(stroke, /^-?[\d.]+,-?[\d.]+( -?[\d.]+,-?[\d.]+)*$/, name);
		// An ink that is no sign at all is read as nothing.
		for (const word of expected === '' ? [] : expected.split(' / '))
			for (const reading of word.split(' | ')) assert.match(reading, /^␣?\S+ -?\d+\.\d\d$/, name);
	}
	assert.equal(new Set(cases.reading.map(([name]) => name)).size, cases.reading.length);
	assert.deepEqual([...new Set(cases.gestures.map((one) => one[4]))].sort(), [...GESTURES].sort());
});
